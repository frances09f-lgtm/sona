import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/chart/candle_chart.dart';
import 'package:sona/chart/chart_tools.dart';
import 'package:sona/market_data/models.dart';

import 'candle_chart_test.dart' show loadFonts;
import 'chart_upgrade_test.dart' show painter;

List<Candle> closedBars(DateTime t0, {int n = 40}) => List.generate(
      n,
      (i) => Candle(
        time: t0.subtract(Duration(minutes: 5 * (n - i))),
        open: 4100.0,
        high: 4101.0,
        low: 4099.0,
        close: 4100.5,
        volume: 1,
      ),
    );

Future<CandleChartPanelState> pumpChart(
  WidgetTester t, {
  required List<Candle> bars,
  required double price,
  List<(int, double)> ticks = const [],
  bool quoteMatchesCandles = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  await loadFonts();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CandleChartPanel(
          rangeMode: true,
          loader: (_) async => bars,
          livePrice: price,
          marketSnapshot: () => ChartMarketSnapshot(
            price: price,
            fresh: true,
            liveTicks: ticks,
            quoteMatchesCandles: quoteMatchesCandles,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return t.state<CandleChartPanelState>(find.byType(CandleChartPanel));
}

void main() {
  testWidgets('no ticks: nothing is invented after the provider bars',
      (t) async {
    final t0 = DateTime.now();
    final bars = closedBars(t0);
    final st = await pumpChart(t, bars: bars, price: 4100.5);
    // ignore: invalid_use_of_protected_member
    st.setState(() => st.interval = tradeRanges[0]);
    await t.pumpAndSettle();
    final cs = painter(t).candles;
    expect(cs.length, bars.length,
        reason: 'a bar was synthesized without any real tick');
    expect(cs.last.time, bars.last.time);
    expect(cs.last.close, bars.last.close);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a proxy candle feed is never mixed with the spot quote',
      (t) async {
    final t0 = DateTime.now();
    final bars = closedBars(t0);
    final st = await pumpChart(
      t,
      bars: bars,
      price: 4130.0, // spot, ~$30 above the token bars
      ticks: [
        for (var s = 120; s >= 1; s -= 5)
          (t0.subtract(Duration(seconds: s)).millisecondsSinceEpoch, 4130.0),
      ],
      quoteMatchesCandles: false,
    );
    // ignore: invalid_use_of_protected_member
    st.setState(() => st.interval = tradeRanges[0]);
    await t.pumpAndSettle();
    final cs = painter(t).candles;
    expect(cs.length, bars.length,
        reason: 'proxy bars must not be extended with spot data');
    expect(cs.last.high, bars.last.high);
    expect(cs.last.close, bars.last.close);
    await t.pumpWidget(const SizedBox());
  });
}
