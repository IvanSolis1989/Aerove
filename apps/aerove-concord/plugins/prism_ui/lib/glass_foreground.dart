import 'package:emoji_regex/emoji_regex.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/theme_data.dart';

abstract final class GlassForeground {
  static final _emoji = emojiRegex();

  static bool _sameRgb(Color a, Color b) =>
      a.r == b.r && a.g == b.g && a.b == b.b;

  static bool enabledOf(BuildContext context) =>
      LiquidGlassScope.foregroundOf(context) &&
      MediaQuery.maybeHighContrastOf(context) != true;

  static bool isAccent(ColorScheme scheme, Color color) =>
      _sameRgb(color, scheme.primary) ||
      _sameRgb(color, scheme.secondary) ||
      _sameRgb(color, scheme.tertiary) ||
      _sameRgb(color, scheme.inversePrimary);

  static bool colorsInk(
    BuildContext context,
    Color color, {
    bool icon = false,
  }) {
    if (!enabledOf(context) || color.a == 0) {
      return false;
    }
    final colors = Theme.of(context).colorScheme;
    if (_sameRgb(color, colors.error) ||
        _sameRgb(color, colors.onErrorContainer)) {
      return false;
    }
    return _sameRgb(color, colors.onSurface) ||
        _sameRgb(color, colors.onSurfaceVariant) ||
        _sameRgb(color, colors.onPrimary) ||
        _sameRgb(color, colors.onPrimaryContainer) ||
        _sameRgb(color, colors.onSecondaryContainer) ||
        _sameRgb(color, colors.onTertiaryContainer) ||
        _sameRgb(color, colors.onInverseSurface) ||
        isAccent(colors, color) ||
        HSVColor.fromColor(color).saturation < 0.20;
  }

  static Iterable<Match> emojiMatches(String text) => _emoji.allMatches(text);

  static Color iconColorOf(BuildContext context, Color color, double opacity) =>
      color.withValues(alpha: color.a * opacity);

  /// Returns the one foreground color that can be sampled for this text.
  static Color? textSource(
    BuildContext context,
    TextStyle style, {
    String? text,
    InlineSpan? span,
  }) {
    final color = baseTextSource(context, style);
    if (color == null || !_plainSpan(context, span, color) || _hasEmoji(text)) {
      return null;
    }
    return color;
  }

  static Color? baseTextSource(BuildContext context, TextStyle style) {
    if (style.foreground != null ||
        style.background != null ||
        style.backgroundColor != null) {
      return null;
    }
    final color = style.color ?? Theme.of(context).colorScheme.onSurface;
    return colorsInk(context, color) ? color : null;
  }

  static bool _hasEmoji(String? text) {
    if (text == null) return false;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) > 0x7F) return _emoji.hasMatch(text);
    }
    return false;
  }

  static bool _plainSpan(BuildContext context, InlineSpan? span, Color source) {
    if (span == null) {
      return true;
    }
    if (span is! TextSpan ||
        span.style?.foreground != null ||
        span.style?.background != null ||
        span.style?.backgroundColor != null ||
        _hasEmoji(span.text)) {
      return false;
    }
    final color = span.style?.color;
    if (color != null && color != source && !colorsInk(context, color)) {
      return false;
    }
    return span.children?.every(
          (child) => _plainSpan(context, child, source),
        ) ??
        true;
  }
}
