import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sona/main.dart';

import 'screens_test.dart' show loadFonts;

/// His decision on 7 Dec 2026: "Just remove pin option completely". The
/// paper account is device-local, so the app opens straight to the
/// dashboard - on a cold start, with an old PIN still stored, and after
/// coming back from the background.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<AppState> readyApp() async {
    final prefs = await SharedPreferences.getInstance();
    final app = AppState();
    app.prefs = prefs;
    app.unlocked = true;
    await app.activateDemoAccount();
    return app;
  }

  test('there is no lock state and no PIN left on the device', () async {
    SharedPreferences.setMockInitialValues({'tj_pin': '1234'});
    final prefs = await SharedPreferences.getInstance();
    // A fresh state is open by construction: the field defaults to true and
    // nothing in the app may set it false again.
    expect(AppState().unlocked, isTrue);
    expect(prefs.getString('tj_pin'), '1234');
    await AppState.clearLegacyPin(prefs);
    expect(prefs.getString('tj_pin'), isNull);
  });

  testWidgets('cold start shows the dashboard, no lock UI', (t) async {
    SharedPreferences.setMockInitialValues({});
    await loadFonts();
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final app = await readyApp();
    addTearDown(app.dispose);
    await t.pumpWidget(MaterialApp(home: Root(testApp: app)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Trade'), findsOneWidget);
    expect(find.textContaining('PIN'), findsNothing);
    expect(find.textContaining('Unlock'), findsNothing);
    expect(find.textContaining('Password'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('backgrounding and returning never locks the app', (t) async {
    SharedPreferences.setMockInitialValues({});
    await loadFonts();
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final app = await readyApp();
    addTearDown(app.dispose);
    await t.pumpWidget(MaterialApp(home: Root(testApp: app)));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(app.unlocked, isTrue);
    expect(find.text('Home'), findsOneWidget);
    expect(find.textContaining('PIN'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
