import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'context.dart';
import 'liquid_glass.dart';

/// The page's top pane, feathered into the scrolling content below it.
class HeaderBlur extends StatelessWidget {
  const HeaderBlur({super.key, required this.fullStrengthHeight});

  static const _sigma = 12.0;
  static final _blur = ui.ImageFilter.blur(
    sigmaX: _sigma,
    sigmaY: _sigma,
    tileMode: ui.TileMode.clamp,
  );

  final double fullStrengthHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final tint = scheme.surface.withValues(
      alpha: scheme.brightness == Brightness.dark ? 0.28 : 0.22,
    );
    final mask = _HeaderMask(fullStrengthHeight);
    final refracts =
        LiquidGlassScope.qualityOf(context) == LiquidGlassQuality.ultra;
    return ClipRect(
      child: SizedBox.expand(
        child: refracts
            ? ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: mask.shader,
                child: LiquidGlass(
                  borderRadius: BorderRadius.zero,
                  style: LiquidGlassStyle(
                    tint: tint,
                    blur: _sigma,
                    refraction: 12,
                    bevel: 12,
                    rim: 0,
                  ),
                ),
              )
            : BackdropFilter(
                filter: _blur,
                child: CustomPaint(
                  foregroundPainter: mask,
                  child: ColoredBox(color: tint),
                ),
              ),
      ),
    );
  }
}

class _HeaderMask extends CustomPainter {
  const _HeaderMask(this.fullStrengthHeight);

  static const _steps = 8;
  static final _colors = [
    for (var step = 0; step <= _steps; step++)
      const Color(
        0xFFFFFFFF,
      ).withValues(alpha: 1 - Curves.easeInOut.transform(step / _steps)),
  ];

  final double fullStrengthHeight;

  ui.Shader shader(Rect bounds) {
    final solid = (fullStrengthHeight / bounds.height).clamp(0.0, 1.0);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: _colors,
      stops: [
        for (var step = 0; step <= _steps; step++)
          solid + (1 - solid) * step / _steps,
      ],
    ).createShader(bounds);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = shader(rect),
    );
  }

  @override
  bool shouldRepaint(_HeaderMask oldDelegate) =>
      fullStrengthHeight != oldDelegate.fullStrengthHeight;
}
