import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/main.dart';

import 'screens_test.dart' show loadFonts;

// His ask, 24 Dec 2026: centre the bell in its circular button and move the
// red count onto the ring at the top right, clear of the bell itself.
AppState bellState(int unread) {
  final app = AppState();
  app.unlocked = true;
  app.notifUnread = unread;
  app.starting = 10000;
  app.balance = 12345.67;
  app.price = 4187.65;
  app.priceOk = true;
  app.priceAt = DateTime.now().millisecondsSinceEpoch;
  return app;
}

Future<void> pumpBar(WidgetTester t, int unread) async {
  t.view.physicalSize = const Size(412 * 2, 160 * 2);
  t.view.devicePixelRatio = 2.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: XmTopBar(app: bellState(unread), title: 'Sona', brand: true),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 200));
}

void main() {
  setUpAll(() async {
    await loadFonts();
  });

  testWidgets('the bell sits in the middle of its circle', (t) async {
    await pumpBar(t, 0);
    final icon = t.getCenter(find.byIcon(Icons.notifications_none));
    final circle = t.getRect(
      find
          .ancestor(
            of: find.byIcon(Icons.notifications_none),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(circle.width, 40);
    expect((icon.dx - circle.center.dx).abs(), lessThan(0.5),
        reason: 'bell is off-centre horizontally');
    expect((icon.dy - circle.center.dy).abs(), lessThan(0.5),
        reason: 'bell is off-centre vertically');
  });

  testWidgets('the count rides the ring, up and right of the bell', (t) async {
    await pumpBar(t, 3);
    final icon = t.getCenter(find.byIcon(Icons.notifications_none));
    final pill = t.getRect(
      find.ancestor(of: find.text('3'), matching: find.byType(Container)).first,
    );
    expect(pill.center.dy, lessThan(icon.dy), reason: 'count must sit above');
    expect(pill.center.dx, greaterThan(icon.dx), reason: 'count must sit right');
    // Clear of the bell: the pill's box must not cover the glyph.
    expect(pill.left, greaterThan(icon.dx), reason: 'count overlaps the bell');
    expect(pill.height, 16, reason: 'count should be small');
  });

  testWidgets('no count when nothing is unread', (t) async {
    await pumpBar(t, 0);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('two digits stay a pill, not a circle', (t) async {
    await pumpBar(t, 12);
    final pill = t.getRect(
      find.ancestor(of: find.text('12'), matching: find.byType(Container)).first,
    );
    expect(pill.width, greaterThan(18), reason: 'two digits must widen the pill');
    expect(pill.height, 16);
  });
}
