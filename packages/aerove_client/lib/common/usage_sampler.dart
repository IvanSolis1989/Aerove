import 'dart:io';

import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/usage.dart';

/// The dimensions of one live connection.
UsageDimensions usageDimensionsOf(TrackerInfo info) {
  final metadata = info.metadata;
  final host = _hostOf(
    metadata.host.isNotEmpty ? metadata.host : metadata.destinationIP,
  );
  final domain = _domainOf(host);
  final app = _bounded(metadata.process.trim(), 512);
  var node = '';
  var direct = false;
  if (info.chains.isNotEmpty) {
    final exit = _bounded(info.chains.first.trim(), 512);
    if (exit.toUpperCase() == 'DIRECT') {
      node = 'DIRECT';
      direct = true;
    } else {
      node = exit;
    }
  } else if (metadata.specialProxy.trim().toUpperCase() == 'DIRECT') {
    node = 'DIRECT';
    direct = true;
  }
  return UsageDimensions(
    app: app,
    domain: domain,
    host: host,
    node: node,
    direct: direct,
  );
}

String _bounded(String value, int length) =>
    value.length > length ? value.substring(0, length) : value;

String _hostOf(String raw) {
  var value = raw.trim();
  if (value.isEmpty) {
    return '';
  }
  if (value.startsWith('[')) {
    final end = value.indexOf(']');
    if (end > 0) {
      value = value.substring(1, end);
    }
  } else {
    final colon = value.lastIndexOf(':');
    if (colon > 0 && value.indexOf(':') == colon) {
      value = value.substring(0, colon);
    }
  }
  value = value.toLowerCase();
  while (value.endsWith('.')) {
    value = value.substring(0, value.length - 1);
  }
  return _bounded(value, 255);
}

String _domainOf(String host) {
  if (host.isEmpty || InternetAddress.tryParse(host) != null) {
    return '';
  }
  if (!RegExp(r'[a-z]').hasMatch(host)) {
    return '';
  }
  return host;
}

class _TrackedConnection {
  _TrackedConnection({
    required this.start,
    required this.dimensions,
    required this.up,
    required this.down,
    required this.seenAt,
  });

  final DateTime start;
  final UsageDimensions dimensions;
  int up;
  int down;
  DateTime seenAt;
}

/// Turns the Core's cumulative per-connection counter into additive deltas.
///
/// The first sight of a connection is only a baseline: bytes moved before this
/// process observed it cannot be attributed to a period. A Core event and a
/// connection snapshot share the same tracked counter, so feeding both never
/// counts a byte twice.
class UsageSampler {
  UsageSampler({this.maxTracked = 4096, this.idleRetention = _retention});

  static const _retention = Duration(minutes: 15);

  final int maxTracked;
  final Duration idleRetention;
  final Map<String, _TrackedConnection> _tracked = {};

  /// Traffic events whose connection metadata was never observed. These are
  /// not turned into an all-unknown record; the connection is simply not
  /// attributed and the counter is exposed for diagnostics only.
  int unattributedTrafficEvents = 0;

  int get trackedConnections => _tracked.length;

  List<UsageSample> observeConnections(
    Iterable<TrackerInfo> connections, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final samples = <UsageSample>[];
    for (final info in connections) {
      samples.addAll(_observe(info, at, emit: true));
    }
    _prune(at);
    return samples;
  }

  List<UsageSample> observeRequest(TrackerInfo info, {DateTime? now}) {
    return _observe(info, now ?? DateTime.now(), emit: false);
  }

  List<UsageSample> observeTraffic(
    Map<String, RequestTraffic> traffic, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final samples = <UsageSample>[];
    for (final entry in traffic.entries) {
      final tracked = _tracked[entry.key];
      if (tracked == null) {
        unattributedTrafficEvents++;
        continue;
      }
      final sample = _delta(
        tracked,
        entry.value.upload,
        entry.value.download,
        at,
        allowReset: false,
      );
      if (sample != null) {
        samples.add(sample);
      }
      tracked.seenAt = at;
    }
    return samples;
  }

  List<UsageSample> _observe(
    TrackerInfo info,
    DateTime at, {
    required bool emit,
  }) {
    final id = info.id;
    if (id.isEmpty) {
      return const [];
    }
    final existing = _tracked[id];
    if (existing != null && existing.start == info.start) {
      existing.seenAt = at;
      if (!emit) {
        return const [];
      }
      final sample = _delta(existing, info.upload, info.download, at);
      return sample == null ? const [] : [sample];
    }
    if (_tracked.length >= maxTracked) {
      _evictOldest();
    }
    _tracked[id] = _TrackedConnection(
      start: info.start,
      dimensions: usageDimensionsOf(info),
      up: info.upload,
      down: info.download,
      seenAt: at,
    );
    return const [];
  }

  UsageSample? _delta(
    _TrackedConnection tracked,
    int up,
    int down,
    DateTime at, {
    bool allowReset = true,
  }) {
    final deltaUp = up - tracked.up;
    final deltaDown = down - tracked.down;
    if (deltaUp < 0 || deltaDown < 0) {
      if (!allowReset) {
        return null;
      }
      // A reused id or a Core counter reset is a new baseline.
      tracked
        ..up = up
        ..down = down;
      return null;
    }
    tracked
      ..up = up
      ..down = down;
    if (deltaUp == 0 && deltaDown == 0) {
      return null;
    }
    final dimensions = tracked.dimensions;
    return UsageSample(
      slot: at,
      app: dimensions.app,
      domain: dimensions.domain,
      host: dimensions.host,
      node: dimensions.node,
      direct: dimensions.direct,
      up: deltaUp,
      down: deltaDown,
    );
  }

  void _prune(DateTime at) {
    _tracked.removeWhere(
      (_, tracked) => at.difference(tracked.seenAt) > idleRetention,
    );
  }

  void _evictOldest() {
    String? oldest;
    DateTime? oldestAt;
    for (final entry in _tracked.entries) {
      if (oldestAt == null || entry.value.seenAt.isBefore(oldestAt)) {
        oldest = entry.key;
        oldestAt = entry.value.seenAt;
      }
    }
    if (oldest != null) {
      _tracked.remove(oldest);
    }
  }
}
