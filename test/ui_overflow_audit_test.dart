// Overflow audit for Sona's screens.
//
// His report (v1.2.60): "Some text is cutting off." This walks every tab and
// the chart at small widths with long real-looking values (big balance, wide
// prices, long notes) and fails on any RenderFlex/RenderBox overflow, naming
// where it happened so the layout is fixed rather than guessed at.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/chart/candle_chart.dart';
import 'package:sona/main.dart';
import 'package:sona/market_data/models.dart';

import 'screens_test.dart' show loadFonts;

/// Stress state: the values most likely to cut off - a seven-figure balance,
/// wide prices, long notes.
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
        'note': 'Retest of the previous day high after the London open.',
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

const widths = <double>[320, 360, 412];

/// Pumps [make] at every audit width and returns whatever overflowed.
Future<List<String>> auditWidths(
  WidgetTester t,
  String name,
  Widget Function(AppState app) make, {
  double textScale = 1.0,
  Future<void> Function(WidgetTester t)? interact,
}) async {
  final own = <String>[];
  for (final width in widths) {
    final app = stressState();
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      if (text.contains('overflow') || text.contains('clipped')) {
        final full = details.toString();
        final cause = full
            .split('\n')
            .map((l) => l.trim())
            .where(
              (l) =>
                  l.contains('error-causing widget') ||
                  l.startsWith('Column') ||
                  l.startsWith('Row'),
            )
            .take(2)
            .join(' | ');
        own.add('[$name ${width.toInt()}dp x$textScale] '
            '${text.split('\n').first} <- $cause');
      }
    };
    t.view.physicalSize = Size(width * 2, 800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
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
    } finally {
      FlutterError.onError = previous;
    }
    while (t.takeException() != null) {}
    // Tear the tree down so nothing from this width renders during the next.
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  }
  return own;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('trade tab does not overflow', (t) async {
    final own = await auditWidths(
      t,
      'trade',
      (app) => TradeTab(app: app, candleLoaderOverride: stressCandles),
    );
    expect(own, isEmpty, reason: own.join('\n'));
  });

  testWidgets('portfolio tab does not overflow', (t) async {
    final own = await auditWidths(t, 'portfolio', (app) => PositionsTab(app: app));
    expect(own, isEmpty, reason: own.join('\n'));
  });

  testWidgets('portfolio card expanded does not overflow', (t) async {
    final own = await auditWidths(
      t,
      'portfolio-expanded',
      (app) => PositionsTab(app: app),
      interact: (t) async {
        final first = find.text('XAU/USD');
        if (first.evaluate().isNotEmpty) {
          await t.tap(first.first);
          await t.pump();
        }
      },
    );
    expect(own, isEmpty, reason: own.join('\n'));
  });

  testWidgets('stats tab does not overflow', (t) async {
    final own = await auditWidths(t, 'stats', (app) => StatsTab(app: app));
    expect(own, isEmpty, reason: own.join('\n'));
  });

  testWidgets('add tab does not overflow', (t) async {
    final own = await auditWidths(t, 'add', (app) => AddTab(app: app));
    expect(own, isEmpty, reason: own.join('\n'));
  });

  testWidgets('AI tab does not overflow', (t) async {
    final own = await auditWidths(t, 'ai', (app) => AiTab(app: app));
    expect(own, isEmpty, reason: own.join('\n'));
  });

  testWidgets('every shell tab does not overflow', (t) async {
    final own = <String>[];
    for (final width in widths) {
      final app = stressState();
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.exceptionAsString();
        if (text.contains('overflow')) {
          own.add('[shell ${width.toInt()}dp] ${text.split('\n').first}');
        }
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
      } finally {
        FlutterError.onError = previous;
      }
      while (t.takeException() != null) {}
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    }
    expect(own, isEmpty, reason: own.join('\n'));
  });
}
