import 'package:aerove_concord/common/aurora.dart';
import 'package:aerove_concord/common/aurora_rotation.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

class AeroApplicationSurface extends ConsumerStatefulWidget {
  const AeroApplicationSurface({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AeroApplicationSurface> createState() =>
      _AeroApplicationSurfaceState();
}

class _AeroApplicationSurfaceState extends ConsumerState<AeroApplicationSurface>
    with WidgetsBindingObserver {
  AuroraDailyRotation? _rotation;
  late bool _visible = _isVisible(WidgetsBinding.instance.lifecycleState);

  static bool _isVisible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(
      themeSettingProvider.select((theme) => theme.auroraEnabled),
      (_, enabled) => _setWallpaperEnabled(enabled),
      fireImmediately: true,
    );
  }

  void _setWallpaperEnabled(bool enabled) {
    _rotation?.dispose();
    _rotation = enabled
        ? (AuroraDailyRotation(
            onCheck: (now) => ref
                .read(themeSettingProvider.notifier)
                .update((theme) => rotateAuroraForDay(theme, now)),
          )..initialize(WidgetsBinding.instance.lifecycleState))
        : null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _rotation?.setLifecycle(state);
    final visible = _isVisible(state);
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      themeSettingProvider.select(
        (theme) => (
          material: theme.liquidGlass,
          aurora: theme.auroraEnabled,
          colors: theme.auroraColors,
          seed: theme.auroraSeed,
          pureBlack: theme.pureBlack,
        ),
      ),
    );
    final theme = Theme.of(context);
    final contrast = MediaQuery.highContrastOf(context);
    final aurora = settings.aurora && !contrast;
    final material = contrast ? LiquidGlassMode.none : settings.material;
    final colors = [for (final color in settings.colors) Color(color)];
    final effectiveTheme = aurora
        ? theme.copyWith(
            scaffoldBackgroundColor: Colors.transparent,
            colorScheme: _wallpaperColors(theme.colorScheme, colors),
          )
        : theme;
    return AeroAppearance(
      material: material,
      child: LiquidGlassScope(
        enabled: material == LiquidGlassMode.ultra,
        quality: LiquidGlassQuality.ultra,
        child: Theme(
          data: effectiveTheme,
          child: AuroraMotionActivity(
            enabled: aurora,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: !aurora || MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 350),
                    child: aurora
                        ? IgnorePointer(
                            key: ValueKey((
                              settings.seed,
                              Object.hashAll(colors),
                            )),
                            child: Offstage(
                              offstage: !_visible,
                              child: SeededAuroraWallpaper(
                                colors: colors,
                                seed: settings.seed,
                                brightness: theme.brightness,
                                pureBlack: settings.pureBlack,
                                motion: true,
                              ),
                            ),
                          )
                        : const SizedBox.expand(),
                  ),
                ),
                widget.child,
              ],
            ),
          ),
        ),
      ),
    );
  }

  static ColorScheme _wallpaperColors(ColorScheme source, List<Color> colors) {
    final palette = normalizeAuroraColors(colors);
    var representative = palette.first;
    for (var index = 1; index < palette.length; index++) {
      representative = Color.lerp(
        representative,
        palette[index],
        1 / (index + 1),
      )!;
    }
    final neutral = seededColorScheme(
      seedColor: representative,
      brightness: source.brightness,
      style: ColorStyle.soft,
    );
    // Keep the theme's contrast while borrowing the wallpaper palette for ink.
    return source.copyWith(
      onSurface: Color.lerp(source.onSurface, neutral.onSurface, 0.65),
      onSurfaceVariant: Color.lerp(
        source.onSurfaceVariant,
        neutral.onSurfaceVariant,
        0.65,
      ),
      primary: Color.lerp(source.primary, neutral.primary, 0.25),
    );
  }
}
