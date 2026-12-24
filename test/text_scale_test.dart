import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/text_scale.dart';

// His ask, 24 Dec 2026: up a little from the 30% pass - 21% down on the
// numbers, titles and body text, 9% down on the small grey labels.
void main() {
  test('small labels stop at 9%, everything else takes 21%', () {
    expect(SonaTextScale.factorFor(10), closeTo(0.91, 1e-9));
    expect(SonaTextScale.factorFor(11), closeTo(0.91, 1e-9));
    expect(SonaTextScale.factorFor(12), closeTo(0.91, 1e-9));
    expect(SonaTextScale.factorFor(14), greaterThan(0.79));
    expect(SonaTextScale.factorFor(14), lessThan(0.91));
    expect(SonaTextScale.factorFor(16), closeTo(0.79, 1e-9));
    expect(SonaTextScale.factorFor(26), closeTo(0.79, 1e-9));
    expect(SonaTextScale.factorFor(34), closeTo(0.79, 1e-9));
    expect(SonaTextScale.factorFor(50), closeTo(0.79, 1e-9));
  });

  test('a 12px label stays at 10.9px, so it is still readable', () {
    const scale = SonaTextScale(TextScaler.noScaling);
    expect(scale.scale(12), closeTo(10.92, 1e-9));
    expect(scale.scale(12), greaterThanOrEqualTo(10.9));
  });

  test('the scale never grows text and is monotonic', () {
    var previous = 0.0;
    for (var size = 1.0; size <= 60; size += 0.5) {
      final scaled = const SonaTextScale(TextScaler.noScaling).scale(size);
      expect(scaled, lessThanOrEqualTo(size), reason: 'size $size');
      expect(scaled, greaterThan(previous), reason: 'size $size');
      previous = scaled;
    }
  });

  test('the system text-size setting still applies underneath', () {
    const big = SonaTextScale(TextScaler.linear(1.3));
    expect(big.scale(16), closeTo(16 * 1.3 * SonaTextScale.factorFor(16), 1e-9));
    const normal = SonaTextScale(TextScaler.noScaling);
    expect(normal.scale(12), closeTo(12 * 0.91, 1e-9));
  });

  test('the app installs the scaler at the root', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('SonaTextScale(mq.textScaler)'));
    expect(main, contains("import 'text_scale.dart';"));
    expect('SonaTextScale('.allMatches(main).length, 1);
  });

  testWidgets('a widget inside the app sees the reduced scale', (tester) async {
    late TextScaler seen;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.noScaling),
        child: Builder(
          builder: (context) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: SonaTextScale(mq.textScaler)),
              child: Builder(
                builder: (inner) {
                  seen = MediaQuery.textScalerOf(inner);
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(seen.scale(50), closeTo(50 * 0.79, 1e-9));
    expect(seen.scale(11), closeTo(11 * 0.91, 1e-9));
  });
}
