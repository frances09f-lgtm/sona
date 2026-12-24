import 'package:flutter/widgets.dart';

/// Sona's app-wide text scale.
///
/// His ask, 24 Dec 2026: all the text in Sona a bit smaller, consistently, with
/// the largest text coming down more than the small grey labels so the hierarchy
/// still reads and nothing becomes unreadable at arm's length.
///
/// One scaler at the root does the whole app: every TextStyle, theme style and
/// default style goes through it, so no screen is left out and no layout gets a
/// hand-edited font size. The system's own text-size setting is kept and scaled
/// on top, so accessibility settings still work.
///
///   fontSize 12 and below  -> 9% smaller  (small grey labels, chips)
///   fontSize 16 and above  -> 21% smaller (titles, body text, numbers)
///   in between             -> linear blend
///
/// His follow-ups the same day: 30% down was too small, so the numbers, titles
/// and body text come back up to 21% down and the small grey labels to 9% down.
/// Same hierarchy, a little more air - not back to the original size.
class SonaTextScale extends TextScaler {
  const SonaTextScale(this.base);

  /// The scale the platform asked for, applied first.
  final TextScaler base;

  static const double smallFrom = 12;
  static const double bodyFrom = 16;
  static const double largeFrom = 26;
  static const double smallFactor = 0.91;
  static const double bodyFactor = 0.79;
  static const double largeFactor = 0.79;

  /// The factor Sona applies to a font size, before the system scale.
  static double factorFor(double fontSize) {
    if (!fontSize.isFinite || fontSize <= 0) return 1;
    if (fontSize <= smallFrom) return smallFactor;
    if (fontSize >= largeFrom) return largeFactor;
    if (fontSize <= bodyFrom) {
      final t = (fontSize - smallFrom) / (bodyFrom - smallFrom);
      return smallFactor + (bodyFactor - smallFactor) * t;
    }
    final t = (fontSize - bodyFrom) / (largeFrom - bodyFrom);
    return bodyFactor + (largeFactor - bodyFactor) * t;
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
