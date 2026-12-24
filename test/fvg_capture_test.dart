import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/chart/candle_chart.dart';
import 'package:sona/fvg_strategy.dart';
import 'package:sona/market_data/models.dart';

import 'screens_test.dart' show loadFonts;

/// Visual check of a real FVG signal on Sona's own chart, not a release
/// gate: it only renders with FVG_CAPTURE=1 (the build pipeline passes
/// --update-goldens and uploads the PNGs). In the normal suite every test
/// here is a no-op.
///
/// The candles are real gold bars (test/fixtures/fvg_real_gold.json, GC=F
/// 1H/15m/1m) and the signal is whatever the engine finds in them - the
/// chart is not told what to draw.
List<Candle> readSeries(Object? rows) => [
      for (final row in (rows as List))
        Candle(
          time: DateTime.parse((row as List)[0] as String),
          open: (row[1] as num).toDouble(),
          high: (row[2] as num).toDouble(),
          low: (row[3] as num).toDouble(),
          close: (row[4] as num).toDouble(),
        ),
    ];

void main() {
  final capture = Platform.environment['FVG_CAPTURE'] == '1';

  setUpAll(() async {
    if (capture) await loadFonts();
  });

  testWidgets('a real FVG signal, with entry, stop and 1:2 target',
      (tester) async {
    if (!capture) return;
    final fixture = jsonDecode(
      File('test/fixtures/fvg_real_gold.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final oneHour = readSeries(fixture['oneHour']);
    final fifteen = readSeries(fixture['fifteen']);
    final oneMinute = readSeries(fixture['oneMinute']);
    final nowMs =
        DateTime.parse(fixture['now'] as String).millisecondsSinceEpoch;

    final search = findFvgSetup(
      oneHour: oneHour,
      fifteen: fifteen,
      oneMinute: oneMinute,
      nowMs: nowMs,
    );
    expect(search.found, isTrue,
        reason: 'the fixture must hold a real signal: ${search.reason}');
    final s = search.signal!;

    // The counter shown is the one this signal produces, not a made-up
    // number: the fixture's own outcome decides it.
    final expected = fixture['expectedSignal'] as Map<String, dynamic>;
    final outcome = expected['outcome'] as String;
    final fvgStats = outcome == 'correct'
        ? (1, 0)
        : outcome == 'failed'
            ? (0, 1)
            : (0, 0);

    final zone = SignalZone(
      isBuy: s.isBuy,
      low: s.zone.bottom,
      high: s.zone.top,
      entry: s.entry,
      stop: s.stopLoss,
      target: s.takeProfit,
      tag: 'FVG',
    );

    tester.view.physicalSize = const Size(412 * 3, 300 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: RepaintBoundary(
            child: Container(
              color: const Color(0xFF0D1526),
              child: SizedBox(
                width: 412,
                height: 300,
                child: CustomPaint(
                  painter: CandlePainter(
                    candles: oneMinute,
                    signalZones: [zone],
                    fvgStats: fvgStats,
                    livePrice: oneMinute.last.close,
                    visibleCount: 90,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(RepaintBoundary).last,
      matchesGoldenFile('goldens/fvg-signal.png'),
    );
  });
}
