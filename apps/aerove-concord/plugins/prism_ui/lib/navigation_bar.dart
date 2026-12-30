import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/foreground_ink.dart';
import 'package:prism_ui/glass_foreground.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/press_region.dart';
import 'package:prism_ui/shape.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/typography.dart';

class NavigationDestination {
  const NavigationDestination({required this.icon, required this.label});

  final Widget icon;
  final String label;
}

/// The bar a window's tabs stand on where the floating dock is turned off.
class NavigationBar extends StatelessWidget {
  const NavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  static const _height = 80.0;

  static double _contentHeightOf(BuildContext context) {
    const caption = AppTextStyle.caption1;
    final scale =
        MediaQuery.textScalerOf(context).scale(caption.size) / caption.size;
    return scale <= 1 ? _height : _height + caption.leading * (scale - 1);
  }

  /// The bar and its system navigation clearance, when drawn over a page.
  static double insetOf(BuildContext context) =>
      _contentHeightOf(context) + MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final clear =
        glass &&
        LiquidGlassScope.qualityOf(context) == LiquidGlassQuality.ultra;
    final adaptiveSelection =
        !glass &&
        GlassForeground.enabledOf(context) &&
        ImageFilter.isShaderFilterSupported;
    final floating = SurfaceLevel.floatingOf(colorScheme);
    final color = floating.colorOf(colorScheme);
    final indicator = clear
        ? colorScheme.onSurface.withValues(
            alpha: colorScheme.brightness == Brightness.dark ? 0.14 : 0.08,
          )
        : floating.next.colorOf(colorScheme);
    final bar = SafeArea(
      top: false,
      child: SizedBox(
        height: _contentHeightOf(context),
        child: Row(
          children: [
            for (final (index, destination) in destinations.indexed)
              Expanded(
                child: _Destination(
                  destination: destination,
                  selected: index == selectedIndex,
                  indicator: indicator,
                  selectedLabel: adaptiveSelection
                      ? colorScheme.primary
                      : colorScheme.onSurface,
                  onTap: () => onDestinationSelected(index),
                ),
              ),
          ],
        ),
      ),
    );
    return glass
        ? LiquidGlass(
            contentBackdrop: clear,
            borderRadius: BorderRadius.zero,
            style: clear
                ? LiquidGlassStyle.regular(colorScheme)
                : LiquidGlassStyle.tinted(colorScheme, color),
            child: bar,
          )
        : Surface(color: color, child: bar);
  }
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.destination,
    required this.selected,
    required this.indicator,
    required this.selectedLabel,
    required this.onTap,
  });

  final NavigationDestination destination;
  final bool selected;
  final Color indicator;
  final Color selectedLabel;
  final VoidCallback onTap;

  static const _indicator = Size(64, 32);

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final icon = IconTheme.merge(
      data: IconThemeData(
        size: 24,
        color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
      child: destination.icon,
    );
    return Semantics(
      button: true,
      selected: selected,
      container: true,
      child: PressRegion(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 4,
          children: [
            SizedBox.fromSize(
              size: _indicator,
              child: selected
                  ? DecoratedBox(
                      decoration: ShapeDecoration(
                        color: indicator,
                        shape: AppShape.full,
                      ),
                      child: GlassInkBackground(
                        color: indicator,
                        child: Center(child: icon),
                      ),
                    )
                  : Center(child: icon),
            ),
            GlassText(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(
                    color: selected
                        ? selectedLabel
                        : colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
