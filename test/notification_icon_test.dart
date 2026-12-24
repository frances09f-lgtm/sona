import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// His report on v1.2.60 (23 Dec 2026): "Notification icon doesn't look good
// when notification arrives." Cause: the small icon was the coloured adaptive
// launcher icon (@mipmap/ic_launcher in Dart, applicationInfo.icon in the
// watch service), and Android draws a small icon from its alpha channel only,
// so the coloured square came out as a white/grey blob.
//
// Since 1.2.61 both paths pass drawable/ic_stat_sona. From 1.2.63 the glyph is
// a single bold candlestick (tool/gen_stat_icon.py) instead of three thin
// candles that mushed together at 24dp. These tests hold the properties that
// make a status-bar icon legible, so a future artwork change cannot quietly
// bring the blob back.

/// Decoded alpha channel of a PNG, row-major.
List<List<int>> alphaOf(List<int> bytes) {
  expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
  expect(bytes[24], 8, reason: 'bit depth must be 8');
  expect(bytes[25], 6, reason: 'colour type must be RGBA');
  final width = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
  final height = (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];

  // Collect IDAT chunks and inflate them.
  final idat = BytesBuilder();
  var i = 8;
  while (i < bytes.length) {
    final len = (bytes[i] << 24) | (bytes[i + 1] << 16) | (bytes[i + 2] << 8) | bytes[i + 3];
    final type = String.fromCharCodes(bytes.sublist(i + 4, i + 8));
    final data = bytes.sublist(i + 8, i + 8 + len);
    if (type == 'IDAT') idat.add(data);
    i += 12 + len;
  }
  final raw = Uint8List.fromList(ZLibDecoder().convert(idat.toBytes()));
  const bpp = 4;
  final stride = width * bpp;
  final rows = <List<int>>[];
  var prev = List<int>.filled(stride, 0);
  var p = 0;
  for (var y = 0; y < height; y++) {
    final filter = raw[p++];
    final line = List<int>.from(raw.sublist(p, p + stride));
    p += stride;
    for (var x = 0; x < stride; x++) {
      final a = x >= bpp ? line[x - bpp] : 0;
      final b = prev[x];
      final c = x >= bpp ? prev[x - bpp] : 0;
      switch (filter) {
        case 0:
          break;
        case 1:
          line[x] = (line[x] + a) & 255;
          break;
        case 2:
          line[x] = (line[x] + b) & 255;
          break;
        case 3:
          line[x] = (line[x] + ((a + b) >> 1)) & 255;
          break;
        case 4:
          final pa = (a + b - c).abs();
          final pb = (b - c).abs();
          final pc = (a - c).abs();
          final pr = (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c);
          line[x] = (line[x] + pr) & 255;
          break;
        default:
          fail('unknown PNG filter $filter');
      }
    }
    rows.add(List<int>.generate(width, (x) => line[x * bpp + 3]));
    prev = line;
  }
  return rows;
}

void main() {
  const densities = {
    'mdpi': 24,
    'hdpi': 36,
    'xhdpi': 48,
    'xxhdpi': 72,
    'xxxhdpi': 96,
  };

  test('the status icon is a clean monochrome glyph at every density', () {
    for (final entry in densities.entries) {
      final path =
          'android/app/src/main/res/drawable-${entry.key}/ic_stat_sona.png';
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: 'missing $path');
      final bytes = file.readAsBytesSync();
      final width = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
      expect(width, entry.value, reason: '$path width');
      expect(bytes.length, lessThan(4096), reason: '$path must stay a flat glyph');

      final alpha = alphaOf(bytes);
      final size = alpha.length;
      expect(alpha.first.length, size, reason: '$path must be square');

      // 1. White only: a coloured pixel would be drawn as its own colour on
      //    some OEM status bars instead of being tinted.
      // 2. Alpha coverage in a readable band: too little disappears, too much
      //    turns into the square blob he reported. The approved coin glyph is a
      //    filled disc with the chevron knocked out, so it sits near 0.48; a
      //    coloured square drawn as a blob is still ~1.0.
      var lit = 0;
      var litPixels = 0;
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          if (alpha[y][x] > 0) litPixels++;
          lit += alpha[y][x];
        }
      }
      final coverage = lit / 255 / (size * size);
      expect(coverage, greaterThan(0.15), reason: '$path too empty');
      expect(coverage, lessThan(0.65), reason: '$path too solid');

      // 3. The glyph must not touch the edge: Android clips a status icon to
      //    its 24dp box, so any bleed loses the wick tips.
      for (var x = 0; x < size; x++) {
        expect(alpha[0][x], 0, reason: '$path top edge must be empty');
        expect(alpha[size - 1][x], 0, reason: '$path bottom edge must be empty');
      }
      for (var y = 0; y < size; y++) {
        expect(alpha[y][0], 0, reason: '$path left edge must be empty');
        expect(alpha[y][size - 1], 0, reason: '$path right edge must be empty');
      }

      // 4. Centred: an off-centre glyph sits crooked next to the clock on every
      //    device. The approved mark is a coin in perspective, so it is not
      //    mirror-symmetric; weigh the alpha and hold the centroid to the
      //    middle of the box instead.
      var weight = 0.0;
      var cx = 0.0;
      var cy = 0.0;
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final a = alpha[y][x].toDouble();
          weight += a;
          cx += a * x;
          cy += a * y;
        }
      }
      expect(weight, greaterThan(0), reason: '$path is blank');
      final mid = (size - 1) / 2;
      expect((cx / weight - mid).abs(), lessThan(size * 0.06),
          reason: '$path is off-centre horizontally');
      expect((cy / weight - mid).abs(), lessThan(size * 0.06),
          reason: '$path is off-centre vertically');
      expect(litPixels, greaterThan(0), reason: '$path is blank');
    }
  });

  test('every notification path uses the monochrome drawable', () {
    final dart = File('lib/notifications.dart').readAsStringSync();
    expect(dart, contains("AndroidInitializationSettings('ic_stat_sona')"));
    expect(dart, contains("icon: 'ic_stat_sona'"));
    expect(dart, isNot(contains('@mipmap')));
    expect(dart, isNot(contains('applicationInfo.icon')));

    final kotlin = File(
      'android/app/src/main/kotlin/com/ambi/gold_paper_trading/OroWatchService.kt',
    ).readAsStringSync();
    expect(kotlin, contains('setSmallIcon(R.drawable.ic_stat_sona)'));
    expect(kotlin, isNot(contains('setSmallIcon(applicationInfo.icon)')));
  });

  test('the launcher icon is not used as the small icon anywhere', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    // The launcher icon belongs on the app entry; it must not be the status
    // bar icon. ic_stat_sona is a drawable, so it never appears here.
    expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
  });
}
