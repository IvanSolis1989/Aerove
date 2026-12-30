import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'context.dart';

/// Blurs the body behind the toolbar and feathers back into the rest of it.
class HeaderBlur extends StatelessWidget {
  const HeaderBlur({
    super.key,
    required this.fullStrengthHeight,
    required this.readableHeight,
  });

  static const _sigma = 12.0;
  static const samplingOutset = 3 * _sigma;
  static final _blur = ui.ImageFilter.blur(
    sigmaX: _sigma,
    sigmaY: _sigma,
    tileMode: ui.TileMode.clamp,
  );

  final double fullStrengthHeight;
  final double readableHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final tint = scheme.surface.withValues(
      alpha: scheme.brightness == Brightness.dark ? 0.26 : 0.30,
    );
    return ClipRect(
      child: BackdropFilter(
        filter: _blur,
        child: CustomPaint(
          foregroundPainter: _HeaderMask(fullStrengthHeight, readableHeight),
          child: ColoredBox(color: tint, child: const SizedBox.expand()),
        ),
      ),
    );
  }
}

class _HeaderMask extends CustomPainter {
  const _HeaderMask(this.fullStrengthHeight, this.readableHeight);

  static const _steps = 32;
  static const _earlyFade = 0.10;

  final double fullStrengthHeight;
  final double readableHeight;

  static double _fadeAt(double fraction, double start) {
    if (start >= 1) return 0;
    final t = ((fraction - start) / (1 - start)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  ui.Shader _shader(Rect bounds) {
    final solid = (fullStrengthHeight / bounds.height).clamp(0.0, 1.0);
    final readable = (readableHeight / bounds.height).clamp(solid, 1.0);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        for (var step = 0; step <= _steps; step++)
          const Color(0xFFFFFFFF).withValues(
            alpha:
                1 -
                _earlyFade * _fadeAt(step / _steps, solid) -
                (1 - _earlyFade) * _fadeAt(step / _steps, readable),
          ),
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
        ..shader = _shader(rect),
    );
  }

  @override
  bool shouldRepaint(_HeaderMask oldDelegate) =>
      fullStrengthHeight != oldDelegate.fullStrengthHeight ||
      readableHeight != oldDelegate.readableHeight;
}
