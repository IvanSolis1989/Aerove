import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aerove_concord/common/aurora.dart';
import 'package:aerove_concord/common/context.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart' show ThemeProps;
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/state.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'theme_summary.dart';

part 'theme_preview_sketch.dart';

Widget? auroraThemePreview(
  BuildContext context,
  ThemeProps theme,
  Brightness brightness, {
  bool? pureBlack,
}) => theme.auroraEnabled && !MediaQuery.highContrastOf(context)
    ? SeededAuroraWallpaper(
        colors: [for (final color in theme.auroraColors) Color(color)],
        seed: theme.auroraSeed,
        brightness: brightness,
        pureBlack: pureBlack ?? theme.pureBlack,
      )
    : null;

class PreviewChoice<T> {
  const PreviewChoice({
    required this.value,
    required this.label,
    required this.pictogram,
    this.subtitle,
  });

  final T value;
  final String label;
  final String? subtitle;
  final Widget pictogram;
}

class PreviewChoiceGroup<T> extends StatelessWidget {
  const PreviewChoiceGroup({
    super.key,
    required this.info,
    required this.choices,
    required this.value,
    required this.onChanged,
  });

  final Info info;
  final List<PreviewChoice<T>> choices;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoHeader(info: info),
        Padding(
          padding: context.listInsets.page(top: infoSectionContentGap),
          child: generateGroup([
            for (final choice in choices)
              DecorationListItem(
                leading: ExcludeSemantics(child: choice.pictogram),
                title: GlassText(choice.label),
                subtitle: switch (choice.subtitle) {
                  final text? => GlassText(text),
                  null => null,
                },
                isSelected: choice.value == value,
                trailing: choice.value == value ? const SelectionCheck() : null,
                onPressed: () => onChanged(choice.value),
              ),
          ]),
        ),
      ],
    );
  }
}

/// The foot of a [MiniScreen], where the options differ, drawn at the size of
/// an icon.
class MiniScreenThumb extends StatelessWidget {
  const MiniScreenThumb({super.key, required this.screen});

  static const Size _screenSize = Size(96, 128);
  static const double _shownHeight = 66;
  static const double _height = 30;

  final Widget screen;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _height,
      width: _height * _screenSize.width / _shownHeight,
      child: ClipRSuperellipse(
        borderRadius: AppRadius.sm,
        child: FittedBox(
          child: SizedBox(
            width: _screenSize.width,
            height: _shownHeight,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.bottomCenter,
                minHeight: _screenSize.height,
                maxHeight: _screenSize.height,
                child: screen,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorSchemeTween extends Tween<ColorScheme> {
  _ColorSchemeTween({super.end});

  @override
  ColorScheme lerp(double t) => ColorScheme.lerp(begin!, end!, t);
}

/// The home page as the theme settings will draw it; its destinations can be
/// tapped to try the tab animation.
class ThemeLivePreview extends ConsumerStatefulWidget {
  const ThemeLivePreview({super.key});

  @override
  ConsumerState<ThemeLivePreview> createState() => _ThemeLivePreviewState();
}

class _ThemeLivePreviewState extends ConsumerState<ThemeLivePreview>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 300);

  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: kTabScrollDuration,
  );
  late final CurvedAnimation _slideCurve = CurvedAnimation(
    parent: _slide,
    curve: Curves.easeOut,
  );
  int _selected = 0;
  int? _previous;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      appSettingProvider.select((state) => state.tabAnimation),
      (_, _) => _select((_selected + 1) % MiniScreen.destinationCount),
    );
  }

  Future<void> _select(int index) async {
    if (index == _selected) {
      return;
    }
    final tabAnimation = ref.read(appSettingProvider).tabAnimation;
    final fade = tabAnimation == TabAnimation.fade;
    final duration = context.motionDuration(
      fade ? fadeTabDuration : kTabScrollDuration,
    );
    if (duration == Duration.zero) {
      _slide.stop();
      setState(() {
        _selected = index;
        _previous = null;
      });
      return;
    }
    _slide.duration = duration;
    _slideCurve.curve = fade ? fadeTabCurve : Curves.easeOut;
    setState(() {
      _previous = _selected;
      _selected = index;
    });
    await _slide.forward(from: 0).orCancel.catchError((_) {});
    if (mounted && _selected == index) {
      setState(() => _previous = null);
    }
  }

  @override
  void dispose() {
    _slideCurve.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(
      themeSettingProvider.select((state) => state.themeMode),
    );
    final brightness = switch (themeMode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    final floatingBar = ref.watch(
      appSettingProvider.select((state) => state.floatingNavigationBar),
    );
    final tabAnimation = ref.watch(
      appSettingProvider.select((state) => state.tabAnimation),
    );
    final appearance = ref.watch(
      themeSettingProvider.select(
        (state) => (
          material: state.liquidGlass,
          aurora: state.auroraEnabled,
          colors: state.auroraColors,
          seed: state.auroraSeed,
          pureBlack: state.pureBlack,
        ),
      ),
    );
    final contrast = MediaQuery.highContrastOf(context);
    final colorScheme = ref
        .watch(genColorSchemeProvider(brightness))
        .toPureBlack(appearance.aurora && contrast && appearance.pureBlack);
    final material = contrast ? LiquidGlassMode.none : appearance.material;
    final wallpaper = appearance.aurora && !contrast
        ? SeededAuroraWallpaper(
            colors: [for (final color in appearance.colors) Color(color)],
            seed: appearance.seed,
            brightness: brightness,
            pureBlack: appearance.pureBlack,
          )
        : null;
    final duration = context.motionDuration(_duration);
    return ThemeSummary(
      colorScheme: colorScheme,
      floating: floatingBar,
      screen: AspectRatio(
        aspectRatio: 9 / 17,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            shape: AppShape.lg,
            shadows: dockShadows(context.colorScheme),
          ),
          child: TweenAnimationBuilder<ColorScheme>(
            key: ValueKey(appearance.aurora),
            tween: _ColorSchemeTween(end: colorScheme),
            duration: duration,
            builder: (_, colorScheme, _) => AnimatedSwitcher(
              duration: duration,
              child: AnimatedBuilder(
                key: ValueKey((floatingBar, material, wallpaper != null)),
                animation: _slideCurve,
                builder: (_, _) => MiniScreen(
                  colorScheme: colorScheme,
                  floatingBar: floatingBar,
                  material: material,
                  wallpaper: wallpaper,
                  selected: _selected,
                  previous: _previous,
                  progress: _previous == null ? 1 : _slideCurve.value,
                  tabAnimation: tabAnimation,
                  onSelect: _select,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _MiniPage { dashboard, proxies, profiles, tools }

/// A phone-shaped sketch of the home page, drawn in [colorScheme].
///
/// With [previous], the page is caught [progress] of the way through a switch
/// from it, drawn as [tabAnimation] moves the pages.
class MiniScreen extends ConsumerWidget {
  const MiniScreen({
    super.key,
    required this.colorScheme,
    required this.floatingBar,
    this.material = LiquidGlassMode.none,
    this.wallpaper,
    this.selected = 0,
    this.previous,
    this.progress = 1,
    this.tabAnimation = TabAnimation.slide,
    this.onSelect,
  });

  static const int destinationCount = 4;

  final ColorScheme colorScheme;
  final bool floatingBar;

  final LiquidGlassMode material;
  final Widget? wallpaper;

  final int selected;
  final int? previous;
  final double progress;
  final TabAnimation tabAnimation;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contrast = MediaQuery.highContrastOf(context);
    final material = effectiveSurfaceMaterial(
      this.material,
      highContrast: contrast,
    );
    final wallpaper = contrast ? null : this.wallpaper;
    final thumbnail = onSelect == null && wallpaper is SeededAuroraWallpaper
        ? ref.watch(_thumbnailAuroraProvider(_thumbnailKey(wallpaper)))
        : null;
    final glass = material != LiquidGlassMode.none;
    final auroraInk = wallpaper != null && onSelect != null;
    final inksSketch = auroraInk && ui.ImageFilter.isShaderFilterSupported;
    final capturesBackdrop = glass || auroraInk;
    final backdrop = ColoredBox(
      color: SurfaceLevel.page.colorOf(colorScheme),
      child: thumbnail == null
          ? wallpaper
          : LiquidGlassColorSource(
              child: CustomPaint(painter: _ThumbnailWallpaper(thumbnail)),
            ),
    );
    return Theme(
      data: Theme.of(context).copyWith(colorScheme: colorScheme),
      child: LiquidGlassScope(
        enabled: glass,
        quality: material == LiquidGlassMode.ultra
            ? LiquidGlassQuality.ultra
            : LiquidGlassQuality.standard,
        foregroundEnabled: auroraInk,
        child: LiquidGlassHost(
          enabled: capturesBackdrop,
          wallpaperOnly: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final geometry = _MiniGeometry(
                constraints.biggest,
                floatingBar: floatingBar,
              );
              Widget sketch(_MiniPaintLayer layer) => CustomPaint(
                painter: _MiniScreenPainter(
                  colorScheme: colorScheme,
                  floatingBar: floatingBar,
                  material: material,
                  selected: selected,
                  previous: previous,
                  progress: progress,
                  tabAnimation: tabAnimation,
                  layer: layer,
                  thumbnail: thumbnail,
                ),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (capturesBackdrop)
                    LiquidGlassColorField(child: backdrop)
                  else
                    backdrop,
                  sketch(
                    inksSketch ? _MiniPaintLayer.surfaces : _MiniPaintLayer.all,
                  ),
                  if (inksSketch)
                    GlassInk(
                      source: colorScheme.onSurface,
                      role: GlassInkRole.icon,
                      child: sketch(_MiniPaintLayer.foreground),
                    ),
                  Positioned.fromRect(
                    rect: geometry.bar,
                    child: _MiniNavigation(
                      floating: floatingBar,
                      unit: geometry.unit,
                      selected: selected,
                      onSelect: onSelect,
                      thumbnailInk: thumbnail == null
                          ? null
                          : [
                              for (
                                var index = 0;
                                index < destinationCount;
                                index++
                              )
                                thumbnail.inkAt(
                                  geometry.destinationCenter(
                                    index,
                                    Directionality.of(context),
                                  ),
                                  constraints.biggest,
                                ),
                            ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MiniNavigation extends StatelessWidget {
  const _MiniNavigation({
    required this.floating,
    required this.unit,
    required this.selected,
    required this.onSelect,
    this.thumbnailInk,
  });

  final bool floating;
  final double unit;
  final int selected;
  final ValueChanged<int>? onSelect;
  final List<Color>? thumbnailInk;

  @override
  Widget build(BuildContext context) {
    const glyphs = [
      AppGlyphs.dashboard,
      AppGlyphs.proxies,
      AppGlyphs.profiles,
      AppGlyphs.tools,
    ];
    final strings = context.appLocalizations;
    final labels = [
      strings.dashboard,
      strings.proxies,
      strings.profiles,
      strings.tools,
    ];
    final glass = LiquidGlassScope.of(context);
    final scheme = context.colorScheme;
    final surface = SurfaceLevel.floatingOf(scheme);
    final color = surface.colorOf(scheme);
    final shape = floating ? AppShape.full : AppShape.none;
    final indicatorColor = glass
        ? scheme.onSurface.withValues(
            alpha: scheme.brightness == Brightness.dark ? 0.14 : 0.08,
          )
        : surface.next.colorOf(scheme);

    Widget destination(int index) {
      final active = index == selected;
      final sampledInk = thumbnailInk?[index];
      final ink = sampledInk == null
          ? (active ? scheme.primary : scheme.onSurfaceVariant)
          : active
          ? sampledInk
          : Color.lerp(sampledInk, scheme.onSurfaceVariant, 0.35)!;
      final indicator = sampledInk == null
          ? indicatorColor
          : Color.alphaBlend(
              sampledInk.withValues(alpha: 0.16),
              indicatorColor,
            );
      Widget icon = Center(
        child: Padding(
          padding: EdgeInsets.all(unit * 0.18),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: active ? indicator : Colors.transparent,
              shape: AppShape.full,
            ),
            child: Center(
              child: GlyphIcon(
                glyphs[index],
                size: unit * 1.6,
                fill: active ? 1 : 0,
                color: ink,
              ),
            ),
          ),
        ),
      );
      if (onSelect case final select?) {
        icon = Semantics(
          label: labels[index],
          selected: active,
          button: true,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => select(index),
              child: icon,
            ),
          ),
        );
      }
      return Expanded(child: icon);
    }

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < glyphs.length; index++) destination(index),
      ],
    );
    return glass
        ? LiquidGlass(
            style: floating
                ? LiquidGlassStyle.pill(scheme)
                : LiquidGlassStyle.tinted(scheme, color),
            clipper: ShapeBorderClipper(shape: shape),
            child: row,
          )
        : DecoratedBox(
            decoration: ShapeDecoration(color: color, shape: shape),
            child: row,
          );
  }
}

class MiniSplitScreen extends StatelessWidget {
  const MiniSplitScreen({super.key, required this.light, required this.dark});

  final Widget light;
  final Widget dark;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        light,
        ClipPath(clipper: _DiagonalClipper(), child: dark),
      ],
    );
  }
}

class _DiagonalClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(size.width * 0.7, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.3, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_DiagonalClipper oldClipper) => false;
}

class _MiniGeometry {
  _MiniGeometry(this.size, {required bool floatingBar})
    : unit = size.width / 20 {
    margin = unit * 1.5;
    final barHeight = floatingBar ? unit * 3.2 : unit * 3.6;
    pageBottom = floatingBar ? 0 : barHeight;
    bar = floatingBar
        ? Rect.fromLTWH(
            margin,
            size.height - margin - barHeight,
            size.width - margin * 2,
            barHeight,
          )
        : Rect.fromLTWH(0, size.height - barHeight, size.width, barHeight);
  }

  final Size size;
  final double unit;
  late final double margin;
  late final double pageBottom;
  late final Rect bar;

  Offset destinationCenter(int index, TextDirection direction) {
    const count = MiniScreen.destinationCount;
    final visualIndex = direction == TextDirection.ltr
        ? index
        : count - 1 - index;
    return Offset(
      bar.left + bar.width * (visualIndex + 0.5) / count,
      bar.center.dy,
    );
  }
}

enum _MiniPaintLayer { all, surfaces, foreground }

class _MiniScreenPainter extends CustomPainter {
  const _MiniScreenPainter({
    required this.colorScheme,
    required this.floatingBar,
    required this.material,
    required this.selected,
    required this.previous,
    required this.progress,
    required this.tabAnimation,
    required this.layer,
    required this.thumbnail,
  });

  final ColorScheme colorScheme;
  final bool floatingBar;
  final LiquidGlassMode material;
  final int selected;
  final int? previous;
  final double progress;
  final TabAnimation tabAnimation;
  final _MiniPaintLayer layer;
  final _ThumbnailAurora? thumbnail;

  static _MiniPage _pageOf(int index) =>
      _MiniPage.values[index % _MiniPage.values.length];

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = _MiniGeometry(size, floatingBar: floatingBar);
    canvas.save();
    canvas.clipRect(Offset.zero & size, doAntiAlias: false);
    final previous = this.previous;
    if (previous == null) {
      _paintPage(canvas, geometry, selected, 0);
    } else if (tabAnimation == TabAnimation.fade) {
      _paintPage(canvas, geometry, previous, 0, opacity: 1 - progress);
      _paintPage(canvas, geometry, selected, 0, opacity: progress);
    } else {
      final direction = previous > selected ? -1 : 1;
      _paintPage(
        canvas,
        geometry,
        previous,
        -direction * size.width * progress,
      );
      _paintPage(
        canvas,
        geometry,
        selected,
        direction * size.width * (1 - progress),
      );
    }
    canvas.restore();
  }

  void _paintPage(
    Canvas canvas,
    _MiniGeometry geometry,
    int index,
    double offset, {
    double opacity = 1,
  }) {
    final alpha = Color.getAlphaFromOpacity(opacity);
    if (alpha == 0) {
      return;
    }
    final size = geometry.size;
    final margin = geometry.margin;
    final content = Rect.fromLTRB(
      offset + margin,
      margin,
      offset + size.width - margin,
      size.height - geometry.pageBottom,
    );
    if (alpha < 255 || layer == _MiniPaintLayer.foreground) {
      // Selected marks cut through the foreground mask to the painted surface.
      canvas.saveLayer(
        content,
        Paint()..color = Color.fromARGB(alpha, 0, 0, 0),
      );
    } else {
      canvas.save();
    }
    canvas.clipRect(content, doAntiAlias: false);
    final thumbnail = this.thumbnail;
    _PageSketch(
      canvas,
      colorScheme,
      geometry.unit,
      content,
      inkAt: thumbnail == null ? null : (point) => thumbnail.inkAt(point, size),
      layer: layer,
      paneOpacity: switch (material) {
        LiquidGlassMode.none => 1,
        LiquidGlassMode.standard => 0.48,
        LiquidGlassMode.ultra => 0.25,
      },
    ).paint(_pageOf(index));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MiniScreenPainter oldDelegate) {
    return oldDelegate.colorScheme != colorScheme ||
        oldDelegate.floatingBar != floatingBar ||
        oldDelegate.material != material ||
        oldDelegate.selected != selected ||
        oldDelegate.previous != previous ||
        oldDelegate.progress != progress ||
        oldDelegate.tabAnimation != tabAnimation ||
        oldDelegate.layer != layer ||
        oldDelegate.thumbnail != thumbnail;
  }
}
