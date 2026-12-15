import 'dart:ui' show Locale;

import 'package:fl_clash/common/core_capabilities.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackerInfo _tracker({
  required String id,
  String host = '',
  String destinationIP = '1.1.1.1',
  String destinationPort = '443',
  String network = 'tcp',
  String process = 'curl',
  List<String> chains = const ['Proxy'],
  String rule = 'DOMAIN',
  String rulePayload = '',
  DateTime? start,
  int upload = 0,
  int download = 0,
}) {
  return TrackerInfo(
    id: id,
    upload: upload,
    download: download,
    start: start ?? DateTime(2026, 6, 1, 10, 0),
    metadata: Metadata(
      network: network,
      host: host,
      destinationIP: destinationIP,
      destinationPort: destinationPort,
      process: process,
    ),
    chains: chains,
    rule: rule,
    rulePayload: rulePayload,
  );
}

DnsQuery _query({
  required String domain,
  required DateTime time,
  String type = 'A',
  List<String> answers = const [],
  String upstream = '8.8.8.8',
  bool cached = false,
  String error = '',
  String rcode = '',
  DnsQueryInitiator? initiator,
}) {
  return DnsQuery(
    domain: domain,
    type: type,
    time: time,
    answers: answers,
    upstream: upstream,
    cached: cached,
    error: error,
    rcode: rcode,
    initiator: initiator,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations zh;

  setUpAll(() async {
    zh = await AppLocalizations.load(const Locale('zh', 'CN'));
  });

  test(
    'links DNS queries by host inside the window, newest first, deduped',
    () {
      final start = DateTime(2026, 6, 1, 10, 0);
      final tracker = _tracker(id: 'a', host: 'Example.com.', start: start);
      final queries = [
        _query(
          domain: 'example.com',
          time: start.subtract(const Duration(minutes: 3)),
        ),
        _query(
          domain: 'EXAMPLE.com',
          time: start.subtract(const Duration(seconds: 40)),
        ),
        _query(
          domain: 'example.com',
          time: start.subtract(const Duration(seconds: 10)),
        ),
        _query(
          domain: 'example.com',
          time: start.subtract(const Duration(seconds: 10)),
        ),
        _query(
          domain: 'unrelated.test',
          time: start.subtract(const Duration(seconds: 5)),
        ),
        _query(
          domain: 'example.com',
          time: start.add(const Duration(seconds: 5)),
        ),
      ];

      final linked = linkedDnsQueriesOf(tracker, queries);

      expect(linked, hasLength(2));
      expect(linked.map((query) => query.time), [
        start.subtract(const Duration(seconds: 10)),
        start.subtract(const Duration(seconds: 40)),
      ]);
    },
  );

  test('links an answer address when the connection has no host name', () {
    final start = DateTime(2026, 6, 1, 10, 0);
    final tracker = _tracker(
      id: 'a',
      destinationIP: '203.0.113.7',
      start: start,
    );
    final query = _query(
      domain: 'cdn.test',
      time: start.subtract(const Duration(seconds: 2)),
      answers: const ['203.0.113.7'],
    );

    expect(linkedDnsQueriesOf(tracker, [query]), [query]);
  });

  test('links a DNS query to matching connections without duplicates', () {
    final queryTime = DateTime(2026, 6, 1, 10, 0);
    final query = _query(
      domain: 'api.test',
      time: queryTime,
      answers: const ['198.51.100.5'],
    );
    final requests = [
      _tracker(
        id: 'a',
        host: 'api.test',
        start: queryTime.add(const Duration(seconds: 1)),
      ),
      _tracker(
        id: 'b',
        host: '',
        destinationIP: '198.51.100.5',
        start: queryTime.add(const Duration(seconds: 2)),
      ),
      _tracker(
        id: 'a',
        host: 'api.test',
        start: queryTime.add(const Duration(seconds: 1)),
      ),
      _tracker(
        id: 'old',
        host: 'api.test',
        start: queryTime.subtract(const Duration(minutes: 5)),
      ),
      _tracker(
        id: 'other',
        host: 'other.test',
        start: queryTime.add(const Duration(seconds: 1)),
      ),
    ];

    final related = linkedConnectionsOfQuery(query, requests);

    expect(related.map((tracker) => tracker.id), ['b', 'a']);
  });

  test('related connections merge signals and keep one row per id', () {
    final start = DateTime(2026, 6, 1, 10, 0);
    final target = _tracker(
      id: 'target',
      host: 'shared.test',
      destinationIP: '9.9.9.9',
      rule: 'DOMAIN',
      rulePayload: 'shared.test',
      chains: const ['Node', 'Group'],
      start: start,
    );
    final dns = _query(
      domain: 'shared.test',
      time: start.subtract(const Duration(seconds: 3)),
    );
    final requests = [
      target,
      _tracker(
        id: 'all',
        host: 'shared.test',
        destinationIP: '9.9.9.9',
        rule: 'DOMAIN',
        rulePayload: 'shared.test',
        chains: const ['Node', 'Group'],
        start: start.subtract(const Duration(seconds: 1)),
      ),
      _tracker(
        id: 'all',
        host: 'shared.test',
        destinationIP: '9.9.9.9',
        rule: 'DOMAIN',
        rulePayload: 'shared.test',
        chains: const ['Node', 'Group'],
        start: start.subtract(const Duration(seconds: 1)),
      ),
      _tracker(
        id: 'exit',
        host: 'other.test',
        destinationIP: '8.8.8.8',
        rule: 'MATCH',
        chains: const ['Node', 'Group'],
        start: start.subtract(const Duration(seconds: 2)),
      ),
      _tracker(
        id: 'none',
        host: 'else.test',
        destinationIP: '7.7.7.7',
        rule: 'MATCH',
        chains: const ['Direct'],
        start: start.subtract(const Duration(seconds: 4)),
      ),
    ];

    final related = relatedConnectionsOf(target, requests, dnsQueries: [dns]);

    expect(related.map((entry) => entry.trackerInfo.id), ['all', 'exit']);
    expect(related.first.reasons, [
      RelatedConnectionReason.sameHost,
      RelatedConnectionReason.sameTarget,
      RelatedConnectionReason.sameDns,
      RelatedConnectionReason.sameRule,
      RelatedConnectionReason.sameExit,
    ]);
    expect(related.last.reasons, [RelatedConnectionReason.sameExit]);
  });

  test('timeline reports linked DNS, rule, route, start and status', () {
    final start = DateTime(2026, 6, 1, 10, 0);
    final queryTime = start.subtract(const Duration(seconds: 4));
    final tracker = _tracker(
      id: 'a',
      host: 'api.test',
      destinationIP: '1.2.3.4',
      destinationPort: '8443',
      process: 'chrome',
      chains: const ['Node', 'Group'],
      rule: 'DOMAIN-SUFFIX',
      rulePayload: 'api.test',
      upload: 1024,
      download: 2048,
      start: start,
    );
    final query = _query(
      domain: 'api.test',
      time: queryTime,
      answers: const ['1.2.3.4'],
      rcode: 'NOERROR',
    );

    final events = connectionTimelineEvents(
      appLocalizations: zh,
      trackerInfo: tracker,
      dnsQueries: [query],
    );

    expect(events.map((event) => event.kind), [
      ConnectionTimelineKind.dns,
      ConnectionTimelineKind.rule,
      ConnectionTimelineKind.route,
      ConnectionTimelineKind.connection,
      ConnectionTimelineKind.status,
    ]);
    final dns = events[0];
    expect(dns.title, 'api.test');
    expect(dns.at, queryTime);
    expect(dns.notes, contains('1.2.3.4'));
    final rule = events[1];
    expect(rule.title, 'DOMAIN-SUFFIX(api.test)');
    expect(rule.at, isNull);
    expect(rule.notes, contains('→ Group → Node'));
    final route = events[2];
    expect(route.title, 'Group → Node');
    expect(route.at, isNull);
    final connection = events[3];
    expect(connection.title, 'TCP 1.2.3.4:8443');
    expect(connection.at, start);
    expect(connection.notes, contains('chrome'));
    final status = events[4];
    expect(status.title, zh.connectionRecorded);
    expect(status.at, isNull);
    expect(status.notes, contains('${zh.download} 2.0 KB'));
    expect(status.notes, contains('${zh.upload} 1.0 KB'));

    final live = connectionTimelineEvents(
      appLocalizations: zh,
      trackerInfo: tracker,
      dnsQueries: [query],
      isLive: true,
    );
    expect(live.last.title, zh.connectionActive);
  });

  test('timeline degrades cleanly when Core fields are missing', () {
    final tracker = _tracker(
      id: 'bare',
      host: '',
      destinationIP: '',
      destinationPort: '',
      network: '',
      process: '',
      chains: const [],
      rule: '',
      rulePayload: '',
      start: DateTime(2026, 6, 1, 10, 0),
    );

    final events = connectionTimelineEvents(
      appLocalizations: zh,
      trackerInfo: tracker,
      dnsQueries: const [],
    );

    expect(events.map((event) => event.kind), [
      ConnectionTimelineKind.rule,
      ConnectionTimelineKind.status,
    ]);
    expect(events.first.title, zh.connectionRuleNone);
    expect(events.first.notes, isEmpty);
    expect(events.last.title, zh.connectionRecorded);
    expect(events.last.notes, isNotEmpty);
    expect(events.every((event) => event.at == null), isTrue);
  });

  test('timeline shows no DNS event without queries or a DNS mode', () {
    final tracker = _tracker(
      id: 'a',
      host: 'api.test',
      start: DateTime(2026, 6, 1, 10, 0),
    );

    final events = connectionTimelineEvents(
      appLocalizations: zh,
      trackerInfo: tracker,
      dnsQueries: const [],
    );

    expect(
      events.where((event) => event.kind == ConnectionTimelineKind.dns),
      isEmpty,
    );
  });

  test('HTTP capture is gated off for both shipped cores', () {
    expect(CoreCapabilities.forCore('mihomo').httpCapture, isFalse);
    expect(CoreCapabilities.forCore('meow-rs').httpCapture, isFalse);
  });
}
