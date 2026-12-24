import 'execution_ledger.dart';
import 'replay.dart';
import 'trade_safety.dart';
import 'journal_record.dart';
import 'strategies_screen.dart';
import 'history_summary.dart';

import 'dart:async';

import 'user_api_keys.dart';
import 'pending_orders.dart';
import 'paper_margin.dart';
import 'chart_explanation.dart';
import 'technical_summary_card.dart';
import 'learn_screen.dart';
import 'protection.dart';
import 'protection_screen.dart';

import 'dart:convert';
import 'dart:math' as math;

import 'orion.dart';
import 'text_scale.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'market_data/market_data_config.dart';
import 'update/app_update.dart';
import 'market_data/models.dart';
import 'market_data/twelve_data_candles.dart';
import 'market_data/binance_gold_candles.dart';
import 'market_data/swissquote_provider.dart';
import 'chart/candle_chart.dart';
import 'chart/oanda_chart.dart';
import 'chart/chart_tools.dart' show TickBuffer;
import 'chart/chart_tools.dart';
import 'analytics.dart';
import 'trade_card.dart';
import 'ai_brain.dart';
import 'signal_zones.dart';
import 'signal_pass.dart';
import 'alerts.dart';
import 'auto_trade.dart';
import 'notification_log.dart';
import 'sessions.dart';
import 'slippage.dart';
import 'watch_service.dart';
import 'bridge.dart';
import 'friday_orders.dart';
import 'fvg_pass.dart';
import 'fvg_signals.dart';
import 'notifications.dart';
import 'usage_reporter.dart';

part 'main_settings_trade.dart';
part 'main_positions_add.dart';
part 'main_stats_ai.dart';

const String sbUrl = 'https://ncaialkmxhbtarmhoiei.supabase.co';
const String sbKey = 'sb_publishable_oNw5xcfdpesEihrdmFXfgQ_HKgsVYAi';

// XM360-style palette: deep navy background, teal buy, pink-red sell.
// Orion look (approved preview, 21 Nov 2026): indigo/violet tokens.
// The XM360 navy set below is kept only for the Portfolio tab, which he
// asked to leave exactly as it is.
const cBg = Color(0xFF0E0F15);
const cCard = Color(0xFF171923);
const cBorder = Color(0xFF2C3044);
const cDim = Color(0xFF9A97B8);
const cGreen = Color(0xFF35D07F);
const cRed = Color(0xFFFF5A6E);
const cAccent = Color(0xFF7478F8);

// XM360 navy palette — Portfolio tab only.
const xmBg = Color(0xFF0D1526);
const xmCard = Color(0xFF1A2438);
const xmBorder = Color(0xFF1E293F);
const xmDim = Color(0xFF93A3BD);
const xmGreen = Color(0xFF2ECC71);
const xmRed = Color(0xFFE0114F);

String fmt(num? n, {bool sign = false}) {
  if (n == null) return '-';
  // Adaptive precision: tiny values (e.g. 0.0024 oz) must not round to 0.00.
  final a = n.abs();
  final s = (a > 0 && a < 0.01) ? n.toStringAsFixed(4) : n.toStringAsFixed(2);
  return (sign && n > 0 ? '+' : '') + s;
}

String money(num? n, {bool sign = false}) {
  if (n == null) return '-';
  final neg = n < 0;
  final s = (neg ? '-' : (sign && n > 0 ? '+' : '')) + '\$' + fmt(n.abs());
  return s;
}

/// XM-style lots: 1 lot = 100 oz (min/step 0.01 lot = 1 oz).
String lotsStr(num qtyOz) {
  final l = qtyOz / 100;
  final s = (l > 0 && l < 0.01) ? l.toStringAsFixed(4) : l.toStringAsFixed(2);
  return '$s lot${l > 0.01 ? 's' : ''} (${fmt(qtyOz)} oz)';
}

Color cls(num? n) =>
    n == null ? cDim : (n > 0 ? cGreen : (n < 0 ? cRed : cDim));

/// $ outcome if this position exits at [level]: (level - entry) * dir * qty.
/// Used to show "+$5" at TP / "-$2" at SL (user request), live in dialogs
/// and on open-position cards.
double? pnlAtLevel(Map<String, dynamic> t, double? level) {
  if (level == null) return null;
  final entry = (t['entry'] as num?)?.toDouble();
  final qty = (t['qty'] as num?)?.toDouble();
  if (entry == null || qty == null) return null;
  final dir = t['direction'] == 'buy' ? 1.0 : -1.0;
  return (level - entry) * dir * qty;
}

double? quickProtectionLevel(
  Map<String, dynamic> position,
  String key,
  double offset,
) {
  final entry = (position['entry'] as num?)?.toDouble();
  if (entry == null || !entry.isFinite) return null;
  final buy = position['direction'] == 'buy';
  return entry + ((key == 'tp') == buy ? offset : -offset);
}

class RpcException implements Exception {
  final String message;
  final bool badPin;
  final int? status;
  RpcException(this.message, this.badPin, [this.status]);
  @override
  String toString() => message;
}

class AppState extends ChangeNotifier {
  /// The paper account is device-local since 7 Dec 2026 (his decision:
  /// "Just remove pin option completely"). There is no PIN, no lock and no
  /// server account, so the app is always open: `unlocked` stays true and
  /// nothing may set it false again.
  bool unlocked = true;

  /// Local auto demo account: active when no valid saved server account
  /// connected. Zero-input $10,000 paper account persisted on device so
  /// BUY/SELL work immediately after install, no PIN/connect prompt.
  bool demoMode = false;

  double? price; // mid (display / chart)
  double? bid; // real bid, when the feed provides it
  double? ask; // real ask, when the feed provides it
  int priceAt = 0;
  bool priceOk = false;

  /// Stage (c): execution prices. Buys open at ASK and close at BID;
  /// sells open at BID and close at ASK. Spread is a real trading cost,
  /// so it must be inside entry/exit prices and therefore inside PnL.
  /// Falls back to the single mid price when the feed has no spread.
  double? entrySidePrice(String dir) {
    final px = dir == 'buy' ? (ask ?? price) : (bid ?? price);
    // Spec 21: optional slippage worsens the fill, never improves it.
    return px == null ? null : slippage.fill(px, buying: dir == 'buy');
  }

  double? exitSidePrice(String dir) {
    // a buy is sold at bid, a sell is bought back at ask
    final px = dir == 'buy' ? (bid ?? price) : (ask ?? price);
    return px == null ? null : slippage.fill(px, buying: dir != 'buy');
  }

  double? get spread => (bid != null && ask != null) ? ask! - bid! : null;

  /// Public wrapper so screens can ask dependents to rebuild after they
  /// mutate persisted preferences outside AppState's own setters.
  void refresh() => notifyListeners();

  /// Single price basis for everything drawn on the chart: the live line,
  /// its price tag, the forming candle's close and the big header number.
  /// MetaTrader/XM OTC charts are based on bid, so we use bid too (mid as
  /// fallback if a mid-only feed answered).
  double? get chartBasis => bid ?? price;

  bool get priceFresh =>
      priceOk &&
      freshExecutionQuote(
        bid ?? price,
        ask ?? price,
        priceAt,
        DateTime.now().millisecondsSinceEpoch,
      );

  double starting = 10000;
  double balance = 10000;
  int accountRevision = 0;
  bool serverProtection = false;
  int uncertainCloses = 0;
  String protectionStatus =
      'Device checks only: Android may delay or stop them. Always-on server protection is not deployed.';
  Future<void> refreshProtectionCapability() async {
    // Backend adapters/scheduler have not been integrated or verified. Never
    // enable a remote capability flag alone or silently disable device checks.
    serverProtection = false;
    protectionStatus = 'Device checks only: Android may delay or stop them. Always-on server protection is not deployed.';
  }

  int accountAt = 0;
  bool openingPaper = false;
  double? get estimatedFreeMargin => priceFresh && bid != null && ask != null
      ? PaperMargin.estimate(
          balance: balance,
          bid: bid!,
          ask: ask!,
          positions: positions,
        )
      : null;
  List<Map<String, dynamic>> positions = [];
  int notifUnread = 0;
  List<Map<String, dynamic>> trades = [];
  Map<String, Map<String, double?>> limits = {};

  final Set<String> closing = {};
  final Set<String> expanded = {};

  /// Stage (e): journal notes on paper trades. Device-local because the
  /// backend contract has no note field for paper positions.
  Map<String, String> tradeNotes = {};

  void setTradeNote(String tradeId, String note) {
    if (note.trim().isEmpty) {
      tradeNotes.remove(tradeId);
    } else {
      tradeNotes[tradeId] = note.trim();
    }
    prefs?.setString('tj_trade_notes', jsonEncode(tradeNotes));
    notifyListeners();
  }

  /// Stage (e): device-local price alerts, checked on each real quote.
  List<PriceAlert> alerts = [];
  PriceAlert? alertBanner; // most recent trigger, cleared on dismiss

  void _saveAlerts() {
    prefs?.setString(
      'tj_price_alerts',
      jsonEncode(alerts.map((a) => a.toJson()).toList()),
    );
  }

  void addAlert(double level, bool above) {
    alerts.add(
      PriceAlert(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        level: level,
        above: above,
        createdAt: DateTime.now(),
      ),
    );
    _saveAlerts();
    notifyListeners();
  }

  void removeAlert(String id) {
    alerts.removeWhere((a) => a.id == id);
    _saveAlerts();
    notifyListeners();
  }

  void dismissAlertBanner() {
    alertBanner = null;
    notifyListeners();
  }

  Timer? _alertBannerTimer;

  Future<void> _checkAlerts() async {
    if (price == null || !priceOk) return;
    for (final a in alerts) {
      if (a.check(price!)) {
        // Worker may have already notified this alert while the app was
        // dead - sync silently instead of double-notifying.
        if (prefs != null && notifiedHas(prefs!, 'alert:${a.id}')) {
          _saveAlerts();
          continue;
        }
        if (prefs != null) await notifiedAdd(prefs!, 'alert:${a.id}');
        alertBanner = a;
        _saveAlerts();
        // User request: a triggered banner auto-dismisses after 30s; the
        // manual close button still works for earlier dismissal.
        _alertBannerTimer?.cancel();
        _alertBannerTimer = Timer(const Duration(seconds: 30), () {
          alertBanner = null;
          notifyListeners();
        });
        // In-app only since 24 Dec 2026: a price alert is not a TP or SL
        // hit, so it shows the banner and posts no system notification.
      }
    }
    if (alertBanner != null) notifyListeners();
  }

  Timer? _priceTimer;
  Timer? _ticker;
  SharedPreferences? prefs;
  PendingPaperOrders? pendingOrders;
  Future<void> evaluatePending() async {
    if (!unlocked || !priceFresh || bid == null || ask == null) return;
    await pendingOrders?.evaluate(
      bid: bid!,
      ask: ask!,
      fresh: priceFresh,
      active:
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      now: DateTime.now().millisecondsSinceEpoch,
      submit: (o) => openPaper(o.side, o.qty, o.tp, o.sl),
    );
    notifyListeners();
  }

  double? effectiveLimit(Map<String, dynamic> t, String key) {
    final local = limits[t['id'].toString()];
    if (local != null && local.containsKey(key)) return local[key];
    final v = t[key];
    return v == null ? null : (v as num).toDouble();
  }

  /// Deletes any PIN left behind by a build from before 7 Dec 2026. The
  /// paper account is device-local, so a stored PIN has no meaning and must
  /// never drive an unlock attempt or the Friday bridge.
  static Future<void> clearLegacyPin(SharedPreferences prefs) =>
      prefs.remove('tj_pin');

  @override
  void dispose() {
    // Tests (and hot restarts) must not leave the polling timers behind.
    _priceTimer?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> init() async {
    UsageReporter.report('app_start');
    prefs = await SharedPreferences.getInstance();
    pendingOrders = PendingPaperOrders.load(prefs!);
    await pendingOrders!.save();
    // Old builds stored a PIN here. It is deleted, not read (see
    // [clearLegacyPin]): a leftover value used to send the app into an
    // unlock attempt against the dead server (the "password gate"
    // regression) and made the Friday bridge report Sona as locked.
    await clearLegacyPin(prefs!);
    final raw = prefs?.getString('tj_paper_limits');
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        m.forEach((k, v) {
          limits[k] = {};
          (v as Map<String, dynamic>).forEach((k2, v2) {
            limits[k]![k2] = v2 == null ? null : (v2 as num).toDouble();
          });
        });
      } catch (_) {}
    }
    final rawNotes = prefs?.getString('tj_trade_notes');
    if (rawNotes != null) {
      try {
        tradeNotes = Map<String, String>.from(jsonDecode(rawNotes) as Map);
      } catch (_) {}
    }
    _loadDailyLimits();
    _loadSlippage();
    final rawAlerts = prefs?.getString('tj_price_alerts');
    if (rawAlerts != null) {
      try {
        alerts = (jsonDecode(rawAlerts) as List)
            .map((e) => PriceAlert.fromJson(Map<String, dynamic>.from(e)))
            .whereType<PriceAlert>()
            .toList();
      } catch (_) {}
    }
    await signalBoxes.load(prefs!);
    await fvgSignals.load(prefs!);
    final cache = prefs?.getString('tj_paper_cache');
    if (cache != null) {
      try {
        final m = jsonDecode(cache) as Map<String, dynamic>;
        starting = (m['starting'] as num?)?.toDouble() ?? starting;
        balance = (m['balance'] as num?)?.toDouble() ?? balance;
        positions = List<Map<String, dynamic>>.from(
          m['positions'] as List? ?? [],
        );
      } catch (_) {}
    }
    fetchPrice();
    // Live chart (user request): poll the free Swissquote BBO feed every
    // 1s. The feed itself ticks every ~1.5s during liquid hours, so 1s
    // polling shows nearly every tick (3s polling hid over half of them,
    // which read as "the price moves very slow"). The 1m candle HISTORY
    // refresh stays at 15s to respect TwelveData 8/min.
    _priceTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      fetchPrice();
    });
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!unlocked) return;
      // User request: triggered price alerts auto-remove after 1 minute
      // (the banner separately auto-dismisses after 30s).
      final cutoff = DateTime.now().subtract(const Duration(minutes: 1));
      final before = alerts.length;
      alerts.removeWhere(
        (a) =>
            a.triggered &&
            a.triggeredAt != null &&
            a.triggeredAt!.isBefore(cutoff),
      );
      if (alerts.length != before) _saveAlerts();
      refreshNotifUnread();
      notifyListeners();
    });
    unlocked = true;
    await activateDemoAccount();
  }

  /// Connect the local demo account (idempotent). Restores persisted
  /// balance/positions/journal, or starts fresh at $10,000.
  Future<void> activateDemoAccount() async {
    if (demoMode && unlocked) return;
    prefs ??= await SharedPreferences.getInstance();
    final raw = prefs?.getString('tj_demo_account');
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        starting = (m['starting'] as num?)?.toDouble() ?? 10000;
        balance = (m['balance'] as num?)?.toDouble() ?? starting;
        positions = (m['positions'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        trades = (m['trades'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } catch (_) {}
    } else {
      starting = 10000;
      balance = 10000;
      positions = [];
      trades = [];
    }
    demoMode = true;
    unlocked = true;
    accountRevision++;
    accountAt = DateTime.now().millisecondsSinceEpoch;
    await _persistDemo();
    notifyListeners();
  }

  Future<void> _persistDemo() async {
    if (!demoMode) return;
    await prefs?.setString(
      'tj_demo_account',
      jsonEncode({
        'starting': starting,
        'balance': balance,
        'positions': positions,
        'trades': trades,
      }),
    );
    prefs?.setString(
      'tj_paper_cache',
      jsonEncode({
        'accountAt': DateTime.now().millisecondsSinceEpoch,
        'starting': starting,
        'balance': balance,
        'positions': positions,
      }),
    );
    prefs?.setString(
      'tj_bg_positions',
      jsonEncode(
        positions
            .map(
              (p) => {
                'id': p['id'],
                'status': p['status'],
                'direction': p['direction'],
                'qty': p['qty'],
                'tp': p['tp'],
                'sl': p['sl'],
              },
            )
            .toList(),
      ),
    );
    WatchService.sync(positions.where((p) => p['status'] == 'open').length);
  }

  void _saveLimits() {
    prefs?.setString('tj_paper_limits', jsonEncode(limits));
  }

  // --- Daily trading limits (spec 31). Device-local; 0/empty = off. ---
  int maxTradesDay = 0;
  double maxDailyLoss = 0;
  bool blockOnLimit = false;

  Slippage slippage = const Slippage('off');

  void _loadSlippage() {
    slippage = Slippage(
      prefs?.getString('tj_slippage_mode') ?? 'off',
      prefs?.getDouble('tj_slippage_custom') ?? 0,
    );
  }

  void setSlippage(String mode, double custom) {
    slippage = Slippage(mode, custom);
    prefs?.setString('tj_slippage_mode', mode);
    prefs?.setDouble('tj_slippage_custom', custom);
    notifyListeners();
  }

  void _loadDailyLimits() {
    maxTradesDay = prefs?.getInt('tj_lim_trades') ?? 0;
    maxDailyLoss = prefs?.getDouble('tj_lim_loss') ?? 0;
    blockOnLimit = prefs?.getBool('tj_lim_block') ?? false;
  }

  void setDailyLimits({int? trades, double? loss, bool? block}) {
    if (trades != null) {
      maxTradesDay = trades;
      prefs?.setInt('tj_lim_trades', trades);
    }
    if (loss != null) {
      maxDailyLoss = loss;
      prefs?.setDouble('tj_lim_loss', loss);
    }
    if (block != null) {
      blockOnLimit = block;
      prefs?.setBool('tj_lim_block', block);
    }
    notifyListeners();
  }

  int tradesToday() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return positions.where((p) {
      final d = DateTime.tryParse(p['opened_at']?.toString() ?? '')?.toLocal();
      return d != null && !d.isBefore(start);
    }).length;
  }

  double realizedToday() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    var sum = 0.0;
    for (final p in positions) {
      if (p['status'] != 'closed') continue;
      final d = DateTime.tryParse(p['closed_at']?.toString() ?? '')?.toLocal();
      if (d == null || d.isBefore(start)) continue;
      sum += (p['pnl'] as num?)?.toDouble() ?? 0;
    }
    return sum;
  }

  /// Null when inside limits; otherwise why a new trade should warn/block.
  String? limitWarning() {
    if (maxTradesDay > 0 && tradesToday() >= maxTradesDay) {
      return 'Max trades/day reached ($maxTradesDay)';
    }
    if (maxDailyLoss > 0 && realizedToday() <= -maxDailyLoss) {
      return 'Daily loss limit hit (today: ${money(realizedToday(), sign: true)})';
    }
    return null;
  }

  void setLimit(String tid, String key, double? value) {
    limits[tid] = {...(limits[tid] ?? {}), key: value};
    _saveLimits();
    notifyListeners();
  }

  Future<dynamic> rpc(String fn, Map<String, dynamic> args) async {
    final r = await http
        .post(
          Uri.parse('$sbUrl/rest/v1/rpc/$fn'),
          headers: {'apikey': sbKey, 'Content-Type': 'application/json'},
          body: jsonEncode(args),
        )
        .timeout(const Duration(seconds: 20));
    dynamic j;
    try {
      j = jsonDecode(r.body);
    } catch (_) {
      j = null;
    }
    if (r.statusCode >= 400) {
      final m = (j is Map && j['message'] != null)
          ? j['message'].toString()
          : 'Request failed';
      throw RpcException(m, m.toLowerCase().contains('bad pin'), r.statusCode);
    }
    return j;
  }

  bool _fetching = false;
  int _lastFallbackTry = 0;

  /// Recent bid ticks from the Swissquote stream. The chart builds its
  /// forming bar from these - the same stream that drives the live line -
  /// so the last candle and the line share one source.
  final TickBuffer _tickBuffer = TickBuffer();
  List<(int, double)> get liveTicks => List.unmodifiable(_tickBuffer.ticks);

  /// Automatic BUY/SELL signal boxes on the chart (user request Nov 13):
  /// drawn at strong support/resistance found in the real candles, fresh
  /// setup search after a break, daily correct/wrong count under the
  /// approved rule. Device-local history, no extra API calls.
  final SignalBoxManager signalBoxes = SignalBoxManager();

  /// His own FVG strategy (1H direction, 15m level, 1m entry, 1:2 target):
  /// signals, scoring and the daily correct/failed count. Device-local, no
  /// AI call - the conditions are price structure.
  final FvgSignalManager fvgSignals = FvgSignalManager();

  /// Signal boxes mapped for the chart painter: his FVG signals carry entry,
  /// stop and target, the support/resistance boxes are plain zones.
  List<SignalZone> get signalChartZones => [
    for (final r in fvgSignals.liveRecords)
      SignalZone(
        isBuy: r.signal.isBuy,
        low: r.signal.zone.bottom,
        high: r.signal.zone.top,
        entry: r.signal.entry,
        stop: r.signal.stopLoss,
        target: r.signal.takeProfit,
        tag: 'FVG',
      ),
    for (final b in signalBoxes.displayBoxes)
      SignalZone(isBuy: b.isBuy, low: b.low, high: b.high),
  ];

  /// FVG counter chip; null while there is nothing to report.
  (int, int)? get fvgChipStats {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!fvgSignals.hasAnythingToday(now)) return null;
    return fvgSignals.todayStats(now);
  }

  /// Daily correct/wrong chip; null while there is nothing to report.
  (int, int)? get signalChipStats {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!signalBoxes.hasAnythingToday(now)) return null;
    return signalBoxes.todayStats(now);
  }

  /// Signal-box scoring on the live tick stream: exact chronological
  /// ordering, persisted only when something changed.
  void _evaluateSignalTick() {
    final p = bid ?? price;
    final store = prefs;
    if (p == null || store == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (signalBoxes.onTick(nowMs, p)) {
      unawaited(signalBoxes.save(store));
    }
    if (fvgSignals.onTick(nowMs, p)) {
      unawaited(fvgSignals.save(store));
      notifyListeners();
    }
  }

  /// Candle-refresh hook for the signal boxes: catch-up scoring of live
  /// boxes against fresh candles. New boxes are NOT created here - zone
  /// qualification rides on the existing scheduled auto-trade decision
  /// and on the Advice button (the model answers inside its normal
  /// reply), so the feature adds no extra Groq requests. Syncs from
  /// prefs first because the background decision cycle may have added or
  /// resolved boxes while the UI was closed.
  Future<void> signalCandles(List<Candle> candles) async {
    final basis = chartBasis;
    final store = prefs;
    if (candles.isEmpty || basis == null || store == null) return;
    _lastSignalCandles = candles;
    // A manual refresh owns the box state while it runs.
    if (SignalPass.refreshing) return;
    await store.reload();
    await signalBoxes.load(store);
    if (signalBoxes.onCandles(
      candles,
      basis,
      DateTime.now().millisecondsSinceEpoch,
    )) {
      await signalBoxes.save(store);
    }
    // Automatic fresh-setup qualification (user request Nov 13, repair
    // approved Nov 16): runs whenever a direction slot is free and a
    // candidate exists, independent of AutoTrade/Advice gates. Deduped
    // across every qualification path; fire-and-forget so a chart
    // refresh never blocks on the model call.
    if (signalBoxes.needsSetup) {
      final epoch = SignalPass.epoch;
      unawaited(Future(() async {
        final added = await SignalPass.qualifyFreshSetup(
          store,
          signalBoxes,
          candles,
          basis,
          isCurrent: () => SignalPass.epoch == epoch,
        );
        if (added) {
          await signalBoxes.save(store);
          notifyListeners();
        }
      }));
    }
    // His FVG strategy runs on its own three timeframes (1H, 15m, 1m) and
    // throttles itself to one pass every five minutes, so this is cheap to
    // call on every chart refresh.
    unawaited(Future(() async {
      await FvgPass.run(store);
      await fvgSignals.load(store);
      notifyListeners();
    }));
    notifyListeners();
  }

  List<Candle> _lastSignalCandles = const [];

  /// Manual "Refresh signals" (chart Indicators menu, user request
  /// Nov 19): removes every live box and asks the model once for new
  /// setups at the current market. See [SignalPass.refresh].
  Future<String> refreshSignals() async {
    final store = prefs;
    final basis = chartBasis;
    if (store == null || basis == null || _lastSignalCandles.isEmpty) {
      return 'Chart data is not ready yet';
    }
    try {
      // His FVG signals go with the rest: refresh means a clean chart.
      if (fvgSignals.clearLive(DateTime.now().millisecondsSinceEpoch)) {
        await fvgSignals.save(store);
      }
      final r = await SignalPass.refresh(
        store,
        signalBoxes,
        _lastSignalCandles,
        basis,
      );
      await FvgPass.run(store, force: true);
      await fvgSignals.load(store);
      notifyListeners();
      return switch (r) {
        RefreshOutcome.busy => 'Refresh already running',
        RefreshOutcome.noData => 'Chart data is not ready yet',
        RefreshOutcome.added => 'Signals refreshed: new setup drawn',
        RefreshOutcome.clearedNoSetup =>
          'Old signals cleared. No new setup qualified right now',
        RefreshOutcome.noSetup => 'No new setup qualified right now',
      };
    } catch (_) {
      notifyListeners();
      return 'Refresh failed. Try again';
    }
  }

  /// Zones proposed for the next AI read (Advice button): one per free
  /// direction slot. The brain qualifies them inside its normal reply.
  List<DetectedZone> _pendingZones = const [];
  List<DetectedZone> zoneCandidatesFor(List<Candle> candles, double price) {
    if (candles.isEmpty || !signalBoxes.needsSetup) {
      _pendingZones = const [];
      return const [];
    }
    final c = signalBoxes.candidates(
      candles,
      price,
      DateTime.now().millisecondsSinceEpoch,
    );
    final buys = c.where((z) => z.isBuy);
    final sells = c.where((z) => !z.isBuy);
    _pendingZones = [
      if (buys.isNotEmpty) buys.first,
      if (sells.isNotEmpty) sells.first,
    ];
    return _pendingZones;
  }

  /// Draws the zones the brain qualified in its reply (Advice path).
  Future<void> applyZoneQualification(ZoneQualification? q) async {
    final store = prefs;
    final cands = _pendingZones;
    _pendingZones = const [];
    if (q == null || store == null || cands.isEmpty) return;
    var changed = false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final z in cands) {
      if ((z.isBuy && q.buyOk) || (!z.isBuy && q.sellOk)) {
        signalBoxes.addBox(z, nowMs);
        changed = true;
      }
    }
    if (changed) {
      await signalBoxes.save(store);
      notifyListeners();
    }
  }

  Future<void> fetchPrice() async {
    if (_fetching) return; // 1s cadence: never stack overlapping fetches
    _fetching = true;
    // Stage (c): primary source is the Swissquote public BBO feed with a
    // real bid/ask spread. Mid-only feeds remain as fallback.
    try {
      final q = await SwissquoteQuoteProvider().fetchQuote(Instrument.xauUsd);
      bid = q.bid;
      ask = q.ask;
      price = q.mid;
      priceAt = q.ts.millisecondsSinceEpoch;
      if (bid != null) _tickBuffer.add(DateTime.now(), bid!);
      priceOk = true;
      notifyListeners();
      OroBridge.noteQuote(prefs, bid, ask, priceAt);
      unawaited(evaluatePending());
      checkTpsl();
      _checkAlerts();
      _evaluateSignalTick();
      _fetching = false;
      return;
    } catch (_) {}
    // Fallback feeds are minute-granularity mid prices. At the 1s poll
    // cadence, retrying them every tick would hammer two free endpoints
    // for no fresher data, so run the fallback chain at most every 10s.
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastFallbackTry < 10000) {
      _fetching = false;
      return;
    }
    _lastFallbackTry = nowMs;
    Future<({double p, int t})?> trySource(int which) async {
      try {
        if (which == 0) {
          final r = await http
              .get(Uri.parse('https://api.gold-api.com/price/XAU'))
              .timeout(const Duration(seconds: 10));
          final j = jsonDecode(r.body);
          final p = (j['price'] as num).toDouble();
          final t =
              DateTime.tryParse(j['updatedAt']?.toString() ?? '')
                  ?.millisecondsSinceEpoch ??
              0;
          return (p: p, t: t);
        } else {
          final r = await http
              .get(Uri.parse('https://data-asg.goldprice.org/dbXRates/USD'))
              .timeout(const Duration(seconds: 10));
          final j = jsonDecode(r.body);
          final p = (j['items'][0]['xauPrice'] as num).toDouble();
          final rawAt = j['ts'];
          final t = rawAt is num ? rawAt.toInt() : 0;
          return (p: p, t: t);
        }
      } catch (_) {
        return null;
      }
    }

    for (final w in [0, 1]) {
      final q = await trySource(w);
      if (q != null && q.p.isFinite && q.p > 0) {
        price = q.p;
        bid = q.p;
        ask = q.p;
        priceAt = q.t;
        priceOk = true;
        notifyListeners();
        OroBridge.noteQuote(prefs, bid, ask, priceAt);
        unawaited(evaluatePending());
        checkTpsl();
        _checkAlerts();
        _evaluateSignalTick();
        _fetching = false;
        return;
      }
    }
    priceOk = false;
    notifyListeners();
    _fetching = false;
  }

  Future<void> refreshNotifUnread() async {
    final p = prefs;
    if (p == null) return;
    final n = NotificationLog.unread(p);
    if (n != notifUnread) {
      notifUnread = n;
      notifyListeners();
    }
  }

  Future<void> paperRefresh() async {
    if (!unlocked) return;
    if (demoMode) {
      accountRevision++;
      accountAt = DateTime.now().millisecondsSinceEpoch;
      await _persistDemo();
      notifyListeners();
      return;
    }
    try {
      final s = await rpc('paper_state', {'p': ''});
      starting = (s['starting'] as num).toDouble();
      balance = (s['balance'] as num).toDouble();
      positions = List<Map<String, dynamic>>.from(
        s['positions'] as List? ?? [],
      );
      try {
        await ExecutionLedger.reconcile(positions);
        uncertainCloses = await ExecutionLedger.pendingCount();
      } catch (_) {}
      accountRevision++;
      accountAt = DateTime.now().millisecondsSinceEpoch;
      notifyListeners();
      // Stage (d): device-local cache so the app opens with last-known
      // state while offline; the network refresh above always wins.
      prefs?.setString(
        'tj_paper_cache',
        jsonEncode({
          'accountAt': DateTime.now().millisecondsSinceEpoch,
          'starting': starting,
          'balance': balance,
          'positions': positions,
        }),
      );
      OroBridge.notePaper(prefs);
      // Keep the background worker's position set in sync so a position
      // closed manually in the app is not later misreported as TP/SL.
      prefs?.setString(
        'tj_bg_positions',
        jsonEncode(
          positions
              .map(
                (p) => {
                  'id': p['id'],
                  'status': p['status'],
                  'direction': p['direction'],
                  'qty': p['qty'],
                  'tp': p['tp'],
                  'sl': p['sl'],
                },
              )
              .toList(),
        ),
      );
      // v15 "always watching" (spec 35): native foreground service keeps the
      // process alive while positions are open so the background TP/SL and
      // price-alert checks survive OEM task-killers. Checking itself stays
      // in the existing worker; this only shows the persistent notification.
      WatchService.sync(positions.where((p) => p['status'] == 'open').length);
    } on RpcException catch (e) {
      if (e.badPin) {
        await prefs?.remove('tj_pin');
        await activateDemoAccount();
      }
    } catch (_) {}
  }

  Future<void> refreshTrades() async {
    if (!unlocked) return;
    if (demoMode) {
      notifyListeners();
      return;
    }
    try {
      final list = await rpc('j_list', {'p': ''});
      trades = List<Map<String, dynamic>>.from(list as List)
          .map(decodeJournal)
          .toList();
      notifyListeners();
    } on RpcException catch (e) {
      if (e.badPin) {
        await prefs?.remove('tj_pin');
        await activateDemoAccount();
      }
    } catch (_) {}
  }

  double? livePnl(Map<String, dynamic> t) {
    if (!priceOk || price == null) return null;
    final entry = (t['entry'] as num).toDouble();
    final qty = (t['qty'] as num).toDouble();
    final dirStr = t['direction'] == 'buy' ? 'buy' : 'sell';
    final dir = t['direction'] == 'buy' ? 1.0 : -1.0;
    final mark = exitSidePrice(
      dirStr,
    ); // a buy is sold at bid, a sell bought back at ask
    if (mark == null) return null;
    return (mark - entry) * dir * qty;
  }

  double? movePct(Map<String, dynamic> t) {
    if (!priceOk || price == null) return null;
    final entry = (t['entry'] as num).toDouble();
    final dirStr = t['direction'] == 'buy' ? 'buy' : 'sell';
    final dir = t['direction'] == 'buy' ? 1.0 : -1.0;
    final mark = exitSidePrice(dirStr);
    if (mark == null) return null;
    return (mark - entry) / entry * 100 * dir;
  }

  double floatPnl() {
    double sum = 0;
    for (final t in positions.where((t) => t['status'] == 'open')) {
      sum += livePnl(t) ?? 0;
    }
    return sum;
  }

  Future<String?> openPaper(
    String dir,
    double qty,
    double? tp,
    double? sl,
  ) async {
    if (!unlocked) return 'Paper account not connected.';
    if (!priceFresh) {
      return marketClosedMessage() ??
          'No fresh live price - cannot open right now.';
    }
    final warn = limitWarning();
    if (warn != null && blockOnLimit) {
      return '$warn - new trades blocked (Daily limits)';
    }
    if (!['buy', 'sell'].contains(dir) || !qty.isFinite || qty <= 0)
      return 'Enter a valid side and positive size.';
    if (openingPaper)
      return 'Another paper order is being checked. Wait for its result.';
    openingPaper = true;
    try {
      final before = accountRevision;
      await paperRefresh();
      if (!unlocked || accountRevision == before)
        return 'Could not refresh the paper account. No order submitted.';
      final px = entrySidePrice(dir);
      if (px == null || !priceFresh)
        return 'No fresh live bid/ask - cannot open right now.';
      final marginError = PaperMargin.guard(
        free: estimatedFreeMargin,
        price: px,
        qty: qty,
      );
      if (marginError != null) return marginError;
      final protectionError = validateProtection(dir, px, tp, sl);
      if (protectionError != null) return protectionError;
      if (demoMode) {
        positions = [
          {
            'id': 'demo-${DateTime.now().millisecondsSinceEpoch}',
            'direction': dir,
            'entry': px,
            'qty': qty,
            'tp': tp,
            'sl': sl,
            'pnl': null,
            'exit': null,
            'status': 'open',
            'opened_at': DateTime.now().toIso8601String(),
            'closed_at': null,
            'reason': null,
          },
          ...positions,
        ];
        accountRevision++;
        await _persistDemo();
        notifyListeners();
        return null;
      }
      await rpc('paper_open', {
        'p': '',
        'd': dir,
        'price': px,
        'q': qty,
        'target': tp,
        'stop': sl,
      });
      UsageReporter.report('trade_opened', {'src': 'manual'});
      await paperRefresh();
      return null;
    } on RpcException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not open trade';
    } finally {
      openingPaper = false;
    }
  }

  Future<String?> closePaper(Map<String, dynamic> t, {String? reason}) async {
    if (!unlocked) return 'Paper account not connected.';
    final id = t['id'].toString();
    if (closing.contains(id)) return null;
    if (!priceFresh) {
      return marketClosedMessage() ?? 'No fresh live price - try Refresh';
    }
    final px = exitSidePrice(t['direction'] == 'buy' ? 'buy' : 'sell');
    if (px == null) return 'No fresh live price - try Refresh';
    if (demoMode) {
      final dirSign = t['direction'] == 'buy' ? 1.0 : -1.0;
      final entry = (t['entry'] as num).toDouble();
      final qty = (t['qty'] as num).toDouble();
      final pnl = (px - entry) * dirSign * qty;
      positions = [
        for (final p in positions)
          if (p['id'].toString() == id)
            {
              ...p,
              'status': 'closed',
              'exit': px,
              'pnl': pnl,
              'closed_at': DateTime.now().toIso8601String(),
              'reason': reason ?? 'Manual close',
            }
          else
            p,
      ];
      balance += pnl;
      accountRevision++;
      await _persistDemo();
      notifyListeners();
      // One close, one notification: claim it before posting so the
      // background worker cannot report the same close again (his report,
      // 24 Dec 2026: one TP close, two notifications).
      final claimed =
          prefs == null || await claimCloseNotification(prefs!, id, reason);
      if (claimed && (reason == 'TP hit' || reason == 'SL hit')) {
        showForegroundNotification(
          reason == 'TP hit' ? 'Take Profit' : 'Stop Loss Hit',
          closeNotificationText(
            direction: t['direction'] == 'buy' ? 'Buy' : 'Sell',
            qty: 'x${(t['qty'] as num?)?.toStringAsFixed(2) ?? '?'}',
            fill: px,
            pnl: pnl,
            reason: reason,
          ),
        );
      }
      return 'closed:${money(pnl, sign: true)}';
    }
    try {
      if (!await ExecutionLedger.claim(
        id,
        priceAt,
        px,
        reason ?? 'Manual close',
      )) {
        return 'A close was already submitted. Refresh to confirm; no duplicate sent.';
      }
    } catch (_) {
      return 'Execution safety storage unavailable. No close submitted.';
    }
    closing.add(id);
    notifyListeners();
    try {
      final r = await rpc('paper_close', {
        'p': '',
        'tid': t['id'],
        'price': px,
        'why': reason ?? 'Manual close',
      });
      // Read back authoritative state before reporting execution success.
      await paperRefresh();
      if (!positions.any(
        (p) => p['id'].toString() == id && p['status'] == 'closed',
      )) {
        closing.remove(id);
        uncertainCloses = await ExecutionLedger.pendingCount();
        notifyListeners();
        return 'Close outcome unconfirmed. Refresh; no duplicate will be submitted.';
      }
      UsageReporter.report('trade_closed', {'src': 'manual'});
      closing.remove(id);
      // Dedupe with the background worker: it must not re-notify this close.
      final claimed =
          prefs == null || await claimCloseNotification(prefs!, id, reason);
      await paperRefresh();
      final pnl = (r is Map && r['pnl'] != null)
          ? (r['pnl'] as num).toDouble()
          : null;
      // Auto TP/SL closes happen silently otherwise: no banner, and
      // paperRefresh() syncs the worker's position set so the background
      // path never reports them either. Post a system notification.
      if (claimed && (reason == 'TP hit' || reason == 'SL hit')) {
        showForegroundNotification(
          reason == 'TP hit' ? 'Take Profit' : 'Stop Loss Hit',
          closeNotificationText(
            direction: t['direction'] == 'buy' ? 'Buy' : 'Sell',
            qty: 'x${(t['qty'] as num?)?.toStringAsFixed(2) ?? '?'}',
            fill: px,
            pnl: pnl,
            reason: reason,
          ),
        );
      }
      return pnl != null ? 'closed:${money(pnl, sign: true)}' : 'closed';
    } catch (e) {
      closing.remove(id);
      notifyListeners();
      if (e is RpcException &&
          e.status != null &&
          e.status! >= 400 &&
          e.status! < 500) {
        await ExecutionLedger.rejected(id);
        return e.message;
      }
      uncertainCloses++;
      return 'Close outcome unconfirmed. Refresh; no automatic retry will be sent.';
    }
  }

  void checkTpsl() {
    if (!priceFresh || !unlocked || serverProtection) return;
    for (final t in positions.where((t) => t['status'] == 'open')) {
      final mark = exitSidePrice(t['direction']);
      if (mark == null) continue;
      final reason = protectionTrigger(
        t['direction'],
        mark,
        effectiveLimit(t, 'tp'),
        effectiveLimit(t, 'sl'),
      );
      if (reason != null) unawaited(closePaper(t, reason: reason));
    }
  }

  Future<String?> saveTrade(Map<String, dynamic> t) async {
    if (demoMode) {
      final id = t['id']?.toString();
      trades = [t, ...trades.where((e) => e['id']?.toString() != id)];
      await _persistDemo();
      notifyListeners();
      return null;
    }
    try {
      await rpc('j_save', {'p': '', 't': encodeJournal(t)});
      await refreshTrades();
      return null;
    } on RpcException catch (e) {
      return e.badPin
          ? 'Paper account session expired. Restart the app.'
          : 'Could not save: ${e.message}';
    } catch (_) {
      return 'Could not save';
    }
  }

  Future<String?> deleteTrade(Map<String, dynamic> t) async {
    if (demoMode) {
      trades = trades
          .where((e) => e['id']?.toString() != t['id']?.toString())
          .toList();
      await _persistDemo();
      notifyListeners();
      return null;
    }
    try {
      await rpc('j_delete', {'p': '', 'tid': t['id']});
      await refreshTrades();
      return null;
    } catch (_) {
      return 'Could not delete';
    }
  }

  /// Edit the CURRENT paper balance (Oro request). Uses the additive
  /// paper_set_balance RPC; the backend guards by PIN and range.
  Future<String?> setBalance(double a) async {
    if (demoMode) {
      balance = a;
      await _persistDemo();
      notifyListeners();
      return null;
    }
    try {
      await rpc('paper_set_balance', {'p': '', 'amount': a});
      await paperRefresh();
      return null;
    } catch (_) {
      return 'Could not update';
    }
  }

  Future<String?> setStarting(double a) async {
    if (demoMode) {
      starting = a;
      await _persistDemo();
      notifyListeners();
      return null;
    }
    try {
      await rpc('paper_balance', {'p': '', 'amount': a});
      await paperRefresh();
      return null;
    } catch (_) {
      return 'Could not update';
    }
  }

  Future<String?> resetPaper(double a) async {
    if (demoMode) {
      starting = a;
      balance = a;
      positions = [];
      accountRevision++;
      await _persistDemo();
      notifyListeners();
      return null;
    }
    try {
      await rpc('paper_reset', {'p': '', 'amount': a});
      await paperRefresh();
      return null;
    } catch (_) {
      return 'Could not reset';
    }
  }

  List<({double pnl, DateTime at})> allClosed() {
    final out = <({double pnl, DateTime at})>[];
    for (final t in trades) {
      if (t['pnl'] != null) {
        out.add((
          pnl: (t['pnl'] as num).toDouble(),
          at:
              DateTime.tryParse(t['traded_at']?.toString() ?? '') ??
              DateTime.now(),
        ));
      }
    }
    for (final t in positions) {
      if (t['status'] == 'closed' && t['pnl'] != null) {
        out.add((
          pnl: (t['pnl'] as num).toDouble(),
          at:
              DateTime.tryParse(t['closed_at']?.toString() ?? '') ??
              DateTime.now(),
        ));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }
}

ThemeData buildAppTheme() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'Inter',
  scaffoldBackgroundColor: cBg,
  colorScheme: const ColorScheme.dark(
    surface: cCard,
    primary: cAccent,
    secondary: cAccent,
    error: cRed,
    onSurface: Colors.white,
    onPrimary: Color(0xFF0E0F15),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: cBg,
    elevation: 0,
    centerTitle: false,
    titleTextStyle: TextStyle(
      color: Colors.white,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    ),
  ),
  cardColor: cCard,
  cardTheme: CardThemeData(
    color: cCard,
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
  ),
  dividerColor: cBorder,
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: const Color(0xFF0D1526),
    indicatorColor: cAccent.withValues(alpha: 0.16),
    labelTextStyle: WidgetStateProperty.resolveWith(
      (states) => TextStyle(
        fontSize: 11,
        color: states.contains(WidgetState.selected) ? cAccent : cDim,
        fontWeight: states.contains(WidgetState.selected)
            ? FontWeight.w600
            : FontWeight.normal,
      ),
    ),
    iconTheme: WidgetStateProperty.resolveWith(
      (states) => IconThemeData(
        color: states.contains(WidgetState.selected) ? cAccent : cDim,
      ),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: cAccent,
      foregroundColor: const Color(0xFF0D1526),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: cCard,
    selectedColor: cAccent.withValues(alpha: 0.18),
    side: const BorderSide(color: cBorder),
    labelStyle: const TextStyle(color: Colors.white, fontSize: 12),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: cCard,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: cBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: cBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: cAccent),
    ),
  ),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await UserApiKeys.load();
  // Local notifications + background TP/SL / alert checks (Oro request).
  // Android WorkManager minimum cadence is ~15 min; failures degrade silently.
  try {
    await initNotifications();
  } catch (_) {}
  runApp(const SonaApp());
}

class SonaApp extends StatelessWidget {
  const SonaApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sona',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      // His ask, 24 Dec 2026: all text a bit smaller, consistently. One scaler
      // at the root covers every screen and keeps the system's own text-size
      // setting underneath it.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: SonaTextScale(mq.textScaler)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const Root(),
    );
  }
}

class Root extends StatefulWidget {
  final AppState? testApp;
  final CandleLoader? candleLoaderOverride;
  const Root({super.key, this.testApp, this.candleLoaderOverride});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> with WidgetsBindingObserver {
  late final AppState app = widget.testApp ?? AppState();
  int tab = 0;
  final tradeKey = GlobalKey<_TradeTabState>();

  // Friday paper orders: Friday parks one confirmed order in the bridge
  // provider and opens Sona; Sona runs it through its own openPaper /
  // closePaper and then hands the screen back to Friday.
  static const _fridayChannel = MethodChannel('oro/friday');
  FridayOrders? _fridayOrders;

  Future<void> _runFridayOrder() async {
    for (var i = 0; i < 40 && app.prefs == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    final prefs = app.prefs;
    if (prefs == null || !mounted) return;
    _fridayOrders ??= FridayOrders(prefs, _AppPaperDesk(app));
    if (await _fridayOrders!.processPending()) {
      try {
        await _fridayChannel.invokeMethod<void>('done');
      } catch (_) {}
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.testApp == null) {
      app.init();
      _fridayChannel.setMethodCallHandler((call) async {
        if (call.method == 'order') unawaited(_runFridayOrder());
        return null;
      });
      unawaited(_runFridayOrder());
      // In-app self-update: check the latest GitHub release once per few
      // hours and prompt with release notes + in-app APK download.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) maybePromptUpdate(context);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      app.fetchPrice();
      app.paperRefresh();
      if (widget.testApp == null) unawaited(_runFridayOrder());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: IndexedStack(
                    index: tab,
                    children: [
                      HomeTab(app: app, goTab: _goTab),
                      MarketsTab(app: app, goTab: _goTab),
                      Column(
                        children: [
                          XmTopBar(app: app, balancePill: true, brand: true),
                          Expanded(
                            child: TradeTab(
                              key: tradeKey,
                              app: app,
                              candleLoaderOverride: widget.candleLoaderOverride,
                            ),
                          ),
                        ],
                      ),
                      TradesTab(app: app, goTab: _goTab),
                      MoreTab(
                        app: app,
                        goTab: _goTab,
                        onExplainChart: () {
                          _goTab(2);
                          tradeKey.currentState?.explainChart();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: _xmBottomNav(),
        );
      },
    );
  }

  void _goTab(int i) {
    setState(() => tab = i);
    if (i == 0 || i == 2 || i == 3) app.paperRefresh();
    if (i == 3) app.refreshTrades();
  }

  /// Orion dock (approved preview): floating translucent pill, the active
  /// tab a violet pill with a soft shadow, Home / Markets / Trade /
  /// Portfolio / More.
  Widget _xmBottomNav() {
    const items = <(IconData, String)>[
      (Icons.home_outlined, 'Home'),
      (Icons.insert_chart_outlined, 'Markets'),
      (Icons.candlestick_chart_outlined, 'Trade'),
      (Icons.work_outline, 'Portfolio'),
      (Icons.grid_view, 'More'),
    ];
    final openCount = app.positions.where((t) => t['status'] == 'open').length;
    return Container(
      color: cBg,
      child: SafeArea(
        top: false,
        child: OrionDock(
          items: items,
          selected: tab,
          onTap: _goTab,
          badges: {3: openCount},
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// XM360-style shell (approved redesign): Home / Markets / Trade / Portfolio /
// More. Existing feature widgets (TradeTab, PositionsTab, AiTab, StatsTab,
// AddTab, StrategiesScreen, settings, learn) are reused unchanged inside
// this shell; only navigation and presentation changed.
// ---------------------------------------------------------------------------

const cPill = Color(0xFF1F2231);
const cSellA = Color(0xFFFF5A6E);
const cSellB = Color(0xFFFF5A6E);
const cBuyA = Color(0xFF35D07F);
const cBuyB = Color(0xFF35D07F);
const cGold = Color(0xFFF5C242);
const xmPill = Color(0xFF1E293F);

void xmPush(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

Widget xmCoin([double size = 34]) => Container(
  width: size,
  height: size,
  decoration: const BoxDecoration(
    shape: BoxShape.circle,
    gradient: RadialGradient(
      center: Alignment(-0.4, -0.4),
      colors: [Color(0xFFFFE29A), cGold],
    ),
  ),
  alignment: Alignment.center,
  child: Text(
    'Au',
    style: TextStyle(
      color: const Color(0xFF7A5200),
      fontWeight: FontWeight.w900,
      fontSize: size * 0.38,
    ),
  ),
);

/// XM top bar: big title (Home/More) or balance pill (Markets/Trade/
/// Portfolio) on the left, bell / wallet / profile icons on the right.
class XmTopBar extends StatelessWidget {
  final AppState app;
  final String? title;
  final bool balancePill;

  /// Orion header: gradient logo tile, "Sona" and the preview's subtitle line.
  final bool brand;
  const XmTopBar({
    super.key,
    required this.app,
    this.title,
    this.balancePill = false,
    this.brand = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 10, 2),
      child: Row(
        children: [
          if (brand) ...[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: const LinearGradient(
                  colors: [O.primary, O.gold],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x597478F8),
                    blurRadius: 16,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.candlestick_chart,
                size: 22,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Sona',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: O.on,
                    ),
                  ),
                  // Narrow phones and large text sizes were cutting this
                  // line at "· journa". Scale it down instead of clipping.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Gold paper trading · journal',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: O.onDim,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!brand && balancePill)
            Container(
              padding: const EdgeInsets.fromLTRB(7, 6, 13, 6),
              decoration: BoxDecoration(
                color: O.surface2,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: O.outline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: O.primary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'P',
                      style: TextStyle(
                        color: O.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    money(app.balance),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.keyboard_arrow_down, size: 18, color: cDim),
                ],
              ),
            )
          else if (!brand)
            Text(
              title ?? '',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: O.on,
              ),
            ),
          const Spacer(),
          _OrionIconButton(
            tooltip: 'Notification history',
            unread: app.notifUnread,
            icon: Icons.notifications_none,
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const NotificationHistoryScreen(),
                ),
              );
              app.refreshNotifUnread();
            },
          ),
          _OrionIconButton(
            tooltip: 'Settings',
            icon: app.unlocked
                ? Icons.account_circle
                : Icons.account_circle_outlined,
            onTap: () => xmPush(context, SonaSettingsScreen(app: app)),
          ),
        ],
      ),
    );
  }
}

/// Round icon button from the approved preview (`.ibtn`): 40px, surface2
/// fill, outline border.
class _OrionIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final int unread;
  final VoidCallback onTap;
  const _OrionIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.unread = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: O.surface2,
              shape: BoxShape.circle,
              border: Border.all(color: O.outline),
            ),
            // His ask, 24 Dec 2026: the bell sits in the middle of the circle,
            // and the count rides the ring at the top right instead of sitting
            // on top of the bell.
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 19, color: O.on),
                if (unread > 0)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: _UnreadPill(count: unread),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The unread count on the bell button: small, round for one digit and a pill
/// for two, sitting on the ring at the top right. The border is the button's
/// own fill so the pill reads as riding the ring, not floating over the bell.
class _UnreadPill extends StatelessWidget {
  final int count;
  const _UnreadPill({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 16,
      constraints: const BoxConstraints(minWidth: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: O.red,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: O.surface2, width: 1.5),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          height: 1.0,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}


/// White-selected XM pill row.
class XmPills extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onTap;
  const XmPills({
    super.key,
    required this.labels,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 9),
            GestureDetector(
              onTap: () => onTap(i),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: i == selected ? O.surface3 : O.surface2,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: i == selected ? O.outline : O.outline,
                  ),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    color: i == selected ? O.on : O.onDim,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Widget xmSectionTitle(String title, {VoidCallback? onTap}) => Padding(
  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
  child: GestureDetector(
    onTap: onTap,
    child: Row(
      children: [
        // Approved preview `.lbl`: 11px uppercase, letterspaced, dim.
        Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: O.onDim,
          ),
        ),
        const Spacer(),
        if (onTap != null)
          const Icon(Icons.chevron_right, color: cDim, size: 22),
      ],
    ),
  ),
);

Widget xmPromo(String title, String body, IconData icon) => Container(
  margin: const EdgeInsets.fromLTRB(18, 12, 18, 0),
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    gradient: const LinearGradient(
      colors: [Color(0xFF2A0A5E), Color(0xFF4B0F9E)],
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
    ),
    borderRadius: BorderRadius.circular(22),
  ),
  child: Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 9),
            Text(
              body,
              style: const TextStyle(
                color: Color(0xFFE6DEF7),
                fontSize: 14,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 12),
      Icon(icon, size: 56, color: cGold),
    ],
  ),
);

/// More-tab tile: flat card, black rounded icon square, label below.
class XmTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  final bool isNew;
  const XmTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
    this.isNew = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 12),
            decoration: BoxDecoration(
              color: O.surface,
              borderRadius: BorderRadius.circular(O.rL),
              border: Border.all(color: O.outline),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: O.surface2,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon, color: iconColor, size: 29),
                ),
                const SizedBox(height: 12),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            ),
          ),
          if (isNew)
            Positioned(
              top: -9,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF2E4D),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Text(
                    'NEW',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Widget xmTileGrid(List<Widget> tiles) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 18),
  child: GridView.count(
    crossAxisCount: 3,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 10,
    crossAxisSpacing: 10,
    childAspectRatio: 0.84,
    children: tiles,
  ),
);

Widget xmPage(String title, Widget body) => Scaffold(
  appBar: AppBar(title: Text(title)),
  body: SafeArea(child: body),
);

// ---------------------------------------------------------------- Home tab
class HomeTab extends StatelessWidget {
  final AppState app;
  final ValueChanged<int> goTab;
  const HomeTab({super.key, required this.app, required this.goTab});

  Widget _shortcut(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: const BoxDecoration(
              color: cCard,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(height: 9),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Color(0xFFDBE4F2)),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final openCount = app.positions.where((t) => t['status'] == 'open').length;
    final pnlToday = app.realizedToday();
    return Column(
      children: [
        XmTopBar(app: app, title: 'Sona', brand: true),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    // Approved preview `.hero`: primary-dim to surface at
                    // 140deg, not the old magenta-to-blue XM360 banner.
                    gradient: const LinearGradient(
                      colors: [O.primaryDim, O.surface],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(color: O.outline),
                    borderRadius: BorderRadius.circular(O.rXl),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(8, 7, 14, 7),
                                decoration: BoxDecoration(
                                  color: cPill.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Row(
                                  children: [
                                    xmCoin(30),
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text(
                                        'Sona Paper  #1001',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.keyboard_arrow_down,
                                      size: 18,
                                      color: cDim,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: () => xmPush(
                              context,
                              xmPage('Add trade', AddTab(app: app)),
                            ),
                            child: Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: cPill.withValues(alpha: 0.75),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.add, size: 26),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _tag('Paper'),
                          const SizedBox(width: 9),
                          _tag('Gold · XAU/USD'),
                        ],
                      ),
                      const SizedBox(height: 13),
                      // Shrink to fit so a large balance (1,234,567.89) shows
                      // in full on a narrow phone instead of being clipped.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          money(app.balance),
                          style: const TextStyle(
                            fontSize: 50,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${money(pnlToday, sign: true)} today',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _whiteBtn(
                              Icons.tune,
                              'Manage',
                              () =>
                                  xmPush(context, SonaSettingsScreen(app: app)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _whiteBtn(
                              Icons.arrow_upward,
                              'Add Funds',
                              () => goTab(3),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
                  child: Row(
                    children: [
                      _shortcut(
                        context,
                        Icons.candlestick_chart_outlined,
                        'FVG Signal',
                        () => goTab(2),
                      ),
                      _shortcut(
                        context,
                        Icons.smart_toy_outlined,
                        'AI',
                        () => goTab(4),
                      ),
                      _shortcut(
                        context,
                        Icons.emoji_events_outlined,
                        'Strategies',
                        () => xmPush(context, StrategiesScreen(app: app)),
                      ),
                      _shortcut(
                        context,
                        Icons.notifications_none,
                        'Alerts',
                        () =>
                            xmPush(context, const NotificationHistoryScreen()),
                      ),
                    ],
                  ),
                ),
                xmPromo(
                  'FVG Strategy',
                  'Bigger FVGs at key levels. 5m close confirmation only.',
                  Icons.emoji_events,
                ),
                xmSectionTitle('Portfolio', onTap: () => goTab(3)),
                GestureDetector(
                  onTap: () => goTab(3),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 18),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: cCard,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Text(
                          openCount == 0
                              ? 'No open trades'
                              : '$openCount open position${openCount == 1 ? '' : 's'}',
                          style: const TextStyle(color: cDim, fontSize: 15),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'P/L today ${money(pnlToday, sign: true)}',
                          style: TextStyle(
                            color: cls(pnlToday),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tag(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.75),
        width: 1.4,
      ),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
    ),
  );

  Widget _whiteBtn(IconData icon, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: cBg, size: 19),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: cBg,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      );
}

// ------------------------------------------------------------- Markets tab
class MarketsTab extends StatefulWidget {
  final AppState app;
  final ValueChanged<int> goTab;
  const MarketsTab({super.key, required this.app, required this.goTab});
  @override
  State<MarketsTab> createState() => _MarketsTabState();
}

class _MarketsTabState extends State<MarketsTab> {
  int _pill = 0;
  bool _searching = false;
  String _query = '';

  AppState get app => widget.app;

  Widget _row(
    String name,
    String sub,
    String price,
    String pct,
    Color pctColor,
    Color badge,
    String badgeText,
  ) {
    if (_query.isNotEmpty &&
        !name.toLowerCase().contains(_query.toLowerCase())) {
      return const SizedBox.shrink();
    }
    return GestureDetector(
      onTap: () => widget.goTab(2),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: cPill)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              height: 34,
              child: Stack(
                children: [
                  xmCoin(34),
                  Positioned(
                    left: 20,
                    top: 3,
                    child: Container(
                      width: 27,
                      height: 27,
                      decoration: BoxDecoration(
                        color: badge,
                        shape: BoxShape.circle,
                        border: Border.all(color: cBg, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        badgeText,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: cDim, fontSize: 13),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  price,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(pct, style: TextStyle(color: pctColor, fontSize: 13)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = app.priceOk;
    return Column(
      children: [
        XmTopBar(app: app, balancePill: true, brand: true),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 10, 2),
          child: Row(
            children: [
              const Text(
                'Markets',
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Search',
                icon: const Icon(
                  Icons.search,
                  color: Color(0xFFAEB9CC),
                  size: 27,
                ),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _query = '';
                }),
              ),
            ],
          ),
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search instruments',
                prefixIcon: Icon(Icons.search, color: cDim),
              ),
            ),
          ),
        XmPills(
          labels: const ['Gold', 'My Watchlist', 'Sessions'],
          selected: _pill,
          onTap: (i) => setState(() => _pill = i),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
            child: _pill == 2
                ? const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [SizedBox(height: 10), SessionsStrip()],
                  )
                : OrionCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                    children: [
                      _row(
                        'GOLD',
                        'Gold vs US Dollar',
                        live ? fmt(app.chartBasis) : '--',
                        live ? 'Live' : 'Offline',
                        live ? cGreen : cDim,
                        const Color(0xFF2563EB),
                        r'$',
                      ),
                      _row(
                        'GOLD · Bid',
                        'Sell price',
                        app.bid == null ? '--' : fmt(app.bid),
                        'SELL',
                        cRed,
                        cSellB,
                        'S',
                      ),
                      _row(
                        'GOLD · Ask',
                        'Buy price',
                        app.ask == null ? '--' : fmt(app.ask),
                        'BUY',
                        cGreen,
                        cBuyB,
                        'B',
                      ),
                      _row(
                        'Spread',
                        'Ask minus bid, USD/oz',
                        app.spread == null ? '--' : fmt(app.spread),
                        app.priceFresh ? 'Fresh quote' : 'Stale',
                        app.priceFresh ? cGreen : cDim,
                        const Color(0xFF0D9488),
                        'F',
                      ),
                      const SizedBox(height: 10),
                      const SessionsStrip(),
                    ],
                  ),
                  ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------- Portfolio (Trades) tab
class TradesTab extends StatelessWidget {
  final AppState app;
  final ValueChanged<int> goTab;
  const TradesTab({super.key, required this.app, required this.goTab});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        XmTopBar(app: app, balancePill: true),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 10, 0),
          child: Row(
            children: [
              const Text(
                'Trades',
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.tune, color: Color(0xFFAEB9CC)),
                onPressed: () => xmPush(context, SonaSettingsScreen(app: app)),
              ),
            ],
          ),
        ),
        Expanded(
          child: PositionsTab(app: app, onOpenPosition: () => goTab(2)),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- More tab
class MoreTab extends StatefulWidget {
  final AppState app;
  final ValueChanged<int> goTab;
  final VoidCallback onExplainChart;
  const MoreTab({
    super.key,
    required this.app,
    required this.goTab,
    required this.onExplainChart,
  });
  @override
  State<MoreTab> createState() => _MoreTabState();
}

class _MoreTabState extends State<MoreTab> {
  int _pill = 0;
  AppState get app => widget.app;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        XmTopBar(app: app, title: 'More', brand: true),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                xmPromo(
                  'FVG Strategy',
                  'Bigger FVGs at key levels. 5m close confirmation only.',
                  Icons.emoji_events,
                ),
                const SizedBox(height: 12),
                XmPills(
                  labels: const ['Popular', 'Rewards', 'Tools', 'Education'],
                  selected: _pill,
                  onTap: (i) => setState(() => _pill = i),
                ),
                xmSectionTitle('Popular'),
                xmTileGrid([
                  XmTile(
                    icon: Icons.bar_chart,
                    iconColor: const Color(0xFFFF9A7A),
                    label: 'Stats',
                    isNew: true,
                    onTap: () =>
                        xmPush(context, xmPage('Stats', StatsTab(app: app))),
                  ),
                  XmTile(
                    icon: Icons.copy_all_outlined,
                    iconColor: const Color(0xFF5EB1FF),
                    label: 'Strategies',
                    onTap: () => xmPush(context, StrategiesScreen(app: app)),
                  ),
                  XmTile(
                    icon: Icons.emoji_events_outlined,
                    iconColor: const Color(0xFF5EB1FF),
                    label: 'Competitions',
                    onTap: () => xmPush(context, const LearnScreen()),
                  ),
                ]),
                xmSectionTitle('AI'),
                // Existing AI tab, embedded in More exactly as approved:
                // chart advice, auto-trade, Think now, API settings, log.
                AiTab(app: app, onExplainChart: widget.onExplainChart),
                xmSectionTitle('Tools'),
                xmTileGrid([
                  XmTile(
                    icon: Icons.article_outlined,
                    iconColor: const Color(0xFFF06BD8),
                    label: 'News',
                    onTap: () => xmPush(context, const LearnScreen()),
                  ),
                  XmTile(
                    icon: Icons.insights,
                    iconColor: const Color(0xFFF06BD8),
                    label: 'Analysis',
                    onTap: () =>
                        xmPush(context, xmPage('Stats', StatsTab(app: app))),
                  ),
                  XmTile(
                    icon: Icons.date_range_outlined,
                    iconColor: const Color(0xFFF06BD8),
                    label: 'Economic Cal.',
                    onTap: () => widget.goTab(1),
                  ),
                  XmTile(
                    icon: Icons.add_circle_outline,
                    iconColor: cGreen,
                    label: 'Add Trade',
                    onTap: () =>
                        xmPush(context, xmPage('Add trade', AddTab(app: app))),
                  ),
                  XmTile(
                    icon: Icons.smart_toy_outlined,
                    iconColor: const Color(0xFF2DD4BF),
                    label: 'AI Brain',
                    onTap: () => widget.goTab(4),
                  ),
                  XmTile(
                    icon: Icons.settings_outlined,
                    iconColor: cDim,
                    label: 'Settings',
                    onTap: () => xmPush(context, SonaSettingsScreen(app: app)),
                  ),
                ]),
                xmSectionTitle('Education'),
                xmTileGrid([
                  XmTile(
                    icon: Icons.school_outlined,
                    iconColor: const Color(0xFFC084FC),
                    label: 'Learn',
                    onTap: () => xmPush(context, const LearnScreen()),
                  ),
                  XmTile(
                    icon: Icons.candlestick_chart_outlined,
                    iconColor: const Color(0xFF5EB1FF),
                    label: 'Trade',
                    onTap: () => widget.goTab(2),
                  ),
                  XmTile(
                    icon: Icons.work_outline,
                    iconColor: cGold,
                    label: 'Portfolio',
                    onTap: () => widget.goTab(3),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
