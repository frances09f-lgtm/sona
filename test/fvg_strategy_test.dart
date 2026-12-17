import 'package:flutter_test/flutter_test.dart';
import 'package:sona/fvg_strategy.dart';
import 'package:sona/market_data/models.dart';

Candle c(int min, double o, double h, double l, double close) => Candle(
      time: DateTime(2026, 12, 17, 10, min),
      open: o,
      high: h,
      low: l,
      close: close,
    );

void main() {
  group('findFvgZones', () {
    test('finds a bullish FVG at least 2 wide', () {
      final candles = [
        c(0, 100, 101, 99, 100.5),
        c(5, 100.5, 105, 100.5, 104.5),
        c(10, 104.5, 106, 103.5, 105.5), // low 103.5, prev high 101 => gap 2.5
      ];
      final zones = findFvgZones(candles);
      expect(zones, hasLength(1));
      expect(zones.first.isBullish, isTrue);
      expect(zones.first.bottom, 101);
      expect(zones.first.top, 103.5);
    });

    test('ignores small gaps under 2 wide', () {
      final candles = [
        c(0, 100, 101, 99, 100.5),
        c(5, 100.5, 103, 100.5, 102.5),
        c(10, 102.5, 104, 102, 103.5), // gap 1.0
      ];
      expect(findFvgZones(candles), isEmpty);
    });

    test('filled zones are dropped', () {
      final candles = [
        c(0, 100, 101, 99, 100.5),
        c(5, 100.5, 105, 100.5, 104.5),
        c(10, 104.5, 106, 103.5, 105.5),
        c(15, 105.5, 105.5, 100.5, 101), // trades through bottom 101
      ];
      expect(findFvgZones(candles), isEmpty);
    });
  });

  group('checkConfirmation', () {
    final base = [
      c(0, 100, 101, 99, 100.5),
      c(5, 100.5, 105, 100.5, 104.5),
      c(10, 104.5, 106, 103.5, 105.5),
      c(15, 105.5, 106, 103.0, 104), // retest touch into zone
    ];

    test('confirmed when a candle closes back above zone top', () {
      final candles = [...base, c(20, 104, 105, 103.8, 104.8)];
      final signals = confirmedSignals(candles, resistances: [108, 112]);
      expect(signals, hasLength(1));
      final s = signals.first;
      expect(s.isBuy, isTrue);
      expect(s.entry, 104.8);
      expect(s.stopLoss, 100.5);
      expect(s.takeProfit1, 108);
      expect(s.takeProfit2, 112);
    });

    test('not confirmed while close is inside the zone', () {
      final candles = [...base, c(20, 104, 104.2, 102.5, 103.0)];
      expect(confirmedSignals(candles), isEmpty);
    });

    test('not confirmed without a retest touch', () {
      final candles = [
        c(0, 100, 101, 99, 100.5),
        c(5, 100.5, 105, 100.5, 104.5),
        c(10, 104.5, 106, 103.5, 105.5),
        c(15, 105.5, 107, 105, 106.5),
        c(20, 106.5, 108, 106, 107.5),
      ];
      expect(confirmedSignals(candles), isEmpty);
    });
  });
}
