import 'package:flutter/widgets.dart';

/// Sona's app-wide text scale.
///
/// His ask, 24 Dec 2026: all the text in Sona a bit smaller, consistently,
/// with the largest text coming down more than the small grey labels so the
/// hierarchy still reads and nothing becomes unreadable at arm's length.
///
/// One scaler at the root does the whole app: every TextStyle, theme style
/// and default style goes through it, so no screen is left out and no
/// layout gets a hand-edited font size. The system's own text-size setting
/// is kept and scaled on top, so accessibility settings still work.
///
///   fontSize 12 and below  -> 6% smaller  (small grey labels, chips)
///   fontSize 26 and above  -> 15% smaller (hero numbers, big prices)
///   in between             -> linear blend
class SonaTextScale extends TextScaler {
  const SonaTextScale(this.base);

  /// The scale the platform asked for, applied first.
  final TextScaler base;

  static const double smallFrom = 12;
  static const double largeFrom = 26;
  static const double smallFactor = 0.94;
  static const double largeFactor = 0.85;

  /// The factor Sona applies to a font size, before the system scale.
  static double factorFor(double fontSize) {
    if (!fontSize.isFinite || fontSize <= 0) return 1;
    final t = ((fontSize - smallFrom) / (largeFrom - smallFrom)).clamp(
      0.0,
      1.0,
    );
    return smallFactor + (largeFactor - smallFactor) * t;
  }

  @override
  double scale(double fontSize) {
    final scaled = base.scale(fontSize);
    if (!fontSize.isFinite || fontSize <= 0) return scaled;
    return scaled * factorFor(fontSize);
  }

  @override
  @Deprecated(
    'Use of textScaleFactor was deprecated in preparation for the upcoming '
    'nonlinear text scaling support.',
  )
  double get textScaleFactor => factorFor(14) * base.textScaleFactor;

  @override
  bool operator ==(Object other) =>
      other is SonaTextScale && other.base == base;

  @override
  int get hashCode => base.hashCode;

  @override
  String toString() => 'SonaTextScale($base)';
}
