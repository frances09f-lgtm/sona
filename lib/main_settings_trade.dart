part of 'main.dart';

class SonaSettingsScreen extends StatefulWidget {
  final AppState app;
  const SonaSettingsScreen({super.key, required this.app});
  @override
  State<SonaSettingsScreen> createState() => _SonaSettingsScreenState();
}

class _SonaSettingsScreenState extends State<SonaSettingsScreen> {
  String _mode = 'candles';
  String _intervalCode = '15min';
  String _rangeCode = 'range:1D';
  bool _showAsk = false;
  ProtectionSettings _protection = ProtectionSettings.defaults;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() {
        _protection = ProtectionSettings.read(prefs);
        _mode = prefs.getString(kChartModePref) ?? _mode;
        _intervalCode = prefs.getString(kChartIntervalPref) ?? _intervalCode;
        _rangeCode = prefs.getString(kChartRangePref) ?? _rangeCode;
        _showAsk = prefs.getBool(kChartShowAskPref) ?? false;
      });
    });
  }

  String _labelFor(bool range, String code) {
    final list = range ? tradeRanges : intervals;
    return list.where((e) => e.code == code).firstOrNull?.label ?? code;
  }

  Future<void> _pick(bool range) async {
    final list = range ? tradeRanges : intervals;
    final current = range ? _rangeCode : _intervalCode;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final iv in list)
              ListTile(
                title: Text(iv.label),
                trailing: iv.code == current
                    ? const Icon(Icons.check, color: Color(0xFF2ECC71))
                    : null,
                onTap: () => Navigator.pop(ctx, iv.code),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kChartModePref, range ? 'range' : 'candles');
    await prefs.setString(range ? kChartRangePref : kChartIntervalPref, chosen);
    await prefs.setInt(
      kChartSelectionRevPref,
      (prefs.getInt(kChartSelectionRevPref) ?? 0) + 1,
    );
    if (!mounted) return;
    setState(() {
      _mode = range ? 'range' : 'candles';
      if (range) {
        _rangeCode = chosen;
      } else {
        _intervalCode = chosen;
      }
    });
    widget.app.refresh();
  }

  @override
  Widget build(BuildContext context) {
    // Same behaviour as before: one toggle writes the pref, bumps the chart
    // revision and refreshes the app.
    Future<void> toggleAsk(bool v) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kChartShowAskPref, v);
      await prefs.setInt(
        kChartSelectionRevPref,
        (prefs.getInt(kChartSelectionRevPref) ?? 0) + 1,
      );
      if (!mounted) return;
      setState(() => _showAsk = v);
      widget.app.refresh();
    }

    return Scaffold(
      backgroundColor: O.bg,
      appBar: AppBar(
        backgroundColor: O.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: O.on),
        title: const Text(
          'Settings',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: O.on,
          ),
        ),
      ),
      // His ask, 24 Dec 2026: restyle Settings to the Orion look - same cards,
      // spacing, section label and icon treatment as the rest of the app. Every
      // row, label, sub-description and behaviour is unchanged.
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Text(
              'Chart',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                color: O.onDim,
              ),
            ),
          ),
          OrionCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.only(bottom: 16),
            child: Column(
              children: [
                _OrionSettingRow(
                  icon: Icons.candlestick_chart_outlined,
                  title: 'Candle interval',
                  subtitle:
                      'Chart shows candle intervals - now: ${_labelFor(false, _intervalCode)}${_mode == 'candles' ? ' (active)' : ''}',
                  onTap: () => _pick(false),
                ),
                const _OrionRowDivider(),
                _OrionSettingRow(
                  icon: Icons.date_range_outlined,
                  title: 'History range',
                  subtitle:
                      'Chart shows history ranges - now: ${_labelFor(true, _rangeCode)}${_mode == 'range' ? ' (active)' : ''}',
                  onTap: () => _pick(true),
                ),
                const _OrionRowDivider(),
                _OrionSettingRow(
                  icon: Icons.psychology_outlined,
                  title: 'Strategies',
                  subtitle:
                      'Custom price-action strategies: chart levels and backtests',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => StrategiesScreen(app: widget.app),
                    ),
                  ),
                ),
                const _OrionRowDivider(),
                _OrionSettingRow(
                  icon: Icons.shield_outlined,
                  title: 'Stop loss & take profit',
                  subtitle:
                      'For AI and Advice trades - now: ${_protection.describe()}',
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            ProtectionSettingsScreen(examplePrice: widget.app.ask),
                      ),
                    );
                    final p = await ProtectionSettings.load();
                    if (mounted) setState(() => _protection = p);
                  },
                ),
                const _OrionRowDivider(),
                _OrionSettingRow(
                  icon: Icons.show_chart,
                  title: 'Show ask line',
                  subtitle:
                      'Red dashed line at the buy (ask) price; the yellow bid line always shows',
                  onTap: () => toggleAsk(!_showAsk),
                  trailing: Switch(
                    value: _showAsk,
                    activeTrackColor: O.primary,
                    onChanged: toggleAsk,
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 1,
            margin: const EdgeInsets.fromLTRB(4, 0, 4, 16),
            color: O.outline,
          ),
          OrionCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.only(bottom: 12),
            child: Column(
              children: [
                _OrionSettingRow(
                  icon: Icons.system_update_alt,
                  title: 'Check for updates',
                  subtitle: 'Download and install the latest Sona release',
                  onTap: () => checkUpdateManually(context),
                ),
                const _OrionRowDivider(),
                _OrionSettingRow(
                  icon: Icons.key_outlined,
                  title: 'API settings',
                  subtitle: 'Twelve Data candles and Groq AI keys',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ApiKeysScreen()),
                  ),
                ),
                const _OrionRowDivider(),
                _OrionSettingRow(
                  icon: Icons.school_outlined,
                  title: 'Learn paper trading',
                  subtitle: 'Oz, spread, TP/SL and estimated margin',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LearnScreen()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget card(Widget child, {EdgeInsets? padding}) => Container(
  width: double.infinity,
  margin: const EdgeInsets.only(bottom: 9),
  padding: padding ?? const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: cCard,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: cBorder),
  ),
  child: child,
);

/// Timeframes offered under the TradingView (OANDA) box: TradingView's own
/// interval code, the chip label, and the long label shown in the symbol
/// row. Public so a test can hold the row to its contract.
const oandaIntervals = <(String, String, String)>[
  // 1 minute alongside the other timeframes (his ask, 23 Dec 2026).
  // TradingView's interval code for one minute is '1'.
  ('1', '1m', '1 min'),
  ('5', '5m', '5 min'),
  ('15', '15m', '15 min'),
  ('60', '1H', '1 Hour'),
  ('240', '4H', '4 Hours'),
  ('D', '1D', '1 Day'),
];

class TradeTab extends StatefulWidget {
  final AppState app;

  /// Optional test hook: override the candle source (stage b chart).
  /// When null the panel is driven by the configured Twelve Data key.
  final CandleLoader? candleLoaderOverride;
  const TradeTab({super.key, required this.app, this.candleLoaderOverride});
  @override
  State<TradeTab> createState() => _TradeTabState();
}

class _TradeTabState extends State<TradeTab> {
  Future<void> confirmChartAlert(double level) async {
    bool above = app.price == null || level >= app.price!;
    final field = TextEditingController(text: level.toStringAsFixed(2));
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Create price alert?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: field,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'XAU/USD level · USD/oz',
                ),
              ),
              SwitchListTile(
                title: Text(
                  above ? 'Notify above this level' : 'Notify below this level',
                ),
                value: above,
                onChanged: (v) => update(() => above = v),
              ),
              const Text(
                'Device-local alert, checked on fresh quotes. Background delivery is best-effort. No trade will be placed.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save alert'),
            ),
          ],
        ),
      ),
    );
    final parsed = double.tryParse(field.text.trim());
    if (yes != true || !mounted) return;
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a positive alert level. Nothing saved.'),
        ),
      );
      return;
    }
    try {
      final prefs = app.prefs;
      if (prefs == null) throw StateError('Alert storage not ready.');
      final alert = PriceAlert(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        level: parsed,
        above: above,
        createdAt: DateTime.now(),
      );
      final saved = await prefs.setString(
        'tj_price_alerts',
        jsonEncode([...app.alerts, alert].map((a) => a.toJson()).toList()),
      );
      if (!saved) throw StateError('Could not save alert.');
      app.alerts.add(alert);
      app.notifyListeners();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Alert saved: ${above ? "above" : "below"} ${parsed.toStringAsFixed(2)} USD/oz.',
            ),
          ),
        );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save alert. Try again.')),
        );
    }
  }

  final chartKey = GlobalKey<CandleChartPanelState>();
  bool explaining = false;

  // Chart source: OANDA (official TradingView widget, same feed as
  // TradingView) is the default; Sona's native chart (indicators,
  // signal boxes, replay) stays one tap away. Choice persists.
  bool oandaMode = true;

  void _setChartMode(bool oanda) {
    setState(() => oandaMode = oanda);
    app.prefs?.setString(OandaChart.prefsKey, oanda ? 'oanda' : 'sona');
  }

  // XM360-style seamless OANDA layout: one timeframe row under the
  // full-bleed chart; changing it reloads the widget interval.
  String oandaInterval = '5';

  /// Indicators switched on in the OANDA box (his choice 20 Dec 2026:
  /// keep TradingView's data, drop its chrome, use Sona's own control).
  List<String> oandaStudies = List<String>.of(OandaChart.defaultStudyIds);

  /// True while the loaded candle feed is spot XAU/USD (Twelve Data or
  /// tick-built). False for the keyless gold-token proxy, whose bars must
  /// not be mixed with the spot quote.
  bool _candleFeedIsSpot = true;

  String get _oandaIntervalLabel => oandaIntervals
      .firstWhere(
        (e) => e.$1 == oandaInterval,
        orElse: () => oandaIntervals.first,
      )
      .$3;

  /// Slim XM360 symbol row: gold coin, GOLD, feed + timeframe label,
  /// live price, discreet chart-source menu (OANDA / Sona chart).
  Widget _symbolRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 10, 2),
      child: Row(
        children: [
          xmCoin(40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'GOLD',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                Text(
                  'XAU/USD · OANDA · $_oandaIntervalLabel',
                  style: const TextStyle(color: cDim, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            app.priceOk ? '\$${fmt(app.chartBasis)}' : '--',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          PopupMenuButton<bool>(
            key: const ValueKey('chart-source-menu'),
            tooltip: 'Chart source',
            color: const Color(0xFF1A2438),
            icon: const Icon(Icons.more_vert, color: cDim),
            onSelected: _setChartMode,
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: Text('OANDA chart')),
              PopupMenuItem(value: false, child: Text('Sona chart')),
            ],
          ),
        ],
      ),
    );
  }

  /// Timeframe chips in the approved preview's style: the selected one is
  /// a surface3 pill with ink text, not an XM360 white pill.
  Widget _oandaTimeframeRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (code, label, _) in oandaIntervals)
            InkWell(
              key: ValueKey('oanda-tf-$code'),
              onTap: () => setState(() => oandaInterval = code),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: oandaInterval == code
                      ? O.surface3
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: oandaInterval == code ? O.on : O.onDim,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chartModeToggle() {
    Widget chip(String label, bool oanda) {
      final selected = oandaMode == oanda;
      return Expanded(
        child: InkWell(
          key: ValueKey(oanda ? 'chart-mode-oanda' : 'chart-mode-sona'),
          onTap: () => _setChartMode(oanda),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: selected ? O.surface3 : O.surface2,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: O.outline),
            ),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? O.on : O.onDim,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          chip('OANDA', true),
          const SizedBox(width: 8),
          chip('Sona chart', false),
        ],
      ),
    );
  }

  // ---- Open trades on chart (XM360 style) ----
  List<Map<String, dynamic>> get _openTrades => [
    for (final t in app.positions)
      if (t['status'] == 'open') t,
  ];

  /// Live PnL only on a fresh quote; stale shows unavailable, never a
  /// wrong number.
  double? _freshPnl(Map<String, dynamic> t) =>
      app.priceFresh ? app.livePnl(t) : null;

  void _onPositionTap(String id, bool closeOnly) {
    for (final t in _openTrades) {
      if (t['id'].toString() == id) {
        if (closeOnly) {
          _confirmCloseTrade(t);
        } else {
          _openTradeSheet(t);
        }
        return;
      }
    }
  }

  Future<void> _confirmCloseTrade(Map<String, dynamic> t) async {
    final pnl = _freshPnl(t);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: Text(
          'Close this ${t['direction'].toString().toUpperCase()} at the live price?',
        ),
        content: Text(
          pnl == null
              ? 'PnL unavailable (stale quote).'
              : 'PnL ${money(pnl, sign: true)}',
          style: const TextStyle(color: cDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: cRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final r = await app.closePaper(t);
    if (!mounted || r == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.startsWith('closed')
              ? 'Closed at ${fmt(app.price)}${r.contains(':') ? ' \u00B7 ${r.split(':')[1]}' : ''}'
              : r,
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _modifyLimit(Map<String, dynamic> t, String key) async {
    final label = key == 'tp' ? 'Take Profit' : 'Stop Loss';
    final current = app.effectiveLimit(t, key);
    final ctrl = TextEditingController(
      text: current != null ? fmt(current) : '',
    );
    final val = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: Text('$label price (\$ per troy ounce)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: 'Entry ${fmt((t['entry'] as num?)?.toDouble())}',
          ),
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'off'),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (val == null) return;
    if (val == 'off') {
      app.setLimit(t['id'].toString(), key, null);
      return;
    }
    final parsed = double.tryParse(val);
    if (parsed == null || !parsed.isFinite || parsed <= 0) return;
    app.setLimit(t['id'].toString(), key, parsed);
  }

  void _openTradeSheet(Map<String, dynamic> t) {
    final buy = t['direction'] == 'buy';
    final qty = (t['qty'] as num?)?.toDouble() ?? 0;
    final entry = (t['entry'] as num?)?.toDouble();
    final pnl = _freshPnl(t);
    final tp = app.effectiveLimit(t, 'tp');
    final sl = app.effectiveLimit(t, 'sl');
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: cCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'GOLD ${buy ? 'BUY' : 'SELL'} ${fmt(qty)} oz',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  pnl == null ? 'PnL --' : money(pnl, sign: true),
                  style: TextStyle(
                    color: cls(pnl),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Entry ${fmt(entry)} \u00B7 Current ${app.priceFresh ? fmt(app.chartBasis) : 'unavailable'}',
              style: const TextStyle(color: cDim, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _modifyLimit(t, 'tp');
                    },
                    child: Text('TP ${tp == null ? 'Off' : fmt(tp)}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _modifyLimit(t, 'sl');
                    },
                    child: Text('SL ${sl == null ? 'Off' : fmt(sl)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cRed,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _confirmCloseTrade(t);
              },
              child: Text(
                pnl == null
                    ? 'Close Trade'
                    : 'Close Trade: ${money(pnl, sign: true)}',
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// OANDA mode: the TradingView widget cannot draw position lines, so
  /// open trades float as compact chips over the chart corner instead
  /// (honest chips, never fake misaligned lines).
  Widget _openTradeChips() {
    final trades = _openTrades;
    if (trades.isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 8,
      top: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final t in trades)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                key: ValueKey('open-trade-chip-${t['id']}'),
                onTap: () => _openTradeSheet(t),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xE6131722),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: t['direction'] == 'buy'
                          ? const Color(0xFF089981)
                          : const Color(0xFFF23645),
                    ),
                  ),
                  child: Text(
                    () {
                      final buy = t['direction'] == 'buy';
                      final qty = (t['qty'] as num?)?.toDouble() ?? 0;
                      final entry = (t['entry'] as num?)?.toDouble();
                      final pnl = _freshPnl(t);
                      return '${buy ? '\u2191 BUY' : '\u2193 SELL'} ${fmt(qty)} oz @ ${fmt(entry)}  ${pnl == null ? 'PnL --' : money(pnl, sign: true)}';
                    }(),
                    style: TextStyle(
                      color: cls(_freshPnl(t)),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---- Bar replay (practice trading over historical bars) ----
  ReplayController? _replay;
  List<Candle>? _replayCandles;
  bool _pickingReplayStart = false;
  bool _replayPlaying = false;
  Timer? _replayTimer;
  double _replaySpeed = 1;

  Widget _replayControls() {
    final r = _replay!;
    final pnl = r.equity - r.startBalance;
    final pnlColor = pnl >= 0 ? cGreen : const Color(0xFFE0114F);
    final lt = r.time.toLocal();
    final stamp =
        '${lt.month.toString().padLeft(2, '0')}-${lt.day.toString().padLeft(2, '0')} '
        '${lt.hour.toString().padLeft(2, '0')}:${lt.minute.toString().padLeft(2, '0')}';
    Widget orderButton(String label, bool buy) => Expanded(
      child: Material(
        color: buy ? cGreen : const Color(0xFFE0114F),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _replayOrder(buy),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF4EA1FF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'REPLAY',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$stamp · P&L ${pnl >= 0 ? '+' : ''}${pnl.toStringAsFixed(2)}'
                '${r.open.isNotEmpty ? ' · ${r.open.length} open' : ''}',
                style: TextStyle(fontSize: 12, color: pnlColor),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: _replayCycleSpeed,
              child: Text(
                'x${_replaySpeed.toInt()}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            InkWell(
              onTap: _exitReplay,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.close, size: 18, color: cDim),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            orderButton('SELL', false),
            const SizedBox(width: 8),
            InkWell(
              key: const ValueKey('replay-play'),
              onTap: r.atEnd ? null : _replayPlayPause,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  _replayPlaying ? Icons.pause : Icons.play_arrow,
                  color: r.atEnd ? cDim : Colors.white,
                ),
              ),
            ),
            InkWell(
              key: const ValueKey('replay-step'),
              onTap: r.atEnd ? null : _replayStep,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.skip_next,
                  color: r.atEnd ? cDim : Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            orderButton('BUY', true),
          ],
        ),
        if (r.open.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() => r.closeAll()),
              child: const Text('Close all', style: TextStyle(fontSize: 12)),
            ),
          ),
      ],
    );
  }

  Widget _rangeChip(ChartInterval r) {
    final st = chartKey.currentState;
    // Before the chart's first frame, highlight the panel's default (1D).
    final selected = st == null
        ? r.code == 'range:1D'
        : st.usingRange && st.interval.code == r.code;
    return InkWell(
      onTap: () => setState(() {
        chartKey.currentState?.applyChartSelection(range: true, code: r.code);
      }),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? O.surface3 : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          r.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? O.on : O.onDim,
          ),
        ),
      ),
    );
  }

  Future<void> _openChartFullscreen() async {
    final st = chartKey.currentState;
    if (st == null) return;
    final layout = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => FullscreenChartPage(
          loader: st.widget.loader,
          livePrice: _replay?.price ?? app.chartBasis,
          rangeMode: st.usingRange,
          onAlertPrice: confirmChartAlert,
          onReplay: () {
            Navigator.of(context).pop();
            _toggleReplay();
          },
          replayOn: _replay != null || _pickingReplayStart,
          onTradeSide: (side) => selectSide(side),
          initialLayout: st.layoutSnapshot(),
          marketUpdates: app,
          marketSnapshot: st.widget.marketSnapshot,
          signalZones: app.signalChartZones,
          signalStats: app.signalChipStats,
          fvgStats: app.fvgChipStats,
          onRefreshSignals: () => app.refreshSignals(),
        ),
      ),
    );
    if (layout != null) {
      setState(() => st.applyPreset(layout));
    }
  }

  void _toggleReplay() {
    if (_replay != null) {
      _exitReplay();
      return;
    }
    final chart = chartKey.currentState;
    if (chart == null || chart.candles.length < 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chart still loading - try again.')),
      );
      return;
    }
    setState(() => _pickingReplayStart = true);
  }

  Future<void> _startReplay() async {
    final chart = chartKey.currentState;
    if (chart == null) return;
    final full = List<Candle>.of(chart.candles);
    final sel = chart.selected ?? (full.length - 60);
    final start = sel.clamp(20, full.length - 1) + 1;
    setState(() {
      _replayCandles = full;
      _replay = ReplayController(full, startIndex: start);
      _pickingReplayStart = false;
      _replayPlaying = false;
    });
    await chart.reload();
    // The visible list just shrank to the replay window; drop any
    // scrolled-back offset so the replay edge is on screen.
    chart.jumpToLatest();
  }

  Future<void> _replayStep() async {
    final r = _replay;
    if (r == null) return;
    setState(() {
      r.step();
      if (r.atEnd) {
        r.settle();
        _replayPlaying = false;
        _replayTimer?.cancel();
      }
    });
    await chartKey.currentState?.reload();
  }

  void _replayPlayPause() {
    setState(() {
      _replayPlaying = !_replayPlaying;
      _replayTimer?.cancel();
      if (_replayPlaying) {
        _replayTimer = Timer.periodic(
          Duration(milliseconds: (700 ~/ _replaySpeed).clamp(80, 2000)),
          (_) => _replayStep(),
        );
      }
    });
  }

  void _replayCycleSpeed() {
    setState(() {
      _replaySpeed = _replaySpeed == 1 ? 2 : (_replaySpeed == 2 ? 4 : 1);
      if (_replayPlaying) {
        _replayPlaying = false;
        _replayTimer?.cancel();
        _replayPlayPause();
      }
    });
  }

  void _replayOrder(bool buy) {
    final r = _replay;
    if (r == null) return;
    setState(() {
      final err = r.openMarket(buy);
      if (err != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
      }
    });
  }

  void _exitReplay() {
    _replayTimer?.cancel();
    setState(() {
      _replay = null;
      _replayCandles = null;
      _pickingReplayStart = false;
      _replayPlaying = false;
    });
    chartKey.currentState?.reload();
  }

  Future<void> explainChart() async {
    Map<String, dynamic> data;
    try {
      final chart = chartKey.currentState;
      if (chart == null) throw StateError('Chart not ready.');
      data = ChartExplanation.snapshot(
        candles: List.of(chart.candles),
        interval: chart.interval.code,
        loadedAt: chart.loadedAt,
        quoteAt: app.priceAt ?? 0,
        bid: app.bid,
        ask: app.ask,
        positions: app.positions,
        accountAt: app.accountAt,
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Explain with Groq?'),
        content: const Text(
          'Sends this displayed candle snapshot, quote timestamps and open position size/entry/TP/SL to Groq using your saved key. No PIN or account balance is sent. Read-only: this cannot open or change a trade. Saved data may be stale.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Explain'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => explaining = true);
    String result;
    try {
      result = await ChartExplanation.explain(data);
    } catch (e) {
      result = '$e';
    }
    if (!mounted) return;
    setState(() => explaining = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chart / position explanation'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Snapshot: ${data['snapshot_at']}\nLast candle: ${data['last_candle_time']}\nQuote age: ${data['quote_age_seconds'] ?? "unknown"} seconds${data['quote_stale'] == true ? " (stale)" : ""}',
                style: const TextStyle(color: cDim, fontSize: 12),
              ),
              const SizedBox(height: 12),
              SelectableText(result),
              const SizedBox(height: 12),
              const Text(
                'Read-only. No trade changed.',
                style: TextStyle(color: cDim, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String dir = 'buy';
  Future<void> selectSide(String side) async {
    setState(() => dir = side);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E293F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => PaperOrderSheet(app: app, side: side),
    );
  }

  final qtyCtrl = TextEditingController(text: '0.01'); // lots
  final tpCtrl = TextEditingController();
  final slCtrl = TextEditingController();
  final alertCtrl = TextEditingController();
  bool alertAbove = true;
  bool opening = false;
  String err = '';

  // Stage (b): real candle service. Null when no API key is configured;
  // the chart panel then says so instead of drawing demo bars.
  TwelveDataCandleService? get _candles => MarketDataConfig.apiKey.isEmpty
      ? null
      : TwelveDataCandleService(apiKey: MarketDataConfig.apiKey);

  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    // Default OANDA; a saved choice wins. A candle-loader override
    // (tests/replay fixtures) means the native chart is wanted.
    final savedMode = app.prefs?.getString(OandaChart.prefsKey);
    oandaMode = savedMode != null
        ? savedMode == 'oanda'
        : widget.candleLoaderOverride == null;
    // Keep the stage (d) risk row live as the user types.
    qtyCtrl.addListener(_refresh);
    slCtrl.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _replayTimer?.cancel();
    qtyCtrl.dispose();
    slCtrl.dispose();
    tpCtrl.dispose();
    super.dispose();
  }

  double? parseNum(String s) {
    if (s.trim().isEmpty) return null;
    return double.tryParse(s.trim());
  }

  @override
  Widget build(BuildContext context) {
    final fresh = app.priceFresh;
    return ColoredBox(
      color: const Color(0xFF0D1526),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: oandaMode ? EdgeInsets.zero : const EdgeInsets.all(14),
              children: [
                if (oandaMode)
                  _symbolRow()
                else
                  Container(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: Row(
                      children: [
                        xmCoin(44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'GOLD',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                app.demoMode
                                    ? 'XAU/USD · Demo account connected'
                                    : 'XAU/USD · Paper trading',
                                style: TextStyle(color: cDim, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          app.priceOk ? '\$${fmt(app.chartBasis)}' : '--',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!oandaMode) _chartModeToggle(),
                if (oandaMode) ...[
                  SizedBox(
                    height: MediaQuery.of(context).size.height * 0.56,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: OandaChartView(
                            interval: oandaInterval,
                            studyIds: oandaStudies,
                          ),
                        ),
                        _openTradeChips(),
                      ],
                    ),
                  ),
                  _oandaTimeframeRow(),
                ] else ...[
                  CandleChartPanel(
                    key: chartKey,
                    onAlertPrice: confirmChartAlert,
                    onPositionTap: _replay == null && !_pickingReplayStart
                        ? _onPositionTap
                        : null,
                    rangeMode: true,
                    chromeless: true,
                    loader: (iv) async {
                      // Replay slicing wraps every source, including
                      // test overrides, so the replay path is always
                      // exercised the way the phone runs it.
                      final replay = _replay;
                      if (replay != null) {
                        return _replayCandles!.sublist(0, replay.index);
                      }
                      if (widget.candleLoaderOverride != null) {
                        return widget.candleLoaderOverride!(iv);
                      }
                      final spec = tradeRangeSpec(iv);
                      // Real candles with no API key: Twelve Data
                      // XAU/USD when a key is saved, else free
                      // Binance PAXG (gold-backed, tracks spot),
                      // else candles built from live Swissquote
                      // ticks. Never fabricated bars, never blank.
                      List<Candle> data;
                      var spotFeed = true;
                      try {
                        if (_candles != null) {
                          data = await _candles!.fetchCandles(
                            Instrument.xauUsd,
                            interval: spec.$1,
                            limit: spec.$2,
                          );
                        } else {
                          // No key: a real traded gold token, NOT spot
                          // XAU/USD. Marked so the chart never folds the
                          // spot quote into its bars.
                          data = await BinanceGoldCandleService().fetchCandles(
                            Instrument.xauUsd,
                            interval: spec.$1,
                            limit: spec.$2,
                          );
                          spotFeed = false;
                        }
                      } catch (_) {
                        try {
                          data = await BinanceGoldCandleService().fetchCandles(
                            Instrument.xauUsd,
                            interval: spec.$1,
                            limit: spec.$2,
                          );
                          spotFeed = false;
                        } catch (_) {
                          // Real spot bars from the live tick stream.
                          data = buildTickCandles(app.liveTicks, spec.$1);
                          spotFeed = true;
                          // Fewer than two real bars: show no candles at
                          // all. One bar invented from the current price
                          // is exactly the fabrication he reported.
                        }
                      }
                      _candleFeedIsSpot = spotFeed;
                      final trimmed = trimTradeRange(data, iv);
                      unawaited(app.signalCandles(trimmed));
                      return trimmed;
                    },
                    marketUpdates: app,
                    signalZones: app.signalChartZones,
                    signalStats: app.signalChipStats,
                    fvgStats: app.fvgChipStats,
                    onRefreshSignals: () => app.refreshSignals(),
                    onReplay: _toggleReplay,
                    replayOn: _replay != null || _pickingReplayStart,
                    marketSnapshot: () {
                      final replay = _replay;
                      if (replay != null) {
                        return ChartMarketSnapshot(
                          price: replay.price,
                          fresh: false,
                          positions: [
                            for (final p in replay.open)
                              ChartPosition(
                                buy: p.buy,
                                entry: p.entry,
                                quantity: p.size,
                                stop: p.stop,
                                target: p.target,
                                pnl: p.unrealized(replay.price),
                              ),
                          ],
                        );
                      }
                      return ChartMarketSnapshot(
                        price: app.chartBasis,
                        fresh: app.priceFresh,
                        bid: app.bid,
                        ask: app.ask,
                        liveTicks: app.liveTicks,
                        quoteMatchesCandles: _candleFeedIsSpot,
                        positions: [
                          for (final record in app.positions)
                            if (ChartPosition.fromRecord(
                                  record,
                                  mark: app.exitSidePrice(
                                    record['direction'] == 'buy'
                                        ? 'buy'
                                        : 'sell',
                                  ),
                                  fresh: app.priceFresh,
                                )
                                case final ChartPosition position)
                              position,
                        ],
                      );
                    },
                    livePrice: _replay?.price ?? app.chartBasis,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 2),
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => chartKey.currentState?.cycleChartStyle(),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(
                              Icons.candlestick_chart,
                              size: 20,
                              color: cDim,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              for (final r in tradeRanges) _rangeChip(r),
                            ],
                          ),
                        ),
                        InkWell(
                          key: const ValueKey('trade-indicators'),
                          onTap: () =>
                              chartKey.currentState?.showIndicatorsSheet(),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(
                              Icons.functions,
                              size: 20,
                              color: cDim,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: _openChartFullscreen,
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(
                              Icons.fullscreen,
                              size: 20,
                              color: cDim,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: oandaMode ? 14 : 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_pickingReplayStart)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A2438),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF4EA1FF)),
                          ),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Tap the candle where replay should start',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF4EA1FF),
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _startReplay,
                                child: const Text('Start'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    setState(() => _pickingReplayStart = false),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ),
                      if (app.pendingOrders != null) ...[
                        const SizedBox(height: 12),
                        ...app.pendingOrders!.orders
                            .where(
                              (o) =>
                                  o.status == 'pending' ||
                                  o.status == 'needsReview' ||
                                  o.status == 'submitting',
                            )
                            .map(
                              (o) => Card(
                                child: ListTile(
                                  title: Text(
                                    '${o.side.toUpperCase()} ${lotsStr(o.qty)} ${o.above ? "at or above" : "at or below"} ${fmt(o.trigger)}',
                                  ),
                                  subtitle: Text(
                                    '${o.status} · ${o.gtc ? "GTC" : "expires at local midnight"} · fills only while Sona is open, needs internet${o.note == null ? "" : "\n${o.note}"}',
                                  ),
                                  trailing: o.status == 'pending'
                                      ? IconButton(
                                          icon: const Icon(Icons.close),
                                          tooltip: 'Cancel pending order',
                                          onPressed: () async {
                                            await app.pendingOrders!.cancel(
                                              o.id,
                                            );
                                            if (mounted) setState(() {});
                                          },
                                        )
                                      : null,
                                ),
                              ),
                            ),
                      ],
                      const SessionsStrip(),
                      const SizedBox(height: 10),
                      card(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Price alerts',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: alertCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText: 'Alert price',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () =>
                                      setState(() => alertAbove = !alertAbove),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: cBorder),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      alertAbove ? 'Above' : 'Below',
                                      style: const TextStyle(
                                        color: cDim,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  onPressed: () {
                                    final v = double.tryParse(
                                      alertCtrl.text.trim(),
                                    );
                                    if (v != null && v > 0) {
                                      app.addAlert(v, alertAbove);
                                      alertCtrl.clear();
                                    }
                                  },
                                  child: const Text('Add'),
                                ),
                              ],
                            ),
                            if (app.alerts.isNotEmpty)
                              const SizedBox(height: 8),
                            ...app.alerts.map(
                              (a) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 3,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      a.triggered
                                          ? Icons.notifications_active
                                          : Icons.notifications_none,
                                      size: 14,
                                      color: a.triggered
                                          ? const Color(0xFF2ECC71)
                                          : cDim,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '${a.above ? 'Above' : 'Below'} ${fmt(a.level)}${a.triggered ? '  -  triggered' : ''}',
                                        style: TextStyle(
                                          color: a.triggered
                                              ? const Color(0xFF2ECC71)
                                              : cDim,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => app.removeAlert(a.id),
                                      child: const Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        color: cDim,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (app.alertBanner != null)
                        card(
                          Row(
                            children: [
                              const Icon(
                                Icons.notifications_active,
                                color: Color(0xFF2ECC71),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Price alert: XAU/USD ${app.alertBanner!.above ? 'reached' : 'dropped to'} ${fmt(app.alertBanner!.level)}',
                                  style: const TextStyle(
                                    color: Color(0xFF2ECC71),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: app.dismissAlertBanner,
                                child: const Icon(
                                  Icons.close,
                                  color: cDim,
                                  size: 18,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (!fresh)
                        card(
                          Row(
                            children: [
                              const Icon(
                                Icons.warning_amber,
                                color: Colors.amber,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  app.priceOk
                                      ? 'Price looks stale - check internet before opening or closing.'
                                      : 'Cannot reach the price feed right now. You can still view, but open/close is paused.',
                                  style: const TextStyle(
                                    color: Colors.amber,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      card(
                        Column(
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Daily limits',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => _editSlippage(context),
                                  icon: const Icon(
                                    Icons.speed,
                                    size: 14,
                                    color: cDim,
                                  ),
                                  label: Text(
                                    'Slippage: ${app.slippage.label}',
                                    style: const TextStyle(
                                      color: cDim,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => _editDailyLimits(context),
                                  icon: const Icon(
                                    Icons.tune,
                                    size: 14,
                                    color: Color(0xFF2ECC71),
                                  ),
                                  label: const Text(
                                    'Set',
                                    style: TextStyle(
                                      color: Color(0xFF2ECC71),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: _balRow(
                                    'Trades today',
                                    '${app.tradesToday()}${app.maxTradesDay > 0 ? ' / ${app.maxTradesDay}' : ''}',
                                    cDim,
                                  ),
                                ),
                                Expanded(
                                  child: _balRow(
                                    'P/L today',
                                    money(app.realizedToday(), sign: true) +
                                        (app.maxDailyLoss > 0
                                            ? ' / -${fmt(app.maxDailyLoss)}'
                                            : ''),
                                    cls(app.realizedToday()),
                                  ),
                                ),
                              ],
                            ),
                            if (app.limitWarning() != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.warning_amber,
                                      color: Colors.amber,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        app.limitWarning()!,
                                        style: const TextStyle(
                                          color: Colors.amber,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Block new trades at limit',
                                    style: TextStyle(fontSize: 12, color: cDim),
                                  ),
                                ),
                                Switch(
                                  value: app.blockOnLimit,
                                  activeTrackColor: cGreen,
                                  onChanged: (v) => setState(
                                    () => app.setDailyLimits(block: v),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            key: const ValueKey('trade-actions-frame'),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0D1526),
              border: Border(top: BorderSide(color: cBorder)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_replay != null)
                  _replayControls()
                else
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Material(
                              color: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Ink(
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [cSellA, cSellB],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => selectSide('sell'),
                                  child: SizedBox(
                                    height: 52,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'SELL',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          app.bid == null ? '--' : fmt(app.bid),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Material(
                              color: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Ink(
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [cBuyA, cBuyB],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => selectSide('buy'),
                                  child: SizedBox(
                                    height: 52,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'BUY',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          app.ask == null ? '--' : fmt(app.ask),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFFFF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            app.spread == null ? '--' : fmt(app.spread),
                            style: const TextStyle(
                              color: Color(0xFF0D1526),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 6),
                Text(
                  'Spread USD/oz · ${fresh ? 'Live quote' : 'Quote stale or unavailable'} · Tap a side to open the order sheet',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: cDim, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editSlippage(BuildContext context) async {
    final customCtrl = TextEditingController(
      text: app.slippage.custom > 0 ? app.slippage.custom.toString() : '',
    );
    String mode = app.slippage.mode;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) => AlertDialog(
          backgroundColor: cCard,
          title: const Text('Slippage', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Optional paper-trading slippage. Makes your fills slightly worse, like a real broker. Applies to new fills only.',
                style: TextStyle(color: cDim, fontSize: 12),
              ),
              RadioListTile<String>(
                title: const Text(
                  'Slippage: Off',
                  style: TextStyle(fontSize: 14),
                ),
                dense: true,
                value: 'off',
                groupValue: mode,
                onChanged: (v) => setD(() => mode = v!),
              ),
              RadioListTile<String>(
                title: const Text(
                  'Slippage: Low (\$0.05)',
                  style: TextStyle(fontSize: 14),
                ),
                dense: true,
                value: 'low',
                groupValue: mode,
                onChanged: (v) => setD(() => mode = v!),
              ),
              RadioListTile<String>(
                title: const Text(
                  'Slippage: Custom',
                  style: TextStyle(fontSize: 14),
                ),
                dense: true,
                value: 'custom',
                groupValue: mode,
                onChanged: (v) => setD(() => mode = v!),
              ),
              if (mode == 'custom')
                TextField(
                  controller: customCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Slippage \$ per oz',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      app.setSlippage(mode, double.tryParse(customCtrl.text.trim()) ?? 0);
    }
  }

  Future<void> _editDailyLimits(BuildContext context) async {
    final tradesCtrl = TextEditingController(
      text: app.maxTradesDay > 0 ? app.maxTradesDay.toString() : '',
    );
    final lossCtrl = TextEditingController(
      text: app.maxDailyLoss > 0 ? fmt(app.maxDailyLoss) : '',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('Daily limits', style: TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: tradesCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Max trades/day (empty = off)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: lossCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Max daily loss \$ (empty = off)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final t = int.tryParse(tradesCtrl.text.trim()) ?? 0;
      final l = double.tryParse(lossCtrl.text.trim()) ?? 0;
      setState(
        () => app.setDailyLimits(trades: t < 0 ? 0 : t, loss: l < 0 ? 0 : l),
      );
    }
  }

  /// Stage (d): live risk readout for the order being composed.
  /// Shows $ at risk from the stop distance, and a one-tap size that
  /// risks 1% of the paper balance. Entry is the real side price.
  Widget _riskRow() {
    final entry = app.entrySidePrice(dir);
    final lotsIn = parseNum(qtyCtrl.text);
    final qty = lotsIn == null ? null : lotsIn * 100; // input is lots
    final sl = parseNum(slCtrl.text);
    if (entry == null) return const SizedBox.shrink();
    final risk = (qty != null && sl != null) ? (entry - sl).abs() * qty : null;
    final suggested = riskQty(app.balance * 0.01, entry, sl);
    final pct = risk != null && app.balance > 0
        ? risk / app.balance * 100
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              risk == null
                  ? (sl == null
                        ? 'Add a stop loss to size by risk'
                        : 'Enter size and stop to see risk')
                  : 'Risk ${money(risk, sign: false)} (${pct!.toStringAsFixed(1)}% of balance)',
              style: TextStyle(
                color: risk == null ? cDim : (pct! > 2 ? cRed : Colors.amber),
                fontSize: 12,
              ),
            ),
          ),
          if (suggested != null)
            GestureDetector(
              onTap: () => setState(
                () => qtyCtrl.text = (suggested / 100).toStringAsFixed(2),
              ),
              child: Text(
                '1% size: ${lotsStr(suggested)}',
                style: const TextStyle(
                  color: Color(0xFF2ECC71),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _balRow(String label, String value, Color color) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(color: cDim, fontSize: 13)),
      Text(
        value,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 15,
          color: color,
        ),
      ),
    ],
  );

  Widget _segBtn(String label, Color color, bool on, VoidCallback tap) =>
      GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: on ? color.withValues(alpha: 0.2) : cBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: on ? color : cBorder,
              width: on ? 1.5 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: on ? color : cDim,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
        ),
      );
}

/// One row of the Orion-style Settings list: a tinted icon tile, the title, the
/// sub-description under it, and a chevron (or a switch) on the right. The row
/// itself is the tap target, so a row with a switch still toggles on tap.
class _OrionSettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  const _OrionSettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: O.surface2,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: O.outline),
              ),
              child: Icon(icon, size: 18, color: O.on),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: O.on,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: O.onDim,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ??
                const Icon(Icons.chevron_right, size: 20, color: O.onDim),
          ],
        ),
      ),
    );
  }
}

/// The hairline between two rows in a Settings card, inset to the text column.
class _OrionRowDivider extends StatelessWidget {
  const _OrionRowDivider();

  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        margin: const EdgeInsets.only(left: 62, right: 14),
        color: O.outline,
      );
}
