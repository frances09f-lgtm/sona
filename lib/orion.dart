import 'package:flutter/material.dart';

/// Orion design tokens — a 1:1 port of the approved preview's CSS
/// (`ui-preview` branch, index.html, 21 Nov 2026: "Sona · UI preview
/// (Orion style)", the one approved with "Good one, Let's build this").
///
/// Colours are the preview's dark theme. Card radii, chip shapes, the
/// floating dock and the pop animation come from the same stylesheet.
class O {
  O._();

  // Palette (preview :root, dark)
  static const bg = Color(0xFF0E0F15);
  static const surface = Color(0xFF171923);
  static const surface2 = Color(0xFF1F2231);
  static const surface3 = Color(0xFF262A3D);
  static const outline = Color(0xFF2C3044);
  static const on = Color(0xFFECEAFD);
  static const onDim = Color(0xFF9A97B8);
  static const primary = Color(0xFF7478F8);
  static const primaryDim = Color(0xFF3D3F8F);
  static const gold = Color(0xFFF5C242);
  static const green = Color(0xFF35D07F);
  static const red = Color(0xFFFF5A6E);

  // Shape (preview --radius-*)
  static const rXl = 32.0;
  static const rL = 24.0;
  static const rM = 18.0;

  static BorderRadius get card => BorderRadius.circular(rXl);
  static BorderRadius get cardSm => BorderRadius.circular(rL);
  static BorderRadius get field => BorderRadius.circular(rM);
  static BorderRadius get pill => BorderRadius.circular(999);

  /// The dock's pop animation (`@keyframes pop` in the preview).
  static const pop = Duration(milliseconds: 450);
  static const popCurve = Cubic(0.34, 1.56, 0.64, 1);
}

/// `.card` in the preview: surface fill, 32px radius, 18px padding.
class OrionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Gradient? gradient;
  final Color? color;
  final Border? border;
  final EdgeInsets margin;
  const OrionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = O.rXl,
    this.gradient,
    this.color,
    this.border,
    this.margin = const EdgeInsets.only(bottom: 12),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? O.surface) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: border,
      ),
      child: child,
    );
  }
}

/// `.lbl` — 11px uppercase, letterspaced, dim.
class OrionLabel extends StatelessWidget {
  final String text;
  final Color? color;
  const OrionLabel(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
          color: color ?? O.onDim,
        ),
      );
}

/// `.chip` variants.
enum OrionChipKind { plain, violet, gold, green, red }

class OrionChip extends StatelessWidget {
  final String text;
  final OrionChipKind kind;
  const OrionChip(this.text, {super.key, this.kind = OrionChipKind.plain});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      OrionChipKind.violet => (O.primary.withValues(alpha: 0.16), O.primary),
      OrionChipKind.gold => (O.gold.withValues(alpha: 0.15), O.gold),
      OrionChipKind.green => (O.green.withValues(alpha: 0.14), O.green),
      OrionChipKind.red => (O.red.withValues(alpha: 0.14), O.red),
      OrionChipKind.plain => (O.surface2, O.onDim),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: O.pill),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

/// The floating dock from the preview: translucent surface pill, one primary
/// highlight that slides to the active item, the active icon a touch larger and
/// lifted, and its label fading in. His ask, 24 Dec 2026: "Add animations to the
/// bar at bottom" - quick, ease-out, no bounce, and nothing about the dock's
/// size, colours or layout moves.
class OrionDock extends StatelessWidget {
  final List<(IconData, String)> items;
  final int selected;
  final ValueChanged<int> onTap;
  final Map<int, int> badges;

  /// Quick and native-feeling, ease-out, no bounce.
  static const Duration motion = Duration(milliseconds: 190);
  static const Curve motionCurve = Curves.easeOutCubic;

  const OrionDock({
    super.key,
    required this.items,
    required this.selected,
    required this.onTap,
    this.badges = const {},
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: O.surface.withValues(alpha: 0.88),
          borderRadius: O.pill,
          border: Border.all(color: O.outline),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8)),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth / items.length;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // One highlight for the whole dock: it travels to the active item.
                AnimatedPositioned(
                  key: const ValueKey('dock-highlight'),
                  duration: motion,
                  curve: motionCurve,
                  left: itemWidth * selected,
                  top: 0,
                  bottom: 0,
                  width: itemWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: O.primary,
                      borderRadius: O.pill,
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x667478F8),
                          blurRadius: 14,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: GestureDetector(
                          key: ValueKey('dock-item-$i'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onTap(i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedScale(
                                  duration: motion,
                                  curve: motionCurve,
                                  scale: selected == i ? 1.10 : 1.0,
                                  child: AnimatedSlide(
                                    duration: motion,
                                    curve: motionCurve,
                                    offset: Offset(0, selected == i ? -0.10 : 0),
                                    child: Badge(
                                      isLabelVisible: (badges[i] ?? 0) > 0,
                                      backgroundColor: O.red,
                                      label: Text('${badges[i]}'),
                                      child: Icon(
                                        items[i].$1,
                                        size: 21,
                                        color: selected == i ? Colors.white : O.onDim,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                AnimatedOpacity(
                                  duration: motion,
                                  curve: motionCurve,
                                  opacity: selected == i ? 1 : 0.72,
                                  child: AnimatedDefaultTextStyle(
                                    duration: motion,
                                    curve: motionCurve,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: selected == i ? Colors.white : O.onDim,
                                    ),
                                    child: Text(items[i].$2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
