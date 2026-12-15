import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/l10n_labels.dart';
import 'package:fl_clash/common/traffic_format.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/models/connection_query.dart';

const defaultDnsAssociationWindow = Duration(minutes: 2);
const dnsAssociationTolerance = Duration(seconds: 1);

String normalizeDnsHost(String host) {
  var value = host.trim().toLowerCase();
  while (value.endsWith('.')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

bool _isIpLiteral(String host) => InternetAddress.tryParse(host) != null;

bool _inDnsAssociationWindow(
  DateTime connectionStart,
  DateTime queryTime, {
  Duration window = defaultDnsAssociationWindow,
}) {
  final delta = connectionStart.difference(queryTime);
  if (delta.isNegative) {
    return delta.abs() <= dnsAssociationTolerance;
  }
  return delta <= window;
}

bool _matchesHostOrAnswer(
  TrackerInfo trackerInfo,
  DnsQuery query, {
  required String normalizedHost,
  required String destinationIp,
}) {
  if (normalizedHost.isNotEmpty &&
      normalizeDnsHost(query.domain) == normalizedHost) {
    return true;
  }
  if (destinationIp.isEmpty || !query.answers.contains(destinationIp)) {
    return false;
  }
  return normalizedHost.isEmpty || _isIpLiteral(normalizedHost);
}

String dnsQueryIdentityOf(DnsQuery query) => [
  query.time.microsecondsSinceEpoch,
  normalizeDnsHost(query.domain),
  query.type,
  query.upstream,
  query.answers.join(','),
].join('\u0000');

bool _linksDnsQuery(
  TrackerInfo trackerInfo,
  DnsQuery query, {
  Duration window = defaultDnsAssociationWindow,
}) {
  final metadata = trackerInfo.metadata;
  final normalizedHost = normalizeDnsHost(metadata.host);
  if (!_inDnsAssociationWindow(trackerInfo.start, query.time, window: window)) {
    return false;
  }
  return _matchesHostOrAnswer(
    trackerInfo,
    query,
    normalizedHost: normalizedHost,
    destinationIp: metadata.destinationIP,
  );
}

/// DNS queries the Core's log still holds that could have given [trackerInfo]
/// its address, newest first. The address match is heuristic: Core events do
/// not carry the DNS query id that resolved a connection.
List<DnsQuery> linkedDnsQueriesOf(
  TrackerInfo trackerInfo,
  List<DnsQuery> queries, {
  Duration window = defaultDnsAssociationWindow,
  int limit = 20,
}) {
  final seen = <String>{};
  final linked = <DnsQuery>[];
  for (var index = queries.length - 1; index >= 0; index--) {
    final query = queries[index];
    if (!_linksDnsQuery(trackerInfo, query, window: window)) {
      continue;
    }
    if (!seen.add(dnsQueryIdentityOf(query))) {
      continue;
    }
    linked.add(query);
    if (linked.length >= limit) {
      break;
    }
  }
  linked.sort((a, b) => b.time.compareTo(a.time));
  return List.unmodifiable(linked);
}

/// Connections in [requests] whose host or resolved address [query] names,
/// newest first. An empty [requests] or a query outside the window answers
/// with no connections instead of a guess.
List<TrackerInfo> linkedConnectionsOfQuery(
  DnsQuery query,
  List<TrackerInfo> requests, {
  Duration window = defaultDnsAssociationWindow,
  int limit = 20,
}) {
  final normalizedDomain = normalizeDnsHost(query.domain);
  final seen = <String>{};
  final linked = <TrackerInfo>[];
  for (var index = requests.length - 1; index >= 0; index--) {
    final trackerInfo = requests[index];
    if (!_inDnsAssociationWindow(
      trackerInfo.start,
      query.time,
      window: window,
    )) {
      continue;
    }
    final metadata = trackerInfo.metadata;
    final normalizedHost = normalizeDnsHost(metadata.host);
    final hostMatches =
        normalizedHost.isNotEmpty && normalizedHost == normalizedDomain;
    final answerMatches =
        metadata.destinationIP.isNotEmpty &&
        query.answers.contains(metadata.destinationIP) &&
        (normalizedHost.isEmpty || _isIpLiteral(normalizedHost));
    if (!hostMatches && !answerMatches) {
      continue;
    }
    if (!seen.add(trackerInfo.id)) {
      continue;
    }
    linked.add(trackerInfo);
    if (linked.length >= limit) {
      break;
    }
  }
  linked.sort((a, b) => b.start.compareTo(a.start));
  return List.unmodifiable(linked);
}

enum RelatedConnectionReason {
  sameHost,
  sameTarget,
  sameDns,
  sameRule,
  sameExit,
}

class RelatedConnection {
  final TrackerInfo trackerInfo;
  final List<RelatedConnectionReason> reasons;

  const RelatedConnection({required this.trackerInfo, required this.reasons});
}

String trackerExitOf(TrackerInfo trackerInfo) =>
    trackerInfo.chains.firstOrNull ?? '';

int _reasonWeight(RelatedConnectionReason reason) => switch (reason) {
  RelatedConnectionReason.sameHost => 10,
  RelatedConnectionReason.sameTarget => 8,
  RelatedConnectionReason.sameDns => 6,
  RelatedConnectionReason.sameRule => 4,
  RelatedConnectionReason.sameExit => 1,
};

int _relatedScore(RelatedConnection entry) =>
    entry.reasons.fold(0, (sum, reason) => sum + _reasonWeight(reason));

/// Other recorded requests that share a host, target address, DNS query, rule
/// or exit with [trackerInfo]. Each connection appears once, however many
/// signals it shares.
List<RelatedConnection> relatedConnectionsOf(
  TrackerInfo trackerInfo,
  List<TrackerInfo> requests, {
  List<DnsQuery> dnsQueries = const [],
  int limit = 20,
}) {
  final metadata = trackerInfo.metadata;
  final normalizedHost = normalizeDnsHost(metadata.host);
  final ruleText = connectionRuleText(trackerInfo);
  final exit = trackerExitOf(trackerInfo);
  final dnsKeys = dnsQueries.isEmpty
      ? const <String>{}
      : linkedDnsQueriesOf(
          trackerInfo,
          dnsQueries,
        ).map(dnsQueryIdentityOf).toSet();

  final byId = <String, _RelatedAccumulator>{};
  for (final other in requests) {
    if (other.id == trackerInfo.id || identical(other, trackerInfo)) {
      continue;
    }
    final otherMetadata = other.metadata;
    final otherHost = normalizeDnsHost(otherMetadata.host);
    final reasons = <RelatedConnectionReason>[];
    if (normalizedHost.isNotEmpty && otherHost == normalizedHost) {
      reasons.add(RelatedConnectionReason.sameHost);
    }
    if (metadata.destinationIP.isNotEmpty &&
        otherMetadata.destinationIP == metadata.destinationIP) {
      reasons.add(RelatedConnectionReason.sameTarget);
    }
    if (ruleText.isNotEmpty && connectionRuleText(other) == ruleText) {
      reasons.add(RelatedConnectionReason.sameRule);
    }
    if (exit.isNotEmpty && trackerExitOf(other) == exit) {
      reasons.add(RelatedConnectionReason.sameExit);
    }
    if (dnsKeys.isNotEmpty && dnsQueries.isNotEmpty) {
      final otherKeys = linkedDnsQueriesOf(
        other,
        dnsQueries,
      ).map(dnsQueryIdentityOf);
      if (otherKeys.any(dnsKeys.contains)) {
        reasons.add(RelatedConnectionReason.sameDns);
      }
    }
    if (reasons.isEmpty) {
      continue;
    }
    final accumulator = byId[other.id] ??= _RelatedAccumulator(other, {});
    accumulator.reasons.addAll(reasons);
  }

  final related =
      [
        for (final entry in byId.values)
          RelatedConnection(
            trackerInfo: entry.trackerInfo,
            reasons: List.unmodifiable(
              RelatedConnectionReason.values.where(entry.reasons.contains),
            ),
          ),
      ]..sort((a, b) {
        final score = _relatedScore(b).compareTo(_relatedScore(a));
        if (score != 0) {
          return score;
        }
        final start = b.trackerInfo.start.compareTo(a.trackerInfo.start);
        return start != 0
            ? start
            : a.trackerInfo.id.compareTo(b.trackerInfo.id);
      });
  return List.unmodifiable(related.take(limit));
}

class _RelatedAccumulator {
  final TrackerInfo trackerInfo;
  final Set<RelatedConnectionReason> reasons;

  const _RelatedAccumulator(this.trackerInfo, this.reasons);
}

enum ConnectionTimelineKind { dns, rule, route, connection, status }

class ConnectionTimelineEvent {
  final ConnectionTimelineKind kind;
  final String title;
  final List<String> notes;
  final DateTime? at;
  final RecordTone tone;

  const ConnectionTimelineEvent({
    required this.kind,
    required this.title,
    this.notes = const [],
    this.at,
    this.tone = RecordTone.neutral,
  });
}

String _endpointText(String address, String port) {
  if (address.isEmpty) {
    return '';
  }
  return port.isNotEmpty ? '$address:$port' : address;
}

String trackerRouteOf(TrackerInfo trackerInfo) =>
    trackerInfo.chains.reversed.join(' → ');

/// What the available Core fields tell about [trackerInfo]'s lifecycle, in
/// reading order. Steps the Core did not date carry no time rather than one
/// derived from the connection start.
List<ConnectionTimelineEvent> connectionTimelineEvents({
  required AppLocalizations appLocalizations,
  required TrackerInfo trackerInfo,
  required List<DnsQuery> dnsQueries,
  List<DnsQuery>? linkedQueries,
  bool isLive = false,
}) {
  final metadata = trackerInfo.metadata;
  final linked = linkedQueries ?? linkedDnsQueriesOf(trackerInfo, dnsQueries);
  final events = <ConnectionTimelineEvent>[];
  for (final query in linked) {
    events.add(
      ConnectionTimelineEvent(
        kind: ConnectionTimelineKind.dns,
        title: query.domain,
        notes: [
          query.type,
          if (query.summary.isNotEmpty) query.summary,
          if (query.cached) appLocalizations.cache,
          '${query.delay} ms',
          if (query.initiator != null) query.initiator!.label,
        ],
        at: query.time,
        tone: query.isFailed ? RecordTone.error : RecordTone.neutral,
      ),
    );
  }
  if (linked.isEmpty && metadata.host.isNotEmpty && metadata.dnsMode != null) {
    events.add(
      ConnectionTimelineEvent(
        kind: ConnectionTimelineKind.dns,
        title: metadata.host,
        notes: [metadata.dnsMode!.name],
      ),
    );
  }
  final ruleText = connectionRuleText(trackerInfo);
  events.add(
    ConnectionTimelineEvent(
      kind: ConnectionTimelineKind.rule,
      title: ruleText.isEmpty ? appLocalizations.connectionRuleNone : ruleText,
      notes: [
        if (trackerInfo.chains.isNotEmpty) '→ ${trackerRouteOf(trackerInfo)}',
      ],
    ),
  );
  if (trackerInfo.chains.isNotEmpty) {
    events.add(
      ConnectionTimelineEvent(
        kind: ConnectionTimelineKind.route,
        title: trackerRouteOf(trackerInfo),
      ),
    );
  }
  final address = metadata.destinationIP.isNotEmpty
      ? metadata.destinationIP
      : metadata.host;
  final target = _endpointText(address, metadata.destinationPort);
  final source = _endpointText(metadata.sourceIP, metadata.sourcePort);
  final connectionTitle = '${metadata.network.toUpperCase()} $target'.trim();
  if (connectionTitle.isNotEmpty) {
    events.add(
      ConnectionTimelineEvent(
        kind: ConnectionTimelineKind.connection,
        title: connectionTitle,
        notes: [
          if (metadata.process.isNotEmpty) metadata.process,
          if (source.isNotEmpty) '← $source',
        ],
        at: trackerInfo.start,
      ),
    );
  }
  events.add(
    ConnectionTimelineEvent(
      kind: ConnectionTimelineKind.status,
      title: isLive
          ? appLocalizations.connectionActive
          : appLocalizations.connectionRecorded,
      notes: [
        '${appLocalizations.download} ${trafficAmount(trackerInfo.download)}',
        '${appLocalizations.upload} ${trafficAmount(trackerInfo.upload)}',
      ],
    ),
  );
  return List.unmodifiable(events);
}
