part of 'candle_chart.dart';

/// Fullscreen chart (user request): same real candle source and live
/// price, landscape while open, orientation restored on close.
class FullscreenChartPage extends StatefulWidget {
  final CandleLoader? loader;
  final ValueChanged<double>? onAlertPrice;
  final double? livePrice;
  final bool rangeMode;
  final Map<String, dynamic>? initialLayout;
  final Listenable? marketUpdates;
  final ChartMarketSnapshot Function()? marketSnapshot;
  final VoidCallback? onReplay;
  final bool replayOn;
  final List<SignalZone> signalZones;
  final (int, int)? signalStats;

  /// FVG strategy counter (correct, failed) decided today.
  final (int, int)? fvgStats;
  final Future<String> Function()? onRefreshSignals;

  /// Floating SELL/BUY pills over the chart (broker reference): the page
  /// reports the side; the caller opens its order flow.
  final ValueChanged<String>? onTradeSide;
  const FullscreenChartPage({
    super.key,
    this.loader,
    this.onAlertPrice,
    this.onReplay,
    this.replayOn = false,
    this.onTradeSide,
    this.signalZones = const [],
    this.signalStats,
    this.fvgStats,
    this.onRefreshSignals,
    this.livePrice,
    this.rangeMode = false,
    this.initialLayout,
    this.marketUpdates,
    this.marketSnapshot,
  });

  @override
  State<FullscreenChartPage> createState() => _FullscreenChartPageState();
}

class _FullscreenChartPageState extends State<FullscreenChartPage> {
  final chartKey = GlobalKey<CandleChartPanelState>();
  Timer? _clockTimer;

  /// Named chart templates (indicators/style/view), stored on-device.
  Map<String, Map<String, dynamic>> _templates = {};

  bool get _isTest => Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    // Portrait editor (broker reference layout).
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    if (!_isTest) {
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
    _loadTemplates();
  }

  Future<void> _loadTemplates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('sona_chart_templates');
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        _templates = m.map(
            (k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
      });
    } catch (_) {}
  }

  Future<void> _saveTemplates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sona_chart_templates', jsonEncode(_templates));
    } catch (_) {}
  }

  Future<void> _openTemplates() async {
    final st = chartKey.currentState;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: const Color(0xFF0D1526),
          title: const Text('Templates',
              style: TextStyle(color: Colors.white, fontSize: 15)),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.save_outlined,
                      color: Colors.white70),
                  title: const Text('Save current as template',
                      style: TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await _saveTemplateAs();
                  },
                ),
                if (_templates.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'No saved templates yet. A template remembers the chart '
                      'style, indicators and zoom - not drawings.',
                      style: TextStyle(color: Color(0xFF93A3BD), fontSize: 12),
                    ),
                  )
                else
                  for (final name in _templates.keys.toList())
                    ListTile(
                      dense: true,
                      title: Text(name,
                          style: const TextStyle(color: Colors.white)),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Color(0xFFF27EA9), size: 20),
                        onPressed: () async {
                          _templates.remove(name);
                          await _saveTemplates();
                          setDlg(() {});
                          setState(() {});
                        },
                      ),
                      onTap: () {
                        final layout = _templates[name];
                        if (st != null && layout != null) {
                          st.applyPreset(Map<String, dynamic>.from(layout));
                        }
                        Navigator.of(ctx).pop();
                      },
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveTemplateAs() async {
    final st = chartKey.currentState;
    if (st == null) return;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D1526),
        title: const Text('Template name',
            style: TextStyle(color: Colors.white, fontSize: 15)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'e.g. Scalp 5m EMA',
            hintStyle: TextStyle(color: Color(0xFF93A3BD)),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    _templates[name] = st.layoutSnapshot();
    await _saveTemplates();
    setState(() {});
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  static const _dim = Color(0xFF93A3BD);
  static const _active = Color(0xFF2E5CFF);

  void _pop() {
    Navigator.of(context).pop(chartKey.currentState?.layoutSnapshot());
  }

  /// Exactly one drawing mode at a time (mirrors the toolbar chips).
  void _mode(void Function(CandleChartPanelState st) apply) {
    final st = chartKey.currentState;
    if (st == null) return;
    st.setState(() {
      st.alertMode = false;
      st.drawMode = false;
      st.trendMode = false;
      st.fibMode = false;
      st.rectMode = false;
      st.channelMode = false;
      st.rulerMode = false;
      apply(st);
    });
  }

  Widget _toolIcon(IconData icon,
      {bool active = false, bool enabled = true, VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: active ? _active : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 19,
            color: !enabled
                ? _dim.withValues(alpha: 0.35)
                : active
                    ? Colors.white
                    : Colors.white70,
          ),
        ),
      ),
    );
  }

  String _clockText() {
    final now = _isTest ? DateTime(2026, 10, 7, 15, 40, 2) : DateTime.now();
    final off = now.timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final oh = off.abs().inHours, om = off.abs().inMinutes % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)} '
        'UTC$sign$oh${om == 0 ? '' : ':${two(om)}'}';
  }

  @override
  Widget build(BuildContext context) {
    const bg = Colors.black;
    return PopScope<Map<String, dynamic>>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _pop();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: AnimatedBuilder(
            animation:
                widget.marketUpdates ?? const AlwaysStoppedAnimation(0),
            builder: (_, __) {
              final st = chartKey.currentState;
              if (st == null) {
                // The panel attaches after the first frame; rebuild once it
                // does so the timeframe label fills in.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() {});
                });
              }
              final snap = widget.marketSnapshot?.call();
              final bid = snap?.bid ?? widget.livePrice;
              final ask = snap?.ask ?? widget.livePrice;
              final spread =
                  (bid != null && ask != null) ? (ask - bid).abs() : null;
              return Column(
                children: [
                  // ---- top bar: X | symbol | search | layout ----
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: _pop,
                        ),
                        const Icon(Icons.widgets,
                            color: Color(0xFF2ECC71), size: 18),
                        const SizedBox(width: 6),
                        const Text(
                          'GOLD',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Icon(Icons.keyboard_arrow_down,
                            color: Colors.white70),
                        const Spacer(),
                        const Icon(Icons.search,
                            color: Color(0x557E8CA8)), // single instrument
                        const SizedBox(width: 14),
                        const Icon(Icons.space_dashboard_outlined,
                            color: Color(0x557E8CA8)), // templates pending
                        const SizedBox(width: 6),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFF1A2438)),
                  // ---- tool row ----
                  SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        const SizedBox(width: 8),
                        PopupMenuButton<String>(
                          onSelected: (code) {
                            final range = code.startsWith('range:');
                            st?.applyChartSelection(range: range, code: code);
                            setState(() {});
                          },
                          itemBuilder: (_) => [
                            for (final iv in intervals)
                              PopupMenuItem(value: iv.code, child: Text(iv.label)),
                            const PopupMenuDivider(),
                            for (final r in tradeRanges)
                              PopupMenuItem(value: r.code, child: Text(r.label)),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 8),
                            child: Text(
                              st?.interval.label ?? '',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13),
                            ),
                          ),
                        ),
                        _vr(),
                        IconButton(
                          icon: const Icon(Icons.candlestick_chart,
                              color: Colors.white70, size: 20),
                          onPressed: () => st?.cycleChartStyle(),
                        ),
                        _vr(),
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.functions,
                              color: Colors.white70, size: 20),
                          onSelected: (v) async {
                            if (v == 'refresh_signals') {
                              final cb = widget.onRefreshSignals;
                              if (cb == null) return;
                              final msg = await cb();
                              if (!mounted) return;
                              ScaffoldMessenger.maybeOf(context)
                                  ?.showSnackBar(SnackBar(content: Text(msg)));
                              return;
                            }
                            if (st == null) return;
                            st.setState(() {
                              switch (v) {
                                case 'sma':
                                  st.smaOn = !st.smaOn;
                                case 'ema':
                                  st.emaOn = !st.emaOn;
                                case 'sma200':
                                  st.sma200On = !st.sma200On;
                                case 'rsi':
                                  st.rsiOn = !st.rsiOn;
                                case 'macd':
                                  st.macdOn = !st.macdOn;
                              }
                            });
                          },
                          itemBuilder: (_) => [
                            if (widget.onRefreshSignals != null) ...[
                              const PopupMenuItem<String>(
                                value: 'refresh_signals',
                                child: Row(
                                  children: [
                                    Icon(Icons.refresh,
                                        size: 18, color: Color(0xFF2ECC71)),
                                    SizedBox(width: 8),
                                    Text('Refresh signals'),
                                  ],
                                ),
                              ),
                              const PopupMenuDivider(),
                            ],
                            _indItem('sma', 'SMA 20', st?.smaOn),
                            _indItem('ema', 'EMA 50', st?.emaOn),
                            _indItem('sma200', 'SMA 200', st?.sma200On),
                            _indItem('rsi', 'RSI 14', st?.rsiOn),
                            _indItem('macd', 'MACD', st?.macdOn),
                          ],
                        ),
                        _vr(),
                        IconButton(
                          icon: const Icon(Icons.grid_view,
                              color: Colors.white70, size: 20),
                          onPressed: _openTemplates,
                        ),
                        _vr(),
                        const Icon(Icons.add, color: Color(0x557E8CA8)),
                        _vr(),
                        IconButton(
                          icon: Icon(
                            Icons.undo,
                            size: 20,
                            color: st?.canUndo == true
                                ? Colors.white70
                                : const Color(0x557E8CA8),
                          ),
                          onPressed: () {
                            st?.undo();
                            setState(() {});
                          },
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.redo,
                            size: 20,
                            color: st?.canRedo == true
                                ? Colors.white70
                                : const Color(0x557E8CA8),
                          ),
                          onPressed: () {
                            st?.redo();
                            setState(() {});
                          },
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFF1A2438)),
                  // ---- chart + left toolbar ----
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 46,
                          decoration: const BoxDecoration(
                            border: Border(
                              right:
                                  BorderSide(color: Color(0xFF1A2438)),
                            ),
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                const SizedBox(height: 4),
                                _toolIcon(Icons.add,
                                    active: st?.crosshairMode == true,
                                    onTap: () => st?.setState(() =>
                                        st.crosshairMode =
                                            !st.crosshairMode)),
                                _toolIcon(Icons.show_chart,
                                    active: st?.trendMode == true,
                                    onTap: () =>
                                        _mode((s) => s.trendMode = true)),
                                _toolIcon(Icons.multiline_chart,
                                    active: st?.channelMode == true,
                                    onTap: () =>
                                        _mode((s) => s.channelMode = true)),
                                _toolIcon(Icons.crop_square,
                                    active: st?.rectMode == true,
                                    onTap: () =>
                                        _mode((s) => s.rectMode = true)),
                                _toolIcon(Icons.percent,
                                    active: st?.fibMode == true,
                                    onTap: () =>
                                        _mode((s) => s.fibMode = true)),
                                _toolIcon(Icons.brush,
                                    active: st?.drawMode == true,
                                    onTap: () =>
                                        _mode((s) => s.drawMode = true)),
                                _toolIcon(Icons.text_fields, enabled: false),
                                _toolIcon(Icons.emoji_emotions_outlined,
                                    enabled: false),
                                const Divider(
                                    color: Color(0xFF1A2438), height: 14),
                                _toolIcon(Icons.straighten,
                                    active: st?.rulerMode == true,
                                    onTap: () =>
                                        _mode((s) => s.rulerMode = true)),
                                _toolIcon(Icons.zoom_in, enabled: false),
                                const Divider(
                                    color: Color(0xFF1A2438), height: 14),
                                _toolIcon(Icons.vertical_align_center,
                                    active: st?.magnetOn == true,
                                    onTap: () => st?.setState(
                                        () => st.magnetOn = !st.magnetOn)),
                                _toolIcon(Icons.lock_outline, enabled: false),
                                _toolIcon(Icons.remove_red_eye_outlined,
                                    enabled: false),
                                _toolIcon(Icons.add_alert,
                                    active: st?.alertMode == true,
                                    onTap: () =>
                                        _mode((s) => s.alertMode = true)),
                                if (widget.onReplay != null)
                                  _toolIcon(Icons.play_circle_outline,
                                      active: widget.replayOn,
                                      onTap: widget.onReplay),
                                _toolIcon(Icons.delete_outline,
                                    onTap: () =>
                                        st?.clearDrawingsConfirmed()),
                                const SizedBox(height: 4),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CandleChartPanel(
                                  key: chartKey,
                                  initialLayout: widget.initialLayout,
                                  marketUpdates: widget.marketUpdates,
                                  marketSnapshot: widget.marketSnapshot,
                                  loader: widget.loader,
                                  onAlertPrice: widget.onAlertPrice,
                                  onReplay: widget.onReplay,
                                  replayOn: widget.replayOn,
                                  livePrice: widget.livePrice,
                                  expand: true,
                                  chromeless: true,
                                  rangeMode: widget.rangeMode,
                                  signalZones: widget.signalZones,
                                  signalStats: widget.signalStats,
                                  fvgStats: widget.fvgStats,
                                  onRefreshSignals:
                                      widget.onRefreshSignals,
                                ),
                              ),
                              // symbol + price overlay
                              Positioned(
                                top: 8,
                                left: 10,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'GOLD · ${st?.interval.label ?? ''}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (widget.livePrice != null)
                                      _changeLine(st),
                                  ],
                                ),
                              ),
                              // floating SELL/BUY pills
                              if (widget.onTradeSide != null &&
                                  bid != null &&
                                  ask != null)
                                Positioned(
                                  top: 56,
                                  left: 10,
                                  child: Row(
                                    children: [
                                      _tradePill('SELL', bid,
                                          const Color(0xFFE5486C)),
                                      if (spread != null)
                                        Padding(
                                          padding: const EdgeInsets
                                              .symmetric(horizontal: 8),
                                          child: Text(
                                            spread.toStringAsFixed(2),
                                            style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 12),
                                          ),
                                        ),
                                      _tradePill('BUY', ask,
                                          const Color(0xFF2ECC71)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFF1A2438)),
                  // ---- bottom bar: Date Range | clock | auto ----
                  SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        const SizedBox(width: 10),
                        const Icon(Icons.star_border,
                            color: Color(0x557E8CA8), size: 20),
                        const SizedBox(width: 10),
                        PopupMenuButton<String>(
                          onSelected: (code) {
                            st?.applyChartSelection(range: true, code: code);
                            setState(() {});
                          },
                          itemBuilder: (_) => [
                            for (final r in tradeRanges)
                              PopupMenuItem(
                                  value: r.code, child: Text(r.label)),
                          ],
                          child: const Row(
                            children: [
                              Text('Date Range',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 13)),
                              Icon(Icons.arrow_drop_down,
                                  color: Colors.white70),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _clockText(),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                        ),
                        const Spacer(),
                        const Text('auto',
                            style: TextStyle(
                                color: Colors.white70, fontSize: 13)),
                        const SizedBox(width: 10),
                        const Icon(Icons.settings_outlined,
                            color: Color(0x557E8CA8), size: 20),
                        const SizedBox(width: 12),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _vr() =>
      const VerticalDivider(width: 12, color: Color(0xFF1A2438));

  /// Reference-style change figure: price, then +/- change and percent
  /// against the first bar of the last candle's UTC day.
  Widget _changeLine(CandleChartPanelState? st) {
    final px = widget.livePrice!;
    double? open;
    final cs = st?.candles;
    if (cs != null && cs.isNotEmpty) {
      final lastDay = cs.last.time.toUtc();
      final dayStart =
          DateTime.utc(lastDay.year, lastDay.month, lastDay.day);
      for (final c in cs.reversed) {
        if (c.time.toUtc().isBefore(dayStart)) break;
        open = c.open;
      }
    }
    final chg = open == null ? null : px - open;
    final pct = open == null || open == 0 ? null : chg! / open * 100;
    final up = (chg ?? 0) >= 0;
    final color =
        chg == null ? const Color(0xFF2ECC71) : (up ? const Color(0xFF2ECC71) : const Color(0xFFE0114F));
    return Row(
      children: [
        Text(
          CandlePainter.fmtAxisPrice(px),
          style: TextStyle(color: color, fontSize: 12),
        ),
        if (chg != null && pct != null) ...[
          const SizedBox(width: 6),
          Text(
            '${up ? '+' : ''}${chg.toStringAsFixed(2)} '
            '(${up ? '+' : ''}${pct.toStringAsFixed(2)}%)',
            style: TextStyle(color: color, fontSize: 12),
          ),
        ],
      ],
    );
  }

  PopupMenuItem<String> _indItem(String v, String label, bool? on) =>
      PopupMenuItem(
        value: v,
        child: Row(
          children: [
            Icon(on == true ? Icons.check_box : Icons.check_box_outline_blank,
                size: 18, color: on == true ? Colors.tealAccent : _dim),
            const SizedBox(width: 8),
            Text(label),
          ],
        ),
      );

  Widget _tradePill(String side, double price, Color color) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          _pop();
          widget.onTradeSide!(side.toLowerCase());
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Column(
            children: [
              Text(
                CandlePainter.fmtAxisPrice(price),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              Text(
                side,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(String, int) tradeRangeSpec(String code) => switch (code) {
  'range:1H' => ('1min', 120),
  'range:1D' => ('15min', 120),
  'range:1W' => ('1h', 200),
  'range:1M' => ('4h', 200),
  'range:3M' => ('1day', 120),
  'range:1Y' => ('1day', 400),
  _ => (code, 120),
};
Duration tradeRangeDuration(String code) => switch (code) {
  'range:1H' => const Duration(hours: 1),
  'range:1D' => const Duration(days: 1),
  'range:1W' => const Duration(days: 7),
  'range:1M' => const Duration(days: 30),
  'range:3M' => const Duration(days: 90),
  'range:1Y' => const Duration(days: 365),
  _ => const Duration(days: 1),
};
List<Candle> trimTradeRange(List<Candle> data, String code) {
  // Candle intervals describe bar spacing, not a history window. Preserve the
  // provider's full history for indicator warmup; only explicit ranges trim.
  if (!code.startsWith('range:') || data.isEmpty) return data;
  final from = data.last.time.subtract(tradeRangeDuration(code));
  return data.where((c) => !c.time.isBefore(from)).toList();
}
