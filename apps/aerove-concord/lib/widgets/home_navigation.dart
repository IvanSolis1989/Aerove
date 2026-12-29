import 'dart:math' as math;

import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// Sizes the floating dock and supplies its frosted backdrop.
class HomeDockViewport extends StatelessWidget {
  const HomeDockViewport({
    super.key,
    required this.collapsed,
    required this.count,
    required this.child,
  });

  final bool collapsed;
  final int count;
  final Widget child;

  // The frosted pane tracks the pill bounds inside the pinned Prism dock.
  static const _margin = 21.0;
  static const _barPadding = 16.0;
  static const _maxItemExtent = 86.0;
  static const _widestPhone = 440.0;
  static const _fullWidthCount = 5;
  static const _compactExtent = 56.0;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final compactWidth =
        count * _compactExtent * math.max(1.0, textScale) +
        _barPadding +
        _margin * 2;
    final expandedWidth = count >= _fullWidthCount
        ? _widestPhone
        : count * _maxItemExtent + _barPadding + _margin * 2;
    final material = AeroAppearance.materialOf(context);
    final frosted = material == LiquidGlassMode.standard;
    final height = NavigationDock.heightOf(context);
    final bottom = NavigationDock.insetOf(context) - height;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        child: AnimatedContainer(
          width: math.min(
            collapsed ? math.min(compactWidth, expandedWidth) : expandedWidth,
            constraints.maxWidth,
          ),
          duration: TickerMode.valuesOf(context).enabled
              ? context.motionDuration(const Duration(milliseconds: 240))
              : Duration.zero,
          curve: Curves.easeInOutCubic,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (frosted && constraints.maxWidth > _margin * 2)
                Positioned(
                  left: _margin,
                  right: _margin,
                  bottom: bottom,
                  height: height,
                  child: IgnorePointer(
                    child: AeroSurface(
                      shape: AppShape.full,
                      color: _barColor(theme.colorScheme),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              LiquidGlassScope(
                enabled: material == LiquidGlassMode.ultra,
                quality: LiquidGlassScope.qualityOf(context),
                child: Theme(
                  data: frosted ? _transparentBarTheme(theme) : theme,
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gives the fixed bar an optical or frosted surface when it overlays content.
class HomeFixedNavigationBar extends StatelessWidget {
  const HomeFixedNavigationBar({
    super.key,
    required this.overlay,
    required this.child,
  });

  final bool overlay;
  final Widget child;

  // Prism's fixed bar takes 80 dp plus the system bottom safe area.
  static double insetOf(BuildContext context) =>
      80 + MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    if (!overlay) return child;
    final theme = Theme.of(context);
    return AeroSurface(
      shape: AppShape.none,
      color: _barColor(theme.colorScheme),
      child: Theme(data: _transparentBarTheme(theme), child: child),
    );
  }
}

Color _barColor(ColorScheme scheme) =>
    SurfaceLevel.floatingOf(scheme).colorOf(scheme);

// Prism reads this fill for the bar. Its selection indicator uses the next
// surface level, so only the bar itself gives way to the material underneath.
ThemeData _transparentBarTheme(ThemeData theme) {
  final scheme = theme.colorScheme.copyWith(shadow: Colors.transparent);
  return theme.copyWith(
    colorScheme: scheme.brightness == Brightness.dark
        ? scheme.copyWith(surfaceContainerHigh: Colors.transparent)
        : scheme.copyWith(surfaceBright: Colors.transparent),
  );
}
