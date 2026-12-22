import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'screens_test.dart' show loadFonts;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/main.dart';

void main() {
  testWidgets(
    'startup opens Home with no PIN or connect UI, account writes fail honestly',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await loadFonts();
      final app = AppState();
      final key = GlobalKey();
      await t.binding.setSurfaceSize(const Size(412, 915));
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            home: Root(testApp: app),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Enter your PIN'), findsNothing);
      expect(find.text('PIN'), findsNothing);
      expect(find.text('Connect'), findsNothing);
      expect(find.text('Connect existing paper account'), findsNothing);
      expect(find.textContaining('Paper account not connected'), findsNothing);
      expect(
        find.textContaining('Connecting saved paper account'),
        findsNothing,
      );
      expect(find.byType(TextField), findsNothing);
      // XM360 shell opens on Home; Trade is one tap away.
      expect(find.text('Home'), findsWidgets); // bottom nav label
      expect(find.text('Sona'), findsWidgets); // top header title
      await t.tap(find.text('Trade'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('SELL'), findsOneWidget);
      expect(find.text('Connect'), findsNothing);
      expect(find.textContaining('Paper account not connected'), findsNothing);
      // The paper account is device-local (no PIN, no server): an order is
      // never refused for being "not connected". It is refused only for a
      // real reason - here the gold market is shut for the weekend.
      final refusal = await app.openPaper('buy', .01, null, null);
      expect(refusal, isNot(contains('not connected')));
      // Only real reasons: market shut, or no fresh live price in a
      // headless test (there is no quote feed here). Never 'not connected'.
      expect(refusal,
          anyOf(isNull, contains('closed'), contains('market'), contains('price')));
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final d = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/tmp/oro-no-startup-pin.png')
            .writeAsBytes(d!.buffer.asUint8List());
      });
    },
  );
}
