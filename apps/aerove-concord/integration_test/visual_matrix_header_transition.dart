part of 'visual_matrix_test.dart';

const _frameStampKey = ValueKey('header-transition-frame-stamp');

void _registerHeaderTransitionCaptures(
  IntegrationTestWidgetsFlutterBinding binding,
  Map<String, Object?> evidence,
) {
  for (final material in [LiquidGlassMode.standard, LiquidGlassMode.ultra]) {
    testWidgets('${material.name} header blur through Dock fade', (
      tester,
    ) async {
      final testBinding = tester.binding;
      if (testBinding case final LiveTestWidgetsFlutterBinding live) {
        final previousPolicy = live.framePolicy;
        live.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
        addTearDown(() => live.framePolicy = previousPolicy);
      }

      const markerName = 'HEADER ROW 3';
      final groups = [
        for (var i = 1; i <= 20; i++)
          _sampleGroups.single.copyWith(
            name: i == 3 ? markerName : 'Demo policy group $i',
          ),
      ];
      final stamp = ValueNotifier<Color?>(null);
      addTearDown(stamp.dispose);
      final container = await _mountFixture(
        tester,
        defaultThemeProps.copyWith(
          liquidGlass: material,
          themeMode: ThemeMode.light,
          auroraEnabled: true,
          auroraRotationDay: auroraRotationDayOf(DateTime.now()),
        ),
        demoProfiles: true,
        scrollableProxies: true,
        enableAnimations: true,
        proxyGroups: groups,
        wrapFixture: (body) => Stack(
          alignment: Alignment.topLeft,
          fit: StackFit.expand,
          children: [
            body,
            Positioned(
              top: 38,
              right: 4,
              child: IgnorePointer(
                child: ValueListenableBuilder<Color?>(
                  valueListenable: stamp,
                  builder: (_, color, _) => color == null
                      ? const SizedBox.shrink()
                      : SizedBox.square(
                          key: _frameStampKey,
                          dimension: 8,
                          child: ColoredBox(color: color),
                        ),
                ),
              ),
            ),
          ],
        ),
      );
      await binding.convertFlutterSurfaceToImage();
      await _drawFrames(tester);
      expect(
        container.read(appSettingProvider).tabAnimation,
        TabAnimation.fade,
      );

      final destinations = container
          .read(currentNavigationItemsStateProvider)
          .value;
      final dashboardIndex = destinations.indexWhere(
        (item) => item.label == PageLabel.dashboard,
      );
      final proxiesIndex = destinations.indexWhere(
        (item) => item.label == PageLabel.proxies,
      );
      expect(dashboardIndex, greaterThanOrEqualTo(0));
      expect(proxiesIndex, greaterThanOrEqualTo(0));
      expect((dashboardIndex - proxiesIndex).abs(), 1);
      final controller = tester
          .widget<PageView>(find.byType(PageView).first)
          .controller!;
      await _tapHeaderTestDock(tester, proxiesIndex);
      await _settleHeaderTestTab(tester);
      expect(controller.page, closeTo(proxiesIndex, 0.001));

      final proxies = find.byType(ProxiesView).hitTestable();
      final marker = find.descendant(
        of: proxies,
        matching: find.text(markerName),
      );
      expect(marker, findsOneWidget);
      final toolbar = find.descendant(
        of: proxies,
        matching: find.byType(NavigationToolbar),
      );
      final header = find.descendant(
        of: proxies,
        matching: find.byType(HeaderBlur),
      );
      final scrollable = find
          .descendant(of: proxies, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      final markerCenter = tester.getRect(toolbar).bottom - 12;
      final headerBounds = tester.getRect(header);
      final coveredOffset =
          position.pixels + tester.getCenter(marker).dy - markerCenter;
      expect(coveredOffset, greaterThan(0));
      expect(coveredOffset, lessThan(position.maxScrollExtent));
      final beforeGesture = position.pixels;
      await tester.timedDrag(
        scrollable,
        Offset(0, -coveredOffset),
        const Duration(milliseconds: 350),
      );
      expect(position.pixels, greaterThan(beforeGesture));
      position.jumpTo(coveredOffset);
      await _settleHeaderTestScroll(tester, position);
      final region = tester.getRect(marker).inflate(1);
      expect(headerBounds.intersect(region), region);

      final ratio = tester.view.devicePixelRatio;
      final shift =
          ((headerBounds.bottom - region.top + 8) * ratio).ceil() / ratio;
      expect(coveredOffset - shift, greaterThan(position.minScrollExtent));
      position.jumpTo(coveredOffset - shift);
      await _settleHeaderTestScroll(tester, position);
      final uncoveredRegion = region.shift(Offset(0, shift));
      expect(uncoveredRegion.overlaps(headerBounds), isFalse);
      expect(
        tester.getRect(marker).center.dy,
        closeTo(uncoveredRegion.center.dy, 0.1),
      );

      final prefix = 'header-${material.name}';
      Future<_VisualPixels> capture(String stage) =>
          _readVisualPixels(binding, '$prefix-$stage', tester);
      final referenceFrames = <String, Object?>{};
      Future<_VisualPixels> captureSettled(
        String stage, {
        Finder? visiblePage,
      }) async {
        final color = Color.fromARGB(
          255,
          240,
          (referenceFrames.length + 1) * 32,
          0x73,
        );
        stamp.value = color;
        final page = visiblePage ?? proxies;
        expect(page, findsOneWidget);
        final viewport = tester.renderObject(find.byType(PageView).first);
        void repaintScene(RenderObject object) {
          object.markNeedsPaint();
          object.visitChildren(repaintScene);
        }

        // Submit the settled page itself, including its retained body layers.
        for (var frame = 0; frame < 4; frame++) {
          repaintScene(viewport);
          await tester.pump(const Duration(milliseconds: 40));
        }
        final point = tester.getCenter(find.byKey(_frameStampKey));
        final receipt = testBinding is LiveTestWidgetsFlutterBinding
            ? _HeaderFrameReceipt(testBinding)
            : null;
        final int? rasterFinished;
        try {
          final requested = DateTime.now().microsecondsSinceEpoch;
          repaintScene(viewport);
          await tester.pump(const Duration(milliseconds: 16));
          final submitted = DateTime.now().microsecondsSinceEpoch;
          rasterFinished = await receipt?.waitFor(requested, submitted);
        } finally {
          receipt?.dispose();
        }
        final frame = await capture(stage);
        referenceFrames[stage] = {
          'stampCenterDp': [point.dx, point.dy],
          'stampRgba': _headerFrameStamp(frame, point, color),
          'rasterFinishWallTimeUs': ?rasterFinished,
        };
        return frame;
      }

      final template = _HeaderGlyphTemplate(
        await captureSettled('uncovered'),
        uncoveredRegion,
      );
      position.jumpTo(coveredOffset);
      await _settleHeaderTestScroll(tester, position);
      expect(tester.getRect(marker).center.dy, closeTo(region.center.dy, 0.1));
      final masked = template.visibility(
        await captureSettled('masked'),
        region,
      );
      final filter = tester.renderObject<RenderBackdropFilter>(
        find.descendant(of: header, matching: find.byType(BackdropFilter)),
      );
      final actualBlur = filter.filterConfig;
      const noBlur = ImageFilterConfig.blur(sigmaX: 0, sigmaY: 0);
      late final double unfiltered;
      try {
        filter.filterConfig = noBlur;
        unfiltered = template.visibility(
          await captureSettled('unfiltered'),
          region,
        );
        expect(filter.filterConfig, same(noBlur));
      } finally {
        filter.filterConfig = actualBlur;
        await tester.pump();
      }
      expect(filter.filterConfig, same(actualBlur));

      double proxyExposure() =>
          (controller.page! - dashboardIndex) / (proxiesIndex - dashboardIndex);
      Future<_HeaderFadeSample> throughFade({required bool entering}) async {
        final priorDilation = timeDilation;
        final receipt = testBinding is LiveTestWidgetsFlutterBinding
            ? _HeaderFrameReceipt(testBinding)
            : null;
        // The software renderer can spend hundreds of milliseconds on a frame.
        timeDilation = 16;
        try {
          await _tapHeaderTestDock(
            tester,
            entering ? proxiesIndex : dashboardIndex,
          );
          for (var i = 0; i < 65; i++) {
            final color = Color.fromARGB(
              255,
              (i + 1) * 3,
              entering ? 0xb4 : 0x34,
              0xd8,
            );
            final requested = DateTime.now().microsecondsSinceEpoch;
            stamp.value = color;
            await tester.pump(const Duration(milliseconds: 64));
            final submitted = DateTime.now().microsecondsSinceEpoch;
            final exposure = proxyExposure();
            if (exposure < (entering ? 0.90 : 0.84) || exposure > 0.992) {
              continue;
            }
            final rasterFinished = await receipt?.waitFor(requested, submitted);
            final frame = await capture(entering ? 'entering' : 'exiting');
            expect(
              proxyExposure(),
              exposure,
              reason: 'The PNG must match the measured transition phase',
            );
            final point = tester.getCenter(find.byKey(_frameStampKey));
            return _HeaderFadeSample(
              exposure: exposure,
              visibility: template.visibility(frame, region),
              stampCenter: point,
              stampRgba: _headerFrameStamp(frame, point, color),
              rasterFinished: rasterFinished,
              body: _headerBodySamples(frame),
            );
          }
          throw StateError(
            'No readable ${entering ? 'incoming' : 'outgoing'} transition phase',
          );
        } finally {
          timeDilation = priorDilation;
          receipt?.dispose();
          stamp.value = null;
        }
      }

      final exiting = await throughFade(entering: false);
      await _settleHeaderTestTab(tester);
      expect(container.read(shownPageLabelProvider), PageLabel.dashboard);
      expect(controller.page, closeTo(dashboardIndex, 0.001));
      final dashboardFrame = await captureSettled(
        'dashboard',
        visiblePage: find.byType(DashboardView).hitTestable(),
      );
      final dashboard = template.visibility(dashboardFrame, region);

      final entering = await throughFade(entering: true);
      await _settleHeaderTestTab(tester);
      expect(container.read(shownPageLabelProvider), PageLabel.proxies);
      expect(controller.page, closeTo(proxiesIndex, 0.001));
      expect(position.pixels, closeTo(coveredOffset, 0.1));
      expect(tester.getRect(marker).center.dy, closeTo(region.center.dy, 0.1));
      final returnedFrame = await captureSettled('returned');
      final returned = template.visibility(returnedFrame, region);
      expect(container.read(coreStatusProvider), CoreStatus.disconnected);
      final dashboardChanges = _changedHeaderBodySamples(
        exiting.body,
        dashboardFrame,
        minimumDifference: 36,
      );
      final returnedChanges = _changedHeaderBodySamples(
        entering.body,
        returnedFrame,
      );

      evidence[material.name] = {
        'capture': 'Android integration_test FlutterSurface',
        'regionDp': _bounds(region),
        'uncoveredRegionDp': _bounds(uncoveredRegion),
        'coveredScrollDp': coveredOffset,
        'devicePixelRatio': ratio,
        'uncoveredVisibility': 1,
        'uncoveredEdgeEnergy': template.energy,
        'uncoveredStrongEdges': template.strongEdges,
        'unfilteredVisibility': unfiltered,
        'maskedVisibility': masked,
        'dashboardVisibility': dashboard,
        'returnedVisibility': returned,
        'outgoing': exiting.toJson(),
        'incoming': entering.toJson(),
        'referenceFrames': referenceFrames,
        'dashboardBodySamplesChanged': dashboardChanges,
        'returnedBodySamplesChanged': returnedChanges,
      };
      expect(
        dashboardChanges,
        greaterThanOrEqualTo(10),
        reason: 'The dashboard must replace the outgoing proxy body',
      );
      expect(
        returnedChanges,
        greaterThan(0),
        reason: 'The returned proxy body must finish its fade',
      );
      expect(
        unfiltered,
        greaterThan(0.5),
        reason: 'The same glyph must be readable behind the filter',
      );
      expect(
        masked.abs(),
        lessThan(0.25),
        reason: 'Settled mask must suppress the row glyph',
      );
      expect(
        dashboard.abs(),
        lessThan(0.25),
        reason: 'The other page must not contain the glyph',
      );
      expect(
        returned.abs(),
        lessThan(0.25),
        reason: 'The returning mask must suppress the row glyph',
      );
      expect(
        exiting.visibility.abs(),
        lessThan(0.25),
        reason: 'Row glyph sharpened during exit',
      );
      expect(
        entering.visibility.abs(),
        lessThan(0.25),
        reason: 'Row glyph sharpened before arrival',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}

Future<void> _tapHeaderTestDock(WidgetTester tester, int index) async {
  final dock = find.byType(NavigationDock);
  final label = tester.widget<NavigationDock>(dock).destinations[index].label;
  final tab = _dockTab(dock, label).hitTestable();
  expect(tab, findsOneWidget);
  await tester.tap(tab);
}

Future<void> _settleHeaderTestTab(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(fadeTabDuration + const Duration(milliseconds: 40));
  await tester.pump();
  expect(tester.takeException(), isNull);
}

Future<void> _settleHeaderTestScroll(
  WidgetTester tester,
  ScrollPosition position,
) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
  expect(position.isScrollingNotifier.value, isFalse);
  expect(tester.takeException(), isNull);
}

class _HeaderFadeSample {
  const _HeaderFadeSample({
    required this.exposure,
    required this.visibility,
    required this.stampCenter,
    required this.stampRgba,
    required this.rasterFinished,
    required this.body,
  });

  final double exposure;
  final double visibility;
  final Offset stampCenter;
  final int stampRgba;
  final int? rasterFinished;
  final List<int> body;

  Map<String, Object?> toJson() => {
    'proxyExposure': exposure,
    'visibility': visibility,
    'stampCenterDp': [stampCenter.dx, stampCenter.dy],
    'stampRgba': stampRgba,
    'rasterFinishWallTimeUs': ?rasterFinished,
  };
}

List<int> _headerBodySamples(_VisualPixels pixels) {
  final step = (10 * pixels.pixelRatio).round();
  return [
    for (var y = pixels.height ~/ 5; y < pixels.height * 3 ~/ 4; y += step)
      for (var x = step * 2; x < pixels.width - step * 2; x += step)
        _headerBrightness(pixels, x, y),
  ];
}

int _changedHeaderBodySamples(
  List<int> preceding,
  _VisualPixels still, {
  int minimumDifference = 1,
}) {
  final samples = _headerBodySamples(still);
  expect(samples, hasLength(preceding.length));
  var changed = 0;
  for (var i = 0; i < samples.length; i++) {
    if ((samples[i] - preceding[i]).abs() >= minimumDifference) changed++;
  }
  return changed;
}

int _headerBrightness(_VisualPixels pixels, int x, int y) {
  final offset = (y * pixels.width + x) * 4;
  return pixels.rgba.getUint8(offset) +
      pixels.rgba.getUint8(offset + 1) +
      pixels.rgba.getUint8(offset + 2);
}

int _headerFrameStamp(_VisualPixels pixels, Offset point, Color expected) {
  final x = (point.dx * pixels.pixelRatio).floor();
  final y = (point.dy * pixels.pixelRatio).floor();
  final rgba = pixels.rgba.getUint32((y * pixels.width + x) * 4);
  expect(
    rgba,
    ((expected.toARGB32() & 0xffffff) << 8) | 0xff,
    reason: 'The screenshot must contain the stamp for the measured frame',
  );
  return rgba;
}

class _HeaderFrameReceipt {
  _HeaderFrameReceipt(this.binding) {
    binding.addTimingsCallback(_record);
  }

  final WidgetsBinding binding;
  final _timings = <ui.FrameTiming>[];
  final _finished = Completer<int?>();
  var _requested = 0;
  var _submitted = 0;

  Future<int?> waitFor(int requested, int submitted) {
    _requested = requested;
    _submitted = submitted;
    _check();
    return _finished.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
  }

  void _record(List<ui.FrameTiming> timings) {
    _timings.addAll(timings);
    _check();
  }

  void _check() {
    if (_submitted == 0 || _finished.isCompleted) return;
    for (final timing in _timings) {
      final wall = timing.timestampInMicroseconds(
        ui.FramePhase.rasterFinishWallTime,
      );
      final raster = timing.timestampInMicroseconds(ui.FramePhase.rasterFinish);
      final build = timing.timestampInMicroseconds(ui.FramePhase.buildStart);
      final buildWallTime = wall - (raster - build);
      if (buildWallTime >= _requested && buildWallTime <= _submitted) {
        _finished.complete(wall);
        return;
      }
    }
  }

  void dispose() => binding.removeTimingsCallback(_record);
}

class _HeaderGlyphTemplate {
  _HeaderGlyphTemplate(_VisualPixels pixels, Rect bounds)
    : _edges = _horizontalEdges(pixels, bounds) {
    expect(
      energy,
      greaterThan(0),
      reason: 'Uncovered glyph needs recognizable edges',
    );
    expect(
      strongEdges,
      greaterThanOrEqualTo(64),
      reason: 'Uncovered glyph needs sustained detail from the letter strokes',
    );
  }

  final List<int> _edges;
  late final int energy = _edges.fold(0, (sum, value) => sum + value * value);
  late final int strongEdges = _edges
      .where((value) => value.abs() >= 72)
      .length;

  // Projection onto the same glyph's uncovered edges rejects smooth color shifts.
  double visibility(_VisualPixels pixels, Rect bounds) {
    final edges = _horizontalEdges(pixels, bounds);
    expect(edges.length, _edges.length);
    var projection = 0;
    for (var i = 0; i < edges.length; i++) {
      projection += edges[i] * _edges[i];
    }
    return projection / energy;
  }

  static List<int> _horizontalEdges(_VisualPixels pixels, Rect bounds) {
    final ratio = pixels.pixelRatio;
    final left = (bounds.left * ratio).ceil();
    final top = (bounds.top * ratio).ceil();
    final right = (bounds.right * ratio).floor();
    final bottom = (bounds.bottom * ratio).floor();
    return [
      for (var y = top; y < bottom; y++)
        for (var x = left + 1; x < right - 1; x++)
          _headerBrightness(pixels, x + 1, y) -
              _headerBrightness(pixels, x - 1, y),
    ];
  }
}
