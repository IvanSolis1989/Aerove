import 'package:fl_clash/ui/foreground_ink.dart';
import 'package:fl_clash/ui/glass_foreground.dart';
import 'package:fl_clash/ui/icons/glyph.dart';
import 'package:fl_clash/ui/icons/glyph_painter.dart';
import 'package:fl_clash/ui/icons/glyph_tones.dart';
import 'package:material_ui/material_ui.dart';

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(
    this.glyph, {
    super.key,
    this.fill,
    this.size,
    this.color,
    this.tone,
  });

  final Glyph glyph;
  final double? fill;
  final double? size;
  final Color? color;
  final GlyphTone? tone;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final color =
        this.color ??
        (tone != null ? glyphToneColor(context, tone!) : iconTheme.color!);
    final opacity = iconTheme.opacity ?? 1;
    final side = size ?? iconTheme.size ?? Glyph.size;
    final resolved = GlassForeground.iconColorOf(context, color, opacity);
    final icon = GlassInk(
      source: resolved,
      role: GlassInkRole.icon,
      child: SizedBox.square(
        dimension: side,
        child: Center(
          child: CustomPaint(
            size: Size.square(side),
            painter: GlyphPainter(
              glyph: glyph,
              fill: fill ?? iconTheme.fill ?? 0,
              color: resolved,
            ),
          ),
        ),
      ),
    );
    if (glyph.matchTextDirection &&
        Directionality.of(context) == TextDirection.rtl) {
      return Transform.flip(flipX: true, child: icon);
    }
    return icon;
  }
}
