// Text-clipping audit for Sona's screens.
//
// His report (v1.2.60): "Some text is cutting off." A RenderFlex overflow is
// only one way text gets cut; the commoner one is a single-line Text with
// ellipsis/clip inside a box too narrow for the string (a balance, a price, a
// PnL). This walks every tab and the chart, finds every painted RichText whose
// laid-out box is smaller than the text it holds, and prints the exact string
// with its width, so the fix targets the real clipping instead of a guess.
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

/// Strings that are decorative or intentionally abbreviated do not need to
/// fit; everything else that is cut is a finding.
const allowList = <String>{};

List<String> clippedText(WidgetTester t) {
  final out = <String>[];
  for (final element in find.byType(RichText).evaluate()) {
    final widget = element.widget;
    if (widget is! RichText) continue;
    final ro = element.renderObject;
    if (ro is! RenderParagraph) continue;
    if (!ro.hasSize) continue;
    final text = widget.text.toPlainText();
    if (text.trim().isEmpty || allowList.contains(text)) continue;
    final maxLines = widget.maxLines;
    final truncated = widget.overflow == TextOverflow.ellipsis ||
        widget.overflow == TextOverflow.clip ||
        widget.overflow == TextOverflow.fade ||
        widget.softWrap == false ||
        maxLines != null;
    if (!truncated) continue;
    final intrinsicWidth = ro.getMaxIntrinsicWidth(double.infinity);
    final needsHeight = ro.getMaxIntrinsicHeight(ro.size.width);
    // One line's height: text laid out with no width limit.
    final oneLineHeight = ro.getMaxIntrinsicHeight(double.infinity);
    final singleLine = ro.size.height <= oneLineHeight + 0.5;
    // Wrapped multi-line text legitimately has a wider intrinsic width; only a
    // line that stays on one line and is still too wide is really cut off.
    final cutHorizontally = singleLine && intrinsicWidth - ro.size.width > 0.5;
    final cutVertically = needsHeight - ro.size.height > 0.5;
    if (cutHorizontally || cutVertically) {
      out.add(
        '"${text.replaceAll('\n', ' ')}" '
        'needs ${intrinsicWidth.toStringAsFixed(0)}x'
        '${needsHeight.toStringAsFixed(0)} '
        'has ${ro.size.width.toStringAsFixed(0)}x'
        '${ro.size.height.toStringAsFixed(0)}'
        '${maxLines == null ? '' : ' maxLines=$maxLines'}',
      );
    }
  }
  return out;
}

Future<void> scan(
  WidgetTester t,
  String name,
  Widget Function(AppState app) make,
  List<String> findings, {
  double textScale = 1.0,
  Future<void> Function(WidgetTester t)? interact,
}) async {
  for (final width in const <double>[360, 412]) {
    final app = stressState();
    t.view.physicalSize = Size(width * 2, 860 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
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
    for (final line in clippedText(t)) {
      findings.add('[$name ${width.toInt()}dp x$textScale] $line');
    }
    while (t.takeException() != null) {}
  }
}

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

  testWidgets('clip: trade tab', (t) async {
    await scan(
      t,
      'trade',
      (app) => TradeTab(app: app, candleLoaderOverride: stressCandles),
      findings,
    );
    await scan(
      t,
      'trade',
      (app) => TradeTab(app: app, candleLoaderOverride: stressCandles),
      findings,
      textScale: 1.3,
    );
  });

  testWidgets('clip: portfolio tab', (t) async {
    await scan(t, 'portfolio', (app) => PositionsTab(app: app), findings);
    await scan(
      t,
      'portfolio',
      (app) => PositionsTab(app: app),
      findings,
      textScale: 1.3,
    );
  });

  testWidgets('clip: stats tab', (t) async {
    await scan(t, 'stats', (app) => StatsTab(app: app), findings);
  });

  testWidgets('clip: add tab', (t) async {
    await scan(t, 'add', (app) => AddTab(app: app), findings);
  });

  testWidgets('clip: AI tab', (t) async {
    await scan(t, 'ai', (app) => AiTab(app: app), findings);
  });

  testWidgets('clip: shell tabs', (t) async {
    for (final width in const <double>[360, 412]) {
      final app = stressState();
      t.view.physicalSize = Size(width * 2, 860 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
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
          for (final line in clippedText(t)) {
            findings.add('[shell:$label ${width.toInt()}dp] $line');
          }
        }
      }
      while (t.takeException() != null) {}
    }
  });

  testWidgets('report clipped text', (t) async {
    final unique = findings.toSet().toList()..sort();
    // ignore: avoid_print
    print('CLIPPED TEXT FINDINGS (${unique.length}):\n${unique.join('\n')}');
    expect(unique, isEmpty, reason: unique.join('\n'));
  });
}
