part of 'theme_preview.dart';

typedef _ThumbnailKey = ({
  int seed,
  Brightness brightness,
  bool pureBlack,
  Color? first,
  Color? second,
  Color? third,
});

_ThumbnailKey _thumbnailKey(SeededAuroraWallpaper wallpaper) => (
  seed: wallpaper.seed,
  brightness: wallpaper.brightness,
  pureBlack: wallpaper.pureBlack,
  first: wallpaper.colors.elementAtOrNull(0),
  second: wallpaper.colors.elementAtOrNull(1),
  third: wallpaper.colors.elementAtOrNull(2),
);

final _thumbnailAuroraProvider = Provider.autoDispose
    .family<_ThumbnailAurora, _ThumbnailKey>((ref, key) {
      final mesh = generateAuroraMesh(
        key.seed,
        colors: normalizeAuroraColors([?key.first, ?key.second, ?key.third]),
        brightness: key.brightness,
        pureBlack: key.pureBlack,
      );
      final preview = _ThumbnailAurora(mesh, key.brightness);
      ref.onDispose(preview.vertices.dispose);
      return preview;
    });

class _ThumbnailAurora {
  _ThumbnailAurora(this.mesh, this.brightness)
    : columns = mesh.positions.indexWhere((point) => point.dy > 0),
      vertices = ui.Vertices(
        ui.VertexMode.triangles,
        mesh.positions,
        colors: mesh.colors,
        indices: mesh.indices,
      );

  final AuroraMesh mesh;
  final Brightness brightness;
  final int columns;
  final ui.Vertices vertices;

  Color inkAt(Offset point, Size size) {
    final rows = mesh.positions.length ~/ columns;
    final x = ((point.dx / size.width).clamp(0.0, 1.0) * (columns - 1)).round();
    final y = ((point.dy / size.height).clamp(0.0, 1.0) * (rows - 1)).round();
    final hue = HSLColor.fromColor(mesh.colors[y * columns + x]);
    return hue
        .withSaturation((hue.saturation * 2).clamp(0.0, 0.72))
        .withLightness(brightness == Brightness.dark ? 0.81 : 0.25)
        .toColor();
  }
}

class _ThumbnailWallpaper extends CustomPainter {
  _ThumbnailWallpaper(this.aurora);

  final _ThumbnailAurora aurora;
  final _paint = Paint()..isAntiAlias = false;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas
      ..save()
      ..scale(size.width, size.height)
      ..drawVertices(aurora.vertices, BlendMode.dst, _paint)
      ..restore();
  }

  @override
  bool shouldRepaint(_ThumbnailWallpaper oldDelegate) =>
      oldDelegate.aurora != aurora;
}

/// One page of a [MiniScreen] after the app's own, laid out in units of a
/// twentieth of the screen's width from the top left of [content].
class _PageSketch {
  _PageSketch(
    this.canvas,
    this.colorScheme,
    this.unit,
    this.content, {
    required this.inkAt,
    required this.layer,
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
  final Color Function(Offset)? inkAt;
  final _MiniPaintLayer layer;
  final double width;
  final Color card;
  final Color inset;
  final Color text;
  final Color line;
  final Color faint;

  bool get _surfaces => layer != _MiniPaintLayer.foreground;
  bool get _foreground => layer != _MiniPaintLayer.surfaces;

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

  void _fill(
    Rect rect,
    Color color,
    ShapeBorder shape, {
    bool cutout = false,
    bool surface = false,
  }) {
    final paint = Paint()
      ..color = cutout || surface
          ? color
          : _foregroundColor(rect.center, color);
    if (cutout && layer == _MiniPaintLayer.foreground) {
      paint.blendMode = BlendMode.clear;
    }
    shape.paintInterior(canvas, rect, paint);
  }

  Color _foregroundColor(Offset point, Color fallback) =>
      inkAt?.call(point).withValues(alpha: fallback.a) ?? fallback;

  void _block(Rect rect, Color color, {double extent = 5}) {
    if (_surfaces) {
      _fill(rect, color, _shape(extent), surface: true);
    }
  }

  void _pill(
    double x,
    double y,
    double w,
    double h,
    Color color, {
    bool cutout = false,
  }) {
    if (_foreground) {
      _fill(_rect(x, y, w, h), color, AppShape.full, cutout: cutout);
    }
  }

  void _dot(
    double x,
    double y,
    double radius,
    Color color, {
    bool surface = false,
    bool cutout = false,
  }) {
    if (surface ? _surfaces : _foreground) {
      _fill(
        _rect(x - radius, y - radius, radius * 2, radius * 2),
        color,
        AppShape.circle,
        cutout: cutout,
        surface: surface,
      );
    }
  }

  /// The title and the bar's round buttons; returns where the body starts.
  double _header({required int actions}) {
    _pill(0, 0.45, 7, 1.1, text);
    for (var i = 0; i < actions; i++) {
      final x = width - 1 - i * 2.4;
      _dot(x, 1, 1, card, surface: true);
      _dot(x, 1, 0.3, line);
    }
    return 2.8;
  }

  void _dashboard(double top) {
    var y = top;
    final status = _rect(0, y, width, 6.2);
    final buttonX = width - 3;
    final buttonY = y + 3.1;
    final center = _rect(buttonX, buttonY, 0, 0).topLeft;
    _block(status, card);
    if (layer == _MiniPaintLayer.all) {
      _controlGlow(status, center, BlendMode.srcOver);
    }
    _dot(buttonX, buttonY, 1.8, colorScheme.primary);
    for (final dx in [-0.675, 0.325]) {
      _pill(
        buttonX + dx,
        buttonY - 0.6,
        0.35,
        1.2,
        colorScheme.onPrimary,
        cutout: true,
      );
    }
    if (layer == _MiniPaintLayer.foreground) {
      // Fill behind the button after its marks cut through the ink mask.
      _controlGlow(status, center, BlendMode.dstOver);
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
        cutout: i == 0,
      );
    }
    y += 4.4 + _gap;

    _block(_rect(0, y, width, 3), card);
    _dot(1.9, y + 1.5, 0.9, colorScheme.primary);
    _pill(3.4, y + 1.1, 2.4, 0.8, line);
    _pill(width - 3.6, y + 0.8, 2.6, 1.4, colorScheme.primary);
    _dot(width - 1.7, y + 1.5, 0.55, colorScheme.onPrimary, cutout: true);
    y += 3 + _gap;

    for (var i = 0; i < 3; i++) {
      _block(_rect(0, y, width, 4.5), card);
      _pill(1, y + 0.9, 3.5 + i % 2, 0.7, line);
      y += 4.5 + _gap;
    }
  }

  void _controlGlow(Rect status, Offset center, BlendMode blendMode) {
    canvas
      ..save()
      ..clipPath(_shape(5).getOuterPath(status))
      ..drawCircle(
        center,
        unit * 4.6,
        Paint()
          ..color = _foregroundColor(
            center,
            colorScheme.primary.withValues(alpha: 0.1),
          )
          ..blendMode = blendMode,
      )
      ..restore();
  }

  void _speedGraph(Rect tile, {required double phase, required Color color}) {
    if (!_foreground) return;
    final ink = _foregroundColor(tile.center, color);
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
      ..drawPath(area, Paint()..color = ink.withValues(alpha: ink.a * 0.2))
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.15
          ..color = ink,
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
        if (_foreground && i < rows - 1) {
          canvas.drawRect(
            _rect(2.6, row + rowHeight - 0.03, width - 3.4, 0.06),
            Paint()..color = faint,
          );
        }
      }
      y += rows * rowHeight + _gap * 2;
    }
  }
}
