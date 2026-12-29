import 'dart:ui' show ImageFilter;

import 'package:aerove_concord/enum/enum.dart';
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
            ? LiquidGlassMode.ultra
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

  static final _frost = ImageFilter.blur(sigmaX: 12, sigmaY: 12);

  final ShapeBorder shape;
  final Color color;
  final Widget child;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final material = AeroAppearance.materialOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = color.withValues(alpha: dark ? 0.36 : 0.26);
    final clipper = ShapeBorderClipper(
      shape: shape,
      textDirection: Directionality.of(context),
    );
    final content = clipBehavior == Clip.none
        ? child
        : ClipPath(clipper: clipper, clipBehavior: clipBehavior, child: child);
    final radius = switch (shape) {
      RoundedSuperellipseBorder(:final borderRadius) => borderRadius,
      RoundedRectangleBorder(:final borderRadius) => borderRadius,
      CircleBorder() => AppRadius.full,
      _ => AppRadius.none,
    };
    return switch (material) {
      LiquidGlassMode.none => DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: shape),
        child: content,
      ),
      LiquidGlassMode.standard => Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ClipPath(
                clipper: clipper,
                child: BackdropFilter(
                  filter: _frost,
                  child: ColoredBox(color: tint),
                ),
              ),
            ),
          ),
          content,
        ],
      ),
      LiquidGlassMode.ultra => LiquidGlass(
        borderRadius: radius.resolve(Directionality.of(context)),
        style: LiquidGlassStyle.tinted(context.colorScheme, tint),
        child: content,
      ),
    };
  }
}
