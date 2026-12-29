import 'package:aerove_concord/common/surface_material.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

ButtonStyle statusBadgeStyle(
  BuildContext context, {
  Color? background,
  Color? foreground,
  required double glyphSize,
}) {
  final scheme = context.colorScheme;
  final material = context
      .dependOnInheritedWidgetOfExactType<AeroAppearance>()
      ?.material;
  final glass =
      material != LiquidGlassMode.none &&
      !MediaQuery.highContrastOf(context) &&
      TonalButtonTheme.glassOf(context);
  return ButtonStyle.from(
    iconSize: glyphSize,
    padding: EdgeInsets.zero,
    pressLook: PressLook.none,
    foregroundColor: background == null
        ? scheme.onSurface
        : foreground ?? scheme.onPrimary,
    backgroundColor: glass
        ? Colors.transparent
        : background ?? context.raisedSurfaceLevel.colorOf(scheme),
    backgroundLayer: glass
        ? ButtonBackground(
            _glassBackground(
              background == null
                  ? LiquidGlassStyle.regular(scheme)
                  : LiquidGlassStyle.tinted(scheme, background),
            ),
            fill: WidgetStatePropertyAll(background),
          )
        : material == LiquidGlassMode.none
        ? const ButtonBackground(_solidBackground)
        : null,
  );
}

Widget _solidBackground(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) => ElasticHover(child: child!);

ButtonLayerBuilder _glassBackground(LiquidGlassStyle style) {
  return (context, states, child) => TweenAnimationBuilder<LiquidGlassStyle>(
    tween: _GlassTween(end: style),
    duration: context.motionDuration(PressSurface.lookMotion.duration),
    curve: PressSurface.lookMotion.curve,
    builder: (context, pane, child) => LiquidGlass(
      style: pane,
      pressed: states.contains(WidgetState.pressed),
      child: child,
    ),
    child: child,
  );
}

class _GlassTween extends Tween<LiquidGlassStyle> {
  _GlassTween({required super.end});

  @override
  LiquidGlassStyle lerp(double t) => LiquidGlassStyle.lerp(begin!, end!, t);
}
