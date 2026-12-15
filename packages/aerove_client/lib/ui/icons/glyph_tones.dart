import 'dart:math' as math;

import 'package:fl_clash/ui/color.dart';
import 'package:fl_clash/ui/icons/app_glyphs.dart';
import 'package:fl_clash/ui/icons/glyph.dart';
import 'package:material_ui/material_ui.dart';

enum GlyphTone { connection, data, settings, system }

final _glyphTones = <Glyph, GlyphTone>{
  AppGlyphs.dataUsage: GlyphTone.data,
  AppGlyphs.backupRestore: GlyphTone.data,
  AppGlyphs.resources: GlyphTone.data,
  AppGlyphs.photos: GlyphTone.data,
  AppGlyphs.puzzle: GlyphTone.data,
  AppGlyphs.account: GlyphTone.data,
  AppGlyphs.cloudDownload: GlyphTone.data,
  AppGlyphs.paintbrush: GlyphTone.settings,
  AppGlyphs.language: GlyphTone.settings,
  AppGlyphs.keyboard: GlyphTone.settings,
  AppGlyphs.rules: GlyphTone.settings,
  AppGlyphs.filter: GlyphTone.settings,
  AppGlyphs.sliders: GlyphTone.settings,
  AppGlyphs.settings: GlyphTone.settings,
  AppGlyphs.cpu: GlyphTone.settings,
  AppGlyphs.layers: GlyphTone.settings,
  AppGlyphs.eye: GlyphTone.settings,
  AppGlyphs.logs: GlyphTone.system,
  AppGlyphs.gavel: GlyphTone.system,
  AppGlyphs.info: GlyphTone.system,
  AppGlyphs.code: GlyphTone.system,
  AppGlyphs.lockOpen: GlyphTone.system,
  AppGlyphs.close: GlyphTone.system,
  AppGlyphs.clock: GlyphTone.system,
  AppGlyphs.block: GlyphTone.system,
  AppGlyphs.eyeOff: GlyphTone.system,
  AppGlyphs.devices: GlyphTone.system,
  AppGlyphs.autoCheckUpdate: GlyphTone.system,
  AppGlyphs.updateChannel: GlyphTone.system,
};

GlyphTone glyphToneOf(Glyph glyph) =>
    _glyphTones[glyph] ?? GlyphTone.connection;

Color _baseToneColor(ColorScheme scheme, GlyphTone tone) => switch (tone) {
  GlyphTone.connection => scheme.primary,
  GlyphTone.data => scheme.success,
  GlyphTone.settings => scheme.tertiary,
  GlyphTone.system => scheme.onSurfaceVariant,
};

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

Color _withContrast(Color color, Color background, double minimum) {
  if (_contrast(color, background) >= minimum) {
    return color;
  }
  final target = background.computeLuminance() > 0.5
      ? Colors.black
      : Colors.white;
  var low = 0.0;
  var high = 1.0;
  var result = target;
  for (var step = 0; step < 16; step++) {
    final middle = (low + high) / 2;
    final candidate = Color.lerp(color, target, middle)!;
    if (_contrast(candidate, background) >= minimum) {
      result = candidate;
      high = middle;
    } else {
      low = middle;
    }
  }
  return result;
}

Color glyphToneColor(BuildContext context, GlyphTone tone) {
  final scheme = Theme.of(context).colorScheme;
  final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
  final background = scheme.surfaceContainer;
  final base = _baseToneColor(scheme, tone);
  return _withContrast(base, background, highContrast ? 7 : 4.5);
}

Color glyphToneContainerColor(BuildContext context, GlyphTone tone) {
  final scheme = Theme.of(context).colorScheme;
  final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
  if (highContrast) {
    return scheme.surface;
  }
  final alpha = scheme.brightness == Brightness.dark ? 0.24 : 0.12;
  return Color.alphaBlend(
    glyphToneColor(context, tone).withValues(alpha: alpha),
    scheme.surfaceContainerHigh,
  );
}

BorderSide glyphToneBorderSide(BuildContext context, GlyphTone tone) {
  final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
  if (!highContrast) {
    return BorderSide.none;
  }
  return BorderSide(color: glyphToneColor(context, tone), width: 1.5);
}
