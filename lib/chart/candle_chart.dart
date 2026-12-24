import 'dart:async';
import 'dart:io' show Platform;
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../analysis.dart';
import '../market_data/models.dart';
import 'indicators.dart';
import '../strategy.dart' as strat;
import 'chart_tools.dart';
import 'session_levels.dart';

part 'candle_painter.dart';
part 'candle_fullscreen.dart';

/// Chart selection persisted from Sona Settings (user request: interval
/// and range pickers live in Settings, not on the chart card).
const kChartModePref = 'sona_chart_mode'; // 'candles' or 'range'
const kChartIntervalPref = 'sona_chart_interval'; // e.g. '15min'
const kChartRangePref = 'sona_chart_range'; // e.g. 'range:1D'
const kChartSelectionRevPref = 'sona_chart_selection_rev';

/// Red ask line on the chart (user request: hidden unless enabled in
/// Settings; the yellow bid/last-price line always shows).
const kChartShowAskPref = 'sona_chart_show_ask';

/// Real candle chart (stage b). Renders ONLY candles that came from a
/// historical candle service - never synthetic or placeholder bars.

typedef CandleLoader = Future<List<Candle>> Function(String interval);

/// A user-drawn horizontal level (spec 9: named, stored locally, editable).
/// Default name is neutral - never claim a level IS support or resistance.
class DrawnLine {
  final double price;
  final String name;
  const DrawnLine(this.price, this.name);
}

/// A user-drawn trend line (spec 9), anchored by candle TIME + price so it
/// stays attached to the same market points as new candles arrive.
class TrendLine {
  final DateTime t1;
  final double p1;
  final DateTime t2;
  final double p2;
  const TrendLine(this.t1, this.p1, this.t2, this.p2);
}

/// A parallel channel: main line (t1,p1)-(t2,p2) plus a parallel line
/// offset by [dp] price units. Anchored by candle time like trend lines.
class Channel {
  final DateTime t1;
  final double p1;
  final DateTime t2;
  final double p2;
  final double dp;
  const Channel(this.t1, this.p1, this.t2, this.p2, this.dp);
}

class ChartInterval {
  final String code; // provider interval code
  final String label;
  final Duration refresh;
  const ChartInterval(this.code, this.label, this.refresh);
}

// MT5/XM timeframe set (user request: behave like XM360).
/// MetaTrader Heikin Ashi transform: Close=(O+H+L+C)/4,
/// Open=(prevHAOpen+prevHAClose)/2, High=max(H,HAO,HAC), Low=min(L,HAO,HAC).
List<Candle> _heikinAshi(List<Candle> cs) {
  if (cs.isEmpty) return cs;
  final out = <Candle>[];
  var haOpen = (cs.first.open + cs.first.close) / 2;
  for (final c in cs) {
    final haClose = (c.open + c.high + c.low + c.close) / 4;
    out.add(
      Candle(
        time: c.time,
        open: haOpen,
        high: math.max(c.high, math.max(haOpen, haClose)),
        low: math.min(c.low, math.min(haOpen, haClose)),
        close: haClose,
        volume: c.volume,
      ),
    );
    haOpen = (haOpen + haClose) / 2;
  }
  return out;
}

const intervals = [
  ChartInterval('1min', '1m', Duration(seconds: 15)),
  ChartInterval('5min', '5m', Duration(seconds: 60)),
  ChartInterval('15min', '15m', Duration(minutes: 5)),
  ChartInterval('30min', '30m', Duration(minutes: 5)),
  ChartInterval('1h', '1h', Duration(minutes: 15)),
  ChartInterval('4h', '4h', Duration(minutes: 30)),
  ChartInterval('1day', 'D1', Duration(hours: 1)),
  ChartInterval('1week', 'W1', Duration(hours: 6)),
];

const tradeRanges = [
  ChartInterval('range:1H', '1H', Duration(minutes: 1)),
  ChartInterval('range:1D', '1D', Duration(minutes: 5)),
  ChartInterval('range:1W', '1W', Duration(minutes: 15)),
  ChartInterval('range:1M', '1M', Duration(hours: 1)),
  ChartInterval('range:3M', '3M', Duration(hours: 4)),
  ChartInterval('range:1Y', '1Y', Duration(hours: 12)),
];

class CandleChartPanel extends StatefulWidget {
  /// Loads real candles; may throw. When null, no candle source is
  /// configured and the panel says so instead of drawing fake bars.
  final CandleLoader? loader;
  final ValueChanged<double>? onAlertPrice;

  /// Open-trade pill tap: (position id, closeOnly). closeOnly=true when
  /// the pill's x segment was tapped (XM360 style); caller confirms.
  final void Function(String id, bool closeOnly)? onPositionTap;

  /// Latest live price for the dashed last-price line (optional).
  final double? livePrice;

  /// Editor overlay occupies the top-left; level labels stay clear of it.

  /// Bar Replay entry point. When set, a Replay chip appears in the
  /// toolbar; [replayOn] highlights it while a replay session runs.
  final VoidCallback? onReplay;
  final bool replayOn;

  /// Fullscreen mode: the chart body fills the available height instead
  /// of the fixed in-page height.
  final bool expand;
  final bool rangeMode;

  /// Trade-page mode (broker-reference layout): no card, no header, no
  /// toolbar, no OHLC/positions text - the bare chart. Controls live below
  /// the chart in the page (range chips, style, fullscreen).
  final bool chromeless;
  final Map<String, dynamic>? initialLayout;
  final Listenable? marketUpdates;
  final ChartMarketSnapshot Function()? marketSnapshot;

  /// Automatic signal boxes (BUY at support / SELL at resistance) and the
  /// daily (correct, wrong) count chip. Empty/null: feature hidden.
  final List<SignalZone> signalZones;
  final (int, int)? signalStats;

  /// FVG strategy counter (correct, failed) decided today.
  final (int, int)? fvgStats;

  /// Manual "Refresh signals" (user request Nov 19: clear the current
  /// signal boxes and draw new ones for the current market). Shown in
  /// the Indicators menu; returns the message to show the user.
  final Future<String> Function()? onRefreshSignals;

  const CandleChartPanel({
    super.key,
    this.loader,
    this.onAlertPrice,
    this.onPositionTap,
    this.onReplay,
    this.replayOn = false,
    this.livePrice,
    this.expand = false,
    this.rangeMode = false,
    this.chromeless = false,
    this.initialLayout,
    this.marketUpdates,
    this.marketSnapshot,
    this.signalZones = const [],
    this.signalStats,
    this.fvgStats,
    this.onRefreshSignals,
  });

  @override
  State<CandleChartPanel> createState() => CandleChartPanelState();
}

class CandleChartPanelState extends State<CandleChartPanel>
    with SingleTickerProviderStateMixin {
  bool usingRange = false;
  ChartStyle chartStyle = ChartStyle.candles;
  int emaPeriod = 50,
      rsiPeriod = 14,
      macdFast = 12,
      macdSlow = 26,
      macdSignalPeriod = 9;
  ChartMarketSnapshot get market =>
      widget.marketSnapshot?.call() ??
      ChartMarketSnapshot(price: widget.livePrice);
  double? get chartPrice =>
      market.fresh && (market.price?.isFinite ?? false) && market.price! > 0
      ? market.price
      : null;

  /// Candles with the live quote folded into the still-forming last bar.
  ///
  /// Rules (user reports 15-22 Nov 2026: candles that do not match his
  /// TradingView reference, one huge stretched candle):
  ///  * only the bar whose window contains now is touched, and only when
  ///    the candle feed is the same instrument as the quote - a token
  ///    proxy (PAXG) is drawn untouched, never mixed with spot;
  ///  * provider history is never rewritten: only that bar's high/low/close;
  ///  * a bar is appended only from REAL ticks in its own window; a stale
  ///    close or an unrelated quote is never used to synthesize one.
  List<Candle> get _liveCandles {
    final quote = chartPrice;
    if (candles.isEmpty) return candles;
    final bar = _barDuration(interval.code);
    if (bar == null) return candles;
    final last = candles.last;
    final now = DateTime.now();
    if (now.isBefore(last.time)) {
      return candles; // provider data ahead of the clock: leave it alone
    }
    if (!market.quoteMatchesCandles) {
      // Different instrument (gold-token proxy): show its real bars as
      // they are. The live line still marks the spot price.
      return candles;
    }
    final buf = TickBuffer()..ticks.addAll(market.liveTicks ?? const []);
    final windowEnd = now.add(const Duration(seconds: 1));

    if (now.isBefore(last.time.add(bar))) {
      // The provider's own bar for this window is still forming: fold the
      // real tick extremes and the live quote into it.
      final tw = buf.ohlc(last.time, windowEnd);
      final highs = [last.high, if (tw != null) tw.$2, if (quote != null) quote];
      final lows = [last.low, if (tw != null) tw.$3, if (quote != null) quote];
      return [
        ...candles.take(candles.length - 1),
        Candle(
          time: last.time,
          open: last.open,
          high: highs.reduce(math.max),
          low: lows.reduce(math.min),
          close: quote ?? tw?.$4 ?? last.close,
          volume: last.volume,
        ),
      ];
    }

    // The provider's last bar has closed: extend with bars aggregated from
    // the live tick stream, which is DATA. A window with no ticks keeps its
    // time gap instead of being invented, and when the buffer is empty the
    // chart simply ends at the provider's last real bar.
    final out = [...candles];
    var prevClose = last.close;
    var start = last.time.add(bar);
    while (!start.isAfter(now)) {
      final end = start.add(bar);
      final isForming = end.isAfter(now);
      final tw = buf.ohlc(start, isForming ? windowEnd : end);
      if (tw == null) {
        if (isForming) break; // no real ticks for the forming window
        start = end;
        continue; // leave the gap
      }
      final close = isForming ? (quote ?? tw.$4) : tw.$4;
      out.add(
        Candle(
          time: start,
          open: prevClose,
          high: math.max(prevClose, math.max(tw.$2, close)),
          low: math.min(prevClose, math.min(tw.$3, close)),
          close: close,
          volume: 0,
        ),
      );
      prevClose = close;
      start = end;
    }
    return out;
  }

  DateTime _lastChartTap = DateTime.fromMillisecondsSinceEpoch(0);
  // Price-axis drag (TradingView-style vertical price scale): 1.0 = auto.
  double _priceScale = 1.0;
  bool _axisDrag = false;
  double _axisStartY = 0, _axisStartScale = 1.0;

  (double, double) _applyPriceScale(double hi, double lo) {
    if (_priceScale == 1.0) return (hi, lo);
    final mid = (hi + lo) / 2, half = (hi - lo) / 2 * _priceScale;
    return (mid + half, mid - half);
  }

  @visibleForTesting
  double get debugPriceScale => _priceScale;

  @visibleForTesting
  double debugSnapForTest(double price, int candleIdx) {
    var (hi, lo) = _visiblePriceRange();
    return _snapPrice(price, candleIdx, hi, lo);
  }

  @visibleForTesting
  void debugSetView({int? visibleCount, double? scroll}) {
    setState(() {
      visibleOverride = visibleCount;
      if (scroll != null) scrollCandles = scroll;
    });
  }

  static Duration? _barDuration(String code) {
    final c = code.startsWith('range:') ? tradeRangeSpec(code).$1 : code;
    return switch (c) {
      '1min' => const Duration(minutes: 1),
      '5min' => const Duration(minutes: 5),
      '15min' => const Duration(minutes: 15),
      '30min' => const Duration(minutes: 30),
      '1h' => const Duration(hours: 1),
      '4h' => const Duration(hours: 4),
      '1day' => const Duration(days: 1),
      '1week' => const Duration(days: 7),
      _ => null,
    };
  }

  double get _rsiHeight => rsiOn && candles.length > rsiPeriod ? 64 : 0;
  double get _macdHeight => macdOn && candles.length >= macdSlow ? 64 : 0;
  int _loadGeneration = 0;
  ChartInterval interval = intervals[2]; // M15 default
  List<Candle> candles = [];
  int loadedAt = 0;
  bool loading = false;
  String? error;
  int? selected; // crosshair candle index

  // MT5-style crosshair mode: toggled from the toolbar; while on, a
  // one-finger drag moves the crosshair freely (price on the right axis,
  // date/time on the bottom axis, OHLC caption at the touched bar).
  bool crosshairMode = false;
  bool _longPressCrosshair = false;
  Offset? crosshairPos;
  Timer? _timer;
  Timer? _countdownTimer;
  bool biasExpanded = false;
  // XM/MT5 default: a fresh chart has NO indicators; the user adds them
  // from the Indicators menu. Saved layouts from before v1.0.93 carried the
  // old on-by-default SMA/EMA - the one-time layoutV reset clears those.
  bool smaOn = false;
  bool emaOn = false;
  bool sma200On = false;
  bool rsiOn = false;
  bool macdOn = false;
  final Set<int> extraEmas = {};
  bool bollingerOn = false;
  bool showAskLine = false;
  bool sessionShadingOn = false;
  bool prevLevelsOn = false;
  List<strat.PriceActionStrategy> _strategies = [];
  List<StrategyLevelSegment> strategySegments = [];
  bool alertMode = false;
  bool drawMode = false;
  bool trendMode = false;
  bool rectMode = false;
  bool channelMode = false;
  bool rulerMode = false;
  final List<DrawnLine> hLines = []; // user-drawn named price levels
  final List<TrendLine> trendLines = []; // user-drawn trend lines
  final List<TrendLine> rects = []; // user-drawn rectangle zones
  final List<Channel> channels = []; // user-drawn parallel channels
  final List<TrendLine> rulers = []; // user-drawn measure tools
  TrendLine? pendingRect;
  Channel? pendingChannel;
  int channelStage = 0; // 1 = first anchor placed, 2 = main line placed
  TrendLine? pendingRuler;
  bool magnetOn = true; // snap anchors to candle high/low
  TrendLine? pendingTrend; // first anchor set, waiting for the second tap
  bool fibMode = false;
  int? _dragLineIdx; // hLine being drag-moved in Draw mode
  final List<TrendLine> fibs = []; // fibonacci retracements (2 anchors each)
  TrendLine? pendingFib;

  /// Undo/redo over drawing operations (user request, broker reference):
  /// snapshots of every drawing list, taken before each mutation.
  final List<Map<String, List<Map<String, Object>>>> _undoStack = [];
  final List<Map<String, List<Map<String, Object>>>> _redoStack = [];

  static Map<String, Object> _tl(TrendLine t) => {
    't1': t.t1.millisecondsSinceEpoch,
    'p1': t.p1,
    't2': t.t2.millisecondsSinceEpoch,
    'p2': t.p2,
  };

  Map<String, List<Map<String, Object>>> _drawingsSnapshot() => {
    'h': [
      for (final l in hLines) {'p': l.price, 'n': l.name},
    ],
    't': [for (final t in trendLines) _tl(t)],
    'r': [for (final t in rects) _tl(t)],
    'c': [
      for (final c in channels)
        {
          't1': c.t1.millisecondsSinceEpoch,
          'p1': c.p1,
          't2': c.t2.millisecondsSinceEpoch,
          'p2': c.p2,
          'dp': c.dp,
        },
    ],
    'f': [for (final t in fibs) _tl(t)],
    'm': [for (final t in rulers) _tl(t)],
  };

  void _restoreDrawings(Map<String, List<Map<String, Object>>> snap) {
    TrendLine tl(Map<String, Object> e) => TrendLine(
      DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
      (e['p1'] as num).toDouble(),
      DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
      (e['p2'] as num).toDouble(),
    );
    hLines
      ..clear()
      ..addAll(
        (snap['h'] ?? const []).map(
          (e) => DrawnLine(
            (e['p'] as num).toDouble(),
            e['n']?.toString() ?? 'Level',
          ),
        ),
      );
    trendLines
      ..clear()
      ..addAll((snap['t'] ?? const []).map(tl));
    rects
      ..clear()
      ..addAll((snap['r'] ?? const []).map(tl));
    channels
      ..clear()
      ..addAll(
        (snap['c'] ?? const []).map(
          (e) => Channel(
            DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
            (e['p1'] as num).toDouble(),
            DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
            (e['p2'] as num).toDouble(),
            (e['dp'] as num).toDouble(),
          ),
        ),
      );
    fibs
      ..clear()
      ..addAll((snap['f'] ?? const []).map(tl));
    rulers
      ..clear()
      ..addAll((snap['m'] ?? const []).map(tl));
    pendingTrend = null;
    pendingRect = null;
    pendingChannel = null;
    channelStage = 0;
    pendingRuler = null;
    pendingFib = null;
    _dragLineIdx = null;
  }

  void _pushUndo() {
    _undoStack.add(_drawingsSnapshot());
    if (_undoStack.length > 50) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_drawingsSnapshot());
    setState(() => _restoreDrawings(_undoStack.removeLast()));
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_drawingsSnapshot());
    setState(() => _restoreDrawings(_redoStack.removeLast()));
  }

  // Chart navigation (user request): pinch to zoom, horizontal drag to
  // scroll back through candles. scrollCandles = bars scrolled back from
  // the newest; visibleOverride = zoomed bar count (null = fit all).
  double scrollCandles = 0;
  int? visibleOverride;
  double _scaleStartVC = 0;
  double _panStartScroll = 0;
  double _panStartX = 0;
  double _scaleStartIndexFloat = 0; // candle index under the pinch focal point
  int _gesturePointers = 0; // pointers at gesture start (ScaleEnd reports 0)
  Timer? _kineticTimer;
  double _kineticVelBars = 0; // bars per second, + = scroll back (right drag)
  static const double rightPad = 52.0;

  /// The series actually drawn: provider candles with the live quote
  /// folded in (and a synthesized forming bar appended when the feed lags).
  /// Every piece of visible-window math must use THIS length - using the
  /// provider length clips the forming bar off the right edge.
  List<Candle> get _drawn => _liveCandles;

  /// Deterministic clock under flutter_test so goldens never flake.
  static DateTime _chartNow() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return DateTime(2026, 10, 7, 13, 59, 42);
    }
    return DateTime.now();
  }

  int get _vc {
    final n = _drawn.length;
    if (n == 0) return 1;
    final v = visibleOverride ?? math.min(n, 60);
    if (v > n) return n;
    return v < 8 ? (n < 8 ? n : 8) : v;
  }

  int get _fv {
    final n = _drawn.length;
    if (n == 0) return 0;
    // Right-edge margin (TradingView-style): up to 5 bars of empty space
    // past the newest candle when the user scrolls forward.
    final maxFv = n - _vc + 5;
    var fv = n - _vc - scrollCandles.round();
    if (fv < 0) fv = 0;
    if (fv > maxFv) fv = maxFv < 0 ? 0 : maxFv;
    return fv;
  }

  /// Price range of the VISIBLE window (+ live price) - shared by the
  /// painter and every gesture mapper so they always agree.
  (double, double) _visiblePriceRange() {
    final eff = _drawn;
    final n = eff.length;
    double hi = -double.infinity, lo = double.infinity;
    if (n > 0) {
      final fv = _fv, vc = _vc;
      for (int i = fv; i < (fv + vc < n ? fv + vc : n); i++) {
        final c = eff[i];
        hi = hi > c.high ? hi : c.high;
        lo = lo < c.low ? lo : c.low;
      }
    }
    if (chartPrice != null) {
      hi = hi > chartPrice! ? hi : chartPrice!;
      lo = lo < chartPrice! ? lo : chartPrice!;
    }
    if (prevLevelsOn) {
      for (final hl in [previousDayHL(candles), previousWeekHL(candles)]) {
        if (hl == null) continue;
        hi = hi > hl.$1 ? hi : hl.$1;
        lo = lo < hl.$2 ? lo : hl.$2;
      }
    }
    return (hi, lo);
  }

  @override
  void initState() {
    super.initState();
    usingRange =
        widget.initialLayout?['rangeMode'] as bool? ?? widget.rangeMode;
    if (usingRange) interval = tradeRanges[1];
    if (widget.initialLayout != null) {
      _restoreTools(widget.initialLayout!);
    } else {
      _loadSavedSelection().whenComplete(_migrateV122Overlays);
    }
    widget.marketUpdates?.addListener(_syncSavedSelection);
    _loadLines();
    _loadRects();
    _loadChannels();
    _loadRulers();
    _loadStrategies();
    _load();
    _armTimer();
  }

  int _appliedSelectionRev = 0;

  /// Custom price-action strategies (user request): enabled ones mark
  /// their levels on the chart. Stored on-device; the Strategies screen
  /// bumps kChartSelectionRevPref so _syncSavedSelection refreshes this.
  Future<void> _loadStrategies() async {
    List<strat.PriceActionStrategy> all;
    try {
      all = await strat.StrategyStore.load();
    } catch (_) {
      return; // no prefs plugin (tests) or unreadable store: no levels
    }
    if (!mounted) return;
    setState(() {
      _strategies = all.where((x) => x.showOnChart).toList();
      _recomputeStrategySegments();
    });
  }

  void _recomputeStrategySegments() {
    final out = <StrategyLevelSegment>[];
    for (final s in _strategies) {
      final segs = strat.strategySegments(candles, s);
      // User (v1.0.97): only TWO lines - the high and low of the most
      // recent closed 1H candle, not every hour. The backtest engine
      // still evaluates every hour; this filter is chart-only.
      DateTime? latest;
      for (final seg in segs) {
        if (latest == null || seg.start.isAfter(latest)) latest = seg.start;
      }
      for (final seg in segs) {
        if (latest != null && seg.start != latest) continue;
        var startIdx = candles.indexWhere((c) => !c.time.isBefore(seg.start));
        if (startIdx < 0) startIdx = candles.length - 1;
        var endIdx = candles.lastIndexWhere((c) => !c.time.isAfter(seg.end));
        if (endIdx < 0) endIdx = candles.length - 1;
        out.add(
          StrategyLevelSegment(
            price: seg.price,
            isHigh: seg.isHigh,
            startIdx: startIdx,
            endIdx: endIdx < startIdx ? startIdx : endIdx,
            broken: seg.broken,
          ),
        );
      }
    }
    strategySegments = out;
  }

  /// Reads the Settings-chosen chart selection and applies it once at
  /// start (fullscreen handoffs and presets pass initialLayout instead).
  Future<void> _loadSavedSelection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _appliedSelectionRev = prefs.getInt(kChartSelectionRevPref) ?? 0;
      final showAsk = prefs.getBool(kChartShowAskPref) ?? false;
      if (!mounted) return;
      if (showAsk != showAskLine) setState(() => showAskLine = showAsk);
      final mode = prefs.getString(kChartModePref);
      if (mode == null) return;
      final code = mode == 'range'
          ? prefs.getString(kChartRangePref)
          : prefs.getString(kChartIntervalPref);
      if (code == null) return;
      applyChartSelection(range: mode == 'range', code: code);
    } catch (_) {}
  }

  /// Settings bumps kChartSelectionRevPref and notifies app listeners;
  /// pick up the new selection without touching presets or drawings.
  void _syncSavedSelection() {
    if (widget.initialLayout != null) return;
    SharedPreferences.getInstance().then((prefs) {
      final rev = prefs.getInt(kChartSelectionRevPref) ?? 0;
      if (!mounted || rev == _appliedSelectionRev) return;
      _appliedSelectionRev = rev;
      final showAsk = prefs.getBool(kChartShowAskPref) ?? false;
      if (showAsk != showAskLine) setState(() => showAskLine = showAsk);
      _loadStrategies();
      final mode = prefs.getString(kChartModePref);
      final code = mode == 'range'
          ? prefs.getString(kChartRangePref)
          : prefs.getString(kChartIntervalPref);
      if (mode == null || code == null) return;
      applyChartSelection(range: mode == 'range', code: code);
    });
  }

  /// Applies a chart selection chosen in Settings (or tests): switches
  /// the card between candle intervals and history ranges and reloads.
  void applyChartSelection({required bool range, required String code}) {
    final list = range ? tradeRanges : intervals;
    final iv = list.where((e) => e.code == code).firstOrNull;
    if (iv == null) return;
    // New timeframe: back to the default newest-bars view (sane candle
    // width at every range; a zoom saved on another timeframe looked broken).
    visibleOverride = null;
    scrollCandles = 0;
    if (usingRange != range) {
      setState(() {
        usingRange = range;
        interval = iv;
        candles = [];
        selected = null;
        error = null;
      });
      _armTimer();
      _load();
    } else {
      _setInterval(iv);
    }
  }

  /// v1.2.2: session shading + previous day/week levels default OFF (user
  /// request: "why so many lines"). Existing installs get them switched off
  /// once; the Settings toggles can turn them back on and stay on.
  Future<void> _migrateV122Overlays() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('sona_v122_overlay_reset') == true) return;
      await prefs.setBool('sona_v122_overlay_reset', true);
      if (!mounted) return;
      setState(() {
        sessionShadingOn = false;
        prevLevelsOn = false;
      });
    } catch (_) {}
  }

  static const presetKey = 'sona_chart_presets';
  Map<String, dynamic> layoutSnapshot() => {
    'layoutV': 2,
    'chartStyle': chartStyle.name,
    'emaPeriod': emaPeriod,
    'rsiPeriod': rsiPeriod,
    'macdFast': macdFast,
    'macdSlow': macdSlow,
    'macdSignalPeriod': macdSignalPeriod,
    'rangeMode': usingRange,
    'interval': interval.code,
    'sma20': smaOn,
    'ema50': emaOn,
    'sma200': sma200On,
    'rsi': rsiOn,
    'macd': macdOn,
    'bollinger': bollingerOn,
    'sessionShading': sessionShadingOn,
    'prevLevels': prevLevelsOn,
    'magnet': magnetOn,
    'extraEmas': extraEmas.toList(),
    'visibleCount': visibleOverride,
    'scrollCandles': scrollCandles,
  };
  void _restoreTools(Map<String, dynamic> data) {
    chartStyle =
        ChartStyle.values
            .where((v) => v.name == data['chartStyle'])
            .firstOrNull ??
        ChartStyle.candles;
    int period(String key, int fallback) =>
        data[key] is int && (data[key] as int) >= 2 && (data[key] as int) <= 200
        ? data[key] as int
        : fallback;
    emaPeriod = period('emaPeriod', 50);
    rsiPeriod = period('rsiPeriod', 14);
    macdFast = period('macdFast', 12);
    macdSlow = period('macdSlow', 26);
    macdSignalPeriod = period('macdSignalPeriod', 9);
    if (macdFast >= macdSlow) {
      macdFast = 12;
      macdSlow = 26;
    }
    // layoutV<2 snapshots saved the old on-by-default SMA20/EMA50. Reset
    // those once so existing installs also come up with a clean chart.
    final v2 = data['layoutV'] == 2;
    smaOn = v2 && data['sma20'] == true;
    emaOn = v2 && data['ema50'] == true;
    sma200On = data['sma200'] == true;
    rsiOn = data['rsi'] == true;
    macdOn = data['macd'] == true;
    bollingerOn = data['bollinger'] == true;
    sessionShadingOn = data['sessionShading'] == true;
    prevLevelsOn = data['prevLevels'] == true;
    magnetOn = data['magnet'] != false;
    extraEmas
      ..clear()
      ..addAll(
        (data['extraEmas'] as List? ?? []).whereType<int>().where(
          (p) => [9, 21, 200].contains(p),
        ),
      );
    final opts = usingRange ? tradeRanges : intervals;
    interval =
        opts.where((iv) => iv.code == data['interval']).firstOrNull ?? interval;
    visibleOverride = (data['visibleCount'] as int?)?.clamp(8, 500);
    final savedScroll = data['scrollCandles'];
    scrollCandles = savedScroll is num && savedScroll.isFinite
        ? savedScroll.toDouble().clamp(-5.0, 100000.0)
        : 0;
  }

  /// Indicator + signal controls as a bottom sheet.
  ///
  /// The Trade page and the fullscreen editor draw the chart chromeless
  /// (no toolbar), which is why he could not turn indicators on or reach a
  /// signal reset there (user reports 17 Nov "It's not adding any
  /// indicator", 19 Nov "The signal is not working properly let's add a
  /// button to reset the signals according to current market" /
  /// "Buttons in the sense indicators" / "Button to refresh and remove
  /// current and add new indicators"). Same toggles as the toolbar menu,
  /// plus Refresh signals.
  Future<void> showIndicatorsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF14203A),
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Widget toggle(String label, bool on, VoidCallback flip) =>
              CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                controlAffinity: ListTileControlAffinity.leading,
                value: on,
                title: Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                onChanged: (_) {
                  flip();
                  setSheet(() {});
                  setState(() {});
                },
              );
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onRefreshSignals != null) ...[
                    ListTile(
                      leading: const Icon(Icons.refresh,
                          color: Color(0xFF2ECC71)),
                      title: const Text(
                        'Refresh signals',
                        style: TextStyle(
                          color: Color(0xFF2ECC71),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: const Text(
                        'Remove current boxes and add new ones for this market',
                        style: TextStyle(fontSize: 11),
                      ),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        final msg = await widget.onRefreshSignals!();
                        if (!mounted) return;
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          SnackBar(content: Text(msg)),
                        );
                      },
                    ),
                    const Divider(height: 1, color: Color(0xFF1A2438)),
                  ],
                  toggle('SMA 20', smaOn, () => smaOn = !smaOn),
                  toggle('SMA 200', sma200On, () => sma200On = !sma200On),
                  toggle('EMA 9', extraEmas.contains(9),
                      () => _toggleEma(9)),
                  toggle('EMA 21', extraEmas.contains(21),
                      () => _toggleEma(21)),
                  toggle('EMA $emaPeriod', emaOn, () => emaOn = !emaOn),
                  toggle('EMA 200', extraEmas.contains(200),
                      () => _toggleEma(200)),
                  toggle('RSI $rsiPeriod', rsiOn, () => rsiOn = !rsiOn),
                  toggle('MACD', macdOn, () => macdOn = !macdOn),
                  toggle('Bollinger 20 / 2', bollingerOn,
                      () => bollingerOn = !bollingerOn),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.tune,
                        size: 18, color: Colors.white70),
                    title: const Text(
                      'Indicator settings…',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      configureIndicators();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _toggleEma(int period) {
    extraEmas.contains(period)
        ? extraEmas.remove(period)
        : extraEmas.add(period);
  }

  Future<void> configureIndicators() async {
    final values = await showDialog<List<int>>(
      context: context,
      builder: (_) => IndicatorSettingsDialog(
        values: [emaPeriod, rsiPeriod, macdFast, macdSlow, macdSignalPeriod],
      ),
    );
    if (!mounted || values == null) return;
    setState(() {
      emaPeriod = values[0];
      rsiPeriod = values[1];
      macdFast = values[2];
      macdSlow = values[3];
      macdSignalPeriod = values[4];
    });
  }

  Future<Map<String, dynamic>> readPresets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(presetKey);
    if (raw == null) return {};
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> savePreset(String name) async {
    final label = name.trim();
    if (label.isEmpty || label.length > 40)
      throw StateError('Use a name with 1 to 40 characters.');
    final data = await readPresets();
    if (data.keys.any((n) => n.toLowerCase() == label.toLowerCase()))
      throw StateError(
        'That name already exists. Delete it first or use a new name.',
      );
    if (data.length >= 12)
      throw StateError('Delete a preset before adding more (12 maximum).');
    data[label] = layoutSnapshot();
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(presetKey, jsonEncode(data)))
      throw StateError('Could not save preset.');
  }

  Future<void> deletePreset(String name) async {
    final data = await readPresets();
    data.remove(name);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(presetKey, jsonEncode(data)))
      throw StateError('Could not delete preset.');
  }

  /// Public entry for the fullscreen editor's delete button.
  void clearDrawingsConfirmed() => _confirmClearAll();

  /// Cycles candles -> line -> Heikin Ashi (the below-chart style button in
  /// chromeless mode mirrors the toolbar dropdown).
  void cycleChartStyle() {
    setState(() {
      final values = ChartStyle.values;
      chartStyle = values[(chartStyle.index + 1) % values.length];
    });
  }

  void applyPreset(Map<String, dynamic> data) {
    if (data['rangeMode'] != usingRange)
      throw StateError(
        'This preset uses a different chart range mode. Open the matching chart to load it.',
      );
    final options = usingRange ? tradeRanges : intervals;
    final matches = options.where((iv) => iv.code == data['interval']);
    if (matches.isEmpty) throw StateError('Preset interval unavailable.');
    final iv = matches.first;
    final extras = (data['extraEmas'] as List? ?? [])
        .whereType<int>()
        .where((n) => [9, 21, 200].contains(n))
        .toSet();
    final count = (data['visibleCount'] as num?)?.toInt();
    setState(() {
      final previous = interval;
      _restoreTools(data);
      interval = previous;
      smaOn = data['sma20'] == true;
      emaOn = data['ema50'] == true;
      sma200On = data['sma200'] == true;
      rsiOn = data['rsi'] == true;
      macdOn = data['macd'] == true;
      bollingerOn = data['bollinger'] == true;
      extraEmas
        ..clear()
        ..addAll(extras);
      visibleOverride = count == null ? null : count.clamp(8, 500);
      selected = null;
      alertMode = drawMode = trendMode = fibMode = false;
      pendingTrend = null;
      pendingFib = null;
    });
    _setInterval(iv);
  }

  Future<void> presetDialog() async {
    Map<String, dynamic> data;
    try {
      data = await readPresets();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read saved layouts.')),
        );
      return;
    }
    if (!mounted) return;
    final name = TextEditingController();
    String? issue;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Chart layouts'),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Saved on this phone: indicators, range and zoom. No positions, alerts or drawings changed.',
                  ),
                  for (final entry in data.entries)
                    ListTile(
                      title: Text(entry.key),
                      subtitle: Text(
                        (entry.value as Map)['interval'].toString(),
                      ),
                      onTap: () {
                        try {
                          applyPreset(
                            Map<String, dynamic>.from(entry.value as Map),
                          );
                          Navigator.pop(ctx);
                        } catch (e) {
                          update(() => issue = e.toString());
                        }
                      },
                      trailing: IconButton(
                        tooltip: 'Delete layout',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          try {
                            await deletePreset(entry.key);
                            update(() => data.remove(entry.key));
                          } catch (_) {
                            update(() => issue = 'Could not delete layout.');
                          }
                        },
                      ),
                    ),
                  TextField(
                    controller: name,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      labelText: 'Name current layout',
                    ),
                  ),
                  if (issue != null)
                    Text(
                      issue!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await savePreset(name.text);
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (e) {
                  update(() => issue = e.toString());
                }
              },
              child: const Text('Save current'),
            ),
          ],
        ),
      ),
    );
  }

  /// Spec 9: drawn levels are stored locally (device), never on the server.
  Future<void> _loadLines() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('tj_draw_lines');
      final rawT = prefs.getString('tj_draw_trends');
      setState(() {
        if (raw != null) {
          final list = jsonDecode(raw) as List;
          hLines
            ..clear()
            ..addAll(
              list.map(
                (e) => DrawnLine(
                  (e['p'] as num).toDouble(),
                  e['n']?.toString() ?? 'Level',
                ),
              ),
            );
        }
        if (rawT != null) {
          final list = jsonDecode(rawT) as List;
          trendLines
            ..clear()
            ..addAll(
              list.map(
                (e) => TrendLine(
                  DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
                  (e['p1'] as num).toDouble(),
                  DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
                  (e['p2'] as num).toDouble(),
                ),
              ),
            );
        }
        final rawF = prefs.getString('tj_draw_fibs');
        if (rawF != null) {
          final list = jsonDecode(rawF) as List;
          fibs
            ..clear()
            ..addAll(
              list.map(
                (e) => TrendLine(
                  DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
                  (e['p1'] as num).toDouble(),
                  DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
                  (e['p2'] as num).toDouble(),
                ),
              ),
            );
        }
      });
    } catch (_) {}
  }

  Future<void> _loadRects() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('tj_draw_rects');
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      setState(() {
        rects
          ..clear()
          ..addAll(
            list.map(
              (e) => TrendLine(
                DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
                (e['p1'] as num).toDouble(),
                DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
                (e['p2'] as num).toDouble(),
              ),
            ),
          );
      });
    } catch (_) {}
  }

  Future<void> _loadChannels() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('tj_draw_channels');
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      setState(() {
        channels
          ..clear()
          ..addAll(
            list.map(
              (e) => Channel(
                DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
                (e['p1'] as num).toDouble(),
                DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
                (e['p2'] as num).toDouble(),
                (e['dp'] as num).toDouble(),
              ),
            ),
          );
      });
    } catch (_) {}
  }

  Future<void> _loadRulers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('tj_draw_rulers');
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      setState(() {
        rulers
          ..clear()
          ..addAll(
            list.map(
              (e) => TrendLine(
                DateTime.fromMillisecondsSinceEpoch(e['t1'] as int),
                (e['p1'] as num).toDouble(),
                DateTime.fromMillisecondsSinceEpoch(e['t2'] as int),
                (e['p2'] as num).toDouble(),
              ),
            ),
          );
      });
    } catch (_) {}
  }

  Future<void> _saveFibs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tj_draw_fibs',
        jsonEncode(
          fibs
              .map(
                (e) => {
                  't1': e.t1.millisecondsSinceEpoch,
                  'p1': e.p1,
                  't2': e.t2.millisecondsSinceEpoch,
                  'p2': e.p2,
                },
              )
              .toList(),
        ),
      );
    } catch (_) {}
  }

  Future<void> _saveRects() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tj_draw_rects',
        jsonEncode(
          rects
              .map(
                (e) => {
                  't1': e.t1.millisecondsSinceEpoch,
                  'p1': e.p1,
                  't2': e.t2.millisecondsSinceEpoch,
                  'p2': e.p2,
                },
              )
              .toList(),
        ),
      );
    } catch (_) {}
  }

  Future<void> _saveChannels() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tj_draw_channels',
        jsonEncode(
          channels
              .map(
                (e) => {
                  't1': e.t1.millisecondsSinceEpoch,
                  'p1': e.p1,
                  't2': e.t2.millisecondsSinceEpoch,
                  'p2': e.p2,
                  'dp': e.dp,
                },
              )
              .toList(),
        ),
      );
    } catch (_) {}
  }

  Future<void> _saveRulers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tj_draw_rulers',
        jsonEncode(
          rulers
              .map(
                (e) => {
                  't1': e.t1.millisecondsSinceEpoch,
                  'p1': e.p1,
                  't2': e.t2.millisecondsSinceEpoch,
                  'p2': e.p2,
                },
              )
              .toList(),
        ),
      );
    } catch (_) {}
  }

  Future<void> _saveTrends() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tj_draw_trends',
        jsonEncode(
          trendLines
              .map(
                (e) => {
                  't1': e.t1.millisecondsSinceEpoch,
                  'p1': e.p1,
                  't2': e.t2.millisecondsSinceEpoch,
                  'p2': e.p2,
                },
              )
              .toList(),
        ),
      );
    } catch (_) {}
  }

  bool get _hasDrawings =>
      hLines.isNotEmpty ||
      trendLines.isNotEmpty ||
      fibs.isNotEmpty ||
      rects.isNotEmpty ||
      channels.isNotEmpty ||
      rulers.isNotEmpty ||
      pendingTrend != null ||
      pendingFib != null ||
      pendingRect != null ||
      pendingChannel != null ||
      pendingRuler != null;

  /// Clear ALL chart drawings at once (user request): every drawn level,
  /// trend line and fib, including a half-placed anchor. Persisted copies
  /// are cleared too so they stay gone after restart.
  Future<void> _clearAllDrawings() async {
    setState(() {
      hLines.clear();
      trendLines.clear();
      fibs.clear();
      rects.clear();
      channels.clear();
      rulers.clear();
      pendingTrend = null;
      pendingFib = null;
      pendingRect = null;
      pendingChannel = null;
      pendingRuler = null;
      channelStage = 0;
      _dragLineIdx = null;
    });
    await _saveLines();
    await _saveTrends();
    await _saveFibs();
    await _saveRects();
    await _saveChannels();
    await _saveRulers();
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D1526),
        title: const Text(
          'Clear all drawings?',
          style: TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: const Text(
          'This removes every drawn level, trend line and fib on the chart.',
          style: TextStyle(color: Color(0xFF93A3BD), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Clear',
              style: TextStyle(color: Color(0xFFF27EA9)),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      _pushUndo();
      await _clearAllDrawings();
    }
  }

  Future<void> _saveLines() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tj_draw_lines',
        jsonEncode(hLines.map((e) => {'p': e.price, 'n': e.name}).toList()),
      );
    } catch (_) {}
  }

  /// Long-press near a drawn line: rename it (Support, Resistance, ...) or
  /// delete it (spec 9: create / edit / delete / rename).
  bool _anyDrawingHit(Offset pos, Size size) {
    if (candles.isEmpty) return false;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (pos.dy < 0 || pos.dy > plotH) return false;
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    final price = lo + (1 - pos.dy / plotH) * (hi - lo);
    final range = hi - lo;
    if (hLines.any((l) => (l.price - price).abs() < range * 0.02)) {
      return true;
    }
    if (_trendHit(pos, Size(size.width, plotH), hi, lo) >= 0) return true;
    if (_fibHit(pos, Size(size.width, plotH), hi, lo) >= 0) return true;
    return false;
  }

  Future<void> _editLineAt(Offset pos, Size size) async {
    if (hLines.isEmpty || candles.isEmpty) return;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (pos.dy < 0 || pos.dy > plotH) return;
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    final price = lo + (1 - pos.dy / plotH) * (hi - lo);
    final range = hi - lo;
    final idx = hLines.indexWhere(
      (l) => (l.price - price).abs() < range * 0.02,
    );
    if (idx < 0) {
      // no horizontal level near - try trend lines (pixel-space distance)
      final tIdx = _trendHit(pos, Size(size.width, plotH), hi, lo);
      if (tIdx < 0) {
        final fIdx = _fibHit(pos, Size(size.width, plotH), hi, lo);
        if (fIdx < 0) return;
        final delF = await showDialog<bool>(
          context: context,
          builder: (dCtx) => AlertDialog(
            backgroundColor: const Color(0xFF1A2438),
            title: const Text(
              'Fibonacci retracement',
              style: TextStyle(fontSize: 16),
            ),
            content: const Text('Delete this fibonacci retracement?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dCtx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (delF == true) {
          _pushUndo();
          setState(() => fibs.removeAt(fIdx));
          _saveFibs();
        }
        return;
      }
      final del = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          backgroundColor: const Color(0xFF1A2438),
          title: const Text('Trend line', style: TextStyle(fontSize: 16)),
          content: const Text('Delete this trend line?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (del == true) {
        _pushUndo();
        setState(() => trendLines.removeAt(tIdx));
        _saveTrends();
      }
      return;
    }
    final line = hLines[idx];
    final ctrl = TextEditingController(text: line.name);
    final act = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF1A2438),
        title: Text(
          'Level at ${line.price.toStringAsFixed(2)}',
          style: const TextStyle(fontSize: 16),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Name (e.g. Support, Resistance)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, 'delete'),
            child: const Text(
              'Delete',
              style: TextStyle(color: Color(0xFFFF6B6B)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    setState(() {
      if (act == 'delete') {
        _pushUndo();
        hLines.removeAt(idx);
      } else if (act == 'save') {
        hLines[idx] = DrawnLine(
          line.price,
          ctrl.text.trim().isEmpty ? 'Level' : ctrl.text.trim(),
        );
      }
    });
    _saveLines();
  }

  void _stopKinetic() {
    _kineticTimer?.cancel();
    _kineticTimer = null;
  }

  void _startKinetic(double velPxPerSec, double plotW) {
    _stopKinetic();
    final step = plotW / _vc;
    if (step <= 0) return;
    // Same sign convention as the pan: finger/drag moving right (vx>0)
    // scrolls back through older candles; left scrolls forward.
    _kineticVelBars = velPxPerSec / step;
    if (_kineticVelBars.abs() < 2) return; // too slow to matter
    // 16ms timer instead of a Ticker: close enough to vsync for a
    // sub-second fling, and deterministic under fake-time widget tests.
    const dt = 0.016;
    _kineticTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      // exponential friction: v halves roughly every 0.6s
      _kineticVelBars *= math.pow(0.5, dt / 0.6);
      final n = _drawn.length;
      final maxScroll = (n - _vc) > 0 ? (n - _vc).toDouble() : 0.0;
      var next = scrollCandles + _kineticVelBars * dt;
      if (next < -5 || next > maxScroll) {
        next = next.clamp(-5.0, maxScroll);
        _kineticVelBars = 0; // hit the wall: stop
      }
      if (_kineticVelBars.abs() < 0.5) {
        _stopKinetic();
      }
      if (mounted) setState(() => scrollCandles = next);
    });
  }

  @override
  void dispose() {
    _stopKinetic();
    widget.marketUpdates?.removeListener(_syncSavedSelection);
    _timer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _armTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(interval.refresh, (_) => _load(quiet: true));
    // 1s repaint driver for the candle-close countdown under the price pill.
    // Skipped under flutter_test so fake-time tests stay deterministic.
    if (_countdownTimer == null &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  /// Re-invoke the loader without a loading spinner (bar-replay steps,
  /// external data refresh). Same path as the periodic refresh.
  Future<void> reload() => _load(quiet: true);

  /// Snap the view to the newest bar without changing the zoom level.
  /// Bar replay starts with a shortened candle list; a scrolled-back
  /// offset would otherwise clamp the view to the oldest replay bars
  /// and make stepping look frozen.
  void jumpToLatest() {
    if (scrollCandles == 0) return;
    setState(() => scrollCandles = 0);
  }

  Future<void> _load({bool quiet = false}) async {
    final loader = widget.loader;
    if (loader == null) return;
    if (!quiet) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    final generation = ++_loadGeneration;
    try {
      final requested = interval.code;
      final raw = await loader(requested);
      if (raw.any((c) => !validChartCandle(c)))
        throw StateError(
          'Candle feed returned invalid prices. Last valid history retained.',
        );
      final sorted = {
        ...{for (final c in raw) c.time.toUtc().millisecondsSinceEpoch: c},
      }.values.toList()..sort((a, b) => a.time.compareTo(b.time));
      final data = usingRange ? trimTradeRange(sorted, requested) : sorted;
      if (!mounted ||
          generation != _loadGeneration ||
          interval.code != requested)
        return;
      setState(() {
        candles = data;
        loadedAt = DateTime.now().millisecondsSinceEpoch;
        loading = false;
        error = null;
        _recomputeStrategySegments();
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        loading = false;
        // Keep the last real candles on screen; flag the error.
        error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  void _setInterval(ChartInterval iv) {
    if (iv.code == interval.code) return;
    setState(() {
      interval = iv;
      candles = [];
      selected = null;
      error = null;
    });
    _armTimer();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0E1116);
    const dim = Color(0xFF93A3BD);
    if (widget.chromeless) {
      if (widget.expand) return _body();
      return SizedBox(
        height:
            math.max(MediaQuery.of(context).size.height * 0.55, 340.0) +
            _rsiHeight +
            _macdHeight,
        child: _body(),
      );
    }
    return LayoutBuilder(
      builder: (context, rootCons) {
        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF1E293F)),
          ),
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'XAU/USD',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          InkWell(
                            onTap: () => setState(() {
                              crosshairMode = !crosshairMode;
                              crosshairPos = null;
                            }),
                            child: Tooltip(
                              message: 'Crosshair',
                              child: SizedBox(
                                width: 28,
                                height: 24,
                                child: Icon(
                                  Icons.add,
                                  size: 18,
                                  color: crosshairMode
                                      ? const Color(0xFF2ECC71)
                                      : Colors.white,
                                ),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: presetDialog,
                            child: const Tooltip(
                              message: 'Chart layouts',
                              child: SizedBox(
                                width: 28,
                                height: 24,
                                child: Icon(Icons.bookmarks_outlined, size: 18),
                              ),
                            ),
                          ),
                          PopupMenuButton<ChartStyle>(
                            tooltip: 'Chart style',
                            initialValue: chartStyle,
                            onSelected: (v) => setState(() => chartStyle = v),
                            itemBuilder: (_) => [
                              for (final v in ChartStyle.values)
                                CheckedPopupMenuItem(
                                  value: v,
                                  checked: v == chartStyle,
                                  child: Text(v.label),
                                ),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                chartStyle.label,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Indicators',
                            onSelected: (v) async {
                              if (v == 'refresh_signals') {
                                final cb = widget.onRefreshSignals;
                                if (cb == null) return;
                                final msg = await cb();
                                if (!mounted) return;
                                ScaffoldMessenger.maybeOf(context)
                                    ?.showSnackBar(
                                  SnackBar(content: Text(msg)),
                                );
                                return;
                              }
                              if (v == 'configure') {
                                configureIndicators();
                                return;
                              }
                              setState(() {
                                switch (v) {
                                  case 'SMA20':
                                    smaOn = !smaOn;
                                    break;
                                  case 'SMA200':
                                    sma200On = !sma200On;
                                    break;
                                  case 'EMA50':
                                    emaOn = !emaOn;
                                    break;
                                  case 'RSI14':
                                    rsiOn = !rsiOn;
                                    break;
                                  case 'MACD':
                                    macdOn = !macdOn;
                                    break;
                                  case 'BB20':
                                    bollingerOn = !bollingerOn;
                                    break;
                                  default:
                                    final n = int.parse(v.substring(3));
                                    extraEmas.contains(n)
                                        ? extraEmas.remove(n)
                                        : extraEmas.add(n);
                                }
                              });
                            },
                            itemBuilder: (_) => [
                              if (widget.onRefreshSignals != null) ...[
                                const PopupMenuItem(
                                  value: 'refresh_signals',
                                  child: Row(
                                    children: [
                                      Icon(Icons.refresh,
                                          size: 18,
                                          color: Color(0xFF2ECC71)),
                                      SizedBox(width: 8),
                                      Text('Refresh signals'),
                                    ],
                                  ),
                                ),
                                const PopupMenuDivider(),
                              ],
                              const PopupMenuItem(
                                value: 'configure',
                                child: Text('Indicator settings…'),
                              ),
                              for (final item in <(String, String, bool)>[
                                ('SMA20', 'SMA 20', smaOn),
                                ('SMA200', 'SMA 200', sma200On),
                                ('EMA9', 'EMA 9', extraEmas.contains(9)),
                                ('EMA21', 'EMA 21', extraEmas.contains(21)),
                                ('EMA50', 'EMA $emaPeriod', emaOn),
                                ('EMA200', 'EMA 200', extraEmas.contains(200)),
                                ('RSI14', 'RSI $rsiPeriod', rsiOn),
                                (
                                  'MACD',
                                  'MACD $macdFast/$macdSlow/$macdSignalPeriod',
                                  macdOn,
                                ),
                                ('BB20', 'Bollinger 20 / 2', bollingerOn),
                              ])
                                CheckedPopupMenuItem(
                                  value: item.$1,
                                  checked: item.$3,
                                  child: Text(item.$2),
                                ),
                            ],
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Indicators',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Icon(
                                    Icons.arrow_drop_down,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (widget.onAlertPrice != null)
                            _indChip(
                              'Alert',
                              alertMode,
                              const Color(0xFF2ECC71),
                              () => setState(() {
                                alertMode = !alertMode;
                                if (alertMode) {
                                  drawMode = false;
                                  trendMode = false;
                                  fibMode = false;
                                }
                              }),
                            ),
                          if (widget.onReplay != null)
                            _indChip(
                              'Replay',
                              widget.replayOn,
                              const Color(0xFF4EA1FF),
                              widget.onReplay!,
                            ),
                          _indChip(
                            'Draw',
                            drawMode,
                            const Color(0xFF2ECC71),
                            () => setState(() {
                              alertMode = false;
                              drawMode = !drawMode;
                              if (drawMode) {
                                trendMode = false;
                                fibMode = false;
                                rectMode = false;
                                channelMode = false;
                                rulerMode = false;
                              }
                            }),
                          ),
                          _indChip(
                            'Trend',
                            trendMode,
                            const Color(0xFF6FD3E0),
                            () => setState(() {
                              alertMode = false;
                              trendMode = !trendMode;
                              if (trendMode) {
                                drawMode = false;
                                fibMode = false;
                                rectMode = false;
                                channelMode = false;
                                rulerMode = false;
                              }
                              pendingTrend = null;
                            }),
                          ),
                          _indChip(
                            'Fib',
                            fibMode,
                            const Color(0xFF2ECC71),
                            () => setState(() {
                              alertMode = false;
                              fibMode = !fibMode;
                              if (fibMode) {
                                drawMode = false;
                                trendMode = false;
                                rectMode = false;
                                channelMode = false;
                                rulerMode = false;
                              }
                              pendingFib = null;
                            }),
                          ),
                          _indChip(
                            'Sess',
                            sessionShadingOn,
                            const Color(0xFF5B8DEF),
                            () => setState(
                              () => sessionShadingOn = !sessionShadingOn,
                            ),
                          ),
                          _indChip(
                            'PD/PW',
                            prevLevelsOn,
                            const Color(0xFF4EA1FF),
                            () => setState(() => prevLevelsOn = !prevLevelsOn),
                          ),
                          _indChip(
                            'Rect',
                            rectMode,
                            const Color(0xFF6FD3E0),
                            () => setState(() {
                              alertMode = false;
                              rectMode = !rectMode;
                              if (rectMode) {
                                drawMode = false;
                                trendMode = false;
                                fibMode = false;
                                channelMode = false;
                                rulerMode = false;
                              }
                              pendingRect = null;
                            }),
                          ),
                          _indChip(
                            'Chan',
                            channelMode,
                            const Color(0xFF9B8CFF),
                            () => setState(() {
                              alertMode = false;
                              channelMode = !channelMode;
                              if (channelMode) {
                                drawMode = false;
                                trendMode = false;
                                fibMode = false;
                                rectMode = false;
                                rulerMode = false;
                              }
                              pendingChannel = null;
                              channelStage = 0;
                            }),
                          ),
                          _indChip(
                            'Ruler',
                            rulerMode,
                            const Color(0xFF2ECC71),
                            () => setState(() {
                              alertMode = false;
                              rulerMode = !rulerMode;
                              if (rulerMode) {
                                drawMode = false;
                                trendMode = false;
                                fibMode = false;
                                rectMode = false;
                                channelMode = false;
                              }
                              pendingRuler = null;
                            }),
                          ),
                          _indChip(
                            'Magnet',
                            magnetOn,
                            const Color(0xFF2ECC71),
                            () => setState(() => magnetOn = !magnetOn),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (loading)
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF2ECC71),
                      ),
                    ),
                  if (_hasDrawings) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: _confirmClearAll,
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.delete_sweep,
                          size: 18,
                          color: Color(0xFFF27EA9),
                        ),
                      ),
                    ),
                  ],
                  if (!widget.expand) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () async {
                        final layout = await Navigator.of(context)
                            .push<Map<String, dynamic>>(
                              MaterialPageRoute(
                                builder: (_) => FullscreenChartPage(
                                  loader: widget.loader,
                                  livePrice: chartPrice,
                                  rangeMode: usingRange,
                                  onAlertPrice: widget.onAlertPrice,
                                  initialLayout: layoutSnapshot(),
                                  marketUpdates: widget.marketUpdates,
                                  marketSnapshot: widget.marketSnapshot,
                                ),
                              ),
                            );
                        if (mounted && layout != null) {
                          setState(
                            () => usingRange = layout['rangeMode'] == true,
                          );
                          applyPreset(layout);
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.fullscreen,
                          size: 18,
                          color: Color(0xFF93A3BD),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              const SizedBox(height: 6),
              _legend(dim),
              if (market.positions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    market.summary,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF93A3BD),
                    ),
                  ),
                ),
              if ((rsiOn && candles.length <= rsiPeriod) ||
                  (emaOn && candles.length < emaPeriod) ||
                  (macdOn && candles.length < macdSlow + macdSignalPeriod - 1))
                const Text(
                  'More candle history needed for selected indicators.',
                  style: TextStyle(fontSize: 10, color: Color(0xFF93A3BD)),
                ),
              const SizedBox(height: 4),
              if (widget.expand)
                Expanded(child: _body())
              else
                SizedBox(
                  // TradingView feel: the chart dominates the screen. When a
                  // parent bounds our height (embedded panels, test harnesses),
                  // leave room for the header/toolbar/legend chrome instead of
                  // overflowing.
                  height: () {
                    // TradingView feel: the chart dominates the screen. Applies
                    // when the parent lets us grow (the trade page scrolls);
                    // bounded embeds keep the compact 220px chart.
                    if (rootCons.maxHeight.isFinite) {
                      return 220 + _rsiHeight + _macdHeight;
                    }
                    return math.max(
                          MediaQuery.of(context).size.height * 0.55,
                          340.0,
                        ) +
                        _rsiHeight +
                        _macdHeight;
                  }(),
                  child: _body(),
                ),
              if (!widget.expand && candles.length >= 50) _biasStrip(),
            ],
          ),
        );
      },
    );
  }

  /// Trend bias strip (spec: S/R + trend readout). Rule-based read of the
  /// candles and drawn levels already on the chart - reasons listed, never
  /// a prediction.
  Widget _biasStrip() {
    const green = Color(0xFF2ECC71);
    const red = Color(0xFFFF6B6B);
    const dim = Color(0xFF93A3BD);
    final r = analyzeBias(candles, hLines.map((e) => e.price).toList());
    final color = r.bias == TrendBias.bullish
        ? green
        : r.bias == TrendBias.bearish
        ? red
        : dim;
    final label = r.bias == TrendBias.bullish
        ? 'Bullish'
        : r.bias == TrendBias.bearish
        ? 'Bearish'
        : 'Neutral';
    return GestureDetector(
      onTap: () => setState(() => biasExpanded = !biasExpanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.circle, size: 8, color: color),
              const SizedBox(width: 6),
              const Text(
                'Trend bias: ',
                style: TextStyle(color: dim, fontSize: 11),
              ),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Icon(
                biasExpanded ? Icons.expand_less : Icons.expand_more,
                size: 16,
                color: dim,
              ),
            ],
          ),
          if (biasExpanded) ...[
            const SizedBox(height: 4),
            for (final f in r.factors)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.score > 0 ? '+' : (f.score < 0 ? '-' : '·'),
                      style: TextStyle(
                        color: f.score > 0 ? green : (f.score < 0 ? red : dim),
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        f.text,
                        style: const TextStyle(
                          color: Color(0xFFB9C0CE),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            const Text(
              'Rule-based read of the current chart. Not a prediction.',
              style: TextStyle(
                color: dim,
                fontSize: 10,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _indChip(String label, bool on, Color color, VoidCallback tap) =>
      GestureDetector(
        onTap: tap,
        child: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: on ? color.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: on ? color : const Color(0xFF1E293F)),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: on ? color : const Color(0xFF93A3BD),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );

  Widget _legend(Color dim) {
    Candle? c;
    if (selected != null && _drawn.isNotEmpty) {
      c = _drawn[selected!.clamp(0, _drawn.length - 1)];
    } else if (candles.isNotEmpty) {
      c = _liveCandles.last; // forming bar folded with the live quote
    }
    if (error != null) {
      return Text(
        error!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Color(0xFFE0654F), fontSize: 11),
      );
    }
    if (c == null) {
      return Text(
        widget.loader == null
            ? 'Loading real candles...'
            : 'Loading real candles...',
        style: TextStyle(color: dim, fontSize: 11),
      );
    }
    final up = c.close >= c.open;
    final col = up ? const Color(0xFF2EC27E) : const Color(0xFFE0654F);
    String f(double v) => v.toStringAsFixed(2);
    return Text(
      'O ${f(c.open)}  H ${f(c.high)}  L ${f(c.low)}  C ${f(c.close)}',
      style: TextStyle(color: col, fontSize: 11, fontFamily: 'Roboto'),
    );
  }

  Widget _body() {
    if (widget.loader == null) {
      return const Center(
        child: Text(
          'Loading real candles...',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF93A3BD), fontSize: 12),
        ),
      );
    }
    if (candles.isEmpty && loading) {
      return const Center(
        child: Text(
          'Fetching real candles...',
          style: TextStyle(color: Color(0xFF93A3BD), fontSize: 12),
        ),
      );
    }
    if (candles.isEmpty) {
      // The legend above the chart already shows the error detail.
      return const Center(
        child: Text(
          'No candles returned',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF93A3BD), fontSize: 12),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, cons) {
        final chartGesture = GestureDetector(
          // Draw mode keeps pan for drag-moving levels; outside Draw, a
          // one-finger drag scrolls the chart and pinch zooms it. Crosshair
          // mode (MT5) owns the drag: it moves the crosshair instead.
          onPanDown: drawMode
              ? (d) => _dragLineStart(
                  d.localPosition,
                  Size(cons.maxWidth, cons.maxHeight),
                )
              : null,
          onPanUpdate: drawMode
              ? (d) => _dragLineUpdate(
                  d.localPosition,
                  Size(cons.maxWidth, cons.maxHeight),
                )
              : null,
          onPanEnd: drawMode ? (_) => _dragLineEnd() : null,
          onScaleStart: drawMode || rectMode || channelMode || rulerMode
              ? null
              : (d) {
                  _stopKinetic();
                  _gesturePointers = d.pointerCount;
                  _axisDrag =
                      d.pointerCount == 1 &&
                      d.localFocalPoint.dx >= cons.maxWidth - rightPad;
                  _axisStartY = d.localFocalPoint.dy;
                  _axisStartScale = _priceScale;
                  _panStartScroll = scrollCandles;
                  _panStartX = d.localFocalPoint.dx;
                  _scaleStartVC = _vc.toDouble();
                  // Focal-anchored pinch: remember which candle sits under
                  // the focal point so it stays put while zooming.
                  final plotW0 = cons.maxWidth - rightPad;
                  final frac0 = plotW0 > 0
                      ? d.localFocalPoint.dx / plotW0
                      : 0.5;
                  _scaleStartIndexFloat =
                      (_drawn.length - _vc - scrollCandles) + frac0 * _vc;
                },
          onScaleUpdate: drawMode || rectMode || channelMode || rulerMode
              ? null
              : (d) {
                  final n = _drawn.length;
                  if (n == 0) return;
                  if (crosshairMode && d.pointerCount == 1) {
                    // MT5 crosshair mode: the drag moves the crosshair.
                    setState(() => crosshairPos = d.localFocalPoint);
                    return;
                  }
                  if (_axisDrag) {
                    // Price-axis drag: vertical stretch around the mid price
                    // (TradingView price-scale behavior). Down = expand.
                    setState(() {
                      _priceScale =
                          (_axisStartScale *
                                  math.exp(
                                    (d.localFocalPoint.dy - _axisStartY) *
                                        0.004,
                                  ))
                              .clamp(0.2, 20.0);
                    });
                    return;
                  }
                  if (d.pointerCount >= 2) {
                    setState(() {
                      final v = (_scaleStartVC / d.scale).round();
                      final vcNew = v < 8 ? 8 : (v > n ? n : v);
                      visibleOverride = vcNew;
                      // Keep the candle under the original focal point
                      // stationary (TradingView pinch feel).
                      final plotW = cons.maxWidth - rightPad;
                      final frac = plotW > 0 ? _panStartX / plotW : 0.5;
                      final maxScroll = (n - vcNew) > 0
                          ? (n - vcNew).toDouble()
                          : 0.0;
                      scrollCandles =
                          (n - vcNew - (_scaleStartIndexFloat - frac * vcNew))
                              .clamp(-5.0, maxScroll);
                    });
                  } else {
                    final plotW = cons.maxWidth - 52.0;
                    final step = plotW / _vc;
                    if (step <= 0) return;
                    setState(() {
                      final maxScroll = (n - _vc) > 0
                          ? (n - _vc).toDouble()
                          : 0.0;
                      scrollCandles =
                          (_panStartScroll +
                                  (d.localFocalPoint.dx - _panStartX) / step)
                              .clamp(-5.0, maxScroll);
                    });
                  }
                },
          onScaleEnd: drawMode || rectMode || channelMode || rulerMode
              ? null
              : (d) {
                  if (!_axisDrag && !crosshairMode && _gesturePointers == 1) {
                    _startKinetic(
                      d.velocity.pixelsPerSecond.dx,
                      cons.maxWidth - rightPad,
                    );
                  }
                  _axisDrag = false;
                },
          onTapDown: (d) {
            if (crosshairMode) {
              setState(() => crosshairPos = d.localPosition);
              return;
            }
            if (trendMode) {
              _trendAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            } else if (fibMode) {
              _fibAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            } else if (rectMode) {
              _rectAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            } else if (channelMode) {
              _channelAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            } else if (rulerMode) {
              _rulerAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            } else if (!_positionPillHit(
              d.localPosition,
              Size(cons.maxWidth, cons.maxHeight),
            )) {
              _pick(d.localPosition, cons.maxWidth);
            }
          },
          onTapUp: (d) {
            // TradingView-style double-tap reset (manual detection: a real
            // onDoubleTap recognizer would delay every single tap in the
            // gesture arena). Chart area only, plain browse mode only.
            if (!drawMode &&
                !trendMode &&
                !fibMode &&
                !rectMode &&
                !channelMode &&
                !rulerMode &&
                !crosshairMode &&
                !alertMode &&
                d.localPosition.dx < cons.maxWidth - rightPad) {
              final now = DateTime.now();
              if (now.difference(_lastChartTap).inMilliseconds < 300) {
                _lastChartTap = DateTime.fromMillisecondsSinceEpoch(0);
                setState(() {
                  visibleOverride = null;
                  scrollCandles = 0;
                  _priceScale = 1.0;
                });
                return;
              }
              _lastChartTap = now;
            }
            // Draw-mode add/remove lives on tap-UP so a drag-move (pan wins
            // the arena) never deletes the line being moved.
            if (!drawMode &&
                !trendMode &&
                !fibMode &&
                widget.onAlertPrice != null &&
                (alertMode || d.localPosition.dx >= cons.maxWidth - rightPad)) {
              final price = _priceAtY(
                d.localPosition.dy,
                Size(cons.maxWidth, cons.maxHeight),
              );
              if (price != null && price.isFinite && price > 0)
                widget.onAlertPrice!(double.parse(price.toStringAsFixed(2)));
            }
            if (drawMode) {
              _drawAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            }
          },
          onLongPressStart: (d) {
            // Press-and-hold crosshair (TradingView-style) when the hold
            // does not land on an existing drawing; line editing unchanged.
            if (!drawMode &&
                !trendMode &&
                !fibMode &&
                !rectMode &&
                !channelMode &&
                !rulerMode &&
                !alertMode &&
                !_anyDrawingHit(
                  d.localPosition,
                  Size(cons.maxWidth, cons.maxHeight),
                )) {
              setState(() {
                _longPressCrosshair = true;
                crosshairMode = true;
                crosshairPos = d.localPosition;
              });
            } else {
              _editLineAt(d.localPosition, Size(cons.maxWidth, cons.maxHeight));
            }
          },
          onLongPressMoveUpdate: (d) {
            if (_longPressCrosshair) {
              setState(() => crosshairPos = d.localPosition);
            }
          },
          onLongPressEnd: (_) {
            _longPressCrosshair = false; // crosshair stays until toggled off
          },
          child: CustomPaint(
            size: Size(cons.maxWidth, cons.maxHeight),
            painter: CandlePainter(
              candles: _liveCandles,
              sessionShading: sessionShadingOn,
              prevDayHL: prevLevelsOn ? previousDayHL(candles) : null,
              prevWeekHL: prevLevelsOn ? previousWeekHL(candles) : null,
              priceScale: _priceScale,
              firstVisible: _fv,
              visibleCount: _vc,
              livePrice: chartPrice,
              now: _chartNow(),
              reserveTopLeft: widget.chromeless && widget.expand,
              showCountdown: market.fresh,
              bid: market.bid,
              ask: showAskLine ? market.ask : null,
              strategySegments: strategySegments,
              crosshair: crosshairMode ? crosshairPos : null,
              chartStyle: chartStyle,
              positions: market.positions,
              macdSlow: macdSlow,
              macdSignalPeriod: macdSignalPeriod,
              selected: selected,
              hLines: hLines,
              trendLines: trendLines,
              pendingTrend: pendingTrend,
              rects: rects,
              pendingRect: pendingRect,
              channels: channels,
              pendingChannel: pendingChannel,
              rulers: rulers,
              pendingRuler: pendingRuler,
              fibs: fibs,
              pendingFib: pendingFib,
              extraEmas: {for (final p in extraEmas) p: ema(candles, p)},
              bands: bollingerOn ? bollinger(candles) : null,
              sma: smaOn ? sma(candles, 20) : null,
              sma200: sma200On ? sma(candles, 200) : null,
              smaPeriod: 20,
              ema: emaOn ? ema(candles, emaPeriod) : null,
              emaPeriod: emaPeriod,
              signalZones: widget.signalZones,
              signalStats: widget.signalStats,
              fvgStats: widget.fvgStats,
              rsi: rsiOn ? rsi(candles, rsiPeriod) : null,
              macdLine: macdOn
                  ? macd(
                      candles,
                      fast: macdFast,
                      slow: macdSlow,
                      signalPeriod: macdSignalPeriod,
                    ).$1
                  : null,
              macdSignal: macdOn
                  ? macd(
                      candles,
                      fast: macdFast,
                      slow: macdSlow,
                      signalPeriod: macdSignalPeriod,
                    ).$2
                  : null,
              macdHist: macdOn
                  ? macd(
                      candles,
                      fast: macdFast,
                      slow: macdSlow,
                      signalPeriod: macdSignalPeriod,
                    ).$3
                  : null,
              rsiPeriod: rsiPeriod,
            ),
          ),
        );
        // MT5 "Go to..." chip: appears when the chart is scrolled back;
        // tapping returns to the newest bar and re-pins auto-scroll.
        return Stack(
          children: [
            Positioned.fill(child: chartGesture),
            if (scrollCandles > 0.5)
              Positioned(
                right: 8,
                bottom: 8,
                child: InkWell(
                  onTap: () => setState(() => scrollCandles = 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293F),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF2ECC71)),
                    ),
                    child: const Text(
                      'Go to \u25B6|',
                      style: TextStyle(
                        color: Color(0xFF2ECC71),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// XM360 open-trade pill hit test, using the same geometry helper as
  /// the painter. Returns true when a pill consumed the tap.
  bool _positionPillHit(Offset pos, Size size) {
    final cb = widget.onPositionTap;
    final positions = market.positions;
    if (cb == null || positions.isEmpty || candles.isEmpty) return false;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotW = size.width - rightPad;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (plotW <= 0 || plotH <= 0) return false;
    var (hi, lo) = _visiblePriceRange();
    for (final z in widget.signalZones) {
      hi = math.max(hi, z.high);
      lo = math.min(lo, z.low);
    }
    final pad = math.max((hi - lo) * 0.05, 0.01);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    if (!(hi > lo)) return false;
    double yOf(double v) => plotH * (1 - (v - lo) / (hi - lo));
    for (final pill in positionPills(positions, plotW, plotH, yOf)) {
      if (pill.rect.inflate(4).contains(pos)) {
        cb(positions[pill.index].id, pill.closeRect.inflate(4).contains(pos));
        return true;
      }
    }
    return false;
  }

  void _pick(Offset pos, double width) {
    final plotW = width - rightPad;
    if (plotW <= 0 || _drawn.isEmpty) return;
    final n = _drawn.length;
    var i = (_fv + (pos.dx / plotW) * _vc).floor();
    if (i < 0) i = 0;
    if (i > n - 1) i = n - 1;
    setState(() => selected = i);
  }

  /// Index of a trend line within ~10px of the tap (pixel space), else -1.
  int _trendHit(Offset pos, Size plotSize, double hi, double lo) {
    if (trendLines.isEmpty || candles.length < 2) return -1;
    final plotW = plotSize.width - rightPad;
    final plotH = plotSize.height;
    final n = candles.length;
    double yOf(double v) => plotH * (1 - (v - lo) / (hi - lo));
    double idxAt(DateTime t) {
      final t0 = candles.first.time.millisecondsSinceEpoch;
      final tN = candles.last.time.millisecondsSinceEpoch;
      if (tN == t0) return 0;
      return (t.millisecondsSinceEpoch - t0) / (tN - t0) * (n - 1);
    }

    final stepI = plotW / _vc;
    for (int k = 0; k < trendLines.length; k++) {
      final l = trendLines[k];
      final x1 = stepI * (idxAt(l.t1) - _fv + 0.5);
      final x2 = stepI * (idxAt(l.t2) - _fv + 0.5);
      if ((x2 - x1).abs() < 1e-6) continue;
      final y1 = yOf(l.p1), y2 = yOf(l.p2);
      final m = (y2 - y1) / (x2 - x1);
      final yAtTap = y1 + m * (pos.dx - x1);
      if ((yAtTap - pos.dy).abs() < 10) return k;
    }
    return -1;
  }

  /// Trend mode: first tap anchors one end (candle time + price), second
  /// tap completes the line. Anchored by time so it tracks the market.
  /// Magnet snap: pull an anchor price to the nearest high/low of the
  /// candle under it when close enough (TradingView magnet behavior).
  double _snapPrice(double price, int candleIdx, double hi, double lo) {
    if (!magnetOn || candleIdx < 0 || candleIdx >= candles.length) {
      return price;
    }
    final range = hi - lo;
    if (range <= 0) return price;
    final threshold = range * 0.025;
    final c = candles[candleIdx];
    var best = price;
    var bestD = threshold;
    for (final cand in [c.high, c.low]) {
      final d = (cand - price).abs();
      if (d < bestD) {
        bestD = d;
        best = cand;
      }
    }
    return best;
  }

  /// Shared anchor resolution for the two-anchor drawing tools: maps a tap
  /// to (candle time, snapped price), or null when off the plot.
  (DateTime, double)? _anchorAt(Offset pos, Size size) {
    final plotW = size.width - rightPad;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (pos.dy < 0 || pos.dy > plotH || pos.dx < 0 || pos.dx > plotW) {
      return null;
    }
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    var price = lo + (1 - pos.dy / plotH) * (hi - lo);
    final n = candles.length;
    var i = (_fv + (pos.dx / plotW) * _vc).floor();
    if (i < 0) i = 0;
    if (i > n - 1) i = n - 1;
    price = _snapPrice(price, i, hi, lo);
    return (candles[i].time, price);
  }

  void _rectAt(Offset pos, Size size) {
    final a = _anchorAt(pos, size);
    if (a == null) return;
    setState(() {
      final p = pendingRect;
      if (p == null) {
        pendingRect = TrendLine(a.$1, a.$2, a.$1, a.$2);
      } else {
        _pushUndo();
        rects.add(TrendLine(p.t1, p.p1, a.$1, a.$2));
        pendingRect = null;
        _saveRects();
      }
    });
  }

  void _channelAt(Offset pos, Size size) {
    final a = _anchorAt(pos, size);
    if (a == null) return;
    setState(() {
      if (channelStage == 0) {
        pendingChannel = Channel(a.$1, a.$2, a.$1, a.$2, 0);
        channelStage = 1;
      } else if (channelStage == 1) {
        final p = pendingChannel!;
        pendingChannel = Channel(p.t1, p.p1, a.$1, a.$2, 0);
        channelStage = 2;
      } else {
        final p = pendingChannel!;
        // Third tap: parallel line passes through this price at its time.
        // dp is the price offset of the parallel line (constant in price).
        final t1ms = p.t1.millisecondsSinceEpoch;
        final t2ms = p.t2.millisecondsSinceEpoch;
        final ams = a.$1.millisecondsSinceEpoch;
        final onLine = t2ms == t1ms
            ? p.p2
            : p.p1 + (p.p2 - p.p1) * (ams - t1ms) / (t2ms - t1ms);
        _pushUndo();
        channels.add(Channel(p.t1, p.p1, p.t2, p.p2, a.$2 - onLine));
        pendingChannel = null;
        channelStage = 0;
        _saveChannels();
      }
    });
  }

  void _rulerAt(Offset pos, Size size) {
    final a = _anchorAt(pos, size);
    if (a == null) return;
    setState(() {
      final p = pendingRuler;
      if (p == null) {
        pendingRuler = TrendLine(a.$1, a.$2, a.$1, a.$2);
      } else {
        _pushUndo();
        rulers.add(TrendLine(p.t1, p.p1, a.$1, a.$2));
        pendingRuler = null;
        _saveRulers();
      }
    });
  }

  void _trendAt(Offset pos, Size size) {
    if (candles.isEmpty) return;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotW = size.width - rightPad;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (pos.dy < 0 || pos.dy > plotH || pos.dx < 0 || pos.dx > plotW) return;
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    var price = lo + (1 - pos.dy / plotH) * (hi - lo);
    final n = candles.length;
    var i = (_fv + (pos.dx / plotW) * _vc).floor();
    if (i < 0) i = 0;
    if (i > n - 1) i = n - 1;
    price = _snapPrice(price, i, hi, lo);
    final t = candles[i].time;
    setState(() {
      final p = pendingTrend;
      if (p == null) {
        pendingTrend = TrendLine(t, price, t, price);
      } else {
        if (t == p.t1) return; // same candle - ignore
        _pushUndo();
        trendLines.add(TrendLine(p.t1, p.p1, t, price));
        pendingTrend = null;
        _saveTrends();
      }
    });
  }

  /// Index of a fib whose level line passes within ~10px of the tap.
  int _fibHit(Offset pos, Size plotSize, double hi, double lo) {
    if (fibs.isEmpty) return -1;
    const fibFs = [0.0, 0.236, 0.382, 0.5, 0.618, 0.786, 1.0];
    final plotH = plotSize.height;
    double yOf(double v) => plotH * (1 - (v - lo) / (hi - lo));
    for (int k = 0; k < fibs.length; k++) {
      final f = fibs[k];
      for (final frac in fibFs) {
        final price = f.p2 + (f.p1 - f.p2) * frac;
        if ((yOf(price) - pos.dy).abs() < 10) return k;
      }
    }
    return -1;
  }

  /// Fib mode: first tap anchors one swing point, second tap completes the
  /// retracement. Levels are derived from the two anchor prices only.
  void _fibAt(Offset pos, Size size) {
    if (candles.isEmpty) return;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotW = size.width - rightPad;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (pos.dy < 0 || pos.dy > plotH || pos.dx < 0 || pos.dx > plotW) return;
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    var price = lo + (1 - pos.dy / plotH) * (hi - lo);
    final n = candles.length;
    var i = (_fv + (pos.dx / plotW) * _vc).floor();
    if (i < 0) i = 0;
    if (i > n - 1) i = n - 1;
    price = _snapPrice(price, i, hi, lo);
    final t = candles[i].time;
    setState(() {
      final p = pendingFib;
      if (p == null) {
        pendingFib = TrendLine(t, price, t, price);
      } else {
        if (t == p.t1) return; // same candle - ignore
        _pushUndo();
        fibs.add(TrendLine(p.t1, p.p1, t, price));
        pendingFib = null;
        _saveFibs();
      }
    });
  }

  /// Shared y->price mapping for draw gestures.
  double? _priceAtY(double dy, Size size) {
    if (candles.isEmpty) return null;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (dy < 0 || dy > plotH) return null;
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    return lo + (1 - dy / plotH) * (hi - lo);
  }

  /// Spec 9 (move): in Draw mode, dragging from an existing level moves it
  /// to follow the finger; the new price saves when the drag ends.
  void _dragLineStart(Offset pos, Size size) {
    final price = _priceAtY(pos.dy, size);
    if (price == null) return;
    double hi = -double.infinity, lo = double.infinity;
    for (final c in candles) {
      hi = hi > c.high ? hi : c.high;
      lo = lo < c.low ? lo : c.low;
    }
    final range = hi - lo;
    final hit = hLines.indexWhere(
      (l) => (l.price - price).abs() < range * 0.02,
    );
    if (hit >= 0) _pushUndo();
    setState(() => _dragLineIdx = hit >= 0 ? hit : null);
  }

  void _dragLineUpdate(Offset pos, Size size) {
    final idx = _dragLineIdx;
    if (idx == null) return;
    final price = _priceAtY(pos.dy, size);
    if (price == null) return;
    setState(() => hLines[idx] = DrawnLine(price, hLines[idx].name));
  }

  void _dragLineEnd() {
    if (_dragLineIdx == null) return;
    setState(() => _dragLineIdx = null);
    _saveLines();
  }

  /// Draw mode: convert the tap's y position to a price and add a
  /// horizontal line; tapping near an existing line removes it.
  void _drawAt(Offset pos, Size size) {
    if (candles.isEmpty) return;
    const bottomPad = 16.0;
    final paneH = chartPaneHeight(size.height, _rsiHeight > 0, _macdHeight > 0);
    final rsiH = _rsiHeight > 0 ? paneH : 0.0;
    final macdH = _macdHeight > 0 ? paneH : 0.0;
    final plotH = size.height - bottomPad - rsiH - macdH;
    if (pos.dy < 0 || pos.dy > plotH) return;
    var (hi, lo) = _visiblePriceRange();
    final pad = ((hi - lo) * 0.05).clamp(0.01, double.infinity);
    hi += pad;
    lo -= pad;
    final scaled = _applyPriceScale(hi, lo);
    hi = scaled.$1;
    lo = scaled.$2;
    final price = lo + (1 - pos.dy / plotH) * (hi - lo);
    // remove if tapping within 1% of range of an existing line
    final range = hi - lo;
    final hit = hLines.indexWhere(
      (l) => (l.price - price).abs() < range * 0.02,
    );
    setState(() {
      if (hit >= 0) {
        _pushUndo();
        hLines.removeAt(hit);
      } else {
        _pushUndo();
        hLines.add(DrawnLine(price, 'Level ${hLines.length + 1}'));
      }
    });
    _saveLines();
  }
}
