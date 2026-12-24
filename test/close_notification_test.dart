import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sona/notifications.dart';

// His report on v1.2.60 (23 Dec 2026): a generic "Sona: position closed -
// closed; refresh history for the recorded fill and reason" notification fired
// alongside the real TP/SL ones and said nothing useful. The close line now
// names the actual reason with the fill price and the P/L - and since 1.2.62
// (24 Dec 2026) only a TP or SL hit posts one at all.
void main() {
  test('a non-TP/SL close names the reason, the fill and the P/L', () {
    expect(
      closeNotificationText(
        direction: 'Buy',
        qty: '1.00',
        fill: 4187.65,
        pnl: 12.4,
        reason: 'Manual close',
      ),
      'Buy XAU/USD 1.00 at 4187.65 · P/L +12.40 · Manual close',
    );
    expect(
      closeNotificationText(
        direction: 'Sell',
        qty: '0.50',
        fill: 4201.10,
        pnl: -8.25,
        reason: 'Closed from the Portfolio tab',
      ),
      'Sell XAU/USD 0.50 at 4201.10 · P/L -8.25 · Closed from the Portfolio tab',
    );
    // No P/L recorded yet: still one useful line, no invented number.
    expect(
      closeNotificationText(
        direction: 'Buy',
        qty: '1.00',
        fill: 4187.65,
      ),
      'Buy XAU/USD 1.00 at 4187.65',
    );
  });

  test('a close with no TP/SL reason posts nothing', () {
    final source = File('lib/notifications.dart').readAsStringSync();
    expect(source, isNot(contains('refresh history')));
    expect(source, isNot(contains('Sona: position closed')));
    // 24 Dec 2026: only SL/TP hits notify. A close with no fill price, or a
    // non-TP/SL reason, is marked notified and never posts.
    expect(source, isNot(contains("'Position closed'")));
    expect(source, contains('if (fill == null || hitTitle == null) {'));
    // One close, one notification: the claim gate runs before the post.
    expect(source, contains('claimCloseNotification(prefs, id, reason)'));
  });
}
