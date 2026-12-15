part of '../state.dart';

int? customProxyOwnerId(Iterable<Profile> profiles, int id) {
  final owners = profiles
      .where((profile) => profile.overrides.ownedCustomProxyIds.contains(id))
      .toList();
  if (owners.length > 1)
    throw StateError(
      'profile.overrides.ownedCustomProxyIds: ambiguous node owner',
    );
  return owners.isEmpty ? null : owners.single.id;
}

List<CustomProxy> availableCustomProxiesForProfile(
  List<Profile> profiles,
  List<CustomProxy> proxies,
  int? profileId, {
  bool includeLibrary = true,
}) {
  final owned = {
    for (final profile in profiles) ...profile.overrides.ownedCustomProxyIds,
  };
  final profile = profiles
      .where((profile) => profile.id == profileId)
      .firstOrNull;
  final scope = profile?.overrides.scopedCustomProxyIds;
  if (scope == null)
    return proxies.where((proxy) => !owned.contains(proxy.id)).toList();
  final own = proxies
      .where((proxy) => scope.contains(proxy.id))
      .map(
        (proxy) => profile!.overrides.proxyAliases.containsKey(proxy.id)
            ? proxy.copyWith(
                definition: {
                  ...proxy.definition,
                  'name': profile.overrides.proxyAliases[proxy.id],
                },
              )
            : proxy,
      )
      .toList();
  if (!includeLibrary) return own;
  final names = own.map((proxy) => proxy.name).toSet();
  return [
    ...own,
    ...proxies.where(
      (proxy) =>
          !owned.contains(proxy.id) &&
          !scope.contains(proxy.id) &&
          !names.contains(proxy.name),
    ),
  ];
}

@riverpod
Set<String> appProviderNames(Ref ref, ProviderKind kind) {
  return switch (kind) {
    ProviderKind.proxy =>
      ref
          .watch(
            profileProvidersProvider.select(
              (state) => SelectValue(state.keys.toSet()),
            ),
          )
          .value,
    ProviderKind.rule =>
      ref
          .watch(
            clashProvidersProvider.select(
              (state) => SelectValue({
                for (final provider in state.value ?? const <ClashProvider>[])
                  provider.label,
              }),
            ),
          )
          .value,
  };
}

/// Null until every source loads, so no check reads a loading one as empty.
@riverpod
CustomProfileData? customProfileData(Ref ref, int profileId) {
  final groups = ref
      .watch(
        proxyGroupsProvider(profileId).select((state) {
          return SelectValue(state.value);
        }),
      )
      .value;
  final allProxies = ref.watch(customProxiesProvider).value;
  final appProxies = allProxies == null
      ? null
      : availableCustomProxiesForProfile(
          ref.watch(profilesProvider),
          allProxies,
          profileId,
        );
  final profileDialers = ref.watch(proxyDialersProvider(profileId)).value;
  final ruleProvidersLoaded = ref.watch(
    clashProvidersProvider.select((state) => state.hasValue),
  );
  final proxyProviders = ref.watch(
    appProviderNamesProvider(ProviderKind.proxy),
  );
  final ruleProviders = ref.watch(appProviderNamesProvider(ProviderKind.rule));
  if (groups == null ||
      appProxies == null ||
      profileDialers == null ||
      !ruleProvidersLoaded) {
    return null;
  }
  return CustomProfileData(
    proxyProviders: proxyProviders,
    ruleProviders: {
      ...ruleProviders,
      ...?ref
          .read(profileProvider(profileId))
          ?.overrides
          .sourceRuleProviders
          .keys,
      ...?ref
          .read(profileProvider(profileId))
          ?.overrides
          .ruleProviderBindings
          .keys,
    },
    proxyGroups: groups,
    ruleTargets: {
      ...RuleTarget.baseTargets,
      ...groups.map((item) => item.name),
    },
    proxies: {for (final proxy in appProxies) proxy.name},
    dialers: {
      for (final proxy in appProxies) proxy.name: ?profileDialers[proxy.id],
    },
  );
}

@riverpod
bool customProfileTargetIsValid(Ref ref, int profileId, String? target) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state == null || isRuleLineTarget(state, target)),
  );
}

@riverpod
bool customProfileProxyProviderIsValid(
  Ref ref,
  int profileId,
  String? providerName,
) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state?.proxyProviders.contains(providerName) ?? true),
  );
}

@riverpod
bool customProfileRuleProviderIsValid(
  Ref ref,
  int profileId,
  String? providerName,
) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state?.ruleProviders.contains(providerName) ?? true),
  );
}

Duration? _noRetry(int retryCount, Object error) => null;

const _definitionEquality = DeepCollectionEquality();

/// Lives with the list, as a verdict can rest on a file such as an ssh key.
@riverpod
Map<Map<String, dynamic>, String> customProxyVerdicts(Ref ref) => LinkedHashMap(
  equals: _definitionEquality.equals,
  hashCode: _definitionEquality.hash,
);

@Riverpod(retry: _noRetry)
Future<Map<int, String>> customProxyCoreErrors(Ref ref) async {
  final proxies = ref
      .watch(
        customProxiesProvider.select(
          (state) => SelectValue(state.value ?? const <CustomProxy>[]),
        ),
      )
      .value;
  final verdicts = ref.watch(customProxyVerdictsProvider);
  if (proxies.isEmpty) {
    return const {};
  }
  final unchecked = [
    for (final proxy in proxies)
      if (!verdicts.containsKey(proxy.definition)) proxy.definition,
  ];
  if (unchecked.isNotEmpty) {
    final results = await ref
        .read(coreHandlerProvider)
        .validateProxies(unchecked);
    for (final (index, message) in results.indexed) {
      verdicts[unchecked[index]] = message;
    }
  }
  return {
    for (final proxy in proxies)
      if (verdicts[proxy.definition] case final message?
          when message.isNotEmpty)
        proxy.id: message,
  };
}

@riverpod
Map<int, List<CustomIssue>> customProxyListIssues(Ref ref) {
  final proxies =
      ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
  final coreErrors =
      ref.watch(customProxyCoreErrorsProvider).value ?? const <int, String>{};
  final groupNames =
      ref.watch(customGroupNamesProvider).value ?? const <String>{};
  final profiles = ref.watch(profilesProvider);
  return {
    for (final proxy in proxies)
      if (customProxyIssues(
            proxy,
            proxies: availableCustomProxiesForProfile(
              profiles,
              proxies,
              customProxyOwnerId(profiles, proxy.id),
              includeLibrary: false,
            ),
            groupNames: customProxyOwnerId(profiles, proxy.id) != null
                ? (ref
                              .watch(
                                proxyGroupsProvider(
                                  customProxyOwnerId(profiles, proxy.id)!,
                                ),
                              )
                              .value ??
                          const <ProxyGroup>[])
                      .map((group) => group.name)
                      .toSet()
                : groupNames,
            coreError: coreErrors[proxy.id],
          )
          case final issues when issues.isNotEmpty)
        proxy.id: issues,
  };
}

List<CustomProxy> importedCustomProxies(
  List<Map<String, dynamic>> definitions, {
  required Iterable<CustomProxy> existing,
  required Set<String> groupNames,
}) {
  final taken = {
    ...reservedCustomProxyNames,
    ...groupNames,
    ...existing.map((proxy) => proxy.name),
  };
  return [
    for (final definition in definitions)
      CustomProxy.fromDefinition({
        ...definition,
        'name': freeProxyName(linkProxyName(definition), taken),
      }),
  ];
}

typedef ShareLinkLine = ({int line, String link, CustomProxy? kept});

/// [next], read from an edited link, plus what [previous] holds that its own
/// link, read back as [linked], cannot carry, which the user could not remove.
Map<String, dynamic> withUnlinkedFields(
  Map<String, dynamic> next, {
  required Map<String, dynamic> previous,
  required Map<String, dynamic>? linked,
}) {
  if (linked == null || next['type'] != previous['type']) {
    return next;
  }
  return _withUnlinked(next, previous, linked);
}

Map<String, dynamic> _withUnlinked(
  Map<String, dynamic> next,
  Map<dynamic, dynamic> previous,
  Map<dynamic, dynamic> linked,
) {
  final result = {...next};
  for (final MapEntry(:key, :value) in previous.entries) {
    final carried = linked[key];
    final edited = result[key];
    if (!linked.containsKey(key)) {
      result.putIfAbsent(key.toString(), () => value);
    } else if (value is Map && carried is Map && edited is Map) {
      result[key.toString()] = _withUnlinked(
        Map<String, dynamic>.from(edited),
        value,
        carried,
      );
    }
  }
  return result;
}

/// A line that repeats a proxy's own link keeps that proxy as it is, since a
/// link carries fewer fields than the mapping.
class ShareLinkEdit {
  final List<CustomProxy> previous;
  final List<String> links;
  final List<ShareLinkLine> lines;

  const ShareLinkEdit._(this.previous, this.links, this.lines);

  factory ShareLinkEdit.read(
    String text, {
    required List<CustomProxy> previous,
    required List<String> links,
  }) {
    final unused = <String, List<CustomProxy>>{};
    for (final (index, proxy) in previous.indexed) {
      if (links[index].isNotEmpty) {
        unused.putIfAbsent(links[index], () => []).add(proxy);
      }
    }
    final lines = <ShareLinkLine>[];
    for (final (index, line) in text.split('\n').indexed) {
      final link = line.trim();
      if (link.isEmpty) {
        continue;
      }
      final matches = unused[link];
      lines.add((
        line: index + 1,
        link: link,
        kept: matches == null || matches.isEmpty ? null : matches.removeAt(0),
      ));
    }
    return ShareLinkEdit._(previous, links, lines);
  }

  static String textOf(List<String> links) =>
      links.where((link) => link.isNotEmpty).join('\n');

  List<ShareLinkLine> get pending =>
      lines.where((line) => line.kept == null).toList();

  Map<int, String> get droppedLinks {
    final keptIds = {for (final line in lines) ?line.kept?.id};
    return {
      for (final (index, proxy) in previous.indexed)
        if (links[index].isNotEmpty && !keptIds.contains(proxy.id))
          proxy.id: links[index],
    };
  }

  /// A proxy named after one the edit dropped takes over its id, so each
  /// profile's dialer for it stays, and the options it listed without a
  /// value, which no link carries.
  List<CustomProxy> apply(
    Map<int, List<Map<String, dynamic>>> decoded, {
    required Set<String> groupNames,
    Map<int, Map<String, dynamic>> linked = const {},
  }) {
    final keptIds = {for (final line in lines) ?line.kept?.id};
    final dropped = <String, CustomProxy>{
      for (final (index, proxy) in previous.indexed)
        if (links[index].isNotEmpty && !keptIds.contains(proxy.id))
          proxy.name: proxy,
    };
    final taken = {
      ...reservedCustomProxyNames,
      ...groupNames,
      for (final (index, proxy) in previous.indexed)
        if (links[index].isEmpty) proxy.name,
      for (final line in lines) ?line.kept?.name,
    };
    final edited = <CustomProxy>[];
    for (final line in lines) {
      final kept = line.kept;
      if (kept != null) {
        edited.add(kept);
        continue;
      }
      for (final definition in decoded[line.line] ?? const []) {
        final base = linkProxyName(definition);
        final replaced = taken.contains(base) ? null : dropped.remove(base);
        final name = freeProxyName(base, taken);
        final named = <String, dynamic>{...definition, 'name': name};
        final proxy = CustomProxy.fromDefinition(
          replaced == null
              ? named
              : withUnlinkedFields(
                  named,
                  previous: replaced.definition,
                  linked: linked[replaced.id],
                ),
          id: replaced?.id,
        );
        edited.add(
          replaced == null
              ? proxy
              : proxy.copyWith(
                  emptyOptions: {
                    for (final field in replaced.emptyOptions)
                      if (replaced.valueOf(field) == null) field,
                  },
                ),
        );
      }
    }
    final following = <int?, List<CustomProxy>>{};
    int? anchor;
    for (final (index, proxy) in previous.indexed) {
      if (links[index].isEmpty) {
        following.putIfAbsent(anchor, () => []).add(proxy);
      } else if (keptIds.contains(proxy.id)) {
        anchor = proxy.id;
      }
    }
    return [
      ...?following[null],
      for (final proxy in edited) ...[proxy, ...?following[proxy.id]],
    ];
  }
}

// mihomo names the links without a fragment "", -01, -02 and so on.
final _unnamedLinkPattern = RegExp(r'^(-\d+)?$');

String linkProxyName(Map<String, dynamic> definition) {
  final name = definition['name']?.toString().trim() ?? '';
  if (!_unnamedLinkPattern.hasMatch(name)) {
    return name;
  }
  return definition['server']?.toString() ?? definition['type'].toString();
}

String _numberedName(String base, int index) =>
    '$base-${index.toString().padLeft(2, '0')}';

String freeProxyName(String base, Set<String> taken) {
  return claimProxyName(base, taken);
}

final _numberSuffix = RegExp(r'-\d{2,}$');

String copiedProxyName(String name, Set<String> taken) {
  final base = name.replaceFirst(_numberSuffix, '');
  var index = 1;
  while (!taken.add(_numberedName(base, index))) {
    index++;
  }
  return _numberedName(base, index);
}

@riverpod
CustomProfileIssues customProfileIssues(Ref ref, int profileId) {
  final data = ref.watch(customProfileDataProvider(profileId));
  final appProxies =
      ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
  final rules =
      ref.watch(profileRulesProvider(profileId)).value ?? const <Rule>[];
  final overrides = ref.watch(
    profileProvider(
      profileId,
    ).select((profile) => profile?.overrides ?? const ProfileOverrides()),
  );
  if (data == null) {
    return const CustomProfileIssues();
  }
  final missingDnsProxies = [
    if (overrides.customDnsEnabled)
      for (final name in overrides.dnsProxies)
        if (!data.isRuleTarget(name)) name,
  ];
  Map<int, List<CustomIssue>> collect<T>(
    Iterable<T> items,
    int Function(T item) idOf,
    List<CustomIssue> Function(T item) issuesOf,
  ) {
    return {
      for (final item in items)
        if (issuesOf(item) case final issues when issues.isNotEmpty)
          idOf(item): issues,
    };
  }

  return CustomProfileIssues(
    proxyGroups: collect(
      data.proxyGroups,
      (item) => item.id,
      (item) => proxyGroupIssues(item, data),
    ),
    rules: collect(
      rules,
      (item) => item.id,
      (item) => customRuleIssues(item, data),
    ),
    dialers: collect(
      appProxies.where((item) => data.namedProxies.contains(item.name)),
      (item) => item.id,
      (item) => proxyDialerIssues(item, data.dialers[item.name], data),
    ),
    dns: [
      if (missingDnsProxies.isNotEmpty)
        CustomIssue.missingProxies(missingDnsProxies),
    ],
    ntp: [
      if (overrides.ntpProxy case final name?
          when overrides.customNtpEnabled && !data.isRuleTarget(name))
        CustomIssue.missingDialer(name),
    ],
  );
}

@Riverpod(name: 'proxyGroupProvider')
class ProxyGroupProvider extends _$ProxyGroupProvider
    with AutoDisposeNotifierMixin {
  @override
  ProxyGroup build() {
    throw StateError('proxyGroupProvider must be overridden before it is read');
  }
}

@Riverpod(name: 'customProxyProvider')
class CustomProxyProvider extends _$CustomProxyProvider
    with AutoDisposeNotifierMixin {
  @override
  CustomProxy build() {
    throw StateError(
      'customProxyProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'proxyProviderOptionsProvider')
class ProxyProviderOptionsProvider extends _$ProxyProviderOptionsProvider
    with AutoDisposeNotifierMixin {
  @override
  ProxyProviderOptions build() {
    throw StateError(
      'proxyProviderOptionsProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'ruleProvider')
class RuleProvider extends _$RuleProvider with AutoDisposeNotifierMixin {
  @override
  Rule build() {
    throw StateError('ruleProvider must be overridden before it is read');
  }
}
