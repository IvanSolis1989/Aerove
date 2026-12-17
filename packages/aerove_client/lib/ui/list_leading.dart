import 'package:fl_clash/ui/icons/glyph.dart';
import 'package:fl_clash/ui/icons/glyph_badge.dart';
import 'package:fl_clash/ui/icons/glyph_icon.dart';
import 'package:fl_clash/ui/icons/glyph_tones.dart';
import 'package:material_ui/material_ui.dart';

class ListLeadingStyle extends InheritedWidget {
  const ListLeadingStyle({
    super.key,
    required this.toneOf,
    required super.child,
  });

  final GlyphTone Function(Glyph glyph)? toneOf;

  static ListLeadingStyle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ListLeadingStyle>();

  @override
  bool updateShouldNotify(ListLeadingStyle oldWidget) =>
      toneOf != oldWidget.toneOf;
}

Widget? styleListLeading(BuildContext context, Widget? leading) {
  final toneOf = ListLeadingStyle.maybeOf(context)?.toneOf;
  if (toneOf == null || leading is! GlyphIcon) {
    return leading;
  }
  return GlyphBadge(leading.glyph, tone: toneOf(leading.glyph));
}
