import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/l10n_labels.dart';
import 'package:fl_clash/common/search.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/common.dart';
import 'package:flutter/foundation.dart';

/// A field of a record that a condition is set on, named in a query by its
/// `name`, as in `host:github.com`.
abstract interface class RecordField<T> implements Enum {
  String get label;

  Iterable<String> valuesOf(T item);
}

String connectionRuleText(TrackerInfo trackerInfo) {
  final rule = trackerInfo.rule;
  final rulePayload = trackerInfo.rulePayload;
  if (rulePayload.isNotEmpty) {
    return '$rule($rulePayload)';
  }
  return rule;
}

enum ConnectionField implements RecordField<TrackerInfo> {
  host,
  app,
  exit,
  rule,
  net,
  ip;

  @override
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ConnectionField.host => appLocalizations.host,
      ConnectionField.app => appLocalizations.app,
      ConnectionField.exit => appLocalizations.outboundExit,
      ConnectionField.rule => appLocalizations.rule,
      ConnectionField.net => appLocalizations.protocol,
      ConnectionField.ip => 'IP',
    };
  }

  @override
  Iterable<String> valuesOf(TrackerInfo trackerInfo) {
    final metadata = trackerInfo.metadata;
    return switch (this) {
      ConnectionField.host => [
        if (metadata.host.isNotEmpty) metadata.host,
        if (trackerInfo.title.isNotEmpty) trackerInfo.title,
      ],
      ConnectionField.app => [
        if (metadata.process.isNotEmpty) metadata.process,
        if (metadata.processPath.isNotEmpty) metadata.processPath,
      ],
      ConnectionField.exit => trackerInfo.chains,
      ConnectionField.rule => [
        if (connectionRuleText(trackerInfo).isNotEmpty)
          connectionRuleText(trackerInfo),
      ],
      ConnectionField.net => [metadata.network],
      ConnectionField.ip => [
        if (metadata.destinationIP.isNotEmpty) metadata.destinationIP,
        if (metadata.sourceIP.isNotEmpty) metadata.sourceIP,
      ],
    };
  }
}

enum DnsField implements RecordField<DnsQuery> {
  domain,
  type,
  initiator,
  upstream;

  @override
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DnsField.domain => appLocalizations.domain,
      DnsField.type => appLocalizations.recordType,
      DnsField.initiator => appLocalizations.initiator,
      DnsField.upstream => appLocalizations.source,
    };
  }

  @override
  Iterable<String> valuesOf(DnsQuery dnsQuery) => switch (this) {
    DnsField.domain => [dnsQuery.domain],
    DnsField.type => [dnsQuery.type],
    DnsField.initiator => [dnsQuery.initiator?.label ?? ''],
    DnsField.upstream => [dnsQuery.upstream],
  };
}

@immutable
class RecordCondition<T extends Object> {
  final RecordField<T> field;
  final String value;
  final bool excludes;
  final ConditionMatch match;
  final String _needle;

  RecordCondition(
    this.field,
    this.value, {
    this.excludes = false,
    this.match = ConditionMatch.contains,
  }) : _needle = value.toLowerCase();

  bool holds(T item) {
    final values = field.valuesOf(item);
    if (match == ConditionMatch.equals) {
      return values.any((value) => value.toLowerCase() == _needle);
    }
    final text = SearchQuery.textOf(values);
    return text.contains(_needle);
  }

  @override
  bool operator ==(Object other) =>
      other is RecordCondition &&
      other.field == field &&
      other.value == value &&
      other.excludes == excludes &&
      other.match == match;

  @override
  int get hashCode => Object.hash(field, value, excludes, match);

  @override
  String toString() {
    final quoted = value.contains(RegExp(r'\s')) ? '"$value"' : value;
    final equals = match == ConditionMatch.equals ? '=' : '';
    return '${excludes ? '-' : ''}${field.name}:$equals$quoted';
  }
}

typedef ConditionRows<T extends Object> = ({
  List<RecordCondition<T>> excluding,
  Map<Object, List<bool Function(T)>> rows,
});

ConditionRows<T> conditionRows<T extends Object>(
  Iterable<RecordCondition<T>> conditions,
) {
  final excluding = <RecordCondition<T>>[];
  final rows = <Object, List<bool Function(T)>>{};
  for (final condition in conditions) {
    if (condition.excludes) {
      excluding.add(condition);
    } else {
      (rows[condition.field] ??= []).add(condition.holds);
    }
  }
  return (excluding: excluding, rows: rows);
}

/// Conditions on one field widen each other, on different fields narrow;
/// an excluding one drops what it holds whatever else holds.
bool Function(T) conditionsMatcher<T extends Object>(
  List<RecordCondition<T>> excluding,
  Iterable<List<bool Function(T)>> rows,
) {
  final all = rows.toList();
  return (item) =>
      !excluding.any((condition) => condition.holds(item)) &&
      all.every((any) => any.any((holds) => holds(item)));
}
