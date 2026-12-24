import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/chart/candle_chart.dart';
import 'package:sona/main.dart';
import 'package:sona/orion.dart';

import 'screens_test.dart' show loadFonts;

// His ask, 24 Dec 2026: Settings restyled to the app's look with every row,
// label, sub-description and behaviour unchanged. This holds the screen to
// that: all eight rows are there with their exact words, and the ask-line
// switch still writes its pref.
void main() {
  setUpAll(() async {
    await loadFonts();
  });

  AppState settingsState() {
    final app = AppState();
    app.unlocked = true;
    app.starting = 10000;
    app.balance = 12345.67;
    app.price = 4187.65;
    app.bid = 4187.35;
    app.ask = 4188.05;
    app.priceAt = DateTime.now().millisecondsSinceEpoch;
    app.priceOk = true;
    return app;
  }

  Future<void> pumpSettings(WidgetTester t) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    t.view.physicalSize = const Size(412 * 2, 900 * 2);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: SonaSettingsScreen(app: settingsState()),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  const titles = <String>[
    'Candle interval',
    'History range',
    'Strategies',
    'Stop loss & take profit',
    'Show ask line',
    'Check for updates',
    'API settings',
    'Learn paper trading',
  ];

  const subtitles = <String>[
    'Custom price-action strategies: chart levels and backtests',
    'Red dashed line at the buy (ask) price; the yellow bid line always shows',
    'Download and install the latest Sona release',
    'Twelve Data candles and Groq AI keys',
    'Oz, spread, TP/SL and estimated margin',
  ];

  testWidgets('every row and every label is still there', (t) async {
    await pumpSettings(t);
    for (final title in titles) {
      expect(find.text(title), findsOneWidget, reason: 'missing row: $title');
    }
    for (final sub in subtitles) {
      expect(find.text(sub), findsOneWidget, reason: 'missing sub: $sub');
    }
    // The two rows whose sub-description carries the current value.
    expect(find.textContaining('Chart shows candle intervals - now: '), findsOneWidget);
    expect(find.textContaining('Chart shows history ranges - now: '), findsOneWidget);
    expect(find.textContaining('For AI and Advice trades - now: '), findsOneWidget);
    expect(find.text('Chart'), findsOneWidget);
  });

  testWidgets('the screen is built from Orion cards, not plain list tiles',
      (t) async {
    await pumpSettings(t);
    expect(find.byType(OrionCard), findsNWidgets(2));
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('the ask-line switch still writes its pref', (t) async {
    await pumpSettings(t);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kChartShowAskPref), isNull);
    await t.tap(find.byType(Switch));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect((await SharedPreferences.getInstance()).getBool(kChartShowAskPref), isTrue);
  });
}
