import 'package:fl_clash/ui/icons/glyph.dart';
import 'package:fl_clash/ui/icons/glyph_icon.dart';
import 'package:fl_clash/ui/icons/glyph_tones.dart';
import 'package:fl_clash/ui/shape.dart';
import 'package:material_ui/material_ui.dart';

class GlyphBadge extends StatelessWidget {
  const GlyphBadge(this.glyph, {super.key, this.tone, this.size = 30});

  final Glyph glyph;
  final GlyphTone? tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final resolvedTone = tone ?? glyphToneOf(glyph);
    final foreground = glyphToneColor(context, resolvedTone);
    final shape = AppShape.all(
      AppCorner.sm,
    ).copyWith(side: glyphToneBorderSide(context, resolvedTone));
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: glyphToneContainerColor(context, resolvedTone),
            shape: shape,
          ),
          child: Center(
            child: GlyphIcon(
              glyph,
              size: size * 0.6,
              color: foreground,
              fill: 1,
            ),
          ),
        ),
      ),
    );
  }
}
