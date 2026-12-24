import 'execution_ledger.dart';
import 'trade_safety.dart';
import 'market_data/swissquote_provider.dart';
import 'market_data/models.dart';

/// Local push notifications: TP/SL hits only.
///
/// His ask, 24 Dec 2026: too many notifications. From 1.2.62 the tray
/// carries exactly two events - a Stop Loss hit and a Take Profit hit.
/// Signal alerts, entry suggestions, AI trade/skip/pause messages, daily
/// counts, price alerts, catch-up summaries and every other status notice
/// stay out of the tray (they keep their in-app banner, log or history).
///
/// Design: no FCM/server. Android WorkManager runs a periodic background
/// check (platform minimum ~15 minutes, OEM battery savers can delay it
/// further - that is the honest limit of server-free background work).
/// Each run fetches the real quote + paper_state and compares against the
/// last-seen open positions and untriggered price alerts stored in
/// SharedPreferences, then posts system notifications.
import 'dart:convert';

import 'usage_reporter.dart';
import 'signal_pass.dart';
import 'ai_brain.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'bridge.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'auto_trade.dart';
import 'notification_log.dart';

const String bgTaskName = 'oroBackgroundCheck';
const String _channelId = 'oro_alerts';
const String _sbUrl = 'https://ncaialkmxhbtarmhoiei.supabase.co';
// Public anon key (same as the app; RPCs are pin-guarded).
const String _sbKey = 'sb_publishable_oNw5xcfdpesEihrdmFXfgQ_HKgsVYAi';

final FlutterLocalNotificationsPlugin _fln = FlutterLocalNotificationsPlugin();

/// Shared "already notified" store (tj_notified): one JSON map of
/// eventKey -> ISO time, written by the app AND the background worker so a
/// close/alert is never notified twice. Pruned to 7 days.
bool notifiedHas(SharedPreferences prefs, String key) {
  try {
    final raw = prefs.getString('tj_notified');
    if (raw == null) return false;
    return (jsonDecode(raw) as Map).containsKey(key);
  } catch (_) {
    return false;
  }
}

Future<void> notifiedAdd(SharedPreferences prefs, String key) async {
  try {
    final raw = prefs.getString('tj_notified');
    final map = <String, dynamic>{
      if (raw != null) ...Map<String, dynamic>.from(jsonDecode(raw) as Map),
    };
    map[key] = DateTime.now().toIso8601String();
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    map.removeWhere((_, v) {
      final t = DateTime.tryParse(v?.toString() ?? '');
      return t == null || t.isBefore(cutoff);
    });
    await prefs.setString('tj_notified', jsonEncode(map));
  } catch (_) {}
}

Future<void> _initPlugin() async {
  const init = InitializationSettings(
    // Status-bar small icon: the monochrome candlestick silhouette
    // (drawable/ic_stat_sona). The launcher icon is a coloured square and
    // looks like a white blob in the status bar - that was the bad icon he
    // reported on v1.2.60.
    android: AndroidInitializationSettings('ic_stat_sona'),
  );
  await _fln.initialize(init);
  final android = _fln
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  await android?.createNotificationChannel(
    const AndroidNotificationChannel(
      _channelId,
      'Sona alerts',
      description: 'Stop Loss and Take Profit hits',
      importance: Importance.high,
    ),
  );
}


/// One line for a close that was not a TP or SL hit: the actual reason, the
/// fill price and the P/L. He asked (23 Dec 2026) for one notification per
/// close that names the reason instead of the old placeholder wording.
String closeNotificationText({
  required String direction,
  required String qty,
  required double fill,
  double? pnl,
  String? reason,
}) {
  final pnlTxt = pnl != null
      ? ' · P/L ${pnl >= 0 ? '+' : ''}${pnl.toStringAsFixed(2)}'
      : '';
  final why = (reason ?? '').trim();
  final whyTxt = why.isEmpty ? '' : ' · $why';
  return '$direction XAU/USD $qty at ${fill.toStringAsFixed(2)}$pnlTxt$whyTxt';
}

/// Call once from main() before runApp.
Future<void> initNotifications() async {
  await _initPlugin();
  // Runtime permission (Android 13+). No-op on older versions.
  await _fln
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestNotificationsPermission();
  await Workmanager().initialize(oroBgDispatcher);
  await Workmanager().registerPeriodicTask(
    bgTaskName,
    bgTaskName,
    frequency: const Duration(minutes: 15), // Android-enforced minimum
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

/// The only two events allowed to post a system notification (his ask,
/// 24 Dec 2026: "only two kinds from now on: stop-loss hit and take-profit
/// hit"). Signal alerts, entry suggestions, AI trade/skip/pause messages,
/// daily counts, price alerts, catch-up summaries and every other status
/// notice stay out of the tray.
const Set<String> kTrayNotificationTitles = {'Stop Loss Hit', 'Take Profit'};

/// True only for the two events that may post a system notification.
bool isTrayNotification(String title) =>
    kTrayNotificationTitles.contains(title);

Future<void> _notify(int id, String title, String body) async {
  // Tray gate: nothing except a Stop Loss Hit or a Take Profit reaches the
  // system tray. This is the single funnel both the running app and the
  // background worker post through, so a new call site cannot leak another
  // notification either.
  if (!isTrayNotification(title)) return;
  // Record every posted notification for the in-app history (bell icon).
  // Also runs in the background worker isolate; SharedPreferences is shared.
  await NotificationLog.add(title, body);
  await _fln.show(
    id,
    title,
    body,
    const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        'Sona alerts',
        channelDescription: 'Stop Loss and Take Profit hits',
        importance: Importance.high,
        priority: Priority.high,
        // Same monochrome glyph for every notification on this channel, so
        // the status bar never falls back to the launcher icon.
        icon: 'ic_stat_sona',
      ),
    ),
  );
}

bool _foregroundInitDone = false;

/// Post a system notification from the RUNNING app (a TP or SL hit seen on
/// refresh). Without this, a hit that fires in the foreground only shows the
/// in-app banner AND gets marked notified, so the background worker never
/// notifies either. Anything that is not a TP/SL hit is dropped by [_notify].
Future<void> showForegroundNotification(String title, String body) async {
  try {
    if (!_foregroundInitDone) {
      await _initPlugin();
      _foregroundInitDone = true;
    }
    await _notify(
      DateTime.now().millisecondsSinceEpoch ~/ 1000 % 100000,
      title,
      body,
    );
  } catch (_) {
    // Plugin unavailable (tests, unsupported platform): banner still shows.
  }
}

@pragma('vm:entry-point')
void oroBgDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await _bgCheck();
    } catch (_) {
      // Never crash the worker; a failed run just retries next cycle.
    }
    return true;
  });
}

Future<Quote?> _fetchQuote() async {
  try {
    final q = await SwissquoteQuoteProvider().fetchQuote(Instrument.xauUsd);
    return freshExecutionQuote(
          q.bid,
          q.ask,
          q.ts.millisecondsSinceEpoch,
          DateTime.now().millisecondsSinceEpoch,
        )
        ? q
        : null;
  } catch (_) {
    return null;
  }
}

/// Close one paper position server-side via the existing paper_close RPC.
/// Returns the decoded response (may carry pnl), or null on failure.
Future<Map<String, dynamic>?> _closePosition(
  String pin,
  dynamic tid,
  double price,
  String why,
  int quoteAt,
) async {
  if (!freshExecutionQuote(
    price,
    price,
    quoteAt,
    DateTime.now().millisecondsSinceEpoch,
  ))
    return null;
  if (!await ExecutionLedger.claim(tid.toString(), quoteAt, price, why))
    return null;
  try {
    final r = await http
        .post(
          Uri.parse('$_sbUrl/rest/v1/rpc/paper_close'),
          headers: {'apikey': _sbKey, 'Content-Type': 'application/json'},
          body: jsonEncode({'p': pin, 'tid': tid, 'price': price, 'why': why}),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode >= 400) {
      if (r.statusCode < 500) await ExecutionLedger.rejected(tid.toString());
      return null;
    }
    final verified = await _fetchPositions();
    if (!verified.any(
      (p) => p['id'].toString() == tid.toString() && p['status'] == 'closed',
    )) {
      return null; // Keep claim pending until a later authoritative refresh.
    }
    UsageReporter.report('trade_closed', {'src': 'auto'});
    final j = jsonDecode(r.body);
    return j is Map<String, dynamic> ? j : const {};
  } catch (_) {
    return null;
  }
}

/// Open and closed positions of the DEVICE-LOCAL paper account. Since
/// 7 Dec 2026 the account has no server and no PIN: it is stored in
/// shared preferences, so the worker reads it there instead of asking a
/// server that no longer exists.
Future<List<Map<String, dynamic>>> _fetchPositions() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString('tj_demo_account');
  if (raw == null) return const [];
  Map<String, dynamic> m;
  try {
    m = jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return const [];
  }
  final positions = List<Map<String, dynamic>>.from(
    (m['positions'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map)),
  );
  OroBridge.notePaper(prefs);
  try {
    await ExecutionLedger.reconcile(positions);
  } catch (_) {}
  return positions;
}

Future<void> _bgCheck() async {
  await _initPlugin();
  final prefs = await SharedPreferences.getInstance();
  // No PIN gate (7 Dec 2026): the paper account is device-local, so the
  // worker runs whether or not an old PIN was ever stored.

  // Only SL/TP hits are queued for the tray; nothing here builds a summary
  // or a status line (24 Dec 2026).
  final pending =
      <(String, int, String, String)>[]; // (dedupeKey, id, title, body)

  final quote = await _fetchQuote();
  var positions = await _fetchPositions();
  final closedIds = <String>{};

  // --- Auto-close TP/SL (the server never closes positions by itself;
  // the foreground app normally does, so when the app is closed this
  // worker is the only closer). Reads tp/sl from the server position,
  // overlaid with the device-local limits the user edited after opening
  // (same merge as the app's effectiveLimit). Exit-side pricing: a buy
  // is sold at bid, a sell is bought back at ask.
  if (quote != null) {
    Map<String, dynamic> localLimits = const {};
    final limitsRaw = prefs.getString('tj_paper_limits');
    if (limitsRaw != null) {
      try {
        localLimits = Map<String, dynamic>.from(jsonDecode(limitsRaw));
      } catch (_) {}
    }
    double? effLimit(Map<String, dynamic> p, String key) {
      final local = localLimits[p['id'].toString()];
      if (local is Map && local.containsKey(key)) {
        return (local[key] as num?)?.toDouble();
      }
      return (p[key] as num?)?.toDouble();
    }

    var nid = 50;
    for (final p in positions.where((p) => p['status'] == 'open')) {
      final buy = p['direction'] == 'buy';
      final mark = buy ? quote.bid : quote.ask;
      final tp = effLimit(p, 'tp');
      final sl = effLimit(p, 'sl');
      String? why;
      String? label;
      why = protectionTrigger(p['direction'], mark, tp, sl);
      label = why == 'SL hit' ? 'Stop Loss Hit' : 'Take Profit';
      if (why == null) continue;
      // Spec 21: the same slippage setting applies to worker fills.
      final slipMode = prefs.getString('tj_slippage_mode') ?? 'off';
      final slipCustom = prefs.getDouble('tj_slippage_custom') ?? 0;
      final slipAmt = slipMode == 'low'
          ? 0.05
          : slipMode == 'custom'
          ? (slipCustom < 0 ? 0 : slipCustom)
          : 0.0;
      final fillPx = buy ? mark - slipAmt : mark + slipAmt;
      final res = await _closePosition(
        '',
        p['id'],
        fillPx,
        why,
        quote.ts.millisecondsSinceEpoch,
      );
      if (res == null) continue; // failed - retry next cycle, no notification
      closedIds.add(p['id'].toString());
      final closeKey = 'close:${p['id']}';
      if (notifiedHas(prefs, closeKey)) continue; // app already told him
      final pnl = (res['pnl'] as num?)?.toDouble();
      final pnlTxt = pnl != null
          ? ' · P/L ${pnl >= 0 ? '+' : ''}${pnl.toStringAsFixed(2)}'
          : '';
      pending.add((
        closeKey,
        nid++,
        '$label',
        '${buy ? 'Buy' : 'Sell'} XAU/USD ${_qty(p)} closed at ${mark.toStringAsFixed(2)}$pnlTxt',
      ));
    }
    if (closedIds.isNotEmpty) {
      positions = await _fetchPositions();
    }
  }

  // --- TP/SL fallback (position disappeared since last check, e.g.
  // closed from another device) ---
  final prevRaw = prefs.getString('tj_bg_positions');
  if (prevRaw != null) {
    try {
      final prev = List<Map<String, dynamic>>.from(jsonDecode(prevRaw));
      final openIds = positions
          .where((p) => p['status'] == 'open')
          .map((p) => p['id'].toString())
          .toSet();
      var nid = 1;
      final closedById = {
        for (final p in positions)
          if (p['status'] == 'closed') p['id'].toString(): p,
      };
      for (final p in prev) {
        final id = p['id'].toString();
        if (openIds.contains(id)) continue;
        if (closedIds.contains(id)) continue; // already notified above
        final closeKey = 'close:$id';
        if (notifiedHas(prefs, closeKey)) continue; // app already told him
        final dir = p['direction'] == 'buy' ? 'Buy' : 'Sell';
        final closed = closedById[id];
        final fill = (closed?['exit'] as num?)?.toDouble();
        if (fill == null) {
          // No fill price to report, so there is nothing worth a tray
          // notification. Mark it so it never repeats.
          await notifiedAdd(prefs, closeKey);
          continue;
        }
        final reason = (closed?['reason'] as String?)?.trim();
        // Only a TP or SL hit may post. A manual close, an AI exit or any
        // other reason is silent (24 Dec 2026).
        final hitTitle = reason == 'TP hit'
            ? 'Take Profit'
            : reason == 'SL hit'
            ? 'Stop Loss Hit'
            : null;
        if (hitTitle == null) {
          await notifiedAdd(prefs, closeKey);
          continue;
        }
        pending.add((
          closeKey,
          nid++,
          hitTitle,
          closeNotificationText(
            direction: dir,
            qty: _qty(p),
            fill: fill,
            pnl: (closed?['pnl'] as num?)?.toDouble(),
            reason: reason,
          ),
        ));
      }
    } catch (_) {}
  }
  await prefs.setString(
    'tj_bg_positions',
    jsonEncode(
      positions
          .map(
            (p) => {
              'id': p['id'],
              'direction': p['direction'],
              'qty': p['qty'],
              'tp': p['tp'],
              'sl': p['sl'],
            },
          )
          .toList(),
    ),
  );

  // --- Price alerts: still marked triggered, but silent ---
  // A price alert is not a TP or SL hit, so it posts no tray notification
  // any more (24 Dec 2026). The in-app banner and the alert history keep
  // working; only the system notification is gone.
  final alertPrice = quote?.mid;
  if (alertPrice != null) {
    final price = alertPrice;
    final raw = prefs.getString('tj_price_alerts');
    if (raw != null) {
      try {
        final alerts = List<Map<String, dynamic>>.from(jsonDecode(raw));
        var changed = false;
        for (final a in alerts) {
          if (a['triggered'] == true) continue;
          final level = (a['level'] as num?)?.toDouble();
          if (level == null) continue;
          final above = a['above'] == true;
          final hit = above ? price >= level : price <= level;
          if (!hit) continue;
          a['triggered'] = true;
          a['triggeredAt'] = DateTime.now().toIso8601String();
          changed = true;
        }
        if (changed) {
          await prefs.setString('tj_price_alerts', jsonEncode(alerts));
        }
      } catch (_) {}
    }
  }

  // Flush the queued SL/TP hits one by one - there is no summary form any
  // more, because a summary is not one of the two allowed events. Every
  // event is marked notified so nothing repeats.
  for (final e in pending) {
    await _notify(e.$2, e.$3, e.$4);
    await notifiedAdd(prefs, e.$1);
  }
  if (quote != null) {
    await prefs.setString('tj_bg_last_run', DateTime.now().toIso8601String());
    // Keep the Friday bridge snapshot fresh even when the app is closed.
    OroBridge.noteQuote(
      prefs,
      quote.bid,
      quote.ask,
      quote.ts.millisecondsSinceEpoch,
    );
  }

  await oroBackgroundAi(prefs);
}

/// The worker's AI section. Signal boxes run FIRST and unconditionally:
/// trading gates (AutoTrade off, paused, cooldown, limits, an open
/// position) govern trades only, never the gold BUY/SELL boxes (user
/// report 16 Nov 2026: no boxes appeared while AutoTrade was off). Then
/// the auto-trade decision. Injectable so tests run the exact path the
/// background worker runs.
Future<void> oroBackgroundAi(
  SharedPreferences prefs, {
  GroqBrain? brain,
  Future<double?> Function()? midFetcher,
  Future<List<Candle>> Function()? candleFetcher,
  int? nowMs,
}) async {
  try {
    await SignalPass.run(
      prefs,
      brain: brain,
      midFetcher: midFetcher,
      candleFetcher: candleFetcher,
      nowMs: nowMs,
    );
  } catch (_) {}
  try {
    await AutoTrade.think(prefs);
  } catch (_) {}
}

String _qty(Map<String, dynamic> p) =>
    'x${(p['qty'] as num?)?.toStringAsFixed(2) ?? '?'}';
