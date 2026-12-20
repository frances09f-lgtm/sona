import 'package:flutter_test/flutter_test.dart';
import 'package:sona/market_data/gold_session.dart';
import 'package:sona/market_data/models.dart';

void main() {
  test('gold session hours in UTC match TradingView OANDA', () {
    // Sunday 21:59 UTC: still shut; 22:00 UTC: open (Monday 03:30 IST).
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 22, 21, 59)), isFalse);
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 22, 22, 0)), isTrue);
    // Monday-Thursday: open except the 21:00-22:00 UTC daily break.
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 24, 12, 0)), isTrue);
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 24, 21, 30)), isFalse);
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 24, 22, 5)), isTrue);
    // Friday closes at 21:00 UTC (Saturday 02:30 IST).
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 27, 20, 59)), isTrue);
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 27, 21, 0)), isFalse);
    // Saturday: shut all day.
    expect(isGoldSessionOpen(DateTime.utc(2026, 11, 28, 10, 0)), isFalse);
  });

  test('clip drops weekend and break bars, keeps the rest untouched',
      () {
    Candle bar(int day, int hour, double close) => Candle(
          time: DateTime.utc(2026, 11, day, hour),
          open: close,
          high: close,
          low: close,
          close: close,
        );
    final bars = [
      bar(27, 20, 1), // Friday, open
      bar(27, 21, 2), // Friday close hour: dropped
      bar(28, 10, 3), // Saturday: dropped
      bar(29, 10, 4), // Sunday before 22:00 UTC: dropped
      bar(29, 22, 5), // Sunday open: kept
      bar(30, 12, 6), // Monday: kept
    ];
    final kept = clipToGoldSession(bars, (Candle c) => c.time);
    expect(kept.map((c) => c.close), [1, 5, 6]);
  });
}
