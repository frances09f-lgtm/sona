// Capture-only entrypoint (never part of the shipped app).
//
// CI builds this with `--target=tool/notif_probe.dart` and installs it on an
// emulator to photograph what Sona's notifications really look like: the same
// `initNotifications` + `showForegroundNotification` funnel the app uses for a
// TP/SL hit, and the same `claimCloseNotification` dedupe gate, so the small
// icon, channel, wording and one-close-one-notification rule are the shipped
// ones. The only difference from the app is what asks for the notification.
//
// Sequence, all printed to logcat under the "sona-probe" tag:
//   1. claim trade probe-1 for a TP close  -> expected true, posts "Take Profit"
//   2. claim the same close again (worker) -> expected false, posts nothing
//   3. claim trade probe-2 for an SL close -> expected true, posts "Stop Loss Hit"
// So the shade must hold exactly two notifications, not three.
//
// Usage: flutter build apk --release --target=tool/notif_probe.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/notification_log.dart';
import '../lib/notifications.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotifications();
  runApp(const _ProbeApp());
  Timer(const Duration(seconds: 8), _runProbe);
}

Future<void> _runProbe() async {
  final prefs = await SharedPreferences.getInstance();

  // 1. The app sees the take-profit hit while it is open.
  final first = await claimCloseNotification(prefs, 'probe-1', 'TP hit');
  debugPrint('sona-probe claim1=$first');
  if (first) {
    await showForegroundNotification(
      'Take Profit',
      closeNotificationText(
        direction: 'Buy',
        qty: 'x1.00',
        fill: 3650.73,
        pnl: 5.17,
        reason: 'TP hit',
      ),
    );
  }

  // 2. Five seconds later the background worker finds the same close.
  await Future.delayed(const Duration(seconds: 5));
  final second = await claimCloseNotification(
    prefs,
    'probe-1',
    'TP hit',
    guard: Duration.zero,
  );
  debugPrint('sona-probe claim2=$second (must be false)');
  if (second) {
    await showForegroundNotification(
      'Take Profit',
      closeNotificationText(
        direction: 'Buy',
        qty: 'x1.00',
        fill: 3650.73,
        pnl: 5.17,
        reason: 'TP hit',
      ),
    );
  }

  // 3. A different trade's stop-loss close must still notify.
  await Future.delayed(const Duration(seconds: 3));
  final third = await claimCloseNotification(prefs, 'probe-2', 'SL hit');
  debugPrint('sona-probe claim3=$third (must be true)');
  if (third) {
    await showForegroundNotification(
      'Stop Loss Hit',
      closeNotificationText(
        direction: 'Sell',
        qty: 'x1.00',
        fill: 3644.11,
        pnl: -6.62,
        reason: 'SL hit',
      ),
    );
  }
  final log = NotificationLog.read(prefs);
  debugPrint('sona-probe in-app log entries=${log.length} '
      'titles=${log.map((e) => e.title).join('|')}');
  debugPrint('sona-probe done');
}

class _ProbeApp extends StatelessWidget {
  const _ProbeApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            'Sona notification probe',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ),
    );
  }
}
