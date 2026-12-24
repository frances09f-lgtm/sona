import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/main.dart';
import 'package:sona/orion.dart';

import 'screens_test.dart' show loadFonts;

// His ask, 24 Dec 2026: "Add animations to the bar at bottom". The highlight
// slides to the tab that was tapped, the icon lifts and grows a little, the
// label fades in, and none of it moves the dock or the layout.
void main() {
  setUpAll(() async {
    await loadFonts();
  });

  const items = <(IconData, String)>[
    (Icons.home_outlined, 'Home'),
    (Icons.insert_chart_outlined, 'Markets'),
    (Icons.candlestick_chart_outlined, 'Trade'),
    (Icons.work_outline, 'Portfolio'),
    (Icons.grid_view, 'More'),
  ];

  Future<void> pumpDock(
    WidgetTester t,
    int selected, {
    int open = 0,
    void Function(int)? onTap,
  }) async {
    t.view.physicalSize = const Size(412 * 2, 140 * 2);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    var current = selected;
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          backgroundColor: O.bg,
          body: const SizedBox(),
          bottomNavigationBar: StatefulBuilder(
            builder: (context, setState) => OrionDock(
              items: items,
              selected: current,
              badges: {3: open},
              onTap: (i) {
                setState(() => current = i);
                onTap?.call(i);
              },
            ),
          ),
        ),
      ),
    );
    await t.pump();
  }

  testWidgets('the dock keeps its size and place when another tab is selected',
      (t) async {
    await pumpDock(t, 0);
    final before = t.getRect(find.byType(OrionDock));
    final itemBefore = t.getRect(find.byKey(const ValueKey('dock-item-0')));
    await t.tap(find.byKey(const ValueKey('dock-item-2')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 240));
    expect(t.getRect(find.byType(OrionDock)), before);
    expect(t.getRect(find.byKey(const ValueKey('dock-item-0'))), itemBefore);
  });

  testWidgets('the highlight travels to the tab that was tapped', (t) async {
    await pumpDock(t, 0);
    final start = t.getRect(find.byKey(const ValueKey('dock-highlight')));
    await t.tap(find.byKey(const ValueKey('dock-item-2')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 70));
    final mid = t.getRect(find.byKey(const ValueKey('dock-highlight')));
    await t.pump(const Duration(milliseconds: 220));
    final end = t.getRect(find.byKey(const ValueKey('dock-highlight')));
    expect(mid.left, greaterThan(start.left), reason: 'it should move at once');
    expect(mid.left, lessThan(end.left), reason: 'it should still be travelling');
    expect(end.left, closeTo(start.left + start.width * 2, 1.0));
    expect(end.width, closeTo(start.width, 0.5));
  });

  testWidgets('the selected icon grows and lifts, the others do not',
      (t) async {
    await pumpDock(t, 0);
    await t.tap(find.byKey(const ValueKey('dock-item-2')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 240));

    AnimatedScale scaleOf(IconData icon) => t.widget<AnimatedScale>(
          find
              .ancestor(
                of: find.byIcon(icon),
                matching: find.byType(AnimatedScale),
              )
              .first,
        );
    AnimatedSlide liftOf(IconData icon) => t.widget<AnimatedSlide>(
          find
              .ancestor(
                of: find.byIcon(icon),
                matching: find.byType(AnimatedSlide),
              )
              .first,
        );

    expect(scaleOf(Icons.candlestick_chart_outlined).scale, greaterThan(1.0));
    expect(scaleOf(Icons.home_outlined).scale, 1.0);
    expect(liftOf(Icons.candlestick_chart_outlined).offset.dy, lessThan(0));
    expect(liftOf(Icons.home_outlined).offset.dy, 0);
  });

  testWidgets('the label of the selected tab is fully faded in', (t) async {
    await pumpDock(t, 0);
    await t.tap(find.byKey(const ValueKey('dock-item-2')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 240));

    AnimatedOpacity fadeOf(String label) => t.widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.text(label),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        );

    expect(fadeOf('Trade').opacity, 1.0);
    expect(fadeOf('Home').opacity, lessThan(1.0));
  });

  test('the motion is quick and ease-out, with no bounce', () {
    expect(OrionDock.motion.inMilliseconds, inInclusiveRange(150, 250));
    expect(
      OrionDock.motionCurve.toString(),
      Curves.easeOutCubic.toString(),
    );
  });
}
