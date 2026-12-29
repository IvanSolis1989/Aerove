import 'package:flutter/widgets.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/foreground_ink.dart';
import 'package:prism_ui/glass_foreground.dart';
import 'package:prism_ui/icons/glyph_painter.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/list_leading_space.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/metrics.dart';
import 'package:prism_ui/shape.dart';

class SelectionCheck extends StatelessWidget implements ListLeadingSpace {
  const SelectionCheck({super.key, this.visible = true});

  static const size = 24.0;

  /// Off, it stands as an empty box, so rows leading with it line up.
  final bool visible;

  @override
  ListLeadingFit leadingFitIn(BuildContext context) =>
      ListLeadingFit.ink(listLeadingGlyphInkInset * size / Glyph.size);

  @override
  Widget build(BuildContext context) {
    if (!visible) {
      return const SizedBox.square(dimension: size);
    }
    return GlyphIcon(
      Glyphs.check,
      size: size,
      fill: 1,
      color: context.colorScheme.primary,
    );
  }
}

class SelectionBadge extends StatelessWidget {
  const SelectionBadge({
    super.key,
    this.size = 22,
    this.glyph = Glyphs.check,
    this.tonal = false,
  });

  final double size;
  final Glyph glyph;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground = colorScheme.onSurface;
    if (LiquidGlassScope.of(context) &&
        GlassForeground.colorsInk(context, foreground, icon: true)) {
      return GlassInk(
        source: foreground,
        role: GlassInkRole.icon,
        child: CustomPaint(
          size: Size.square(size),
          painter: _SelectionBadgePainter(
            glyph: glyph,
            color: foreground,
            tonal: tonal,
          ),
        ),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: AppShape.circle,
          color: tonal
              ? colorScheme.primary.withValues(alpha: 0.14)
              : colorScheme.primary,
        ),
        child: Center(
          child: GlyphIcon(
            glyph,
            size: size - 6,
            fill: 1,
            color: tonal ? colorScheme.primary : colorScheme.onPrimary,
          ),
        ),
      ),
    );
  }
}

class _SelectionBadgePainter extends CustomPainter {
  const _SelectionBadgePainter({
    required this.glyph,
    required this.color,
    required this.tonal,
  });

  final Glyph glyph;
  final Color color;
  final bool tonal;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawCircle(
      bounds.center,
      size.shortestSide / 2,
      Paint()..color = tonal ? color.withValues(alpha: 0.14) : color,
    );
    canvas.saveLayer(
      bounds,
      Paint()..blendMode = tonal ? BlendMode.srcOver : BlendMode.dstOut,
    );
    canvas.translate(3, 3);
    GlyphPainter(
      glyph: glyph,
      fill: 1,
      color: color,
    ).paint(canvas, Size(size.width - 6, size.height - 6));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SelectionBadgePainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.color != color ||
      oldDelegate.tonal != tonal;
}
