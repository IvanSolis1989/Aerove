import 'dart:async';

import 'package:aerove_concord/common/aurora_rotation.dart';
import 'package:aerove_concord/common/surface_material.dart';
import 'package:aerove_concord/providers/app.dart';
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
  final _covers = <Object>{};
  AuroraDailyRotation? _rotation;
  late bool _visible = _isVisible(WidgetsBinding.instance.lifecycleState);
  var _coverUpdatePending = false;
  var _covered = false;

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

  void _setCover(Object cover, bool coversViewport) {
    final changed = coversViewport ? _covers.add(cover) : _covers.remove(cover);
    if (!changed || _coverUpdatePending) return;
    _coverUpdatePending = true;
    // A page can report its bounds while laying out under this root.
    scheduleMicrotask(() {
      _coverUpdatePending = false;
      if (mounted && _covered != _covers.isNotEmpty) {
        setState(() => _covered = _covers.isNotEmpty);
      }
    });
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
    final inheritedTheme = Theme.of(context);
    final contrast = MediaQuery.highContrastOf(context);
    final theme =
        contrast &&
            settings.aurora &&
            settings.pureBlack &&
            inheritedTheme.brightness == Brightness.dark
        ? inheritedTheme.copyWith(
            colorScheme: inheritedTheme.colorScheme.toPureBlack(true),
          )
        : inheritedTheme;
    final aurora = settings.aurora && !contrast;
    final material = effectiveSurfaceMaterial(
      settings.material,
      highContrast: contrast,
    );
    final visible = ref.watch(appVisibleProvider) && _visible && !_covered;
    final glass = material != LiquidGlassMode.none;
    final useBackdrop = aurora || glass;
    final quality = material == LiquidGlassMode.ultra
        ? LiquidGlassQuality.ultra
        : LiquidGlassQuality.standard;
    final wallpaper = aurora
        ? AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 350),
            layoutBuilder: _layoutWallpaperTransition,
            child: SizedBox.expand(
              key: ValueKey((
                settings.seed,
                Object.hashAll(settings.colors),
                theme.brightness,
                settings.pureBlack,
              )),
              child: SeededAuroraWallpaper(
                colors: [for (final color in settings.colors) Color(color)],
                seed: settings.seed,
                brightness: theme.brightness,
                pureBlack: settings.pureBlack,
                motion: true,
              ),
            ),
          )
        : null;
    final backdrop = ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: wallpaper,
    );
    return AeroAppearance(
      material: material,
      child: LiquidGlassScope(
        enabled: glass,
        foregroundEnabled: aurora && !_covered,
        quality: quality,
        child: AuroraMotionActivity(
          enabled: aurora,
          child: LiquidGlassHost(
            enabled: useBackdrop && visible,
            wallpaperOnly: true,
            child: Theme(
              data: useBackdrop
                  ? theme.copyWith(scaffoldBackgroundColor: Colors.transparent)
                  : theme,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Offstage(
                        offstage: !visible,
                        child: TickerMode(
                          enabled: visible,
                          child: useBackdrop
                              ? LiquidGlassColorField(child: backdrop)
                              : backdrop,
                        ),
                      ),
                    ),
                  ),
                  widget.child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _layoutWallpaperTransition(
    Widget? currentChild,
    List<Widget> previousChildren,
  ) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final child in previousChildren)
          TickerMode(key: child.key, enabled: false, child: child),
        if (currentChild != null)
          TickerMode(key: currentChild.key, enabled: true, child: currentChild),
      ],
    );
  }
}

/// Declares an opaque surface that is known to fill the root viewport.
class AeroBackdropCover extends StatefulWidget {
  const AeroBackdropCover({
    super.key,
    required this.fillsViewport,
    required this.child,
  });

  final bool fillsViewport;
  final Widget child;

  @override
  State<AeroBackdropCover> createState() => _AeroBackdropCoverState();
}

class _AeroBackdropCoverState extends State<AeroBackdropCover> {
  _AeroApplicationSurfaceState? _surface;
  ModalRoute<dynamic>? _route;
  ValueNotifier<bool>? _gesture;
  var _rootTickerEnabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final surface = context
        .findAncestorStateOfType<_AeroApplicationSurfaceState>();
    if (surface != _surface) {
      _surface?._setCover(this, false);
      _surface = surface;
    }
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    _rootTickerEnabled =
        navigator != null &&
        navigator == Navigator.maybeOf(context, rootNavigator: true) &&
        TickerMode.valuesOf(context).enabled;
    if (route != _route) {
      _detachRoute();
      _route = route;
      _gesture = navigator?.userGestureInProgressNotifier;
      route?.animation?.addStatusListener(_handleRouteStatus);
      _gesture?.addListener(_syncCover);
    }
    _syncCover();
  }

  void _handleRouteStatus(AnimationStatus _) => _syncCover();

  void _detachRoute() {
    _route?.animation?.removeStatusListener(_handleRouteStatus);
    _gesture?.removeListener(_syncCover);
  }

  @override
  void didUpdateWidget(AeroBackdropCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncCover();
  }

  void _syncCover() {
    final route = _route;
    _surface?._setCover(
      this,
      widget.fillsViewport &&
          _rootTickerEnabled &&
          route != null &&
          route.isCurrent &&
          !route.offstage &&
          route.animation?.isCompleted == true &&
          route.navigator?.userGestureInProgress == false,
    );
  }

  @override
  void dispose() {
    _detachRoute();
    _surface?._setCover(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
