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
    if (!enabledOf(context) || color.a < 0.70) {
      return false;
    }
    final colors = Theme.of(context).colorScheme;
    if (!icon &&
        !LiquidGlassScope.of(context) &&
        _sameRgb(color, colors.onPrimary)) {
      return false;
    }
    if (_sameRgb(color, colors.error) ||
        _sameRgb(color, colors.onErrorContainer)) {
      return false;
    }
    return _sameRgb(color, colors.onSurface) ||
        _sameRgb(color, colors.onSurfaceVariant) ||
        isAccent(colors, color) ||
        HSVColor.fromColor(color).saturation < 0.20;
  }

  static Color? solidBackgroundOf(BuildContext context, Color source) {
    final colors = Theme.of(context).colorScheme;
    return !LiquidGlassScope.of(context) && _sameRgb(source, colors.onPrimary)
        ? colors.primary
        : null;
  }

  static Color iconColorOf(BuildContext context, Color color, double opacity) =>
      color.withValues(alpha: color.a * opacity);

  /// Returns the one foreground color that can be sampled for this text.
  static Color? textSource(
    BuildContext context,
    TextStyle style, {
    String? text,
    InlineSpan? span,
  }) {
    if (style.foreground != null ||
        style.background != null ||
        style.backgroundColor != null) {
      return null;
    }
    final color = style.color ?? Theme.of(context).colorScheme.onSurface;
    if (!colorsInk(context, color) ||
        !_plainSpan(span, color) ||
        _emoji.hasMatch(text ?? span?.toPlainText() ?? '')) {
      return null;
    }
    return color;
  }

  static bool _plainSpan(InlineSpan? span, Color source) {
    if (span == null) {
      return true;
    }
    if (span is! TextSpan ||
        span.style?.foreground != null ||
        span.style?.background != null ||
        span.style?.backgroundColor != null) {
      return false;
    }
    final color = span.style?.color;
    if (color != null && color != source) {
      return false;
    }
    return span.children?.every((child) => _plainSpan(child, source)) ?? true;
  }
}
