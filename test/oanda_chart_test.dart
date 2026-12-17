import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/chart/oanda_chart.dart';
import 'package:sona/main.dart';

import 'screens_test.dart' show loadFonts, testCandles;

void main() {
  test('OANDA widget HTML is official TradingView OANDA:XAUUSD', () {
    final html = OandaChart.html();
    expect(html, contains('OANDA:XAUUSD'));
    expect(html, contains('embed-widget-advanced-chart.js'));
    expect(html, contains('"interval": "5"'));
    expect(html, contains('Asia/Kolkata'));
    expect(html, contains('"theme": "dark"'));
    expect(html, contains('by TradingView')); // attribution kept
  });

  testWidgets('Trade tab defaults to OANDA, toggle switches to Sona chart', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({OandaChart.prefsKey: 'oanda'});
    await loadFonts();
    final app = AppState();
    app.prefs = await SharedPreferences.getInstance();
    app.demoMode = true;
    app.unlocked = true;
    app.balance = 10000;
    app.price = 3686.13;
    app.bid = 3686.00;
    app.ask = 3686.26;
    app.priceAt = DateTime.now().millisecondsSinceEpoch;
    app.priceOk = true;

    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: TradeTab(app: app, candleLoaderOverride: testCandles),
        ),
      ),
    );
    await t.pump();

    // Default: OANDA mode, toggle visible, SELL/BUY still present.
    expect(find.byKey(const ValueKey('oanda-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('chart-mode-oanda')), findsOneWidget);
    expect(find.byKey(const ValueKey('chart-mode-sona')), findsOneWidget);
    expect(find.text('SELL'), findsWidgets);
    expect(find.text('BUY'), findsWidgets);

    // Switch to Sona chart: native panel appears, choice persists.
    await t.tap(find.byKey(const ValueKey('chart-mode-sona')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('oanda-chart')), findsNothing);
    expect(app.prefs!.getString(OandaChart.prefsKey), 'sona');

    // Back to OANDA persists too.
    await t.tap(find.byKey(const ValueKey('chart-mode-oanda')));
    await t.pump();
    expect(find.byKey(const ValueKey('oanda-chart')), findsOneWidget);
    expect(app.prefs!.getString(OandaChart.prefsKey), 'oanda');
  });
}
