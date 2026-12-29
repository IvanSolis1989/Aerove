part of 'liquid_glass.dart';

const _sourceBlurBudget = 2 * 1024 * 1024;
const _sourceBlurIdle = Duration(seconds: 2);
const _sourceBlurredBand = Object();
typedef _SourceSigma = ({double x, double y, int width, int height});
typedef _SourceBlurImage = ({
  ui.Image image,
  int pixels,
  int used,
  Duration read,
});

class _SourceBlurCache {
  ui.Image? _source;
  Size _size = Size.zero;
  int _seen = 0;
  Duration? _seenFrame;
  Duration? _frame;
  Duration? _askedFrame;
  var _asked = <_LiquidGlassLayer, _SourceSigma>{};
  var _asking = <_LiquidGlassLayer, _SourceSigma>{};
  int _clock = 0;
  int pixels = 0;
  final images = <_SourceSigma, _SourceBlurImage>{};
  final scales = <double>[];
  Set<_SourceSigma> pinned = {};

  int get budget => _sourceBlurBudget;

  void begin(_Wallpaper? source) {
    final image = source?.staticSource == true ? source!.image : null;
    final size = image == null ? Size.zero : source!.size;
    if (!identical(image, _source) || size != _size) {
      _release();
      _source = image;
      _size = size;
      _seen = 0;
      _seenFrame = null;
    }
    final scheduler = SchedulerBinding.instance;
    final frame = scheduler.schedulerPhase == SchedulerPhase.idle
        ? null
        : scheduler.currentFrameTimeStamp;
    if (image != null && frame != null && frame != _seenFrame) {
      _seen++;
      _seenFrame = frame;
    }
    if (frame != null && frame != _askedFrame) {
      _asked = _asking;
      _asking = {};
      _askedFrame = frame;
    }
    _frame = frame;
    pinned = {};
    while (pixels > budget) {
      _evict();
    }
  }

  bool get stable => _source != null && _seen >= 2;

  double canonicalScale(double value) {
    // Rotation arithmetic can change an unchanged scale by a few double ulps.
    for (final scale in scales) {
      if ((scale - value).abs() <=
          32 *
              2.220446049250313e-16 *
              math.max(1, math.max(scale.abs(), value.abs()))) {
        return scale;
      }
    }
    if (scales.length == 64) scales.removeAt(0);
    scales.add(value);
    return value;
  }

  /// A scaling pane asks a new sigma every frame; it builds one once it holds.
  bool settled(_LiquidGlassLayer pane, _SourceSigma sigma) {
    if (_frame == null) return true;
    final last = _asked[pane];
    _asking[pane] = sigma;
    return last == null || last == sigma || images.containsKey(sigma);
  }

  void pin(Set<_SourceSigma> sigmas) {
    pinned = sigmas;
    final frame = _frame;
    if (frame == null) return;
    for (final sigma in images.keys.toList()) {
      if (!pinned.contains(sigma) &&
          frame - images[sigma]!.read > _sourceBlurIdle) {
        _remove(sigma);
      }
    }
  }

  bool _evict() {
    _SourceSigma? oldest;
    var clock = _clock + 1;
    for (final entry in images.entries) {
      if (!pinned.contains(entry.key) && entry.value.used < clock) {
        oldest = entry.key;
        clock = entry.value.used;
      }
    }
    if (oldest == null) return false;
    _remove(oldest);
    return true;
  }

  void _remove(_SourceSigma sigma) {
    final removed = images.remove(sigma)!;
    pixels -= removed.pixels;
    removed.image.dispose();
  }

  ui.Image? read(_SourceSigma sigma) {
    if (images[sigma] case final previous?) {
      images[sigma] = (
        image: previous.image,
        pixels: previous.pixels,
        used: ++_clock,
        read: _frame ?? previous.read,
      );
      return previous.image;
    }
    final frame = _frame;
    if (frame == null) {
      return null;
    }
    final source = _source!;
    final width = sigma.width;
    final height = sigma.height;
    final needed = width * height;
    if (needed > budget) {
      return null;
    }
    while (pixels + needed > budget) {
      if (!_evict()) {
        return null;
      }
    }
    final x = width / source.width;
    final y = height / source.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.saveLayer(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma.x * x,
          sigmaY: sigma.y * y,
          tileMode: TileMode.clamp,
        ),
    );
    // Impeller would scale the blur by a scale left set as the layer restores.
    canvas
      ..save()
      ..scale(x, y)
      ..drawImage(
        source,
        Offset.zero,
        Paint()..filterQuality = FilterQuality.low,
      )
      ..restore()
      ..restore();
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    images[sigma] = (image: image, pixels: needed, used: ++_clock, read: frame);
    pixels += needed;

    return image;
  }

  void _release() {
    for (final entry in images.values) {
      entry.image.dispose();
    }
    images.clear();
    scales.clear();
    pinned = {};

    pixels = 0;
  }

  void dispose() {
    _release();
    _source = null;
    _asked = {};
    _asking = {};
  }
}

class _SourceGeometry {
  _SourceGeometry(this.source, this.cache);

  final _Wallpaper source;
  final _SourceBlurCache cache;
  late final ({double scale, double x, double y})? metrics = _metrics();
  late final Matrix4? inverse = _invert();

  ({double scale, double x, double y})? _metrics() {
    final matrix = source.toHost.storage;
    if (matrix.any((value) => !value.isFinite) ||
        matrix[3] != 0 ||
        matrix[7] != 0 ||
        matrix[11] != 0 ||
        matrix[15] != 1 ||
        matrix[2] != 0 ||
        matrix[6] != 0 ||
        matrix[8] != 0 ||
        matrix[9] != 0 ||
        matrix[10] != 1 ||
        matrix[14] != 0) {
      return null;
    }
    final xx = matrix[0] * matrix[0] + matrix[1] * matrix[1];
    final yy = matrix[4] * matrix[4] + matrix[5] * matrix[5];
    final dot = matrix[0] * matrix[4] + matrix[1] * matrix[5];
    final tolerance = math.max(xx, yy) * 1e-12;
    if (xx <= 0 || (xx - yy).abs() > tolerance || dot.abs() > tolerance) {
      return null;
    }
    return (
      scale: math.sqrt(xx),
      x: source.size.width / source.image.width,
      y: source.size.height / source.image.height,
    );
  }

  Matrix4? _invert() {
    return Matrix4.tryInvert(source.toHost);
  }
}

extension _SourceBlurCapture on _LiquidGlassHostLayer {
  void _prepareSourceBlur(List<_Behind> placed, _Wallpaper? wallpaper) {
    final cache = _sourceBlur;

    cache.begin(wallpaper);
    final plans = <(_Behind, _SourceSigma)>[];
    _SourceGeometry? geometry;
    for (final owner in placed) {
      for (final entry in [owner, ?owner.haze]) {
        final source = entry.wallpaper;
        if (entry.pane.contentBackdrop) {
          continue;
        }
        if (source == null || !source.staticSource) {
          continue;
        }
        if (entry.flatSnapshot != null || entry.flatContent) {
          continue;
        }
        if (entry.style.haze > 0 || entry.style.rimBlur > 0) {
          continue;
        }
        if (!cache.stable) {
          continue;
        }
        if (entry.blurSigma == 0) {
          entry.sourceBlur = source.image;
          continue;
        }
        if (!ui.ImageFilter.isShaderFilterSupported) {
          continue;
        }

        geometry ??= _SourceGeometry(source, cache);
        assert(
          identical(geometry.source.image, source.image) &&
              geometry.source.size == source.size &&
              identical(geometry.source.toHost, source.toHost),
        );
        final sigma = _sourceSigma(entry, geometry);
        if (sigma == null) continue;
        plans.add((entry, sigma));
      }
    }
    cache.pin({for (final (_, sigma) in plans) sigma});
    for (final (entry, sigma) in plans) {
      entry.sourceBlur = cache.read(sigma);
    }
  }

  _SourceSigma? _sourceSigma(_Behind entry, _SourceGeometry geometry) {
    final cache = _sourceBlur;
    final source = geometry.source;
    final metrics = geometry.metrics;
    if (metrics == null) {
      return null;
    }
    final scale = cache.canonicalScale(metrics.scale);
    final x = metrics.x;
    final y = metrics.y;
    final captureX = entry.texelsPerDp * scale * x;
    final captureY = entry.texelsPerDp * scale * y;
    if (!captureX.isFinite ||
        !captureY.isFinite ||
        captureX <= 0 ||
        captureY <= 0) {
      return null;
    }
    // Match the capture density instead of minifying once more at an unrelated sigma-based size.
    final width = source.image.width * captureX;
    final height = source.image.height * captureY;
    if (width > cache.budget || height > cache.budget) {
      return null;
    }
    final sigma = (
      width: math.max(1, width.round()),
      height: math.max(1, height.round()),
      x: entry.blurSigma / captureX,
      y: entry.blurSigma / captureY,
    );
    if (!sigma.x.isFinite ||
        !sigma.y.isFinite ||
        sigma.x <= 0 ||
        sigma.y <= 0) {
      return null;
    }
    final settled = cache.settled(entry.pane, sigma);
    final paneScale = math.max(
      entry.toHost.storage[0].abs(),
      entry.toHost.storage[5].abs(),
    );
    final bend =
        math.max(0.0, -entry.style.refraction) + entry.style.dispersion;
    final samples = entry.visibleBounds
        .inflate((3 * entry.style.rimBlur + bend + 2) * paneScale)
        .intersect(bounds);
    final kernel = (3 * entry.blurSigma).ceil() / entry.texelsPerDp;
    if (!_encloses(entry.slot.deflate(kernel), samples)) {
      return null;
    }
    final inverse = geometry.inverse;
    if (inverse == null) {
      return null;
    }
    final logical = MatrixUtils.transformRect(inverse, samples);
    final pixels = Rect.fromLTRB(
      logical.left / x,
      logical.top / y,
      logical.right / x,
      logical.bottom / y,
    );
    final kernelX = (3 * sigma.x).ceil() + 1;
    final kernelY = (3 * sigma.y).ceil() + 1;
    if (!_encloses(
      Rect.fromLTRB(
        kernelX.toDouble(),
        kernelY.toDouble(),
        source.image.width - kernelX.toDouble(),
        source.image.height - kernelY.toDouble(),
      ),
      pixels,
    )) {
      return null;
    }
    if (!settled) {
      return null;
    }
    return sigma;
  }
}
