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
import 'dart:math';

import 'usage_reporter.dart';
import 'signal_pass.dart';
import 'ai_brain.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'bridge.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'auto_trade.dart';
import 'fvg_pass.dart';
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

String? _notifiedGet(SharedPreferences prefs, String key) {
  try {
    final raw = prefs.getString('tj_notified');
    if (raw == null) return null;
    final v = (jsonDecode(raw) as Map)[key];
    return v?.toString();
  } catch (_) {
    return null;
  }
}

Future<void> _notifiedPut(
  SharedPreferences prefs,
  String key,
  String value,
) async {
  try {
    final raw = prefs.getString('tj_notified');
    final map = <String, dynamic>{
      if (raw != null) ...Map<String, dynamic>.from(jsonDecode(raw) as Map),
    };
    map[key] = value;
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    map.removeWhere((_, v) {
      final raw = v?.toString() ?? '';
      final t = DateTime.tryParse(raw.split('#').first);
      return t == null || t.isBefore(cutoff);
    });
    await prefs.setString('tj_notified', jsonEncode(map));
  } catch (_) {}
}

Future<void> notifiedAdd(SharedPreferences prefs, String key) async {
  await _notifiedPut(prefs, key, DateTime.now().toIso8601String());
}

/// The event part of a close's dedupe key: one close, one notification.
String closeEventOf(String? reason) {
  final r = (reason ?? '').trim().toLowerCase();
  if (r == 'tp hit') return 'tp';
  if (r == 'sl hit') return 'sl';
  return 'close';
}

/// Same-isolate guard: two call sites firing back to back for the same
/// trade cannot both post.
final Map<String, DateTime> _recentCloseClaims = <String, DateTime>{};
final Random _claimRandom = Random();

/// Claim the right to report one close. True only for the caller that owns
/// the notification.
///
/// Both the app (a TP/SL it sees while open) and the background worker (a
/// close it discovers) ask here before posting, so a single close reaches
/// the tray once. The claim is written to shared preferences for the other
/// isolate, and the caller re-reads it after a reload: whoever's nonce is
/// stored owns the notification.
///
/// His report 24 Dec 2026: one take-profit close produced two
/// notifications five minutes apart, because the app-side close never
/// recorded that it had already told him and the worker reported it again.
Future<bool> claimCloseNotification(
  SharedPreferences prefs,
  String tradeId,
  String? reason, {
  Duration guard = const Duration(seconds: 8),
}) async {
  final id = tradeId.trim();
  if (id.isEmpty) return true;
  final key = 'close:$id:${closeEventOf(reason)}';
  final now = DateTime.now();
  final last = _recentCloseClaims[key];
  _recentCloseClaims.removeWhere((_, t) => now.difference(t) > guard);
  if (last != null && now.difference(last) < guard) return false;
  _recentCloseClaims[key] = now;
  final nonce = '${now.toIso8601String()}#${_claimRandom.nextInt(1 << 32)}';
  try {
    await prefs.reload();
  } catch (_) {}
  // The legacy key covers a close an older build already reported.
  if (notifiedHas(prefs, key) || notifiedHas(prefs, 'close:$id')) return false;
  await _notifiedPut(prefs, key, nonce);
  await _notifiedPut(prefs, 'close:$id', nonce);
  try {
    await prefs.reload();
  } catch (_) {}
  final stored = _notifiedGet(prefs, key);
  return stored == null || stored == nonce;
}

/// Whether the background worker may treat a snapshot entry as a position
/// that has just closed.
///
/// Only an entry that was OPEN in the last snapshot can have closed since,
/// and only if the current account was readable at all. Without this, a
/// closed entry the app itself wrote into the snapshot looked like a fresh
/// close (his report 24 Dec 2026: a "Take Profit" notification five minutes
/// after the app had already reported that close), and an unreadable
/// account looked like every position closing at once.
bool shouldReportSnapshotClose({
  required Map<String, dynamic> snapshot,
  required bool stillOpen,
  required bool accountReadable,
  required bool alreadyReported,
}) {
  if (!accountReadable) return false;
  if (alreadyReported) return false;
  if (stillOpen) return false;
  return (snapshot['status'] as String? ?? 'open') == 'open';
}

/// Mark a close as handled without posting anything (a manual close, or one
/// with no fill price to report). Keeps the worker from reporting it later.
Future<void> markCloseNotified(
  SharedPreferences prefs,
  String tradeId,
  String? reason,
) async {
  await claimCloseNotification(prefs, tradeId, reason);
}

Future<void> _initPlugin() async {
  const init = InitializationSettings(
    // Status-bar small icon: the monochrome candlestick silhouette
    // (drawable/ic_stat_sona, generated by tool/gen_stat_icon.py). Android
    // draws a small icon from its alpha channel alone, so the coloured
    // launcher icon came out as a white/grey blob - the bad icon he reported
    // on v1.2.60. 1.2.63 replaced the three thin candles with one bold candle
    // that still reads as a candle at 24dp.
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
      final closedId = p['id'].toString();
      closedIds.add(closedId);
      // One close, one notification: the app may have reported this close
      // while it was open, in which case this worker stays quiet.
      if (!await claimCloseNotification(prefs, closedId, why)) continue;
      final closeKey = 'close:$closedId';
      final pnl = (res['pnl'] as num?)?.toDouble();
      pending.add((
        closeKey,
        nid++,
        '$label',
        closeNotificationText(
          direction: buy ? 'Buy' : 'Sell',
          qty: _qty(p),
          fill: mark,
          pnl: pnl,
          reason: why,
        ),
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
      // An empty position list next to a non-empty snapshot means the
      // account could not be read, not that everything closed at once.
      final readable = !(positions.isEmpty && prev.isNotEmpty);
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
        if (!shouldReportSnapshotClose(
          snapshot: p,
          stillOpen: openIds.contains(id),
          accountReadable: readable,
          alreadyReported: closedIds.contains(id),
        )) {
          continue;
        }
        final closeKey = 'close:$id';
        final dir = p['direction'] == 'buy' ? 'Buy' : 'Sell';
        final closed = closedById[id];
        final fill = (closed?['exit'] as num?)?.toDouble();
        final reason = (closed?['reason'] as String?)?.trim();
        // Only a TP or SL hit may post. A manual close, an AI exit or any
        // other reason is silent (24 Dec 2026).
        final hitTitle = reason == 'TP hit'
            ? 'Take Profit'
            : reason == 'SL hit'
            ? 'Stop Loss Hit'
            : null;
        if (fill == null || hitTitle == null) {
          // Nothing worth a tray notification: mark the close so it never
          // repeats, and let the app's own report stand if it made one.
          await markCloseNotified(prefs, id, reason);
          continue;
        }
        // One close, one notification, even when the app already reported
        // it while it was open.
        if (!await claimCloseNotification(prefs, id, reason)) continue;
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
  // His FVG strategy (1H direction, 15m level, 1m entry) runs on the same
  // background cadence, independent of the trading gates.
  try {
    await FvgPass.run(prefs);
  } catch (_) {}
  try {
    await AutoTrade.think(prefs);
  } catch (_) {}
}

String _qty(Map<String, dynamic> p) =>
    'x${(p['qty'] as num?)?.toStringAsFixed(2) ?? '?'}';
