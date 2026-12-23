// Overflow audit for Sona's screens.
//
// His report (v1.2.60): "Some text is cutting off." This walks every tab and
// the chart at small widths with long real-looking values (big balance, wide
// prices, long notes) and fails on any RenderFlex/RenderBox overflow, printing
// where it happened so the layout can be fixed rather than guessed at.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/chart/candle_chart.dart';
import 'package:sona/main.dart';
import 'package:sona/market_data/models.dart';

import 'screens_test.dart' show loadFonts;

/// Stress state: the values most likely to cut off - a seven-figure balance,
/// wide prices, long notes, a long account label.
AppState stressState() {
  final app = AppState();
  app.unlocked = true;
  app.price = 4187.65;
  app.bid = 4187.35;
  app.ask = 4188.05;
  app.priceAt = DateTime.now().millisecondsSinceEpoch;
  app.priceOk = true;
  app.starting = 1234567.89;
  app.balance = 1234567.89;
  app.positions = [
    for (var i = 0; i < 4; i++)
      {
        'id': 'stress-$i',
        'direction': i.isEven ? 'buy' : 'sell',
        'entry': 4187.65 + i * 12.5,
        'qty': 12.5 + i,
        'tp': 4233.15,
        'sl': 4155.05,
        'pnl': i.isEven ? 12345.67 : -9876.54,
        'exit': null,
        'status': 'open',
        'opened_at': '2026-12-22T14:18:07',
        'closed_at': null,
        'reason': null,
      },
  ];
  app.trades = [
    for (var i = 0; i < 3; i++)
      {
        'id': 'stress-closed-$i',
        'instrument': 'XAU/USD',
        'direction': 'buy',
        'entry': 4187.65,
        'exit': 4233.15,
        'pnl': 123456.78,
        'tp': 4233.15,
        'sl': 4155.05,
        'note':
            'Waited for the retest of the previous day high, entry on the '
                'first bullish engulfing candle after the London open.',
        'traded_at': '2026-12-22T14:25:00',
      },
  ];
  return app;
}

Future<List<Candle>> stressCandles(String interval) async {
  final rnd = math.Random(7);
  double px = 4180;
  final base = DateTime(2026, 12, 22, 9, 0);
  return List.generate(90, (i) {
    final o = px;
    final c = o + (rnd.nextDouble() - 0.5) * 4;
    final h = math.max(o, c) + rnd.nextDouble() * 1.5;
    final l = math.min(o, c) - rnd.nextDouble() * 1.5;
    px = c;
    return Candle(
      time: base.add(Duration(minutes: i)),
      open: o,
      high: h,
      low: l,
      close: c,
    );
  });
}

const widths = <double>[320, 360, 411];

void main() {
  final findings = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  /// Pumps [make] at every audit width and records any overflow it reports.
  Future<void> audit(
    WidgetTester t,
    String name,
    Widget Function(AppState app) make, {
    double textScale = 1.0,
    Future<void> Function(WidgetTester t)? interact,
  }) async {
    for (final width in widths) {
      final app = stressState();
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.exceptionAsString();
        if (text.contains('overflowed') ||
            text.contains('overflow') ||
            text.contains('clipped')) {
          errors.add(text.split('\n').first);
        }
        previous?.call(details);
      };
      t.view.physicalSize = Size(width * 2, 800 * 2);
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      try {
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                ),
                child: Scaffold(body: SafeArea(child: make(app))),
              ),
            ),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        if (interact != null) await interact(t);
        await t.pump(const Duration(milliseconds: 300));
      } catch (e) {
        errors.add('pump threw: ${e.toString().split('\n').first}');
      } finally {
        FlutterError.onError = previous;
      }
      final seen = <String>{};
      for (final e in errors) {
        if (seen.add(e)) findings.add('[$name ${width.toInt()}dp x$textScale] $e');
      }
      // Drain anything the binding still holds so the next pump starts clean.
      while (t.takeException() != null) {}
    }
  }

  testWidgets('audit: trade tab', (t) async {
    await audit(
      t,
      'trade',
      (app) => TradeTab(app: app, candleLoaderOverride: stressCandles),
    );
  });

  testWidgets('audit: portfolio tab', (t) async {
    await audit(t, 'portfolio', (app) => PositionsTab(app: app));
  });

  testWidgets('audit: portfolio expanded card', (t) async {
    await audit(
      t,
      'portfolio-expanded',
      (app) => PositionsTab(app: app),
      interact: (t) async {
        final first = find.text('XAU/USD').first;
        if (first.evaluate().isNotEmpty) {
          await t.tap(first);
          await t.pump();
        }
      },
    );
  });

  testWidgets('audit: stats tab', (t) async {
    await audit(t, 'stats', (app) => StatsTab(app: app));
  });

  testWidgets('audit: add tab', (t) async {
    await audit(t, 'add', (app) => AddTab(app: app));
  });

  testWidgets('audit: AI tab', (t) async {
    await audit(t, 'ai', (app) => AiTab(app: app));
  });

  testWidgets('audit: every shell tab', (t) async {
    for (final width in widths) {
      final app = stressState();
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.exceptionAsString();
        if (text.contains('overflow')) errors.add(text.split('\n').first);
        previous?.call(details);
      };
      t.view.physicalSize = Size(width * 2, 800 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      try {
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Root(testApp: app, candleLoaderOverride: stressCandles),
          ),
        );
        await t.pump();
        for (final label in ['Home', 'Markets', 'Trade', 'Portfolio', 'More']) {
          final tab = find.text(label);
          if (tab.evaluate().isNotEmpty) {
            await t.tap(tab.first);
            await t.pump();
            await t.pump(const Duration(milliseconds: 250));
          }
        }
      } catch (e) {
        errors.add('pump threw: ${e.toString().split('\n').first}');
      } finally {
        FlutterError.onError = previous;
      }
      final seen = <String>{};
      for (final e in errors) {
        if (seen.add(e)) findings.add('[shell ${width.toInt()}dp] $e');
      }
      while (t.takeException() != null) {}
    }
  });

  testWidgets('report overflow findings', (t) async {
    if (findings.isNotEmpty) {
      // ignore: avoid_print
      print('OVERFLOW FINDINGS (${findings.length}):\n${findings.join('\n')}');
    } else {
      // ignore: avoid_print
      print('OVERFLOW FINDINGS: none');
    }
    expect(findings, isEmpty, reason: findings.join('\n'));
  });
}
