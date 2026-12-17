part of 'main.dart';

class PositionsTab extends StatefulWidget {
  final AppState app;
  final VoidCallback? onOpenPosition;
  const PositionsTab({super.key, required this.app, this.onOpenPosition});
  @override
  State<PositionsTab> createState() => _PositionsTabState();
}

class _PositionsTabState extends State<PositionsTab> {
  int _section = 0; // 0 open, 1 pending orders, 2 history
  final Set<String> _histExpanded = {};
  // History filters (spec 26): time, result, direction.
  String _timeFilter = 'today';
  String _resultFilter = 'all';
  String _dirFilter = 'all';

  AppState get app => widget.app;

  List<Map<String, dynamic>> _filteredHist(List<Map<String, dynamic>> hist) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(Duration(days: now.weekday - 1));
    final monthStart = DateTime(now.year, now.month);
    return hist.where((t) {
      if (_timeFilter != 'all') {
        final d = DateTime.tryParse(t['closed_at']?.toString() ?? '')
            ?.toLocal();
        if (d == null) return false;
        switch (_timeFilter) {
          case 'today':
            if (d.isBefore(todayStart) ||
                !d.isBefore(todayStart.add(const Duration(days: 1))))
              return false;
            break;
          case 'yesterday':
            final y = todayStart.subtract(const Duration(days: 1));
            if (d.isBefore(y) || !d.isBefore(todayStart)) return false;
            break;
          case 'week':
            if (d.isBefore(weekStart)) return false;
            break;
          case 'month':
            if (d.isBefore(monthStart)) return false;
            break;
        }
      }
      if (_resultFilter != 'all') {
        final pnl = (t['pnl'] as num?)?.toDouble();
        if (pnl == null) return false;
        if (_resultFilter == 'win' && pnl <= 0) return false;
        if (_resultFilter == 'loss' && pnl >= 0) return false;
      }
      if (_dirFilter != 'all' && t['direction'] != _dirFilter) return false;
      return true;
    }).toList();
  }

  Widget _fdrop(
    String label,
    String value,
    Map<String, String> options,
    String group,
  ) {
    return Expanded(
      child: DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: value,
        isDense: true,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: cDim, fontSize: 11),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 6,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: Color(0xFF1E293F)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: Color(0xFF2ECC71)),
          ),
        ),
        dropdownColor: const Color(0xFF1A2438),
        style: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 12,
          color: Colors.white,
        ),
        items: [
          for (final e in options.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() {
          if (v == null) return;
          if (group == 'time') {
            _timeFilter = v;
          } else if (group == 'result') {
            _resultFilter = v;
          } else {
            _dirFilter = v;
          }
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = app.positions.where((t) => t['status'] == 'open').toList();
    final hist = app.positions.where((t) => t['status'] == 'closed').toList()
      ..sort(
        (a, b) => (b['closed_at'] ?? '').toString().compareTo(
          (a['closed_at'] ?? '').toString(),
        ),
      );
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
          child: Row(
            children: [
              _tabBtn(
                'Open Positions',
                _section == 0,
                () => setState(() => _section = 0),
              ),
              const SizedBox(width: 9),
              _tabBtn(
                'Pending Orders',
                _section == 1,
                () => setState(() => _section = 1),
              ),
              const SizedBox(width: 9),
              _tabBtn(
                'History',
                _section == 2,
                () => setState(() => _section = 2),
              ),
              if (open.isNotEmpty) ...[
                const SizedBox(width: 12),
                Text(
                  '${open.length} open',
                  style: const TextStyle(color: cDim, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
        if (_section == 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Column(
              children: [
                Row(
                  children: [
                    _fdrop('Time', _timeFilter, const {
                      'all': 'All',
                      'today': 'Today',
                      'yesterday': 'Yesterday',
                      'week': 'Week',
                      'month': 'Month',
                    }, 'time'),
                    const SizedBox(width: 8),
                    _fdrop('Result', _resultFilter, const {
                      'all': 'All',
                      'win': 'Winning',
                      'loss': 'Losing',
                    }, 'result'),
                    const SizedBox(width: 8),
                    _fdrop('Side', _dirFilter, const {
                      'all': 'All',
                      'buy': 'Buy',
                      'sell': 'Sell',
                    }, 'dir'),
                  ],
                ),
              ],
            ),
          ),
        if (_section == 0)
          // User request: current gold price visible with the positions.
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
            child: Row(
              children: [
                const Text(
                  'XAU/USD',
                  style: TextStyle(color: cDim, fontSize: 12),
                ),
                const SizedBox(width: 8),
                Text(
                  app.priceOk ? '\$${fmt(app.chartBasis)}' : '--',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: app.priceFresh ? Colors.white : cDim,
                  ),
                ),
                const SizedBox(width: 8),
                if (app.bid != null && app.ask != null)
                  Text(
                    'Bid ${fmt(app.bid)} · Ask ${fmt(app.ask)}',
                    style: const TextStyle(color: cDim, fontSize: 11),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _section == 2
              ? _historyList(_filteredHist(hist))
              : _section == 1
              ? _pendingList()
              : _openList(open),
        ),
      ],
    );
  }

  Widget _tabBtn(String label, bool on, VoidCallback tap) => GestureDetector(
    onTap: tap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 11),
      decoration: BoxDecoration(
        color: on ? Colors.white : cPill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: on ? cBg : cDim,
          fontWeight: FontWeight.w700,
          fontSize: 14.5,
        ),
      ),
    ),
  );

  Widget _pendingList() {
    final orders = (app.pendingOrders?.orders ?? [])
        .where(
          (o) =>
              o.status == 'pending' ||
              o.status == 'needsReview' ||
              o.status == 'submitting',
        )
        .toList();
    if (orders.isEmpty) return _emptyState('No pending orders');
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      itemCount: orders.length,
      itemBuilder: (ctx, i) {
        final o = orders[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cCard,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              xmCoin(36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GOLD',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${o.side.toUpperCase()} ${lotsStr(o.qty)} '
                      '${o.above ? 'at or above' : 'at or below'} ${fmt(o.trigger)}\n'
                      '${o.status} · ${o.gtc ? 'GTC' : 'expires at local midnight'} · '
                      'fills only while Sona is open, needs internet'
                      '${o.note == null ? '' : '\n${o.note}'}',
                      style: const TextStyle(color: cDim, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (o.status == 'pending')
                IconButton(
                  icon: const Icon(Icons.close, color: cDim),
                  tooltip: 'Cancel pending order',
                  onPressed: () async {
                    await app.pendingOrders!.cancel(o.id);
                    if (mounted) setState(() {});
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  /// XM concentric-circle empty state.
  Widget _emptyState(String label) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 190,
          height: 190,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: cCard, width: 2),
          ),
          alignment: Alignment.center,
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: cPill, width: 3),
            ),
            alignment: Alignment.center,
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF5B6B87), width: 4),
              ),
              child: const Icon(Icons.add, size: 44, color: Color(0xFF5B6B87)),
            ),
          ),
        ),
        const SizedBox(height: 32),
        Text(label, style: const TextStyle(color: cDim, fontSize: 15)),
        const SizedBox(height: 24),
        GestureDetector(
          onTap: widget.onOpenPosition,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 16),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF5B6B87), width: 1.4),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Text(
              'Open a position',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _openList(List<Map<String, dynamic>> open) {
    if (open.isEmpty) {
      return _emptyState('Nothing here yet!');
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      itemCount: open.length + 1,
      itemBuilder: (ctx, i) {
        if (i == open.length) {
          return const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'TP/SL edits stay on this device. Android background checks may be delayed or stopped; always-on server protection is not deployed.',
              style: TextStyle(color: cDim, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          );
        }
        return _positionCard(open[i]);
      },
    );
  }

  Widget _positionCard(Map<String, dynamic> t) {
    final id = t['id'].toString();
    final buy = t['direction'] == 'buy';
    final qty = (t['qty'] as num).toDouble();
    final live = app.livePnl(t);
    final isExpanded = app.expanded.contains(id);
    final tp = app.effectiveLimit(t, 'tp');
    final sl = app.effectiveLimit(t, 'sl');
    final isClosing = app.closing.contains(id);
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('open-position-$id'),
            onTap: () => setState(() {
              isExpanded ? app.expanded.remove(id) : app.expanded.add(id);
            }),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'GOLD',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            buy ? Icons.arrow_upward : Icons.arrow_downward,
                            size: 13,
                            color: buy ? cGreen : cRed,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${lotsStr(qty)}  ${buy ? 'BUY' : 'SELL'}',
                            style: TextStyle(
                              color: buy ? cGreen : cRed,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Text(
                  money(live, sign: true),
                  style: TextStyle(
                    color: cls(live),
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                Icon(
                  isExpanded ? Icons.expand_less : Icons.expand_more,
                  color: cDim,
                ),
              ],
            ),
          ),
          if (isExpanded) ...[
            const SizedBox(height: 10),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cRed,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: (!app.priceFresh || isClosing)
                  ? null
                  : () => _confirmClose(t),
              child: Text(
                isClosing
                    ? 'Closing...'
                    : 'Close Trade: ${money(live, sign: true)}',
              ),
            ),
            const SizedBox(height: 10),
            TradeExplanationCard(
              data: TradeExplanation(
                entry: (t['entry'] as num).toDouble(),
                qty: qty,
                buy: buy,
                stop: sl,
                target: tp,
                spread: app.spread,
              ),
              fresh: app.priceFresh,
            ),
            const Divider(color: cBorder, height: 24),
            _row('Order ID', id),
            _row('Instrument', 'GOLD'),
            _row('Amount', '${fmt(qty)} Troy Ounce${qty == 1 ? '' : 's'}'),
            _row('Direction', buy ? 'BUY' : 'SELL'),
            _row('Open Price', fmt((t['entry'] as num).toDouble())),
            _row('Current Price', app.priceOk ? fmt(app.price) : 'Unavailable'),
            _row('PnL', money(live, sign: true), color: cls(live)),
            _row('Price Move (%)', () {
              final m = app.movePct(t);
              return m == null
                  ? '-'
                  : '${m > 0 ? '+' : ''}${m.toStringAsFixed(3)}%';
            }()),
            _row('Time Opened', _fmtTime(t['opened_at']?.toString())),
            _row(
              'Take Profit / Stop Loss',
              '${tp == null ? '-' : fmt(tp)} / ${sl == null ? '-' : fmt(sl)}',
            ),
            const SizedBox(height: 8),
            _limitSwitch(t, 'tp', 'Take Profit', tp),
            _limitSwitch(t, 'sl', 'Stop Loss', sl),
          ],
        ],
      ),
      padding: const EdgeInsets.all(14),
    );
  }

  Widget _limitSwitch(
    Map<String, dynamic> t,
    String key,
    String label,
    double? v,
  ) {
    final on = v != null;
    return InkWell(
      onTap: () async {
        if (on) {
          setState(() => app.setLimit(t['id'].toString(), key, null));
        } else {
          await _askLimit(t, key, label);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 14)),
                  Text(
                    on
                        ? '${fmt(v)}  ${money(pnlAtLevel(t, v), sign: true)}'
                        : 'Off',
                    style: TextStyle(
                      color: on ? cls(pnlAtLevel(t, v)) : cDim,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: on,
              activeTrackColor: cGreen,
              onChanged: (nv) async {
                if (!nv) {
                  setState(() => app.setLimit(t['id'].toString(), key, null));
                } else {
                  await _askLimit(t, key, label);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _askLimit(
    Map<String, dynamic> t,
    String key,
    String label,
  ) async {
    final buy = t['direction'] == 'buy';
    final existing = t[key];
    // User request: prefill with the live price so he nudges from there
    // (existing value wins when one is already set), and show the open
    // price for reference instead of a useless "e.g." placeholder.
    final start = existing != null
        ? fmt((existing as num).toDouble())
        : (app.price != null ? fmt(app.price!) : '');
    final ctrl = TextEditingController(text: start);
    final open = (t['entry'] as num?)?.toDouble();
    String? error;
    final val = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: cCard,
          title: Text(
            '$label price (\$ per troy ounce)',
            style: const TextStyle(fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (open != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Entry: ${fmt(open)} · Size: ${lotsStr((t['qty'] as num?)?.toDouble() ?? 0)}',
                      style: const TextStyle(color: cDim, fontSize: 12),
                    ),
                  ),
                ),
              TextField(
                controller: ctrl,
                autofocus: true,
                onChanged: (_) => setD(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(),
              ),
              if (open != null)
                Wrap(
                  spacing: 8,
                  children: [1, 3, 5, 10]
                      .map(
                        (offset) => ActionChip(
                          label: Text('${key == "tp" ? "+" : "-"}$offset'),
                          onPressed: () {
                            final level = quickProtectionLevel(
                              t,
                              key,
                              offset.toDouble(),
                            );
                            if (level != null) {
                              ctrl.text = fmt(level);
                              setD(() => error = null);
                            }
                          },
                        ),
                      )
                      .toList(),
                ),
              Builder(
                builder: (_) {
                  final v = double.tryParse(ctrl.text.trim());
                  final pnl = v == null ? null : pnlAtLevel(t, v);
                  if (pnl == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Projected P/L at $label: ${money(pnl, sign: true)}',
                        style: TextStyle(
                          color: cls(pnl),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: const TextStyle(color: cRed, fontSize: 12),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(ctrl.text.trim());
                if (v == null || !v.isFinite || v <= 0) {
                  setD(() => error = 'Enter a positive price');
                  return;
                }
                final above = key == 'tp' ? buy : !buy;
                if (app.priceFresh &&
                    (above ? v <= app.price! : v >= app.price!)) {
                  setD(
                    () => error =
                        'Choose a level ${above ? 'above' : 'below'} the current price',
                  );
                  return;
                }
                Navigator.pop(ctx, v);
              },
              child: const Text('Set'),
            ),
          ],
        ),
      ),
    );
    if (val != null) setState(() => app.setLimit(t['id'].toString(), key, val));
  }

  Widget _row(String k, String v, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(k, style: const TextStyle(color: cDim, fontSize: 13)),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color ?? Colors.white,
            ),
          ),
        ),
      ],
    ),
  );

  String _fmtTime(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '-';
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}/${p(d.month)}/${p(d.year % 100)} ${p(d.hour)}:${p(d.minute)}:${p(d.second)}';
  }

  Future<void> _confirmClose(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: Text(
          'Close this ${t['direction'].toString().toUpperCase()} at the live price?',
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
    if (ok == true) {
      final r = await app.closePaper(t);
      if (!mounted) return;
      if (r != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              r.startsWith('closed')
                  ? 'Closed at ${fmt(app.price)}${r.contains(':') ? ' · ${r.split(':')[1]}' : ''}'
                  : r,
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  /// Stage (e): journal note editor for a closed paper trade.
  Future<void> _editNote(
    BuildContext context,
    Map<String, dynamic> t,
    String current,
  ) async {
    final ctrl = TextEditingController(text: current);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('Journal note'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Why did you take this trade? What happened?',
          ),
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
    if (saved == true) {
      app.setTradeNote(t['id'].toString(), ctrl.text);
    }
  }

  Widget _historyList(List<Map<String, dynamic>> hist) {
    final summary = HistorySummary.from(hist);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      itemCount: hist.length + 1,
      itemBuilder: (ctx, i) {
        if (i == 0)
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(color: cDim.withValues(alpha: .45)),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.swap_calls, color: cDim),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Realized P/L · USD',
                            style: TextStyle(color: cDim, fontSize: 13),
                          ),
                          Text(
                            summary.known == 0 && summary.missing > 0
                                ? '--'
                                : money(summary.total, sign: true),
                            style: TextStyle(
                              color: summary.known == 0
                                  ? cDim
                                  : cls(summary.total),
                              fontSize: 25,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${hist.length} closed ${hist.length == 1 ? 'trade' : 'trades'} in selected filters${summary.missing > 0 ? ' · Partial: ${summary.missing} missing P/L' : ''}',
                  style: const TextStyle(color: cDim, fontSize: 12),
                ),
                if (hist.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 28),
                    child: Text(
                      'No closed trades match',
                      style: TextStyle(color: cDim),
                    ),
                  ),
              ],
            ),
          );
        final t = hist[i - 1];
        final buy = t['direction'] == 'buy';
        final rawPnl = t['pnl'];
        final pnl = rawPnl is num && rawPnl.toDouble().isFinite
            ? rawPnl.toDouble()
            : null;
        final d = DateTime.tryParse(t['closed_at']?.toString() ?? '')
            ?.toLocal();
        final tid = t['id'].toString();
        final isExp = _histExpanded.contains(tid);
        // User request: collapsed dropdown rows - one summary line each,
        // tap the chevron to open the full details.
        return card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => setState(
                  () => isExp
                      ? _histExpanded.remove(tid)
                      : _histExpanded.add(tid),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: Color(0xFF2ECC71),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.view_in_ar,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'GOLD',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                buy ? Icons.north_east : Icons.south_east,
                                color: buy ? cGreen : cRed,
                                size: 18,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  '${fmt((t['qty'] as num).toDouble())} Troy Ounce(s)',
                                  style: const TextStyle(
                                    color: cDim,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      money(pnl, sign: true),
                      style: TextStyle(
                        color: cls(pnl),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Icon(
                      isExp ? Icons.expand_less : Icons.expand_more,
                      color: cDim,
                    ),
                  ],
                ),
              ),
              if (isExp) ...[
                const SizedBox(height: 8),
                TradeExplanationCard(
                  data: TradeExplanation(
                    entry: (t['entry'] as num).toDouble(),
                    qty: (t['qty'] as num).toDouble(),
                    buy: buy,
                    stop: (t['sl'] as num?)?.toDouble(),
                    target: (t['tp'] as num?)?.toDouble(),
                  ),
                  fresh: false,
                  historical: true,
                ),
                const SizedBox(height: 6),
                Text(
                  'Entry ${fmt((t['entry'] as num).toDouble())} → Exit ${t['exit'] == null ? '-' : fmt((t['exit'] as num).toDouble())}'
                  '${t['reason'] != null && t['reason'].toString().isNotEmpty ? ' · ${t['reason']}' : ''}\n'
                  '${d == null ? '' : '${d.day} ${_month(d.month)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'}',
                  style: const TextStyle(
                    color: cDim,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
              if (isExp)
                Builder(
                  builder: (ctx2) {
                    final note = app.tradeNotes[t['id'].toString()] ?? '';
                    return GestureDetector(
                      onTap: () => _editNote(ctx2, t, note),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.edit_note, size: 14, color: cDim),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                note.isEmpty ? 'Add a journal note' : note,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: note.isEmpty ? cDim : Colors.white70,
                                  fontSize: 11,
                                  fontStyle: note.isEmpty
                                      ? FontStyle.italic
                                      : FontStyle.normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  String _month(int m) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][m - 1];
}

Widget _pill(String label, bool buy) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
  decoration: BoxDecoration(
    color: (buy ? cGreen : cRed).withValues(alpha: 0.15),
    borderRadius: BorderRadius.circular(6),
  ),
  child: Text(
    label,
    style: TextStyle(
      color: buy ? cGreen : cRed,
      fontSize: 11,
      fontWeight: FontWeight.bold,
    ),
  ),
);

class AddTab extends StatefulWidget {
  final AppState app;
  const AddTab({super.key, required this.app});
  @override
  State<AddTab> createState() => _AddTabState();
}

class _AddTabState extends State<AddTab> {
  String dir = 'buy';
  String editingId = '';
  final instrumentCtrl = TextEditingController(text: 'XAU/USD');
  final entryCtrl = TextEditingController();
  final exitCtrl = TextEditingController();
  final pnlCtrl = TextEditingController();
  final tpCtrl = TextEditingController();
  final slCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final journalQty = TextEditingController();
  final costsCtrl = TextEditingController(text: '0');
  final setupCtrl = TextEditingController();
  bool legacySizeUnknown = false;
  @override
  void dispose() {
    for (final c in [
      instrumentCtrl,
      entryCtrl,
      exitCtrl,
      pnlCtrl,
      tpCtrl,
      slCtrl,
      noteCtrl,
      journalQty,
      costsCtrl,
      setupCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime when = DateTime.now();
  bool pnlManual = false;
  bool saving = false;
  String err = '';

  AppState get app => widget.app;

  void autoPnl() {
    if (pnlManual) return;
    final en = double.tryParse(entryCtrl.text.trim());
    final ex = double.tryParse(exitCtrl.text.trim());
    final lotsIn = double.tryParse(journalQty.text.trim());
    final qty = lotsIn == null ? null : lotsIn * 100; // input is lots
    final costs = double.tryParse(costsCtrl.text.trim());
    final value = en == null || ex == null || qty == null || costs == null
        ? null
        : journalNet(side: dir, entry: en, exit: ex, qty: qty, costs: costs);
    pnlCtrl.text = value?.toString() ?? '';
  }

  void resetForm() {
    setState(() {
      editingId = '';
      dir = 'buy';
      instrumentCtrl.text = 'XAU/USD';
      entryCtrl.clear();
      exitCtrl.clear();
      pnlCtrl.clear();
      tpCtrl.clear();
      slCtrl.clear();
      noteCtrl.clear();
      journalQty.clear();
      costsCtrl.text = '0';
      setupCtrl.clear();
      legacySizeUnknown = false;
      when = DateTime.now();
      pnlManual = false;
      err = '';
    });
  }

  void editTrade(Map<String, dynamic> t) {
    setState(() {
      journalQty.text = t['qty'] == null
          ? ''
          : ((t['qty'] as num) / 100).toString(); // show lots
      costsCtrl.text = t['costs']?.toString() ?? '0';
      setupCtrl.text = t['setup']?.toString() ?? '';
      legacySizeUnknown = t['qty'] == null;
      editingId = t['id'].toString();
      dir = t['direction']?.toString() ?? 'buy';
      instrumentCtrl.text = t['instrument']?.toString() ?? 'XAU/USD';
      entryCtrl.text = t['entry']?.toString() ?? '';
      exitCtrl.text = t['exit']?.toString() ?? '';
      pnlCtrl.text = t['pnl']?.toString() ?? '';
      pnlManual = t['pnl_mode'] == 'manual' || t['schema'] != 2;
      tpCtrl.text = t['tp']?.toString() ?? '';
      slCtrl.text = t['sl']?.toString() ?? '';
      noteCtrl.text = t['note']?.toString() ?? '';
      when =
          DateTime.tryParse(t['traded_at']?.toString() ?? '')?.toLocal() ??
          DateTime.now();
      err = '';
    });
  }

  double? pn(String s) => s.trim().isEmpty ? null : double.tryParse(s.trim());

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          editingId.isEmpty ? 'Log a manual trade' : 'Edit trade',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _seg(
                      'Buy',
                      cGreen,
                      dir == 'buy',
                      () => setState(() {
                        dir = 'buy';
                        autoPnl();
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _seg(
                      'Sell',
                      cRed,
                      dir == 'sell',
                      () => setState(() {
                        dir = 'sell';
                        autoPnl();
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: instrumentCtrl,
                decoration: const InputDecoration(labelText: 'Instrument'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: entryCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => autoPnl(),
                      decoration: const InputDecoration(labelText: 'Entry'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: exitCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => autoPnl(),
                      decoration: const InputDecoration(
                        labelText: 'Exit (optional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: journalQty,
                      onChanged: (_) {
                        setState(() {
                          pnlManual = false;
                          autoPnl();
                        });
                      },
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Quantity (lots · 1 lot = 100 oz)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: costsCtrl,
                      onChanged: (_) => setState(autoPnl),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Total costs (USD)',
                      ),
                    ),
                  ),
                ],
              ),
              const Text(
                'Use actual fill prices. Do not subtract spread twice. Costs cover commission and financing charges.',
                style: TextStyle(color: cDim, fontSize: 11),
              ),
              if (legacySizeUnknown)
                const Text(
                  'Legacy size unknown. Recorded net PnL is preserved; enter size to recalculate.',
                  style: TextStyle(color: Colors.amber, fontSize: 12),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: setupCtrl,
                decoration: const InputDecoration(
                  labelText: 'Setup tag (optional)',
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() {
                  pnlManual = false;
                  autoPnl();
                }),
                child: const Text('Use calculated net PnL'),
              ),
              TextField(
                controller: pnlCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                onChanged: (v) => setState(() => pnlManual = v.isNotEmpty),
                decoration: const InputDecoration(
                  labelText: 'Net PnL USD (auto; editable override)',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: tpCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'TP (optional)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: slCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'SL (optional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: cBorder),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.schedule, color: cDim, size: 18),
                label: Text(
                  '${when.day}/${when.month}/${when.year} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(color: Colors.white),
                ),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: when,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                  );
                  if (d == null || !mounted) return;
                  final tm = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(when),
                  );
                  if (tm == null) return;
                  setState(
                    () => when = DateTime(
                      d.year,
                      d.month,
                      d.day,
                      tm.hour,
                      tm.minute,
                    ),
                  );
                },
              ),
              if (err.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    err,
                    style: const TextStyle(color: cRed, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: cGreen,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: saving ? null : _save,
                      child: Text(
                        saving
                            ? 'Saving...'
                            : (editingId.isEmpty
                                  ? 'Save trade'
                                  : 'Update trade'),
                      ),
                    ),
                  ),
                  if (editingId.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: cBorder),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: resetForm,
                      child: const Text(
                        'Cancel',
                        style: TextStyle(color: cDim),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Logged trades',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (app.trades.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(
              child: Text(
                'No trades logged yet',
                style: TextStyle(color: cDim),
              ),
            ),
          )
        else
          ...app.trades.map((t) => _tradeTile(t)),
      ],
    );
  }

  Widget _seg(
    String label,
    Color color,
    bool on,
    VoidCallback tap,
  ) => GestureDetector(
    onTap: tap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        color: on ? color.withValues(alpha: 0.2) : cBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: on ? color : cBorder, width: on ? 1.5 : 1),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(color: on ? color : cDim, fontWeight: FontWeight.w700),
      ),
    ),
  );

  Widget _tradeTile(Map<String, dynamic> t) {
    final buy = t['direction'] == 'buy';
    final rawPnl = t['pnl'];
    final pnl = rawPnl is num && rawPnl.toDouble().isFinite
        ? rawPnl.toDouble()
        : null;
    final sizeDescription = t['qty'] == null
        ? 'Legacy size unknown · recorded PnL'
        : '${lotsStr((t['qty'] as num?) ?? 0)} · costs ${money((t['costs'] as num?) ?? 0)}';
    final d = DateTime.tryParse(t['traded_at']?.toString() ?? '')?.toLocal();
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  _pill(buy ? 'BUY' : 'SELL', buy),
                  const SizedBox(width: 8),
                  Text(
                    t['instrument']?.toString() ?? 'XAU/USD',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Text(
                pnl == null ? 'open' : money(pnl, sign: true),
                style: TextStyle(color: cls(pnl), fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            sizeDescription,
            style: const TextStyle(color: cDim, fontSize: 12),
          ),
          if ((t['setup']?.toString() ?? '').isNotEmpty)
            Chip(label: Text(t['setup'].toString())),
          Text(
            'Entry ${t['entry'] ?? '-'}'
            '${t['exit'] != null ? ' → Exit ${t['exit']}' : ''}'
            '${t['tp'] != null ? ' · TP ${t['tp']}' : ''}'
            '${t['sl'] != null ? ' · SL ${t['sl']}' : ''}'
            '${d != null ? '\n${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}' : ''}',
            style: const TextStyle(color: cDim, fontSize: 12, height: 1.4),
          ),
          if (t['note'] != null && t['note'].toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                t['note'].toString(),
                style: const TextStyle(fontSize: 12, color: cDim),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => editTrade(t),
                child: const Text(
                  'Edit',
                  style: TextStyle(color: cDim, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () => _del(t),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: cRed, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final en = pn(entryCtrl.text);
    if (en == null || !en.isFinite || en <= 0) {
      setState(() => err = 'Enter the entry price');
      return;
    }
    autoPnl();
    final pnl = pn(pnlCtrl.text);
    final ex = pn(exitCtrl.text);
    final lotsIn = pn(journalQty.text);
    final qty = lotsIn == null ? null : lotsIn * 100; // input is lots
    final costs = pn(costsCtrl.text);
    if (costs == null ||
        !costs.isFinite ||
        costs < 0 ||
        (journalQty.text.trim().isNotEmpty &&
            (qty == null || !qty.isFinite || qty <= 0)) ||
        (exitCtrl.text.trim().isNotEmpty &&
            (ex == null || !ex.isFinite || ex <= 0)) ||
        (pnlCtrl.text.trim().isNotEmpty && (pnl == null || !pnl.isFinite)) ||
        (ex != null && !pnlManual && qty == null)) {
      setState(
        () => err = 'Use positive prices/size and non-negative costs. A closed calculated trade needs quantity.',
      );
      return;
    }
    for (final text in [tpCtrl.text, slCtrl.text]) {
      final value = pn(text);
      if (text.trim().isNotEmpty &&
          (value == null || !value.isFinite || value <= 0)) {
        setState(() => err = 'Use finite positive TP/SL prices.');
        return;
      }
    }
    final t = {
      'id': editingId.isEmpty ? newJournalId() : editingId,
      'instrument': instrumentCtrl.text.trim().isEmpty
          ? 'XAU/USD'
          : instrumentCtrl.text.trim(),
      'direction': dir,
      'qty': qty,
      'costs': costs,
      'setup': setupCtrl.text.trim(),
      'schema': 2,
      'pnl_mode': pnlManual ? 'manual' : 'calculated',
      'entry': en,
      'exit': ex,
      'pnl': pnl,
      'tp': pn(tpCtrl.text),
      'sl': pn(slCtrl.text),
      'note': noteCtrl.text.trim(),
      'traded_at': when.toUtc().toIso8601String(),
    };
    setState(() {
      saving = true;
      err = '';
    });
    final r = await app.saveTrade(t);
    if (!mounted) return;
    if (r != null) {
      setState(() {
        err = r;
        saving = false;
      });
    } else {
      final wasEdit = editingId.isNotEmpty;
      resetForm();
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(wasEdit ? 'Trade updated' : 'Trade saved'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _del(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cCard,
        title: const Text('Delete this trade?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: cRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final r = await app.deleteTrade(t);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(r ?? 'Deleted'),
          duration: const Duration(seconds: 2),
        ),
      );
      if (editingId == t['id'].toString()) resetForm();
    }
  }
}

