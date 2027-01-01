import 'dart:async';
import 'dart:io';

import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/common/file.dart';
import 'package:aerove_concord/common/path.dart';
import 'package:aerove_concord/common/print.dart';
import 'package:aerove_concord/common/recipe.dart';
import 'package:aerove_concord/enum/enum.dart';

import 'core_api.dart';
import 'core_client.dart';
import 'dto.dart';
import 'errors.dart';
import 'profile_host.dart';

JsonMap _profile(String path) => {'path': path};

JsonMap _output(String? file) => file == null
    ? {}
    : {
        'output': {'file': file},
      };

JsonMap _object(Object? value) => value as JsonMap;

const _tailnet = {'network': 'tailscale'};

/// [CoreApi] over a JSON-RPC session.
final class RpcCoreApi implements CoreApi {
  final CoreClient client;
  final ProfileHost profileHost;

  RpcCoreApi(this.client, {this.profileHost = const ProfileHost()});

  Future<T> _call<T>(
    String method,
    Decoder<T> decode, {
    Object? params,
    Duration? timeout,
    int? generation,
    Future<void>? abort,
  }) {
    return client.call<T>(
      method,
      params: params,
      decode: decode,
      timeout: timeout,
      generation: generation,
      abort: abort,
    );
  }

  Future<void> _command(String method, {Object? params, Duration? timeout}) =>
      _call<void>(method, (_) {}, params: params, timeout: timeout);

  Future<T?> _find<T>(
    String method,
    Decoder<T> decode, {
    Object? params,
  }) async {
    try {
      return await _call<T>(method, decode, params: params);
    } on CoreMethodException catch (error) {
      if (error.code == 'not_found') {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<void> init({required String home, int? sdkInt}) {
    return _command('core.init', params: {'home': home, 'sdkInt': ?sdkInt});
  }

  @override
  Future<void> releaseMemory() => _command('core.releaseMemory');

  @override
  Future<CoreStats> stats({StatsView? view}) => _call(
    'core.stats',
    (r) => CoreStats.fromJson(_object(r)),
    params: view == null ? null : {'view': view.name},
  );

  @override
  Future<CapabilitiesInfo> capabilities() =>
      _call('core.capabilities', (r) => CapabilitiesInfo.fromJson(_object(r)));

  @override
  Future<List<WarningInfo>> lastWarnings() =>
      _call('core.lastWarnings', (r) => warningsOf(_object(r)));

  @override
  Future<void> debugCrash() => _command('debug.crash');

  @override
  Future<EngineStatus> engineStatus() => client.snapshot(
    'engine.state',
    decode: (r) => EngineStatus.fromJson(_object(r)),
  );

  @override
  Stream<EngineStatus> watchEngineStatus() {
    return client
        .watch<EngineStatus, EngineStatus>(
          'engine.state',
          decodeSnapshot: (r) => EngineStatus.fromJson(_object(r)),
          decodeEvent: EngineStatus.fromJson,
        )
        .expand((frame) => [?frame.snapshot, ...frame.events]);
  }

  @override
  Future<MeshStatus> tailnetStatus() => _call(
    'mesh.status',
    (r) => MeshStatus.fromJson(_object(r)),
    params: _tailnet,
  );

  @override
  Stream<MeshStatus> watchTailnet() {
    return client
        .watch<MeshStatus, MeshStatus>(
          'mesh.watch',
          params: _tailnet,
          decodeSnapshot: (r) => MeshStatus.fromJson(_object(r)),
          decodeEvent: MeshStatus.fromJson,
        )
        .expand((frame) => [?frame.snapshot, ...frame.events]);
  }

  @override
  Future<void> logoutTailnet() => _command('mesh.logout', params: _tailnet);

  @override
  Future<void> loginTailnet() => _command('mesh.login', params: _tailnet);

  @override
  Future<MeshPingResult> pingPeer(String addr, {required Duration timeout}) =>
      _call(
        'mesh.ping',
        (r) => MeshPingResult.fromJson(_object(r)),
        params: {
          ..._tailnet,
          'addr': addr,
          'timeoutMs': timeout.inMilliseconds,
        },
      );

  @override
  Future<void> startEngine() => _command('engine.start');

  @override
  Future<void> stopEngine() => _command('engine.stop');

  @override
  Future<ConfigApplyResult> applyConfig({
    required ApplyProfile profile,
    required Map<String, String> selection,
    required CoreOptionsArg options,
    required HostSettings host,
    required JsonMap tailscaleInbound,
    int? generation,
  }) async {
    File? compiled;
    ProfilePreview? made;
    CoreMethodException? rejected;
    try {
      final String kind;
      final JsonMap fields;
      switch (profile) {
        case ComposeProfile(:final recipe):
          try {
            compiled = File(await appPath.coreTempFilePath);
            made = await profileHost.compose(recipe, output: compiled.path);
          } on CoreMethodException catch (error) {
            if (error.kind != 'rejected') rethrow;
            rejected = error;
          } catch (error, stack) {
            Error.throwWithStackTrace(
              ProfilePreparationException(error),
              stack,
            );
          }
          if (rejected case final error?) {
            kind = 'fallback';
            fields = {'reason': error.rejection};
          } else {
            final digest = made?.digest;
            if (digest == null || compiled == null) {
              throw const ProfilePreparationException(
                'Compiled profile is incomplete',
              );
            }
            kind = 'whole';
            fields = {'path': compiled.path, 'sha256': digest};
          }
        case FallbackProfile(:final reason):
          kind = 'fallback';
          fields = {'reason': reason};
      }
      final result = await _call(
        'config.apply',
        (r) => ConfigApplyResult.fromJson(_object(r)),
        generation: generation,
        params: {
          'source': {
            kind: {
              ...fields,
              'selection': selection,
              'options': options.toJson(),
              'host': host.toJson(),
              'tailscaleInbound': tailscaleInbound,
            },
          },
        },
      );
      if (rejected case final error?) {
        throw CoreMethodException(
          code: error.code,
          message: error.message,
          details: const {'kind': 'rejected', 'fellBack': true},
        );
      }
      return ConfigApplyResult(
        warnings: result.warnings,
        compose: made?.report,
        digest: made?.digest,
      );
    } finally {
      try {
        await compiled?.safeDelete();
      } on FileSystemException catch (error) {
        commonPrint.log(
          'Compiled profile cleanup: $error',
          logLevel: LogLevel.warning,
        );
      }
    }
  }

  @override
  Future<int> patchConfig(ConfigPatch patch, {int? generation}) => _call(
    'config.patch',
    (r) => _object(r)['seq'] as int,
    params: patch.toJson(),
    generation: generation,
  );

  @override
  Future<GeneralStateDto> general() =>
      _call('config.general', (r) => GeneralStateDto.fromJson(_object(r)));

  @override
  Future<TextOutput> decryptConfig(
    String profilePath,
    String key, {
    String? outputFile,
  }) => profileHost.decrypt(profilePath, key, outputFile);

  @override
  Future<ProfilePreview> previewProfile(
    Recipe recipe, {
    bool document = false,
  }) => profileHost.compose(recipe, document: document);

  @override
  Future<void> clearEffect(int profileId) =>
      profileHost.clearProviders(profileId);

  @override
  Stream<ProxyUpdate> watchProxies() {
    return client
        .watchEncoded<ProxyDelta>(
          'proxy.watch',
          decodeEvent: ProxyDelta.fromJson,
        )
        .expand(
          (frame) => [
            if (frame.snapshot case final snapshot?)
              _EncodedProxiesReset(snapshot),
            for (final delta in frame.events) ProxiesChanged(delta),
          ],
        );
  }

  @override
  Future<SelectResult> selectProxy(String group, String proxy) => _call(
    'proxy.select',
    (r) => (
      changed: _object(r)['changed'] as bool,
      seq: _object(r)['seq'] as int? ?? 0,
    ),
    params: {'group': group, 'proxy': proxy},
  );

  @override
  Future<JsonMap?> proxyDefinition(String name) => _find(
    'proxy.definition',
    (r) => _object(_object(r)['proxy']),
    params: {'name': name},
  );

  @override
  Future<DelayResult> testDelay(
    String proxy, {
    String? url,
    int? timeout,
    Future<void>? abort,
  }) => _call(
    'delay.test',
    (r) => DelayResult.fromJson(_object(r)),
    params: {'proxy': proxy, 'url': ?url, 'timeout': ?timeout},
    timeout: delayTestGuardDuration,
    abort: abort,
  );

  @override
  Future<Map<int, String>> validateProxies(List<JsonMap> proxies) => _call(
    'validate.proxies',
    (r) => indexedIssuesOf(_object(r)),
    params: {'proxies': proxies},
  );

  @override
  Future<Map<int, String>> validateFilters(List<String> filters) => _call(
    'validate.filters',
    (r) => indexedIssuesOf(_object(r)),
    params: {'filters': filters},
  );

  @override
  Future<List<JsonMap>> convertSubscription(String profilePath) =>
      profileHost.convert(profilePath);

  @override
  Future<List<String>> encodeLinks(List<JsonMap> proxies) => _call(
    'convert.encodeLinks',
    (r) => [for (final item in _object(r)['links'] as List) item as String],
    params: {'proxies': proxies},
  );

  @override
  Future<List<List<JsonMap>>> decodeLinks(List<String> lines) => _call(
    'convert.decodeLinks',
    (r) => [
      for (final line in _object(r)['results'] as List)
        [for (final proxy in line as List) _object(proxy)],
    ],
    params: {'lines': lines},
  );

  @override
  Future<List<ProviderInfo>> providers() => _call(
    'provider.list',
    (r) => [
      for (final item in _object(r)['providers'] as List)
        ProviderInfo.fromJson(_object(item)),
    ],
  );

  @override
  Future<ProviderInfo?> provider(String name) => _find(
    'provider.get',
    (r) => ProviderInfo.fromJson(_object(r)),
    params: {'name': name},
  );

  @override
  Future<void> updateProvider(String name) =>
      _command('provider.update', params: {'name': name});

  @override
  Future<void> sideLoadProvider(String name, String data) =>
      _command('provider.sideLoad', params: {'name': name, 'data': data});

  @override
  Future<TextOutput> dumpRuleSet(String profilePath, {String? outputFile}) =>
      _call(
        'ruleSet.dump',
        (r) => TextOutput.fromJson(_object(r)),
        params: {'profile': _profile(profilePath), ..._output(outputFile)},
      );

  @override
  Future<Object?> ruleList() => _call('rule.list', (r) => _object(r));

  @override
  Future<RuleSetInfoDto> inspectRuleSet(String name, {String? url}) => _call(
    'ruleSet.inspect',
    (r) => RuleSetInfoDto.fromJson(_object(r)),
    params: {'name': name, 'url': ?url},
  );

  @override
  Future<void> updateGeo(String kind) =>
      _command('geo.update', params: {'type': kind});

  @override
  Stream<TrafficSample> watchTraffic({
    int? intervalMs,
    bool onlyProxy = false,
    bool changesOnly = false,
  }) {
    return client
        .watch<TrafficSample, TrafficSample>(
          'traffic.watch',
          params: {
            'intervalMs': ?intervalMs,
            'onlyProxy': onlyProxy,
            if (changesOnly) 'changesOnly': true,
          },
          decodeSnapshot: (r) => TrafficSample.fromJson(_object(r)),
          decodeEvent: TrafficSample.fromJson,
          maxBatchMs: 0,
        )
        .expand((frame) => [?frame.snapshot, ...frame.events]);
  }

  @override
  Future<void> resetTraffic() => _command('traffic.reset');

  @override
  int? get readySession => client.readyGeneration;

  @override
  Future<UsageBatch> takeUsage() => client.callReady(
    'usage.take',
    decode: (r) => UsageBatch.fromJson(_object(r)),
  );

  @override
  Future<void> ackUsage(int id) => _command('usage.ack', params: {'id': id});

  @override
  Future<void> stopUsage() => _command('usage.stop');

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) {
    return client
        .watch<ConnectionSnapshot, ConnectionDelta>(
          'connection.watch',
          params: {if (!counters) 'counters': false},
          decodeSnapshot: (r) => ConnectionSnapshot.fromJson(_object(r)),
          decodeEvent: ConnectionDelta.fromJson,
          maxBatchMs: maxBatchMs,
        )
        .expand(
          (frame) => [
            if (frame.snapshot case final snapshot?) ConnectionsReset(snapshot),
            for (final delta in frame.events) ConnectionsChanged(delta),
          ],
        );
  }

  @override
  Future<void> closeConnections({List<int>? ids}) => _command(
    'connection.close',
    params: ids == null ? {'all': true} : {'ids': ids},
  );

  @override
  Future<void> resetNetwork() => _command('network.reset');

  @override
  Future<void> updateNetwork({
    List<String>? dnsServers,
    bool interfaceChanged = false,
  }) => _command(
    'network.update',
    params: {'dnsServers': ?dnsServers, 'interfaceChanged': interfaceChanged},
  );

  @override
  Future<void> clearDnsCache() => _command('dns.clearCache');

  @override
  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug}) {
    return client
        .watch<Object?, LogEntry>(
          'log.watch',
          params: {'level': level.name},
          decodeEvent: LogEntry.fromJson,
        )
        .map((frame) => frame.events)
        .where((events) => events.isNotEmpty);
  }

  @override
  Stream<({List<DnsEntry> entries, int dropped})> watchDns() {
    return client
        .watch<Object?, DnsEntry>('dns.watch', decodeEvent: DnsEntry.fromJson)
        .where((frame) => frame.events.isNotEmpty || frame.dropped > 0)
        .map((frame) => (entries: frame.events, dropped: frame.dropped));
  }

  @override
  Stream<RouteStampDto> watchRoute() {
    return client
        .watch<RouteStampDto, RouteStampDto>(
          'route.watch',
          decodeSnapshot: (r) => RouteStampDto.fromJson(_object(r)),
          decodeEvent: RouteStampDto.fromJson,
        )
        .expand((frame) => [?frame.snapshot, ...frame.events]);
  }

  @override
  Stream<List<CoreEventDto>> watchEvents({
    bool delays = false,
    bool state = false,
  }) {
    return client
        .watch<Object?, CoreEventDto>(
          'events.watch',
          params: {'delays': delays, 'state': state},
          decodeEvent: CoreEventDto.fromJson,
        )
        .map(
          (frame) => [
            if (frame.resynced) const EventsResynced(),
            ...frame.events,
          ],
        )
        .where((events) => events.isNotEmpty);
  }

  @override
  Future<OutboundIp> outboundIp(
    String proxy,
    List<String> urls, {
    String? reuse,
    required int timeout,
    Duration? guard,
  }) => _call(
    'probe.outboundIp',
    (r) => OutboundIp.fromJson(_object(r)),
    params: {'proxy': proxy, 'urls': urls, 'timeout': timeout, 'reuse': ?reuse},
    timeout: guard,
  );

  @override
  Future<List<ServiceItem>> checkServices(
    String proxy,
    List<String> names, {
    required int timeout,
    Duration? guard,
  }) => _call(
    'probe.services',
    (r) => [
      for (final item in _object(r)['items'] as List)
        ServiceItem.fromJson(_object(item)),
    ],
    params: {'proxy': proxy, 'names': names, 'timeout': timeout},
    timeout: guard,
  );

  @override
  Future<JsonMap?> mitmCertificate() => _call(
    'mitm.certificate',
    (r) => _object(r)['certificate'] == null
        ? null
        : _object(_object(r)['certificate']),
  );

  @override
  Future<JsonMap> generateMitmCertificate() => _call(
    'mitm.generateCertificate',
    (r) => _object(_object(r)['certificate']),
  );

  @override
  Future<JsonMap> validateMitm(JsonMap config) =>
      _call('mitm.validate', (r) => _object(r), params: {'config': config});

  @override
  Future<String> issueMitmCertificate(String host) => _call(
    'mitm.issueCertificate',
    (r) => _object(r)['pem'] as String,
    params: {'host': host},
  );

  @override
  Future<Object?> runMitmScript(String name, {Duration? guard}) => _call(
    'mitm.runScript',
    _resultOrNull,
    params: {'name': name},
    timeout: guard,
  );

  @override
  Future<Object?> mitmExchanges(int connectionId) => _call(
    'mitm.exchanges',
    _resultOrNull,
    params: {'connection': connectionId},
  );

  @override
  Future<RuleLookupMatch> matchRule(String host, {required int port}) => _call(
    'rule.match',
    (r) => RuleLookupMatch.fromJson(_object(r)),
    params: {'host': host, 'port': port},
  );

  @override
  Future<DnsLookup> queryDns(String name, {required String type}) => _call(
    'dns.query',
    (r) => DnsLookup.fromJson(_object(r)),
    params: {'name': name, 'qtype': type},
  );

  @override
  Future<MitmQueryAnswer> mitmQuery({
    MitmFilter filter = const MitmFilter(),
    int? before,
    int? limit,
    int? since,
  }) => _call(
    'mitm.query',
    (r) => MitmQueryAnswer.fromJson(_object(r)),
    params: {
      'filter': filter.toJson(),
      'before': ?before,
      'limit': ?limit,
      'since': ?since,
    },
  );

  @override
  Future<Object?> mitmExchange(int id) =>
      _find<Object?>('mitm.exchange', _resultOrNull, params: {'id': id});

  @override
  Future<Object?> mitmBody(int id, {required bool response}) => _find<Object?>(
    'mitm.body',
    _resultOrNull,
    params: {'id': id, 'response': response},
  );

  @override
  Future<T> readMitmModule<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    required T Function(JsonMap answer) read,
  }) async {
    final mapped = await _call(
      'mitm.readModule',
      _carrying(read),
      params: {
        'text': text,
        'arguments': arguments,
        'attachments': attachments,
        'language': language,
      },
    );
    if (mapped.error case final error?) {
      return Future.error(error, mapped.stack);
    }
    return mapped.value as T;
  }

  /// Made outside an async body, whose frame the closure would carry; the
  /// stack goes back as text, which any isolate can send.
  static ({T? value, Object? error, StackTrace? stack}) Function(Object? result)
  _carrying<T>(T Function(JsonMap answer) read) => (result) {
    final answer = _object(result);
    try {
      return (value: read(answer), error: null, stack: null);
    } catch (error, stack) {
      return (
        value: null,
        error: error,
        stack: StackTrace.fromString('$stack'),
      );
    }
  };

  @override
  Future<JsonMap> mitmModuleStatus() =>
      _call('mitm.moduleStatus', (r) => _object(r));

  @override
  Future<void> fetchMitmModule({String? name}) =>
      _call('mitm.fetchModule', (_) {}, params: {'name': ?name});
}

Object? _resultOrNull(Object? result) => _object(result)['result'];

final class _EncodedProxiesReset extends ProxiesReset {
  final EncodedSnapshot _snapshot;

  _EncodedProxiesReset(this._snapshot);

  @override
  late final ProxyGroupsDto groups = ProxyGroupsDto.fromJson(
    _object(_snapshot.decode()),
  );
}
