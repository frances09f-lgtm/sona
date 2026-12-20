import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../market_data/models.dart';

enum ChartStyle {
  candles('Candles'),
  line('Line'),
  bars('Bars'),
  heikinAshi('Heikin Ashi');

  final String label;
  const ChartStyle(this.label);
}

bool validChartCandle(Candle c) =>
    [c.open, c.high, c.low, c.close].every((p) => p.isFinite && p > 0) &&
    c.high >= c.low &&
    c.high >= c.open &&
    c.high >= c.close &&
    c.low <= c.open &&
    c.low <= c.close;

/// A display-only snapshot; this module has no execution callbacks.
class ChartPosition {
  final String id;
  final bool buy;
  final double entry, quantity;
  final double? stop, target, pnl;
  const ChartPosition({
    this.id = '',
    required this.buy,
    required this.entry,
    required this.quantity,
    this.stop,
    this.target,
    this.pnl,
  });
  static ChartPosition? fromRecord(
    Map<String, dynamic> record, {
    double? mark,
    bool fresh = false,
  }) {
    double? number(dynamic v) =>
        v is num && v.isFinite && v > 0 ? v.toDouble() : null;
    final entry = number(record['entry']), qty = number(record['qty']);
    if (record['status'] != 'open' ||
        entry == null ||
        qty == null ||
        !['buy', 'sell'].contains(record['direction']))
      return null;
    final buy = record['direction'] == 'buy';
    final pnl = fresh && mark != null && mark.isFinite && mark > 0
        ? (mark - entry) * qty * (buy ? 1 : -1)
        : null;
    return ChartPosition(
      id: record['id']?.toString() ?? '',
      buy: buy,
      entry: entry,
      quantity: qty,
      stop: number(record['sl']),
      target: number(record['tp']),
      pnl: pnl?.isFinite == true ? pnl : null,
    );
  }
}

enum PositionLevelKind { entry, stop, target }

/// XM360 colors: entry red (sell) / green (buy), SL amber, TP teal.
Color positionLevelColor(ChartPosition p, PositionLevelKind kind) =>
    switch (kind) {
      PositionLevelKind.entry =>
        p.buy ? const Color(0xFF089981) : const Color(0xFFF23645),
      PositionLevelKind.stop => const Color(0xFFFF9800),
      PositionLevelKind.target => const Color(0xFF089981),
    };

/// PnL if price reaches [level] (entry tag uses live PnL instead).
double pnlAtChartLevel(ChartPosition p, double level) =>
    (level - p.entry) * p.quantity * (p.buy ? 1 : -1);

String positionSizeText(ChartPosition p, PositionLevelKind kind) {
  final q = p.quantity.toStringAsFixed(1);
  if (kind != PositionLevelKind.entry) return q;
  return p.buy ? q : '-$q';
}

String positionPnlText(double? pnl) => pnl == null
    ? '-- USD'
    : '${pnl >= 0 ? '+' : '-'} ${pnl.abs().toStringAsFixed(2)} USD';

/// Segmented pill geometry shared by painter + tap hit-testing so the
/// drawn pill and its tap target can never disagree. Pills sit left of
/// centre like XM360; overlapping pills bump down, lines stay true.
class PositionPill {
  final int index;
  final PositionLevelKind kind;
  final double price;
  final Rect rect;
  const PositionPill(this.index, this.kind, this.price, this.rect);
  Rect get closeRect =>
      Rect.fromLTWH(rect.right - 30, rect.top, 30, rect.height);
}

List<PositionPill> positionPills(
  List<ChartPosition> positions,
  double plotW,
  double plotH,
  double Function(double price) yOf,
) {
  final out = <PositionPill>[];
  final usedY = <double>[];
  final x = (plotW * 0.22).clamp(4.0, math.max(4.0, plotW - 192)).toDouble();
  for (var i = 0; i < positions.length; i++) {
    final p = positions[i];
    for (final (kind, price) in [
      (PositionLevelKind.entry, p.entry),
      (PositionLevelKind.stop, p.stop),
      (PositionLevelKind.target, p.target),
    ]) {
      if (price == null || !price.isFinite || price <= 0) continue;
      final yy = yOf(price);
      if (yy < 0 || yy > plotH) continue;
      var cy = yy.clamp(14.0, math.max(14.0, plotH - 14)).toDouble();
      while (usedY.any((u) => (u - cy).abs() < 29)) {
        cy += 30;
        if (cy > plotH - 14) break;
      }
      usedY.add(cy);
      out.add(PositionPill(i, kind, price, Rect.fromLTWH(x, cy - 13, 188, 26)));
    }
  }
  return out;
}

/// XM360-style tag text for an open trade on the chart:
/// direction arrow, size and live PnL. Stale/absent quote (pnl null)
/// shows "PnL --", never a wrong number.
String positionTagText(ChartPosition p) {
  final qty = p.quantity == p.quantity.roundToDouble()
      ? p.quantity.toStringAsFixed(0)
      : p.quantity.toStringAsFixed(2);
  final pnl = p.pnl == null
      ? 'PnL --'
      : '${p.pnl! >= 0 ? '+' : '-'}\$${p.pnl!.abs().toStringAsFixed(2)}';
  return '${p.buy ? '\u25B2 BUY' : '\u25BC SELL'} $qty oz  $pnl';
}

/// Rolling buffer of recent live ticks (millisecond timestamp + price).
/// The chart builds its forming/recent bars from this buffer, so the bars
/// and the live price line share ONE source and cannot diverge.
class TickBuffer {
  TickBuffer({this.keep = const Duration(minutes: 12)});
  final Duration keep;
  final List<(int ms, double price)> ticks = [];

  void add(DateTime at, double price) {
    if (!price.isFinite || price <= 0) return;
    ticks.add((at.millisecondsSinceEpoch, price));
    final cutoff = at.millisecondsSinceEpoch - keep.inMilliseconds;
    while (ticks.isNotEmpty && ticks.first.$1 < cutoff) {
      ticks.removeAt(0);
    }
  }

  /// OHLC of ticks inside [start, end); null when the window has no ticks.
  (double, double, double, double)? ohlc(DateTime start, DateTime end) {
    double? o, h, l, c;
    for (final t in ticks) {
      final dt = DateTime.fromMillisecondsSinceEpoch(t.$1);
      if (dt.isBefore(start) || !dt.isBefore(end)) continue;
      o ??= t.$2;
      h = h == null ? t.$2 : (t.$2 > h ? t.$2 : h);
      l = l == null ? t.$2 : (t.$2 < l ? t.$2 : l);
      c = t.$2;
    }
    return o == null ? null : (o, h!, l!, c!);
  }
}

class ChartMarketSnapshot {
  final double? price;
  final bool fresh;

  /// Real bid/ask from the BBO feed, when available. MetaTrader draws both
  /// lines on the chart; Sona does the same (bid = main chart basis).
  final double? bid;
  final double? ask;
  final List<ChartPosition> positions;

  /// Recent live ticks (same stream that sets [price]); used to build the
  /// forming bar. Null/empty when the app just started.
  final List<(int ms, double price)>? liveTicks;

  /// True when the candle feed is the same instrument as [price] (spot
  /// XAU/USD). A token-proxy feed (PAXG/XAUT) is NOT the same instrument:
  /// folding the spot quote into its bars is what drew the one giant
  /// stretched candle he reported on 15 and 22 Nov 2026, so the chart then
  /// draws the provider's real bars untouched.
  final bool quoteMatchesCandles;
  const ChartMarketSnapshot({
    this.price,
    this.fresh = true,
    this.bid,
    this.ask,
    this.positions = const [],
    this.liveTicks,
    this.quoteMatchesCandles = true,
  });
  String get summary =>
      'Paper · display only · ' +
      positions
          .asMap()
          .entries
          .map((e) {
            final p = e.value;
            final result = fresh && p.pnl != null
                ? '${p.pnl! >= 0 ? '+' : '-'}\$${p.pnl!.abs().toStringAsFixed(2)}'
                : 'PnL unavailable (no fresh quote)';
            return '${e.key + 1} ${p.buy ? 'BUY' : 'SELL'} ${(p.quantity / 100).toStringAsFixed(p.quantity < 1 ? 4 : 2)} lot${p.quantity > 1 ? 's' : ''} (${p.quantity} oz) $result';
          })
          .join(' · ');
}

class IndicatorSettingsDialog extends StatefulWidget {
  final List<int> values;
  const IndicatorSettingsDialog({super.key, required this.values});
  @override
  State<IndicatorSettingsDialog> createState() =>
      _IndicatorSettingsDialogState();
}

class _IndicatorSettingsDialogState extends State<IndicatorSettingsDialog> {
  late final controllers = widget.values
      .map((v) => TextEditingController(text: '$v'))
      .toList();
  String? error;
  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Indicator settings'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Periods: 2–200 candles. Toggle each indicator in the Indicators menu. Layout presets save these values.',
          ),
          for (var i = 0; i < controllers.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextField(
                key: ValueKey('indicator-period-$i'),
                controller: controllers[i],
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: [
                    'EMA period',
                    'RSI period',
                    'MACD fast',
                    'MACD slow',
                    'MACD signal',
                  ][i],
                ),
              ),
            ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final v = controllers
              .map((c) => int.tryParse(c.text.trim()) ?? 0)
              .toList();
          if (v.any((n) => n < 2 || n > 200) || v[2] >= v[3]) {
            setState(
              () => error = 'Use 2–200; MACD fast must be less than slow.',
            );
            return;
          }
          Navigator.pop(context, v);
        },
        child: const Text('Apply'),
      ),
    ],
  );
}

/// Reserve a useful price plot even in a short landscape viewport.
double chartPaneHeight(double height, bool rsi, bool macd) {
  final count = (rsi ? 1 : 0) + (macd ? 1 : 0);
  return count == 0 ? 0 : math.min(64.0, math.max(0.0, (height - 96) / count));
}

/// Closest non-overlapping label slot; lines remain at their actual prices.
double? overlayLabelY(double preferred, double plotHeight, List<double> used) {
  final maxY = math.max(0.0, plotHeight - 12.0);
  final start = preferred.clamp(0.0, maxY).toDouble();
  for (var step = 0; step <= (plotHeight / 12).ceil(); step++) {
    for (final direction in step == 0 ? [1] : [-1, 1]) {
      final y = start + step * direction * 12;
      if (y < 0 || y > maxY) continue;
      if (used.every((v) => (v - y).abs() >= 12)) return y;
    }
  }
  return null;
}
