part of 'theme_preview.dart';

/// One page of a [MiniScreen] after the app's own, laid out in units of a
/// twentieth of the screen's width from the top left of [content].
class _PageSketch {
  _PageSketch(
    this.canvas,
    this.colorScheme,
    this.unit,
    this.content, {
    this.blur,
    required double paneOpacity,
  }) : width = content.width / unit,
       card = SurfaceLevel.card
           .colorOf(colorScheme)
           .withValues(alpha: paneOpacity),
       inset = SurfaceLevel.inset.colorOf(colorScheme),
       text = colorScheme.onSurface.withValues(alpha: 0.72),
       line = colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
       faint = colorScheme.onSurfaceVariant.withValues(alpha: 0.16);

  static const double _gap = 0.6;

  final Canvas canvas;
  final ColorScheme colorScheme;
  final double unit;
  final Rect content;
  final MaskFilter? blur;
  final double width;
  final Color card;
  final Color inset;
  final Color text;
  final Color line;
  final Color faint;

  void paint(_MiniPage page) {
    switch (page) {
      case _MiniPage.dashboard:
        _dashboard(_header(actions: 1));
      case _MiniPage.proxies:
        _proxies(_header(actions: 2));
      case _MiniPage.profiles:
        _profiles(_header(actions: 2));
      case _MiniPage.tools:
        _tools(_header(actions: 0));
    }
  }

  Rect _rect(double x, double y, double w, double h) => Rect.fromLTWH(
    content.left + x * unit,
    content.top + y * unit,
    w * unit,
    h * unit,
  );

  ShapeBorder _shape(double extent) =>
      AppShape.all(AppCorner.fit(unit * extent));

  void _block(Rect rect, Color color, {double extent = 5}) {
    _MiniScreenPainter._fill(canvas, rect, color, _shape(extent), blur: blur);
  }

  void _pill(double x, double y, double w, double h, Color color) {
    _MiniScreenPainter._fill(
      canvas,
      _rect(x, y, w, h),
      color,
      AppShape.full,
      blur: blur,
    );
  }

  void _dot(double x, double y, double radius, Color color) {
    _MiniScreenPainter._fill(
      canvas,
      _rect(x - radius, y - radius, radius * 2, radius * 2),
      color,
      AppShape.circle,
      blur: blur,
    );
  }

  /// The title and the bar's round buttons; returns where the body starts.
  double _header({required int actions}) {
    _pill(0, 0.45, 7, 1.1, text);
    for (var i = 0; i < actions; i++) {
      final x = width - 1 - i * 2.4;
      _dot(x, 1, 1, card);
      _dot(x, 1, 0.3, line);
    }
    return 2.8;
  }

  void _dashboard(double top) {
    var y = top;
    final status = _rect(0, y, width, 6.2);
    final buttonX = width - 3;
    final buttonY = y + 3.1;
    _block(status, card);
    canvas
      ..save()
      ..clipPath(_shape(5).getOuterPath(status))
      ..drawCircle(
        _rect(buttonX, buttonY, 0, 0).topLeft,
        unit * 4.6,
        Paint()
          ..color = colorScheme.primary.withValues(alpha: 0.1)
          ..maskFilter = blur,
      )
      ..restore();
    _dot(buttonX, buttonY, 1.8, colorScheme.primary);
    for (final dx in [-0.675, 0.325]) {
      _pill(buttonX + dx, buttonY - 0.6, 0.35, 1.2, colorScheme.onPrimary);
    }
    _pill(1, y + 0.9, 3, 0.7, line);
    _dot(1.9, y + 3, 0.9, inset);
    _pill(3.5, y + 2.3, 5, 0.9, text);
    _pill(3.5, y + 3.5, 2.4, 0.7, inset);
    _pill(1, y + 4.8, 2.4, 0.7, line);
    _pill(4.6, y + 4.8, 3.6, 0.7, line);
    y += 6.2 + _gap;

    _block(_rect(0, y, width, 5.8), card);
    _pill(1, y + 0.9, 4.5, 0.7, line);
    final tileWidth = (width - 2.6) / 2;
    for (var i = 0; i < 2; i++) {
      final x = 1 + i * (tileWidth + 0.6);
      final tile = _rect(x, y + 2.1, tileWidth, 2.9);
      _block(tile, inset, extent: 2.9);
      _pill(x + 0.6, y + 2.65, 2.4, 0.7, line);
      _speedGraph(
        tile,
        phase: i * 1.7,
        color: i == 0
            ? colorScheme.primary.withValues(alpha: 0.5)
            : colorScheme.primary,
      );
    }
    y += 5.8 + _gap;

    _block(_rect(0, y, width, 4.4), card);
    _pill(1, y + 0.9, 4, 0.7, line);
    final segment = (width - 2.6) / 3;
    for (var i = 0; i < 3; i++) {
      final x = 1 + i * (segment + 0.3);
      _pill(x, y + 2.1, segment, 1.6, i == 0 ? colorScheme.primary : inset);
      _dot(
        x + segment / 2,
        y + 2.9,
        0.3,
        i == 0 ? colorScheme.onPrimary : line,
      );
    }
    y += 4.4 + _gap;

    _block(_rect(0, y, width, 3), card);
    _dot(1.9, y + 1.5, 0.9, colorScheme.primary);
    _pill(3.4, y + 1.1, 2.4, 0.8, line);
    _pill(width - 3.6, y + 0.8, 2.6, 1.4, colorScheme.primary);
    _dot(width - 1.7, y + 1.5, 0.55, colorScheme.onPrimary);
    y += 3 + _gap;

    for (var i = 0; i < 3; i++) {
      _block(_rect(0, y, width, 4.5), card);
      _pill(1, y + 0.9, 3.5 + i % 2, 0.7, line);
      y += 4.5 + _gap;
    }
  }

  void _speedGraph(Rect tile, {required double phase, required Color color}) {
    const steps = 16;
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final x = tile.left + tile.width * i / steps;
      final y =
          tile.top +
          tile.height * 0.68 +
          math.sin(i * 0.9 + phase) * unit * 0.35;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final area = Path.from(path)
      ..lineTo(tile.right, tile.bottom)
      ..lineTo(tile.left, tile.bottom)
      ..close();
    canvas
      ..save()
      ..clipPath(_shape(2.9).getOuterPath(tile))
      ..drawPath(
        area,
        Paint()
          ..color = color.withValues(alpha: color.a * 0.2)
          ..maskFilter = blur,
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.15
          ..color = color
          ..maskFilter = blur,
      )
      ..restore();
  }

  void _proxies(double top) {
    var y = top;
    for (var i = 0; i < 9; i++) {
      _block(_rect(0, y, width, 2.6), card);
      _dot(1.5, y + 1.3, 0.8, inset);
      _pill(3, y + 0.6, 3 + i % 3, 0.7, line);
      _pill(3, y + 1.55, 4, 0.5, faint);
      _pill(width - 4.4, y + 1.05, 1.8, 0.5, faint);
      _dot(width - 1.3, y + 1.3, 0.55, inset);
      y += 2.6 + _gap;
    }
  }

  void _profiles(double top) {
    var y = top;
    for (var i = 0; i < 3; i++) {
      _block(_rect(0, y, width, 2.8), card);
      _pill(1, y + 0.7, 3.4 - i * 0.6, 0.75, line);
      _pill(
        4.8 - i * 0.6,
        y + 0.72,
        2.6,
        0.7,
        colorScheme.primary.withValues(alpha: 0.16),
      );
      _pill(1, y + 1.7, 3, 0.5, faint);
      _pill(width - 4.1, y + 1.15, 1.6, 0.5, faint);
      if (i == 0) {
        _dot(width - 1.4, y + 1.4, 0.6, colorScheme.primary);
      }
      y += 2.8 + _gap;
    }
  }

  void _tools(double top) {
    const rowHeight = 2.4;
    var y = top;
    for (final rows in [4, 7]) {
      _pill(0.8, y + 0.2, 1.6 + rows * 0.15, 0.5, faint);
      y += 1.3;
      _block(_rect(0, y, width, rows * rowHeight), card);
      for (var i = 0; i < rows; i++) {
        final row = y + i * rowHeight;
        _dot(1.3, row + rowHeight / 2, 0.45, line);
        _pill(2.6, row + 0.85, 4 + (i * 3 + rows) % 4, 0.7, line);
        if (i < rows - 1) {
          canvas.drawRect(
            _rect(2.6, row + rowHeight - 0.03, width - 3.4, 0.06),
            Paint()
              ..color = faint
              ..maskFilter = blur,
          );
        }
      }
      y += rows * rowHeight + _gap * 2;
    }
  }
}
