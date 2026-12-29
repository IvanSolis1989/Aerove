import 'dart:async';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/plugins/service.dart';
import 'package:aerove_concord/providers/actions/setup_run.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

final class AndroidRun with ServiceListener {
  AndroidRun(
    this._runs,
    this._ref,
    this._service, {
    required void Function() resetTraffic,
    required void Function() dropPendingApply,
  }) : _resetTraffic = resetTraffic,
       _dropPendingApply = dropPendingApply;

  final RunLedger _runs;
  final Ref _ref;
  final Service _service;
  final void Function() _resetTraffic;
  final void Function() _dropPendingApply;
  static const _foregroundRetryLimit = Duration(seconds: 8);
  static const _backgroundRetryLimit = Duration(seconds: 30);
  static const _observationRetryDelays = [
    Duration(milliseconds: 250),
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    _foregroundRetryLimit,
    _backgroundRetryLimit,
  ];
  StreamSubscription<ServiceObservation>? _subscription;
  Timer? _observationRetry;
  var _observationRetryStep = 0;
  var _observing = false;
  var _replacingObservation = false;
  var _observationUnknown = false;
  var _retryIsUrgent = false;
  int? _lastFailure;

  int get minimumSeen => _service.minimumSeen;

  int? get generation => _service.frames.generation;

  Future<void> cancel(int revision) {
    _recoverObservation();
    return _service.cancel(revision);
  }

  void observe() {
    if (_observing) return;
    _observing = true;
    _service.addListener(this);
    _service.onUncertainDelivery = () => _loseObservation(urgent: true);
    _ref.listen(appVisibleProvider, (previous, visible) {
      if (previous == false && visible) _recoverObservation();
    });
    _ref.listen(coreStatusProvider, (previous, status) {
      if (status == CoreStatus.connected && previous != status) {
        _recoverObservation();
      }
    });
    _ref.onDispose(() {
      _service.removeListener(this);
      _service.onUncertainDelivery = null;
      _observationRetry?.cancel();
      if (!_replacingObservation) unawaited(_subscription?.cancel());
    });
    unawaited(_listenForObservation());
  }

  Future<void> _listenForObservation() async {
    if (_subscription case final previous?) {
      _replacingObservation = true;
      try {
        await previous.cancel();
      } finally {
        _replacingObservation = false;
      }
    }
    if (!_ref.mounted) return;
    _subscription = _service.observe().listen(
      (value) {
        if (!_replacingObservation &&
            _observationRetry == null &&
            _acceptObservation(value)) {
          _observationUnknown = false;
          _observationRetryStep = 0;
        }
      },
      onError: (Object error) => _endObservation(),
      onDone: _endObservation,
      cancelOnError: true,
    );
  }

  void _endObservation() {
    _subscription = null;
    _loseObservation();
  }

  @override
  void onServiceStopped(int revision, [int? control]) => _recoverObservation();

  void _loseObservation({bool urgent = false}) {
    if (!_ref.mounted) return;
    if (!_observationUnknown || urgent) {
      _observationUnknown = true;
      _ref.read(androidServiceViewProvider.notifier).display(null);
    }
    _scheduleObservationRetry(urgent: urgent);
  }

  void _recoverObservation() {
    if (_observationUnknown) _scheduleObservationRetry(urgent: true);
  }

  void _scheduleObservationRetry({required bool urgent}) {
    if (!_ref.mounted ||
        _replacingObservation ||
        _observationRetry != null && (!urgent || _retryIsUrgent)) {
      return;
    }
    final delay = urgent ? Duration.zero : _passiveObservationDelay();
    if (delay == null) return;
    _observationRetry?.cancel();
    _retryIsUrgent = urgent;
    _observationRetry = Timer(delay, () {
      _observationRetry = null;
      unawaited(_listenForObservation());
    });
  }

  Duration? _passiveObservationDelay() {
    final delay = _observationRetryDelays[_observationRetryStep];
    if (delay < _backgroundRetryLimit) {
      _observationRetryStep++;
      return delay;
    }
    if (_ref.read(appVisibleProvider)) return _foregroundRetryLimit;
    final view = _ref.read(androidServiceViewProvider);
    final last = view.last;
    final idle =
        last != null &&
        last.settled &&
        !last.wanted &&
        last.run == null &&
        last.seen >= _service.minimumSeen &&
        view.animation != true &&
        _runs.latest?.running != true;
    // Only a confirmed idle service can wait indefinitely for a wake signal.
    return idle ? null : _backgroundRetryLimit;
  }

  bool _acceptObservation(ServiceObservation next) {
    if (!_ref.mounted) return false;
    final previous = _ref.read(androidServiceViewProvider).last;
    if (next.seq <= (previous?.seq ?? -1) || next.seen < _service.minimumSeen) {
      return false;
    }
    _ref.read(androidServiceViewProvider.notifier).display(next);
    if (previous?.run != next.run) {
      final runClock = _ref.read(runClockProvider.notifier);
      runClock.restoreStartTime(next.actual?.startedAt);
      runClock.setRunning(next.run != null);
    }
    if (!next.wanted && previous?.wanted == true) {
      _dropPendingApply();
    }
    final failed = next.failedOperation;
    if (next.failure != null && failed != null) {
      unawaited(
        _runs.listener.run(() async {
          if (!_ref.mounted ||
              _lastFailure == next.intent ||
              next.seen < _service.minimumSeen ||
              _ref.read(androidServiceViewProvider).last?.intent !=
                  next.intent ||
              _runs.operationOwner(failed, next.failedControl) == null) {
            return;
          }
          _lastFailure = next.intent;
          final message = [
            next.failure!.label,
            ?next.failureMessage,
          ].join('\n');
          dialogs.showBanner(message, level: BannerLevel.error);
        }),
      );
    }
    return true;
  }

  /// The command that asks, and since when the run to keep has run, in
  /// milliseconds: 0 for one yet to start, null for none.
  (int?, Future<int?>) restore(bool autoRun) {
    _recoverObservation();
    return _service.restore(autoRun: autoRun);
  }

  void claim(RunRequest run) {
    _recoverObservation();
    final (revision, taken) = _service.claimStart();
    unawaited(globalState.safeRun(() => taken));
    run.revision = revision;
  }

  ServiceClaim? take() {
    _recoverObservation();
    return _service.take();
  }

  /// Null when [run] holds no claim to take back.
  Future<bool>? rollback(RunRequest run) {
    final revision = run.revision;
    if (revision == null) return null;
    _recoverObservation();
    return _service.rollback(revision).$2;
  }

  bool canRestart(RunRequest run, VpnRestart restart) {
    final view = _ref.read(androidServiceViewProvider);
    final observed = view.last;
    return view.known &&
        observed != null &&
        observed.settled &&
        observed.seen >= _service.minimumSeen &&
        observed.wanted &&
        !observed.paused &&
        observed.owner == run.revision &&
        observed.run == restart.target.id &&
        _service.frames.generation == restart.session &&
        _ref.read(coreStatusProvider) == CoreStatus.connected &&
        !_ref.read(suspendProvider);
  }

  Future<void> send(
    RunRequest run, {
    bool policy = false,
    bool preload = false,
  }) async {
    if (!_runs.isCurrent(run)) return;
    if (!run.running) {
      if (!policy && !preload && run.revision == null) {
        _recoverObservation();
        await _service.stop().$2;
      }
      return;
    }
    if (_ref.read(suspendProvider) || policy || preload) {
      final accepted = await _runs.listener.run(() async {
        final suspended = _ref.read(suspendProvider);
        if (!_runs.isCurrent(run) ||
            !run.running ||
            _runs.observedStop(run) ||
            !suspended && _runs.preparing != null) {
          return false;
        }
        if (suspended && run.phase == DispatchPhase.paused) return false;
        if (!suspended &&
            (run.phase == DispatchPhase.start || run.phase is VpnRestart)) {
          return !policy;
        }
        if (!suspended && policy && run.phase == DispatchPhase.sent) {
          return false;
        }
        _recoverObservation();
        final (revision, taken) = suspended
            ? _service.pause(run.revision!)
            : _service.resume(run.revision!);
        if (!await taken) return false;
        if (!_runs.isCurrent(run) || !run.running) {
          if (!suspended) {
            unawaited(globalState.safeRun(() => _service.cancel(revision)));
          }
          return false;
        }
        run.revision = revision;
        run.phase = suspended ? DispatchPhase.paused : DispatchPhase.start;
        return !suspended;
      });
      if (!accepted) return;
    }
    final revision = run.revision!;
    final phase = run.phase;
    final restart = phase is VpnRestart ? phase : null;
    bool current() =>
        _runs.isCurrent(run) && run.revision == revision && run.running;
    try {
      final SharedState state;
      try {
        await _ref.read(vpnOptionsProvider.future);
        if (!current() || _runs.observedStop(run)) return;
        state = _ref.read(sharedStateProvider);
        final refused = await _service.syncState(state);
        if (refused.isNotEmpty) throw StateError(refused);
      } catch (_) {
        if (run.revision != revision) return;
        if (current() && restart == null && !_runs.observedStop(run)) {
          await _service.cancel(revision);
        }
        rethrow;
      }
      if (!current() ||
          _runs.preparing?.target == run ||
          _runs.observedStop(run)) {
        return;
      }
      if (_ref.read(suspendProvider)) return await send(run);
      if (restart != null) {
        final reply = await _runs.listener.run(() async {
          if (!current() || run.phase != restart) return null;
          run.phase = DispatchPhase.sent;
          final options = restart.target.options;
          final requested = _ref.read(vpnOptionsProvider);
          final observed = _ref.read(androidServiceViewProvider).last;
          if (!canRestart(run, restart) ||
              requested.isLoading ||
              options != state.vpnOptions?.effective ||
              options != requested.value?.effective ||
              options == observed?.actual?.options.effective) {
            return null;
          }
          return _service.restart(revision, restart.target.id);
        });
        if (reply == null &&
            preload &&
            current() &&
            run.phase == DispatchPhase.sent) {
          return await send(run, preload: true);
        }
        if (reply != null &&
            await reply.$2 &&
            current() &&
            !run.terminalConsumed) {
          _resetTraffic();
        }
      } else {
        run.phase = DispatchPhase.sent;
        _recoverObservation();
        await _service.start(revision);
      }
    } finally {
      if (restart != null && current() && run.phase == restart) {
        run.phase = DispatchPhase.sent;
      }
    }
  }
}
