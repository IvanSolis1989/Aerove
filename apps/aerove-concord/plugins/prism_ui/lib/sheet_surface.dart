import 'package:flutter/widgets.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/theme_data.dart';

/// Supplies one surface to the whole sheet, including its nested pages.
class SheetSurface extends StatelessWidget {
  const SheetSurface({
    super.key,
    required this.color,
    required this.shape,
    this.occludesGlass = false,
    required this.child,
  });

  final Color color;

  /// Null when the snap viewport paints the pane in its moving outline.
  final ShapeBorder? shape;
  final bool occludesGlass;
  final Widget child;

  static LiquidGlassStyle? styleOf(BuildContext context, Color color) {
    if (!LiquidGlassScope.of(context) || MediaQuery.highContrastOf(context)) {
      return null;
    }
    return LiquidGlassStyle.regular(
      ColorScheme.of(context),
    ).copyWith(tint: LiquidGlassScope.surfaceColorOf(context, color), blur: 16);
  }

  @override
  Widget build(BuildContext context) {
    final style = styleOf(context, color);
    final shape = this.shape;
    final paintPane =
        style != null && shape != null && !GlassSurfaceScope.of(context);
    Widget content = child;
    if (paintPane) {
      content = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: LiquidGlass(
                style: style,
                clipper: ShapeBorderClipper(
                  shape: shape,
                  textDirection: Directionality.of(context),
                ),
              ),
            ),
          ),
          content,
        ],
      );
    }
    if (style != null) {
      content = Theme(
        data: Theme.of(
          context,
        ).copyWith(scaffoldBackgroundColor: Colors.transparent),
        child: GlassSurfaceScope(child: content),
      );
    }
    final surface = Surface(
      color: style != null ? Colors.transparent : color,
      shape: shape,
      clipBehavior: shape == null ? Clip.none : Clip.antiAlias,
      child: content,
    );
    if (!paintPane) {
      return surface;
    }
    return LiquidGlassBody(
      child: occludesGlass
          ? LiquidGlassOcclusion(shape: shape, child: surface)
          : surface,
    );
  }
}
