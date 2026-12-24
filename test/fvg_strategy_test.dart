import 'package:flutter_test/flutter_test.dart';
import 'package:sona/fvg_strategy.dart';
import 'package:sona/market_data/models.dart';

/// Sona's FVG strategy: 1H direction, 15m level, 1m entry, 1:2 target.
///
/// These tests pin the three things his earlier engine got wrong: the target
/// is built from the stop (never from a nearer level), the gap filter is
/// price-relative (so it is not a gold-only constant), and a signal only
/// exists when all three timeframes agree.

Candle bar(DateTime t, double o, double h, double l, double c) =>
    Candle(time: t, open: o, high: h, low: l, close: c);

DateTime t(int h, int m) => DateTime.utc(2026, 12, 22, h, m);

/// 1H: a swing high at 3,610, then a 1H candle closing above it at 07:00.
/// That close is the change of character that sets the direction up.
List<Candle> oneHourUp() {
  const highs = [
    3600.0, 3601.0, 3610.0, 3602.0, 3601.0, 3603.0, 3604.0, 3605.0, 3612.0,
  ];
  const closes = [
    3599.0, 3600.0, 3609.0, 3601.0, 3600.0, 3603.0, 3604.0, 3611.0, 3611.5,
  ];
  return [
    for (var i = 0; i < highs.length; i++)
      bar(t(i, 0), closes[i] - 1, highs[i], closes[i] - 2, closes[i]),
  ];
}

/// Same 1H series, but the last candle closes below the swing low, so the
/// newest change of character points down.
List<Candle> oneHourDown() {
  final bars = oneHourUp();
  return [
    ...bars.sublist(0, 7),
    bar(t(7, 0), 3603.0, 3604.0, 3589.0, 3590.0),
    bar(t(8, 0), 3590.0, 3592.0, 3588.0, 3591.0),
  ];
}

/// 15m: a bullish gap 3,610 - 3,614 formed at 07:15, after the 1H change of
/// character, and nothing newer and nothing filled.
List<Candle> fifteenUp() {
  const rows = <List<double>>[
    [3602.0, 3605.0, 3600.0, 3602.0], // 06:00
    [3604.0, 3606.0, 3601.0, 3604.0], // 06:15
    [3606.0, 3608.0, 3603.0, 3606.0], // 06:30
    [3607.0, 3609.0, 3604.0, 3607.0], // 06:45
    [3608.0, 3610.0, 3605.0, 3608.0], // 07:00  prev of the gap
    [3610.5, 3614.5, 3610.2, 3614.2], // 07:15  displacement
    [3616.0, 3617.0, 3614.0, 3616.0], // 07:30  next of the gap
    [3616.5, 3618.0, 3614.6, 3617.0], // 07:45
    [3617.0, 3619.0, 3614.8, 3618.0], // 08:00
  ];
  return [
    for (var i = 0; i < rows.length; i++)
      bar(
        t(6, 0).add(Duration(minutes: 15 * i)),
        rows[i][0],
        rows[i][1],
        rows[i][2],
        rows[i][3],
      ),
  ];
}

/// 1m: a 1m change of character up at 08:05, then the first tap into the gap
/// at 08:07.
List<Candle> oneMinuteEntry() {
  const rows = <List<double>>[
    [3615.0, 3616.0, 3614.6, 3615.0], // 08:00
    [3615.5, 3616.4, 3614.8, 3615.5], // 08:01
    [3616.0, 3617.5, 3615.0, 3616.0], // 08:02  swing high 3,617.5
    [3615.4, 3616.5, 3614.9, 3615.4], // 08:03
    [3615.8, 3616.2, 3614.8, 3615.8], // 08:04  swing high now known
    [3616.0, 3618.0, 3615.6, 3617.9], // 08:05  close above it = 1m CHoCH
    [3616.0, 3617.6, 3615.0, 3616.0], // 08:06
    [3616.2, 3616.2, 3613.6, 3615.0], // 08:07  tap into the gap
    [3614.6, 3615.2, 3614.6, 3614.8], // 08:08
  ];
  return [
    for (var i = 0; i < rows.length; i++)
      bar(
        t(8, i),
        rows[i][0],
        rows[i][1],
        rows[i][2],
        rows[i][3],
      ),
  ];
}

void main() {
  group('fair value gaps', () {
    test('a bullish gap is the space between the candles either side', () {
      final zones = findFvgZones(fifteenUp());
      expect(zones, hasLength(1));
      final z = zones.single;
      expect(z.isBullish, isTrue);
      expect(z.bottom, 3610.0);
      expect(z.top, 3614.0);
      expect(z.width, 4.0);
    });

    test('the smallest gap is a share of price, not a gold-only number', () {
      // At gold prices the default is about $1.8 on 3,600, so a $1 gap is
      // too small and a $4 gap counts.
      final tight = <Candle>[
        bar(t(6, 0), 3600.0, 3605.0, 3599.0, 3604.0),
        bar(t(6, 15), 3604.0, 3607.0, 3604.0, 3606.0),
        bar(t(6, 30), 3606.0, 3608.0, 3606.0, 3607.0),
      ];
      expect(findFvgZones(tight), isEmpty, reason: '\$1 gap is too small');
      expect(findFvgZones(tight, minWidth: 0.5), hasLength(1));
      expect(minGapWidth(fifteenUp()), closeTo(1.809, 1e-9));
    });

    test('a gap price already traded through is not a setup', () {
      final filled = [
        ...fifteenUp(),
        bar(t(8, 0), 3614.0, 3615.0, 3609.0, 3610.0),
      ];
      expect(findFvgZones(filled), isEmpty);
      expect(findFvgZones(filled, dropFilled: false), hasLength(1));
    });
  });

  group('change of character', () {
    test('a 1H close above the last swing high turns the bias up', () {
      final ch = lastChoch(oneHourUp());
      expect(ch, isNotNull);
      expect(ch!.bullish, isTrue);
      expect(ch.at, t(7, 0));
    });

    test('a close below the last swing low turns the bias down', () {
      final ch = lastChoch(oneHourDown());
      expect(ch, isNotNull);
      expect(ch!.bullish, isFalse);
    });

    test('a wick through a swing is not a change of character', () {
      final bars = oneHourUp().sublist(0, 7);
      bars.add(bar(t(7, 0), 3603.0, 3612.0, 3602.0, 3605.0));
      expect(lastChoch(bars), isNull);
    });
  });

  group('stop and target', () {
    test('the target is 1:2 from the actual stop distance', () {
      final zone = findFvgZones(fifteenUp()).single;
      final s = signalForZone(zone, t(8, 7));
      expect(s.entry, 3614.0, reason: 'entry is the edge price taps first');
      expect(s.stopLoss, lessThan(zone.bottom), reason: 'stop is beyond the gap');
      expect(s.stopLoss, closeTo(3609.6, 1e-9));
      expect(s.risk, closeTo(4.4, 1e-9));
      expect(s.takeProfit, closeTo(3622.8, 1e-9));
      expect(s.rewardMultiple, closeTo(2.0, 1e-9));
    });

    test('a sell is the mirror and still 1:2', () {
      final z = FvgZone(
        direction: FvgDirection.bearish,
        bottom: 3600.0,
        top: 3604.0,
        formedAtIndex: 3,
        formedAt: t(7, 0),
      );
      final s = signalForZone(z, t(8, 7));
      expect(s.isBuy, isFalse);
      expect(s.entry, 3600.0);
      expect(s.stopLoss, closeTo(3604.4, 1e-9));
      expect(s.takeProfit, closeTo(3591.2, 1e-9));
      expect(s.rewardMultiple, closeTo(2.0, 1e-9));
      // The target is always twice the risk, so it can never sit nearer
      // than the stop, whatever the gap size.
      expect(s.reward, closeTo(2 * s.risk, 1e-9));
    });
  });

  group('the three timeframes must agree', () {
    test('all three agree: a signal appears at the tap', () {
      final search = findFvgSetup(
        oneHour: oneHourUp(),
        fifteen: fifteenUp(),
        oneMinute: oneMinuteEntry(),
        nowMs: t(8, 12).millisecondsSinceEpoch,
      );
      expect(search.found, isTrue, reason: '${search.reason}');
      final s = search.signal!;
      expect(s.isBuy, isTrue);
      expect(s.tappedAt, t(8, 7));
      expect(s.entry, 3614.0);
      expect(s.rewardMultiple, closeTo(2.0, 1e-9));
    });

    test('no 1H change of character, no signal', () {
      final search = findFvgSetup(
        oneHour: oneHourDown(),
        fifteen: fifteenUp(),
        oneMinute: oneMinuteEntry(),
        nowMs: t(8, 12).millisecondsSinceEpoch,
      );
      expect(search.found, isFalse);
      expect(search.reason, FvgNoSignalReason.noGap);
    });

    test('no 1m change of character, no signal', () {
      final flat = oneMinuteEntry()
          .map((c) => bar(c.time, c.open, c.high, c.low, 3615.0))
          .toList();
      final search = findFvgSetup(
        oneHour: oneHourUp(),
        fifteen: fifteenUp(),
        oneMinute: flat,
        nowMs: t(8, 12).millisecondsSinceEpoch,
      );
      expect(search.found, isFalse);
      expect(search.reason, FvgNoSignalReason.noEntryChoch);
    });

    test('no tap yet, no signal', () {
      // Price stays above the gap: the entry never comes.
      final bars = oneMinuteEntry()
          .map((c) => c.time == t(8, 7)
              ? bar(c.time, c.open, c.high, 3615.0, 3616.0)
              : c)
          .toList();
      final search = findFvgSetup(
        oneHour: oneHourUp(),
        fifteen: fifteenUp(),
        oneMinute: bars,
        nowMs: t(8, 12).millisecondsSinceEpoch,
      );
      expect(search.found, isFalse);
      expect(search.reason, FvgNoSignalReason.noTap);
    });

    test('a tap older than half an hour is not a live signal', () {
      final search = findFvgSetup(
        oneHour: oneHourUp(),
        fifteen: fifteenUp(),
        oneMinute: oneMinuteEntry(),
        nowMs: t(8, 40).millisecondsSinceEpoch,
      );
      expect(search.found, isFalse);
      expect(search.reason, FvgNoSignalReason.staleTap);
    });

    test('one gap gives one signal: a second touch is not a new one', () {
      final bars = [
        ...oneMinuteEntry(),
        bar(t(8, 30), 3616.0, 3616.5, 3613.0, 3614.0),
      ];
      final search = findFvgSetup(
        oneHour: oneHourUp(),
        fifteen: fifteenUp(),
        oneMinute: bars,
        nowMs: t(8, 33).millisecondsSinceEpoch,
      );
      // The later touch does not make a second signal: the one on the chart
      // is still the first tap.
      expect(search.found, isTrue);
      expect(search.signal!.tappedAt, t(8, 7));
      // And once the first tap is older than the window, nothing is live.
      final late = findFvgSetup(
        oneHour: oneHourUp(),
        fifteen: fifteenUp(),
        oneMinute: bars,
        nowMs: t(8, 45).millisecondsSinceEpoch,
      );
      expect(late.found, isFalse);
    });
  });

  group('correct and failed', () {
    FvgSignal signal() =>
        signalForZone(findFvgZones(fifteenUp()).single, t(8, 7));

    test('correct when the target is reached first', () {
      final after = [
        bar(t(8, 8), 3614.2, 3616.0, 3613.9, 3615.5),
        bar(t(8, 20), 3615.5, 3623.0, 3615.0, 3622.5),
      ];
      expect(evaluateFvgSignal(signal(), after), FvgOutcome.correct);
    });

    test('failed when the stop is reached first', () {
      final after = [
        bar(t(8, 8), 3614.2, 3614.5, 3609.4, 3609.8),
      ];
      expect(evaluateFvgSignal(signal(), after), FvgOutcome.failed);
    });

    test('unclear when one candle reaches both', () {
      final after = [
        bar(t(8, 8), 3614.2, 3624.0, 3609.0, 3615.0),
      ];
      expect(evaluateFvgSignal(signal(), after), FvgOutcome.unclear);
    });

    test('expired when neither is reached in four hours', () {
      final after = [
        bar(t(8, 8), 3614.2, 3616.0, 3613.9, 3615.0),
        bar(t(12, 30), 3615.0, 3616.5, 3613.0, 3614.0),
      ];
      expect(evaluateFvgSignal(signal(), after), FvgOutcome.expired);
    });

    test('the entry bar can only prove the stop, not the target', () {
      final s = signal();
      final entryBarStop =
          bar(t(8, 7), 3616.2, 3616.2, 3609.2, 3610.0);
      expect(evaluateFvgSignal(s, [entryBarStop]), FvgOutcome.failed);
      final entryBarTarget =
          bar(t(8, 7), 3616.2, 3623.5, 3613.6, 3622.0);
      expect(evaluateFvgSignal(s, [entryBarTarget]), FvgOutcome.unclear);
    });

    test('a decided signal never changes', () {
      final after = [
        bar(t(8, 8), 3614.2, 3623.0, 3613.9, 3622.0),
      ];
      expect(
        evaluateFvgSignal(signal(), after, current: FvgOutcome.failed),
        FvgOutcome.failed,
      );
    });

    test('a live tick decides the same way', () {
      final s = signal();
      expect(evaluateFvgTick(s, t(8, 9).millisecondsSinceEpoch, 3622.9),
          FvgOutcome.correct);
      expect(evaluateFvgTick(s, t(8, 9).millisecondsSinceEpoch, 3609.5),
          FvgOutcome.failed);
      expect(evaluateFvgTick(s, t(8, 9).millisecondsSinceEpoch, 3615.0),
          FvgOutcome.live);
      expect(evaluateFvgTick(s, t(13, 0).millisecondsSinceEpoch, 3615.0),
          FvgOutcome.expired);
    });
  });
}
