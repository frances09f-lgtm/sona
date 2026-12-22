import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
    // His choice on 20 Dec 2026: keep TradingView's DATA, drop its chrome.
    // No top toolbar, no drawing rail, no legend, no date-range bar; the
    // indicators come from Sona's own compact control instead.
    expect(html, contains('"hide_top_toolbar": true'));
    expect(html, contains('"hide_side_toolbar": true'));
    expect(html, contains('"hide_legend": true'));
    // His rule (22 Dec 2026): no indicator drawn on load, no moving average
    // over the price and no lower study pane. Plain candles only.
    expect(html, contains('"studies": []'));
    // The widget draws a volume pane on mobile unless told not to.
    expect(html, contains('"hide_volume": true'));
    expect(OandaChart.defaultStudyIds, isEmpty);
    expect(
      OandaChart.html(studyIds: const ['STD;MACD', 'STD;Volume']),
      contains('"studies": ["STD;MACD", "STD;Volume"]'),
    );
    expect(html, contains('"allow_symbol_change": false'));
    expect(html, contains('"save_image": false'));
    expect(html, contains('"calendar": false'));
    expect(html, contains('"hotlist": false'));
    expect(html, contains('"details": false'));
    expect(html, contains('"withdateranges": false'));
    expect(html, contains('rgba(14, 15, 21, 1)')); // app bg #0E0F15 (Orion)
    expect(OandaChart.html(interval: '60'), contains('"interval": "60"'));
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

    // Default: seamless OANDA mode — symbol row, full-bleed chart,
    // one timeframe row, discreet source menu, SELL/BUY present.
    // No OANDA|Sona toggle clutter in this mode.
    expect(find.byKey(const ValueKey('oanda-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('chart-mode-oanda')), findsNothing);
    expect(find.byKey(const ValueKey('chart-source-menu')), findsOneWidget);
    for (final code in ['5', '15', '60', '240', 'D']) {
      expect(find.byKey(ValueKey('oanda-tf-$code')), findsOneWidget);
    }
    expect(find.text('GOLD'), findsWidgets);
    expect(find.text('SELL'), findsWidgets);
    expect(find.text('BUY'), findsWidgets);

    // Timeframe row switches the widget interval label.
    await t.tap(find.byKey(const ValueKey('oanda-tf-60')));
    await t.pump();
    expect(find.textContaining('1 Hour'), findsWidgets);

    // Switch to Sona chart via the discreet menu; choice persists.
    await t.tap(find.byKey(const ValueKey('chart-source-menu')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Sona chart'));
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

  testWidgets('seamless OANDA Trade layout screenshot', (t) async {
    SharedPreferences.setMockInitialValues({OandaChart.prefsKey: 'oanda'});
    FlutterSecureStorage.setMockInitialValues({});
    await loadFonts();
    final app = AppState();
    app.prefs = await SharedPreferences.getInstance();
    app.demoMode = true;
    app.unlocked = true;
    app.balance = 10000;
    app.price = 3675.31;
    app.bid = 3675.18;
    app.ask = 3675.44;
    app.priceAt = DateTime.now().millisecondsSinceEpoch;
    app.priceOk = true;
    app.positions = [
      {
        'id': 'demo-open-1',
        'direction': 'buy',
        'entry': 3670.0,
        'qty': 1.0,
        'tp': null,
        'sl': null,
        'pnl': null,
        'exit': null,
        'status': 'open',
        'opened_at': DateTime.now().toIso8601String(),
        'closed_at': null,
        'reason': null,
      },
      {
        'id': 'demo-closed-1',
        'direction': 'sell',
        'entry': 3680.0,
        'exit': 3678.0,
        'qty': 1.0,
        'tp': null,
        'sl': null,
        'pnl': 2.0,
        'status': 'closed',
        'opened_at': DateTime.now().toIso8601String(),
        'closed_at': DateTime.now().toIso8601String(),
        'reason': 'Manual close',
      },
    ];
    final key = GlobalKey();
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(),
          home: Root(testApp: app),
        ),
      ),
    );
    Future<void> shot(String name) async {
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory('preview');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        await File('preview/$name').writeAsBytes(data!.buffer.asUint8List());
      });
    }

    await t.pump(const Duration(milliseconds: 400));
    // Home top header says Sona now.
    expect(find.text('Sona'), findsWidgets);
    await shot('sona-home-tight.png');
    await t.tap(find.text('Markets').last);
    await t.pump(const Duration(milliseconds: 400));
    await shot('sona-markets-tight.png');
    await t.tap(find.text('Trade').last);
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('oanda-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('oanda-tf-5')), findsOneWidget);
    expect(find.text('SELL'), findsWidgets);
    await shot('sona-trade-seamless.png');
    await t.tap(find.text('Portfolio').last);
    await t.pump(const Duration(milliseconds: 400));
    await shot('sona-portfolio-tight.png');
    await t.tap(find.text('More').last);
    await t.pump(const Duration(milliseconds: 400));
    await shot('sona-more-tight.png');
  });
}
