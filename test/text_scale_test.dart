import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/text_scale.dart';

// His ask, 24 Dec 2026: all the text in Sona a bit smaller, the largest text
// more than the small grey labels, with the hierarchy still reading.
void main() {
  test('small labels shrink a little, big numbers shrink most', () {
    // Small grey labels and chips: 6% down.
    expect(SonaTextScale.factorFor(10), closeTo(0.94, 1e-9));
    expect(SonaTextScale.factorFor(11), closeTo(0.94, 1e-9));
    expect(SonaTextScale.factorFor(12), closeTo(0.94, 1e-9));
    // Body text in between.
    expect(SonaTextScale.factorFor(16), greaterThan(0.85));
    expect(SonaTextScale.factorFor(16), lessThan(0.94));
    // Hero numbers and big prices: 15% down.
    expect(SonaTextScale.factorFor(26), closeTo(0.85, 1e-9));
    expect(SonaTextScale.factorFor(34), closeTo(0.85, 1e-9));
    expect(SonaTextScale.factorFor(50), closeTo(0.85, 1e-9));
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
    // Someone who has already raised the system text size keeps that gain;
    // Sona's reduction is applied on top of it.
    const big = SonaTextScale(TextScaler.linear(1.3));
    expect(big.scale(16), closeTo(16 * 1.3 * SonaTextScale.factorFor(16), 1e-9));
    const normal = SonaTextScale(TextScaler.noScaling);
    expect(normal.scale(12), closeTo(12 * 0.94, 1e-9));
  });

  test('the app installs the scaler at the root', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('SonaTextScale(mq.textScaler)'));
    expect(main, contains("import 'text_scale.dart';"));
    // Exactly one place decides the scale, so no screen can drift from it.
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
    expect(seen.scale(50), closeTo(50 * 0.85, 1e-9));
    expect(seen.scale(11), closeTo(11 * 0.94, 1e-9));
  });
}
