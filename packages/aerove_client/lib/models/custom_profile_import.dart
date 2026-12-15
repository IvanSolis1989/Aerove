import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/core_capabilities.dart';
import 'package:fl_clash/common/subscription_compatibility.dart';
import 'package:fl_clash/enum/enum.dart';
import 'clash_config.dart';
import 'custom_profile_issues.dart';
import 'references.dart';

/// An empty [url] is a local provider, saved with [content].
typedef ImportedProvider = ({
  String label,
  String url,
  String ageSecretKey,
  String content,
});

typedef ProviderSource = ({String url, String ageSecretKey});

typedef CustomImportApp = ({
  Set<String> profileLabels,
  Map<ProviderSource, String> profileSources,
  Set<String> ruleProviderLabels,
  Map<ProviderSource, String> ruleProviderSources,
  List<Map<String, dynamic>> proxies,
  Set<String> groupNames,
});

enum CustomImportIssue { unreadable, ruleType, entry, proxy, provider }

final class CustomImportException implements Exception {
  final CustomImportIssue issue;
  final String item;
  final String detail;

  const CustomImportException(this.issue, {this.item = '', this.detail = ''});

  @override
  String toString() => 'CustomImportException(${issue.name}, $item, $detail)';
}

/// What a config brings to a custom profile, its names moved off the app's:
/// a provider whose source the app has is used under the app's label, a proxy
/// the app holds unchanged under the app's name, one keeping an app proxy's
/// name, server and credentials as that proxy, and any other name the app
/// already uses takes a free one, with every reference to it following.
/// A name the config repeats keeps its references on its first holder.
///
/// Groups and rules carry id 0, since snowflake ids made on another isolate
/// can repeat the UI isolate's.
class CustomProfileImport {
  final List<ImportedProvider> proxyProviders;
  final List<ImportedProvider> ruleProviders;
  final List<Map<String, dynamic>> proxies;

  /// Profile-local dialers, keyed by the proxy name they were declared for.
  final Map<String, String> dialers;
  final List<ProxyGroup> proxyGroups;
  final List<Rule> rules;
  final ProfileOverrides overrides;

  /// SUB-RULE lines dropped because custom profiles keep no sub-rules.
  final int droppedSubRules;

  /// Top-level sections and unusable entries skipped by capability gates.
  final int skipped;

  const CustomProfileImport({
    required this.proxyProviders,
    required this.ruleProviders,
    required this.proxies,
    required this.dialers,
    required this.proxyGroups,
    required this.rules,
    required this.overrides,
    this.droppedSubRules = 0,
    this.skipped = 0,
  });
}

const _importedSections = [
  'proxies',
  'proxy-groups',
  'proxy-providers',
  'rule-providers',
  'rules',
  'dns',
  'ntp',
  'sniffer',
  'tun',
];

CustomProfileImport readCustomProfileImport(
  ({Uint8List bytes, CustomImportApp app}) input, {
  CoreCapabilities? capabilities,
  Set<String> existingProviderNames = const {},
}) {
  final cap = capabilities ?? CoreCapabilities.mihomo;
  final Object? document;
  try {
    document = loadPlainYaml(utf8.decode(input.bytes));
  } catch (_) {
    throw const CustomImportException(CustomImportIssue.unreadable);
  }
  if (document is! Map<String, Object?> ||
      !_importedSections.any(document.containsKey)) {
    throw const CustomImportException(CustomImportIssue.unreadable);
  }
  final app = input.app;
  var skipped = 0;
  final missing = <String>{};
  List<Map<String, dynamic>> nodes(List<Object?> items) {
    final kept = <Map<String, dynamic>>[];
    for (final item in items) {
      if (item is Map) {
        final definition = Map<String, dynamic>.from(item);
        if (_editableProxy(definition, cap)) {
          kept.add(definition);
          continue;
        }
        final name = _nameOf(definition);
        if (name.isNotEmpty) missing.addAll([name, name.trim()]);
      }
      skipped++;
    }
    return kept;
  }

  final proxyOptions = <String, ProxyProviderOptions>{};
  final declaredProviders = _mapOf(document.remove('proxy-providers'));
  final proxyProviders = _importProviders(
    declaredProviders,
    labels: app.profileLabels,
    sources: app.profileSources,
    payloadKey: 'proxies',
    readsAgeSecretKey: true,
    nodes: nodes,
    options: proxyOptions,
  );
  final ruleProviders = _importProviders(
    document.remove('rule-providers'),
    labels: app.ruleProviderLabels,
    sources: app.ruleProviderSources,
    payloadKey: 'payload',
    readsAgeSecretKey: false,
  );
  final groups = [
    for (final (index, item) in _listOf(
      document.remove('proxy-groups'),
    ).indexed)
      if (item is Map) (index + 1, Map<String, Object?>.from(item)),
  ];
  final unmapped = {...existingProviderNames, ...proxyProviders.names.values}
    ..removeAll(proxyProviders.names.keys);
  for (final (_, group) in groups) {
    for (final item in _listOf(group['use'])) {
      if (declaredProviders?.containsKey('$item') == true &&
          unmapped.contains('$item')) {
        throw CustomImportException(CustomImportIssue.provider, item: '$item');
      }
    }
  }
  final existingNames = {for (final proxy in app.proxies) _nameOf(proxy)};
  final proxies = _importProxies(
    nodes(_listOf(document.remove('proxies'))),
    groups: [for (final (_, group) in groups) group],
    existing: app.proxies,
    groupNames: app.groupNames,
  );
  String? resolve(String key) {
    if (proxies.names[key] case final name?) return name;
    if (missing.contains(key) && existingNames.contains(key)) {
      throw CustomImportException(CustomImportIssue.proxy, item: key);
    }
    return null;
  }

  final imported = [
    for (final (index, (_, group)) in groups.indexed)
      _importGroup(
        group,
        name: proxies.importedGroupNames[index],
        resolve: resolve,
        use: proxyProviders.names,
      ),
  ];
  final data = CustomProfileData(
    proxyGroups: imported,
    proxies: {
      ...existingNames,
      for (final proxy in proxies.added) _nameOf(proxy),
    },
    ruleTargets: {...RuleTarget.ruleTargets, ...proxies.importedGroupNames},
    proxyProviders: {...app.profileLabels, ...proxyProviders.names.values},
    ruleProviders: {...app.ruleProviderLabels, ...ruleProviders.names.values},
  );
  for (final (index, group) in imported.indexed) {
    final target = group.emptyFallback ?? '';
    if ((data.proxies.contains(target) || data.ruleTargets.contains(target)) &&
        invalidEmptyFallback(target, data)) {
      throw CustomImportException(
        CustomImportIssue.proxy,
        item: '#${groups[index].$1} ${group.name} → $target',
      );
    }
  }
  final ruleSets = ruleProviders.names;
  final rules = <Rule>[];
  var droppedSubRules = 0;
  for (final (index, item) in _listOf(document.remove('rules')).indexed) {
    final rule = _importRule(
      item.toString(),
      resolve: resolve,
      names: proxies.names,
      ruleSets: ruleSets,
    );
    if (rule.ruleAction == RuleAction.SUB_RULE) {
      droppedSubRules++;
      continue;
    }
    final target = rule.realTarget;
    if (data.proxies.contains(target) && !isRuleLineTarget(data, target)) {
      throw CustomImportException(
        CustomImportIssue.ruleType,
        item: '#${index + 1} $item',
      );
    }
    rules.add(rule);
  }
  final used = {for (final group in imported) ...?group.use};
  proxyOptions.removeWhere((name, _) => !used.contains(name));
  final overrides = _importOverrides(
    document,
    names: proxies.names,
    ruleSets: ruleSets,
    proxyProviders: proxyOptions,
  );
  document.remove('dns');
  document.remove('ntp');
  document.remove('sniffer');
  document.remove('tun');
  document.remove('sub-rules');
  skipped += document.length;
  return CustomProfileImport(
    proxyProviders: proxyProviders.added,
    ruleProviders: ruleProviders.added,
    proxies: proxies.added,
    dialers: proxies.dialers,
    proxyGroups: imported,
    rules: rules,
    overrides: overrides,
    droppedSubRules: droppedSubRules,
    skipped: skipped,
  );
}

bool _editableProxy(Map<String, dynamic> definition, CoreCapabilities core) {
  final proxy = CustomProxy(id: 0, definition: definition);
  final type = proxy.type;
  if (!customProxyTypes.contains(type) ||
      !core.supportsProxyType(type) ||
      (type == 'rematch' && definition.containsKey('target-sub-rule')) ||
      (type == 'vmess' &&
          !core.supportsLegacyVmess &&
          isLegacyVmess(definition))) {
    return false;
  }
  for (final field in [
    ProxyField.network,
    if (type == 'mieru') ProxyField.transport,
    if (type == 'hysteria') ProxyField.protocol,
    if (type == 'ss') ProxyField.plugin,
    if (type == 'hysteria2') ProxyField.obfs,
  ]) {
    final value = proxy.valueOf(field);
    final choices = proxy.choicesOf(field);
    if (value != null &&
        choices.isNotEmpty &&
        !core.supportedChoices(field, choices).contains(value)) {
      return false;
    }
  }
  return true;
}

List<Object?> _listOf(Object? value) => value is List ? value : const [];

Map<String, Object?>? _mapOf(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : null;

String _nameOf(Map<String, Object?> item) => item['name']?.toString() ?? '';

({Map<String, String> names, List<ImportedProvider> added}) _importProviders(
  Object? section, {
  required Set<String> labels,
  required Map<ProviderSource, String> sources,
  required String payloadKey,
  required bool readsAgeSecretKey,
  List<Map<String, dynamic>> Function(List)? nodes,
  Map<String, ProxyProviderOptions>? options,
}) {
  final taken = {...labels};
  final bySource = {...sources};
  final byUrl = <String, String>{};
  for (final MapEntry(:key, :value) in sources.entries) {
    byUrl.putIfAbsent(key.url, () => value);
  }
  final names = <String, String>{};
  final added = <ImportedProvider>[];
  for (final (index, MapEntry(:key, :value))
      in (_mapOf(section) ?? const {}).entries.indexed) {
    final provider = _mapOf(value);
    if (provider == null || key.trim().isEmpty) {
      continue;
    }
    final type = provider['type']?.toString();
    if (type != null && !const {'http', 'file', 'inline'}.contains(type)) {
      continue;
    }
    var content = '';
    if (type == 'inline' && provider['payload'] is List) {
      final payload = provider['payload'] as List;
      final values = nodes?.call(payload) ?? payload;
      if (payload.isNotEmpty && values.isEmpty) {
        continue;
      }
      content = yaml.encode({payloadKey: values});
    }
    final url = type == 'http' ? provider['url']?.toString().trim() ?? '' : '';
    final ProviderSource source = (
      url: url,
      ageSecretKey: readsAgeSecretKey && url.isNotEmpty
          ? provider['age-secret-key']?.toString().trim() ?? ''
          : '',
    );
    var label = url.isEmpty
        ? null
        : source.ageSecretKey.isEmpty
        ? byUrl[url]
        : bySource[source];
    if (label == null) {
      label = uniqueLabelFor(key, fallback: key, taken: taken.contains);
      taken.add(label);
      if (url.isNotEmpty) {
        bySource[source] = label;
        byUrl[url] ??= label;
      }
      added.add((
        label: label,
        url: url,
        ageSecretKey: source.ageSecretKey,
        content: content,
      ));
    }
    names[key] = label;
    if (options != null) {
      final option = _decodeEntry(
        '#${index + 1} $key',
        () => _proxyProviderOptions(provider),
      );
      if (option != const ProxyProviderOptions()) options[label] = option;
    }
  }
  return (names: names, added: added);
}

Map<String, Object?> _stringified(
  Map<String, Object?> json,
  Iterable<String> keys,
) => {
  ...json,
  for (final key in keys)
    if (json[key] case final value? when value is! String)
      key: value.toString(),
};

T _decodeEntry<T>(String item, T Function() decode) {
  try {
    return decode();
  } catch (error) {
    throw CustomImportException(
      CustomImportIssue.entry,
      item: item,
      detail: compactError(error),
    );
  }
}

ProxyProviderOptions _proxyProviderOptions(Map<String, Object?> provider) {
  Map<String, Object?>? section(Object? value, String name) {
    if (value == null) return null;
    if (value is! Map) throw FormatException(name);
    return Map<String, Object?>.from(value);
  }

  final healthCheck = section(provider['health-check'], 'health-check');
  final proxyOverride = section(provider['override'], 'override');
  return ProxyProviderOptions.fromJson({
    if (healthCheck != null && healthCheck['enable'] == true)
      'health-check': _stringified(healthCheck, const [
        'url',
        'expected-status',
      ]),
    'filter': ?provider['filter']?.toString(),
    'exclude-filter': ?provider['exclude-filter']?.toString(),
    if (proxyOverride != null)
      'override': _stringified(proxyOverride, const [
        'additional-prefix',
        'additional-suffix',
        'ip-version',
      ]),
  });
}

ProxyNamespaceImport _importProxies(
  List<Map<String, dynamic>> proxies, {
  required List<Map<String, Object?>> groups,
  required List<Map<String, dynamic>> existing,
  required Set<String> groupNames,
}) => importProxyNamespace(
  proxies,
  groups: groups,
  existing: existing,
  groupNames: groupNames,
);

/// The app proxy [definition] would be imported as: one that already holds it
/// leaves nothing [added].
({String name, Map<String, dynamic>? added}) importProxy(
  Map<String, dynamic> definition, {
  required List<Map<String, dynamic>> existing,
  required Set<String> groupNames,
}) {
  final imported = _importProxies(
    [definition],
    groups: const [],
    existing: existing,
    groupNames: groupNames,
  );
  return (
    name: imported.names.values.single,
    added: imported.added.firstOrNull,
  );
}

ProxyGroup _importGroup(
  Map<String, Object?> group, {
  required String name,
  required String? Function(String) resolve,
  required Map<String, String> use,
}) {
  List<String> renamed(Object? value) =>
      {for (final item in _listOf(value)) resolve('$item') ?? '$item'}.toList();
  final json = _stringified({
    ...group,
    'id': 0,
    'name': name,
    if (group.containsKey('proxies')) 'proxies': renamed(group['proxies']),
    if (group.containsKey('use'))
      'use': {
        for (final item in _listOf(group['use'])) use['$item'] ?? '$item',
      }.toList(),
    if (group.containsKey('use-position'))
      'use-position': usePositionOf(group['use-position'], use),
    for (final key in [
      'empty-fallback',
      if (group['type'] == 'select') 'default-selected',
    ])
      if (group[key]?.toString() case final value? when value.isNotEmpty)
        key: resolve(value) ?? value,
  }, proxyGroupTextKeys);
  final imported = _decodeEntry(_nameOf(group), () {
    final imported = ProxyGroup.fromJson(json);
    if (!GroupType.selectableValues.contains(imported.type)) {
      throw FormatException(imported.type.value);
    }
    return imported.copyWith(usePosition: imported.effectiveUsePosition);
  });
  return imported;
}

Rule _importRule(
  String value, {
  required String? Function(String) resolve,
  required Map<String, String> names,
  required Map<String, String> ruleSets,
}) {
  final type = value.split(',').first.trim().toUpperCase();
  if (!RuleAction.values.any((action) => action.value == type)) {
    throw CustomImportException(CustomImportIssue.ruleType, item: value);
  }
  final rule = Rule.parse(value, id: 0);
  if (rule.ruleAction == RuleAction.SUB_RULE) {
    return rule;
  }
  final renamed = rule.renamedRuleSets(ruleSets);
  final target = renamed.realTarget;
  if (target == null) return renamed;
  final mappedTarget = resolve(target) ?? names[target] ?? target;
  final mapped = mappedTarget == target
      ? renamed
      : renamed.copyWith(ruleTarget: mappedTarget);
  final read = Rule.parse(mapped.rawValue, id: 0);
  if (read.realTarget != mapped.realTarget ||
      !const ListEquality<String>().equals(
        mapped.ruleSets.map((key) => ruleSets[key] ?? key).toList(),
        read.ruleSets,
      )) {
    throw CustomImportException(CustomImportIssue.ruleType, item: value);
  }
  return mapped;
}

/// Leaves out what [keys] cannot hold, which the override decoders refuse.
Map<String, Object?> _knownKeys<K extends OverrideKey>(
  Map<String, Object?> section,
  List<K> keys, {
  String Function(String field)? normalizeField,
}) {
  final paths = {for (final key in keys) key.path};
  final parents = {for (final key in keys) ?key.parent};
  final known = <String, Object?>{};
  for (final MapEntry(:key, :value) in section.entries) {
    if (!parents.contains(key)) {
      if (paths.contains(key)) {
        known[key] = value;
      }
    } else if (value is Map) {
      known[key] = {
        for (final MapEntry(key: field, :value) in value.entries)
          if (paths.contains('$key.${normalizeField?.call('$field') ?? field}'))
            '$field': value,
      };
    }
  }
  return known;
}

ProfileOverrides _importOverrides(
  Map<String, Object?> document, {
  required Map<String, String> names,
  required Map<String, String> ruleSets,
  required Map<String, ProxyProviderOptions> proxyProviders,
}) {
  var overrides = ProfileOverrides(proxyProviders: proxyProviders);
  if (_mapOf(document['dns']) case final dns?) {
    final known = _knownKeys(dns, DnsOverrideKey.values);
    final result = _decodeEntry(
      'DNS',
      () => overrides.dns.applyOverrideYaml(yaml.encode(known)),
    );
    overrides = overrides.copyWith(
      dns: result.dns,
      dnsOverrideKeys: {...xclashDefaultDnsOverrideKeys, ...result.keys},
    );
  }
  if (_mapOf(document['ntp']) case final ntp?) {
    final known = _knownKeys(ntp, NtpOverrideKey.values);
    final result = _decodeEntry(
      'NTP',
      () => overrides.ntp.applyOverrideYaml(yaml.encode(known)),
    );
    overrides = overrides.copyWith(
      ntp: result.ntp,
      ntpOverrideKeys: result.keys,
    );
  }
  if (_mapOf(document['sniffer']) case final sniffer?) {
    final known = _knownKeys(
      sniffer,
      SnifferOverrideKey.values,
      normalizeField: (field) => field.toUpperCase(),
    );
    final result = _decodeEntry(
      'Sniffer',
      () => overrides.sniffer.applyOverrideYaml(yaml.encode(known)),
    );
    overrides = overrides.copyWith(
      sniffer: result.sniffer,
      snifferOverrideKeys: result.keys,
    );
  }
  if (_mapOf(document['tun']) case final tun?) {
    final known = _knownKeys(tun, TunOverrideKey.values);
    overrides = overrides.copyWith(
      tun: _decodeEntry('TUN', () => ProfileTun.fromJson(known)),
      tunOverrideKeys: {
        for (final key in TunOverrideKey.values)
          if (known.containsKey(key.path)) key,
      },
    );
  }
  Map<String, String> changed(Map<String, String> names) => {
    for (final MapEntry(:key, :value) in names.entries)
      if (key != value) key: value,
  };
  return overrides
      .renamedProxies(changed(names))
      .renamedRuleSets(changed(ruleSets));
}

/// Runs the parser over an isolate boundary with the active core gates.
CustomProfileImport readCustomProfileImportTask(
  ({
    Uint8List bytes,
    CustomImportApp app,
    String coreId,
    Set<String> existingProviderNames,
  })
  input,
) => readCustomProfileImport(
  (bytes: input.bytes, app: input.app),
  capabilities: CoreCapabilities.forCore(input.coreId),
  existingProviderNames: input.existingProviderNames,
);
