part of 'liquid_glass.dart';

// A capture shrinks while a sigma of its frost still spans two of its own
// pixels; at one, where g1455 records its regular finish, text under dark glass
// shows blocks. g1455 measured no divisor past _maxDivisor.
const double _captureFrost = 2;
const int _maxDivisor = 8;
const double _maxCaptureSide = 2048;
// The blur of a downscaled capture read linearly, in its own pixels.
const double _captureSoftness = 0.5;
// How far content may paint past the bounds its layer was recorded for.
const double _overflow = 64;
// Impeller keeps the targets of layers and of their blurs by size for a few
// frames: a layer resized as content moves would miss them every frame.
const double _atlasStep = 32;
// Past this many sigmas of its frost a pane takes under 1% of what it reads, so
// one painted there does not raise it a level.
const double _levelReach = 2.5;
const double _heldFrostShare = 0.9;
const double _coveredPixelsPerDp = 0.5;
const double _maxCoveredSide = 1024;
// Offsets into a pane's mapping, in the order of the shader's uniforms.
const _hazeSample = 10;
const _hazeShare = 18;
const _noHaze = <double>[0, 0, 1, 1, 0, 0, 0, 0];

typedef LiquidGlassCapture = ({
  int snapshots,
  int keptBands,
  int occludedPanes,
  int clippedPanes,
  int replayedPanes,
  int atlasPixels,
  int coveredRecordings,
  int skippedPanes,
  int bandPicturesRecorded,
  int wallpaperDrawsRecorded,
  int coverageGroupings,
  int coverageModeChecks,
  int entryInversions,
  int invertedEntries,
  int bodySourceSearches,
  int paneAncestorSearchSteps,
  int opacityAncestorSearchSteps,
  int gatherVisitedLayers,
  int gatheredCoverage,
  int flatPanes,
  List<
    ({
      Rect pane,
      Rect slot,
      Rect place,
      double scale,
      int level,
      bool wallpaper,
      ui.Image atlas,
    })
  >
  panes,
});

/// What tests count and switch in the glass.
@visibleForTesting
abstract final class LiquidGlassDebug {
  static LiquidGlassCapture? lastCapture;
  static LiquidGlassInkCapture? lastInkCapture;
  static bool get shaderReady => _GlassProgram._program != null;
  static int captures = 0;

  /// How many panes hold a capture, under a host or not.
  static int get heldCaptures => _LiquidGlassLayer._capturesHeld;
  static int atlasRecorders = 0;
  static int lookRecomputes = 0;
  static int mappingExpansions = 0;
  static int contrastBakes = 0;
  static int displacedDraws = 0;
  static int refractionFallbackDraws = 0;
  static int standardBlurDraws = 0;
  static int inkFilterDraws = 0;
  static bool? carryBandsOverride;
  static bool? skipRimOverride;
}

/// Draws the panes below from one capture of what lies behind them, taken as
/// the frame is composited, in place of each pane reading the backdrop
/// (.agents/architecture.md). Only one may enclose a pane.
class LiquidGlassHost extends StatelessWidget {
  const LiquidGlassHost({
    super.key,
    required this.enabled,
    this.wallpaperOnly = false,
    required this.child,
  });

  final bool enabled;

  /// Samples the shared color field, except panes opting into content.
  final bool wallpaperOnly;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _LiquidGlassHostBox(
      enabled: enabled,
      wallpaperOnly: wallpaperOnly,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      quality: LiquidGlassScope.qualityOf(context),
      child: child,
    );
  }
}

/// Fades [child] as [FadeTransition] does, but as Core Animation fades a layer:
/// the panes within still bend what lies behind it, and fade with the rest.
class LiquidGlassFade extends SingleChildRenderObjectWidget {
  const LiquidGlassFade({super.key, required this.opacity, super.child});

  final Animation<double> opacity;

  /// [PaintingContext.pushOpacity] for a render object, fading as this does.
  static void push(
    PaintingContext context,
    Offset offset,
    int alpha,
    PaintingContextCallback painter,
  ) {
    context.pushLayer(
      _LiquidGlassFadeLayer()
        ..alpha = alpha
        ..offset = offset,
      painter,
      Offset.zero,
    );
  }

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderLiquidGlassFade(opacity);
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderLiquidGlassFade).opacity = opacity;
  }
}

class _RenderLiquidGlassFade extends RenderProxyBox {
  _RenderLiquidGlassFade(this._opacity);

  final _layer = LayerHandle<_LiquidGlassFadeLayer>();
  var _visible = true;

  Animation<double> _opacity;
  set opacity(Animation<double> value) {
    if (value == _opacity) {
      return;
    }
    if (attached) {
      _opacity.removeListener(_update);
      value.addListener(_update);
    }
    _opacity = value;
    _update();
  }

  void _update() {
    final visible = _alpha != 0;
    if (visible != _visible) {
      _visible = visible;
      markNeedsSemanticsUpdate();
    }
    markNeedsPaint();
  }

  int get _alpha =>
      ui.Color.getAlphaFromOpacity(_opacity.value.clamp(0.0, 1.0));

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _opacity.addListener(_update);
    _update();
  }

  @override
  void detach() {
    _opacity.removeListener(_update);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final alpha = _alpha;
    if (child == null || alpha == 0) {
      _layer.layer = null;
      return;
    }
    final layer = _layer.layer ??= _LiquidGlassFadeLayer();
    layer
      ..alpha = alpha
      ..offset = offset;
    context.pushLayer(layer, super.paint, Offset.zero);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_visible) {
      super.visitChildrenForSemantics(visitor);
    }
  }
}

class _LiquidGlassFadeLayer extends OpacityLayer {}

/// Dims what it covers by [color], under [child], as a modal barrier does. An
/// even scrim blurs to itself, so a pane above takes it from the shader rather
/// than its capture, and a scrim fading renews none.
class LiquidGlassVeil extends SingleChildRenderObjectWidget {
  const LiquidGlassVeil({super.key, required this.color, super.child});

  final Animation<Color?> color;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderLiquidGlassVeil(color);
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderLiquidGlassVeil).color = color;
  }
}

class _RenderLiquidGlassVeil extends RenderProxyBox {
  _RenderLiquidGlassVeil(this._color);

  final _layer = LayerHandle<_LiquidGlassVeilLayer>();

  Animation<Color?> _color;
  set color(Animation<Color?> value) {
    if (value == _color) {
      return;
    }
    if (attached) {
      _color.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _color = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _color.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _color.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final color = _color.value;
    if (color == null || color.a == 0) {
      _layer.layer = null;
    } else {
      final layer = _layer.layer ??= _LiquidGlassVeilLayer();
      layer
        ..color = color
        ..rect = offset & size;
      context.pushLayer(
        layer,
        (context, _) =>
            context.canvas.drawRect(layer.rect, Paint()..color = color),
        Offset.zero,
      );
    }
    super.paint(context, offset);
  }
}

class _LiquidGlassVeilLayer extends ContainerLayer {
  Color color = const Color(0x00000000);
  Rect rect = Rect.zero;
}

class _LiquidGlassHostBox extends SingleChildRenderObjectWidget {
  const _LiquidGlassHostBox({
    required this.enabled,
    required this.devicePixelRatio,
    required this.quality,
    required this.wallpaperOnly,
    super.child,
  });

  final bool enabled;
  final double devicePixelRatio;
  final LiquidGlassQuality quality;
  final bool wallpaperOnly;

  @override
  _RenderLiquidGlassHost createRenderObject(BuildContext context) {
    return _RenderLiquidGlassHost(
      enabled: enabled,
      devicePixelRatio: devicePixelRatio,
      quality: quality,
      wallpaperOnly: wallpaperOnly,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidGlassHost renderObject,
  ) {
    renderObject
      ..enabled = enabled
      ..devicePixelRatio = devicePixelRatio
      ..quality = quality
      ..wallpaperOnly = wallpaperOnly;
  }
}

class _RenderLiquidGlassHost extends RenderProxyBox
    with WidgetsBindingObserver {
  _RenderLiquidGlassHost({
    required bool enabled,
    required double devicePixelRatio,
    required LiquidGlassQuality quality,
    required bool wallpaperOnly,
  }) : _enabled = enabled,
       _devicePixelRatio = devicePixelRatio,
       _quality = quality,
       _wallpaperOnly = wallpaperOnly;

  final _layer = LayerHandle<_LiquidGlassHostLayer>();

  bool _enabled;
  bool _suspended = false;
  bool _wallpaperOnly;
  set wallpaperOnly(bool value) {
    if (_wallpaperOnly == value) return;
    _wallpaperOnly = value;
    markNeedsPaint();
  }

  set enabled(bool value) {
    if (value == _enabled) {
      return;
    }
    _enabled = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  double _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) {
      return;
    }
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  LiquidGlassQuality _quality;
  set quality(LiquidGlassQuality value) {
    if (value == _quality) {
      return;
    }
    _quality = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _enabled;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) didChangeAppLifecycleState(state);
  }

  @override
  void detach() {
    WidgetsBinding.instance.removeObserver(this);
    super.detach();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _suspended = true;
      final layer = _layer.layer;
      if (layer != null) {
        layer.suspended = true;
        layer._trimCaches(all: true);
      }
    } else if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive) {
      _suspended = false;
      _layer.layer?.suspended = false;
      markNeedsPaint();
    }
  }

  @override
  void didHaveMemoryPressure() {
    final state = WidgetsBinding.instance.lifecycleState;
    final hidden =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    _layer.layer?._trimCaches(all: hidden, preserveModal: !hidden);
    if (!hidden) markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_enabled) {
      _release();
      super.paint(context, offset);
      return;
    }
    final layer = _layer.layer ??= _LiquidGlassHostLayer();
    layer
      ..devicePixelRatio = _devicePixelRatio
      ..quality = _quality
      ..wallpaperOnly = _wallpaperOnly
      ..suspended = _suspended
      ..bounds = offset & size;
    context.pushLayer(layer, super.paint, offset);
  }

  // A pane captured on a pass still current would keep drawing from it.
  void _release() {
    _layer.layer = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }
}

class _GlassScan {
  final found = <_Behind>[];
  final panes = <_LiquidGlassLayer>{};
  final coverage = <_GlassCoverage>[];
  final inks = <(LiquidGlassInkLayer, Matrix4, bool)>[];
  final backdrops = <(LiquidGlassBackdropLayer, Matrix4, bool)>[];
  (_ColorFieldLayer, Matrix4)? field;
}

class _LiquidGlassHostLayer extends ContainerLayer {
  static int _pass = 0;
  static int? _activePass;
  int? _renderPass;

  double devicePixelRatio = 1;
  LiquidGlassQuality quality = LiquidGlassQuality.ultra;
  Rect bounds = Rect.zero;
  bool wallpaperOnly = false;
  bool _suspended = false;
  set suspended(bool value) {
    if (_suspended == value) return;
    _suspended = value;
    markNeedsAddToScene();
  }

  final _atlases = <_GlassAtlas>[];
  final _contrasts = <({ui.Image image, List<Object?> key})?>[];
  int _replayedPanes = 0;
  final _flatSnapshots = <_LiquidGlassOcclusionLayer, _FlatSnapshot>{};
  final _sourceBlur = _SourceBlurCache();
  bool _trimBeforeCapture = false;
  int _skippedPanes = 0;
  int _bandPicturesRecorded = 0;
  int _wallpaperDrawsRecorded = 0;
  int _coverageGroupings = 0;
  int _coverageModeChecks = 0;
  int _entryInversions = 0;
  int _bodySourceSearches = 0;
  int _paneAncestorSearchSteps = 0;
  int _opacityAncestorSearchSteps = 0;
  int _gatherVisitedLayers = 0;
  final _invertedEntries = <_Behind>{};

  Matrix4? _entryInverse(_Behind entry, {bool tryInvert = false}) {
    if (entry.inverseReady) {
      final inverse = entry.inverse;
      if (inverse == null && !tryInvert) {
        throw ArgumentError.value(
          entry.toHost,
          'other',
          'Matrix cannot be inverted',
        );
      }
      return inverse;
    }
    assert(() {
      _entryInversions++;
      _invertedEntries.add(entry);
      return true;
    }());
    final inverse = tryInvert
        ? Matrix4.tryInvert(entry.toHost)
        : Matrix4.inverted(entry.toHost);
    entry
      ..inverse = inverse
      ..inverseReady = true;
    return inverse;
  }

  void _trimCaches({required bool all, bool preserveModal = false}) {
    if (all) {
      for (final pane in _panes) {
        pane._trimCapture(preserveFrozen: preserveModal);
      }
    }
    if (all) {
      for (final atlas in _atlases) {
        atlas.image.dispose();
      }
      _atlases.clear();
      for (final contrast in _contrasts) {
        contrast?.image.dispose();
      }
      _contrasts.clear();
    }
    if (!preserveModal) {
      for (final cached in _flatSnapshots.values) {
        cached.image.dispose();
      }
      _flatSnapshots.clear();
    }
    _sourceBlur.dispose();
    _trimBeforeCapture = !all;
    markNeedsAddToScene();
    assert(() {
      if (all) LiquidGlassDebug.lastCapture = null;
      return true;
    }());
  }

  var _panes = <_LiquidGlassLayer>{};

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_activePass != null && !wallpaperOnly) {
      super.addToScene(builder);
      return;
    }
    if (!_suspended) {
      _capture();
      _renderPass = _pass;
      updateSubtreeNeedsAddToScene();
    }
    final previous = _activePass;
    _activePass = _renderPass;
    try {
      super.addToScene(builder);
    } finally {
      _activePass = previous;
    }
  }

  @override
  void dispose() {
    for (final pane in _panes) {
      pane._trimCapture();
    }
    _panes = {};
    for (final atlas in _atlases) {
      atlas.image.dispose();
    }
    _atlases.clear();
    for (final contrast in _contrasts) {
      contrast?.image.dispose();
    }
    _contrasts.clear();
    for (final cached in _flatSnapshots.values) {
      cached.image.dispose();
    }
    _flatSnapshots.clear();
    _sourceBlur.dispose();
    super.dispose();
  }

  void _capture() {
    if (_trimBeforeCapture) {
      _trimCaches(all: true, preserveModal: true);
    }
    _pass++;
    _replayedPanes = 0;
    _skippedPanes = 0;
    assert(() {
      _bandPicturesRecorded = 0;
      _wallpaperDrawsRecorded = 0;
      _coverageGroupings = 0;
      _coverageModeChecks = 0;
      _entryInversions = 0;
      _bodySourceSearches = 0;
      _paneAncestorSearchSteps = 0;
      _opacityAncestorSearchSteps = 0;
      _gatherVisitedLayers = 0;
      _invertedEntries.clear();
      return true;
    }());
    final scan = _GlassScan();
    _gather(
      this,
      Matrix4.identity(),
      this,
      Matrix4.identity(),
      [],
      scan,
      _GlassVisibility(bounds, 1 / devicePixelRatio),
    );
    final (:found, :panes, :coverage) = (
      found: scan.found,
      panes: scan.panes,
      coverage: scan.coverage,
    );
    final wallpaper = _captureInk(scan);
    for (final pane in _panes.difference(panes)) {
      pane._trimCapture();
    }
    _panes = panes;
    final orderedCoverage = _groupCoverage(coverage);
    final placed = <_Behind>[];
    for (final (index, entry) in found.indexed) {
      if (!entry.pane.contentBackdrop) entry.wallpaper = wallpaper;
      if (entry.wallpaper == null) {
        entry.flatBoundary = null;
      } else if (entry.flatContent) {
        entry.root = this;
        entry.rootToHost = Matrix4.identity();
      }
      _occlude(entry, index, orderedCoverage);
      if (entry.visible != null && entry.needsFreeze) {
        if (entry.pane._freezeCaptured()) {
          if (entry.visibleBounds.isEmpty) {
            if (entry.plain == null) {
              entry.pane._captureFrozen(_pass);
            } else {
              final inverse = _entryInverse(entry)!.storage;
              entry.pane._captureCovered(
                _pass,
                entry.style,
                entry.covered?.transform(inverse),
                entry.plain?.transform(inverse),
                entry.coverageKey,
                entry.feathers,
              );
            }
            continue;
          }
        } else {
          entry.freezeAfterCapture = true;
          entry.coveredVisible = entry.visible;
          entry.visible = null;
        }
      } else {
        entry.pane._thawCaptured();
      }
      if (entry.visible != null && entry.visibleBounds.isEmpty) {
        entry.pane._capturePlain(_pass, entry.style);
        continue;
      }
      if (_place(entry)) {
        placed.add(entry);
        if (entry.style.haze > 0) {
          final haze = _Behind.hazeOf(entry);
          if (_place(haze)) {
            entry.haze = haze;
          }
        }
      } else {
        entry.pane._captureNothing(_pass);
      }
    }
    _prepareFlatSnapshots(placed);
    _prepareSourceBlur(placed, wallpaper);
    var levels = 0;
    final contentLevel = placed.any((entry) => entry.wallpaper != null) ? 1 : 0;
    for (final (index, entry) in placed.indexed) {
      if (wallpaper != null) {
        entry.level = entry.wallpaper == null ? contentLevel : 0;
        levels = math.max(levels, entry.level + 1);
        continue;
      }
      final group = entry.pane.group;
      for (final before in placed.take(index)) {
        if ((identical(entry.root, this) ||
                before.ancestors.contains(entry.root)) &&
            (group == null || !identical(before.pane.group, group)) &&
            before.visibleBounds.overlaps(entry.reach)) {
          entry.level = math.max(entry.level, before.level + 1);
        }
      }
      levels = math.max(levels, entry.level + 1);
    }
    var snapshots = 0;
    var keptBands = 0;
    for (var level = 0; level < levels; level++) {
      final members = [
        for (final entry in placed)
          if (entry.level == level) entry,
      ];
      final (:atlas, :taken, :kept) = _snapshot(level, [
        for (final entry in members) ...[entry, ?entry.haze],
      ]);
      if (taken) {
        snapshots++;
        keptBands += kept;
      }
      final contrast = _bakeContrast(level, atlas, members);
      var contrastIndex = 0;
      for (final entry in members) {
        entry.atlas = atlas;
        final sample = contrast != null && _needsContrast(entry);
        _publish(
          entry,
          atlas,
          contrast: sample ? contrast : null,
          contrastX: sample ? (contrastIndex++ + 0.5) / contrast.width : -1,
        );
      }
    }
    while (_contrasts.length > levels) {
      _contrasts.removeLast()?.image.dispose();
    }
    while (_atlases.length > levels) {
      _atlases.removeLast().image.dispose();
    }
    assert(() {
      LiquidGlassDebug.captures++;
      LiquidGlassDebug.lastCapture = (
        bandPicturesRecorded: _bandPicturesRecorded,
        wallpaperDrawsRecorded: _wallpaperDrawsRecorded,
        coverageGroupings: _coverageGroupings,
        coverageModeChecks: _coverageModeChecks,
        entryInversions: _entryInversions,
        invertedEntries: _invertedEntries.length,
        bodySourceSearches: _bodySourceSearches,
        paneAncestorSearchSteps: _paneAncestorSearchSteps,
        opacityAncestorSearchSteps: _opacityAncestorSearchSteps,
        gatherVisitedLayers: _gatherVisitedLayers,
        gatheredCoverage: coverage.length,
        flatPanes: found.where((entry) => entry.flatContent).length,
        skippedPanes: _skippedPanes,
        snapshots: snapshots,
        keptBands: keptBands,
        occludedPanes: found
            .where(
              (entry) => entry.visible != null && entry.visibleBounds.isEmpty,
            )
            .length,
        clippedPanes: placed.where((entry) => entry.visible != null).length,
        replayedPanes: _replayedPanes,
        atlasPixels: _atlases.fold(
          0,
          (sum, atlas) => sum + atlas.image.width * atlas.image.height,
        ),
        coveredRecordings: found.fold(
          0,
          (sum, entry) => sum + entry.pane._coveredRecordings,
        ),
        panes: [
          for (final entry in placed)
            (
              pane: entry.device,
              slot: entry.slot,
              place: entry.place,
              scale: entry.texelsPerDp,
              level: entry.level,
              wallpaper: entry.wallpaper != null,
              atlas: entry.atlas!,
            ),
        ],
      );
      _invertedEntries.clear();
      return true;
    }());
  }

  void _gather(
    ContainerLayer layer,
    Matrix4 toHost,
    ContainerLayer root,
    Matrix4 rootToHost,
    List<ContainerLayer> chain,
    _GlassScan scan,
    _GlassVisibility visibility, {
    _LiquidGlassOcclusionLayer? nearestBoundary,
    bool hasNonOpaqueOpacityAncestor = false,
  }) {
    if (layer is _LiquidGlassDecorationLayer) {
      layer.enabled = quality == LiquidGlassQuality.ultra;
      if (!layer.enabled) return;
    }
    final boundary = layer is _LiquidGlassOcclusionLayer
        ? layer
        : nearestBoundary;
    final nonOpaque =
        hasNonOpaqueOpacityAncestor ||
        layer is OpacityLayer && layer.alpha != 255;
    chain.add(layer);
    for (Layer? child = layer.firstChild; child != null;) {
      assert(() {
        _gatherVisitedLayers++;
        return true;
      }());
      switch (child) {
        case final _LiquidGlassLayer pane:
          scan.panes.add(pane);
          pane._setSimpleBlur(quality == LiquidGlassQuality.standard);
          final style = pane.style.forQuality(quality);
          final storage = toHost.storage;
          final stretch = math.max(storage[0].abs(), storage[5].abs());
          if (!visibility.shows(pane.rect, toHost)) {
            _skippedPanes++;
            if (pane._captured != null || pane._captureShader != null) {
              pane._trimCapture(preserveFrozen: true);
            }
            pane._capturedPass = _pass;
            break;
          }
          scan.found.add(
            _Behind(
                pane,
                pane.steadyFrost && stretch > 0
                    ? style.copyWith(
                        blur: style.blur / stretch,
                        hazeBlur: style.hazeBlur / stretch,
                      )
                    : style,
                toHost,
                root,
                rootToHost,
                chain.toSet(),
              )
              ..flatBoundary =
                  wallpaperOnly &&
                      !pane.contentBackdrop &&
                      boundary?.captureContent == true
                  ? boundary
                  : null,
          );
        case final ContainerLayer container:
          // An isolated preview owns its child scene; neither scan uses it.
          if (container is _LiquidGlassHostLayer && container.wallpaperOnly) {
            break;
          }
          final transform = _within(container, toHost);
          final visible = visibility.through(container, transform);
          if (visible.isEmpty) break;
          switch (container) {
            case final _ColorFieldLayer field:
              scan.field = (field, transform);
            case final _LiquidGlassOcclusionLayer cover
                when !nonOpaque && _coverIsUnclipped(cover, transform, chain):
              scan.coverage.add(
                _GlassCoverage(
                  cover,
                  transform,
                  scan.found.length,
                  beforeInk: scan.inks.length,
                ),
              );
            case final LiquidGlassInkLayer ink:
              ink._capturePass = _pass;
              scan.inks.add((
                ink,
                transform,
                visible.shows(ink.paintBounds, transform),
              ));
            case final LiquidGlassBackdropLayer backdrop:
              backdrop._capturePass = _pass;
              scan.backdrops.add((
                backdrop,
                transform,
                visible.shows(Offset.zero & backdrop.size, transform),
              ));
          }
          final offscreen = _drawsOffscreen(container);
          _gather(
            container,
            transform,
            offscreen ? container : root,
            offscreen ? toHost : rootToHost,
            chain,
            scan,
            visible,
            nearestBoundary: boundary,
            hasNonOpaqueOpacityAncestor: nonOpaque,
          );
      }
      child = child.nextSibling;
    }
    chain.removeLast();
  }

  bool _coverIsUnclipped(
    _LiquidGlassOcclusionLayer cover,
    Matrix4 toHost,
    List<ContainerLayer> ancestors,
  ) {
    var transform = Matrix4.identity();
    Rect? paintedBounds;
    for (final layer in ancestors.skip(1)) {
      transform = _within(layer, transform);
      switch (layer) {
        case ClipRectLayer(:final clipRect?, :final clipBehavior)
            when clipBehavior != Clip.none:
          final matrix = transform.storage;
          if (matrix[1] != 0 ||
              matrix[4] != 0 ||
              matrix[3] != 0 ||
              matrix[7] != 0 ||
              matrix[11] != 0 ||
              matrix[15] != 1) {
            return false;
          }
          final clip = MatrixUtils.transformRect(transform, clipRect);
          final inner = clipBehavior == Clip.hardEdge
              ? clip
              : clip.deflate(1 / devicePixelRatio);
          if (paintedBounds == null) {
            var local = cover.path.getBounds();
            if (cover.geometry case (
              _,
              _,
              final rect,
              final feather,
            ) when feather > 0) {
              local = local.expandToInclude(
                Rect.fromLTWH(rect.left, rect.bottom, rect.width, feather),
              );
            }
            paintedBounds = MatrixUtils.transformRect(toHost, local);
          }
          if (!paintedBounds.isFinite || !_encloses(inner, paintedBounds)) {
            return false;
          }
        case ClipRRectLayer(:final clipBehavior) ||
                ClipRSuperellipseLayer(:final clipBehavior) ||
                ClipPathLayer(:final clipBehavior)
            when clipBehavior != Clip.none:
        case BackdropFilterLayer() ||
            ImageFilterLayer() ||
            ColorFilterLayer() ||
            ShaderMaskLayer():
          // Membership of a bounding rectangle cannot prove that this
          // ancestor leaves all covered pixels intact.
          return false;
      }
    }
    return true;
  }

  List<_GlassCoverage> _groupCoverage(List<_GlassCoverage> coverage) {
    assert(() {
      _coverageGroupings++;
      return true;
    }());
    bool modeIs(_GlassCoverage cover, LiquidGlassOcclusionMode mode) {
      assert(() {
        _coverageModeChecks++;
        return true;
      }());
      return cover.layer.mode == mode;
    }

    return [
      ...coverage.where(
        (cover) => modeIs(cover, LiquidGlassOcclusionMode.freeze),
      ),
      ...coverage.where(
        (cover) => modeIs(cover, LiquidGlassOcclusionMode.plain),
      ),
    ];
  }

  void _occlude(_Behind entry, int index, List<_GlassCoverage> coverage) {
    Path? visible;
    for (final cover in coverage) {
      final plain = cover.layer.mode == LiquidGlassOcclusionMode.plain;
      final feather = cover.feather;
      if (index >= cover.before ||
          entry.ancestors.contains(cover.layer) ||
          (!entry.visibleBounds.overlaps(cover.bounds) &&
              !(feather?.path.getBounds().overlaps(entry.visibleBounds) ??
                  false))) {
        continue;
      }
      visible ??=
          (entry.pane.outline ??
                  (Path()..addRSuperellipse(
                    entry.pane.corners.toRSuperellipse(entry.pane.rect),
                  )))
              .transform(entry.toHost.storage);
      final overlap = Path.combine(
        PathOperation.intersect,
        visible,
        cover.path,
      );
      final inBand = feather == null
          ? null
          : Path.combine(PathOperation.intersect, visible, feather.path);
      if (overlap.getBounds().isEmpty &&
          (inBand?.getBounds().isEmpty ?? true)) {
        continue;
      }
      if (!plain) entry.needsFreeze = true;
      if (!overlap.getBounds().isEmpty) {
        visible = Path.combine(PathOperation.difference, visible, cover.path);
        final previous = plain ? entry.plain : entry.covered;
        final combined = Path.combine(
          PathOperation.union,
          previous ?? Path(),
          cover.path,
        );
        if (plain) {
          entry.plain = combined;
        } else {
          entry.covered = combined;
        }
      }
      if (inBand != null && !inBand.getBounds().isEmpty) {
        final inverse = _entryInverse(entry, tryInvert: true);
        if (inverse != null) {
          entry.feathers.add(
            _GlassFeather(
              cover.layer.geometry!.$3,
              cover.layer.geometry!.$4,
              inverse.clone()..multiply(cover.toHost),
              plain: plain,
            ),
          );
        }
      }
      entry.visible = visible;
      entry.coverageKey.addAll([
        cover.layer.path,
        cover.layer.geometry!.$4,
        cover.layer.mode,
        ...cover.toHost.storage,
      ]);
      if (visible.getBounds().isEmpty) break;
    }
    if (entry.visible != null) entry.coverageKey.addAll(entry.toHost.storage);
  }

  /// Snaps the slot to the capture's pixels, so that content holding still
  /// lands on the same ones while the pane moves. A pane with a hold keeps
  /// its slot while it fits inside at no more frost, nor much less, as a
  /// spring settling past its card would need, rather than glass fading.
  bool _place(_Behind entry) {
    final pane = entry.pane;
    final style = entry.style;
    final hazed = entry.hazed;
    final blur = hazed ? style.hazeBlur : style.blur;
    final storage = entry.toHost.storage;
    final stretch = math.max(storage[0].abs(), storage[5].abs());
    final device = entry.visibleBounds;
    if (stretch == 0 || device.isEmpty || !device.overlaps(bounds)) {
      pane
        .._held = null
        .._heldHaze = null;
      return false;
    }
    final hold = entry.visible == null ? pane.hold : null;
    final sweep = hold == null
        ? device
        : device.expandToInclude(MatrixUtils.transformRect(entry.toHost, hold));
    final bend = math.max(0.0, -style.refraction) + style.dispersion;
    final reach = (3 * (blur + style.rimBlur) + bend + 2) * stretch;
    entry.reach = sweep.inflate(
      (_levelReach * (blur + style.rimBlur) + bend) * stretch,
    );
    final needed = device.inflate(reach).intersect(bounds);
    final covered = sweep.inflate(reach).intersect(bounds);
    final longest = math.max(covered.width, covered.height) * devicePixelRatio;
    final captured = !hazed && hold != null && pane.program != null
        ? math.min(blur, pane.holdFrost ?? blur)
        : blur;
    final divisor = math.max(
      math.min(
        _maxDivisor,
        math.max(
          1,
          (captured * stretch * devicePixelRatio / _captureFrost).floor(),
        ),
      ),
      (longest / _maxCaptureSide).ceil(),
    );
    final scale = devicePixelRatio / divisor;
    final frost = captured * stretch * scale;
    final softness = divisor > 1 ? _captureSoftness : 0.0;
    final blurSigma = frost > softness
        ? math.sqrt(frost * frost - softness * softness)
        : 0.0;
    final held = hazed ? pane._heldHaze : pane._held;
    final _Placement placement;
    if (hold != null &&
        held != null &&
        held.texelsPerDp == scale &&
        held.blurSigma >= blurSigma &&
        blurSigma >= held.blurSigma * _heldFrostShare &&
        _encloses(held.slot, needed)) {
      placement = held;
    } else {
      final left = (covered.left * scale).floorToDouble();
      final top = (covered.top * scale).floorToDouble();
      final right = (covered.right * scale).ceilToDouble();
      final bottom = (covered.bottom * scale).ceilToDouble();
      placement = (
        slot: Rect.fromLTRB(
          left / scale,
          top / scale,
          right / scale,
          bottom / scale,
        ),
        texels: Size(right - left, bottom - top),
        texelsPerDp: scale,
        heldFrost: math.max(frost, softness),
        blurSigma: blurSigma,
      );
    }
    if (hazed) {
      pane._heldHaze = hold == null ? null : placement;
    } else {
      pane._held = hold == null ? null : placement;
    }
    entry
      ..texelsPerDp = placement.texelsPerDp
      ..heldFrost = placement.heldFrost
      ..blurSigma = placement.blurSigma
      ..slot = placement.slot
      ..texels = placement.texels;
    return true;
  }

  void _prepareFlatSnapshots(List<_Behind> entries) {
    final groups = <_LiquidGlassOcclusionLayer, List<_Behind>>{};
    for (final entry in entries) {
      if (entry.flatBoundary case final boundary?
          when entry.wallpaper != null) {
        (groups[boundary] ??= []).add(entry);
      }
    }
    for (final group in groups.entries) {
      final members = group.value;
      final requested = members
          .map(
            (entry) => entry.haze == null
                ? entry.slot
                : entry.slot.expandToInclude(entry.haze!.slot),
          )
          .reduce((a, b) => a.expandToInclude(b));
      final previous = _flatSnapshots[group.key];
      final area = previous != null && _encloses(previous.bounds, requested)
          ? previous.bounds
          : requested;
      final scale = math.min(
        _coveredPixelsPerDp,
        _maxCoveredSide / area.longestSide,
      );
      final key = <Object?>[area, scale];
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(scale)
        ..translate(-area.left, -area.top);
      final entry = members.first;
      entry.flatCaptureBounds = area;
      entry.flatUI = true;
      _Replay(canvas, key, entry).run();
      entry.flatUI = false;
      entry.flatCaptureBounds = null;
      final picture = recorder.endRecording();
      final _FlatSnapshot cached;
      if (previous != null && listEquals(previous.key, key)) {
        picture.dispose();
        cached = previous;
      } else {
        final image = picture.toImageSync(
          math.max(1, (area.width * scale).ceil()),
          math.max(1, (area.height * scale).ceil()),
        );
        picture.dispose();
        previous?.image.dispose();
        cached = (image: image, bounds: area, key: key);
        _flatSnapshots[group.key] = cached;
      }
      for (final entry in members) {
        entry.flatSnapshot = cached;
        entry.haze?.flatSnapshot = cached;
      }
    }
    for (final boundary in _flatSnapshots.keys.toList()) {
      if (!groups.containsKey(boundary)) {
        _flatSnapshots.remove(boundary)!.image.dispose();
      }
    }
  }

  ({ui.Image atlas, bool taken, int kept}) _snapshot(
    int level,
    List<_Behind> members,
  ) {
    final previous = level < _atlases.length ? _atlases[level] : null;
    final wallpaper = _sourceBlur.stable ? members.first.wallpaper : null;
    if (wallpaper != null &&
        previous != null &&
        _reuseWallpaperAtlas(previous.wallpaper, wallpaper, members)) {
      return (atlas: previous.image, taken: false, kept: 0);
    }
    // Slots that blur alike lie together, under one layer that blurs them;
    // one that does not blur lies alone, so it is kept or drawn on its own.
    final classes = <Object, List<_Behind>>{};
    List<(_Behind, _Behind)>? aliases;
    _Behind? lastWallpaperSlot;
    for (final entry in members) {
      final wallpaper = entry.wallpaper;
      // No second atlas blur may mix this slot with its neighbors.
      final canShare =
          wallpaper != null &&
          entry.flatSnapshot == null &&
          (entry.sourceBlur != null || entry.blurSigma == 0);
      final original = lastWallpaperSlot;
      if (canShare &&
          original != null &&
          entry.slot == original.slot &&
          entry.texelsPerDp == original.texelsPerDp &&
          entry.texels == original.texels &&
          identical(
            entry.sourceBlur ?? wallpaper.image,
            original.sourceBlur ?? original.wallpaper!.image,
          )) {
        (aliases ??= []).add((entry, original));
        continue;
      }
      lastWallpaperSlot = canShare ? entry : null;
      (classes[entry.sourceBlur != null && entry.blurSigma > 0
                  ? _sourceBlurredBand
                  : entry.blurSigma == 0
                  ? entry
                  : entry.blurSigma] ??=
              [])
          .add(entry);
    }
    double step(double extent) => (extent / _atlasStep).ceil() * _atlasStep;
    final bandMembers = classes.values.toList(growable: false);
    final bands = <_Band>[];
    var top = 0.0;
    for (final entries in bandMembers) {
      var bottom = 0.0;
      var width = 0.0;
      for (final entry in entries) {
        entry.place = Offset(0, top + bottom) & entry.texels;
        bottom += entry.texels.height;
        width = math.max(width, entry.texels.width);
      }
      final rect = Rect.fromLTWH(0, top, step(width), step(bottom));
      final sigma = entries.first.sourceBlur == null
          ? entries.first.blurSigma
          : 0.0;
      final drawn = <Object?>[sigma, rect.size];
      for (final entry in entries) {
        _bandEntryKey(drawn, entry, rect);
        if (entry.wallpaper == null) {
          entry.veil = _Replay(null, drawn, entry).run();
        }
      }
      bands.add((rect: rect, sigma: sigma, drawn: drawn));
      top = rect.bottom;
    }
    if (aliases != null) {
      for (final (entry, original) in aliases) {
        entry.place = original.place;
      }
    }
    final size = Size(
      bands.fold(0.0, (width, band) => math.max(width, band.rect.width)),
      top,
    );
    final wallLayout = wallpaper == null
        ? null
        : _rememberWallpaperAtlas(wallpaper, members);
    final last = previous?.bands ?? const <_Band>[];
    if (previous != null &&
        previous.image.width == size.width &&
        previous.image.height == size.height &&
        last.length == bands.length &&
        bands.indexed.every(
          (band) =>
              band.$2.rect == last[band.$1].rect &&
              listEquals(band.$2.drawn, last[band.$1].drawn),
        )) {
      _atlases[level] = (
        image: previous.image,
        bands: bands,
        wallpaper: wallLayout,
      );
      return (atlas: previous.image, taken: false, kept: 0);
    }
    // Skia keeps what an image was drawn from for as long as the image lives,
    // so a capture copied from the last would hold every one before it.
    final carry =
        LiquidGlassDebug.carryBandsOverride ??
        ui.ImageFilter.isShaderFilterSupported;
    final recorder = ui.PictureRecorder();
    assert(() {
      LiquidGlassDebug.atlasRecorders++;
      return true;
    }());
    final canvas = Canvas(recorder);
    var kept = 0;
    for (final (index, band) in bands.indexed) {
      final old = carry
          ? last.where((old) => listEquals(old.drawn, band.drawn)).firstOrNull
          : null;
      if (old != null) {
        canvas.drawImageRect(
          previous!.image,
          old.rect,
          band.rect,
          Paint()
            ..filterQuality = FilterQuality.none
            ..blendMode = BlendMode.src,
        );
        kept++;
      } else {
        canvas
          ..save()
          ..clipRect(band.rect);
        final entries = bandMembers[index];
        if (band.sigma == 0 &&
            entries.every((entry) => entry.wallpaper != null)) {
          // The source pixels have their final filter already. Paint straight
          // into the atlas while keeping the same band clip and integer origin.
          canvas
            ..save()
            ..translate(band.rect.left, band.rect.top);
          _drawBand(canvas, entries, band.rect);
          canvas.restore();
        } else {
          final picture = _recordBand(entries, band.rect);
          final sigma = band.sigma;
          if (sigma > 0) {
            canvas.saveLayer(
              band.rect,
              Paint()
                ..imageFilter = ui.ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                  tileMode: TileMode.clamp,
                ),
            );
          }
          // Impeller filters under the transform current when the layer restores.
          canvas
            ..save()
            ..translate(band.rect.left, band.rect.top)
            ..drawPicture(picture)
            ..restore();
          if (sigma > 0) canvas.restore();
          picture.dispose();
        }
        canvas.restore();
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.width.toInt(), size.height.toInt());
    picture.dispose();
    if (previous == null) {
      _atlases.add((image: image, bands: bands, wallpaper: wallLayout));
    } else {
      previous.image.dispose();
      _atlases[level] = (image: image, bands: bands, wallpaper: wallLayout);
    }
    return (atlas: image, taken: true, kept: kept);
  }

  // The layout is keyed only by what is recorded into this atlas. Tint,
  // highlights and foreground are applied separately when each pane draws.
  bool _reuseWallpaperAtlas(
    _WallpaperAtlas? previous,
    _Wallpaper wallpaper,
    List<_Behind> members,
  ) {
    if (previous == null ||
        !identical(previous.image, wallpaper.image) ||
        previous.size != wallpaper.size ||
        !listEquals(previous.matrix, wallpaper.toHost.storage) ||
        previous.slots.length != members.length) {
      return false;
    }
    for (var index = 0; index < members.length; index++) {
      final member = members[index];
      final slot = previous.slots[index];
      if (member.wallpaper != wallpaper ||
          member.flatContent ||
          member.flatSnapshot != null ||
          member.slot != slot.rect ||
          member.texelsPerDp != slot.scale ||
          member.texels != slot.texels ||
          member.blurSigma != slot.sigma ||
          !identical(member.sourceBlur, slot.sourceBlur)) {
        return false;
      }
    }
    for (var index = 0; index < members.length; index++) {
      members[index].place = previous.slots[index].place;
    }
    return true;
  }

  _WallpaperAtlas? _rememberWallpaperAtlas(
    _Wallpaper wallpaper,
    List<_Behind> members,
  ) {
    if (members.any(
      (member) =>
          member.wallpaper != wallpaper ||
          member.flatContent ||
          member.flatSnapshot != null,
    )) {
      return null;
    }
    return (
      image: wallpaper.image,
      size: wallpaper.size,
      matrix: List<double>.of(wallpaper.toHost.storage),
      slots: [
        for (final member in members)
          (
            rect: member.slot,
            scale: member.texelsPerDp,
            texels: member.texels,
            sigma: member.blurSigma,
            sourceBlur: member.sourceBlur,
            place: member.place,
          ),
      ],
    );
  }

  void _bandEntryKey(List<Object?> drawn, _Behind entry, Rect rect) {
    drawn.addAll([
      entry.place.shift(-rect.topLeft),
      entry.slot,
      entry.texelsPerDp,
      entry.texels,
      ...entry.rootToHost.storage,
    ]);
    if (entry.wallpaper case final wallpaper?) {
      drawn.addAll([
        entry.sourceBlur ?? wallpaper.image,
        wallpaper.size,
        ...wallpaper.toHost.storage,
      ]);
      if (entry.flatSnapshot case final cached?) {
        drawn.addAll([cached.image, cached.bounds]);
      }
    }
  }

  ui.Picture _recordBand(List<_Behind> entries, Rect rect) {
    assert(() {
      _bandPicturesRecorded++;
      LiquidGlassDebug.atlasRecorders++;
      return true;
    }());
    final recorder = ui.PictureRecorder();
    _drawBand(Canvas(recorder), entries, rect);
    return recorder.endRecording();
  }

  void _drawBand(Canvas canvas, List<_Behind> entries, Rect rect) {
    for (final entry in entries) {
      final place = entry.place.shift(-rect.topLeft);
      canvas
        ..save()
        ..clipRect(place)
        ..translate(place.left, place.top)
        ..scale(entry.texelsPerDp)
        ..translate(-entry.slot.left, -entry.slot.top);
      if (entry.wallpaper case final wallpaper?) {
        assert(() {
          _wallpaperDrawsRecorded++;
          return true;
        }());
        final image = entry.sourceBlur ?? wallpaper.image;
        canvas
          ..save()
          ..transform(wallpaper.toHost.storage)
          ..drawImageRect(
            image,
            Rect.fromLTWH(
              0,
              0,
              image.width.toDouble(),
              image.height.toDouble(),
            ),
            Offset.zero & wallpaper.size,
            Paint()..filterQuality = FilterQuality.low,
          )
          ..restore();
        if (entry.flatSnapshot case final cached?) {
          canvas.drawImageRect(
            cached.image,
            Rect.fromLTWH(
              0,
              0,
              cached.image.width.toDouble(),
              cached.image.height.toDouble(),
            ),
            cached.bounds,
            Paint()..filterQuality = FilterQuality.low,
          );
        }
      } else {
        canvas.transform(entry.rootToHost.storage);
        final replay = _Replay(canvas, null, entry)..run();
        _replayedPanes += replay.panes;
      }
      canvas.restore();
    }
  }

  bool _needsContrast(_Behind entry) =>
      !entry.pane._simpleBlur &&
      entry.pane.program != null &&
      entry.style.contrast != 0;

  ui.Image? _bakeContrast(int level, ui.Image atlas, List<_Behind> members) {
    while (_contrasts.length <= level) {
      _contrasts.add(null);
    }
    final targets = members.where(_needsContrast).toList(growable: false);
    final existing = _contrasts[level];
    if (targets.isEmpty) {
      existing?.image.dispose();
      _contrasts[level] = null;
      return null;
    }
    final key = <Object?>[atlas];
    final samples = <List<double>>[];
    for (final entry in targets) {
      final sample = _sampling(entry);
      final haze = entry.haze;
      final uniforms = [
        ...sample,
        1.0,
        entry.heldFrost,
        ...haze == null ? _noHaze : _sampling(haze),
        haze == null ? 0.0 : entry.style.haze,
        0.0, 0.0, 0.0, 0.0, // The veil is composited when reading the result.
        -1.0, 0.5,
        -entry.pane.rect.width, entry.pane.rect.height,
        entry.style.bevel, entry.style.blur,
      ];
      key.addAll(uniforms);
      samples.add(uniforms);
    }
    if (existing != null && listEquals(existing.key, key)) {
      return existing.image;
    }
    assert(() {
      LiquidGlassDebug.contrastBakes++;
      return true;
    }());
    final fragment = targets.first.pane.program!.fragmentShader()
      ..setImageSampler(0, atlas, filterQuality: FilterQuality.low)
      ..setImageSampler(1, atlas, filterQuality: FilterQuality.none)
      ..setFloat(0, atlas.width.toDouble())
      ..setFloat(1, atlas.height.toDouble())
      ..setFloat(4, 1)
      ..setFloat(5, 1);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final (index, uniforms) in samples.indexed) {
      for (final (index, value) in uniforms.indexed) {
        fragment.setFloat(index + 6, value);
      }
      canvas.drawRect(
        Rect.fromLTWH(index.toDouble(), 0, 1, 1),
        Paint()
          ..shader = fragment
          ..blendMode = BlendMode.src,
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(targets.length, 1);
    picture.dispose();
    fragment.dispose();
    existing?.image.dispose();
    _contrasts[level] = (image: image, key: key);
    return image;
  }

  void _publish(
    _Behind entry,
    ui.Image atlas, {
    ui.Image? contrast,
    required double contrastX,
  }) {
    final pane = entry.pane;
    final storage = entry.toHost.storage;
    final haze = entry.haze;
    final blendMode = entry.wallpaper != null || identical(entry.root, this)
        ? BlendMode.srcOver
        : BlendMode.src;
    pane._captureFrom(
      _pass,
      atlas,
      [
        ..._sampling(entry),
        1 / (devicePixelRatio * math.max(storage[0].abs(), storage[5].abs())),
        entry.heldFrost,
        ...haze == null ? _noHaze : _sampling(haze),
        if (haze == null) 0 else entry.style.haze,
      ],
      blendMode,
      entry.style,
      veil: entry.veil,
      contrast: contrast,
      contrastX: contrastX,
      visible: entry.visible?.transform(_entryInverse(entry)!.storage),
      coverageKey: entry.coverageKey,
      feathers: entry.feathers,
      covered: entry.covered?.transform(_entryInverse(entry)!.storage),
      plain: entry.plain?.transform(_entryInverse(entry)!.storage),
      prepareFreeze: entry.freezeAfterCapture,
    );
    if (entry.freezeAfterCapture && pane._freezeCaptured()) {
      if (entry.coveredVisible!.getBounds().isEmpty) {
        if (entry.plain == null) {
          pane._captureFrozen(_pass);
        } else {
          final inverse = _entryInverse(entry)!.storage;
          pane._captureCovered(
            _pass,
            entry.style,
            entry.covered?.transform(inverse),
            entry.plain?.transform(inverse),
            entry.coverageKey,
            entry.feathers,
          );
        }
      }
    }
  }

  List<double> _sampling(_Behind slot) {
    final pane = slot.pane;
    final storage = slot.toHost.storage;
    final place = slot.place;
    final scale = slot.texelsPerDp;
    final texelsPerPaneX = storage[0] * scale;
    final texelsPerPaneY = storage[5] * scale;
    final originX =
        place.left +
        (storage[0] * pane.rect.left + storage[12] - slot.slot.left) * scale;
    final originY =
        place.top +
        (storage[5] * pane.rect.top + storage[13] - slot.slot.top) * scale;
    return [
      -originX / texelsPerPaneX,
      -originY / texelsPerPaneY,
      1 / texelsPerPaneX,
      1 / texelsPerPaneY,
      place.left + 0.5,
      place.top + 0.5,
      place.right - 0.5,
      place.bottom - 0.5,
    ];
  }
}

typedef _GlassAtlas = ({
  ui.Image image,
  List<_Band> bands,
  _WallpaperAtlas? wallpaper,
});
typedef _WallpaperAtlas = ({
  ui.Image image,
  Size size,
  List<double> matrix,
  List<_WallpaperAtlasSlot> slots,
});
typedef _WallpaperAtlasSlot = ({
  Rect rect,
  double scale,
  Size texels,
  double sigma,
  ui.Image? sourceBlur,
  Rect place,
});

typedef _Placement = ({
  Rect slot,
  Size texels,
  double texelsPerDp,
  double heldFrost,
  double blurSigma,
});

typedef _Band = ({Rect rect, double sigma, List<Object?> drawn});
typedef _FlatSnapshot = ({ui.Image image, Rect bounds, List<Object?> key});

typedef _Wallpaper = ({
  ui.Image image,
  Size size,
  Matrix4 toHost,
  bool staticSource,
});

bool _encloses(Rect outer, Rect inner) =>
    outer.left <= inner.left &&
    outer.top <= inner.top &&
    outer.right >= inner.right &&
    outer.bottom >= inner.bottom;

class _Behind {
  _Behind(
    this.pane,
    this.style,
    this.toHost,
    this.root,
    this.rootToHost,
    this.ancestors,
  ) : hazed = false;

  _Behind.hazeOf(_Behind owner)
    : pane = owner.pane,
      style = owner.style,
      toHost = owner.toHost,
      root = owner.root,
      rootToHost = owner.rootToHost,
      ancestors = owner.ancestors,
      hazed = true,
      visible = owner.visible,
      wallpaper = owner.wallpaper,
      flatBoundary = owner.flatBoundary,
      flatSnapshot = owner.flatSnapshot;

  final _LiquidGlassLayer pane;
  final LiquidGlassStyle style;
  final Matrix4 toHost;
  Matrix4? inverse;
  bool inverseReady = false;

  /// The host, or below it the nearest layer that draws offscreen: a backdrop
  /// filter there would read only that layer's texture.
  ContainerLayer root;
  Matrix4 rootToHost;
  final Set<ContainerLayer> ancestors;

  /// Captures the backdrop again for the pane's [LiquidGlassStyle.haze].
  final bool hazed;

  late final Rect device = MatrixUtils.transformRect(toHost, pane.rect);
  Path? visible;
  _Wallpaper? wallpaper;
  ui.Image? sourceBlur;
  _LiquidGlassOcclusionLayer? flatBoundary;
  bool get flatContent => flatBoundary != null;
  _FlatSnapshot? flatSnapshot;
  bool flatUI = false;
  Rect? flatCaptureBounds;
  bool freezeAfterCapture = false;
  Path? coveredVisible;
  Path? covered;
  Path? plain;
  bool needsFreeze = false;
  final feathers = <_GlassFeather>[];
  Rect get visibleBounds => visible?.getBounds() ?? device;
  final coverageKey = <Object?>[];

  /// Where a pane painted before this one would show in what it reads.
  Rect reach = Rect.zero;
  Rect slot = Rect.zero;
  double texelsPerDp = 1;
  double heldFrost = 0;
  Color veil = Colors.transparent;
  double blurSigma = 0;
  Size texels = Size.zero;
  Rect place = Rect.zero;
  int level = 0;
  ui.Image? atlas;
  _Behind? haze;
}

/// The transform a layer gives its children, from what it holds now:
/// [Layer.applyTransform] may answer from the frame before.
Matrix4? _geometry(ContainerLayer layer) {
  Matrix4 applied(Layer child) {
    final matrix = Matrix4.identity();
    layer.applyTransform(child, matrix);
    return matrix;
  }

  return switch (layer) {
    TransformLayer(:final transform?, :final offset) =>
      offset == Offset.zero
          ? transform
          : (Matrix4.translationValues(offset.dx, offset.dy, 0)
              ..multiply(transform)),
    OffsetLayer(:final offset) || LeaderLayer(:final offset) =>
      offset == Offset.zero
          ? null
          : Matrix4.translationValues(offset.dx, offset.dy, 0),
    FollowerLayer(:final firstChild?) => applied(firstChild),
    _ => null,
  };
}

Matrix4 _within(ContainerLayer layer, Matrix4 toHost) {
  final geometry = _geometry(layer);
  return geometry == null ? toHost : (toHost.clone()..multiply(geometry));
}

bool _drawsOffscreen(Layer layer) {
  return switch (layer) {
    _LiquidGlassFadeLayer() || ImageFilterLayer() => false,
    ClipRectLayer(:final clipBehavior) ||
    ClipRRectLayer(:final clipBehavior) ||
    ClipRSuperellipseLayer(:final clipBehavior) ||
    ClipPathLayer(
      :final clipBehavior,
    ) => clipBehavior == Clip.antiAliasWithSaveLayer,
    OpacityLayer(:final alpha) => alpha != null && alpha < 255,
    ColorFilterLayer() ||
    ShaderMaskLayer() ||
    BackdropFilterLayer() ||
    LiquidGlassInkLayer() => true,
    _ => false,
  };
}

/// Redraws onto a capture what a pane's root holds below the pane, as the
/// engine composites it, but for the root's own effect, which the engine
/// applies to the glass as well.
class _Replay {
  _Replay(this.canvas, this.drawn, this.entry) : _toHost = [entry.rootToHost];

  final Canvas? canvas;
  final List<Object?>? drawn;
  final _Behind entry;
  final List<Matrix4> _toHost;
  int panes = 0;

  // A layer's effects are applied only once something under it draws.
  final _entered = <(ContainerLayer, Matrix4?, bool)>[];
  final _saves = <int>[];

  Color? _veil;

  Color run() {
    _walk(entry.root, root: true);
    return _veil ?? Colors.transparent;
  }

  bool _walk(ContainerLayer layer, {required bool root}) {
    if (layer is _LiquidGlassDecorationLayer &&
        (entry.flatContent || !layer.enabled)) {
      return false;
    }
    if (entry.flatUI && layer is _ColorFieldLayer) return false;
    if (!root && !entry.ancestors.contains(layer) && !_mayShow(layer)) {
      return false;
    }
    final geometry = _geometry(layer);
    final outer = _toHost.last;
    _toHost.add(geometry == null ? outer : (outer.clone()..multiply(geometry)));
    _entered.add((layer, geometry, root));
    if (layer case LiquidGlassBackdropLayer(
      :final backdropPicture?,
    ) when _shows(Offset.zero & layer.size)) {
      if (entry.flatUI) {
        while (_saves.length < _entered.length) {
          _saves.add(_apply(_entered[_saves.length]));
        }
        canvas?.drawRect(
          Offset.zero & layer.size,
          Paint()..blendMode = BlendMode.clear,
        );
        drawn?.addAll([layer, layer.size]);
      } else {
        _draw(backdropPicture);
      }
    }
    var reached = false;
    for (Layer? child = layer.firstChild; child != null && !reached;) {
      switch (child) {
        case _
            when identical(
              child,
              entry.flatUI ? entry.flatBoundary : entry.pane,
            ):
          reached = true;
        case final _LiquidGlassLayer pane
            when pane._capturedPass == _LiquidGlassHostLayer._pass:
          if (pane._captured case final picture?
              when !entry.flatContent && _shows(pane.rect)) {
            panes++;
            _draw(picture);
          }
        case final PictureLayer recorded:
          if (recorded.picture case final picture?
              when _shows(recorded.canvasBounds.inflate(_overflow))) {
            _draw(picture);
          }
        case final _LiquidGlassVeilLayer veil when _liesEvenly(veil):
          final under = _veil;
          _veil = under == null
              ? veil.color
              : Color.alphaBlend(veil.color, under);
        case final ContainerLayer container:
          reached = _walk(container, root: false);
      }
      child = child.nextSibling;
    }
    _leave();
    _toHost.removeLast();
    return reached;
  }

  bool _mayShow(ContainerLayer layer) {
    if (layer is OpacityLayer && layer.alpha == 0) {
      return false;
    }
    final clip = layer.describeClipBounds();
    return clip == null || _shows(clip);
  }

  bool _shows(Rect bounds) => MatrixUtils.transformRect(
    _toHost.last,
    bounds,
  ).overlaps(entry.flatCaptureBounds ?? entry.slot);

  bool _liesEvenly(_LiquidGlassVeilLayer veil) {
    if (entry.flatContent || entry.flatUI) return false;
    final toHost = _toHost.last;
    final storage = toHost.storage;
    if (storage[1] != 0 ||
        storage[4] != 0 ||
        storage[3] != 0 ||
        storage[7] != 0 ||
        !_encloses(MatrixUtils.transformRect(toHost, veil.rect), entry.slot)) {
      return false;
    }
    for (final (index, (layer, _, root)) in _entered.indexed) {
      final clip = layer.describeClipBounds();
      if (!root &&
              (_drawsOffscreen(layer) ||
                  layer is ImageFilterLayer ||
                  layer is OpacityLayer && layer.alpha != 255) ||
          clip != null &&
              !_encloses(
                MatrixUtils.transformRect(_toHost[index + 1], clip),
                entry.slot,
              )) {
        return false;
      }
    }
    return true;
  }

  void _draw(ui.Picture picture) {
    if (_veil case final veil?) {
      canvas?.drawPaint(Paint()..color = veil);
      drawn?.add(veil);
      _veil = null;
    }
    while (_saves.length < _entered.length) {
      _saves.add(_apply(_entered[_saves.length]));
    }
    if (canvas case final target?) {
      final matrix = _toHost.last.storage;
      final scale = entry.texelsPerDp;
      final translation =
          entry.flatContent ||
              matrix[1] != 0 ||
              matrix[3] != 0 ||
              matrix[4] != 0 ||
              matrix[7] != 0
          ? Offset.zero
          : Offset(
              _texelShift(matrix[12], matrix[0], scale),
              _texelShift(matrix[13], matrix[5], scale),
            );
      target
        ..save()
        ..translate(translation.dx, translation.dy)
        ..drawPicture(picture)
        ..restore();
    }
    drawn?.add(picture);
  }

  double _texelShift(double translation, double stretch, double scale) {
    final texels = translation * scale;
    return stretch == 0
        ? 0
        : (texels.roundToDouble() - texels) / (scale * stretch);
  }

  int _apply((ContainerLayer, Matrix4?, bool) entered) {
    final (layer, geometry, root) = entered;
    var saves = 0;
    if (geometry != null) {
      canvas
        ?..save()
        ..transform(geometry.storage);
      drawn?.addAll(geometry.storage);
      saves++;
    }
    final effect = root
        ? null
        : switch (layer) {
            OpacityLayer(:final alpha?) when alpha < 255 => (
              Paint()..color = Color.fromARGB(alpha, 0, 0, 0),
              alpha,
            ),
            ColorFilterLayer(:final colorFilter?) => (
              Paint()..colorFilter = colorFilter,
              colorFilter,
            ),
            LiquidGlassInkLayer(:final inkShader?) => (
              Paint(),
              (
                inkShader,
                layer._filteredField,
                layer._uniforms,
                layer.maskRect,
              ),
            ),
            ImageFilterLayer(:final imageFilter?)
                when !entry.ancestors.contains(layer) =>
              (Paint()..imageFilter = imageFilter, imageFilter),
            BackdropFilterLayer() => (Paint(), BlendMode.srcOver),
            ShaderMaskLayer(:final shader) => (Paint(), shader),
            _ => null,
          };
    if (effect case (final paint, final key)?) {
      canvas?.saveLayer(null, paint);
      drawn
        ?..add(layer.runtimeType)
        ..add(key);
      saves++;
      if (layer case LiquidGlassInkLayer(:final coveragePicture?)) {
        canvas?.drawPicture(coveragePicture);
        drawn?.add(coveragePicture);
      }
    }
    if (_clip(layer)) {
      saves++;
      final isolated = switch (layer) {
        ClipRectLayer(:final clipBehavior) ||
        ClipRRectLayer(:final clipBehavior) ||
        ClipRSuperellipseLayer(:final clipBehavior) ||
        ClipPathLayer(
          :final clipBehavior,
        ) => clipBehavior == Clip.antiAliasWithSaveLayer,
        _ => false,
      };
      if (!root && isolated) {
        canvas?.saveLayer(null, Paint());
        drawn?.add(Clip.antiAliasWithSaveLayer);
        saves++;
      }
    }
    return saves;
  }

  bool _clip(ContainerLayer layer) {
    final Object clip;
    switch (layer) {
      case ClipRectLayer(:final clipRect?, :final clipBehavior)
          when clipBehavior != Clip.none:
        canvas
          ?..save()
          ..clipRect(clipRect, doAntiAlias: clipBehavior != Clip.hardEdge);
        clip = clipRect;
      case ClipRSuperellipseLayer(
            :final clipRSuperellipse?,
            :final clipBehavior,
          )
          when clipBehavior != Clip.none:
        canvas
          ?..save()
          ..clipRSuperellipse(
            clipRSuperellipse,
            doAntiAlias: clipBehavior != Clip.hardEdge,
          );
        clip = clipRSuperellipse;
      case ClipPathLayer(:final clipPath?, :final clipBehavior)
          when clipBehavior != Clip.none:
        canvas
          ?..save()
          ..clipPath(clipPath, doAntiAlias: clipBehavior != Clip.hardEdge);
        clip = clipPath;
      default:
        // Lib clips to no rounded rect, so one a package draws clips by its
        // bounds here.
        final bounds = layer.describeClipBounds();
        if (bounds == null) {
          return false;
        }
        canvas
          ?..save()
          ..clipRect(bounds);
        clip = bounds;
    }
    drawn?.add(clip);
    return true;
  }

  void _leave() {
    final (layer, _, root) = _entered.removeLast();
    if (_saves.length <= _entered.length) {
      return;
    }
    final saves = _saves.removeLast();
    if (layer case LiquidGlassInkLayer(:final inkShader?) when !root) {
      canvas?.drawRect(
        layer.maskRect,
        Paint()
          ..shader = inkShader
          ..blendMode = BlendMode.srcATop,
      );
      drawn?.add(layer.maskRect);
    }
    if (layer case ShaderMaskLayer(
      :final shader?,
      :final maskRect?,
      :final blendMode?,
    ) when !root) {
      canvas
        ?..translate(maskRect.left, maskRect.top)
        ..drawRect(
          Offset.zero & maskRect.size,
          Paint()
            ..shader = shader
            ..blendMode = blendMode,
        );
      drawn
        ?..add(maskRect)
        ..add(blendMode);
    }
    for (var index = 0; index < saves; index++) {
      canvas?.restore();
    }
    drawn?.add(saves);
  }
}
