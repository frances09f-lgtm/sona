import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sona/chart/oanda_chart.dart';

/// Writes the exact widget HTML the app loads into preview/oanda-chart.html so
/// CI can open it in Chrome and screenshot what the user actually sees.
void main() {
  test('write OANDA widget html for visual capture', () {
    final dir = Directory('preview');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('preview/oanda-chart.html').writeAsStringSync(OandaChart.html());
    expect(OandaChart.defaultStudyIds, isEmpty);
  });
}
