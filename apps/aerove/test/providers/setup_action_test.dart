import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart' as sql;
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/desktop/model.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/core/spill.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart';
import 'package:riverpod/riverpod.dart';
import 'package:yaml/yaml.dart';

import '../helpers/app_paths.dart';
import '../helpers/preferences.dart';
import '../helpers/test_profiles.dart';

class _MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

class _RecoveryCoreAction extends CoreAction {
  @override
  Future<void> initCore() async {}
}

// checkAndUpdateAndCopy checks the file system before it refreshes, so its
// failure tests need appPath to resolve to a real, writable directory.
class _ListenerHandoffFailureSetupAction extends SetupAction {
  final List<bool> coreRunningCalls = [];

  @override
  Future<bool> setCoreRunning(bool running) async {
    coreRunningCalls.add(running);
    if (running) {
      throw StateError('listener handoff failed');
    }
    return true;
  }
}

class _MessageFailureSetupAction extends SetupAction {
  final List<bool> coreRunningCalls = [];

  @override
  Future<bool> setCoreRunning(bool running) async {
    coreRunningCalls.add(running);
    return true;
  }
}

class _ObservedSetupAction extends SetupAction {
  Completer<bool>? nextApply;

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) {
    final completion = nextApply;
    nextApply = null;
    final result = super.applyProfile(
      silence: silence,
      force: force,
      preloadInvoke: preloadInvoke,
    );
    completion?.complete(result);
    return result;
  }
}

class TestCommonAction extends CommonAction {
  int trafficUpdates = 0;

  @override
  Future<void> updateTraffic() async {
    trafficUpdates++;
  }
}

class TestSetupAction extends SetupAction {
  int parkCalls = 0;
  @override
  Future<bool> setCoreParked() async {
    parkCalls++;
    return true;
  }

  final List<bool> coreRunningCalls = [];
  final List<Completer<void>> pendingCoreCalls = [];
  Completer<void>? firstStartEntered;
  int trafficResets = 0;
  int applyProfileCalls = 0;
  bool applyProfileResult = true;
  Object? stopOnlyError;
  final List<bool> appliedForce = [];
  bool blockCoreCalls = false;
  Object? coreRunningError;
  final Set<bool> unansweredCoreCalls = {};
  int authorizeCalls = 0;
  AuthorizeCode authorizeResult = AuthorizeCode.none;
  ServiceRunTime? serviceRunTime;
  Completer<ServiceRunTime?>? serviceRunTimeGate;

  @override
  Future<ServiceRunTime?> readServiceRunTime() =>
      serviceRunTimeGate?.future ?? Future.value(serviceRunTime);

  @override
  Future<AppliedSetup?> readAppliedSetup() async => null;

  @override
  Future<AuthorizeCode> authorizeCore() async {
    authorizeCalls++;
    return authorizeResult;
  }

  @override
  Future<bool> setCoreRunning(bool running) async {
    coreRunningCalls.add(running);
    final entered = firstStartEntered;
    if (running && entered != null && !entered.isCompleted) {
      entered.complete();
    }
    if (blockCoreCalls) {
      final gate = Completer<void>();
      pendingCoreCalls.add(gate);
      await gate.future;
    }
    final error = running
        ? coreRunningError
        : stopOnlyError ?? coreRunningError;
    if (error != null) {
      throw error;
    }
    return !unansweredCoreCalls.contains(running);
  }

  @override
  void resetCoreTraffic() => trafficResets++;

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    applyProfileCalls++;
    appliedForce.add(force);
    if (!applyProfileResult) return false;
    await preloadInvoke?.call();
    return true;
  }
}

class _ReattachSetupAction extends SetupAction {
  ServiceRunTime? serviceRunTime;
  Completer<ServiceRunTime?>? serviceRunTimeGate;
  Exception? serviceRunTimeError;
  final List<String> listenerCalls = [];

  @override
  Future<ServiceRunTime?> readServiceRunTime() async {
    if (serviceRunTimeError case final error?) {
      throw error;
    }
    final gate = serviceRunTimeGate;
    return gate == null ? serviceRunTime : await gate.future;
  }

  @override
  Future<bool> setCoreRunning(bool running) async {
    listenerCalls.add(running ? 'start' : 'stop');
    return true;
  }

  @override
  Future<bool> adoptCoreRunning() async {
    listenerCalls.add('adopt');
    return true;
  }

  @override
  void resetCoreTraffic() {}

  @override
  Future<AuthorizeCode> authorizeCore() async => AuthorizeCode.none;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppLocalizations.load(const Locale('en'));
    registerFallbackValue(const SetupParams(selectedMap: {}, testUrl: ''));
    registerFallbackValue(const SetupBase(path: '', overlay: ''));
    registerFallbackValue(
      const UpdateParams(
        tun: Tun(),
        mixedPort: 7890,
        allowLan: false,
        findProcessMode: FindProcessMode.off,
        mode: Mode.rule,
        logLevel: LogLevel.info,
        ipv6: false,
        tcpConcurrent: false,
        externalController: ExternalControllerStatus.close,
        unifiedDelay: false,
      ),
    );
  });

  late TestSetupAction action;
  late ProviderContainer container;
  late _MockCoreHandlerInterface core;

  setUp(() {
    action = TestSetupAction();
    core = _MockCoreHandlerInterface();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        coreActionProvider.overrideWith(_RecoveryCoreAction.new),
        setupActionProvider.overrideWith(() => action),
        commonActionProvider.overrideWith(TestCommonAction.new),
      ],
    );
    globalState.container = container;
    globalState.needInitStatus = true;
    container.read(setupActionProvider.notifier);
  });

  tearDown(() async {
    action.blockCoreCalls = false;
    action.coreRunningError = null;
    action.stopOnlyError = null;
    action.unansweredCoreCalls.clear();
    for (final gate in action.pendingCoreCalls) {
      if (!gate.isCompleted) {
        gate.complete();
      }
    }
    await container.read(setupActionProvider.notifier).setRunning(false);
    container.dispose();
    globalState.needInitStatus = true;
  });

  void markInitialized() {
    container.read(initProvider.notifier).value = true;
  }

  group('setRunning gating', () {
    test('ignores a start request before initialization completes', () async {
      await container.read(setupActionProvider.notifier).setRunning(true);

      expect(action.coreRunningCalls, isEmpty);
      expect(container.read(runTimeProvider), isNull);
    });

    test('an initialize request bypasses the init gate', () async {
      await container
          .read(setupActionProvider.notifier)
          .setRunning(true, initialize: true);

      expect(action.coreRunningCalls, [true]);
      expect(action.applyProfileCalls, 1);
      expect(globalState.needInitStatus, isFalse);
    });

    test('safe mode runs the profile but never touches the listener', () async {
      final scopedAction = TestSetupAction();
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => scopedAction),
          commonActionProvider.overrideWith(TestCommonAction.new),
          safeModeProvider.overrideWithValue(true),
        ],
      );
      addTearDown(scoped.dispose);
      globalState.container = scoped;
      scoped.read(setupActionProvider.notifier);

      await scoped
          .read(setupActionProvider.notifier)
          .setRunning(true, initialize: true);

      expect(scopedAction.coreRunningCalls, isEmpty);
      expect(scopedAction.applyProfileCalls, 1);
      expect(scoped.read(isStartProvider), isTrue);

      await scoped.read(setupActionProvider.notifier).setRunning(false);

      expect(scopedAction.coreRunningCalls, isEmpty);
      expect(scoped.read(isStartProvider), isFalse);
    });

    test('starts the core once initialization is done', () async {
      markInitialized();

      await container.read(setupActionProvider.notifier).setRunning(true);

      expect(action.coreRunningCalls, [true]);
      expect(container.read(runTimeProvider), isNotNull);
    });

    test('a stop request is never gated on initialization', () async {
      await container.read(setupActionProvider.notifier).setRunning(false);

      expect(action.coreRunningCalls, [false]);
    });
  });

  group('run failures', () {
    test('a start the core rejects stops reporting a run time', () async {
      markInitialized();
      action.coreRunningError = StateError('start failed');

      await expectLater(
        container.read(setupActionProvider.notifier).setRunning(true),
        throwsStateError,
      );

      expect(container.read(runTimeProvider), isNull);
    });

    test(
      'a stop the core rejects keeps the run time it started with',
      () async {
        markInitialized();
        await container.read(setupActionProvider.notifier).setRunning(true);
        action.coreRunningError = StateError('stop failed');

        await expectLater(
          container.read(setupActionProvider.notifier).setRunning(false),
          throwsStateError,
        );

        expect(container.read(runTimeProvider), isNotNull);
      },
    );

    final unanswered = isA<CoreMethodException>().having(
      (error) => error.code,
      'code',
      'no_response',
    );

    for (final code in [
      'stop_superseded',
      'termination_unconfirmed',
      'stop_graph_restore_failed',
      'stop_graph_restore_cancelled',
      'stop_cleanup_unconfirmed',
    ]) {
      test(
        'typed $code stop failure never restores optimistic running',
        () async {
          markInitialized();
          final setup = container.read(setupActionProvider.notifier);
          await setup.setRunning(true);
          final runningOptions = container.read(runningVpnOptionsProvider);
          expect(runningOptions, isNotNull);
          action.coreRunningError = CoreStopException(
            code: code,
            message: 'fixed stop failure',
          );
          await expectLater(
            setup.setRunning(false),
            throwsA(
              isA<CoreStopException>().having(
                (error) => error.code,
                'code',
                code,
              ),
            ),
          );
          expect(container.read(isStartProvider), isFalse);
          expect(container.read(runTimeProvider), isNull);
          expect(action.trafficResets, 1);
          final stopped =
              code == 'stop_graph_restore_failed' ||
              code == 'stop_graph_restore_cancelled';
          expect(
            container.read(runningVpnOptionsProvider),
            stopped ? isNull : same(runningOptions),
          );
        },
      );
    }

    test('a start the core leaves unanswered fails and is undone', () async {
      markInitialized();
      action.unansweredCoreCalls.add(true);

      await expectLater(
        container.read(setupActionProvider.notifier).setRunning(true),
        throwsA(unanswered),
      );

      expect(container.read(isStartProvider), isFalse);
      expect(container.read(runTimeProvider), isNull);
      expect(container.read(runningVpnOptionsProvider), isNull);
    });

    test('a stop the core leaves unanswered fails but stays stopped', () async {
      markInitialized();
      final setup = container.read(setupActionProvider.notifier);
      await setup.setRunning(true);
      action.unansweredCoreCalls.add(false);

      await expectLater(setup.setRunning(false), throwsA(unanswered));

      expect(container.read(isStartProvider), isFalse);
      expect(container.read(runTimeProvider), isNull);
      expect(container.read(runningVpnOptionsProvider), isNull);
      expect(action.trafficResets, 1);
    });

    for (final code in [
      'transport_disconnected',
      'transport_error',
      'no_response',
    ]) {
      test('a stop with $code stays stopped on Core restart', () async {
        markInitialized();
        when(() => core.restart()).thenAnswer(
          (_) async => const CoreLifecycleResult(
            revision: 1,
            outcome: CoreLifecycleOutcome.applied,
          ),
        );
        final setup = container.read(setupActionProvider.notifier);
        await setup.setRunning(true);
        const traffic = Traffic(up: 10, down: 20);
        container.read(trafficsProvider.notifier).addTraffic(traffic);
        container.read(totalTrafficProvider.notifier).value = traffic;

        final failure = CoreMethodException(code: code, message: 'link lost');
        action.stopOnlyError = failure;
        await expectLater(setup.setRunning(false), throwsA(same(failure)));

        expect(container.read(isStartProvider), isFalse);
        expect(container.read(runTimeProvider), isNull);
        expect(container.read(runningVpnOptionsProvider), isNull);
        expect(container.read(trafficsProvider).list, isEmpty);
        expect(container.read(totalTrafficProvider), const Traffic());
        expect(action.trafficResets, 1);

        final applies = action.applyProfileCalls;
        expect(
          await container.read(coreActionProvider.notifier).restartCore(),
          isTrue,
        );
        expect(action.applyProfileCalls, applies + 1);
        expect(action.coreRunningCalls, [true, false]);
        expect(container.read(isStartProvider), isFalse);
      });
    }

    test(
      'a replied Core rejection restores running without clearing it',
      () async {
        markInitialized();
        final setup = container.read(setupActionProvider.notifier);
        await setup.setRunning(true);
        final options = container.read(runningVpnOptionsProvider);
        const traffic = Traffic(up: 10, down: 20);
        container.read(totalTrafficProvider.notifier).value = traffic;
        const failure = CoreMethodException(
          code: 'core_error',
          message: 'rejected',
        );
        action.stopOnlyError = failure;

        await expectLater(setup.setRunning(false), throwsA(same(failure)));

        expect(container.read(isStartProvider), isTrue);
        expect(container.read(runTimeProvider), isNotNull);
        expect(container.read(runningVpnOptionsProvider), options);
        expect(container.read(totalTrafficProvider), traffic);
        expect(action.trafficResets, 0);
      },
    );

    test(
      'an initial start the core leaves unanswered is stopped again',
      () async {
        action.unansweredCoreCalls.add(true);

        final applied = await container
            .read(setupActionProvider.notifier)
            .setRunning(true, initialize: true);

        expect(applied, isFalse);
        expect(action.coreRunningCalls, [true, false]);
        expect(container.read(isStartProvider), isFalse);
        expect(container.read(runningVpnOptionsProvider), isNull);
      },
    );
  });

  group('stop cleanup', () {
    test('resets traffic counters', () async {
      markInitialized();
      await container.read(setupActionProvider.notifier).setRunning(true);
      container.read(totalTrafficProvider.notifier).value = const Traffic(
        up: 10,
        down: 20,
      );

      await container.read(setupActionProvider.notifier).setRunning(false);

      expect(action.trafficResets, 1);
      expect(container.read(trafficsProvider).list, isEmpty);
      expect(container.read(totalTrafficProvider), const Traffic());
      expect(container.read(runTimeProvider), isNull);
    });
  });

  group('run time ticker', () {
    late ProviderContainer scoped;

    final card = Object();

    void claim(TrafficNeed need) =>
        scoped.read(trafficDemandProvider.notifier).claim(card, need);

    void release() => scoped.read(trafficDemandProvider.notifier).release(card);

    // Built inside each test, on its fake clock: futures made there never
    // settle in the shared tearDown.
    SetupAction buildScoped({bool shown = true}) {
      scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(TestSetupAction.new),
          commonActionProvider.overrideWith(TestCommonAction.new),
          // Bypassing private addresses computes the routes in Isolate.run, which
          // the fake clock never lets finish.
          networkSettingProvider.overrideWithBuild(
            (_, _) => const NetworkProps(bypassPrivateRoute: false),
          ),
        ],
      );
      addTearDown(scoped.dispose);
      globalState.container = scoped;
      scoped
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(showTrayTitle: false));
      scoped.read(initProvider.notifier).value = true;
      final setup = scoped.read(setupActionProvider.notifier);
      if (shown) claim(TrafficNeed.traffic);
      return setup;
    }

    int trafficUpdates() =>
        (scoped.read(commonActionProvider.notifier) as TestCommonAction)
            .trafficUpdates;

    void setVisible(bool visible) =>
        scoped.read(appVisibleProvider.notifier).value = visible;

    testWidgets('reads traffic only while the app is visible', (tester) async {
      final setup = buildScoped();
      await setup.setRunning(true);
      expect(trafficUpdates(), 1);

      await tester.pump(const Duration(seconds: 2));
      expect(trafficUpdates(), 3);

      setVisible(false);
      await tester.pump(const Duration(seconds: 5));
      expect(trafficUpdates(), 3);
      expect(scoped.read(isStartProvider), isTrue);

      setVisible(true);
      await tester.pump();
      expect(trafficUpdates(), 4);
      await tester.pump(const Duration(seconds: 1));
      expect(trafficUpdates(), 5);

      await setup.setRunning(false);
      scoped.dispose();
      await tester.pump();
    });

    testWidgets('reads nothing while no visible card shows traffic', (
      tester,
    ) async {
      final setup = buildScoped(shown: false);
      await setup.setRunning(true);
      await tester.pump(const Duration(seconds: 5));
      expect(trafficUpdates(), 0);
      expect(scoped.read(isStartProvider), isTrue);

      claim(TrafficNeed.runTime);
      await tester.pump();
      final shownAt = scoped.read(runTimeProvider);
      expect(shownAt, isNotNull);
      expect(trafficUpdates(), 1);

      claim(TrafficNeed.traffic);
      await tester.pump();
      expect(trafficUpdates(), 2);
      await tester.pump(const Duration(seconds: 2));
      expect(trafficUpdates(), 4);

      release();
      await tester.pump(const Duration(seconds: 3));
      expect(trafficUpdates(), 4);
      expect(scoped.read(runTimeProvider), shownAt);

      await setup.setRunning(false);
      scoped.dispose();
      await tester.pump();
    });

    testWidgets('a start while hidden waits for the app to be shown', (
      tester,
    ) async {
      final setup = buildScoped();
      setVisible(false);
      await setup.setRunning(true);
      await tester.pump(const Duration(seconds: 3));

      expect(scoped.read(runTimeProvider), isNotNull);
      expect(trafficUpdates(), 0);

      setVisible(true);
      await tester.pump();
      expect(trafficUpdates(), 1);

      await setup.setRunning(false);
      scoped.dispose();
      await tester.pump();
    });

    testWidgets('the macOS menu bar title keeps traffic coming while hidden', (
      tester,
    ) async {
      final setup = buildScoped();
      setVisible(false);
      await setup.setRunning(true);
      await tester.pump(const Duration(seconds: 2));
      expect(trafficUpdates(), 0);

      scoped
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(showTrayTitle: true));
      await tester.pump(const Duration(seconds: 2));

      expect(trafficUpdates(), system.isMacOS ? 3 : 0);

      await setup.setRunning(false);
      scoped.dispose();
      await tester.pump();
    });
  });

  group('suspend', () {
    test('skips starting the core on an excluded SSID', () async {
      container.dispose();
      action = TestSetupAction();
      container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => action),
          commonActionProvider.overrideWith(TestCommonAction.new),
          excludeSSIDsProvider.overrideWithValue(const ['Office Wi-Fi']),
        ],
      );
      globalState.container = container;
      container.read(initProvider.notifier).value = true;
      container.read(currentSSIDProvider.notifier).value = 'Office Wi-Fi';

      await container.read(setupActionProvider.notifier).setRunning(true);

      expect(action.coreRunningCalls, isEmpty);
      expect(action.parkCalls, 1);
      expect(container.read(runningVpnOptionsProvider), isNull);
    });

    test('an excluded SSID parks a run and leaving it resumes', () async {
      container.dispose();
      action = TestSetupAction();
      container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => action),
          commonActionProvider.overrideWith(TestCommonAction.new),
          excludeSSIDsProvider.overrideWithValue(const ['Office Wi-Fi']),
        ],
      );
      globalState.container = container;
      container.read(initProvider.notifier).value = true;
      final setup = container.read(setupActionProvider.notifier);
      await setup.setRunning(true);
      action.coreRunningCalls.clear();

      container.read(currentSSIDProvider.notifier).value = 'Office Wi-Fi';
      setup.syncSuspend();
      await Future<void>.delayed(const Duration(milliseconds: 700));

      expect(action.coreRunningCalls, isEmpty);
      expect(action.parkCalls, 1);
      expect(container.read(isStartProvider), isTrue);
      expect(container.read(runningVpnOptionsProvider), isNull);

      container.read(currentSSIDProvider.notifier).value = 'Home';
      setup.syncSuspend();
      await Future<void>.delayed(const Duration(milliseconds: 700));

      expect(action.coreRunningCalls, [true]);
      expect(action.parkCalls, 1);
      expect(
        container.read(runningVpnOptionsProvider),
        await container.read(vpnOptionsProvider.future),
      );
    });

    test('an SSID change leaves a stopped run alone', () async {
      markInitialized();
      container.read(setupActionProvider.notifier).syncSuspend();
      await Future<void>.delayed(const Duration(milliseconds: 700));

      expect(action.coreRunningCalls, isEmpty);
    });

    test('still stops the core on an excluded SSID', () async {
      container.dispose();
      action = TestSetupAction();
      container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => action),
          commonActionProvider.overrideWith(TestCommonAction.new),
          excludeSSIDsProvider.overrideWithValue(const ['Office Wi-Fi']),
        ],
      );
      globalState.container = container;
      container.read(currentSSIDProvider.notifier).value = 'Office Wi-Fi';

      await container.read(setupActionProvider.notifier).setRunning(false);

      expect(action.coreRunningCalls, [false]);
    });
  });

  group('running vpn options', () {
    test('a start keeps what the service starts with until a stop', () async {
      markInitialized();
      final setup = container.read(setupActionProvider.notifier);
      final started = await container.read(vpnOptionsProvider.future);

      await setup.setRunning(true);
      container
          .read(vpnSettingProvider.notifier)
          .update((state) => state.copyWith(ipv6: !state.ipv6));

      expect(container.read(runningVpnOptionsProvider), started);

      await setup.setRunning(false);

      expect(container.read(runningVpnOptionsProvider), isNull);
    });

    test('stop does not wait for new VPN routes', () async {
      final scopedAction = TestSetupAction();
      Completer<List<String>>? pendingRoutes;
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          setupActionProvider.overrideWith(() => scopedAction),
          commonActionProvider.overrideWith(TestCommonAction.new),
          vpnRouteAddressProvider.overrideWith(
            (_) => pendingRoutes?.future ?? Future.value(const <String>[]),
          ),
        ],
      );
      addTearDown(scoped.dispose);
      globalState.container = scoped;
      scoped.read(initProvider.notifier).value = true;
      final setup = scoped.read(setupActionProvider.notifier);
      expect(await setup.setRunning(true, initialize: true), isTrue);
      expect(scoped.read(runningVpnOptionsProvider), isNotNull);

      final routes = Completer<List<String>>();
      pendingRoutes = routes;
      scoped.invalidate(vpnRouteAddressProvider);
      final loading = scoped.read(vpnOptionsProvider.future);
      final stopping = setup.setRunning(false);
      try {
        expect(
          await stopping.timeout(
            const Duration(seconds: 2),
            onTimeout: () => throw StateError('stop waited for new VPN routes'),
          ),
          isTrue,
        );
        expect(scopedAction.coreRunningCalls, [true, false]);
        expect(scoped.read(runningVpnOptionsProvider), isNull);
      } finally {
        routes.complete(const <String>[]);
        await loading;
        await stopping;
        globalState.container = container;
      }
    });

    test('stop supersedes a start waiting for VPN routes', () async {
      final scopedAction = TestSetupAction();
      final waitingOnRoutes = Completer<void>();
      final routes = Completer<List<String>>();
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          setupActionProvider.overrideWith(() => scopedAction),
          commonActionProvider.overrideWith(TestCommonAction.new),
          vpnRouteAddressProvider.overrideWith((_) {
            if (!waitingOnRoutes.isCompleted) waitingOnRoutes.complete();
            return routes.future;
          }),
        ],
      );
      addTearDown(scoped.dispose);
      globalState.container = scoped;
      scoped.read(initProvider.notifier).value = true;
      final setup = scoped.read(setupActionProvider.notifier);
      final starting = setup.setRunning(true, initialize: true);
      await waitingOnRoutes.future;
      await pumpEventQueue();
      expect(scopedAction.coreRunningCalls, isEmpty);

      final stopping = setup.setRunning(false);
      try {
        expect(
          await stopping.timeout(
            const Duration(seconds: 2),
            onTimeout: () =>
                throw StateError('stop remained behind stale start'),
          ),
          isTrue,
        );
        expect(scopedAction.coreRunningCalls, [false]);
        routes.complete(const <String>[]);
        expect(await starting, isFalse);
        expect(scopedAction.coreRunningCalls, [false]);
        expect(scoped.read(runTimeProvider), isNull);
        expect(scoped.read(runningVpnOptionsProvider), isNull);
      } finally {
        if (!routes.isCompleted) routes.complete(const <String>[]);
        await starting;
        await stopping;
        globalState.container = container;
      }
    });

    test('a start the core rejects keeps nothing', () async {
      markInitialized();
      action.coreRunningError = StateError('listener refused');

      await expectLater(
        container.read(setupActionProvider.notifier).setRunning(true),
        throwsStateError,
      );

      expect(container.read(runningVpnOptionsProvider), isNull);
    });

    test('a restart stops and starts with the current options', () async {
      markInitialized();
      final setup = container.read(setupActionProvider.notifier);
      await setup.setRunning(true);
      container
          .read(vpnSettingProvider.notifier)
          .update((state) => state.copyWith(ipv6: !state.ipv6));

      await setup.restartVpn();

      expect(action.coreRunningCalls, [true, false, true]);
      expect(container.read(isStartProvider), isTrue);
      expect(
        container.read(runningVpnOptionsProvider),
        await container.read(vpnOptionsProvider.future),
      );
    });

    test('a restart never starts a stopped run', () async {
      markInitialized();

      await container.read(setupActionProvider.notifier).restartVpn();

      expect(action.coreRunningCalls, isEmpty);
      expect(container.read(isStartProvider), isFalse);
    });
  });

  group('latest-intent arbitration', () {
    test('failed initial cleanup cannot roll back a newer start', () async {
      markInitialized();
      final notifier = container.read(setupActionProvider.notifier);
      action.applyProfileResult = false;
      action.blockCoreCalls = true;
      action.stopOnlyError = StateError('old cleanup failed');
      final initial = notifier.setRunning(true, initialize: true);
      await pumpEventQueue();
      expect(action.coreRunningCalls, [false]);
      final newer = notifier.setRunning(true);
      action.blockCoreCalls = false;
      action.pendingCoreCalls.single.complete();
      expect(await initial, isFalse);
      expect(await newer, isTrue);
      expect(action.coreRunningCalls, [false, true]);
      expect(container.read(isStartProvider), isTrue);
      expect(container.read(runningVpnOptionsProvider), isNotNull);
    });

    test(
      'superseded successful initialization does not report applied success',
      () async {
        final notifier = container.read(setupActionProvider.notifier);
        action.blockCoreCalls = true;
        final entered = Completer<void>();
        action.firstStartEntered = entered;
        final initial = notifier.setRunning(true, initialize: true);
        await entered.future.timeout(const Duration(seconds: 10));
        expect(action.coreRunningCalls, [true]);
        final initialReply = action.pendingCoreCalls.single;

        final stop = notifier.setRunning(false);
        action.blockCoreCalls = false;
        initialReply.complete();
        expect(await initial, isFalse);
        expect(await stop, isTrue);
        expect(action.coreRunningCalls, [true, false]);
        expect(container.read(isStartProvider), isFalse);
      },
    );

    test('a superseded transport stop does not clear the newer run', () async {
      markInitialized();
      final setup = container.read(setupActionProvider.notifier);
      await setup.setRunning(true);
      const traffic = Traffic(up: 10, down: 20);
      container.read(totalTrafficProvider.notifier).value = traffic;
      final previousOptions = container.read(runningVpnOptionsProvider);
      expect(previousOptions, isNotNull);

      const failure = CoreMethodException(
        code: 'transport_disconnected',
        message: 'link lost',
      );
      action.stopOnlyError = failure;
      action.blockCoreCalls = true;
      final stopping = expectLater(
        setup.setRunning(false),
        throwsA(same(failure)),
      );
      await pumpEventQueue();
      final starting = setup.setRunning(true);
      action.blockCoreCalls = false;
      action.pendingCoreCalls.single.complete();
      await stopping;
      expect(await starting, isTrue);

      expect(action.coreRunningCalls, [true, false, true]);
      expect(container.read(isStartProvider), isTrue);
      expect(container.read(runTimeProvider), isNotNull);
      expect(container.read(runningVpnOptionsProvider), previousOptions);
      expect(container.read(totalTrafficProvider), traffic);
      expect(action.trafficResets, 0);
    });

    test('a superseded stop does not run the post-stop cleanup', () async {
      markInitialized();
      final notifier = container.read(setupActionProvider.notifier);
      action.blockCoreCalls = true;

      final stopping = notifier.setRunning(false);
      await Future<void>.delayed(Duration.zero);
      final starting = notifier.setRunning(true);
      await Future<void>.delayed(Duration.zero);

      action.blockCoreCalls = false;
      for (final gate in action.pendingCoreCalls) {
        if (!gate.isCompleted) {
          gate.complete();
        }
      }
      await Future.wait([stopping, starting]);

      expect(action.coreRunningCalls, [false, true]);
      expect(action.trafficResets, 0);
      expect(container.read(runTimeProvider), isNotNull);
    });

    test(
      'a superseded start the core leaves unanswered does not fail',
      () async {
        markInitialized();
        final notifier = container.read(setupActionProvider.notifier);
        action.blockCoreCalls = true;
        action.unansweredCoreCalls.add(true);

        final entered = Completer<void>();
        action.firstStartEntered = entered;
        final starting = notifier.setRunning(true);
        await entered.future;
        final stopping = notifier.setRunning(false);
        await Future<void>.delayed(Duration.zero);

        action.blockCoreCalls = false;
        for (final gate in action.pendingCoreCalls) {
          if (!gate.isCompleted) {
            gate.complete();
          }
        }

        expect(await Future.wait([starting, stopping]), [true, true]);
        expect(action.coreRunningCalls, [true, false]);
        expect(container.read(isStartProvider), isFalse);
      },
    );

    test('the newest request wins the local running state', () async {
      markInitialized();
      final notifier = container.read(setupActionProvider.notifier);

      await notifier.setRunning(true);
      expect(container.read(runTimeProvider), isNotNull);

      await notifier.setRunning(false);
      expect(container.read(runTimeProvider), isNull);

      await notifier.setRunning(true);
      expect(container.read(runTimeProvider), isNotNull);
      expect(action.coreRunningCalls, [true, false, true]);
    });
  });

  group('run time prefill', () {
    final hourAgo = DateTime.now().subtract(const Duration(hours: 1));
    final hour = const Duration(hours: 1).inMilliseconds;

    test(
      'shows a run the service holds before the launch catches up',
      () async {
        action.serviceRunTime = (
          parked: false,
          startedAt: hourAgo,
          vpnOptions: null,
        );

        await action.prefillRunTime();

        expect(container.read(isStartProvider), isTrue);
        expect(container.read(runTimeProvider), greaterThanOrEqualTo(hour));
        expect(action.coreRunningCalls, isEmpty);
      },
    );

    test('initStatus keeps the service start time it prefilled', () async {
      action.serviceRunTime = (
        startedAt: hourAgo,
        vpnOptions: null,
        parked: false,
      );
      await action.prefillRunTime();

      await action.initStatus();

      expect(action.coreRunningCalls, [true]);
      expect(container.read(runTimeProvider), greaterThanOrEqualTo(hour));
    });

    test('a stop tapped on the prefilled run keeps autoRun off it', () async {
      action.serviceRunTime = (
        startedAt: hourAgo,
        vpnOptions: null,
        parked: false,
      );
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        autoRun: true,
      );
      await action.prefillRunTime();

      await action.setRunning(false);
      await action.initStatus();

      expect(action.coreRunningCalls, [false]);
      expect(action.appliedForce, [true]);
      expect(container.read(isStartProvider), isFalse);
    });

    test('initStatus clears a prefill whose run ended meanwhile', () async {
      action.serviceRunTime = (
        startedAt: hourAgo,
        vpnOptions: null,
        parked: false,
      );
      await action.prefillRunTime();
      action.serviceRunTime = null;

      await action.initStatus();

      expect(container.read(runTimeProvider), isNull);
      expect(action.appliedForce, [true]);
    });

    test('never waits out a service that does not answer', () async {
      action.serviceRunTimeGate = Completer<ServiceRunTime?>();

      await action.prefillRunTime().timeout(const Duration(seconds: 2));

      expect(container.read(runTimeProvider), isNull);
    });
  });

  group('initStatus', () {
    test(
      'a degraded launch with nothing to take over starts nothing',
      () async {
        container.read(appSettingProvider.notifier).value =
            const AppSettingProps(autoRun: true);

        await action.initStatus(degraded: true);

        expect(action.coreRunningCalls, isEmpty);
        expect(action.applyProfileCalls, 0);
        expect(container.read(runTimeProvider), isNull);
      },
    );

    test('is a no-op once the status has already been initialized', () async {
      globalState.needInitStatus = false;

      await container.read(setupActionProvider.notifier).initStatus();

      expect(action.coreRunningCalls, isEmpty);
      expect(action.applyProfileCalls, 0);
    });

    test('starts the core when autoRun is enabled', () async {
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        autoRun: true,
      );

      await container.read(setupActionProvider.notifier).initStatus();

      expect(action.coreRunningCalls, [true]);
      expect(globalState.needInitStatus, isFalse);
    });

    test('only applies the profile when autoRun is disabled', () async {
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        autoRun: false,
      );

      await container.read(setupActionProvider.notifier).initStatus();

      expect(action.coreRunningCalls, isEmpty);
      expect(action.applyProfileCalls, 1);
    });

    test(
      'a persisted md5 cannot replace the Core applied setup record',
      () async {
        final lastConfigMd5 = globalState.lastConfigMd5;
        addTearDown(() => globalState.lastConfigMd5 = lastConfigMd5);
        globalState.lastConfigMd5 = null;
        await mockPreferences({'applied_config_md5': 'running'});
        action.serviceRunTime = (
          parked: false,
          startedAt: DateTime.now().subtract(const Duration(minutes: 1)),
          vpnOptions: null,
        );

        await action.initStatus();

        expect(action.coreRunningCalls, [true]);
        expect(action.appliedForce, [true]);
        expect(globalState.lastConfigMd5, isNull);
        expect(container.read(isStartProvider), isTrue);
      },
    );
  });

  group('requestAdmin', () {
    test('never asks for authorization while tun is disabled', () async {
      expect(await action.requestAdmin(false), isTrue);

      expect(action.authorizeCalls, 0);
      expect(
        container.read(authorizedTunEnableProvider),
        TunAuthorizationState.none,
      );
    });

    test('safe mode never asks, whatever the tun setting says', () async {
      final scopedAction = TestSetupAction();
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => scopedAction),
          safeModeProvider.overrideWithValue(true),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.read(setupActionProvider.notifier);

      expect(await scopedAction.requestAdmin(true), isTrue);
      expect(scopedAction.authorizeCalls, 0);
      expect(
        scoped.read(authorizedTunEnableProvider),
        TunAuthorizationState.none,
      );
    });

    test('does not ask again once the state left none', () async {
      container.read(authorizedTunEnableProvider.notifier).value =
          TunAuthorizationState.authorized;

      expect(await action.requestAdmin(true), isTrue);
      expect(action.authorizeCalls, 0);
    });

    test(
      'a successful authorization hands off instead of continuing',
      () async {
        action.authorizeResult = AuthorizeCode.success;

        expect(await action.requestAdmin(true), isFalse);
        expect(action.authorizeCalls, 1);
        expect(
          container.read(authorizedTunEnableProvider),
          TunAuthorizationState.authorized,
        );
      },
    );

    test('a platform without an authorization step continues inline', () async {
      action.authorizeResult = AuthorizeCode.none;

      expect(await action.requestAdmin(true), isTrue);
      expect(
        container.read(authorizedTunEnableProvider),
        TunAuthorizationState.authorized,
      );
    });

    test('a failed authorization turns tun off and asks again on the next '
        'enable', () async {
      await AppLocalizations.load(const Locale('en'));
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: true));
      action.authorizeResult = AuthorizeCode.error;

      expect(await action.requestAdmin(true), isTrue);
      expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
      expect(
        container.read(authorizedTunEnableProvider),
        TunAuthorizationState.none,
      );

      action.authorizeResult = AuthorizeCode.success;

      expect(await action.requestAdmin(true), isFalse);
      expect(action.authorizeCalls, 2);
    });
  });

  group('updateConfig', () {
    test('safe mode pushes tun disabled even once authorized', () async {
      final core = _MockCoreHandlerInterface();
      when(() => core.updateConfig(any())).thenAnswer((_) async => '');
      final scopedAction = TestSetupAction();
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => scopedAction),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          safeModeProvider.overrideWithValue(true),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.read(setupActionProvider.notifier);
      scoped
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state.copyWith(tun: state.tun.copyWith(enable: true)),
          );
      scoped.read(authorizedTunEnableProvider.notifier).value =
          TunAuthorizationState.authorized;

      await scopedAction.updateConfig();

      final params =
          verify(() => core.updateConfig(captureAny())).captured.single
              as UpdateParams;
      expect(params.tun.enable, isFalse);
      expect(scopedAction.authorizeCalls, 0);
    });

    test('safe mode closes the external controller', () async {
      final core = _MockCoreHandlerInterface();
      when(() => core.updateConfig(any())).thenAnswer((_) async => '');
      final scopedAction = TestSetupAction();
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => scopedAction),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          safeModeProvider.overrideWithValue(true),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.read(setupActionProvider.notifier);
      scoped
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state.copyWith(
              externalController: ExternalControllerStatus.open,
            ),
          );

      await scopedAction.updateConfig();

      final params =
          verify(() => core.updateConfig(captureAny())).captured.single
              as UpdateParams;
      expect(params.externalController, ExternalControllerStatus.close);
      expect(
        scoped.read(patchClashConfigProvider).externalController,
        ExternalControllerStatus.open,
      );
    });

    Future<UpdateParams> updateWith(PatchClashConfig patchConfig) async {
      final core = _MockCoreHandlerInterface();
      when(() => core.updateConfig(any())).thenAnswer((_) async => '');
      final scopedAction = TestSetupAction();
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(TestProfiles.new),
          setupActionProvider.overrideWith(() => scopedAction),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.read(setupActionProvider.notifier);
      scoped.read(patchClashConfigProvider.notifier).value = patchConfig;

      await scopedAction.updateConfig();

      return verify(() => core.updateConfig(captureAny())).captured.single
          as UpdateParams;
    }

    test('hands the Core the controller secret with the address', () async {
      final params = await updateWith(
        const PatchClashConfig(
          externalController: ExternalControllerStatus.open,
          secret: 'abc',
        ),
      );

      expect(params.externalController, ExternalControllerStatus.open);
      expect(params.secret, 'abc');
    });

    test('never opens the controller without a secret', () async {
      final params = await updateWith(
        const PatchClashConfig(
          externalController: ExternalControllerStatus.open,
        ),
      );

      expect(params.externalController, ExternalControllerStatus.close);
    });
  });

  group('recoverMissingProfile', () {
    ProviderContainer buildScoped(List<Profile> profiles, int? profileId) {
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(() => TestProfiles(profiles)),
          currentProfileIdProvider.overrideWithBuild((_, _) => profileId),
          setupActionProvider.overrideWith(TestSetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      return scoped;
    }

    test('a dangling profile id falls back to the first profile', () {
      final profile = Profile.normal(label: 'p').copyWith(id: 1);
      final scoped = buildScoped([profile], 404);

      final recovered = scoped
          .read(setupActionProvider.notifier)
          .recoverMissingProfile();

      expect(recovered?.id, profile.id);
      expect(scoped.read(currentProfileIdProvider), profile.id);
    });

    test('no profiles keeps the stored id untouched', () {
      final scoped = buildScoped(const [], 404);

      expect(
        scoped.read(setupActionProvider.notifier).recoverMissingProfile(),
        isNull,
      );
      expect(scoped.read(currentProfileIdProvider), 404);
    });

    test('an unset id is the first-run state, not a dangling one', () {
      final profile = Profile.normal(label: 'p').copyWith(id: 1);
      final scoped = buildScoped([profile], null);

      expect(
        scoped.read(setupActionProvider.notifier).recoverMissingProfile(),
        isNull,
      );
      expect(scoped.read(currentProfileIdProvider), isNull);
    });
  });

  group('changeMode', () {
    test('records the requested mode', () {
      container.read(setupActionProvider.notifier).changeMode(Mode.direct);

      expect(container.read(patchClashConfigProvider).mode, Mode.direct);
    });

    test('leaving global alone keeps the selected group', () {
      final profile = Profile.normal(
        label: 'p',
      ).copyWith(id: 1, currentGroupName: 'Manual');
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupActionProvider.overrideWith(TestSetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);

      scoped.read(setupActionProvider.notifier).changeMode(Mode.rule);

      expect(scoped.read(currentProfileProvider)?.currentGroupName, 'Manual');
    });

    test('global mode also selects the global group', () {
      final profile = Profile.normal(
        label: 'p',
      ).copyWith(id: 1, currentGroupName: 'Manual');
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupActionProvider.overrideWith(TestSetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);

      scoped.read(setupActionProvider.notifier).changeMode(Mode.global);

      expect(scoped.read(patchClashConfigProvider).mode, Mode.global);
      expect(
        scoped.read(currentProfileProvider)?.currentGroupName,
        GroupName.GLOBAL.name,
      );
    });
  });

  group('cycleMode', () {
    test('steps rule, global, direct and back from the saved mode', () {
      final profile = Profile.normal(
        label: 'p',
      ).copyWith(id: 1, currentGroupName: 'Manual');
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(
            CoreController.scoped(_MockCoreHandlerInterface()),
          ),
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupActionProvider.overrideWith(TestSetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      final setup = scoped.read(setupActionProvider.notifier);
      scoped
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(mode: Mode.rule));

      final seen = <Mode>[];
      for (var tap = 0; tap < 4; tap++) {
        setup.cycleMode();
        seen.add(scoped.read(patchClashConfigProvider).mode);
      }

      expect(seen, [Mode.global, Mode.direct, Mode.rule, Mode.global]);
      expect(
        scoped.read(currentProfileProvider)?.currentGroupName,
        GroupName.GLOBAL.name,
      );
    });
  });

  group('applyProfileDebounce', () {
    test('collapses a burst into a single apply', () async {
      final notifier = container.read(setupActionProvider.notifier);

      notifier.applyProfileDebounce(force: true);
      notifier.applyProfileDebounce(force: true);
      notifier.applyProfileDebounce(force: true);
      expect(action.applyProfileCalls, 0);

      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(action.applyProfileCalls, 1);
    });

    test('a forced apply stays forced when a plain one follows', () async {
      final notifier = container.read(setupActionProvider.notifier);

      notifier.applyProfileDebounce(force: true);
      notifier.applyProfileDebounce();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      notifier.applyProfileDebounce();
      await Future<void>.delayed(const Duration(milliseconds: 800));

      expect(action.appliedForce, [true, false]);
    });

    test('a stop cancels a pending apply', () async {
      markInitialized();
      final notifier = container.read(setupActionProvider.notifier);

      notifier.applyProfileDebounce(force: true);
      await notifier.setRunning(false);

      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(action.applyProfileCalls, 0);

      notifier.applyProfileDebounce();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(action.appliedForce, [false]);
    });
  });

  group('applyIfGlobalRulesUsed', () {
    for (final (name, profile, applies) in [
      ('a standard extension', Profile.normal(label: 'p'), true),
      (
        'a script extension',
        Profile.normal(label: 'p').copyWith(extendType: ExtendType.script),
        false,
      ),
      ('a custom profile', Profile.custom(label: 'p'), false),
    ]) {
      test('${applies ? 'applies' : 'leaves alone'} $name', () async {
        final setupAction = TestSetupAction();
        final scoped = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(
              CoreController.scoped(_MockCoreHandlerInterface()),
            ),
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            setupActionProvider.overrideWith(() => setupAction),
          ],
        );
        addTearDown(scoped.dispose);

        scoped.read(setupActionProvider.notifier).applyIfGlobalRulesUsed();
        await Future<void>.delayed(const Duration(milliseconds: 800));

        expect(setupAction.applyProfileCalls, applies ? 1 : 0);
      });
    }
  });

  group('_setupConfig via the real SetupAction', () {
    late Directory tempDir;
    late String? originalLastConfigMd5;

    setUpAll(() async {
      tempDir = Directory.systemTemp.createTempSync('setup_action_test');
      await useAppPaths(tempDir);
      sql.database = sql.Database(
        NativeDatabase(File(join(tempDir.path, 'database.sqlite'))),
      );
      await AppLocalizations.load(const Locale('en'));
      originalLastConfigMd5 = globalState.lastConfigMd5;
      globalState.packageInfo = PackageInfo(
        appName: 'FlClash',
        packageName: 'com.follow.clash',
        version: '0.0.0',
        buildNumber: '0',
      );
    });

    tearDownAll(() async {
      await sql.database.close();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    tearDown(() {
      globalState.lastConfigMd5 = originalLastConfigMd5;
    });

    // profileId: null routes getProfile/setupState around the database and
    // Core.getConfig, isolating the behavior under test.
    const nullProfileSetupState = SetupState(
      profileId: null,
      profileLastUpdateDate: null,
      profileType: ProfileType.file,
      extendType: ExtendType.standard,
      rules: [],
      proxyGroups: [],
      addedRules: [],
      script: null,
      overrides: ProfileOverrides(),
    );

    test(
      'Standard null selection retains its original empty core default',
      () async {
        final core = _MockCoreHandlerInterface();
        final scoped = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);
        final built = await scoped
            .read(setupActionProvider.notifier)
            .getProfile(
              setupState: nullProfileSetupState,
              patchConfig: scoped.read(patchClashConfigProvider),
            );
        expect(built.yaml, isEmpty);
        expect(built.md5, isEmpty);
        expect(built.base, isNull);
        expect(built.selectionPolicy, isNull);
        verifyNever(() => core.getProfileBase(any()));
        verifyNever(() => core.getConfig(any()));
      },
    );

    test(
      'a refresh failure still runs core.setupConfig and preloadInvoke',
      () async {
        final profile = Profile.normal(label: 'p', url: 'http://127.0.0.1:9/');
        final core = _MockCoreHandlerInterface();
        when(() => core.setupConfig(any())).thenAnswer((_) async => '');
        var preloadRan = false;
        final scoped = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);

        await scoped
            .read(setupActionProvider.notifier)
            .applyProfile(
              force: true,
              preloadInvoke: () async {
                preloadRan = true;
              },
            );

        expect(preloadRan, isTrue);
        verify(() => core.setupConfig(any())).called(1);
      },
    );

    test(
      'a profile that fails to build still pushes the empty config to core',
      () async {
        final profile = Profile.normal(label: 'p');
        final core = _MockCoreHandlerInterface();
        when(
          () => core.getProfileBase(any()),
        ).thenThrow(Exception('broken yaml'));
        String? pushedConfig;
        when(() => core.setupConfig(any())).thenAnswer((_) async {
          pushedConfig = await File(
            await appPath.configFilePath,
          ).readAsString();
          return '';
        });
        final scoped = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            setupStateProvider.overrideWith(
              (_, profileId) =>
                  nullProfileSetupState.copyWith(profileId: profileId),
            ),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);

        final succeeded = await scoped
            .read(setupActionProvider.notifier)
            .applyProfile(force: true);

        expect(succeeded, isFalse);
        expect(pushedConfig, isEmpty);
        expect(scoped.read(currentProfileIdProvider), profile.id);
      },
    );

    test(
      'a config write failure reports setup as failed without calling core',
      () async {
        final configPath = await appPath.configFilePath;
        final configFile = File(configPath);
        if (await configFile.exists()) {
          await configFile.delete();
        }
        final configAsDirectory = Directory(configPath);
        await configAsDirectory.create(recursive: true);

        final core = _MockCoreHandlerInterface();
        when(() => core.setupConfig(any())).thenAnswer((_) async => '');
        final scoped = ProviderContainer(
          overrides: [
            currentProfileProvider.overrideWithValue(null),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);

        try {
          final succeeded = await scoped
              .read(setupActionProvider.notifier)
              .applyProfile(force: true);

          expect(succeeded, isFalse);
          verifyNever(() => core.setupConfig(any()));
        } finally {
          await configAsDirectory.delete(recursive: true);
        }
      },
    );

    test(
      'safe mode writes a closed external controller into the profile',
      () async {
        final profile = Profile.normal(label: 'p');
        final core = _MockCoreHandlerInterface();
        when(
          () => core.getProfileBase(any()),
        ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
        String? pushedConfig;
        when(() => core.setupConfig(any())).thenAnswer((invocation) async {
          final params = invocation.positionalArguments.single as SetupParams;
          pushedConfig = params.base?.overlay;
          return '';
        });
        final scoped = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            setupStateProvider.overrideWith(
              (_, profileId) =>
                  nullProfileSetupState.copyWith(profileId: profileId),
            ),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
            safeModeProvider.overrideWithValue(true),
          ],
        );
        addTearDown(scoped.dispose);
        scoped
            .read(patchClashConfigProvider.notifier)
            .update(
              (state) => state.copyWith(
                externalController: ExternalControllerStatus.open,
              ),
            );

        final succeeded = await scoped
            .read(setupActionProvider.notifier)
            .applyProfile(force: true);

        expect(succeeded, isTrue);
        expect(pushedConfig, contains('external-controller: ""'));
        expect(pushedConfig, isNot(contains('9090')));
      },
    );

    test('leaving an editor rebuilds the profile only once its inputs '
        'differ from the applied config', () async {
      final profile = Profile.normal(label: 'p');
      final core = _MockCoreHandlerInterface();
      when(
        () => core.getProfileBase(any()),
      ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
      when(() => core.setupConfig(any())).thenAnswer((_) async => '');
      when(() => core.getExternalProviders()).thenAnswer((_) async => []);
      when(
        () => core.getProxies(),
      ).thenAnswer((_) async => const ProxiesData(all: [], proxies: {}));
      var setupState = nullProfileSetupState.copyWith(profileId: profile.id);
      final observed = _ObservedSetupAction();
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupStateProvider.overrideWith((_, _) => setupState),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(() => observed),
        ],
      );
      addTearDown(scoped.dispose);
      final setupAction = scoped.read(setupActionProvider.notifier);
      Future<void> leaveEditor() async {
        setupAction.autoApplyProfile();
        SchedulerBinding.instance
          ..handleBeginFrame(null)
          ..handleDrawFrame();
        await pumpEventQueue();
      }

      await setupAction.applyProfile(force: true);
      verify(() => core.getProfileBase(any())).called(1);

      await leaveEditor();
      verifyNever(() => core.getProfileBase(any()));

      final rebuilt = Completer<bool>();
      final rebuiltCheck = expectLater(
        rebuilt.future.timeout(const Duration(seconds: 10)),
        completion(isTrue),
      );
      observed.nextApply = rebuilt;
      setupState = setupState.copyWith(matchTarget: 'DIRECT');
      scoped.invalidate(setupStateProvider);
      await leaveEditor();
      await rebuiltCheck;
      verify(() => core.getProfileBase(any())).called(1);
    });

    test('a config the Core already runs is not pushed again, while the start '
        'riding on it still opens the listeners', () async {
      final profile = Profile.normal(label: 'p');
      final core = _MockCoreHandlerInterface();
      when(
        () => core.getProfileBase(any()),
      ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
      when(() => core.setupConfig(any())).thenAnswer((_) async => '');
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupStateProvider.overrideWith(
            (_, _) => nullProfileSetupState.copyWith(profileId: profile.id),
          ),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      final setupAction = scoped.read(setupActionProvider.notifier);
      await setupAction.applyProfile(force: true);
      final counts = globalState.lastConfigCounts;
      expect(counts, isNotNull);
      globalState.lastConfigCounts = null;

      var listenersOpened = false;
      final applied = await setupAction.applyProfile(
        preloadInvoke: () async {
          listenersOpened = true;
        },
      );

      expect(applied, isTrue);
      expect(listenersOpened, isTrue);
      expect(globalState.lastConfigCounts, counts);
      verify(() => core.setupConfig(any())).called(1);
    });

    test('a config the Core rejected is pushed again once reverted, and the '
        'groups follow the Core through both', () async {
      final profile = Profile.normal(label: 'p');
      final core = _MockCoreHandlerInterface();
      Map<String, dynamic> global(List<String> all) => {
        'name': 'GLOBAL',
        'type': 'Selector',
        'hidden': true,
        'all': all,
      };
      final profileProxies = ProxiesData(
        all: const ['Proxy', 'GLOBAL'],
        proxies: {
          'Proxy': <String, dynamic>{
            'name': 'Proxy',
            'type': 'Selector',
            'hidden': false,
            'all': ['HK-01'],
          },
          'HK-01': <String, dynamic>{'name': 'HK-01', 'type': 'ss'},
          'GLOBAL': global(['Proxy']),
        },
      );
      final fallbackProxies = ProxiesData(
        all: const ['GLOBAL'],
        proxies: {
          'DIRECT': <String, dynamic>{'name': 'DIRECT', 'type': 'Direct'},
          'GLOBAL': global(['DIRECT']),
        },
      );
      var rejecting = false;
      var coreProxies = profileProxies;
      when(
        () => core.getProfileBase(any()),
      ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
      when(() => core.getExternalProviders()).thenAnswer((_) async => []);
      when(() => core.getProxies()).thenAnswer((_) async => coreProxies);
      when(() => core.setupConfig(any())).thenAnswer((_) async {
        if (rejecting) {
          coreProxies = fallbackProxies;
          return 'invalid hosts';
        }
        coreProxies = profileProxies;
        return '';
      });
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupStateProvider.overrideWith(
            (_, profileId) =>
                nullProfileSetupState.copyWith(profileId: profileId),
          ),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      final setupAction = scoped.read(setupActionProvider.notifier);
      List<String> shownGroups() => [
        for (final group in scoped.read(currentGroupsStateProvider).value)
          group.name,
      ];
      void setHosts(Map<String, String> hosts) {
        scoped
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith(hosts: hosts));
      }

      final originalHosts = scoped.read(patchClashConfigProvider).hosts;
      expect(await setupAction.applyProfile(force: true), isTrue);
      expect(shownGroups(), ['Proxy']);

      rejecting = true;
      setHosts({'example.com': 'not-an-address'});
      expect(await setupAction.applyProfile(), isFalse);
      expect(shownGroups(), isEmpty);

      rejecting = false;
      setHosts(originalHosts);
      expect(await setupAction.applyProfile(), isTrue);
      verify(() => core.setupConfig(any())).called(3);
      expect(shownGroups(), ['Proxy']);
    });

    test('a profile file leaves its bulk sections in the Core and records '
        'what the Core was handed', () async {
      final profile = Profile.normal(label: 'p');
      final core = _MockCoreHandlerInterface();
      var digest = 'first';
      when(() => core.getProfileBase(any())).thenAnswer(
        (_) async => ProfileBase(
          config: const {'mixed-port': 1},
          digest: digest,
          matchRules: const ['MATCH,DIRECT', 'MATCH,Proxy'],
          proxies: 3,
          proxyGroups: 2,
          rules: 5,
        ),
      );
      final pushed = <SetupParams>[];
      when(() => core.setupConfig(any())).thenAnswer((invocation) async {
        pushed.add(invocation.positionalArguments.single as SetupParams);
        return '';
      });
      final configFile = File(await appPath.configFilePath);
      await configFile.writeAsString('previous');
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupStateProvider.overrideWith(
            (_, profileId) => nullProfileSetupState.copyWith(
              profileId: profileId,
              addedRules: [Rule.parse('DOMAIN,added.test,MATCH')],
            ),
          ),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      final setupAction = scoped.read(setupActionProvider.notifier);
      addTearDown(() => globalState.lastConfigCounts = null);

      expect(await setupAction.applyProfile(force: true), isTrue);

      final base = pushed.single.base!;
      expect(base.path, await appPath.getProfilePath(profile.id.toString()));
      final overlay = loadYaml(base.overlay) as YamlMap;
      expect(overlay['rules'], ['DOMAIN,added.test,Proxy']);
      expect(overlay['mixed-port'], isNot(1));
      expect(await configFile.readAsString(), 'previous');
      expect(globalState.lastConfigCounts, (groups: 2, proxies: 3, rules: 6));
      expect(scoped.read(appliedConfigCountsProvider), (
        groups: 2,
        proxies: 3,
        rules: 6,
      ));
      expect(
        scoped.read(appliedConfigCountsProvider.notifier).allowsFileFallback,
        isFalse,
      );

      await setupAction.applyProfile();
      expect(pushed, hasLength(1));

      digest = 'second';
      await setupAction.applyProfile();
      expect(pushed, hasLength(2));

      when(() => core.setupConfig(any())).thenAnswer((_) async => 'rejected');
      digest = 'third';
      expect(await setupAction.applyProfile(), isFalse);
      expect(globalState.lastConfigCounts, (groups: 0, proxies: 0, rules: 0));
      expect(scoped.read(appliedConfigCountsProvider), (
        groups: 0,
        proxies: 0,
        rules: 0,
      ));
    });

    test('the preview shows the config the Core merges', () async {
      final profile = Profile.normal(label: 'p');
      final core = _MockCoreHandlerInterface();
      when(
        () => core.getProfileBase(any()),
      ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
      final built = File(
        join(await appPath.homeDirPath, coreSpillDirectoryName, 'p.yaml'),
      );
      when(() => core.buildProfile(any())).thenAnswer((_) async {
        await built.create(recursive: true);
        await built.writeAsString('proxies: []\n');
        return built.path;
      });
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          setupStateProvider.overrideWith(
            (_, profileId) =>
                nullProfileSetupState.copyWith(profileId: profileId),
          ),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);

      final yaml = await scoped
          .read(setupActionProvider.notifier)
          .getProfileWithId(profile.id);

      verifyNever(() => core.getConfig(any()));
      expect(yaml, 'proxies: []\n');
      expect(built.existsSync(), isFalse);
    });

    test(
      'the extend page reads only the outbounds of a profile file',
      () async {
        final profile = Profile.normal(label: 'p');
        final core = _MockCoreHandlerInterface();
        when(() => core.getProfileOutbounds(any())).thenAnswer(
          (_) async => {
            'proxies': [
              {'name': 'a', 'type': 'ss'},
            ],
            'proxy-groups': [
              {'name': 'g', 'type': 'select'},
            ],
          },
        );
        final scoped = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          ],
        );
        addTearDown(scoped.dispose);

        final config = await scoped.read(
          clashConfigProvider(profile.id).future,
        );

        verifyNever(() => core.getConfig(any()));
        expect(
          {
            for (final proxy in config.proxies) proxy.name: proxy.type,
            for (final group in config.proxyGroups) group.name: group.type,
          },
          {'a': 'ss', 'g': GroupType.Selector},
        );
      },
    );

    test(
      'a start applies the profile again only once its inputs changed',
      () async {
        final profile = Profile.normal(label: 'p');
        final core = _MockCoreHandlerInterface();
        when(
          () => core.getProfileBase(any()),
        ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
        when(() => core.setupConfig(any())).thenAnswer((_) async => '');
        when(() => core.startListener()).thenAnswer((_) async => true);
        when(() => core.stopListener()).thenAnswer((_) async => true);
        final scoped = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            setupStateProvider.overrideWith(
              (_, profileId) =>
                  nullProfileSetupState.copyWith(profileId: profileId),
            ),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            commonActionProvider.overrideWith(TestCommonAction.new),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);
        scoped.read(initProvider.notifier).value = true;
        final setupAction = scoped.read(setupActionProvider.notifier);
        await setupAction.applyProfile(force: true);
        verify(() => core.setupConfig(any())).called(1);

        await setupAction.setRunning(true);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        verifyNever(() => core.setupConfig(any()));

        await setupAction.setRunning(false);
        scoped.read(appSettingProvider.notifier).value = scoped
            .read(appSettingProvider)
            .copyWith(testUrl: 'https://example.com/204');
        await setupAction.setRunning(true);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        verify(() => core.setupConfig(any())).called(1);
        await setupAction.setRunning(false);
      },
    );

    for (final scripted in [false, true]) {
      test(
        'real custom SQL HTTP cold setup binds SQL identity with identity script=$scripted',
        () async {
          final profile = Profile.custom(label: 'SQL HTTP cold');
          final script = Script.create(label: 'identity');
          await script.save('function main(config) { return config; }');
          final previousEvaluator = scriptEvaluator;
          var evaluations = 0;
          scriptEvaluator =
              ({required String script, required String config}) async {
                expect(script, 'function main(config) { return config; }');
                evaluations++;
                return config;
              };
          final core = _MockCoreHandlerInterface();
          late SetupState state;
          SetupRecord? applied;
          when(() => core.setupConfig(any())).thenAnswer((call) async {
            applied = (call.positionalArguments.single as SetupParams).applied;
            return '';
          });
          when(
            () => core.getAppliedSetup(),
          ).thenAnswer((_) async => AppliedSetup(init: true, applied: applied));
          final scoped = ProviderContainer(
            overrides: [
              profilesProvider.overrideWith(() => TestProfiles([profile])),
              currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
              setupStateProvider.overrideWith((_, _) => state),
              coreHandlerProvider.overrideWithValue(
                CoreController.scoped(core),
              ),
              setupActionProvider.overrideWith(SetupAction.new),
            ],
          );
          final setup = scoped.read(setupActionProvider.notifier);
          const url = 'https://example.invalid/sql-http.txt';
          const definition = {
            'type': 'http',
            'url': url,
            'format': 'text',
            'behavior': 'domain',
            'interval': 3600,
            'header': {
              'Authorization': ['sql-fixture'],
            },
          };
          Future<({String path, File raw})> cold(
            int sourceId,
            String body, {
            bool preview = false,
          }) async {
            final provider = ClashProvider(
              id: sourceId,
              label: 'SqlHttp',
              url: url,
              behavior: RuleProviderBehavior.domain,
              format: RuleProviderFormat.text,
              sourceDefinition: definition,
            );
            await setup.withProviderSourceWrite(() async {
              await sql.database.clashProviders.put(provider.toCompanion());
              final raw = File(await provider.path);
              await raw.parent.create(recursive: true);
              await raw.writeAsString(body);
              // Existing validated compiled output is a fixture for prepare's
              // no-recompile branch; this regression consumes the HTTP text raw.
              await File(
                await provider.compiledPath,
              ).writeAsString('existing Core MRS fixture');
            });
            state = nullProfileSetupState.copyWith(
              profileId: profile.id,
              profileType: ProfileType.custom,
              extendType: scripted ? ExtendType.script : ExtendType.standard,
              script: scripted ? script : null,
              overrides: ProfileOverrides(applyExtensionToCustom: scripted),
              rules: [Rule.parse('RULE-SET,SqlHttp,DIRECT', id: 9191)],
              clashProviders: [provider],
            );
            scoped.invalidate(setupStateProvider(profile.id));
            if (preview) {
              final yaml = await setup.getProfileWithId(profile.id);
              final projected = sqlRuleRuntimePathsFromYaml(yaml)['SqlHttp'];
              expect(projected, isNotNull);
              expect(await File(projected!).exists(), isFalse);
            }
            expect(await setup.applyProfile(), isTrue);
            final yaml = await File(
              await appPath.configFilePath,
            ).readAsString();
            final actual =
                (loadYaml(yaml) as YamlMap)['rule-providers']['SqlHttp'];
            expect(actual['url'], url);
            expect(actual['format'], 'text');
            expect(actual['behavior'], 'domain');
            expect(actual['interval'], 3600);
            expect(actual['header']['Authorization'], ['sql-fixture']);
            final path = actual['path'] as String;
            expect(path, isNot(await provider.path));
            expect(await File(path).readAsString(), body);
            return (path: path, raw: File(await provider.path));
          }

          try {
            final first = await cold(9111, 'first.example\n', preview: true);
            verify(() => core.setupConfig(any())).called(1);
            await File(first.path).writeAsString('active Core cache\n');
            expect(await setup.applyProfile(), isTrue);
            verifyNever(() => core.setupConfig(any()));
            expect(
              sqlRuleRuntimePathsFromYaml(
                await File(await appPath.configFilePath).readAsString(),
              )['SqlHttp'],
              first.path,
            );
            final revised = await cold(9111, 'revised.example\n');
            final replaced = await cold(9112, 'replacement.example\n');
            verify(() => core.setupConfig(any())).called(2);
            expect(revised.path, isNot(first.path));
            expect(replaced.path, isNot(revised.path));
            expect(
              await File(first.path).readAsString(),
              'active Core cache\n',
            );
            expect(await revised.raw.readAsString(), 'revised.example\n');
            expect(evaluations, scripted ? 5 : 0);
          } finally {
            scriptEvaluator = previousEvaluator;
            scoped.dispose();
          }
        },
      );
    }

    test('a custom profile declares only the proxies and providers it names, '
        'without a profile file', () async {
      final profile = Profile.custom(label: 'p');
      final core = _MockCoreHandlerInterface();
      const appProxy = CustomProxy(
        id: 11,
        definition: {'name': 'mine', 'type': 'socks5', 'server': '::1'},
      );
      const unusedProxy = CustomProxy(
        id: 15,
        definition: {'name': 'spare', 'type': 'socks5', 'server': '::1'},
      );
      const appRule = ClashProvider(
        id: 12,
        label: 'appRules',
        url: 'https://example.com/r.yaml',
        behavior: RuleProviderBehavior.domain,
        format: RuleProviderFormat.yaml,
      );
      final compiled = File(await appRule.compiledPath)
        ..createSync(recursive: true);
      addTearDown(compiled.deleteSync);
      const unusedRule = ClashProvider(
        id: 13,
        label: 'unused',
        url: 'https://example.com/u.yaml',
      );
      const localRule = ClashProvider(
        id: 14,
        label: 'localRules',
        behavior: RuleProviderBehavior.classical,
        format: RuleProviderFormat.yaml,
      );
      const nestedRule = ClashProvider(
        id: 16,
        label: 'nestedRules',
        behavior: RuleProviderBehavior.classical,
        format: RuleProviderFormat.yaml,
      );
      for (final item in [appRule, localRule, nestedRule]) {
        await sql.database.clashProviders.put(item.toCompanion());
        final raw = File(await item.path);
        await raw.parent.create(recursive: true);
        await raw.writeAsString('payload:\n  - example.invalid\n');
      }
      final setupState = nullProfileSetupState.copyWith(
        profileId: profile.id,
        profileType: ProfileType.custom,
        proxyGroups: [
          const ProxyGroup(
            id: 1,
            name: 'g',
            type: GroupType.Selector,
            proxies: ['mine'],
            use: ['sub'],
          ),
        ],
        rules: [
          Rule.parse('RULE-SET,appRules,DIRECT', id: 2),
          Rule.parse('RULE-SET,localRules,DIRECT', id: 3),
          Rule.parse(
            'AND,((RULE-SET,nestedRules),(NETWORK,UDP)),REJECT',
            id: 4,
          ),
        ],
        clashProviders: const [appRule, unusedRule, localRule, nestedRule],
        profileProviders: const {'sub': 42},
        appProxies: const [appProxy, unusedProxy],
      );
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);

      final res = await scoped
          .read(setupActionProvider.notifier)
          .getProfile(
            setupState: setupState,
            patchConfig: const PatchClashConfig(),
          );
      final config = loadYaml(res.yaml) as YamlMap;
      final proxyProviders = config['proxy-providers'] as YamlMap;

      verifyNever(() => core.getConfig(any()));
      expect(proxyProviders.keys, {'sub'});
      expect((config['proxies'] as YamlList).single['name'], 'mine');
      expect(proxyProviders['sub']['type'], 'file');
      expect(proxyProviders['sub']['path'], await appPath.getProfilePath('42'));
      expect((config['proxy-groups'] as YamlList).single['name'], 'g');
      expect(config['rules'], [
        'RULE-SET,appRules,DIRECT',
        'RULE-SET,localRules,DIRECT',
        'AND,((RULE-SET,nestedRules),(NETWORK,UDP)),REJECT',
      ]);
      expect(config['rule-providers'].containsKey('nestedRules'), isTrue);
      final remote = config['rule-providers']['appRules'] as YamlMap;
      expect(remote['type'], 'file');
      expect(remote.containsKey('url'), isFalse);
      expect(remote['behavior'], 'domain');
      expect(remote['format'], 'mrs');
      expect(remote['path'], compiled.path);
      expect(config['rule-providers'].containsKey('unused'), isFalse);
      final local = config['rule-providers']['localRules'] as YamlMap;
      expect(local['type'], 'file');
      expect(local.containsKey('url'), isFalse);
      expect(
        local['path'],
        await appPath.getProviderCachePath(localRule.fileName),
      );
    });

    for (final behavior in [
      RuleProviderBehavior.domain,
      RuleProviderBehavior.ipcidr,
    ]) {
      for (final format in [RuleProviderFormat.yaml, RuleProviderFormat.text]) {
        test('local imported ${behavior.name}/${format.name} provider keeps '
            'the readable owned source through the real resolver', () async {
          final profile = Profile.custom(label: 'local imported');
          final provider = ClashProvider(
            id: 300 + behavior.index * 10 + format.index,
            label: 'local-${behavior.name}-${format.name}',
            behavior: behavior,
            format: format,
            sourceDefinition: {
              'type': 'file',
              'path': '../../../../untrusted-rules',
              'behavior': behavior.name,
              'format': format.name,
            },
          );
          final content = behavior == RuleProviderBehavior.domain
              ? '+.example.invalid'
              : '192.0.2.0/24';
          final body = format == RuleProviderFormat.yaml
              ? 'payload:\n  - $content\n'
              : '$content\n';
          final sourcePath = await provider.path;
          final source = File(sourcePath)
            ..createSync(recursive: true)
            ..writeAsStringSync(body);
          addTearDown(source.deleteSync);
          expect(provider.isCompiled('mihomo'), isTrue);
          expect(await provider.corePath('mihomo'), '$sourcePath.mrs');
          final core = _MockCoreHandlerInterface();
          await sql.database.clashProviders.put(provider.toCompanion());
          when(() => core.compileRuleSet(any(), url: '')).thenAnswer((
            call,
          ) async {
            final name = call.positionalArguments.single as String;
            final stage = await appPath.getProviderCachePath(name);
            expect(await File(stage).readAsString(), body);
            await File('${stage}.mrs').writeAsString('Core output fixture');
            return (behavior: behavior, format: format);
          });
          final scoped = ProviderContainer(
            overrides: [
              coreHandlerProvider.overrideWithValue(
                CoreController.scoped(core),
              ),
              setupActionProvider.overrideWith(SetupAction.new),
            ],
          );
          addTearDown(scoped.dispose);
          final setupState = nullProfileSetupState.copyWith(
            profileId: profile.id,
            profileType: ProfileType.custom,
            rules: [Rule.parse('RULE-SET,${provider.label},DIRECT', id: 303)],
            clashProviders: [provider],
          );
          final result = await scoped
              .read(setupActionProvider.notifier)
              .getProfile(
                setupState: setupState,
                patchConfig: const PatchClashConfig(),
              );
          final definition =
              (loadYaml(result.yaml)
                  as YamlMap)['rule-providers'][provider.label];
          expect(definition['type'], 'file');
          expect(definition['path'], sourcePath);
          expect(definition['format'], format.name);
          expect(definition['behavior'], behavior.name);
          expect(definition.containsKey('url'), isFalse);
          expect(File(definition['path'] as String).readAsStringSync(), body);
          verify(() => core.compileRuleSet(any(), url: '')).called(1);
        });
      }
    }

    test('a provider a custom profile names carries its options', () async {
      final profile = Profile.custom(label: 'p');
      final core = _MockCoreHandlerInterface();
      final setupState = nullProfileSetupState.copyWith(
        profileId: profile.id,
        profileType: ProfileType.custom,
        proxyGroups: [
          const ProxyGroup(
            id: 1,
            name: 'g',
            type: GroupType.Selector,
            use: ['sub', 'plain'],
          ),
        ],
        profileProviders: const {'sub': 42, 'plain': 43},
        overrides: const ProfileOverrides(
          proxyProviders: {
            'sub': ProxyProviderOptions(
              healthCheck: ProviderHealthCheck(interval: 600),
              filter: 'HK',
              excludeFilter: 'expire',
            ),
          },
        ),
      );
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);

      final res = await scoped
          .read(setupActionProvider.notifier)
          .getProfile(
            setupState: setupState,
            patchConfig: const PatchClashConfig(),
          );
      final providers = (loadYaml(res.yaml) as YamlMap)['proxy-providers'];

      expect(providers['sub']['filter'], 'HK');
      expect(providers['sub']['exclude-filter'], 'expire');
      expect(providers['sub']['health-check'], {
        'enable': true,
        'url': defaultTestUrl,
        'interval': 600,
      });
      expect(providers['sub']['type'], 'file');
      expect((providers['plain'] as YamlMap).keys, {'type', 'path'});
    });

    test('a custom profile group taking in every proxy or provider declares '
        'none the profile does not name', () async {
      final profile = Profile.custom(label: 'p');
      final core = _MockCoreHandlerInterface();
      final setupState = nullProfileSetupState.copyWith(
        profileId: profile.id,
        profileType: ProfileType.custom,
        proxyGroups: [
          const ProxyGroup(
            id: 1,
            name: 'g',
            type: GroupType.Selector,
            filter: 'HK',
            includeAllProxies: true,
            includeAllProviders: true,
          ),
          const ProxyGroup(
            id: 2,
            name: 'h',
            type: GroupType.Selector,
            proxies: ['mine'],
            use: ['sub'],
          ),
        ],
        profileProviders: const {'sub': 42, 'plain': 43},
        appProxies: const [
          CustomProxy(id: 11, definition: {'name': 'mine', 'type': 'direct'}),
          CustomProxy(id: 15, definition: {'name': 'spare', 'type': 'direct'}),
        ],
      );
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);

      final res = await scoped
          .read(setupActionProvider.notifier)
          .getProfile(
            setupState: setupState,
            patchConfig: const PatchClashConfig(),
          );
      final config = loadYaml(res.yaml) as YamlMap;

      expect((config['proxy-providers'] as YamlMap).keys, {'sub'});
      expect([for (final proxy in config['proxies']) proxy['name']], ['mine']);
      final group = (config['proxy-groups'] as YamlList).first as YamlMap;
      expect(group['include-all-proxies'], isTrue);
      expect(group['include-all-providers'], isTrue);
    });

    test('only a subscription profile runs its script extension', () async {
      final engine = scriptEvaluator;
      addTearDown(() => scriptEvaluator = engine);
      final evaluated = <String>[];
      scriptEvaluator =
          ({required String script, required String config}) async {
            evaluated.add(config);
            return config;
          };
      final script = await Script(
        id: 77,
        label: 'script',
        lastUpdateTime: DateTime(2026),
      ).save('const main = (config) => config;');
      final core = _MockCoreHandlerInterface();
      final input = File(
        join(await appPath.homeDirPath, coreSpillDirectoryName, 'input.json'),
      );
      when(() => core.getConfig(any())).thenAnswer((_) async {
        await input.create(recursive: true);
        await input.writeAsString('{"mode":"rule"}');
        return input.path;
      });
      final scoped = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(SetupAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      Future<void> build(ProfileType type) => scoped
          .read(setupActionProvider.notifier)
          .getProfile(
            setupState: nullProfileSetupState.copyWith(
              profileId: 5,
              profileType: type,
              extendType: ExtendType.script,
              script: script,
            ),
            patchConfig: const PatchClashConfig(),
          );

      await build(ProfileType.custom);
      expect(evaluated, isEmpty);
      verifyNever(() => core.getConfig(any()));

      await build(ProfileType.file);
      expect(evaluated, ['{"mode":"rule"}']);
      verify(() => core.getConfig(any())).called(1);
      expect(input.existsSync(), isFalse);
    });

    test(
      'confirmed application preserves the original native failure',
      () async {
        final core = _MockCoreHandlerInterface();
        final failure = StateError('native source rejected');
        when(() => core.setupConfig(any())).thenThrow(failure);
        final scoped = ProviderContainer(
          overrides: [
            currentProfileProvider.overrideWithValue(null),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);
        await expectLater(
          scoped
              .read(setupActionProvider.notifier)
              .applyProfileConfirmed(force: true),
          throwsA(same(failure)),
        );
        verify(() => core.setupConfig(any())).called(1);
      },
    );

    test(
      'confirmed same-YAML application rejects an unacknowledged metadata refresh',
      () async {
        final core = _MockCoreHandlerInterface();
        when(() => core.setupConfig(any())).thenAnswer((_) async => '');
        when(
          () => core.refreshAppliedSetup(any()),
        ).thenAnswer((_) async => false);
        when(
          core.getProxies,
        ).thenAnswer((_) async => const ProxiesData(proxies: {}, all: []));
        when(core.getExternalProviders).thenAnswer((_) async => []);
        final scoped = ProviderContainer(
          overrides: [
            currentProfileProvider.overrideWithValue(null),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);
        final setup = scoped.read(setupActionProvider.notifier);
        expect(await setup.applyProfileConfirmed(force: true), isTrue);
        scoped
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(testUrl: 'https://new.test/204'));
        expect(await setup.applyProfileConfirmed(), isFalse);
        verify(() => core.setupConfig(any())).called(1);
        verify(() => core.refreshAppliedSetup(any())).called(1);
      },
    );

    for (final supersede in [false, true]) {
      test(
        'confirmed application requires a current applied receipt, supersede=$supersede',
        () async {
          final core = _MockCoreHandlerInterface();
          var current = true;
          when(() => core.setupConfig(any())).thenAnswer((_) async {
            if (supersede) current = false;
            return '';
          });
          when(
            core.getProxies,
          ).thenAnswer((_) async => const ProxiesData(proxies: {}, all: []));
          when(core.getExternalProviders).thenAnswer((_) async => []);
          final scoped = ProviderContainer(
            overrides: [
              currentProfileProvider.overrideWithValue(null),
              setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
              coreHandlerProvider.overrideWithValue(
                CoreController.scoped(core),
              ),
              setupActionProvider.overrideWith(SetupAction.new),
            ],
          );
          addTearDown(scoped.dispose);
          final result = await scoped
              .read(setupActionProvider.notifier)
              .applyProfileConfirmed(force: true, isCurrent: () => current);
          expect(result, !supersede);
          verify(() => core.setupConfig(any())).called(1);
          if (supersede) expect(globalState.lastConfigMd5, isNull);
        },
      );
    }

    test(
      'a rejected setupConfig without a handoff reports failure, not success',
      () async {
        final core = _MockCoreHandlerInterface();
        when(() => core.setupConfig(any())).thenThrow(StateError('rejected'));
        final scoped = ProviderContainer(
          overrides: [
            currentProfileProvider.overrideWithValue(null),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(SetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);

        final succeeded = await scoped
            .read(setupActionProvider.notifier)
            .applyProfile(force: true);

        expect(succeeded, isFalse);
        verify(() => core.setupConfig(any())).called(1);
      },
    );

    test(
      'a listener handoff failure during initialize rolls back running',
      () async {
        final core = _MockCoreHandlerInterface();
        when(() => core.setupConfig(any())).thenAnswer((_) async => '');
        final scoped = ProviderContainer(
          overrides: [
            currentProfileProvider.overrideWithValue(null),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(
              _ListenerHandoffFailureSetupAction.new,
            ),
          ],
        );
        addTearDown(scoped.dispose);
        final handoffAction =
            scoped.read(setupActionProvider.notifier)
                as _ListenerHandoffFailureSetupAction;

        await handoffAction.setRunning(true, initialize: true);

        expect(handoffAction.coreRunningCalls, [true, false]);
        expect(scoped.read(runTimeProvider), isNull);
        verify(() => core.setupConfig(any())).called(1);
      },
    );

    test(
      'a non-empty setupConfig message during initialize rolls back running',
      () async {
        final core = _MockCoreHandlerInterface();
        when(
          () => core.setupConfig(any()),
        ).thenAnswer((_) async => 'config rejected');
        final scoped = ProviderContainer(
          overrides: [
            currentProfileProvider.overrideWithValue(null),
            setupStateProvider.overrideWith((_, _) => nullProfileSetupState),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(_MessageFailureSetupAction.new),
          ],
        );
        addTearDown(scoped.dispose);
        final messageAction =
            scoped.read(setupActionProvider.notifier)
                as _MessageFailureSetupAction;

        await messageAction.setRunning(true, initialize: true);

        expect(messageAction.coreRunningCalls, [true, false]);
        expect(scoped.read(runTimeProvider), isNull);
        verify(() => core.setupConfig(any())).called(1);
      },
    );
  });

  group('reattach', () {
    late Directory tempDir;
    late Profile profile;
    late SetupState setupState;
    late _MockCoreHandlerInterface core;
    late List<SetupParams> pushed;
    AppliedSetup? applied;
    Completer<void>? setupStateGate;

    const runningOptions = VpnOptions(
      enable: true,
      port: 7890,
      ipv6: false,
      dnsHijacking: false,
      accessControlProps: AccessControlProps(),
      allowBypass: false,
      systemProxy: true,
      bypassDomain: [],
      stack: 'gvisor',
    );
    final hour = const Duration(hours: 1).inMilliseconds;
    ServiceRunTime serviceRun() => (
      parked: false,
      startedAt: DateTime.now().subtract(const Duration(hours: 1)),
      vpnOptions: runningOptions,
    );

    setUpAll(() async {
      tempDir = Directory.systemTemp.createTempSync('reattach_test');
      await useAppPaths(tempDir);
      sql.database = sql.Database(
        NativeDatabase(File(join(tempDir.path, 'database.sqlite'))),
      );
      await AppLocalizations.load(const Locale('en'));
      globalState.packageInfo = PackageInfo(
        appName: 'FlClash',
        packageName: 'com.follow.clash',
        version: '0.0.0',
        buildNumber: '0',
      );
    });

    tearDownAll(() async {
      await sql.database.close();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    setUp(() {
      profile = Profile.normal(label: 'p');
      setupState = SetupState(
        profileId: profile.id,
        profileLastUpdateDate: null,
        profileType: ProfileType.file,
        extendType: ExtendType.standard,
        rules: const [],
        proxyGroups: const [],
        addedRules: const [],
        script: null,
        overrides: const ProfileOverrides(),
      );
      core = _MockCoreHandlerInterface();
      pushed = [];
      applied = null;
      setupStateGate = null;
      when(
        () => core.getProfileBase(any()),
      ).thenAnswer((_) async => const ProfileBase(config: {}, digest: 'd'));
      when(() => core.setupConfig(any())).thenAnswer((invocation) async {
        pushed.add(invocation.positionalArguments.single as SetupParams);
        return '';
      });
      when(() => core.updateConfig(any())).thenAnswer((_) async => '');
      when(() => core.getExternalProviders()).thenAnswer((_) async => []);
      when(
        () => core.getProxies(),
      ).thenAnswer((_) async => const ProxiesData(proxies: {}, all: []));
      when(() => core.getAppliedSetup()).thenAnswer((_) async => applied);
      when(() => core.refreshAppliedSetup(any())).thenAnswer((
        invocation,
      ) async {
        final params = invocation.positionalArguments.single as SetupParams;
        applied = applied?.copyWith(applied: params.applied);
        return applied != null;
      });
    });

    tearDown(() {
      globalState.lastConfigMd5 = null;
      globalState.lastConfigCounts = null;
    });

    // A fresh container stands in for the engine a reopened app starts.
    ProviderContainer launch(SetupAction action) {
      final scoped = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupStateProvider.overrideWith((_, _) async {
            await setupStateGate?.future;
            return setupState;
          }),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          setupActionProvider.overrideWith(() => action),
          commonActionProvider.overrideWith(TestCommonAction.new),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.listen(patchClashConfigProvider, (_, _) {});
      scoped.listen(appSettingProvider, (_, _) {});
      globalState.container = scoped;
      globalState.needInitStatus = true;
      globalState.lastConfigMd5 = null;
      globalState.lastConfigCounts = null;
      scoped.read(setupActionProvider.notifier);
      return scoped;
    }

    Future<SetupRecord> pushedByAnEarlierEngine() async {
      final earlier = launch(_ReattachSetupAction());
      expect(
        await earlier
            .read(setupActionProvider.notifier)
            .applyProfile(force: true),
        isTrue,
      );
      final record = pushed.single.applied!;
      pushed.clear();
      clearInteractions(core);
      return record;
    }

    void enableAutoRun(ProviderContainer scoped) {
      scoped
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(autoRun: true));
    }

    test('the same inputs take over the running config unpushed', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, running: true, applied: record);
      final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
      final scoped = launch(action);

      await action.initStatus();

      expect(pushed, isEmpty);
      verifyNever(() => core.getProfileBase(any()));
      expect(action.listenerCalls, ['adopt']);
      expect(scoped.read(isStartProvider), isTrue);
      expect(scoped.read(runTimeProvider), greaterThanOrEqualTo(hour));
      expect(scoped.read(runningVpnOptionsProvider), runningOptions);
      expect(globalState.lastConfigMd5, record.yamlMd5);
      expect(globalState.lastConfigCounts, (groups: 0, proxies: 0, rules: 0));
      expect(globalState.needInitStatus, isFalse);
      verify(() => core.updateConfig(any())).called(1);
    });

    test('changed inputs rebuild but push only a YAML that moved', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, applied: record);
      setupState = setupState.copyWith(profileLastUpdateDate: 1);
      final action = _ReattachSetupAction();
      launch(action);

      await action.initStatus();

      verify(() => core.getProfileBase(any())).called(1);
      expect(pushed, isEmpty);
      verify(() => core.getExternalProviders()).called(greaterThan(0));
    });

    test(
      'inputs that moved without the YAML are recorded for the next reopen',
      () async {
        final record = await pushedByAnEarlierEngine();
        applied = AppliedSetup(init: true, applied: record);
        setupState = setupState.copyWith(profileLastUpdateDate: 1);
        final refreshing = _ReattachSetupAction();
        launch(refreshing);
        await refreshing.initStatus();
        expect(applied?.applied?.digest, isNot(record.digest));
        expect(applied?.applied?.yamlMd5, record.yamlMd5);
        clearInteractions(core);

        final action = _ReattachSetupAction();
        launch(action);
        await action.initStatus();

        verifyNever(() => core.getProfileBase(any()));
        verifyNever(() => core.refreshAppliedSetup(any()));
        expect(pushed, isEmpty);
      },
    );

    test('a YAML that moved is pushed with the record of its inputs', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, applied: record);
      final action = _ReattachSetupAction();
      final scoped = launch(action);
      scoped
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(hosts: {'a.test': '1.1.1.1'}));

      await action.initStatus();

      expect(pushed, hasLength(1));
      expect(pushed.single.applied?.digest, isNot(record.digest));
      expect(pushed.single.applied?.yamlMd5, isNot(record.yamlMd5));
    });

    test(
      'a Core with no applied config is pushed the profile anyway',
      () async {
        final record = await pushedByAnEarlierEngine();
        applied = const AppliedSetup(init: true);
        final action = _ReattachSetupAction();
        launch(action);
        globalState.lastConfigMd5 = record.yamlMd5;

        await action.initStatus();

        expect(pushed, hasLength(1));
        verifyNever(() => core.updateConfig(any()));
      },
    );

    test('autoRun starts a stopped service over the same inputs', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, applied: record);
      final action = _ReattachSetupAction();
      final scoped = launch(action);
      enableAutoRun(scoped);

      await action.initStatus();

      expect(pushed, isEmpty);
      expect(action.listenerCalls, ['start']);
      expect(scoped.read(isStartProvider), isTrue);
    });

    test(
      'autoRun starts a stopped service when the rebuild skips the push',
      () async {
        final record = await pushedByAnEarlierEngine();
        applied = AppliedSetup(init: true, applied: record);
        setupState = setupState.copyWith(profileLastUpdateDate: 1);
        final action = _ReattachSetupAction();
        final scoped = launch(action);
        enableAutoRun(scoped);

        await action.initStatus();

        verify(() => core.getProfileBase(any())).called(1);
        expect(pushed, isEmpty);
        expect(action.listenerCalls, ['start']);
        expect(scoped.read(isStartProvider), isTrue);
      },
    );

    test('a restart after taking over does not reload the Core', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, running: true, applied: record);
      final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
      final scoped = launch(action);
      await action.initStatus();
      scoped.read(initProvider.notifier).value = true;

      await action.restartVpn();
      await Future<void>.delayed(const Duration(milliseconds: 800));

      expect(action.listenerCalls, ['adopt', 'stop', 'start']);
      verifyNever(() => core.getProfileBase(any()));
      expect(pushed, isEmpty);
    });

    test(
      'switching profiles after taking over still reloads the Core',
      () async {
        final record = await pushedByAnEarlierEngine();
        applied = AppliedSetup(init: true, running: true, applied: record);
        final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
        final scoped = launch(action);
        await action.initStatus();
        scoped.read(initProvider.notifier).value = true;

        expect(await action.fullSetup(), isTrue);

        expect(pushed, hasLength(1));
      },
    );

    test('a degraded launch takes over the run but never pushes', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, running: true, applied: record);
      final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
      final scoped = launch(action);
      scoped
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(hosts: {'a.test': '1.1.1.1'}));

      await action.initStatus(degraded: true);

      expect(pushed, isEmpty);
      verifyNever(() => core.getProfileBase(any()));
      expect(action.listenerCalls, ['adopt']);
      expect(scoped.read(isStartProvider), isTrue);
    });

    test(
      'a parked receipt resumes listeners before claiming a live VPN',
      () async {
        applied = const AppliedSetup(init: true, running: true);
        final previous = serviceRun();
        final action = _ReattachSetupAction()
          ..serviceRunTime = (
            startedAt: previous.startedAt,
            vpnOptions: previous.vpnOptions,
            parked: true,
          );
        final scoped = launch(action);
        await action.initStatus(degraded: true);
        expect(action.listenerCalls, ['start']);
        expect(scoped.read(runningVpnOptionsProvider), runningOptions);
        expect(scoped.read(runTimeProvider), greaterThanOrEqualTo(hour));
        expect(pushed, isEmpty);
      },
    );

    test('a degraded launch takes over a run it holds no record of', () async {
      applied = const AppliedSetup(init: true, running: true);
      final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
      final scoped = launch(action);

      await action.initStatus(degraded: true);

      expect(action.listenerCalls, ['adopt']);
      expect(scoped.read(runTimeProvider), greaterThanOrEqualTo(hour));
      expect(pushed, isEmpty);
      verifyNever(() => core.getProfileBase(any()));
      expect(globalState.lastConfigMd5, isNull);
    });

    test('a degraded launch survives a run time it cannot read', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, running: true, applied: record);
      final action = _ReattachSetupAction()
        ..serviceRunTimeError = const FormatException('bypassDomain');
      launch(action);

      await action.initStatus(degraded: true);

      expect(action.listenerCalls, isEmpty);
      expect(pushed, isEmpty);
    });

    test(
      'a stop tapped on the prefilled run is not undone by autoRun',
      () async {
        final record = await pushedByAnEarlierEngine();
        applied = AppliedSetup(init: true, running: true, applied: record);
        final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
        final scoped = launch(action);
        enableAutoRun(scoped);
        await action.prefillRunTime();
        expect(scoped.read(isStartProvider), isTrue);

        await action.setRunning(false);
        await action.initStatus();

        expect(action.listenerCalls, ['stop']);
        expect(scoped.read(isStartProvider), isFalse);
        expect(pushed, isEmpty);
        expect(globalState.needInitStatus, isFalse);
      },
    );

    test(
      'a stop that lands while the run time is read stays stopped',
      () async {
        final record = await pushedByAnEarlierEngine();
        applied = AppliedSetup(init: true, running: true, applied: record);
        final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
        final scoped = launch(action);
        await action.prefillRunTime();
        final gate = action.serviceRunTimeGate = Completer<ServiceRunTime?>();

        final initializing = action.initStatus();
        await action.setRunning(false);
        gate.complete(serviceRun());
        await initializing;

        expect(action.listenerCalls, ['stop']);
        expect(scoped.read(isStartProvider), isFalse);
      },
    );

    test('a stop that lands while taking over wins', () async {
      final record = await pushedByAnEarlierEngine();
      applied = AppliedSetup(init: true, running: true, applied: record);
      final action = _ReattachSetupAction()..serviceRunTime = serviceRun();
      final scoped = launch(action);
      final gate = setupStateGate = Completer<void>();

      final reattaching = action.initStatus();
      await pumpEventQueue();
      await action.setRunning(false);
      gate.complete();
      await reattaching;

      expect(action.listenerCalls, ['stop']);
      expect(scoped.read(isStartProvider), isFalse);
    });
  });
}
