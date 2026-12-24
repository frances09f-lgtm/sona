part of 'main.dart';

class StatsTab extends StatefulWidget {
  final AppState app;
  const StatsTab({super.key, required this.app});
  @override
  State<StatsTab> createState() => _StatsTabState();
}

class _StatsTabState extends State<StatsTab> {
  AppState get app => widget.app;
  String source = 'paper';
  int days = 0;
  DateTimeRange? customRange;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from =
        customRange?.start ??
        (days == 0 ? null : now.subtract(Duration(days: days)));
    final through = customRange == null
        ? null
        : DateTime(
            customRange!.end.year,
            customRange!.end.month,
            customRange!.end.day + 1,
          ).subtract(const Duration(microseconds: 1));
    final records = performanceRecords(
      app.trades,
      app.positions,
      source: source,
      from: from,
      through: through,
    );
    final done = records.map((t) => t.pnl).toList();
    final total = done.fold<double>(0, (a, b) => a + b);
    final wins = done.where((x) => x > 0).length;
    final pf = profitFactor(done);
    final avgWin = avgOf(done.where((x) => x > 0));
    final avgLoss = avgOf(done.where((x) => x < 0));
    final mdd = maxDrawdown(source == 'manual' ? 0 : app.starting, done);
    final streak = currentStreak(done);
    final open = app.positions.where((t) => t['status'] == 'open').toList();
    final unprotected = open
        .where((t) => app.effectiveLimit(t, 'sl') == null)
        .length;
    final risk = open.fold<double>(
      0,
      (sum, t) =>
          sum +
          (TradeExplanation(
                entry: (t['entry'] as num).toDouble(),
                qty: (t['qty'] as num).toDouble(),
                buy: t['direction'] == 'buy',
                stop: app.effectiveLimit(t, 'sl'),
              ).risk ??
              0),
    );
    final count = records.length;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Performance',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Simulated'),
              selected: source == 'paper',
              onSelected: (_) => setState(() => source = 'paper'),
            ),
            ChoiceChip(
              label: const Text('Manual journal'),
              selected: source == 'manual',
              onSelected: (_) => setState(() => source = 'manual'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final n in [0, 7, 30])
              ChoiceChip(
                label: Text(n == 0 ? 'All dates' : '$n days'),
                selected: days == n && customRange == null,
                onSelected: (_) => setState(() {
                  days = n;
                  customRange = null;
                }),
              ),
            ActionChip(
              label: Text(
                customRange == null
                    ? 'Date range'
                    : '${customRange!.start.day}/${customRange!.start.month}–${customRange!.end.day}/${customRange!.end.month}',
              ),
              onPressed: () async {
                final range = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: now,
                  initialDateRange: customRange,
                );
                if (range != null && mounted)
                  setState(() => customRange = range);
              },
            ),
          ],
        ),
        Text(
          source == 'paper'
              ? 'Simulated fills only. Manual journal excluded.'
              : 'Manually logged results only. Simulated fills excluded.',
          style: const TextStyle(color: cDim, fontSize: 12),
        ),
        if (records.any((r) => !r.sizeKnown))
          Text(
            '${records.where((r) => !r.sizeKnown).length} legacy record(s): size unknown; original reported PnL retained.',
            style: const TextStyle(color: Colors.amber, fontSize: 12),
          ),
        if (source == 'manual')
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Performance by setup',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                if (records.isEmpty)
                  const Text('No closed journal trades in this period.'),
                for (final group in performanceBySetup(records).entries)
                  _stat(
                    group.key,
                    money(group.value, sign: true),
                    cls(group.value),
                  ),
              ],
            ),
          ),
        if (source == 'paper')
          card(
            Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _stat(
                        'Paper balance',
                        money(app.balance),
                        cls(app.balance - app.starting),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _editBalance(context),
                      icon: const Icon(
                        Icons.edit,
                        size: 14,
                        color: Color(0xFF2ECC71),
                      ),
                      label: const Text(
                        'Edit balance',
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
                      child: _stat('Starting', money(app.starting), cDim),
                    ),
                    TextButton(
                      onPressed: () => _editStarting(context),
                      child: const Text(
                        'Edit',
                        style: TextStyle(color: cDim, fontSize: 12),
                      ),
                    ),
                  ],
                ),
                _stat(
                  'Open PnL',
                  app.priceOk ? money(app.floatPnl(), sign: true) : '-',
                  cls(app.floatPnl()),
                ),
              ],
            ),
          ),
        card(
          Column(
            children: [
              _stat(
                'Total PnL (closed)',
                done.isEmpty ? '-' : '\$${fmt(total, sign: true)}',
                done.isEmpty ? cDim : cls(total),
              ),
              _stat(
                'Win rate',
                done.isEmpty ? '-' : '${(wins / done.length * 100).round()}%',
                cDim,
              ),
              _stat('Trades', '$count', cDim),
              _stat(
                'Best',
                done.isEmpty
                    ? '-'
                    : '\$${fmt(done.reduce(math.max), sign: true)}',
                done.isEmpty ? cDim : cls(done.reduce(math.max)),
              ),
              _stat(
                'Worst',
                done.isEmpty
                    ? '-'
                    : '\$${fmt(done.reduce(math.min), sign: true)}',
                done.isEmpty ? cDim : cls(done.reduce(math.min)),
              ),
              _stat(
                'Avg',
                done.isEmpty
                    ? '-'
                    : '\$${fmt(total / done.length, sign: true)}',
                done.isEmpty ? cDim : cls(total),
              ),
              _stat(
                'Profit factor',
                pf == null ? '-' : pf.toStringAsFixed(2),
                cDim,
              ),
              _stat(
                'Avg win',
                avgWin == null ? '-' : '\$${fmt(avgWin, sign: true)}',
                avgWin == null ? cDim : cls(avgWin),
              ),
              _stat(
                'Avg loss',
                avgLoss == null ? '-' : '\$${fmt(avgLoss, sign: true)}',
                avgLoss == null ? cDim : cls(avgLoss),
              ),
              _stat(
                'Max drawdown',
                done.isEmpty ? '-' : '-\$${fmt(mdd)}',
                done.isEmpty ? cDim : (mdd > 0 ? cRed : cDim),
              ),
              _stat(
                'Streak',
                streak == 0
                    ? '-'
                    : streak > 0
                    ? '$streak wins'
                    : '${-streak} losses',
                streak == 0
                    ? cDim
                    : streak > 0
                    ? cGreen
                    : cRed,
              ),
              if (source == 'paper')
                _stat(
                  'Open risk at stops',
                  unprotected > 0
                      ? 'Uncapped · $unprotected no stop'
                      : '-\$${fmt(risk)}',
                  unprotected > 0 || risk > 0 ? Colors.amber : cDim,
                ),
            ],
          ),
        ),
        Text(
          source == 'paper'
              ? 'Cumulative simulated PnL'
              : 'Cumulative manual PnL',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        card(
          records.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(
                    child: Text(
                      'Close a trade to see the chart',
                      style: TextStyle(color: cDim),
                    ),
                  ),
                )
              : SizedBox(
                  height: 200,
                  child: CustomPaint(
                    painter: EquityPainter(done),
                    size: Size.infinite,
                  ),
                ),
        ),
        if (source == 'paper')
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: cRed),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: () => _reset(context),
            child: const Text(
              'Reset paper account',
              style: TextStyle(color: cRed),
            ),
          ),
      ],
    );
  }

  Future<void> _editBalance(BuildContext context) async {
    final ctrl = TextEditingController(text: fmt(app.balance));
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('Set current balance (USD)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
      final a = double.tryParse(ctrl.text.trim());
      if (a != null && a >= 0) {
        final e = await app.setBalance(a);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e ?? 'Balance updated'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    }
  }

  Future<void> _editStarting(BuildContext context) async {
    final ctrl = TextEditingController(text: app.starting.toStringAsFixed(0));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('New starting balance (\$)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final a = double.tryParse(ctrl.text.trim());
      if (a != null && a >= 0) {
        final e = await app.setStarting(a);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e ?? 'Starting balance updated'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    }
  }

  // Label and value were both unbounded, so a long label plus a large number
  // (a seven-figure balance) pushed the row past the screen: 6.3px over at
  // 360dp, 46px at 320dp. The label takes the free space and wraps; the value
  // keeps its natural width and only shrinks if it truly cannot fit.
  Widget _stat(String label, String value, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: cDim, fontSize: 13)),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: color,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> _reset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('Reset the paper account?'),
        content: const Text(
          'This deletes all paper trades and sets the balance back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: cRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final ctrl = TextEditingController(text: '10000');
    final ok2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('Starting balance after reset (\$)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok2 == true) {
      final a = double.tryParse(ctrl.text.trim());
      if (a != null && a >= 0) {
        final e = await app.resetPaper(a);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e ?? 'Paper account reset'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    }
  }
}

class EquityPainter extends CustomPainter {
  final List<double> pnls;
  EquityPainter(this.pnls);

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <double>[0];
    double cum = 0;
    for (final p in pnls) {
      cum += p;
      pts.add(cum);
    }
    final mn = math.min(0.0, pts.reduce(math.min));
    final mx = math.max(0.0, pts.reduce(math.max));
    final rg = (mx - mn) == 0 ? 1.0 : (mx - mn);
    const pl = 52.0, pr = 14.0, pt = 16.0, pb = 26.0;
    double x(int i) =>
        pl +
        (pts.length < 2 ? 0 : i * (size.width - pl - pr) / (pts.length - 1));
    double y(double v) => pt + (mx - v) * (size.height - pt - pb) / rg;

    final grid = Paint()
      ..color = cBorder
      ..strokeWidth = 1;
    final label = TextPainter(textDirection: TextDirection.ltr);
    for (int k = 0; k <= 4; k++) {
      final v = mn + rg * k / 4;
      final yy = y(v);
      canvas.drawLine(Offset(pl, yy), Offset(size.width - pr, yy), grid);
      label.text = TextSpan(
        text: fmt(v),
        style: const TextStyle(color: cDim, fontSize: 11, fontFamily: 'Roboto'),
      );
      label.layout();
      label.paint(canvas, Offset(4, yy - 6));
    }
    canvas.drawLine(
      Offset(pl, y(0)),
      Offset(size.width - pr, y(0)),
      Paint()..color = const Color(0xFF3A4150),
    );

    final up = pts.last >= 0;
    final line = Paint()
      ..color = up ? cGreen : cRed
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (int i = 0; i < pts.length; i++) {
      if (i == 0) {
        path.moveTo(x(i), y(pts[i]));
      } else {
        path.lineTo(x(i), y(pts[i]));
      }
    }
    canvas.drawPath(path, line);
    final dot = Paint()..color = up ? cGreen : cRed;
    for (int i = 1; i < pts.length; i++) {
      canvas.drawCircle(Offset(x(i), y(pts[i])), 3.5, dot);
    }
    label.text = const TextSpan(
      text: 'trade #',
      style: TextStyle(color: cDim, fontSize: 11, fontFamily: 'Roboto'),
    );
    label.layout();
    label.paint(canvas, Offset(size.width / 2 - 16, size.height - 14));
  }

  @override
  bool shouldRepaint(EquityPainter old) => true;
}

/// AI tab: Groq-brain auto-trade controls + full AI log. Every decision is
/// visible; nothing trades unless the user switches Auto mode on.
class AiTab extends StatefulWidget {
  final dynamic app;
  final VoidCallback? onExplainChart;
  const AiTab({super.key, required this.app, this.onExplainChart});

  @override
  State<AiTab> createState() => _AiTabState();
}

class _AiTabState extends State<AiTab> {
  AutoTradeStatus? _status;
  List<AiLogEntry> _log = [];
  bool _thinking = false;
  bool _advising = false;
  AdviceResult? _advice;
  String? _adviceErr;
  String? _adviceTrade; // result line when a sure advice enters a trade

  /// Advice button (user request): the Groq brain reads support/
  /// resistance + recent structure and says buy/sell/wait with reasons.
  /// Advice only - this path can never place a trade.
  Widget _pctChip(String label, int pct, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label $pct%',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 11,
        ),
      ),
    );
  }

  Future<void> _getAdvice() async {
    setState(() {
      _advising = true;
      _adviceErr = null;
      _adviceTrade = null;
    });
    try {
      final quote = await AutoTrade.liveQuote();
      if (quote == null) {
        setState(
          () => _adviceErr = 'No live price right now - try again in a moment.',
        );
        return;
      }
      final candles = await TwelveDataCandleService(
        apiKey: MarketDataConfig.apiKey,
      ).fetchCandles(Instrument.xauUsd, interval: '15min', limit: 60);
      // Levels the user drew on the chart, so the AI reads HIS S/R lines.
      final prefs = await SharedPreferences.getInstance();
      final levels = <double>[];
      try {
        final raw = prefs.getString('tj_draw_lines');
        if (raw != null) {
          for (final e in jsonDecode(raw) as List) {
            final v = (e as Map)['price'];
            if (v is num) levels.add(v.toDouble());
          }
        }
      } catch (_) {}
      // Signal boxes: propose zones for the brain to qualify inside
      // this same reply - no extra request (user request Nov 13).
      final zoneCands = widget.app.zoneCandidatesFor(
        candles,
        (quote.$1 + quote.$2) / 2,
      );
      String? zoneFragment;
      if (zoneCands.isNotEmpty) {
        final buys = zoneCands.where((z) => z.isBuy);
        final sells = zoneCands.where((z) => !z.isBuy);
        zoneFragment = zonePromptFragment(
          buyZoneDesc: buys.isEmpty ? null : describeZone(buys.first),
          sellZoneDesc: sells.isEmpty ? null : describeZone(sells.first),
        );
      }
      final r = await GroqBrain().advise(
        bid: quote.$1,
        ask: quote.$2,
        candles: candles,
        drawnLevels: levels,
        protection: ProtectionSettings.read(prefs),
        zoneFragment: zoneFragment,
      );
      await widget.app.applyZoneQualification(r.zoneQual);
      // User request: when the AI is SURE of a direction, start the trade
      // immediately at market with TP/SL - no waiting for a start price.
      String? tradeMsg;
      if (r.sureTrade) tradeMsg = await _enterFromAdvice(r);
      if (mounted) {
        setState(() {
          _advice = r;
          _adviceTrade = tradeMsg;
        });
      }
      await AiLog.add(
        'decision',
        'Advice: ${r.verdict.toUpperCase()} - ${r.reasons}',
      );
    } on BrainException catch (e) {
      if (mounted) setState(() => _adviceErr = 'AI unavailable (${e.message})');
    } catch (_) {
      if (mounted) {
        setState(() => _adviceErr = 'Could not get advice right now.');
      }
    } finally {
      if (mounted) setState(() => _advising = false);
    }
  }

  /// Opens a paper trade at the live side price when the advice brain is
  /// sure. Reuses the manual-ticket path, so the same rails apply (fresh
  /// price required, daily limits can block). Returns a user-facing line.
  Future<String?> _enterFromAdvice(AdviceResult r) async {
    final app = widget.app;
    final dir = r.verdict; // 'buy' | 'sell'
    if (app.positions.any((p) => p['status'] == 'open')) {
      await AiLog.add(
        'decision',
        'Advice sure (${dir.toUpperCase()}) but a position is already open - no trade',
      );
      return 'AI is sure, but a position is already open - no new trade.';
    }
    final px = app.entrySidePrice(dir); // buy at ask, sell at bid
    if (px == null || px <= 0) {
      return 'AI is sure, but there is no fresh live price - not entered.';
    }
    var qty = (app.balance * r.sizePct / 100) / px;
    if (qty < 1) qty = 1; // XM minimum: 0.01 lot = 1 oz
    final err = await app.openPaper(dir, qty, r.tp, r.sl);
    if (err != null) {
      await AiLog.add('error', 'Advice trade not entered: $err');
      return 'AI is sure, but the trade was not entered: $err';
    }
    final msg =
        'AI sure - ${dir == 'buy' ? 'bought' : 'sold'} ${lotsStr(qty)} @ ${fmt(px)} - TP ${fmt(r.tp)}, SL ${fmt(r.sl)}';
    await AiLog.add('trade', msg);
    // In-app only: the tray carries SL/TP hits only (24 Dec 2026).
    UsageReporter.report('trade_opened', {'src': 'advice'});
    return msg;
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final prefs = await SharedPreferences.getInstance();
    final st = await AutoTrade.status(prefs);
    if (mounted) {
      setState(() {
        _status = st;
        _log = AiLog.read(prefs);
      });
    }
  }

  String _fmt(DateTime t) =>
      '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final st = _status;
    if (st == null) {
      return const Center(child: CircularProgressIndicator());
    }
    const gold = Color(0xFF2ECC71);
    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      children: [
        if (widget.onExplainChart != null) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.lightbulb_outline),
              title: const Text('Explain chart / position'),
              subtitle: const Text(
                'Explain the current Trade chart snapshot. Read-only; asks before sending data to Groq.',
              ),
              onTap: widget.onExplainChart,
            ),
          ),
          const SizedBox(height: 14),
        ],

        const Card(
          color: cCard,
          child: Padding(
            padding: EdgeInsets.all(14),
            child: TechnicalSummaryCard(),
          ),
        ),
        const SizedBox(height: 14),

        Card(
          color: cCard,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.lightbulb_outline, color: cDim, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'AI chart advice',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Reads support/resistance and recent structure, then advises buy, sell or wait. Possibilities from the chart data - not financial advice.',
                  style: TextStyle(color: cDim, fontSize: 12),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _advising || !st.keyConfigured
                        ? null
                        : _getAdvice,
                    icon: _advising
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.insights, size: 18),
                    label: Text(
                      _advising ? 'Reading the chart...' : 'Get advice',
                    ),
                  ),
                ),
                if (_adviceErr != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _adviceErr!,
                    style: const TextStyle(color: cRed, fontSize: 12),
                  ),
                ],
                if (_advice != null && _adviceErr == null) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _advice!.verdict == 'buy'
                              ? cGreen
                              : _advice!.verdict == 'sell'
                              ? cRed
                              : gold,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _advice!.verdict.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _advice!.reasons,
                          style: const TextStyle(fontSize: 12, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                  if (_advice!.buyPct != null || _advice!.sellPct != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (_advice!.buyPct != null)
                          _pctChip('BUY', _advice!.buyPct!, cGreen),
                        if (_advice!.buyPct != null && _advice!.sellPct != null)
                          const SizedBox(width: 8),
                        if (_advice!.sellPct != null)
                          _pctChip('SELL', _advice!.sellPct!, cRed),
                      ],
                    ),
                  ],
                  if (_adviceTrade != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _adviceTrade!,
                      style: const TextStyle(
                        color: cGreen,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else if (_advice!.verdict != 'wait' &&
                      _advice!.confidence != 'high') ...[
                    const SizedBox(height: 8),
                    const Text(
                      'AI is not sure enough - no trade, read only.',
                      style: TextStyle(color: cDim, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 6),
                  const Text(
                    'Possibilities, not financial advice.',
                    style: TextStyle(color: cDim, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          color: cCard,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.smart_toy_outlined, color: cDim, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'AI auto-trade',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Switch(
                      value: st.enabled,
                      onChanged: (v) async {
                        final prefs = await SharedPreferences.getInstance();
                        await AutoTrade.setEnabled(prefs, v);
                        _refresh();
                        if (v) {
                          // User request: check right away on switch-on - a sure
                          // signal enters immediately, not 15 minutes later.
                          setState(() => _thinking = true);
                          final result = await AutoTrade.think(
                            prefs,
                            manual: true,
                          );
                          if (mounted) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text(result)));
                            setState(() => _thinking = false);
                          }
                          _refresh();
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  !st.keyConfigured
                      ? 'Add your Groq key in API settings'
                      : st.pausedReason != null
                      ? 'Paused: ${st.pausedReason}'
                      : st.enabled
                      ? 'On - thinks every 15 min, enters at market with TP/SL when the AI is sure'
                      : 'Off - nothing trades',
                  style: TextStyle(
                    color: !st.keyConfigured || st.pausedReason != null
                        ? cRed
                        : cDim,
                    fontSize: 12,
                  ),
                ),
                OutlinedButton(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ApiKeysScreen()),
                    );
                    _refresh();
                  },
                  child: const Text('API settings'),
                ),
                if (st.keyConfigured)
                  const Text(
                    'Using your saved Groq key',
                    style: TextStyle(color: cDim, fontSize: 11),
                  ),
                if (st.pausedReason != null && st.enabled) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final prefs = await SharedPreferences.getInstance();
                      await AutoTrade.resume(prefs);
                      _refresh();
                    },
                    child: const Text('Resume'),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  'Today: ${st.tradesToday}/${AutoTrade.maxTradesPerDay} trades - loss streak ${st.consecutiveLosses} - last run ${st.lastRunAt == null ? 'never' : _fmt(st.lastRunAt!)}',
                  style: const TextStyle(color: cDim, fontSize: 12),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text(
                      'Size per trade',
                      style: TextStyle(fontSize: 12, color: cDim),
                    ),
                    const SizedBox(width: 12),
                    DropdownButton<double>(
                      value: st.sizePct,
                      dropdownColor: cCard,
                      items: const [
                        DropdownMenuItem(
                          value: 5.0,
                          child: Text('5% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 10.0,
                          child: Text('10% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 15.0,
                          child: Text('15% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 20.0,
                          child: Text('20% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 25.0,
                          child: Text('25% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 50.0,
                          child: Text('50% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 75.0,
                          child: Text('75% of balance'),
                        ),
                        DropdownMenuItem(
                          value: 100.0,
                          child: Text('100% of balance'),
                        ),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        final prefs = await SharedPreferences.getInstance();
                        await AutoTrade.setSizePct(prefs, v);
                        _refresh();
                      },
                    ),
                  ],
                ),
                FutureBuilder<ProtectionSettings>(
                  future: ProtectionSettings.load(),
                  builder: (context, snap) => InkWell(
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ProtectionSettingsScreen(),
                        ),
                      );
                      _refresh();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'SL/TP: ${(snap.data ?? ProtectionSettings.defaults).describe()} - tap to change',
                        style: const TextStyle(fontSize: 12, color: cDim),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _thinking || !st.enabled
                        ? null
                        : () async {
                            setState(() => _thinking = true);
                            final prefs = await SharedPreferences.getInstance();
                            final result = await AutoTrade.think(
                              prefs,
                              manual: true,
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text(result)));
                            }
                            setState(() => _thinking = false);
                            _refresh();
                          },
                    icon: _thinking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.psychology, size: 18),
                    label: Text(_thinking ? 'Thinking...' : 'Think now'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'AI log',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        const SizedBox(height: 6),
        if (_log.isEmpty)
          const Text(
            'No AI activity yet. Switch auto-trade on.',
            style: TextStyle(color: cDim, fontSize: 12),
          )
        else
          ..._log.map(
            (e) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    e.kind == 'trade'
                        ? Icons.swap_vert
                        : e.kind == 'pause'
                        ? Icons.pause_circle_outline
                        : e.kind == 'error'
                        ? Icons.error_outline
                        : Icons.psychology,
                    size: 14,
                    color: e.kind == 'error' || e.kind == 'pause' ? cRed : cDim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(e.text, style: const TextStyle(fontSize: 12)),
                  ),
                  Text(
                    _fmt(e.at),
                    style: const TextStyle(color: cDim, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class ApiKeysScreen extends StatefulWidget {
  const ApiKeysScreen({super.key});
  @override
  State<ApiKeysScreen> createState() => _ApiKeysScreenState();
}

class _ApiKeysScreenState extends State<ApiKeysScreen> {
  final groq = TextEditingController(text: UserApiKeys.groq);
  final candles = TextEditingController(text: UserApiKeys.candles);
  @override
  void dispose() {
    groq.dispose();
    candles.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('API settings')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Paste your own keys here. They are stored securely on this phone, never built into the APK. Do not send keys in chat.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: groq,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Groq API key'),
        ),
        const Text(
          'Create a key in your Groq console. Used for AI analysis, not required for manual paper trades.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: candles,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Twelve Data API key'),
        ),
        const Text(
          'Get your own key from the Twelve Data account dashboard. Used for historical candles. Current Swissquote quotes do not need this key.',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            await UserApiKeys.save(groq.text, candles.text);
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('API keys saved')));
              Navigator.pop(context);
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class PaperOrderSheet extends StatefulWidget {
  final AppState app;
  final String side;
  const PaperOrderSheet({super.key, required this.app, required this.side});
  @override
  State<PaperOrderSheet> createState() => _PaperOrderSheetState();
}

class _PaperOrderSheetState extends State<PaperOrderSheet> {
  double? parseNum(String s) => double.tryParse(s.trim());
  final quantity = TextEditingController(text: '0.01'); // lots
  final tp = TextEditingController();
  final sl = TextEditingController();
  bool tpsl = false, sending = false;
  bool pending = false, gtc = true;
  final trigger = TextEditingController();
  final riskBudget = TextEditingController(text: '1');
  bool riskPercent = true;
  double? selectedRiskBudget;
  void sizeFromRisk() {
    final input = parseNum(riskBudget.text);
    final reference = pending
        ? parseNum(trigger.text)
        : widget.app.entrySidePrice(widget.side);
    final budget = input == null
        ? null
        : riskPercent
        ? widget.app.balance * input / 100
        : input;
    final result = budget == null || reference == null
        ? null
        : quantityForRisk(budget, widget.side, reference, parseNum(sl.text));
    final lots = result == null ? null : lotsForRiskQuantity(result);
    setState(() {
      if (input == null ||
          !input.isFinite ||
          input <= 0 ||
          (riskPercent && input > 100) ||
          budget == null ||
          budget > widget.app.balance ||
          result == null ||
          lots == null) {
        selectedRiskBudget = null;
        error = result != null && lots == null
            ? 'Risk budget is too small for the 1 oz minimum trade size.'
            : 'Use a positive risk within your paper balance and a stop on the correct side of entry.';
      } else {
        quantity.text = lots.toStringAsFixed(2); // floor to 0.01-lot steps
        selectedRiskBudget = budget;
        error = null;
      }
    });
  }

  String? error;
  @override
  void initState() {
    super.initState();
    widget.app.addListener(refresh);
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.app.removeListener(refresh);
    quantity.dispose();
    trigger.dispose();
    riskBudget.dispose();
    tp.dispose();
    sl.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending) return;
    final lotsIn = parseNum(quantity.text);
    final q = lotsIn == null ? null : lotsIn * 100; // input is lots
    if (q == null || !q.isFinite || q <= 0) {
      setState(
        () => error = 'Enter a positive quantity in lots (min 0.01 = 1 oz).',
      );
      return;
    }
    final take = tpsl ? parseNum(tp.text) : null,
        stop = tpsl ? parseNum(sl.text) : null;
    if (tpsl &&
        ((tp.text.trim().isNotEmpty && (take == null || !take.isFinite)) ||
            (sl.text.trim().isNotEmpty && (stop == null || !stop.isFinite)))) {
      setState(
        () => error = 'Enter valid TP and SL prices, or leave them empty.',
      );
      return;
    }
    final reference = pending
        ? parseNum(trigger.text)
        : widget.app.entrySidePrice(widget.side);
    if (reference == null) {
      setState(() => error = 'Wait for an executable quote.');
      return;
    }
    final levelError = validateProtection(widget.side, reference, take, stop);
    if (levelError != null) {
      setState(() => error = levelError);
      return;
    }
    if (selectedRiskBudget != null &&
        (stop == null ||
            (reference - stop).abs() * q > selectedRiskBudget! + .000001)) {
      setState(
        () => error = 'Price or stop changed. Calculate size from stop again to keep your risk cap.',
      );
      return;
    }
    if (pending) {
      final price = parseNum(trigger.text);
      final reference = widget.side == 'buy' ? widget.app.ask : widget.app.bid;
      if (price == null ||
          !price.isFinite ||
          price <= 0 ||
          reference == null ||
          !widget.app.priceFresh) {
        setState(
          () => error =
              'Enter a positive trigger price and wait for a fresh quote.',
        );
        return;
      }
      final store = widget.app.pendingOrders;
      if (store == null) {
        setState(
          () => error = 'Pending storage is not ready. Try reopening Sona.',
        );
        return;
      }
      final now = DateTime.now();
      setState(() => sending = true);
      store.orders.add(
        PendingPaperOrder(
          id: now.microsecondsSinceEpoch.toString(),
          side: widget.side,
          qty: q,
          trigger: price,
          above: price >= reference,
          gtc: gtc,
          createdAt: now.millisecondsSinceEpoch,
          expiresAt: DateTime(
            now.year,
            now.month,
            now.day + 1,
          ).millisecondsSinceEpoch,
          tp: take,
          sl: stop,
        ),
      );
      try {
        await store.save();
      } catch (_) {
        store.orders.removeLast();
        if (mounted)
          setState(() {
            sending = false;
            error = 'Could not save the pending order.';
          });
        return;
      }
      widget.app.notifyListeners();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Paper pending order saved. Fills only while Sona is open, needs internet.',
          ),
        ),
      );
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    final r = await widget.app.openPaper(widget.side, q, take, stop);
    if (!mounted) return;
    if (r != null) {
      setState(() {
        sending = false;
        error = r;
      });
      return;
    }
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${widget.side.toUpperCase()} paper order opened · ${lotsStr(q)}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final px = widget.side == 'buy' ? app.ask : app.bid;
    final lotsNow = parseNum(quantity.text);
    final q = lotsNow == null ? null : lotsNow * 100; // input is lots
    final fresh = app.priceFresh && px != null;
    final previewEntry = pending
        ? parseNum(trigger.text)
        : app.entrySidePrice(widget.side);
    final stop = tpsl ? parseNum(sl.text) : null;
    final target = tpsl ? parseNum(tp.text) : null;
    final preview =
        previewEntry != null &&
            q != null &&
            q.isFinite &&
            q > 0 &&
            validateProtection(widget.side, previewEntry, target, stop) == null
        ? OrderPreview(widget.side, previewEntry, q, stop, target)
        : null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          12,
          24,
          24 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 4,
                decoration: BoxDecoration(
                  color: cDim,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${widget.side.toUpperCase()} GOLD · Paper order',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              const Chip(label: Text('Quantity (lots · 0.01 = 1 oz)')),
              Row(
                children: [
                  IconButton(
                    onPressed: sending
                        ? null
                        : () {
                            selectedRiskBudget = null;
                            quantity.text =
                                ((parseNum(quantity.text) ?? .01) - .01)
                                    .clamp(.01, 100000)
                                    .toStringAsFixed(2);
                            setState(() {});
                          },
                    icon: const Icon(Icons.remove_circle_outline, size: 36),
                  ),
                  Expanded(
                    child: TextField(
                      controller: quantity,
                      onChanged: (_) =>
                          setState(() => selectedRiskBudget = null),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: sending
                        ? null
                        : () {
                            selectedRiskBudget = null;
                            quantity.text =
                                ((parseNum(quantity.text) ?? 0) + .01)
                                    .toStringAsFixed(2);
                            setState(() {});
                          },
                    icon: const Icon(Icons.add_circle_outline, size: 36),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Trade value ${px != null && q != null ? money(px * q) : "unavailable"}',
                style: const TextStyle(fontSize: 16),
              ),
              const Text(
                'Quantity is lots, XM-style: 1 lot = 100 oz, min/step 0.01 lot = 1 oz. Estimated paper margin uses assumed 1:500, not broker/server margin. No liquidation model.',
                style: TextStyle(color: cDim, fontSize: 11),
              ),
              const SizedBox(height: 8),
              Text(
                'Estimated margin ${px != null && q != null ? money(px * q / PaperMargin.leverage) : "unavailable"} · available ${money(app.estimatedFreeMargin)}',
                style: const TextStyle(fontSize: 12),
              ),
              const Text(
                'Account refresh required at submit. Pending orders recheck at fill; no margin reserved. Multiple devices can race. Server may reject.',
                style: TextStyle(color: cDim, fontSize: 11),
              ),
              const SizedBox(height: 12),
              Text(
                app.protectionStatus,
                style: const TextStyle(color: Colors.amber, fontSize: 12),
              ),
              if (app.uncertainCloses > 0)
                Text(
                  '${app.uncertainCloses} close outcome(s) need confirmation. No duplicate will be submitted.',
                  style: const TextStyle(color: cRed, fontSize: 12),
                ),
              const SizedBox(height: 12),
              SwitchListTile(
                title: Text(
                  '${widget.side == 'buy' ? "Buy" : "Sell"} When Price is',
                ),
                value: pending,
                onChanged: sending
                    ? null
                    : (v) => setState(() {
                        pending = v;
                        if (trigger.text.isEmpty) trigger.text = fmt(px);
                      }),
                tileColor: const Color(0xFF1E293F),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              if (pending) ...[
                TextField(
                  controller: trigger,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Price'),
                ),
                Text('Current ${widget.side} price: ${fmt(px)}'),
                SwitchListTile(
                  title: const Text('Good Until Cancelled'),
                  subtitle: Text(
                    gtc
                        ? 'Until cancelled or filled'
                        : 'Expires at local midnight',
                  ),
                  value: gtc,
                  onChanged: (v) => setState(() => gtc = v),
                ),
                const Text(
                  'Fills only while Sona is open, needs internet. Execution is at the next available side quote, not guaranteed at the trigger price.',
                  style: TextStyle(color: cDim, fontSize: 11),
                ),
                const SizedBox(height: 10),
              ],
              SwitchListTile(
                title: const Text('TP / SL'),
                value: tpsl,
                onChanged: sending ? null : (v) => setState(() => tpsl = v),
                tileColor: const Color(0xFF1E293F),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              if (tpsl) const Chip(label: Text('Price levels')),
              if (tpsl)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    children: [
                      TextField(
                        controller: tp,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Take Profit Level (optional)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: sl,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Stop Loss Level (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              if (tpsl)
                card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Size by risk',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: riskBudget,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: riskPercent
                                    ? 'Risk % of balance'
                                    : 'Risk amount (USD)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          DropdownButton<bool>(
                            value: riskPercent,
                            items: const [
                              DropdownMenuItem(value: true, child: Text('%')),
                              DropdownMenuItem(
                                value: false,
                                child: Text('USD'),
                              ),
                            ],
                            onChanged: sending
                                ? null
                                : (v) => setState(() => riskPercent = v!),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: sending ? null : sizeFromRisk,
                        child: const Text('Calculate size from stop'),
                      ),
                    ],
                  ),
                ),
              if (preview != null)
                card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Order preview · USD',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Size ${lotsStr(q!)} · Exposure ${money(preview.exposure)}',
                      ),
                      Text(
                        'Loss at stop: ${preview.loss == null ? "No stop set" : money(preview.loss)}',
                        style: const TextStyle(color: Colors.amber),
                      ),
                      Text(
                        'Gain at target: ${money(preview.gain)} · Reward/risk ${preview.rewardRisk?.toStringAsFixed(2) ?? "—"}',
                      ),
                      const Text(
                        'Estimates from fill prices. Gaps/slippage may exceed the stop risk. Fees/swap not included.',
                        style: TextStyle(color: cDim, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              if (error != null)
                Text(error!, style: const TextStyle(color: cRed)),
              if (!fresh)
                const Text(
                  'Quote stale or unavailable. Wait for a fresh quote.',
                  style: TextStyle(color: cRed),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: !fresh || sending ? null : submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.side == 'buy'
                        ? const Color(0xFF2ECC71)
                        : const Color(0xFFE0114F),
                    padding: const EdgeInsets.symmetric(vertical: 20),
                  ),
                  child: Text(
                    sending
                        ? 'Placing...'
                        : 'Place Order at ${pending ? trigger.text : fmt(px)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                pending
                    ? 'Pending paper order. Fills only while Sona is open, needs internet.'
                    : 'Market paper order. Spread/slippage apply. TP/SL checks can be delayed when the app is closed.',
                style: TextStyle(color: cDim, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// AppState as seen by the Friday order runner: the same unlock state,
/// quote freshness and manual open/close code the Sona screens use.
class _AppPaperDesk implements PaperDesk {
  _AppPaperDesk(this.app);
  final AppState app;
  @override
  bool get unlocked => app.unlocked;
  @override
  /// There is no PIN any more (7 Dec 2026), so this can never be true and
  /// the "Sona is locked, unlock with your PIN" path is unreachable.
  bool get hasSavedPin => false;
  @override
  bool get priceFresh => app.priceFresh;
  @override
  List<Map<String, dynamic>> get positions => app.positions;
  @override
  Future<void> refreshPrice() => app.fetchPrice();
  @override
  Future<void> refreshAccount() => app.paperRefresh();
  @override
  Future<String?> openPaper(String dir, double qty, double? tp, double? sl) =>
      app.openPaper(dir, qty, tp, sl);
  @override
  Future<String?> closePaper(Map<String, dynamic> t, {String? reason}) =>
      app.closePaper(t, reason: reason);
  @override
  String? marketClosed() => marketClosedMessage();
}
