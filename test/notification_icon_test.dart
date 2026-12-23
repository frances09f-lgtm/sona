import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// His report on v1.2.60: "The notification icon looks bad when a notification
// arrives." The status-bar icon was the coloured launcher icon; it needs a
// proper monochrome silhouette, set on every notification and channel.
void main() {
  test('a monochrome status icon exists at every density', () {
    for (final (folder, size) in [
      ('mdpi', 24),
      ('hdpi', 36),
      ('xhdpi', 48),
      ('xxhdpi', 72),
      ('xxxhdpi', 96),
    ]) {
      final file = File(
        'android/app/src/main/res/drawable-$folder/ic_stat_sona.png',
      );
      expect(file.existsSync(), isTrue, reason: 'missing $folder icon');
      final bytes = file.readAsBytesSync();
      // PNG magic + 8-bit RGBA colour type: white silhouette on transparency,
      // not a scaled copy of the coloured launcher icon.
      expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(bytes[24], 8, reason: 'bit depth');
      expect(bytes[25], 6, reason: 'colour type must be RGBA');
      expect(bytes.length, lessThan(4096), reason: 'flat monochrome glyph');
      // The stored size lives in IHDR.
      final width = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
      expect(width, size);
    }
  });

  test('the app sets the status icon, not the launcher icon', () {
    final dart = File('lib/notifications.dart').readAsStringSync();
    expect(dart, contains("AndroidInitializationSettings('ic_stat_sona')"));
    expect(dart, contains("icon: 'ic_stat_sona'"));
    expect(dart, isNot(contains("AndroidInitializationSettings('@mipmap")));

    final kotlin = File(
      'android/app/src/main/kotlin/com/ambi/gold_paper_trading/OroWatchService.kt',
    ).readAsStringSync();
    expect(kotlin, contains('setSmallIcon(R.drawable.ic_stat_sona)'));
    expect(kotlin, isNot(contains('setSmallIcon(applicationInfo.icon)')));
  });
}
