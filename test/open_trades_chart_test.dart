import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/chart/chart_tools.dart';
import 'package:sona/chart/oanda_chart.dart';
import 'package:sona/main.dart';

import 'screens_test.dart' show loadFonts, testCandles;

AppState _appWithOpenTrade() {
  final app = AppState();
  app.demoMode = true;
  app.unlocked = true;
  app.balance = 10000;
  app.price = 4153.70;
  app.bid = 4153.35;
  app.ask = 4154.05;
  app.priceAt = DateTime.now().millisecondsSinceEpoch;
  app.priceOk = true;
  app.positions = [
    {
      'id': 'demo-open-trade-1',
      'direction': 'sell',
      'entry': 4155.0,
      'qty': 1.0,
      'tp': 4148.0,
      'sl': 4156.0,
      'pnl': null,
      'exit': null,
      'status': 'open',
      'opened_at': DateTime.now().toIso8601String(),
      'closed_at': null,
      'reason': null,
    },
  ];
  return app;
}

void main() {
  test('XM360 pill text: size, PnL at level, stale unavailable', () {
    const sell = ChartPosition(
      id: 'x',
      buy: false,
      entry: 4155,
      quantity: 1,
      stop: 4158,
      target: 4148,
      pnl: 0.95,
    );
    expect(positionSizeText(sell, PositionLevelKind.entry), '-1.0');
    expect(positionSizeText(sell, PositionLevelKind.stop), '1.0');
    expect(positionPnlText(sell.pnl), '+ 0.95 USD');
    expect(positionPnlText(pnlAtChartLevel(sell, 4158)), '- 3.00 USD');
    expect(positionPnlText(pnlAtChartLevel(sell, 4148)), '+ 7.00 USD');
    expect(positionPnlText(null), '-- USD');
    expect(
      positionLevelColor(sell, PositionLevelKind.stop),
      const Color(0xFFFF9800),
    );
    expect(
      positionLevelColor(sell, PositionLevelKind.target),
      const Color(0xFF089981),
    );
  });

  test('pills: three levels, close segment, overlap bumps, off-screen out', () {
    const p = ChartPosition(
      buy: true,
      entry: 100,
      quantity: 2,
      stop: 99.9,
      target: 500,
    );
    final pills = positionPills([p, p], 338, 400, (v) => 400 - (v - 90) * 10);
    // TP at 500 is off-screen; entry+SL for both trades remain.
    expect(pills.length, 4);
    expect(pills.first.rect.width, 188);
    expect(pills.first.closeRect.width, 30);
    final centers = pills.map((e) => e.rect.center.dy).toList();
    for (var i = 0; i < centers.length; i++) {
      for (var j = i + 1; j < centers.length; j++) {
        expect((centers[i] - centers[j]).abs(), greaterThanOrEqualTo(29));
      }
    }
  });

  testWidgets('OANDA mode: open-trade chip, tap opens manage sheet', (t) async {
    SharedPreferences.setMockInitialValues({OandaChart.prefsKey: 'oanda'});
    await loadFonts();
    final app = _appWithOpenTrade();
    app.prefs = await SharedPreferences.getInstance();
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
    await t.pump(const Duration(milliseconds: 400));
    final chip = find.byKey(const ValueKey('open-trade-chip-demo-open-trade-1'));
    expect(chip, findsOneWidget);
    expect(find.textContaining('SELL 1.00 oz @ 4155.00'), findsOneWidget);
    await t.tap(chip);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Close Trade'), findsOneWidget);
    expect(find.textContaining('TP 4148.00'), findsOneWidget);
    expect(find.textContaining('SL 4156.00'), findsOneWidget);
  });

  testWidgets('no open trades: no chip in OANDA mode', (t) async {
    SharedPreferences.setMockInitialValues({OandaChart.prefsKey: 'oanda'});
    final app = _appWithOpenTrade()..positions = [];
    app.prefs = await SharedPreferences.getInstance();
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
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('oz @'), findsNothing);
  });

  testWidgets('screenshots: native pills + OANDA chip (demo data)', (t) async {
    SharedPreferences.setMockInitialValues({OandaChart.prefsKey: 'sona'});
    await loadFonts();
    final app = _appWithOpenTrade();
    app.prefs = await SharedPreferences.getInstance();
    final key = GlobalKey();
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(),
          home: Scaffold(
            body: TradeTab(app: app, candleLoaderOverride: testCandles),
          ),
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

    await t.pump(const Duration(milliseconds: 800));
    await shot('sona-trade-open-trades-native.png');
    await t.tap(find.byKey(const ValueKey('chart-mode-oanda')));
    await t.pump(const Duration(milliseconds: 600));
    expect(
      find.byKey(const ValueKey('open-trade-chip-demo-open-trade-1')),
      findsOneWidget,
    );
    await shot('sona-trade-open-trades-oanda.png');
  });
}
