import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/notifications.dart';

// His report 24 Dec 2026: one take-profit close produced two notifications
// a few minutes apart, one from the app and one from the background worker,
// because the app-side close never recorded that it had already told him.
// One close must reach the tray exactly once.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('one close posts one notification, whichever path asks first', () async {
    final prefs = await SharedPreferences.getInstance();
    expect(await claimCloseNotification(prefs, 'trade-1', 'TP hit'), isTrue);
    // The background worker asking again, minutes later, gets nothing - even
    // once the short in-isolate guard has expired.
    expect(
      await claimCloseNotification(
        prefs,
        'trade-1',
        'TP hit',
        guard: Duration.zero,
      ),
      isFalse,
    );
    // A different trade still reports.
    expect(await claimCloseNotification(prefs, 'trade-2', 'TP hit'), isTrue);
  });

  test('a repeated call within a few seconds cannot post twice', () async {
    final prefs = await SharedPreferences.getInstance();
    expect(await claimCloseNotification(prefs, 'trade-3', 'SL hit'), isTrue);
    expect(await claimCloseNotification(prefs, 'trade-3', 'SL hit'), isFalse);
  });

  test('a close an older build already reported stays silent', () async {
    final prefs = await SharedPreferences.getInstance();
    await notifiedAdd(prefs, 'close:trade-4');
    expect(await claimCloseNotification(prefs, 'trade-4', 'TP hit'), isFalse);
  });

  test('the claim is written where the other isolate can read it', () async {
    final prefs = await SharedPreferences.getInstance();
    expect(await claimCloseNotification(prefs, 'trade-5', 'SL hit'), isTrue);
    expect(notifiedHas(prefs, 'close:trade-5:sl'), isTrue);
    expect(notifiedHas(prefs, 'close:trade-5'), isTrue);
    expect(closeEventOf('TP hit'), 'tp');
    expect(closeEventOf('SL hit'), 'sl');
    expect(closeEventOf('Manual close'), 'close');
  });

  test('only a position that was open in the snapshot can close', () {
    // The case he hit: the app wrote the closed position into the worker's
    // snapshot, and the worker read it back as a fresh close.
    expect(
      shouldReportSnapshotClose(
        snapshot: {'id': 'a', 'status': 'closed'},
        stillOpen: false,
        accountReadable: true,
        alreadyReported: false,
      ),
      isFalse,
    );
    expect(
      shouldReportSnapshotClose(
        snapshot: {'id': 'a', 'status': 'open'},
        stillOpen: false,
        accountReadable: true,
        alreadyReported: false,
      ),
      isTrue,
    );
    // Still open: nothing closed.
    expect(
      shouldReportSnapshotClose(
        snapshot: {'id': 'a', 'status': 'open'},
        stillOpen: true,
        accountReadable: true,
        alreadyReported: false,
      ),
      isFalse,
    );
    // Account unreadable: not "everything closed at once".
    expect(
      shouldReportSnapshotClose(
        snapshot: {'id': 'a', 'status': 'open'},
        stillOpen: false,
        accountReadable: false,
        alreadyReported: false,
      ),
      isFalse,
    );
    // Already reported by this run.
    expect(
      shouldReportSnapshotClose(
        snapshot: {'id': 'a', 'status': 'open'},
        stillOpen: false,
        accountReadable: true,
        alreadyReported: true,
      ),
      isFalse,
    );
    // An older snapshot without a status field was an open-position list.
    expect(
      shouldReportSnapshotClose(
        snapshot: {'id': 'a'},
        stillOpen: false,
        accountReadable: true,
        alreadyReported: false,
      ),
      isTrue,
    );
  });

  test('the worker uses the snapshot guard', () {
    final notif = File('lib/notifications.dart').readAsStringSync();
    expect(notif, contains('shouldReportSnapshotClose('));
    expect(notif, contains('final readable = !(positions.isEmpty && prev.isNotEmpty);'));
  });

  test('both app close paths claim before posting, with one wording', () {
    final main = File('lib/main.dart').readAsStringSync();
    // The demo (on-device) close and the server close: one claim each.
    expect('claimCloseNotification('.allMatches(main).length, 2);
    // The old sentence that duplicated the worker's message is gone.
    expect(main, isNot(contains('XAU/USD closed at')));
    // Both paths describe a close the same way, so a duplicate would at
    // least read identically.
    expect('closeNotificationText('.allMatches(main).length, 2);

    final notif = File('lib/notifications.dart').readAsStringSync();
    // The worker's own close branch and its fallback branch both claim.
    expect(
      'claimCloseNotification('.allMatches(notif).length,
      greaterThanOrEqualTo(3),
    );
  });
}
