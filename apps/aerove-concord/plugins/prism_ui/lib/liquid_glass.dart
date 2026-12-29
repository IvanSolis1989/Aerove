import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:prism_ui/color.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/shape.dart';
import 'package:prism_ui/surface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/common_button.dart';
import 'package:prism_ui/theme_data.dart';

part 'liquid_glass_capture.dart';
part 'liquid_glass_ink.dart';
part 'liquid_glass_occlusion.dart';
part 'liquid_glass_source_blur.dart';
part 'liquid_glass_visibility.dart';
part 'liquid_glass_body.dart';

const _shaderAsset = 'packages/prism_ui/shaders/liquid_glass.frag';
const _glowIn = Duration(milliseconds: 120);
const _glowOut = Duration(milliseconds: 360);
const double _glowSpread = 3;
const double _rimReach = 10;
const double _cornerGap = 0.03;
const _profileTurns = 64;
const _gooPills = 6;
final _noGoo = List<double>.filled(_gooPills * 10 + 8, 0);
// kLine in shaders/liquid_glass.frag.
const double _hairlineWidth = 0.67;
// In corner radii from the corner of the bounds.
const _shineAround = [
  (along: 1.53, down: 0.0, lit: 0.68),
  (along: 1.0, down: 0.0, lit: 0.48),
  (along: 0.3, down: 0.3, lit: 0.38),
  (along: 0.0, down: 1.0, lit: 0.17),
  (along: 0.0, down: 1.5, lit: 0.07),
  (along: 0.0, down: 2.0, lit: 0.03),
];
const _shineBands = [
  (depth: 0.0, width: 1 / 3, lit: 1.0),
  (depth: 1 / 3, width: 1 / 3, lit: 0.7),
  (depth: 2 / 3, width: 1 / 3, lit: 0.47),
  (depth: 1.0, width: 2 / 3, lit: 0.18),
  (depth: 5 / 3, width: 2 / 3, lit: 0.12),
  (depth: 7 / 3, width: 2 / 3, lit: 0.085),
  (depth: 3.0, width: 2 / 3, lit: 0.065),
  (depth: 11 / 3, width: 2 / 3, lit: 0.045),
  (depth: 13 / 3, width: 2 / 3, lit: 0.035),
];
// The size of uShineEnds in shaders/liquid_glass.frag.
const _shineSlots = 12;
final _noShine = List<double>.unmodifiable(
  List<double>.filled(2 * (_shineAround.length + 2) + 2 * _shineSlots, 0),
);
final _flatProfile = List<double>.unmodifiable(
  List<double>.filled(_profileTurns, 0),
);

/// How much of iOS's glass the panes draw (.agents/architecture.md).
enum LiquidGlassQuality { standard, ultra }

/// Whether the navigation dock and the buttons of a page's bar are glass.
class LiquidGlassScope extends InheritedWidget {
  const LiquidGlassScope({
    super.key,
    required this.enabled,
    this.foregroundEnabled,
    this.quality = LiquidGlassQuality.ultra,
    required super.child,
  });

  final bool enabled;
  final bool? foregroundEnabled;
  final LiquidGlassQuality quality;

  static bool of(BuildContext context) => _of(context)?.enabled ?? false;

  static bool foregroundOf(BuildContext context) {
    final scope = _of(context);
    return scope?.foregroundEnabled ?? scope?.enabled ?? false;
  }

  static Color surfaceColorOf(
    BuildContext context,
    Color fallback, {
    double opacity = 0.24,
  }) => !of(context)
      ? fallback
      : fallback.withValues(
          alpha: math.min(fallback.a, opacity.clamp(0.0, 0.95)),
        );

  static LiquidGlassQuality qualityOf(BuildContext context) =>
      _of(context)?.quality ?? LiquidGlassQuality.ultra;

  static LiquidGlassScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidGlassScope>();

  @override
  bool updateShouldNotify(LiquidGlassScope oldWidget) =>
      enabled != oldWidget.enabled ||
      foregroundEnabled != oldWidget.foregroundEnabled ||
      quality != oldWidget.quality;
}

/// A pane already lies behind [child] (.agents/architecture.md).
class GlassSurfaceScope extends InheritedWidget {
  const GlassSurfaceScope({
    super.key,
    this.enabled = true,
    this.grouped = false,
    required super.child,
  });

  final bool enabled;
  final bool grouped;

  static bool of(BuildContext context) =>
      LiquidGlassScope.of(context) && (_of(context)?.enabled ?? false);

  static bool groupedOf(BuildContext context) =>
      of(context) && (_of(context)?.grouped ?? false);

  static GlassSurfaceScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassSurfaceScope>();

  @override
  bool updateShouldNotify(GlassSurfaceScope oldWidget) =>
      enabled != oldWidget.enabled || grouped != oldWidget.grouped;
}

/// Keeps the panes below on one level, as iOS's GlassEffectContainer does.
class LiquidGlassGroup extends InheritedWidget {
  const LiquidGlassGroup({super.key, this.shared, required super.child});

  final Object? shared;

  static Object? _of(BuildContext context) {
    final element = context
        .getElementForInheritedWidgetOfExactType<LiquidGlassGroup>();
    return (element?.widget as LiquidGlassGroup?)?.shared ?? element;
  }

  @override
  bool updateShouldNotify(LiquidGlassGroup oldWidget) => false;
}

/// Lengths are dp. The shader shrinks [bevel] and [refraction] to fit a pane
/// too small for them, so that a button bends in proportion to the dock.
@immutable
class LiquidGlassStyle {
  const LiquidGlassStyle({
    required this.tint,
    this.contrast = 0,
    this.blur = 2.5,
    this.haze = 0,
    this.hazeBlur = 0,
    this.refraction = 60,
    this.bevel = 20,
    this.saturation = 1,
    this.brightness = 1,
    this.rim = 0.6,
    this.rimWidth = 1.3,
    this.rimTail = 0,
    this.rimFocus = 0,
    this.rimAdded = 0,
    this.endShade = 0,
    this.dispersion = 0,
    this.rimBlur = 0,
    this.ground = Colors.black,
    this.hairline = 0,
    this.hairlineSide,
  });

  factory LiquidGlassStyle.regular(ColorScheme colorScheme) {
    final dark = colorScheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Colors.transparent,
            rim: 0.28,
            rimWidth: 1.2,
            rimTail: 0.17,
            rimFocus: 1,
            rimAdded: 0.38,
            hairlineSide: 0.75,
          )
        : const LiquidGlassStyle(
            tint: Colors.transparent,
            rim: 0.28,
            rimWidth: 1.2,
            rimTail: 0.17,
            rimFocus: 1,
            rimAdded: 0.38,
            hairline: 0.25,
            hairlineSide: 0.75,
          );
  }

  factory LiquidGlassStyle.pill(ColorScheme colorScheme) {
    final dark = colorScheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Colors.transparent,
            blur: 0,
            haze: 0.72,
            hazeBlur: 15.6,
            rim: 0.35,
          )
        : const LiquidGlassStyle(
            tint: Colors.transparent,
            blur: 0,
            haze: 0.72,
            hazeBlur: 15.6,
            hairline: 0.35,
          );
  }

  factory LiquidGlassStyle.card(BuildContext context) =>
      LiquidGlassStyle.regular(context.colorScheme).copyWith(
        tint: LiquidGlassScope.qualityOf(context) == LiquidGlassQuality.standard
            ? glassRaisedFillOf(context)
            : Colors.transparent,
      );

  /// iOS 27's notification banner (.agents/architecture.md).
  factory LiquidGlassStyle.banner(ColorScheme colorScheme, {Color? fill}) {
    final dark = colorScheme.brightness == Brightness.dark;
    final regular = LiquidGlassStyle.regular(colorScheme);
    return LiquidGlassStyle(
      tint:
          fill?.withValues(alpha: _bannerFillAlpha) ??
          (dark
              ? colorScheme.surfaceContainer
                    .shiftTone(_darkBannerTintOverCard)
                    .withValues(alpha: 0.42)
              : const Color(0x86F9F9F9)),
      blur: 0,
      haze: 0.72,
      hazeBlur: 15.6,
      saturation: dark ? 1.925 : 2.1,
      rim: regular.rim,
      rimWidth: regular.rimWidth,
      rimTail: regular.rimTail,
      rimFocus: regular.rimFocus,
      rimAdded: regular.rimAdded,
      hairline: regular.hairline,
      hairlineSide: regular.hairlineSide,
    );
  }

  /// Thicker than [LiquidGlassStyle.regular], for rows that read over anything.
  /// It takes its rim from a [LiquidGlassRim].
  factory LiquidGlassStyle.menu(ColorScheme colorScheme) {
    final dark = colorScheme.brightness == Brightness.dark;
    return dark
        ? LiquidGlassStyle(
            tint: _darkGlassTint(colorScheme).withValues(alpha: 0.24),
            contrast: -0.53,
            blur: 12,
            rim: 0,
          )
        : LiquidGlassStyle(
            tint: colorScheme.surfaceBright.withValues(alpha: 0.24),
            blur: 12,
            rim: 0,
          );
  }

  /// iOS 27's edit menu, far clearer than a menu card.
  factory LiquidGlassStyle.editMenu(ColorScheme colorScheme) {
    final dark = colorScheme.brightness == Brightness.dark;
    return dark
        ? const LiquidGlassStyle(
            tint: Color(0x85454545),
            contrast: -0.33,
            blur: 0,
            haze: 0.71,
            hazeBlur: 15.6,
            saturation: 1.8,
            brightness: 1.55,
            rim: 0.28,
            rimWidth: 1.2,
            rimTail: 0.17,
            rimFocus: 1,
            rimAdded: 0.38,
            hairlineSide: 0.75,
          )
        : const LiquidGlassStyle(
            tint: Color(0x85FFFFFF),
            blur: 0,
            haze: 0.71,
            hazeBlur: 15.6,
            saturation: 1.97,
            brightness: 0.98,
            rim: 0.28,
            rimWidth: 1.2,
            rimTail: 0.17,
            rimFocus: 1,
            rimAdded: 0.38,
            hairline: 0.25,
            hairlineSide: 0.75,
          );
  }

  factory LiquidGlassStyle.alert(ColorScheme colorScheme) =>
      LiquidGlassStyle.menu(colorScheme).copyWith(blur: 16);

  factory LiquidGlassStyle.tinted(ColorScheme colorScheme, Color color) {
    final dark = colorScheme.brightness == Brightness.dark;
    return LiquidGlassStyle(
      tint: color.withValues(alpha: math.min(color.a, 0.24)),
      rim: dark ? 0.14 : 0.2,
      rimWidth: 1.2,
      rimTail: 0.17,
      rimFocus: 1,
      rimAdded: 0.38,
      hairline: dark ? 0 : 0.34,
      hairlineSide: dark ? 0.73 : 0.5,
    );
  }

  factory LiquidGlassStyle.lens(ColorScheme colorScheme) {
    final dark = colorScheme.brightness == Brightness.dark;
    return LiquidGlassStyle(
      tint: Colors.transparent,
      blur: 0,
      refraction: -4.3,
      bevel: 5.5,
      saturation: 1,
      rim: dark ? 0.3 : 0.6,
      rimWidth: 1.1,
      endShade: 0.045,
      dispersion: 6.5,
      rimBlur: 1.5,
      hairline: 0.42,
    );
  }

  factory LiquidGlassStyle.lensContent(ColorScheme colorScheme) {
    return const LiquidGlassStyle(
      tint: Colors.transparent,
      blur: 0,
      refraction: 14,
      bevel: 11.2,
      saturation: 1,
      rim: 0,
      dispersion: 3.6,
      rimBlur: 2.5,
    );
  }

  final Color tint;

  /// How far the tint thickens toward opaque over content much darker, or if
  /// negative much lighter, than it, so what sits on the glass stays legible.
  final double contrast;
  final double blur;

  /// The share of the backdrop seen through [hazeBlur] rather than [blur].
  final double haze;
  final double hazeBlur;

  /// Negative for a raised lens, which reads outward all around its rim.
  final double refraction;
  final double bevel;
  final double saturation;
  final double brightness;

  final double rim;
  final double rimWidth;

  final double rimTail;

  /// 0 dims [rim] round the ends as on iOS's tab bar, 1 as on its controls.
  final double rimFocus;

  /// The share of [rim] added as light rather than screened toward white.
  final double rimAdded;

  final double endShade;
  final double dispersion;

  final double rimBlur;
  final Color ground;
  final double hairline;
  final double? hairlineSide;

  /// Eases in from bare air, as glass materializes by bending, not fading.
  LiquidGlassStyle scale(double t) {
    final amount = t.clamp(0.0, 1.0);
    return LiquidGlassStyle(
      tint: tint.withValues(alpha: tint.a * amount),
      contrast: contrast * amount,
      blur: blur * amount,
      haze: haze * amount,
      hazeBlur: hazeBlur,
      refraction: refraction * amount,
      bevel: bevel,
      saturation: 1 + (saturation - 1) * amount,
      brightness: 1 + (brightness - 1) * amount,
      rim: rim * amount,
      rimWidth: rimWidth,
      rimTail: rimTail,
      rimFocus: rimFocus,
      rimAdded: rimAdded,
      endShade: endShade * amount,
      dispersion: dispersion * amount,
      rimBlur: rimBlur * amount,
      ground: ground,
      hairline: hairline * amount,
      hairlineSide: hairlineSide == null ? null : hairlineSide! * amount,
    );
  }

  LiquidGlassStyle copyWith({
    Color? tint,
    double? contrast,
    double? blur,
    double? haze,
    double? hazeBlur,
    double? refraction,
    double? bevel,
    double? saturation,
    double? brightness,
    double? rim,
    double? rimWidth,
    double? rimTail,
    double? rimFocus,
    double? rimAdded,
    double? endShade,
    double? dispersion,
    Color? ground,
    double? rimBlur,
    double? hairline,
    double? hairlineSide,
  }) => LiquidGlassStyle(
    tint: tint ?? this.tint,
    contrast: contrast ?? this.contrast,
    blur: blur ?? this.blur,
    haze: haze ?? this.haze,
    hazeBlur: hazeBlur ?? this.hazeBlur,
    refraction: refraction ?? this.refraction,
    bevel: bevel ?? this.bevel,
    saturation: saturation ?? this.saturation,
    brightness: brightness ?? this.brightness,
    rim: rim ?? this.rim,
    rimWidth: rimWidth ?? this.rimWidth,
    rimTail: rimTail ?? this.rimTail,
    rimFocus: rimFocus ?? this.rimFocus,
    rimAdded: rimAdded ?? this.rimAdded,
    endShade: endShade ?? this.endShade,
    dispersion: dispersion ?? this.dispersion,
    ground: ground ?? this.ground,
    rimBlur: rimBlur ?? this.rimBlur,
    hairline: hairline ?? this.hairline,
    hairlineSide: hairlineSide ?? this.hairlineSide,
  );

  static LiquidGlassStyle lerp(
    LiquidGlassStyle a,
    LiquidGlassStyle b,
    double t,
  ) {
    double between(double a, double b) => ui.lerpDouble(a, b, t)!;
    return LiquidGlassStyle(
      tint: Color.lerp(a.tint, b.tint, t)!,
      contrast: between(a.contrast, b.contrast),
      blur: between(a.blur, b.blur),
      haze: between(a.haze, b.haze),
      hazeBlur: between(a.hazeBlur, b.hazeBlur),
      refraction: between(a.refraction, b.refraction),
      bevel: between(a.bevel, b.bevel),
      saturation: between(a.saturation, b.saturation),
      brightness: between(a.brightness, b.brightness),
      rim: between(a.rim, b.rim),
      rimWidth: between(a.rimWidth, b.rimWidth),
      rimTail: between(a.rimTail, b.rimTail),
      rimFocus: between(a.rimFocus, b.rimFocus),
      rimAdded: between(a.rimAdded, b.rimAdded),
      endShade: between(a.endShade, b.endShade),
      dispersion: between(a.dispersion, b.dispersion),
      rimBlur: between(a.rimBlur, b.rimBlur),
      ground: Color.lerp(a.ground, b.ground, t)!,
      hairline: between(a.hairline, b.hairline),
      hairlineSide: between(a._hairlineSide, b._hairlineSide),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassStyle &&
      other.tint == tint &&
      other.contrast == contrast &&
      other.blur == blur &&
      other.haze == haze &&
      other.hazeBlur == hazeBlur &&
      other.refraction == refraction &&
      other.bevel == bevel &&
      other.saturation == saturation &&
      other.brightness == brightness &&
      other.rim == rim &&
      other.rimWidth == rimWidth &&
      other.rimTail == rimTail &&
      other.rimFocus == rimFocus &&
      other.rimAdded == rimAdded &&
      other.endShade == endShade &&
      other.dispersion == dispersion &&
      other.rimBlur == rimBlur &&
      other.ground == ground &&
      other.hairline == hairline &&
      other.hairlineSide == hairlineSide;

  @override
  int get hashCode => Object.hash(
    tint,
    contrast,
    blur,
    haze,
    hazeBlur,
    refraction,
    bevel,
    saturation,
    brightness,
    rim,
    rimWidth,
    rimTail,
    rimFocus,
    rimAdded,
    endShade,
    dispersion,
    rimBlur,
    ground,
    hairline,
    hairlineSide,
  );

  double get _hairlineSide => hairlineSide ?? hairline;

  LiquidGlassStyle forQuality(LiquidGlassQuality quality) =>
      quality == LiquidGlassQuality.ultra
      ? this
      : LiquidGlassStyle(
          tint: tint,
          blur: math.max(2.5, haze > 0 ? hazeBlur : blur),
          refraction: 0,
          bevel: 0,
          rim: 0,
        );
}

const _darkBannerTintOverCard = 18.0;
const _bannerFillAlpha = 0.8;
const _darkGlassTintOverCard = 7.0;

final _darkGlassTints = <Color, Color>{};

Color _darkGlassTint(ColorScheme colorScheme) {
  final card = colorScheme.surfaceContainer;
  if (_darkGlassTints.length > 8) {
    _darkGlassTints.clear();
  }
  return _darkGlassTints.putIfAbsent(
    card,
    () => card.shiftTone(_darkGlassTintOverCard),
  );
}

/// An iOS 27 menu's or alert's, measured over white below, above and beside
/// it: one wide shadow, glass or not.
List<BoxShadow> menuShadows(ColorScheme colorScheme, [double depth = 1]) {
  final strength = colorScheme.brightness == Brightness.dark ? 1.5 : 1.0;
  return [
    BoxShadow(
      color: colorScheme.shadow.withValues(alpha: 0.118 * strength * depth),
      blurRadius: 29,
      offset: const Offset(0, 8),
    ),
  ];
}

List<BoxShadow> glassMenuShadows(ColorScheme colorScheme, [double depth = 1]) =>
    menuShadows(colorScheme, depth);

Color glassFillOf(ColorScheme colorScheme) =>
    (colorScheme.brightness == Brightness.dark ? Colors.white : Colors.black)
        .withValues(alpha: 0.13);

Color glassChosenFillOf(ColorScheme colorScheme) =>
    colorScheme.primary.withValues(alpha: 0.2);

/// A dark level's own fill would darken the glass into a hole.
Color glassRaisedFillOf(BuildContext context) {
  final colorScheme = context.colorScheme;
  return colorScheme.brightness == Brightness.dark
      ? colorScheme.onSurface.withValues(alpha: 0.06)
      : LiquidGlassScope.surfaceColorOf(
          context,
          context.raisedSurfaceLevel.colorOf(colorScheme),
        );
}

/// iOS 27's rim around a menu's or an alert's glass (.agents/architecture.md).
@immutable
class LiquidGlassRim {
  const LiquidGlassRim({
    required this.side,
    required this.corner,
    required this.flat,
    required this.shine,
  });

  factory LiquidGlassRim.alert(ColorScheme colorScheme) =>
      colorScheme.brightness == Brightness.dark
      ? const LiquidGlassRim(side: 0.75, corner: 0.1, flat: 0.03, shine: 0.22)
      : const LiquidGlassRim(side: 0.35, corner: 0.22, flat: 0.12, shine: 0.16);

  factory LiquidGlassRim.menu(ColorScheme colorScheme) =>
      colorScheme.brightness == Brightness.dark
      ? const LiquidGlassRim(side: 0.27, corner: 0.1, flat: 0.02, shine: 0.22)
      : const LiquidGlassRim(side: 0.25, corner: 0.15, flat: 0.09, shine: 0.16);

  final double side;
  final double corner;
  final double flat;

  /// Added light, not white laid over: iOS lifts dark and light panes alike.
  final double shine;

  LiquidGlassRim scale(double t) {
    final amount = t.clamp(0.0, 1.0);
    return LiquidGlassRim(
      side: side * amount,
      corner: corner * amount,
      flat: flat * amount,
      shine: shine * amount,
    );
  }

  /// The line, outside the pane; the pane given this rim draws the highlight.
  void paintLine(Canvas canvas, Rect rect, double radius) {
    if (rect.isEmpty) {
      return;
    }
    final round = _roundOf(rect.size, radius);
    final shape = AppRadius.all(round).toRSuperellipse(rect);
    final across = math.min(round / rect.width, 0.4);
    Color dark(double alpha) => Colors.black.withValues(alpha: alpha);
    canvas.drawRSuperellipse(
      shape.inflate(_hairlineWidth / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _hairlineWidth
        ..shader = LinearGradient(
          colors: [
            dark(side),
            dark(corner),
            dark(flat),
            dark(flat),
            dark(corner),
            dark(side),
          ],
          stops: [0, across / 4, across, 1 - across, 1 - across / 4, 1],
        ).createShader(rect),
    );
  }

  static double _roundOf(Size size, double radius) =>
      math.min(math.max(0.0, radius), size.shortestSide / 2);

  List<double> _uniforms(Size size, double radius) {
    final turns = _turns(size, _roundOf(size, radius));
    final ends = [for (final band in _shineBands) band.depth + band.width];
    return [
      for (final (turn, _) in turns) turn,
      for (final (_, lit) in turns) shine * lit,
      for (var index = 0; index < _shineSlots; index++)
        ends[math.min(index, ends.length - 1)],
      for (var index = 0; index < _shineSlots; index++)
        index < _shineBands.length ? _shineBands[index].lit : 0.0,
    ];
  }

  void _paintShine(Canvas canvas, Rect rect, double radius) {
    final round = _roundOf(rect.size, radius);
    final shape = AppRadius.all(round).toRSuperellipse(rect);
    final around = _sweepStops(rect.size, round);
    final stops = [for (final (stop, _) in around) stop];
    for (final band in _shineBands) {
      final alpha = shine * band.lit;
      // A ring, not a stroke: Impeller widens a stroke thinner than a pixel.
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRSuperellipse(shape.deflate(band.depth))
          ..addRSuperellipse(shape.deflate(band.depth + band.width)),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = SweepGradient(
            colors: [
              for (final (_, lit) in around)
                Colors.white.withValues(alpha: math.min(alpha * lit, 1)),
            ],
            stops: stops,
          ).createShader(rect),
      );
    }
  }

  static List<(double, double)> _turns(Size size, double round) {
    final halfWidth = size.width / 2;
    final halfHeight = size.height / 2;
    final turns = [(0.0, 1.0)];
    for (final (:along, :down, :lit) in _shineAround) {
      final turn = math.atan2(
        halfWidth - math.min(along * round, halfWidth),
        halfHeight - math.min(down * round, halfHeight),
      );
      turns.add((math.max(turns.last.$1, turn), lit));
    }
    turns.add((math.pi / 2, 0));
    return turns;
  }

  static List<(double, double)> _sweepStops(Size size, double round) {
    final turns = _turns(size, round);
    const full = 2 * math.pi;
    return [
      for (final (turn, lit) in turns.reversed)
        ((math.pi / 2 - turn) / full, lit),
      for (final (turn, lit) in turns.skip(1))
        ((math.pi / 2 + turn) / full, lit),
      for (final (turn, lit) in turns.reversed.skip(1))
        ((math.pi * 1.5 - turn) / full, lit),
      for (final (turn, lit) in turns.skip(1))
        ((math.pi * 1.5 + turn) / full, lit),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassRim &&
      other.side == side &&
      other.corner == corner &&
      other.flat == flat &&
      other.shine == shine;

  @override
  int get hashCode => Object.hash(side, corner, flat, shine);
}

/// Light a press casts on a pane, in its coordinates: [strength] at [center],
/// falling off over [reach] to [wash] of it across the rest of the pane.
@immutable
class LiquidGlassGlow {
  const LiquidGlassGlow({
    required this.center,
    required this.reach,
    required this.strength,
    this.wash = 0,
  });

  static const none = LiquidGlassGlow(
    center: Offset.zero,
    reach: 1,
    strength: 0,
  );

  final Offset center;
  final double reach;
  final double strength;
  final double wash;

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassGlow &&
      other.center == center &&
      other.reach == reach &&
      other.strength == strength &&
      other.wash == wash;

  @override
  int get hashCode => Object.hash(center, reach, strength, wash);
}

/// A pane of glass behind [child], after iOS's Liquid Glass, a pill unless
/// [clipper] shapes it. It casts [shadows] only outside itself, as one
/// under it would show through. Without Impeller's shader filters it frosts
/// but does not bend.
class LiquidGlass extends StatelessWidget {
  @visibleForTesting
  static bool get debugShaderReady => _GlassProgram._program != null;

  const LiquidGlass({
    super.key,
    required this.style,
    this.borderRadius,
    this.clipper,
    this.shadows = const [],
    this.pressed = false,
    this.glow,
    this.contentBackdrop = false,
    this.hold,
    this.steadyFrost = false,
    this.rim,
    this.child,
  });

  final LiquidGlassStyle style;

  /// Rounds each corner on its own in place of the pill.
  final BorderRadius? borderRadius;

  /// Shapes the pane to its path in place of the pill. The glass bends
  /// to the path by how far it reaches from the pane's center in each
  /// direction, so it must meet every ray from the center once.
  final CustomClipper<Path>? clipper;

  final List<BoxShadow> shadows;

  final bool pressed;

  /// Lights the pane in place of the glow [pressed] lights at its center.
  final LiquidGlassGlow? glow;

  /// Reads UI beneath this pane in a wallpaper-only host, for small dock lenses.
  final bool contentBackdrop;
  final Rect? hold;
  final bool steadyFrost;

  /// The rim of the [LiquidGlassStyle.menu] glass; needs a rounded pane.
  final LiquidGlassRim? rim;

  final Widget? child;

  /// Builds the scenes of [capture] without panes, for a snapshot: offscreen
  /// a pane has no backdrop to bend and comes out a flat tint.
  static T withoutPanes<T>(T Function() capture) {
    _LiquidGlassLayer._skipped++;
    try {
      return capture();
    } finally {
      _LiquidGlassLayer._skipped--;
    }
  }

  /// Stands a button's content on glass, for a button with no fill.
  /// A pane tinted with what [fillOf] resolves, clear where that is null.
  static ButtonBackground buttonBackground(
    ColorScheme colorScheme,
    Color? Function(Set<WidgetState> states) fillOf,
  ) {
    return ButtonBackground((context, states, child) {
      final fill = fillOf(states);
      return LiquidGlass(
        style: fill == null
            ? LiquidGlassStyle.regular(colorScheme)
            : LiquidGlassStyle.tinted(colorScheme, fill),
        pressed: states.contains(WidgetState.pressed),
        child: child,
      );
    }, fill: WidgetStateProperty.resolveWith(fillOf));
  }

  @override
  Widget build(BuildContext context) {
    final group = LiquidGlassGroup._of(context);
    final quality = LiquidGlassScope.qualityOf(context);
    final resolvedStyle = style.forQuality(quality);
    final resolvedRim = quality == LiquidGlassQuality.ultra ? rim : null;
    if (glow case final glow?) {
      return _LiquidGlassPane(
        group: group,
        style: resolvedStyle,
        borderRadius: borderRadius,
        clipper: clipper,
        shadows: shadows,
        press: 0,
        fading: false,
        glow: glow,
        contentBackdrop: contentBackdrop,
        hold: hold,
        steadyFrost: steadyFrost,
        rim: resolvedRim,
        child: child,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: pressed ? 1 : 0),
      duration: context.motionDuration(pressed ? _glowIn : _glowOut),
      curve: Curves.easeOut,
      builder: (context, press, child) => _LiquidGlassPane(
        group: group,
        style: resolvedStyle,
        borderRadius: borderRadius,
        clipper: clipper,
        shadows: shadows,
        press: press,
        fading: !pressed,
        glow: null,
        contentBackdrop: contentBackdrop,
        hold: hold,
        steadyFrost: steadyFrost,
        rim: resolvedRim,
        child: child,
      ),
      child: child,
    );
  }
}

class _LiquidGlassPane extends SingleChildRenderObjectWidget {
  const _LiquidGlassPane({
    required this.group,
    required this.style,
    required this.borderRadius,
    required this.clipper,
    required this.shadows,
    required this.press,
    required this.fading,
    required this.glow,
    required this.contentBackdrop,
    required this.hold,
    required this.steadyFrost,
    required this.rim,
    super.child,
  });

  final Object? group;
  final LiquidGlassStyle style;
  final BorderRadius? borderRadius;
  final CustomClipper<Path>? clipper;
  final List<BoxShadow> shadows;
  final double press;
  final bool fading;
  final LiquidGlassGlow? glow;
  final bool contentBackdrop;
  final Rect? hold;
  final bool steadyFrost;
  final LiquidGlassRim? rim;

  @override
  _RenderLiquidGlass createRenderObject(BuildContext context) {
    return _RenderLiquidGlass(
      group: group,
      style: style,
      borderRadius: borderRadius,
      clipper: clipper,
      shadows: shadows,
      press: press,
      fading: fading,
      glow: glow,
      contentBackdrop: contentBackdrop,
      hold: hold,
      steadyFrost: steadyFrost,
      rim: rim,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidGlass renderObject,
  ) {
    renderObject
      ..group = group
      ..style = style
      ..borderRadius = borderRadius
      ..clipper = clipper
      ..shadows = shadows
      ..press = press
      ..fading = fading
      ..glow = glow
      ..contentBackdrop = contentBackdrop
      ..hold = hold
      ..steadyFrost = steadyFrost
      ..rim = rim;
  }
}

class _RenderLiquidGlass extends RenderProxyBox {
  _RenderLiquidGlass({
    required Object? group,
    required LiquidGlassStyle style,
    required BorderRadius? borderRadius,
    required CustomClipper<Path>? clipper,
    required List<BoxShadow> shadows,
    required double press,
    required bool fading,
    required LiquidGlassGlow? glow,
    required bool contentBackdrop,
    required Rect? hold,
    required bool steadyFrost,
    required LiquidGlassRim? rim,
  }) : _group = group,
       _borderRadius = borderRadius,
       _style = style,
       _clipper = clipper,
       _shadows = shadows,
       _press = press,
       _fading = fading,
       _glow = glow,
       _contentBackdrop = contentBackdrop,
       _hold = hold,
       _steadyFrost = steadyFrost,
       _rim = rim;

  late final _pane = LiquidGlassPane(markNeedsPaint);
  bool _contentBackdrop;
  Rect? _hold;
  bool _steadyFrost;

  set hold(Rect? value) {
    if (_hold == value) return;
    _hold = value;
    markNeedsPaint();
  }

  set steadyFrost(bool value) {
    if (_steadyFrost == value) return;
    _steadyFrost = value;
    markNeedsPaint();
  }

  set contentBackdrop(bool value) {
    if (_contentBackdrop == value) return;
    _contentBackdrop = value;
    markNeedsPaint();
  }

  Object? _group;
  set group(Object? value) {
    if (identical(value, _group)) {
      return;
    }
    _group = value;
    markNeedsPaint();
  }

  LiquidGlassStyle _style;
  set style(LiquidGlassStyle value) {
    if (value == _style) {
      return;
    }
    _style = value;
    markNeedsPaint();
  }

  LiquidGlassRim? _rim;
  set rim(LiquidGlassRim? value) {
    if (value == _rim) {
      return;
    }
    _rim = value;
    markNeedsPaint();
  }

  BorderRadius? _borderRadius;
  set borderRadius(BorderRadius? value) {
    if (value == _borderRadius) {
      return;
    }
    _borderRadius = value;
    _reclip();
  }

  CustomClipper<Path>? _clipper;
  set clipper(CustomClipper<Path>? value) {
    final old = _clipper;
    if (value == old) {
      return;
    }
    if (attached) {
      old?.removeListener(_reclip);
      value?.addListener(_reclip);
    }
    _clipper = value;
    if (value == null ||
        old == null ||
        value.runtimeType != old.runtimeType ||
        value.shouldReclip(old)) {
      _reclip();
    }
  }

  LiquidGlassShape? _shape;
  Size? _shapeSize;

  void _reclip() {
    _shape = null;
    markNeedsPaint();
  }

  List<BoxShadow> _shadows;
  set shadows(List<BoxShadow> value) {
    if (listEquals(value, _shadows)) {
      return;
    }
    _shadows = value;
    markNeedsPaint();
  }

  double _press;
  set press(double value) {
    if (value == _press) {
      return;
    }
    _press = value;
    if (value == 0) {
      _touch = null;
    }
    markNeedsPaint();
  }

  bool _fading;
  set fading(bool value) {
    if (value == _fading) {
      return;
    }
    _fading = value;
    markNeedsPaint();
  }

  // The pane wraps what it is the glass of, so it hears the presses on it and
  // lights from the finger, as iOS does; a key press lights its center.
  Offset? _touch;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent || event is PointerMoveEvent) {
      _touch = event.localPosition;
      if (_press > 0) {
        markNeedsPaint();
      }
    } else if (_press == 0) {
      _touch = null;
    }
  }

  LiquidGlassGlow? _glow;
  set glow(LiquidGlassGlow? value) {
    if (value == _glow) {
      return;
    }
    _glow = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clipper?.addListener(_reclip);
  }

  @override
  void detach() {
    _clipper?.removeListener(_reclip);
    super.detach();
  }

  @override
  void dispose() {
    _pane.dispose();
    super.dispose();
  }

  LiquidGlassShape get _currentShape {
    if (_shape == null || _shapeSize != size) {
      _shape = _clipper == null && _borderRadius != null
          ? LiquidGlassCorners(_borderRadius!)
          : LiquidGlassShape.fromClipper(_clipper, size);
      _shapeSize = size;
    }
    return _shape!;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      _pane.clear();
    } else {
      final shape = _currentShape;
      _pane.paint(
        context,
        offset & size,
        shape: shape,
        style: _style,
        shadows: _shadows,
        rim: _rim,
        contentBackdrop: _contentBackdrop,
        hold: _hold?.shift(offset),
        steadyFrost: _steadyFrost,
        group: _group,
        glow:
            _glow ??
            LiquidGlassGlow(
              center: _touch ?? size.center(Offset.zero),
              reach:
                  size.height /
                  math.sqrt2 *
                  (1 + (_fading ? _glowSpread * (1 - _press) : 0)),
              strength: _press * 0.16,
            ),
      );
      _pane.paintRim(
        context,
        offset & size,
        shape is LiquidGlassCorners ? shape.radius.topLeft.x : 0,
        _rim,
      );
    }
    super.paint(context, offset);
  }
}

sealed class LiquidGlassShape {
  const LiquidGlassShape();

  factory LiquidGlassShape.fromClipper(
    CustomClipper<Path>? clipper,
    Size size,
  ) {
    if (clipper == null) {
      return LiquidGlassCorners.circular(size.shortestSide / 2);
    }
    if (clipper is ShapeBorderClipper) {
      final shape = clipper.shape;
      if (shape is RoundedSuperellipseBorder) {
        return LiquidGlassCorners(
          shape.borderRadius.resolve(clipper.textDirection),
        );
      }
    }
    return LiquidGlassOutline(clipper.getClip(size));
  }
}

/// A rounded rectangle, no corner rounder than half the pane's short side.
final class LiquidGlassCorners extends LiquidGlassShape {
  const LiquidGlassCorners(this.radius, {this.shadows = const [], this.rim});

  LiquidGlassCorners.circular(
    double radius, {
    this.shadows = const [],
    this.rim,
  }) : radius = BorderRadius.circular(radius);

  final BorderRadius radius;
  final List<BoxShadow> shadows;
  final LiquidGlassRim? rim;
}

/// A path laid out from the pane's top left, as [LiquidGlass.clipper] gives.
final class LiquidGlassOutline extends LiquidGlassShape {
  const LiquidGlassOutline(this.path);

  final Path path;
}

/// `GooSurface`'s pills, outlined by [path], each blending into the one before.
/// With [firstRadius] the first is a rectangle rounded so, not a pill.
final class LiquidGlassGoo extends LiquidGlassShape {
  const LiquidGlassGoo(this.path, this.pills, this.blends, {this.firstRadius})
    : assert(pills.length <= _gooPills);

  final Path path;
  final List<Rect> pills;
  final List<double> blends;
  final double? firstRadius;

  List<double> get _uniforms {
    final octants = [
      for (var index = 0; index < _gooPills; index++)
        index < pills.length
            ? _superellipseOctant(
                pills[index].longestSide / 2,
                pills[index].shortestSide / 2,
              )
            : _noOctant,
    ];
    return [
      for (var index = 0; index < _gooPills; index++)
        if (index < pills.length) ...[
          pills[index].center.dx,
          pills[index].center.dy,
          pills[index].width / 2,
          pills[index].height / 2,
        ] else ...const [0.0, 0.0, 0.0, 0.0],
      pills.length.toDouble(),
      for (var index = 1; index < _gooPills; index++)
        index < pills.length ? blends[index - 1] : 0.0,
      firstRadius ?? 0.0,
      0.0,
      for (final (:n, :joint, :radius, center: _) in octants) ...[
        n,
        joint.dx,
        joint.dy,
        radius,
      ],
      for (final octant in octants) ...[octant.center.dx, octant.center.dy],
    ];
  }
}

/// A pane for a render object that shapes the glass itself, as a morph does.
class LiquidGlassPane {
  LiquidGlassPane(this.onReady);

  final VoidCallback onReady;

  @visibleForTesting
  int get debugCornerCurveComputations =>
      _layer.layer?._cornerComputations ?? 0;

  @visibleForTesting
  Map<String, int> get debugUniformWork => {
    'floatWrites': _layer.layer?._debugFloatWrites ?? 0,
    'unchangedFloatWrites': _layer.layer?._debugUnchangedFloatWrites ?? 0,
    'samplerWrites': _layer.layer?._debugSamplerWrites ?? 0,
    'unchangedSamplerWrites': _layer.layer?._debugUnchangedSamplerWrites ?? 0,
    'shaderCreations': _layer.layer?._debugShaderCreations ?? 0,
    'uniformCount': _layer.layer?._debugUniformCount ?? 0,
    'lookComputations': _layer.layer?._debugLookComputations ?? 0,
    'uniformPasses': _layer.layer?._debugUniformPasses ?? 0,
    'lookValuesPacked': _layer.layer?._debugLookValuesPacked ?? 0,
    'lookValuesCompared': _layer.layer?._debugLookValuesCompared ?? 0,
    'rimComputations': _layer.layer?._debugRimComputations ?? 0,
    'cachedLookValues': _layer.layer?._lookValues.length ?? 0,
    'cachedProfileValues': _layer.layer?._lookProfile.length ?? 0,
  };

  final _layer = LayerHandle<_LiquidGlassLayer>();
  final _rimLayer = LayerHandle<_LiquidGlassDecorationLayer>();
  Path? _profiled;
  LiquidGlassOutline? _outlined;
  List<double> _profile = _flatProfile;

  /// A pane moving within [hold] keeps one capture (.agents/architecture.md).
  void paint(
    PaintingContext context,
    Rect rect, {
    required LiquidGlassShape shape,
    required LiquidGlassStyle style,
    List<BoxShadow> shadows = const [],
    LiquidGlassGlow glow = LiquidGlassGlow.none,
    Rect? hold,
    double? holdFrost,
    bool steadyFrost = false,
    double fade = 1,
    Color? fallbackTint,
    LiquidGlassRim? rim,
    bool contentBackdrop = false,
    Object? group,
  }) {
    if (fade <= 0 || rect.isEmpty) {
      clear();
      return;
    }
    final pane = _layer.layer ??= _LiquidGlassLayer();
    final shapeRim = shape is LiquidGlassCorners ? shape.rim : null;
    if (shadows.isEmpty && shape is LiquidGlassCorners) shadows = shape.shadows;
    rim ??= shapeRim;
    assert(rim == null || shape is LiquidGlassCorners);
    switch (shape) {
      case LiquidGlassCorners(:final radius):
        final limit = Radius.circular(rect.shortestSide / 2);
        final corners = BorderRadius.only(
          topLeft: radius.topLeft.clamp(maximum: limit),
          topRight: radius.topRight.clamp(maximum: limit),
          bottomLeft: radius.bottomLeft.clamp(maximum: limit),
          bottomRight: radius.bottomRight.clamp(maximum: limit),
        );
        _profiled = null;
        _outlined = null;
        pane
          ..corners = corners
          ..outline = null
          ..profile = _flatProfile
          ..goo = _noGoo;
      case LiquidGlassOutline(:final path):
        assert(shadows.isEmpty, 'An outlined pane casts none');
        if (!identical(path, _profiled)) {
          _profiled = path;
          _profile = liquidGlassProfile(path, rect.size.center(Offset.zero));
        }
        pane
          ..corners = BorderRadius.zero
          ..outline = identical(shape, _outlined) && pane.rect == rect
              ? pane.outline
              : path.shift(rect.topLeft)
          ..profile = _profile
          ..goo = _noGoo;
        _outlined = shape;
      case final LiquidGlassGoo goo:
        _profiled = null;
        _outlined = null;
        pane
          ..corners = BorderRadius.zero
          ..outline = goo.path.shift(rect.topLeft)
          ..profile = _flatProfile
          ..goo = goo._uniforms;
    }
    pane
      ..program = _GlassProgram.request(onReady)
      ..rect = rect
      ..style = style
      ..glow = glow
      ..hold = hold
      ..holdFrost = holdFrost
      ..steadyFrost = steadyFrost
      ..fade = fade
      ..fallbackTint = fallbackTint
      ..rim = rim
      ..contentBackdrop = contentBackdrop
      ..group = group;
    context.addLayer(pane);
    if (shapeRim != null && shape is LiquidGlassCorners) {
      paintRim(context, rect, shape.radius.topLeft.x, rim);
    }
    if (shadows.isNotEmpty) {
      _paintShadows(context.canvas, rect, pane.corners, shadows);
    }
  }

  void paintRim(
    PaintingContext context,
    Rect rect,
    double radius,
    LiquidGlassRim? rim,
  ) {
    if (rim == null) {
      _rimLayer.layer = null;
      return;
    }
    final layer = _rimLayer.layer ??= _LiquidGlassDecorationLayer();
    layer.offset = rect.topLeft;
    context.pushLayer(layer, (context, offset) {
      rim.paintLine(context.canvas, offset & rect.size, radius);
    }, Offset.zero);
  }

  void clear() {
    _layer.layer = null;
    _rimLayer.layer = null;
  }

  void dispose() {
    _GlassProgram.forget(onReady);
    clear();
  }

  static void _paintShadows(
    Canvas canvas,
    Rect rect,
    BorderRadius corners,
    List<BoxShadow> shadows,
  ) {
    if (shadows.isEmpty) {
      return;
    }
    final shape = AppShape.of(corners);
    final reach = shadows.fold(
      0.0,
      (reach, shadow) => math.max(
        reach,
        shadow.offset.distance + shadow.spreadRadius + shadow.blurRadius * 2,
      ),
    );
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(reach))
          ..addPath(shape.getOuterPath(rect), Offset.zero),
      );
    for (final shadow in shadows) {
      canvas.drawRSuperellipse(
        corners.toRSuperellipse(
          rect.shift(shadow.offset).inflate(shadow.spreadRadius),
        ),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }
}

abstract final class _GlassProgram {
  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  /// Final: a bundled shader that failed once fails again, and every attempt
  /// loads synchronously on the UI isolate.
  static var _failed = false;
  static final _waiting = <VoidCallback>{};

  static ui.FragmentProgram? request(VoidCallback onLoaded) {
    if (_program != null ||
        _failed ||
        !ui.ImageFilter.isShaderFilterSupported) {
      return _program;
    }
    _waiting.add(onLoaded);
    _loading ??= _load().then(
      (program) {
        _program = program;
        final waiting = _waiting.toList();
        _waiting.clear();
        for (final callback in waiting) {
          callback();
        }
      },
      onError: (Object error, StackTrace stack) {
        _failed = true;
        _waiting.clear();
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'liquid glass',
          ),
        );
      },
    );
    return null;
  }

  static void forget(VoidCallback onLoaded) => _waiting.remove(onLoaded);

  static Future<ui.FragmentProgram> _load() =>
      ui.FragmentProgram.fromAsset(_shaderAsset);
}

class _LiquidGlassDecorationLayer extends OffsetLayer {
  bool _enabled = true;

  bool get enabled => _enabled;

  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsAddToScene();
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_enabled) {
      super.addToScene(builder);
    } else {
      engineLayer = null;
    }
  }
}

class _UniformComparisonList extends ListBase<double> {
  _UniformComparisonList(this.values, this.lookStart, this.onLookValue);

  final List<double> values;
  final int lookStart;
  final VoidCallback onLookValue;

  @override
  int get length => values.length;

  @override
  set length(int value) => throw UnsupportedError('Read-only uniform view');

  @override
  double operator [](int index) {
    if (index >= lookStart) onLookValue();
    return values[index];
  }

  @override
  void operator []=(int index, double value) =>
      throw UnsupportedError('Read-only uniform view');
}

class _CaptureUniforms extends ListBase<double> {
  _CaptureUniforms(this.prefix, this.look);

  final List<double> prefix;
  final List<double> look;

  @override
  int get length => prefix.length + look.length;

  @override
  set length(int value) => throw UnsupportedError('Read-only uniform view');

  @override
  double operator [](int index) =>
      index < prefix.length ? prefix[index] : look[index - prefix.length];

  @override
  void operator []=(int index, double value) =>
      throw UnsupportedError('Read-only uniform view');
}

class _LiquidGlassLayer extends Layer {
  static int _skipped = 0;
  static int _capturesHeld = 0;

  ui.FragmentProgram? program;
  Rect rect = Rect.zero;
  BorderRadius corners = BorderRadius.zero;
  Path? outline;
  List<double> profile = _flatProfile;
  List<double> goo = _noGoo;
  LiquidGlassStyle style = const LiquidGlassStyle(tint: Colors.transparent);
  LiquidGlassGlow glow = LiquidGlassGlow.none;
  Rect? hold;
  double? holdFrost;
  bool steadyFrost = false;
  double fade = 1;
  Color? fallbackTint;
  LiquidGlassRim? rim;
  bool contentBackdrop = false;
  bool _simpleBlur = false;
  int _cornerComputations = 0;
  int _debugFloatWrites = 0;
  int _debugUnchangedFloatWrites = 0;
  int _debugSamplerWrites = 0;
  int _debugUnchangedSamplerWrites = 0;
  int _debugShaderCreations = 0;
  int _debugUniformCount = 0;
  int _debugLookComputations = 0;
  int _debugUniformPasses = 0;
  int _debugLookValuesPacked = 0;
  int _debugLookValuesCompared = 0;
  int _debugRimComputations = 0;
  List<double> _debugWrittenFloats = const [];
  ui.Image? _debugWrittenSampler;
  (Size, BorderRadius)? _cornerKey;
  List<double> _curves = const [];
  (
    Size,
    BorderRadius,
    LiquidGlassStyle,
    LiquidGlassGlow,
    bool,
    LiquidGlassRim?,
    double,
    bool,
  )?
  _lookKey;
  List<double> _lookValues = const [];
  List<double> _lookProfile = const [];
  List<double> _lookGoo = const [];
  bool _lookHasNaN = false;

  List<double> _cornerCurves() {
    final key = (rect.size, corners);
    if (_cornerKey == key) return _curves;
    assert(() {
      _cornerComputations++;
      return true;
    }());
    _curves = liquidGlassCornerCurves(rect.size, corners);
    _cornerKey = key;
    return _curves;
  }

  void _setSimpleBlur(bool value) {
    if (_simpleBlur == value) return;
    _trimCapture();
    _simpleBlur = value;
  }

  Object? group;
  _Placement? _held;
  _Placement? _heldHaze;

  ui.Picture? _frost;
  (
    Rect,
    BorderRadius,
    Path?,
    LiquidGlassStyle,
    LiquidGlassRim?,
    double,
    Color?,
  )?
  _frostKey;

  int _capturedPass = -1;
  ui.Picture? _captured;
  Rect _capturedRect = Rect.zero;
  ui.Picture? _freezeBody;
  ui.FragmentShader? _captureShader;
  List<double> _captureUniforms = const [];
  ui.Image? _captureSampler;
  ui.Image? _contrastSampler;
  bool _showingFrozen = false;
  bool _captureDisplaces = false;
  (Rect, BorderRadius, Path?, List<double>, Color)? _plainKey;
  List<Object?>? _coveredKey;
  int _coveredRecordings = 0;
  final _featherBands = <({Rect rect, int surfaces})>[];
  ui.Image? _frozenImage;
  ui.Picture? _frozenPicture;
  (
    Rect,
    BorderRadius,
    Path?,
    List<double>,
    LiquidGlassStyle,
    LiquidGlassRim?,
    ui.FragmentProgram?,
    LiquidGlassGlow,
    bool,
  )?
  _frozenKey;

  bool _freezeCaptured() {
    final key = (
      rect,
      corners,
      outline,
      profile,
      style,
      rim,
      program,
      glow,
      _simpleBlur,
    );
    if (_frozenPicture != null && _frozenKey == key) return true;
    if (_frozenPicture != null) _thawCaptured();
    final captured = _freezeBody;
    if (captured == null || rect.isEmpty || _capturedRect != rect) return false;
    final scale = math.min(
      _coveredPixelsPerDp,
      _maxCoveredSide / rect.longestSide,
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(scale)
      ..translate(-rect.left, -rect.top)
      ..drawPicture(captured);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      math.max(1, (rect.width * scale).ceil()),
      math.max(1, (rect.height * scale).ceil()),
    );
    picture.dispose();
    final frozen = ui.PictureRecorder();
    final canvas = Canvas(frozen);
    if (outline case final path?) {
      canvas.clipPath(path);
    } else {
      canvas.clipRSuperellipse(corners.toRSuperellipse(rect));
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.low,
    );
    _frozenImage = image;
    _frozenPicture = frozen.endRecording();
    _frozenKey = key;
    _freezeBody?.dispose();
    _freezeBody = null;
    return true;
  }

  void _thawCaptured() {
    _coveredKey = null;
    if (_frozenPicture == null) return;
    _dropCaptured();
    _frozenPicture?.dispose();
    _frozenPicture = null;
    _frozenImage?.dispose();
    _frozenImage = null;
    _frozenKey = null;
  }

  void _captureFrozen(int pass) {
    _coveredKey = null;
    _plainKey = null;
    _capturedPass = pass;
    _featherBands.clear();
    if (_showingFrozen) return;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPicture(_frozenPicture!);
    _hold(recorder.endRecording());
    _captureKey = null;
    _showingFrozen = true;
  }

  void _paintPlain(Canvas canvas, LiquidGlassStyle style) {
    final paint = Paint()..color = style.tint;
    if (outline case final path?) {
      canvas.drawPath(path, paint);
    } else {
      canvas.drawRSuperellipse(corners.toRSuperellipse(rect), paint);
    }
  }

  void _paintCovered(
    Canvas canvas,
    LiquidGlassStyle style,
    Path? covered,
    Path? plain,
  ) {
    if (_frozenPicture != null) {
      canvas.save();
      if (covered != null) canvas.clipPath(covered, doAntiAlias: false);
      canvas.drawPicture(_frozenPicture!);
      canvas.restore();
    }
    if (plain == null) return;
    canvas.save();
    canvas.clipPath(plain, doAntiAlias: false);
    _paintPlain(canvas, style);
    canvas.restore();
  }

  void _paintBand(
    Canvas canvas,
    LiquidGlassStyle style,
    Path covered,
    List<_GlassFeather> group,
  ) {
    if (group.every((feather) => !feather.plain)) {
      if (_frozenPicture != null) canvas.drawPicture(_frozenPicture!);
      return;
    }
    var frozen = covered;
    for (final feather in group.where((feather) => !feather.plain)) {
      frozen = Path.combine(PathOperation.union, frozen, feather.path);
    }
    canvas.save();
    canvas.clipPath(
      Path.combine(PathOperation.difference, Path()..addRect(rect), frozen),
      doAntiAlias: false,
    );
    _paintPlain(canvas, style);
    canvas.restore();
    if (_frozenPicture != null && !frozen.getBounds().isEmpty) {
      canvas.save();
      canvas.clipPath(frozen, doAntiAlias: false);
      canvas.drawPicture(_frozenPicture!);
      canvas.restore();
    }
  }

  void _capturePlain(int pass, LiquidGlassStyle style) {
    _coveredKey = null;
    final key = (rect, corners, outline, profile, style.tint);
    _capturedPass = pass;
    if (_plainKey == key) return;
    _thawCaptured();
    _dropCaptured();
    _capturedPass = pass;
    final recorder = ui.PictureRecorder();
    _paintPlain(Canvas(recorder), style);
    _hold(recorder.endRecording());
    _capturedRect = rect;
    _plainKey = key;
  }

  void _captureCovered(
    int pass,
    LiquidGlassStyle style,
    Path? covered,
    Path? plain,
    List<Object?> coverageKey,
    List<_GlassFeather> feathers,
  ) {
    if (covered == null && feathers.every((feather) => feather.plain)) {
      _capturePlain(pass, style);
      return;
    }
    _capturedPass = pass;
    _featherBands.clear();
    _plainKey = null;
    final key = <Object?>[
      rect,
      corners,
      outline,
      profile,
      style,
      _frozenPicture,
      ...coverageKey,
    ];
    if (_captured != null && listEquals(_coveredKey, key)) return;
    var priority = covered ?? Path();
    for (final feather in feathers.where((feather) => !feather.plain)) {
      priority = Path.combine(PathOperation.union, priority, feather.path);
    }
    final recorder = ui.PictureRecorder();
    _paintCovered(
      Canvas(recorder),
      style,
      priority,
      plain == null
          ? null
          : Path.combine(PathOperation.difference, plain, priority),
    );
    _hold(recorder.endRecording());
    _capturedRect = rect;
    _captureKey = null;
    _showingFrozen = false;
    _coveredKey = key;
    assert(() {
      _coveredRecordings++;
      return true;
    }());
  }

  (
    ui.Image,
    ui.Image?,
    Path?,
    BlendMode,
    ui.FragmentProgram?,
    List<double>,
    List<Object?>,
  )?
  _captureKey;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void dispose() {
    _frost?.dispose();
    _thawCaptured();
    _dropCaptured();
    super.dispose();
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_skipped > 0) {
      return;
    }
    if (_capturedPass == _LiquidGlassHostLayer._activePass) {
      if (_captured case final picture?) {
        assert(() {
          if (_captureKey != null && !_showingFrozen) {
            if (_simpleBlur) {
              LiquidGlassDebug.standardBlurDraws++;
            } else if (_captureDisplaces) {
              LiquidGlassDebug.displacedDraws++;
            } else if (style.refraction != 0) {
              LiquidGlassDebug.refractionFallbackDraws++;
            }
          }
          return true;
        }());
        builder.addPicture(Offset.zero, picture);
      }
      return;
    }
    _dropCaptured();
    _addFrost(builder);
  }

  /// The uniforms from the pane's shape on, after where it and its texture
  /// lie.
  List<double> _look(LiquidGlassStyle style) {
    final skipRim = LiquidGlassDebug.skipRimOverride != false;
    final key = (
      rect.size,
      corners,
      style,
      glow,
      outline != null,
      rim,
      fade,
      skipRim,
    );
    if (_lookKey == key &&
        listEquals(_lookProfile, profile) &&
        listEquals(_lookGoo, goo)) {
      return _lookValues;
    }
    assert(() {
      _debugLookComputations++;
      LiquidGlassDebug.lookRecomputes++;
      if (rim != null) _debugRimComputations++;
      return true;
    }());
    final inner = outline == null && skipRim
        ? liquidGlassInner(
            Offset.zero & rect.size,
            [
              corners.topLeft.x,
              corners.topRight.x,
              corners.bottomRight.x,
              corners.bottomLeft.x,
            ].reduce(math.max),
            rect.size,
            style,
            shine: rim != null,
          )
        : Rect.zero;
    final values = [
      rect.width,
      rect.height,
      style.bevel,
      style.blur,
      corners.topLeft.x,
      corners.topRight.x,
      corners.bottomRight.x,
      corners.bottomLeft.x,
      ..._cornerCurves(),
      style.refraction,
      style.saturation,
      style.brightness,
      style.tint.r,
      style.tint.g,
      style.tint.b,
      style.tint.a,
      style.rim,
      style.rimWidth,
      style.endShade,
      glow.center.dx,
      glow.center.dy,
      glow.strength,
      style.contrast,
      glow.reach,
      glow.wash,
      style.hairline,
      style.dispersion,
      style.rimBlur,
      style.rimTail,
      style.rimFocus,
      style.rimAdded,
      style._hairlineSide,
      identical(goo, _noGoo) ? (outline == null ? 0.0 : 1.0) : 2.0,
      ...profile,
      ...rim?._uniforms(rect.size, corners.topLeft.x) ?? _noShine,
      ...goo,
      style.ground.r,
      style.ground.g,
      style.ground.b,
      fade,
      inner.left,
      inner.top,
      inner.right,
      inner.bottom,
    ];
    _lookKey = key;
    _lookGoo = goo;
    _lookProfile = identical(profile, _flatProfile)
        ? profile
        : List<double>.of(profile);
    _lookHasNaN = values.any((value) => value.isNaN);
    return _lookValues = values;
  }

  void _addFrost(ui.SceneBuilder builder) {
    assert(() {
      if (!_simpleBlur && style.refraction != 0) {
        LiquidGlassDebug.refractionFallbackDraws++;
      }
      return true;
    }());
    final key = (rect, corners, outline, style, rim, fade, fallbackTint);
    if (_frost == null || key != _frostKey) {
      _frost?.dispose();
      _frost = _paintFrost();
      _frostKey = key;
    }
    if (outline case final outline?) {
      builder.pushClipPath(outline);
    } else {
      builder.pushClipRSuperellipse(corners.toRSuperellipse(rect));
    }
    builder.addPicture(Offset.zero, _frost!);
    builder.pop();
  }

  bool _sameCaptureUniforms(
    List<double> previous,
    List<double> values,
    int lookStart,
  ) {
    if (previous is _CaptureUniforms &&
        values is _CaptureUniforms &&
        previous.prefix.length == values.prefix.length &&
        identical(previous.look, values.look)) {
      return listEquals(previous.prefix, values.prefix);
    }
    assert(() {
      if (!_simpleBlur && !identical(previous, values)) {
        values = _UniformComparisonList(values, lookStart, () {
          _debugLookValuesCompared++;
        });
      }
      return true;
    }());
    return listEquals(previous, values);
  }

  /// Draws the pane from [atlas], where a host laid out what lies behind it,
  /// until the next pass of the host; [mapping] places the pane's slot.
  void _captureFrom(
    int pass,
    ui.Image atlas,
    List<double> mapping,
    BlendMode blendMode,
    LiquidGlassStyle style, {
    Path? visible,
    List<Object?> coverageKey = const [],
    List<_GlassFeather> feathers = const [],
    Path? covered,
    Path? plain,
    bool prepareFreeze = false,
    Color veil = Colors.transparent,
    ui.Image? contrast,
    double contrastX = -1,
  }) {
    _capturedPass = pass;
    _showingFrozen = false;
    _coveredKey = null;
    _plainKey = null;
    if (plain != null && covered != null) {
      plain = Path.combine(PathOperation.difference, plain, covered);
    }
    final program = _simpleBlur ? null : this.program;
    _captureDisplaces = program != null && style.refraction != 0;
    final prefix = <double>[
      atlas.width.toDouble(),
      atlas.height.toDouble(),
      -rect.left,
      -rect.top,
      1,
      1,
      ...mapping,
      veil.r,
      veil.g,
      veil.b,
      veil.a,
      contrastX,
      0.5,
    ];
    final lookOffset = prefix.length;
    final List<double> uniforms;
    if (_simpleBlur) {
      uniforms = prefix
        ..add(style.tint.r)
        ..add(style.tint.g)
        ..add(style.tint.b)
        ..add(style.tint.a);
    } else {
      final look = _look(style);
      // NaN must keep the original element-wise comparison and rewrite behavior.
      if (_lookHasNaN) {
        uniforms = prefix..addAll(look);
        assert(() {
          _debugLookValuesPacked += uniforms.length - 6 - mapping.length;
          return true;
        }());
      } else {
        uniforms = _CaptureUniforms(prefix, look);
      }
    }
    assert(() {
      _debugUniformPasses++;
      return true;
    }());
    if (_captureKey
        case (
              final image,
              final contrastImage,
              final path,
              final mode,
              final shaded,
              final values,
              final coverage,
            )?
        when _captured != null &&
            identical(image, atlas) &&
            identical(contrastImage, contrast) &&
            identical(path, outline) &&
            mode == blendMode &&
            identical(shaded, program) &&
            _sameCaptureUniforms(values, uniforms, lookOffset) &&
            listEquals(coverage, coverageKey)) {
      _captureKey = (
        atlas,
        contrast,
        outline,
        blendMode,
        program,
        uniforms,
        coverageKey,
      );
      if (program != null && _captureShader != null) {
        _captureUniforms = uniforms;
      }
      return;
    }
    if (program != null && _captureShader == null) {
      _captureUniforms = const [];
      _captureSampler = null;
      _contrastSampler = null;
      assert(() {
        _debugShaderCreations++;
        _debugWrittenFloats = const [];
        _debugWrittenSampler = null;
        return true;
      }());
    }
    final shader = program == null
        ? null
        : (_captureShader ??= program.fragmentShader());
    if (shader != null) {
      if (!identical(_captureSampler, atlas)) {
        shader.setImageSampler(0, atlas, filterQuality: FilterQuality.low);
        _captureSampler = atlas;
        assert(() {
          _debugSamplerWrites++;
          if (identical(_debugWrittenSampler, atlas)) {
            _debugUnchangedSamplerWrites++;
          }
          _debugWrittenSampler = atlas;
          return true;
        }());
      }
      final colorSource = contrast ?? atlas;
      if (!identical(_contrastSampler, colorSource)) {
        shader.setImageSampler(
          1,
          colorSource,
          filterQuality: FilterQuality.none,
        );
        _contrastSampler = colorSource;
      }
      final uploaded = _captureUniforms;
      final compared =
          uniforms is _CaptureUniforms &&
              uploaded is _CaptureUniforms &&
              uniforms.prefix.length == uploaded.prefix.length &&
              identical(uniforms.look, uploaded.look)
          ? uniforms.prefix
          : uniforms;
      for (final (index, value) in compared.indexed) {
        assert(() {
          if (index >= lookOffset && _captureUniforms.length > index) {
            _debugLookValuesCompared++;
          }
          return true;
        }());
        if (_captureUniforms.length <= index ||
            _captureUniforms[index] != value) {
          shader.setFloat(index, value);
          assert(() {
            _debugFloatWrites++;
            if (_debugWrittenFloats.length > index &&
                _debugWrittenFloats[index] == value) {
              _debugUnchangedFloatWrites++;
            }
            return true;
          }());
        }
      }
      _captureUniforms = uniforms;
      assert(() {
        _debugUniformCount = uniforms.length;
        _debugWrittenFloats = uniforms;
        return true;
      }());
    }
    void paintLive(Canvas canvas) {
      if (shader == null) {
        _frostFrom(canvas, atlas, mapping, blendMode, style, veil);
      } else {
        final paint = Paint()
          ..shader = shader
          ..blendMode = blendMode;
        if (outline case final path?) {
          canvas.drawPath(path, paint);
        } else {
          canvas.drawRSuperellipse(corners.toRSuperellipse(rect), paint);
        }
      }
    }

    if (prepareFreeze) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      if (shader == null) {
        _frostFrom(
          canvas,
          atlas,
          mapping,
          blendMode,
          style,
          veil,
          clipShape: false,
        );
      } else {
        canvas.drawRect(
          rect,
          Paint()
            ..shader = shader
            ..blendMode = blendMode,
        );
      }
      _freezeBody?.dispose();
      _freezeBody = recorder.endRecording();
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _featherBands.clear();
    if (visible != null &&
        feathers.isNotEmpty &&
        (_frozenPicture != null ||
            plain != null ||
            feathers.any((feather) => feather.plain))) {
      _paintFeathered(
        canvas,
        covered ?? Path(),
        plain,
        feathers,
        paintLive,
        style,
      );
    } else {
      if (visible != null) {
        _paintCovered(canvas, style, covered, plain);
        canvas.clipPath(visible);
      }
      paintLive(canvas);
    }
    _hold(recorder.endRecording());
    _capturedRect = rect;
    _captureKey = (
      atlas,
      contrast,
      outline,
      blendMode,
      program,
      uniforms,
      coverageKey,
    );
  }

  void _paintFeathered(
    Canvas canvas,
    Path frozenCoverage,
    Path? plain,
    List<_GlassFeather> feathers,
    void Function(Canvas) paintLive,
    LiquidGlassStyle style,
  ) {
    final covered = plain == null
        ? frozenCoverage
        : Path.combine(PathOperation.union, frozenCoverage, plain);
    final groups = <List<_GlassFeather>>[];
    for (final feather in feathers) {
      var bounds = feather.path.getBounds().intersect(rect);
      if (bounds.isEmpty) continue;
      final group = [feather];
      for (var index = 0; index < groups.length;) {
        final other = groups[index]
            .map((mask) => mask.path.getBounds())
            .reduce((a, b) => a.expandToInclude(b))
            .intersect(rect);
        if (bounds.overlaps(other)) {
          group.addAll(groups.removeAt(index));
          bounds = bounds.expandToInclude(other);
          index = 0;
        } else {
          index++;
        }
      }
      groups.add(group);
    }
    var strips = Path();
    for (final group in groups) {
      for (final feather in group) {
        strips = Path.combine(PathOperation.union, strips, feather.path);
      }
    }
    strips = Path.combine(
      PathOperation.intersect,
      strips,
      Path()..addRect(rect),
    );
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      strips,
    );
    final liveRegion = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      covered,
    );
    canvas
      ..save()
      ..clipPath(outside, doAntiAlias: false)
      ..save()
      ..clipPath(covered, doAntiAlias: false);
    _paintCovered(canvas, style, frozenCoverage, plain);
    canvas
      ..restore()
      ..clipPath(liveRegion, doAntiAlias: false);
    paintLive(canvas);
    canvas.restore();
    for (final group in groups) {
      var strip = Path();
      for (final feather in group) {
        strip = Path.combine(PathOperation.union, strip, feather.path);
      }
      strip = Path.combine(
        PathOperation.intersect,
        strip,
        Path()..addRect(rect),
      );
      final bounds = strip.getBounds();
      final simple =
          group.length == 1 &&
          Path.combine(
            PathOperation.intersect,
            covered,
            strip,
          ).getBounds().isEmpty;
      _featherBands.add((rect: bounds, surfaces: simple ? 3 : 5));
      canvas
        ..save()
        ..clipPath(strip, doAntiAlias: false)
        ..saveLayer(bounds, Paint())
        ..saveLayer(bounds, Paint());
      _paintBand(canvas, style, frozenCoverage, group);
      if (simple) {
        group.single.mask(canvas, inverse: true);
      } else {
        _maskFeather(canvas, bounds, covered, group, BlendMode.dstOut);
      }
      canvas
        ..restore()
        ..saveLayer(bounds, Paint()..blendMode = BlendMode.plus);
      paintLive(canvas);
      if (simple) {
        group.single.mask(canvas);
      } else {
        _maskFeather(canvas, bounds, covered, group, BlendMode.dstIn);
      }
      canvas
        ..restore()
        ..restore()
        ..restore();
    }
  }

  void _maskFeather(
    Canvas canvas,
    Rect bounds,
    Path covered,
    List<_GlassFeather> feathers,
    BlendMode mode,
  ) {
    canvas
      ..saveLayer(bounds, Paint()..blendMode = mode)
      ..drawRect(bounds, Paint()..color = Colors.white);
    for (final feather in feathers) {
      feather.mask(canvas);
    }
    canvas
      ..drawPath(
        covered,
        Paint()
          ..color = Colors.white
          ..blendMode = BlendMode.dstOut
          ..isAntiAlias = false,
      )
      ..restore();
  }

  /// Frosts the pane, without bending it, from the part of [atlas] behind it,
  /// which holds its blur already.
  void _frostFrom(
    Canvas canvas,
    ui.Image atlas,
    List<double> mapping,
    BlendMode blendMode,
    LiquidGlassStyle style,
    Color veil, {
    bool clipShape = true,
  }) {
    canvas.save();
    if (clipShape) {
      if (outline case final outline?) {
        canvas.clipPath(outline);
      } else {
        canvas.clipRSuperellipse(corners.toRSuperellipse(rect));
      }
    }
    final saturate = _simpleBlur
        ? null
        : ColorFilter.matrix(_optics(style.saturation, style.brightness));
    void drawSlot(int from, Paint paint) => canvas.drawImageRect(
      atlas,
      Rect.fromLTWH(
        -mapping[from] / mapping[from + 2],
        -mapping[from + 1] / mapping[from + 3],
        rect.width / mapping[from + 2],
        rect.height / mapping[from + 3],
      ),
      rect,
      paint
        ..filterQuality = FilterQuality.low
        ..colorFilter = saturate,
    );
    if (fade < 1) {
      canvas.saveLayer(
        rect,
        Paint()
          ..color = Colors.white.withValues(alpha: fade)
          ..blendMode = blendMode,
      );
    }
    drawSlot(0, Paint()..blendMode = fade < 1 ? BlendMode.srcOver : blendMode);
    final haze = mapping[_hazeShare];
    if (haze > 0) {
      drawSlot(_hazeSample, Paint()..color = Color.fromRGBO(0, 0, 0, haze));
    }
    if (veil.a > 0) canvas.drawRect(rect, Paint()..color = veil);
    if (_simpleBlur) {
      canvas.drawRect(rect, Paint()..color = style.tint);
    } else {
      _drawFrost(canvas, rectangularFill: !clipShape, applyFade: false);
    }
    if (fade < 1) canvas.restore();
    canvas.restore();
  }

  /// Draws nothing until the next pass of the host, as nothing of the pane
  /// shows.
  void _captureNothing(int pass) {
    _capturedPass = pass;
    _thawCaptured();
    _dropCaptured();
  }

  void _trimCapture({bool preserveFrozen = false}) {
    if (!preserveFrozen) _thawCaptured();
    _dropCaptured();
    _held = null;
    _heldHaze = null;
    _capturedPass = -1;
  }

  void _dropCaptured() {
    _coveredKey = null;
    _plainKey = null;
    _showingFrozen = false;
    _featherBands.clear();
    _hold(null);
    _freezeBody?.dispose();
    _freezeBody = null;
    _capturedRect = Rect.zero;
    _captureKey = null;
    _captureShader?.dispose();
    _captureShader = null;
    _captureUniforms = const [];
    _captureSampler = null;
    _contrastSampler = null;
    _lookKey = null;
    _lookValues = const [];
    _lookProfile = const [];
    _lookHasNaN = false;
    assert(() {
      _debugWrittenFloats = const [];
      _debugWrittenSampler = null;
      return true;
    }());
  }

  void _hold(ui.Picture? captured) {
    if ((captured == null) != (_captured == null)) {
      _capturesHeld += captured == null ? -1 : 1;
    }
    _captured?.dispose();
    _captured = captured;
  }

  ui.Picture _paintFrost() {
    final recorder = ui.PictureRecorder();
    _drawFrost(Canvas(recorder), tint: style.tint.a == 0 ? fallbackTint : null);
    return recorder.endRecording();
  }

  void _drawFrost(
    Canvas canvas, {
    bool rectangularFill = false,
    bool applyFade = true,
    Color? tint,
  }) {
    final strength = applyFade ? fade : 1.0;
    final color = tint ?? style.tint;
    final fill = Paint()..color = color.withValues(alpha: color.a * strength);
    if (_simpleBlur) {
      if (rectangularFill) {
        canvas.drawRect(rect, fill);
      } else if (outline case final path?) {
        canvas.drawPath(path, fill);
      } else {
        canvas.drawRSuperellipse(corners.toRSuperellipse(rect), fill);
      }
      return;
    }
    final rim = style.rim;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = style.rimWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: rim),
          Colors.white.withValues(alpha: rim * 0.15),
          Colors.white.withValues(alpha: rim * 0.5),
        ],
      ).createShader(rect);
    final hairline = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black.withValues(
        alpha: (style.hairline + style._hairlineSide) / 2 * 0.3,
      );
    if (rectangularFill) canvas.drawRect(rect, fill);
    if (outline case final outline?) {
      // The clip keeps the inner half of a stroke twice as wide.
      if (!rectangularFill) canvas.drawPath(outline, fill);
      canvas
        ..drawPath(outline, stroke..strokeWidth = style.rimWidth * 2)
        ..drawPath(outline, hairline..strokeWidth = _hairlineWidth * 2);
    } else {
      final shape = corners.toRSuperellipse(rect);
      if (!rectangularFill) canvas.drawRSuperellipse(shape, fill);
      canvas
        ..drawRSuperellipse(shape.deflate(style.rimWidth / 2), stroke)
        ..drawRSuperellipse(
          shape.deflate(_hairlineWidth / 2),
          hairline..strokeWidth = _hairlineWidth,
        );
      this.rim?._paintShine(canvas, rect, corners.topLeft.x);
    }
  }
}

@visibleForTesting
Rect liquidGlassInner(
  Rect inscribed,
  double radius,
  Size size,
  LiquidGlassStyle style, {
  required bool shine,
}) {
  if (style.refraction < 0 || style.endShade != 0) {
    return Rect.zero;
  }
  final halfMinor = size.shortestSide / 2;
  final rimReach = [
    _rimReach,
    _hairlineWidth + style.rimWidth,
    if (shine) _shineBands.last.depth + _shineBands.last.width,
  ].reduce(math.max);
  final shaderBevel = math.min(style.bevel, halfMinor / 2);
  final depth = math.max(shaderBevel, rimReach + _cornerGap * halfMinor) + 0.01;
  final withinCornerArc = math.max(radius - depth, 0) * (1 - math.sqrt1_2);
  final inner = inscribed.deflate(depth + withinCornerArc);
  return inner.isEmpty ? Rect.zero : inner;
}

/// How far [outline] reaches from [center] along [_profileTurns] even turns,
/// the first toward +x and the rest toward +y, as the shader reads it.
@visibleForTesting
List<double> liquidGlassProfile(Path outline, Offset center) {
  const step = 2 * math.pi / _profileTurns;
  final profile = List<double>.filled(_profileTurns, 0);
  void cross(Offset from, Offset to) {
    final start = from.direction;
    var span = to.direction - start;
    if (span > math.pi) {
      span -= 2 * math.pi;
    } else if (span <= -math.pi) {
      span += 2 * math.pi;
    }
    final edge = to - from;
    final first = (math.min(start, start + span) / step).ceil();
    final last = (math.max(start, start + span) / step).floor();
    for (var turn = first; turn <= last; turn++) {
      final ray = Offset.fromDirection(turn * step);
      final facing = ray.dx * edge.dy - ray.dy * edge.dx;
      profile[turn % _profileTurns] = facing.abs() < 1e-9
          ? math.max(from.distance, to.distance)
          : (from.dx * edge.dy - from.dy * edge.dx) / facing;
    }
  }

  for (final metric in outline.computeMetrics()) {
    final samples = math.max(_profileTurns * 4, metric.length.ceil());
    Offset pointAt(int index) =>
        metric.getTangentForOffset(metric.length * index / samples)!.position -
        center;
    var previous = pointAt(0);
    for (var index = 1; index <= samples; index++) {
      final next = pointAt(index);
      cross(previous, next);
      previous = next;
    }
  }
  return profile;
}

@visibleForTesting
List<double> liquidGlassCornerCurves(Size size, BorderRadius corners) => [
  for (final radius in [
    corners.topLeft.x,
    corners.topRight.x,
    corners.bottomRight.x,
    corners.bottomLeft.x,
  ])
    ..._cornerCurve(size.width / 2, size.height / 2, radius),
];

List<double> _cornerCurve(double halfWidth, double halfHeight, double radius) {
  final along = _superellipseOctant(halfWidth, radius);
  final across = _superellipseOctant(halfHeight, radius);
  return [
    along.n,
    along.joint.dx,
    along.joint.dy,
    along.radius,
    across.n,
    across.joint.dx,
    across.joint.dy,
    across.radius,
    along.center.dx,
    along.center.dy,
    across.center.dx,
    across.center.dy,
  ];
}

typedef _Octant = ({double n, Offset joint, Offset center, double radius});

const _Octant _noOctant = (
  n: 0,
  joint: Offset.zero,
  center: Offset.zero,
  radius: 0,
);

/// ComputeOctant in impeller/geometry/round_superellipse_param.cc, which the
/// shader's cornerInset follows.
_Octant _superellipseOctant(double a, double radius) {
  if (radius <= 1e-3) {
    return (n: 0, joint: Offset.zero, center: Offset.zero, radius: 0);
  }
  final (n, jointAt) = _octantFit(a * 2 / radius);
  final joint = Offset(
    jointAt * a,
    math.pow(1 - math.pow(jointAt, n), 1 / n) * a,
  );
  final tangent = math.pow(joint.dx / joint.dy, n - 1);
  final diagonal = (joint.dx - tangent * joint.dy) / (1 - tangent);
  final meet = a - _octantGap * radius;
  final arc = (meet - diagonal) * math.sqrt2;
  final chord = Offset(meet, meet) - joint;
  final reach = math.sqrt(math.max(0, arc * arc - chord.distanceSquared / 4));
  final center =
      (joint + Offset(meet, meet)) / 2 +
      Offset(chord.dy, -chord.dx) / chord.distance * reach;
  return (n: n, joint: joint, center: center, radius: arc);
}

const _octantGap = 1 - math.sqrt1_2;

/// By the ratio of an octant's side to its radius: n, and 1 / (1 - xJ / a).
const _octantFits = [
  (2.0, 2.00000000, 1.13276676),
  (2.1, 2.18349805, 1.20311921),
  (2.2, 2.33888662, 1.28698796),
  (2.3, 2.48660575, 1.36351941),
  (2.4, 2.62226596, 1.44717976),
  (2.5, 2.75148990, 1.53385819),
  (3.0, 3.36298265, 1.98288283),
  (3.5, 4.08649929, 2.23811846),
  (4.0, 4.85481134, 2.47563463),
  (4.5, 5.62945551, 2.72948597),
  (5.0, 6.43023796, 2.98020421),
];

(double, double) _octantFit(double ratio) {
  final (lastRatio, lastN, lastK) = _octantFits.last;
  final past = ratio - lastRatio;
  if (past > 0) {
    return (lastN + 1.559599389 * past, 1 - 1 / (lastK + 0.522807185 * past));
  }
  var index = 0;
  while (index < _octantFits.length - 2 && ratio > _octantFits[index + 1].$1) {
    index++;
  }
  final (r0, n0, k0) = _octantFits[index];
  final (r1, n1, k1) = _octantFits[index + 1];
  final t = math.max(0.0, (ratio - r0) / (r1 - r0));
  return (ui.lerpDouble(n0, n1, t)!, 1 - 1 / ui.lerpDouble(k0, k1, t)!);
}

List<double> _optics(double saturation, double brightness) {
  final red = 0.2126 * brightness;
  final green = 0.7152 * brightness;
  final blue = 0.0722 * brightness;
  final rest = 1 - saturation;
  final kept = saturation * brightness;
  return [
    red * rest + kept, green * rest, blue * rest, 0, 0, //
    red * rest, green * rest + kept, blue * rest, 0, 0,
    red * rest, green * rest, blue * rest + kept, 0, 0,
    0, 0, 0, 1, 0,
  ];
}
