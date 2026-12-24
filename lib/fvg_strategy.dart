library;

import 'market_data/models.dart';

/// Sona's own FVG strategy, the way he trades it.
///
/// His rules (stated 1 Dec 2026 and again 24 Dec 2026): 1H for direction,
/// 15m for the level, 1m for the entry. Wait for a change of character,
/// then the fair value gap forms, then enter when price taps the gap.
/// Risk to reward 1:2.
///
/// What each timeframe does here, in plain words:
///
///   * **1H - direction.** The newest change of character on the 1H chart
///     (a 1H candle *closing* beyond the last opposite swing) sets the side.
///     No change of character, no signal. Up is up: only gaps in the same
///     direction are used.
///   * **15m - the level.** The newest unfilled 15m fair value gap in that
///     direction that formed *after* the 1H change of character. The gap is
///     the zone: the entry level comes from it.
///   * **1m - the entry.** A 1m change of character in the same direction,
///     then the first 1m candle that trades into the 15m gap. That tap is
///     the entry, and the entry price is the gap edge price touched first.
///   * **Stop and target.** The stop sits just beyond the far edge of the
///     gap, so it is invalidated only if the gap fails. The target is
///     exactly [kFvgRewardMultiple] times the distance from the entry to
///     that stop - 1:2 from the signal's own stop, never from a level that
///     happens to sit nearby.
///
/// Nothing is invented: if any of the three conditions is missing there is
/// no signal, and the app never states a win rate it has not counted.

/// Smallest gap worth trading, as a fraction of price (0.05%: about $2 on
/// gold near $4,000). Price-relative on purpose - a fixed number of points
/// only made sense for gold, which is what broke his earlier version on
/// anything else.
const double kFvgMinWidthPct = 0.0005;

/// The stop sits this fraction of the gap width beyond the far edge.
const double kFvgStopBufferPct = 0.10;

/// Target distance as a multiple of the stop distance. His 1:2.
const double kFvgRewardMultiple = 2.0;

/// A signal neither hits target nor stop within this long is expired and
/// not counted either way.
const Duration kFvgExpiry = Duration(hours: 4);

/// How old a tap may be and still become a signal. Bounds how far back a
/// refresh may reach, so the app never back-fills old setups into today's
/// count.
const Duration kFvgMaxTapAge = Duration(minutes: 30);

enum FvgDirection { bullish, bearish }

/// A three-candle fair value gap.
///
/// Bullish: candle[i-1].high < candle[i+1].low, so the gap is
/// [candle[i-1].high, candle[i+1].low] and the middle candle displaced up.
/// Bearish is the mirror.
class FvgZone {
  final FvgDirection direction;
  final double bottom;
  final double top;

  /// Index of the middle (displacement) candle in its own series.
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

  /// The edge price reaches first when it comes back to the gap.
  double get nearEdge => isBullish ? top : bottom;

  /// The edge the stop sits beyond.
  double get farEdge => isBullish ? bottom : top;
}

/// A change of character: the candle whose close broke the last opposite
/// swing. [atIndex] is that candle's index in its own series.
class Choch {
  final bool bullish;
  final int atIndex;
  final DateTime at;
  final double brokenSwing;

  const Choch({
    required this.bullish,
    required this.atIndex,
    required this.at,
    required this.brokenSwing,
  });
}

bool isSwingHigh(List<Candle> c, int i, int wing) {
  if (i - wing < 0 || i + wing >= c.length) return false;
  for (var k = 1; k <= wing; k++) {
    if (c[i - k].high >= c[i].high) return false;
    if (c[i + k].high >= c[i].high) return false;
  }
  return true;
}

bool isSwingLow(List<Candle> c, int i, int wing) {
  if (i - wing < 0 || i + wing >= c.length) return false;
  for (var k = 1; k <= wing; k++) {
    if (c[i - k].low <= c[i].low) return false;
    if (c[i + k].low <= c[i].low) return false;
  }
  return true;
}

/// The newest change of character in [candles] (oldest first).
///
/// A swing only becomes knowable [wing] bars after it prints, and the break
/// must be a *close* beyond it - a wick through a level is not a change of
/// character. Each broken swing is consumed, so one swing cannot be broken
/// twice.
Choch? lastChoch(List<Candle> candles, {int wing = 2}) {
  if (candles.length < wing * 2 + 3) return null;
  Choch? last;
  double? swingHigh;
  double? swingLow;
  for (var i = wing; i < candles.length; i++) {
    final p = i - wing;
    if (p - wing >= 0) {
      if (isSwingHigh(candles, p, wing)) swingHigh = candles[p].high;
      if (isSwingLow(candles, p, wing)) swingLow = candles[p].low;
    }
    final close = candles[i].close;
    if (swingHigh != null && close > swingHigh) {
      last = Choch(
        bullish: true,
        atIndex: i,
        at: candles[i].time,
        brokenSwing: swingHigh,
      );
      swingHigh = null;
    } else if (swingLow != null && close < swingLow) {
      last = Choch(
        bullish: false,
        atIndex: i,
        at: candles[i].time,
        brokenSwing: swingLow,
      );
      swingLow = null;
    }
  }
  return last;
}

/// Minimum gap width in price units for [candles]: [minWidthPct] of the
/// last close, unless an absolute [minWidth] is given.
double minGapWidth(
  List<Candle> candles, {
  double? minWidth,
  double minWidthPct = kFvgMinWidthPct,
}) {
  if (minWidth != null) return minWidth;
  if (candles.isEmpty) return 0;
  return candles.last.close * minWidthPct;
}

/// Every fair value gap in [candles] (oldest first) at least as wide as
/// [minWidth] (or [minWidthPct] of price).
///
/// With [dropFilled] the zones price has already traded through are left
/// out. The engine's setup search passes `false`, because a gap that filled
/// *after* its tap is a signal that stopped out - it must still be recorded,
/// not silently forgotten.
List<FvgZone> findFvgZones(
  List<Candle> candles, {
  double? minWidth,
  double minWidthPct = kFvgMinWidthPct,
  bool dropFilled = true,
}) {
  final width = minGapWidth(candles, minWidth: minWidth, minWidthPct: minWidthPct);
  final zones = <FvgZone>[];
  for (var i = 1; i + 1 < candles.length; i++) {
    final prev = candles[i - 1];
    final next = candles[i + 1];
    if (next.low - prev.high >= width) {
      zones.add(FvgZone(
        direction: FvgDirection.bullish,
        bottom: prev.high,
        top: next.low,
        formedAtIndex: i,
        formedAt: candles[i].time,
      ));
    } else if (prev.low - next.high >= width) {
      zones.add(FvgZone(
        direction: FvgDirection.bearish,
        bottom: next.high,
        top: prev.low,
        formedAtIndex: i,
        formedAt: candles[i].time,
      ));
    }
  }
  if (!dropFilled) return zones;
  return zones.where((z) => !isFilled(z, candles)).toList();
}

/// True once a later candle has traded through the far edge of [zone].
bool isFilled(FvgZone zone, List<Candle> candles) {
  for (var i = zone.formedAtIndex + 2; i < candles.length; i++) {
    if (zone.isBullish && candles[i].low <= zone.bottom) return true;
    if (!zone.isBullish && candles[i].high >= zone.top) return true;
  }
  return false;
}

/// One tradeable signal: the gap, the entry at the tapped edge, the stop
/// beyond the far edge, and the 1:2 target measured from that stop.
class FvgSignal {
  final FvgZone zone;
  final bool isBuy;
  final double entry;
  final double stopLoss;
  final double takeProfit;
  final DateTime tappedAt;

  const FvgSignal({
    required this.zone,
    required this.isBuy,
    required this.entry,
    required this.stopLoss,
    required this.takeProfit,
    required this.tappedAt,
  });

  double get risk => (entry - stopLoss).abs();
  double get reward => (takeProfit - entry).abs();

  /// Always [kFvgRewardMultiple]: the target is built from the stop, so a
  /// nearer level can never squeeze the target inside the risk.
  double get rewardMultiple => risk == 0 ? 0 : reward / risk;

  int get tappedAtMs => tappedAt.millisecondsSinceEpoch;
}

/// Builds the trade for [zone] entered at the tapped edge. The stop goes
/// [kFvgStopBufferPct] of the gap beyond the far edge; the target is exactly
/// [kFvgRewardMultiple] times that distance.
FvgSignal signalForZone(FvgZone zone, DateTime tappedAt) {
  final buffer = zone.width * kFvgStopBufferPct;
  final entry = zone.nearEdge;
  final stop = zone.isBullish ? zone.farEdge - buffer : zone.farEdge + buffer;
  final risk = (entry - stop).abs();
  final target =
      zone.isBullish ? entry + risk * kFvgRewardMultiple : entry - risk * kFvgRewardMultiple;
  return FvgSignal(
    zone: zone,
    isBuy: zone.isBullish,
    entry: entry,
    stopLoss: stop,
    takeProfit: target,
    tappedAt: tappedAt,
  );
}

/// Why a setup search came back empty. Reported in diagnostics so a quiet
/// chart can be explained instead of guessed at.
enum FvgNoSignalReason {
  notEnoughData,
  noDirection,
  noGap,
  noEntryChoch,
  noTap,
  staleTap,
}

/// The result of one setup search: a signal, or the first condition that
/// was missing.
class FvgSearch {
  final FvgSignal? signal;
  final FvgNoSignalReason? reason;
  final bool? bias;

  const FvgSearch.signal(this.signal, this.bias) : reason = null;
  const FvgSearch.none(this.reason, [this.bias]) : signal = null;

  bool get found => signal != null;
}

/// Searches the three timeframes for a signal that is valid right now.
///
/// The order is his: direction first, then the level, then the entry. The
/// first missing condition ends the search, so a signal can only exist when
/// all three agree.
FvgSearch findFvgSetup({
  required List<Candle> oneHour,
  required List<Candle> fifteen,
  required List<Candle> oneMinute,
  int? nowMs,
  double minWidthPct = kFvgMinWidthPct,
  int wing = 2,
  Duration maxTapAge = kFvgMaxTapAge,
}) {
  if (oneHour.length < wing * 2 + 5 ||
      fifteen.length < wing * 2 + 5 ||
      oneMinute.length < wing * 2 + 5) {
    return const FvgSearch.none(FvgNoSignalReason.notEnoughData);
  }
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;

  // 1. 1H direction.
  final choch1h = lastChoch(oneHour, wing: wing);
  if (choch1h == null) {
    return const FvgSearch.none(FvgNoSignalReason.noDirection);
  }
  final bullish = choch1h.bullish;
  final biasAt = choch1h.at.millisecondsSinceEpoch;

  // 2. 15m level: the newest gap in the bias direction that formed after
  // the 1H change of character.
  final gaps = findFvgZones(fifteen, minWidthPct: minWidthPct, dropFilled: false)
      .where((z) => z.isBullish == bullish)
      .where((z) => z.formedAt.millisecondsSinceEpoch > biasAt)
      .toList()
    ..sort((a, b) => b.formedAtIndex.compareTo(a.formedAtIndex));
  if (gaps.isEmpty) return FvgSearch.none(FvgNoSignalReason.noGap, bullish);

  // 3. 1m entry: the first tap back into the gap, with a 1m change of
  // character in the same direction already in place.
  var sawTap = false;
  for (final zone in gaps) {
    // One gap, one signal: the entry is the FIRST time price comes back to
    // the gap. Later touches are not a second signal.
    final tapIndex = _firstTapIndex(zone, oneMinute);
    if (tapIndex == null) continue;
    sawTap = true;
    final tap = oneMinute[tapIndex];
    final tappedAt = tap.time.millisecondsSinceEpoch;
    if (tappedAt > now) continue;
    if (now - tappedAt > maxTapAge.inMilliseconds) {
      return FvgSearch.none(FvgNoSignalReason.staleTap, bullish);
    }
    // His sequence: the 1m change of character comes before the tap. It is
    // judged on the bars up to the tap, so a later change of character does
    // not erase a setup that was already taken - and the five-minute pass
    // cadence cannot lose a signal that happened to turn again.
    final choch = lastChoch(oneMinute.sublist(0, tapIndex), wing: wing);
    if (choch == null || choch.bullish != bullish) continue;
    return FvgSearch.signal(signalForZone(zone, tap.time), bullish);
  }
  return FvgSearch.none(
    sawTap ? FvgNoSignalReason.noEntryChoch : FvgNoSignalReason.noTap,
    bullish,
  );
}

/// Index of the first candle that comes back into the gap, or null.
///
/// The entry is a pullback: price has to arrive from the far side of the
/// near edge (for a bullish gap, from above the top). A candle already
/// sitting inside the gap is not an entry, and a later touch of a gap that
/// was already tapped is not a new signal.
int? _firstTapIndex(FvgZone zone, List<Candle> candles) {
  final knownAt = zone.formedAt.millisecondsSinceEpoch + _fifteenMinutesMs;
  for (var i = 1; i < candles.length; i++) {
    final c = candles[i];
    final ms = c.time.millisecondsSinceEpoch;
    if (ms < knownAt) continue;
    final prev = candles[i - 1];
    if (zone.isBullish) {
      // Coming down from above the gap into it.
      if (prev.low <= zone.top) continue;
      if (c.low <= zone.top) return i;
    } else {
      // Coming up from below the gap into it.
      if (prev.high >= zone.bottom) continue;
      if (c.high >= zone.bottom) return i;
    }
  }
  return null;
}

const int _fifteenMinutesMs = 15 * 60 * 1000;


enum FvgOutcome { live, correct, failed, unclear, expired }

/// Scores [signal] against the 1m candles that came after the tap.
///
/// Rule, stated up front and shown in the app:
///   * CORRECT when price reaches the 1:2 target first.
///   * FAILED when price reaches the stop first.
///   * UNCLEAR (not counted) when one candle spans both, because which came
///     first cannot be proven from OHLC.
///   * EXPIRED (not counted) when neither is reached within [kFvgExpiry].
/// A decided signal never changes afterwards.
///
/// The entry bar gets one special case, because the entry happens inside it:
/// price arrived from the far side of the entry edge, so a stop reached in
/// that bar must have come after the entry and counts as FAILED, while a
/// target reached in that bar may have been hit before the entry and is
/// UNCLEAR.
FvgOutcome evaluateFvgSignal(
  FvgSignal signal,
  List<Candle> oneMinute, {
  FvgOutcome current = FvgOutcome.live,
  int? evaluatedUpToMs,
}) {
  if (current != FvgOutcome.live) return current;
  final tapMs = signal.tappedAtMs;
  final expiryMs = tapMs + kFvgExpiry.inMilliseconds;
  for (final c in oneMinute) {
    final ms = c.time.millisecondsSinceEpoch;
    if (ms < tapMs) continue;
    if (evaluatedUpToMs != null && ms <= evaluatedUpToMs) continue;
    if (ms > expiryMs) return FvgOutcome.expired;
    final hitTarget =
        signal.isBuy ? c.high >= signal.takeProfit : c.low <= signal.takeProfit;
    final hitStop =
        signal.isBuy ? c.low <= signal.stopLoss : c.high >= signal.stopLoss;
    if (hitTarget && hitStop) return FvgOutcome.unclear;
    if (ms == tapMs) {
      if (hitStop) return FvgOutcome.failed;
      if (hitTarget) return FvgOutcome.unclear;
      continue;
    }
    if (hitTarget) return FvgOutcome.correct;
    if (hitStop) return FvgOutcome.failed;
  }
  return FvgOutcome.live;
}

/// Scores [signal] against a live tick. Same rule as
/// [evaluateFvgSignal], one price at a time.
FvgOutcome evaluateFvgTick(
  FvgSignal signal,
  int tsMs,
  double price, {
  FvgOutcome current = FvgOutcome.live,
}) {
  if (current != FvgOutcome.live) return current;
  final expiryMs = signal.tappedAtMs + kFvgExpiry.inMilliseconds;
  if (tsMs > expiryMs) return FvgOutcome.expired;
  final hitTarget =
      signal.isBuy ? price >= signal.takeProfit : price <= signal.takeProfit;
  final hitStop =
      signal.isBuy ? price <= signal.stopLoss : price >= signal.stopLoss;
  if (hitTarget && hitStop) return FvgOutcome.unclear;
  if (hitTarget) return FvgOutcome.correct;
  if (hitStop) return FvgOutcome.failed;
  return FvgOutcome.live;
}
