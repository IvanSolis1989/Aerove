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
  final semanticInk =
      (background == scheme.errorFill && foreground == scheme.onErrorFill) ||
          (background == scheme.warningFill &&
              foreground == scheme.onWarningFill) ||
          (background == scheme.successFill &&
              foreground == scheme.onSuccessFill)
      ? foreground
      : null;
  return ButtonStyle.from(
    iconSize: glyphSize,
    padding: EdgeInsets.zero,
    pressLook: PressLook.none,
    foregroundColor: background == null
        ? scheme.onSurface
        : glass && semanticInk != null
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
              semanticInk: semanticInk,
            ),
            fill: WidgetStatePropertyAll(background),
          )
        : material == LiquidGlassMode.none || semanticInk != null
        ? ButtonBackground(
            (context, states, child) {
              final content = semanticInk == null
                  ? child!
                  : _fixedStatusInk(context, child!);
              return material == LiquidGlassMode.none
                  ? ElasticHover(child: content)
                  : content;
            },
            fill: semanticInk == null
                ? null
                : WidgetStatePropertyAll(background),
          )
        : null,
  );
}

Widget _fixedStatusInk(BuildContext context, Widget child) => LiquidGlassScope(
  enabled: LiquidGlassScope.of(context),
  foregroundEnabled: false,
  quality: LiquidGlassScope.qualityOf(context),
  child: child,
);

ButtonLayerBuilder _glassBackground(
  LiquidGlassStyle style, {
  required Color? semanticInk,
}) {
  return (context, states, child) => TweenAnimationBuilder<LiquidGlassStyle>(
    tween: _GlassTween(end: style),
    duration: context.motionDuration(PressSurface.lookMotion.duration),
    curve: PressSurface.lookMotion.curve,
    builder: (context, pane, child) => LiquidGlass(
      style: pane,
      pressed: states.contains(WidgetState.pressed),
      child: semanticInk == null
          ? child
          : GlassInkBackground(
              color: pane.forQuality(LiquidGlassScope.qualityOf(context)).tint,
              child: GlassInk(
                source: semanticInk,
                role: GlassInkRole.actionContrast,
                child: _fixedStatusInk(context, child!),
              ),
            ),
    ),
    child: child,
  );
}

class _GlassTween extends Tween<LiquidGlassStyle> {
  _GlassTween({required super.end});

  @override
  LiquidGlassStyle lerp(double t) => LiquidGlassStyle.lerp(begin!, end!, t);
}
