import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sona/notifications.dart';

// His ask, 24 Dec 2026: too many notifications. Only a Stop Loss hit and a
// Take Profit hit may post a system notification. Signal alerts, entry
// suggestions, AI trade/skip/pause messages, daily counts, price alerts,
// catch-up summaries and every other status notice stay out of the tray.
void main() {
  test('only the two allowed titles pass the tray gate', () {
    expect(isTrayNotification('Stop Loss Hit'), isTrue);
    expect(isTrayNotification('Take Profit'), isTrue);
    for (final title in [
      'Sona: price alert',
      'Sona AI traded',
      'Sona AI skipped a trade',
      'Sona AI paused',
      'Position closed',
      'Sona: while you were away',
      'Sona device checks',
    ]) {
      expect(isTrayNotification(title), isFalse, reason: title);
    }
    expect(kTrayNotificationTitles.length, 2);
    expect(kTrayNotificationTitles, contains('Stop Loss Hit'));
    expect(kTrayNotificationTitles, contains('Take Profit'));
  });

  test('the gate sits in the single notify funnel', () {
    final source = File('lib/notifications.dart').readAsStringSync();
    final start = source.indexOf('Future<void> _notify(');
    expect(start, greaterThan(-1));
    final funnel = source.substring(start);
    final showAt = funnel.indexOf('await _fln.show(');
    expect(showAt, greaterThan(-1));
    expect(
      funnel.substring(0, showAt),
      contains('if (!isTrayNotification(title)) return;'),
    );
    // The old extra notification kinds are gone from the worker.
    expect(source, isNot(contains('Sona: price alert')));
    expect(source, isNot(contains('while you were away')));
  });

  test('only the two TP/SL hit call sites post from the app', () {
    for (final path in [
      'lib/auto_trade.dart',
      'lib/main_stats_ai.dart',
      'lib/main.dart',
    ]) {
      final src = File(path).readAsStringSync();
      final calls = 'showForegroundNotification('.allMatches(src).length;
      expect(calls, path == 'lib/main.dart' ? 2 : 0, reason: path);
    }
    final main = File('lib/main.dart').readAsStringSync();
    expect(
      main,
      contains("reason == 'TP hit' ? 'Take Profit' : 'Stop Loss Hit'"),
    );
    expect(main, isNot(contains('Sona: price alert')));
  });
}
