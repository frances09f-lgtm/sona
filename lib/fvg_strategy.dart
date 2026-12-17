library;

import 'market_data/models.dart';

/// FVG + level-retest strategy (Frances, Dec 2026).
///
/// Rules, from backtesting 14-16 Dec 2026 (raw every-FVG version was 46%
/// at 1:1; the filtered version below was 58%):
///   - only bigger fair value gaps, at least [minWidth] points wide
///   - entry only on confirmation: price retests the zone, then a candle
///     closes back beyond the zone edge
///   - stop loss beyond the far side of the zone
///   - take profit at the next resistance/support, partial booking at TP1
///   - max 2-3 signals a day (enforced by the caller)

const double kFvgMinWidth = 2.0;

enum FvgDirection { bullish, bearish }

class FvgZone {
  final FvgDirection direction;
  final double bottom;
  final double top;

  /// Index of the middle (displacement) candle that formed the gap.
  final int formedAtIndex;
  final DateTime formedAt;

  const FvgZone({
    required this.direction,
    required this.bottom,
    required this.top,
    required this.formedAtIndex,
    required this.formedAt,
  });

  double get width => top - bottom;
  bool get isBullish => direction == FvgDirection.bullish;
}

/// Finds unfilled FVGs of at least [minWidth] in [candles] (oldest first).
/// A bullish FVG: candle[i-1].high < candle[i+1].low.
/// A bearish FVG: candle[i-1].low > candle[i+1].high.
/// A zone is filled once a later candle trades through its far edge.
List<FvgZone> findFvgZones(
  List<Candle> candles, {
  double minWidth = kFvgMinWidth,
}) {
  final zones = <FvgZone>[];
  for (var i = 1; i + 1 < candles.length; i++) {
    final prev = candles[i - 1];
    final next = candles[i + 1];
    if (next.low - prev.high >= minWidth) {
      zones.add(
        FvgZone(
          direction: FvgDirection.bullish,
          bottom: prev.high,
          top: next.low,
          formedAtIndex: i,
          formedAt: candles[i].time,
        ),
      );
    } else if (prev.low - next.high >= minWidth) {
      zones.add(
        FvgZone(
          direction: FvgDirection.bearish,
          bottom: next.high,
          top: prev.low,
          formedAtIndex: i,
          formedAt: candles[i].time,
        ),
      );
    }
  }
  return zones.where((z) => !isFilled(z, candles)).toList();
}

bool isFilled(FvgZone zone, List<Candle> candles) {
  for (var i = zone.formedAtIndex + 2; i < candles.length; i++) {
    if (zone.isBullish && candles[i].low <= zone.bottom) return true;
    if (!zone.isBullish && candles[i].high >= zone.top) return true;
  }
  return false;
}

class FvgSignal {
  final FvgZone zone;
  final double entry;
  final double stopLoss;
  final double takeProfit1;
  final double takeProfit2;
  final DateTime confirmedAt;

  const FvgSignal({
    required this.zone,
    required this.entry,
    required this.stopLoss,
    required this.takeProfit1,
    required this.takeProfit2,
    required this.confirmedAt,
  });

  bool get isBuy => zone.isBullish;
  double get risk => (entry - stopLoss).abs();
}

/// Checks the latest closed candle for a confirmed retest of [zone]:
/// an earlier candle (after formation) touched the zone, and the latest
/// candle closes back beyond the near edge. Returns null if unconfirmed.
///
/// [resistances]/[supports] are sorted levels used for TP1/TP2; when no
/// level is available, TP1 = 1x risk and TP2 = 2x risk.
FvgSignal? checkConfirmation(
  FvgZone zone,
  List<Candle> candles, {
  List<double> resistances = const [],
  List<double> supports = const [],
}) {
  if (candles.length < zone.formedAtIndex + 3) return null;
  final last = candles.last;

  var touched = false;
  for (var i = zone.formedAtIndex + 2; i < candles.length - 1; i++) {
    if (zone.isBullish && candles[i].low <= zone.top) touched = true;
    if (!zone.isBullish && candles[i].high >= zone.bottom) touched = true;
  }
  if (!touched) return null;

  if (zone.isBullish) {
    if (last.close <= zone.top) return null;
    final entry = last.close;
    final sl = zone.bottom - 0.5;
    final risk = entry - sl;
    final above = resistances.where((r) => r > entry).toList()..sort();
    return FvgSignal(
      zone: zone,
      entry: entry,
      stopLoss: sl,
      takeProfit1: above.isNotEmpty ? above.first : entry + risk,
      takeProfit2: above.length > 1 ? above[1] : entry + 2 * risk,
      confirmedAt: last.time,
    );
  } else {
    if (last.close >= zone.bottom) return null;
    final entry = last.close;
    final sl = zone.top + 0.5;
    final risk = sl - entry;
    final below = supports.where((s) => s < entry).toList()
      ..sort((a, b) => b.compareTo(a));
    return FvgSignal(
      zone: zone,
      entry: entry,
      stopLoss: sl,
      takeProfit1: below.isNotEmpty ? below.first : entry - risk,
      takeProfit2: below.length > 1 ? below[1] : entry - 2 * risk,
      confirmedAt: last.time,
    );
  }
}

/// Convenience: all currently confirmed signals in [candles].
List<FvgSignal> confirmedSignals(
  List<Candle> candles, {
  double minWidth = kFvgMinWidth,
  List<double> resistances = const [],
  List<double> supports = const [],
}) {
  return findFvgZones(candles, minWidth: minWidth)
      .map(
        (z) => checkConfirmation(
          z,
          candles,
          resistances: resistances,
          supports: supports,
        ),
      )
      .whereType<FvgSignal>()
      .toList();
}
