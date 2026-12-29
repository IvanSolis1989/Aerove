part of 'visual_matrix_test.dart';

const _enablePerformanceProbe = bool.fromEnvironment(
  'AEROVE_VISUAL_PERFORMANCE',
);
const _performanceDragTime = Duration(milliseconds: 550);
const _performanceDragDistance = 180.0;
const _performanceWait = Duration(seconds: 3);
const _lifecycleTimeout = Duration(seconds: 20);

void _registerPerformanceProbe(
  _VisualPerformanceBinding binding,
  Map<String, Object?> report,
) {
  testWidgets('isolated Android scroll, settled and background timings', (
    tester,
  ) async {
    expect(Platform.isAndroid, isTrue);
    final previousFramePolicy = binding.framePolicy;
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    binding.useFrameworkScheduling = true;
    addTearDown(() {
      binding.useFrameworkScheduling = false;
      binding.framePolicy = previousFramePolicy;
    });
    final android = _AndroidPerformanceLifecycle(binding);
    addTearDown(android.dispose);

    // The test binding clears lifecycle state between cases. A real Android
    // round trip restores live state before mounting the measurement fixture.
    await android.transition('SYNC_HOME', AppLifecycleState.paused);
    await android.transition('SYNC_RESUME', AppLifecycleState.resumed);
    android.checkpoint('SYNC_RESUMED');
    android.beginMeasurement();

    final container = await _mountFixture(
      tester,
      defaultThemeProps.copyWith(
        liquidGlass: LiquidGlassMode.ultra,
        themeMode: ThemeMode.dark,
        auroraEnabled: true,
        auroraRotationDay: auroraRotationDayOf(DateTime.now()),
      ),
      demoProfiles: true,
      scrollableProxies: true,
      enableAnimations: true,
    );
    android.onStateChange = (state) {
      container.read(appVisibleProvider.notifier).shown = switch (state) {
        AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };
    };
    addTearDown(() => android.onStateChange = null);

    final dock = tester.widget<NavigationDock>(find.byType(NavigationDock));
    final destinations = container
        .read(currentNavigationItemsStateProvider)
        .value;
    final proxiesIndex = destinations.indexWhere(
      (item) => item.label == PageLabel.proxies,
    );
    expect(proxiesIndex, greaterThanOrEqualTo(0));
    dock.onSelected(proxiesIndex);
    await _drawFrames(tester);
    expect(container.read(shownPageLabelProvider), PageLabel.proxies);
    expect(container.read(coreStatusProvider), CoreStatus.disconnected);
    final list = find
        .descendant(
          of: find.byType(ProxiesView),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    expect(position.maxScrollExtent, greaterThan(_performanceDragDistance));

    var travel = 0.0;
    var previousPosition = position.pixels;
    void trackScroll() {
      travel += (position.pixels - previousPosition).abs();
      previousPosition = position.pixels;
    }

    position.addListener(trackScroll);
    addTearDown(() => position.removeListener(trackScroll));
    await _dragRoundTrips(tester, list, 2);
    await _settleScroll(position);

    final timings = <ui.FrameTiming>[];
    void collect(List<ui.FrameTiming> frames) => timings.addAll(frames);
    binding.addTimingsCallback(collect);
    addTearDown(() => binding.removeTimingsCallback(collect));
    expect(binding.lifecycleState, AppLifecycleState.resumed);
    final scroll = await _sampleWindow(
      () => travel,
      () => _dragRoundTrips(tester, list, 3),
    );
    expect(scroll.travel, greaterThan(0));
    await _settleScroll(position);
    final settled = await _sampleWindow(
      () => travel,
      () => Future<void>.delayed(_performanceWait),
    );

    // The host sends HOME on this test's emulator and resumes the same Android activity.
    await android.transition('HOME', AppLifecycleState.paused);
    expect(container.read(appVisibleProvider), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(binding.lifecycleState, AppLifecycleState.paused);
    final background = await _sampleWindow(
      () => travel,
      () => Future<void>.delayed(_performanceWait),
    );
    expect(binding.lifecycleState, AppLifecycleState.paused);
    await android.transition('RESUME', AppLifecycleState.resumed);
    expect(container.read(appVisibleProvider), isTrue);
    expect(container.read(coreStatusProvider), CoreStatus.disconnected);
    android.checkpoint('RESUMED');

    // FrameTiming batches can arrive after their measurement windows ended.
    // Wait for delivery after the real lifecycle transition and sort by raster finish time.
    await _drawFrames(tester);
    final windows = {
      'scroll': _describeWindow(scroll, timings),
      'settled': _describeWindow(settled, timings),
      'androidPaused': _describeWindow(background, timings),
    };
    report.addAll({
      'environment':
          'Android API 33 x86_64 debug integration fixture, Mesa llvmpipe host, Impeller OpenGLES',
      'interpretation':
          'Representative debug emulator evidence. No physical-phone, FPS acceptance, CPU-load or battery claims.',
      'scenario':
          'Proxies list, clear glass, dark aurora, synthetic local nodes, core disconnected',
      'animationsEnabled': true,
      'warmup':
          'Two touch round trips, then wait for scroll activity to stop and allow two seconds to settle.',
      'measurement':
          'Three touch round trips, then three seconds after settling, then a three-second Android paused window after a 500ms transition drain. No forced pump or live-test frame loop during the windows. Framework and platform frame requests remain active.',
      'frameAssignment':
          'Android engine FrameTiming.rasterFinishWallTime within each half-open wall-clock interval; delayed batches included. Percentiles use nearest rank and are null without samples.',
      'dragDistanceDp': _performanceDragDistance,
      'dragDurationUs': _performanceDragTime.inMicroseconds,
      'androidPid': pid,
      'lifecycle': android.events,
      'phases': windows,
    });
    expect(
      windows['scroll']!['frameCount'],
      greaterThan(0),
      reason: 'The scroll must produce real Flutter engine timings',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

final class _VisualPerformanceBinding
    extends IntegrationTestWidgetsFlutterBinding {
  @override
  TestPlatformDispatcher get platformDispatcher => _dispatcher;

  late final _dispatcher = _PerformanceDispatcher(_skipLiveTestFrame);
  bool useFrameworkScheduling = false;
  bool _drawingFrame = false;
  bool _frameworkRequest = false;

  @override
  void handleDrawFrame() {
    _drawingFrame = true;
    try {
      super.handleDrawFrame();
    } finally {
      _drawingFrame = false;
    }
  }

  @override
  void scheduleFrame() => _withFrameworkRequest(super.scheduleFrame);

  @override
  void scheduleForcedFrame() =>
      _withFrameworkRequest(super.scheduleForcedFrame);

  void _withFrameworkRequest(VoidCallback request) {
    final wasFrameworkRequest = _frameworkRequest;
    _frameworkRequest = true;
    try {
      request();
    } finally {
      _frameworkRequest = wasFrameworkRequest;
    }
  }

  // LiveTestWidgetsFlutterBinding calls the dispatcher again after the frame
  // callbacks finish, bypassing SchedulerBinding.framesEnabled on Android.
  bool _skipLiveTestFrame() =>
      useFrameworkScheduling &&
      _drawingFrame &&
      !_frameworkRequest &&
      schedulerPhase == SchedulerPhase.idle;
}

final class _PerformanceDispatcher extends TestPlatformDispatcher {
  _PerformanceDispatcher(this._skipLiveTestFrame)
    : super(platformDispatcher: ui.PlatformDispatcher.instance);

  final bool Function() _skipLiveTestFrame;

  @override
  void scheduleFrame() {
    if (!_skipLiveTestFrame()) super.scheduleFrame();
  }
}

class _AndroidPerformanceLifecycle {
  _AndroidPerformanceLifecycle(this._binding) {
    _listener = AppLifecycleListener(
      binding: _binding,
      onStateChange: _observe,
    );
  }

  final IntegrationTestWidgetsFlutterBinding _binding;
  final events = <Map<String, Object?>>[];
  late final AppLifecycleListener _listener;
  ValueChanged<AppLifecycleState>? onStateChange;
  Completer<void>? _arrival;
  AppLifecycleState? _expected;
  var _cycle = 'synchronization';

  void beginMeasurement() => _cycle = 'measurement';

  void checkpoint(String step) {
    debugPrintSynchronously('AEROVE_VISUAL_PERF_$step $pid');
  }

  Future<void> transition(String step, AppLifecycleState expected) async {
    final arrival = _arrival = Completer<void>();
    _expected = expected;
    checkpoint(step);
    try {
      await arrival.future.timeout(_lifecycleTimeout);
      expect(_binding.lifecycleState, expected, reason: step);
    } finally {
      _arrival = null;
      _expected = null;
    }
  }

  void _observe(AppLifecycleState state) {
    events.add({
      'cycle': _cycle,
      'state': state.name,
      'unixMicros': _wallMicros(),
    });
    onStateChange?.call(state);
    final arrival = _arrival;
    if (state == _expected && arrival != null && !arrival.isCompleted) {
      arrival.complete();
    }
  }

  void dispose() => _listener.dispose();
}

Future<void> _dragRoundTrips(
  WidgetTester tester,
  Finder list,
  int count,
) async {
  for (var round = 0; round < count; round++) {
    await tester.timedDrag(
      list,
      const Offset(0, -_performanceDragDistance),
      _performanceDragTime,
    );
    await tester.timedDrag(
      list,
      const Offset(0, _performanceDragDistance),
      _performanceDragTime,
    );
  }
}

Future<void> _settleScroll(ScrollPosition position) async {
  final notice = Completer<void>();
  void completeWhenSettled() {
    if (!position.isScrollingNotifier.value && !notice.isCompleted) {
      notice.complete();
    }
  }

  position.isScrollingNotifier.addListener(completeWhenSettled);
  completeWhenSettled();
  try {
    await notice.future.timeout(const Duration(seconds: 10));
  } finally {
    position.isScrollingNotifier.removeListener(completeWhenSettled);
  }
  await Future<void>.delayed(const Duration(seconds: 2));
}

typedef _TimingWindow = ({
  int start,
  int end,
  int elapsed,
  double travel,
  Map<String, int> draws,
});

int _wallMicros() => DateTime.now().microsecondsSinceEpoch;

Future<_TimingWindow> _sampleWindow(
  double Function() travel,
  Future<void> Function() exercise,
) async {
  final before = _drawCounts();
  final walkedBefore = travel();
  final start = _wallMicros();
  final clock = Stopwatch()..start();
  await exercise();
  clock.stop();
  final end = _wallMicros();
  final after = _drawCounts();
  return (
    start: start,
    end: end,
    elapsed: clock.elapsedMicroseconds,
    travel: travel() - walkedBefore,
    draws: {
      'glassCaptures': after.captures - before.captures,
      'displacedDraws': after.displaced - before.displaced,
      'refractionFallbackDraws': after.fallback - before.fallback,
      'standardBlurDraws': after.blur - before.blur,
      'inkFilterDraws': after.ink - before.ink,
    },
  );
}

Map<String, Object?> _describeWindow(
  _TimingWindow window,
  List<ui.FrameTiming> timings,
) {
  final frames =
      [
        for (final frame in timings)
          if (frame.timestampInMicroseconds(ui.FramePhase.rasterFinishWallTime)
              case final stamp when stamp >= window.start && stamp < window.end)
            {
              'frameNumber': frame.frameNumber,
              'rasterFinishUnixUs': stamp,
              'buildUs': frame.buildDuration.inMicroseconds,
              'rasterUs': frame.rasterDuration.inMicroseconds,
            },
      ]..sort(
        (a, b) => a['rasterFinishUnixUs']!.compareTo(b['rasterFinishUnixUs']!),
      );
  Map<String, int?> percentiles(String key) {
    final ordered = [for (final frame in frames) frame[key]!]..sort();
    return {
      for (final pct in [50, 90, 99])
        'p$pct': ordered.isEmpty
            ? null
            : ordered[(ordered.length * pct - 1) ~/ 100],
    };
  }

  return {
    'wallStartUnixUs': window.start,
    'wallEndExclusiveUnixUs': window.end,
    'elapsedUs': window.elapsed,
    'absoluteScrollTravelDp': window.travel,
    'frameCount': frames.length,
    'buildUs': percentiles('buildUs'),
    'rasterUs': percentiles('rasterUs'),
    'engineCounts': window.draws,
    'frames': frames,
  };
}
