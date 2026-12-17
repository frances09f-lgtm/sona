import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/main.dart';
import 'package:sona/market_data/binance_gold_candles.dart';
import 'package:sona/market_data/models.dart';

import 'screens_test.dart' show loadFonts;

void main() {
  test('auto demo account: 10k, trade opens/closes, persists', () async {
    SharedPreferences.setMockInitialValues({});
    final app = AppState();
    await app.activateDemoAccount();
    expect(app.demoMode, isTrue);
    expect(app.unlocked, isTrue);
    expect(app.balance, 10000);

    app.price = 3686.13;
    app.bid = 3686.00;
    app.ask = 3686.26;
    app.priceAt = DateTime.now().millisecondsSinceEpoch;
    app.priceOk = true;

    expect(await app.openPaper('buy', 1, null, null), isNull);
    expect(app.positions.where((p) => p['status'] == 'open'), hasLength(1));

    // Price rises $2: closing the 1 oz buy banks about +$1.74 after spread.
    app.bid = 3688.00;
    app.ask = 3688.26;
    app.price = 3688.13;
    app.priceAt = DateTime.now().millisecondsSinceEpoch;
    final pos = app.positions.firstWhere((p) => p['status'] == 'open');
    final result = await app.closePaper(pos);
    expect(result, startsWith('closed:'));
    expect(app.balance, greaterThan(10001));
    expect(app.positions.first['status'], 'closed');

    // A fresh AppState (next launch, still no PIN) restores the account.
    final app2 = AppState();
    await app2.activateDemoAccount();
    expect(app2.balance, app.balance);
    expect(app2.positions, hasLength(1));
  });

  test('binance PAXG kline parsing', () {
    final candles = BinanceGoldCandleService.parseKlines([
      [1700000000000, '3680.0', '3690.5', '3675.0', '3686.13', '12.5'],
      [1700000900000, '3686.13', '3692.0', '3684.0', '3690.0', '9.0'],
    ]);
    expect(candles, hasLength(2));
    expect(candles.first.close, 3686.13);
    expect(candles.last.high, 3692.0);
    expect(BinanceGoldCandleService.binanceInterval('15min'), '15m');
    expect(BinanceGoldCandleService.binanceInterval('1day'), '1d');
  });

  test('tick candles bucket real ticks into bars', () {
    final base = DateTime(2026, 12, 17, 15, 0).millisecondsSinceEpoch;
    final candles = buildTickCandles([
      (base, 3680.0),
      (base + 60000, 3685.0),
      (base + 120000, 3682.0),
      (base + 16 * 60000, 3690.0),
    ], '15min');
    expect(candles, hasLength(2));
    expect(candles.first.open, 3680.0);
    expect(candles.first.high, 3685.0);
    expect(candles.first.close, 3682.0);
    expect(candles.last.close, 3690.0);
  });

  testWidgets(
    'Trade tab: no connect banner, demo connected, candles + SELL/BUY',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await loadFonts();
      final app = AppState();
      await app.activateDemoAccount();
      app.price = 3686.13;
      app.bid = 3686.00;
      app.ask = 3686.26;
      app.priceAt = DateTime.now().millisecondsSinceEpoch;
      app.priceOk = true;

      // Rendering fixture only (loader override): the production loader
      // fetches real Binance PAXG / Twelve Data / Swissquote-tick candles.
      final now = DateTime.now();
      final fixture = [
        for (var i = 0; i < 60; i++)
          Candle(
            time: now.subtract(Duration(minutes: 15 * (60 - i))),
            open: 3668 + i * 0.3 + math.sin(i / 5) * 5,
            high: 3671 + i * 0.3 + math.sin(i / 5) * 5,
            low: 3665 + i * 0.3 + math.sin(i / 5) * 5,
            close: 3668.3 + i * 0.3 + math.sin((i + 1) / 5) * 5,
          ),
      ];

      final key = GlobalKey();
      t.view.physicalSize = const Size(390 * 2, 844 * 2);
      t.view.devicePixelRatio = 2.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            home: Root(
              testApp: app,
              candleLoaderOverride: (_) async => fixture,
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('Trade').last);
      await t.pump(const Duration(milliseconds: 800));

      expect(find.textContaining('Paper account not connected'), findsNothing);
      expect(find.text('Connect'), findsNothing);
      expect(find.textContaining('No candle source'), findsNothing);
      expect(find.textContaining('Demo account connected'), findsOneWidget);
      expect(find.text('SELL'), findsOneWidget);
      expect(find.text('BUY'), findsOneWidget);

      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory('preview');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        await File('preview/sona-trade-demo.png')
            .writeAsBytes(data!.buffer.asUint8List());
      });
    },
  );
}
