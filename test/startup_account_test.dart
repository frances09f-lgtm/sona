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
    'startup opens the paper account with no PIN and no connect UI',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await loadFonts();
      // Headless start: same init path, without the 1s/5s quote timers.
      final app = AppState(fridayHeadless: true);
      await app.init();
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
      expect(find.text('SELL'), findsOneWidget);
      expect(find.textContaining('Paper account not connected'), findsNothing);
      expect(find.text('Connect'), findsNothing);
      // The account is device-local now, so it is open at startup. An order
      // still refuses without a fresh live quote - never a PIN message.
      expect(app.unlocked, isTrue);
      expect(app.balance, 10000.0);
      expect(
        await app.openPaper('buy', .01, null, null),
        isNot(contains('not connected')),
      );
      await t.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final d = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/tmp/oro-no-startup-pin.png')
            .writeAsBytes(d!.buffer.asUint8List());
      });
      expect(find.text('Connect existing paper account'), findsNothing);
    },
  );
}
