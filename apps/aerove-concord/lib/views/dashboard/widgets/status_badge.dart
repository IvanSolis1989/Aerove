import 'dart:math' as math;

import 'package:aerove_concord/common/surface_material.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

enum DashboardChipTone { idle, ok, warn, error }

class DashboardChip extends StatelessWidget {
  const DashboardChip({
    super.key,
    required this.label,
    this.tone = DashboardChipTone.idle,
    this.dot = false,
    this.large = false,
  });

  final String label;
  final DashboardChipTone tone;
  final bool dot;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final semantic = tone != DashboardChipTone.idle;
    final (background, foreground) = switch (tone) {
      DashboardChipTone.idle => (colors.tone, scheme.onSurfaceVariant),
      DashboardChipTone.ok => (colors.okFill, colors.onOkFill),
      DashboardChipTone.warn => (colors.warnFill, colors.onWarnFill),
      DashboardChipTone.error => (scheme.errorFill, scheme.onErrorFill),
    };
    final fill = LiquidGlassScope.surfaceColorOf(context, background);
    final ink = semantic
        ? readableDashboardInk(
            foreground,
            Color.alphaBlend(fill, colors.card),
            minimumContrast: 4.5,
          )
        : foreground;
    final style = AppTextStyle.caption1
        .of(context, emphasized: true)
        .toTabular
        .copyWith(color: ink);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (dot)
          DecoratedBox(
            decoration: ShapeDecoration(color: ink, shape: AppShape.circle),
            child: const SizedBox.square(dimension: 6),
          ),
        Flexible(
          child: semantic
              ? Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                )
              : GlassText(
                  label,
                  inkRole: GlassInkRole.small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
        ),
      ],
    );
    return Container(
      height: large ? 28 : 24,
      padding: EdgeInsets.symmetric(horizontal: large ? 12 : 10),
      decoration: ShapeDecoration(color: fill, shape: AppShape.full),
      child: semantic && fill.a < 1 && GlassForeground.enabledOf(context)
          ? GlassInkBackground(
              color: fill,
              child: GlassInk(
                source: ink,
                role: GlassInkRole.actionContrast,
                child: content,
              ),
            )
          : content,
    );
  }
}

Color readableDashboardInk(
  Color preferred,
  Color background, {
  required double minimumContrast,
}) {
  final ink = preferred.computeLuminance() + 0.05;
  final fill = background.computeLuminance() + 0.05;
  if (math.max(ink, fill) / math.min(ink, fill) >= minimumContrast) {
    return preferred;
  }
  return fill / 0.05 >= 1.05 / fill ? Colors.black : Colors.white;
}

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
