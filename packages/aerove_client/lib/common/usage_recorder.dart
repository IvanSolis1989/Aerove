import 'dart:async';

import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/usage_sampler.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/usage.dart';

const usagePendingSampleLimit = 4096;

/// Owns the one sampling queue that turns live Core observations into ledger
/// batches. All entry points share a single queue, so a snapshot and a traffic
/// event for the same connection cannot double count its bytes.
/// A process death before a commit loses that pending delta; a new process has
/// no baseline for old connections and never replays bytes from the old one.
class UsageRecorder {
  UsageRecorder(
    this.database, {
    UsageSampler? sampler,
    this.pendingLimit = usagePendingSampleLimit,
  }) : sampler = sampler ?? UsageSampler();

  final UsageDatabase database;
  final UsageSampler sampler;
  final int pendingLimit;

  Future<void> _tail = Future<void>.value();
  final List<UsageSample> _pending = [];
  int? _batch;
  bool _closed = false;
  int _droppedSamples = 0;
  Object? lastError;

  bool get hasPending => _pending.isNotEmpty;
  int get droppedSamples => _droppedSamples;

  Future<void> observeConnections(Iterable<TrackerInfo> connections) {
    return _serial(() async {
      _append(sampler.observeConnections(connections));
      await _flushLocked();
    });
  }

  Future<void> observeRequest(TrackerInfo connection) {
    return _serial(() async {
      _append(sampler.observeRequest(connection));
    });
  }

  Future<void> observeTraffic(Map<String, RequestTraffic> traffic) {
    return _serial(() async {
      _append(sampler.observeTraffic(traffic));
      await _flushLocked();
    });
  }

  Future<void> flush() => _serial(_flushLocked);

  Future<void> clearPending() {
    return _serial(() async {
      _pending.clear();
      _batch = null;
    });
  }

  Future<void> close() {
    return _serial(() async {
      await _flushLocked();
      _closed = true;
    });
  }

  Future<void> _serial(Future<void> Function() operation) {
    final next = _tail.then((_) async {
      if (_closed) {
        return;
      }
      try {
        await operation();
        lastError = null;
      } catch (error) {
        lastError = error;
        commonPrint.log(
          'usage ledger write failed: ${error.runtimeType}',
          logLevel: LogLevel.warning,
        );
      }
    });
    _tail = next;
    return next;
  }

  void _append(Iterable<UsageSample> samples) {
    if (samples.isEmpty) {
      return;
    }
    _pending.addAll(samples);
    final overflow = _pending.length - pendingLimit;
    if (overflow > 0) {
      _pending.removeRange(0, overflow);
      _droppedSamples += overflow;
    }
  }

  Future<void> _flushLocked() async {
    if (_pending.isEmpty) {
      return;
    }
    final batch = _batch ??= await database.nextBatch();
    await database.ingest(batch, List<UsageSample>.of(_pending));
    _pending.clear();
    _batch = null;
  }
}
