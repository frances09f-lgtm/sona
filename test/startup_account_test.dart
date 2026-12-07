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
    'startup opens trade with no PIN or connect UI and account writes fail honestly',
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
      expect(find.text('SELL'), findsOneWidget);
      expect(find.textContaining('Paper account not connected'), findsNothing);
      expect(find.text('Connect'), findsNothing);
      expect(
        await app.openPaper('buy', .01, null, null),
        contains('not connected'),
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
