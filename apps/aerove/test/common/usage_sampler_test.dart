import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackerInfo _tracker({
  String id = 'connection-1',
  int upload = 0,
  int download = 0,
  DateTime? start,
  String host = '',
  String destinationIP = '',
  String process = '',
  List<String> chains = const [],
  String specialProxy = '',
}) {
  return TrackerInfo(
    id: id,
    upload: upload,
    download: download,
    start: start ?? DateTime(2026, 12, 15, 10),
    metadata: Metadata(
      host: host,
      destinationIP: destinationIP,
      process: process,
      specialProxy: specialProxy,
    ),
    chains: chains,
    rule: '',
    rulePayload: '',
  );
}

void main() {
  final at = DateTime(2026, 12, 15, 10, 30);

  group('UsageSampler baselines', () {
    test('the first sight is only a baseline', () {
      final sampler = UsageSampler();
      final connections = [
        _tracker(upload: 100, download: 200, host: 'a.test'),
      ];
      expect(sampler.observeConnections(connections, now: at), isEmpty);
      expect(sampler.trackedConnections, 1);
    });

    test('a later snapshot adds only the delta', () {
      final sampler = UsageSampler();
      final first = [_tracker(upload: 100, download: 200, host: 'a.test')];
      sampler.observeConnections(first, now: at);
      final second = [_tracker(upload: 150, download: 260, host: 'a.test')];
      final samples = sampler.observeConnections(second, now: at);
      expect(samples, hasLength(1));
      expect(samples.single.up, 50);
      expect(samples.single.down, 60);
      expect(samples.single.host, 'a.test');
      expect(samples.single.domain, 'a.test');
      expect(samplersLength(sampler), 1);
    });

    test('repeating the same snapshot never double counts', () {
      final sampler = UsageSampler();
      final first = [_tracker(upload: 100, download: 200, host: 'a.test')];
      sampler.observeConnections(first, now: at);
      final second = [_tracker(upload: 150, download: 260, host: 'a.test')];
      expect(sampler.observeConnections(second, now: at), hasLength(1));
      expect(sampler.observeConnections(second, now: at), isEmpty);
      expect(sampler.observeConnections(second, now: at), isEmpty);
    });

    test('a Core event and a snapshot share one counter', () {
      final sampler = UsageSampler();
      final first = [_tracker(upload: 10, download: 10, host: 'a.test')];
      sampler.observeConnections(first, now: at);
      final event = sampler.observeTraffic({
        'connection-1': (upload: 30, download: 40),
      }, now: at);
      expect(event, hasLength(1));
      expect(event.single.up, 20);
      expect(event.single.down, 30);
      final snapshot = [_tracker(upload: 30, download: 40, host: 'a.test')];
      expect(sampler.observeConnections(snapshot, now: at), isEmpty);
      final next = [_tracker(upload: 60, download: 90, host: 'a.test')];
      final samples = sampler.observeConnections(next, now: at);
      expect(samples.single.up, 30);
      expect(samples.single.down, 50);
    });

    test('a reused id with a new start is a new baseline', () {
      final sampler = UsageSampler();
      final first = [_tracker(upload: 100, download: 100, host: 'a.test')];
      sampler.observeConnections(first, now: at);
      final restarted = [
        _tracker(
          upload: 5,
          download: 5,
          start: DateTime(2026, 12, 15, 10, 40),
          host: 'a.test',
        ),
      ];
      expect(sampler.observeConnections(restarted, now: at), isEmpty);
      final next = [
        _tracker(
          upload: 9,
          download: 11,
          start: DateTime(2026, 12, 15, 10, 40),
          host: 'a.test',
        ),
      ];
      final samples = sampler.observeConnections(next, now: at);
      expect(samples.single.up, 4);
      expect(samples.single.down, 6);
    });

    test('a reversed counter is a new baseline, never negative', () {
      final sampler = UsageSampler();
      sampler.observeConnections([
        _tracker(upload: 100, download: 100, host: 'a.test'),
      ], now: at);
      expect(
        sampler.observeConnections([
          _tracker(upload: 10, download: 10, host: 'a.test'),
        ], now: at),
        isEmpty,
      );
      final samples = sampler.observeConnections([
        _tracker(upload: 12, download: 15, host: 'a.test'),
      ], now: at);
      expect(samples.single.up, 2);
      expect(samples.single.down, 5);
    });

    test('a delayed traffic event never rewinds the baseline', () {
      final sampler = UsageSampler();
      sampler.observeConnections([
        _tracker(upload: 200, download: 200, host: 'a.test'),
      ], now: at);
      expect(
        sampler.observeTraffic({
          'connection-1': (upload: 150, download: 150),
        }, now: at),
        isEmpty,
      );
      final samples = sampler.observeConnections([
        _tracker(upload: 220, download: 230, host: 'a.test'),
      ], now: at);
      expect(samples.single.up, 20);
      expect(samples.single.down, 30);
    });
  });

  group('UsageSampler dimensions', () {
    test('an available process, host and exit node are kept', () {
      final sampler = UsageSampler();
      final info = _tracker(
        upload: 1,
        download: 1,
        process: 'com.example.app',
        host: 'Example.COM',
        chains: const ['HK-01', 'Balance', 'Proxy'],
      );
      final dimensions = usageDimensionsOf(info);
      expect(dimensions.app, 'com.example.app');
      expect(dimensions.domain, 'example.com');
      expect(dimensions.host, 'example.com');
      expect(dimensions.node, 'HK-01');
      expect(dimensions.direct, isFalse);
      sampler.observeConnections([info], now: at);
      final samples = sampler.observeConnections([
        _tracker(
          upload: 3,
          download: 3,
          process: 'com.example.app',
          host: 'Example.COM',
          chains: const ['HK-01', 'Balance', 'Proxy'],
        ),
      ], now: at);
      expect(samples.single.app, 'com.example.app');
      expect(samples.single.domain, 'example.com');
      expect(samples.single.host, 'example.com');
      expect(samples.single.node, 'HK-01');
    });

    test('an IP destination has no fabricated domain', () {
      final ipv4 = usageDimensionsOf(
        _tracker(host: '203.0.113.7', process: 'app'),
      );
      expect(ipv4.host, '203.0.113.7');
      expect(ipv4.domain, isEmpty);

      final ipv6 = usageDimensionsOf(
        _tracker(host: '[2001:db8::1]:443', process: 'app'),
      );
      expect(ipv6.host, '2001:db8::1');
      expect(ipv6.domain, isEmpty);

      final noHost = usageDimensionsOf(_tracker(process: 'app'));
      expect(noHost.host, isEmpty);
      expect(noHost.domain, isEmpty);
    });

    test('a missing process and destination stay unknown', () {
      final dimensions = usageDimensionsOf(_tracker());
      expect(dimensions.app, isEmpty);
      expect(dimensions.domain, isEmpty);
      expect(dimensions.host, isEmpty);
      expect(dimensions.node, isEmpty);
      expect(dimensions.direct, isFalse);

      final sampler = UsageSampler();
      sampler.observeConnections([_tracker(upload: 1)], now: at);
      final samples = sampler.observeConnections([
        _tracker(upload: 2),
      ], now: at);
      expect(samples.single.app, isEmpty);
      expect(samples.single.domain, isEmpty);
      expect(samples.single.host, isEmpty);
      expect(samples.single.node, isEmpty);
      expect(samples.single.direct, isFalse);
    });

    test('a DIRECT chain keeps the direct flag and node', () {
      final dimensions = usageDimensionsOf(
        _tracker(host: 'a.test', chains: const ['DIRECT']),
      );
      expect(dimensions.direct, isTrue);
      expect(dimensions.node, 'DIRECT');
      expect(dimensions.domain, 'a.test');
    });

    test('traffic without metadata is not turned into a fake record', () {
      final sampler = UsageSampler();
      expect(
        sampler.observeTraffic({
          'missing': (upload: 10, download: 20),
        }, now: at),
        isEmpty,
      );
      expect(sampler.unattributedTrafficEvents, 1);
      expect(sampler.trackedConnections, 0);
    });

    test('idle connections are pruned after the retention window', () {
      final sampler = UsageSampler(idleRetention: const Duration(minutes: 1));
      sampler.observeConnections([_tracker(host: 'a.test')], now: at);
      expect(sampler.trackedConnections, 1);
      sampler.observeConnections([
        _tracker(id: 'other', host: 'b.test'),
      ], now: at.add(const Duration(minutes: 2)));
      expect(sampler.trackedConnections, 1);
    });
  });
}

/// Keeps the tracked map private while tests still assert its bound.
int samplersLength(UsageSampler sampler) => sampler.trackedConnections;
