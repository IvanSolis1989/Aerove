import 'package:aerove_concord/common/surface_material.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// Resolves the material for app surfaces independently of the wallpaper.
class AeroAppearance extends InheritedWidget {
  const AeroAppearance({
    super.key,
    required this.material,
    required super.child,
  });

  final LiquidGlassMode material;

  static LiquidGlassMode materialOf(BuildContext context) {
    if (MediaQuery.maybeHighContrastOf(context) ?? false) {
      return LiquidGlassMode.none;
    }
    return context
            .dependOnInheritedWidgetOfExactType<AeroAppearance>()
            ?.material ??
        (LiquidGlassScope.of(context)
            ? switch (LiquidGlassScope.qualityOf(context)) {
                LiquidGlassQuality.standard => LiquidGlassMode.standard,
                LiquidGlassQuality.ultra => LiquidGlassMode.ultra,
              }
            : LiquidGlassMode.none);
  }

  @override
  bool updateShouldNotify(AeroAppearance oldWidget) =>
      material != oldWidget.material;
}

/// Owns the pane behind app content. A frosted pane only blurs and tints;
/// the clear pane uses Prism's optical capture and refraction shader.
class AeroSurface extends StatelessWidget {
  const AeroSurface({
    super.key,
    required this.shape,
    required this.color,
    required this.child,
    this.clipBehavior = Clip.none,
  });

  final ShapeBorder shape;
  final Color color;
  final Widget child;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final material = AeroAppearance.materialOf(context);
    final clipper = ShapeBorderClipper(
      shape: shape,
      textDirection: Directionality.of(context),
    );
    final content = clipBehavior == Clip.none
        ? child
        : ClipPath(clipper: clipper, clipBehavior: clipBehavior, child: child);
    return switch (material) {
      LiquidGlassMode.none => DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: shape),
        child: content,
      ),
      LiquidGlassMode.standard || LiquidGlassMode.ultra => LiquidGlass(
        style: LiquidGlassStyle.card(context),
        clipper: clipper,
        child: content,
      ),
    };
  }
}
