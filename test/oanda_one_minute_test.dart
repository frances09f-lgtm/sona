import 'package:flutter_test/flutter_test.dart';
import 'package:sona/chart/oanda_chart.dart';
import 'package:sona/main.dart';

// His ask on v1.2.60 (23 Dec 2026): "Add 1 minute candles to the chart,
// alongside the existing timeframes, keeping the same behaviour as the others."
void main() {
  test('one minute sits in the TradingView timeframe row', () {
    final codes = oandaIntervals.map((e) => e.$1).toList();
    expect(codes, contains('1'));
    final one = oandaIntervals.firstWhere((e) => e.$1 == '1');
    expect(one.$2, '1m');
    expect(one.$3, '1 min');
    // Same shape and ordering rule as the others: one-minute first, then the
    // existing 5m/15m/1H/4H/1D row, nothing removed.
    expect(codes, ['1', '5', '15', '60', '240', 'D']);
    expect(
      oandaIntervals.where((e) => e.$1 == '1').length,
      1,
      reason: 'one minute must appear exactly once',
    );
  });

  test('the widget is told interval 1 when one minute is picked', () {
    final html = OandaChart.html(interval: '1');
    expect(html, contains('"interval": "1"'));
    // Same widget, same chrome as every other timeframe.
    expect(html, contains('OANDA:XAUUSD'));
    expect(html, contains('"hide_top_toolbar": true'));
    expect(html, contains('"studies": []'));
  });
}
