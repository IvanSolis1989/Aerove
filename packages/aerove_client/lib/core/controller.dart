import 'package:fl_clash/product.dart';
import 'package:fl_clash/common/subscription_compatibility.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/spill.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart'
    show visibleForTesting, ValueListenable, ValueNotifier;
import 'package:flutter/services.dart';
import 'package:path/path.dart';

class CoreController {
  static CoreController? _instance;
  late CoreHandlerInterface _interface;

  CoreController._internal() {
    _interface = ClientProduct.createBackend();
    if (ClientProduct.current.expectedCoreId != 'mihomo' &&
        (_interface is CoreLib || _interface is CoreService)) {
      throw StateError(
        'Mihomo backend cannot serve ${ClientProduct.current.id}',
      );
    }
  }

  @visibleForTesting
  CoreController.test(this._interface) {
    _instance = this;
  }

  @visibleForTesting
  CoreController.scoped(this._interface);

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory CoreController() {
    _instance ??= CoreController._internal();
    return _instance!;
  }

  Future<CoreLifecycleResult> start() {
    _invalidateConnections();
    return _interface.start().whenComplete(_invalidateConnections);
  }

  Future<CoreLifecycleResult> restart() {
    _invalidateConnections();
    return _interface.restart().whenComplete(_invalidateConnections);
  }

  Future<CoreLifecycleResult> stop() {
    _invalidateConnections();
    return _interface.stop().whenComplete(_invalidateConnections);
  }

  Future<CoreLifecycleResult> close() {
    _invalidateConnections();
    return _interface.close().whenComplete(_invalidateConnections);
  }

  static Future<void> ensureHomeDir() async {
    final homePath = await appPath.homeDirPath;
    final homeDir = Directory(homePath);
    final isExists = await homeDir.exists();
    if (!isExists) {
      await homeDir.create(recursive: true);
    }
    await system.grantHomeDirAccess(homePath);
  }

  static Future<void> initGeo() async {
    final homePath = await appPath.homeDirPath;
    final geoAssets = ClientProduct.current.resources.geoAssets;
    try {
      for (final entry in geoAssets.entries) {
        final geoFileName = entry.key;
        final geoFile = File(join(homePath, geoFileName));
        final isExists = await geoFile.exists();
        if (isExists) {
          continue;
        }
        final data = await rootBundle.load(entry.value);
        final List<int> bytes = data.buffer.asUint8List();
        await geoFile.writeAsBytes(bytes, flush: true);
      }
    } catch (e) {
      commonPrint.log(
        'Failed to initialize geo data: $e',
        logLevel: LogLevel.error,
      );
      rethrow;
    }
  }

  Future<bool> init(int version) async {
    await ensureHomeDir();
    await initGeo();
    final homeDirPath = await appPath.homeDirPath;
    return _interface.init(InitParams(homeDir: homeDirPath, version: version));
  }

  FutureOr<bool> get isInit => _interface.isInit;

  Future<String> validateConfig(String path) async {
    final res = await _interface.validateConfig(path);
    return res;
  }

  /// An age-encrypted config is rewritten in place into its plaintext, and a
  /// share-link list into a config of its proxies.
  Future<String> validateProfile(
    String path, [
    String ageSecretKey = '',
    void Function(SubscriptionCompatibilityReport)? onCompatibility,
    bool? trustInbounds,
  ]) async {
    final file = File(path);
    if (await file.isAgeEncrypted) {
      if (ageSecretKey.isEmpty) {
        throw const AgeSecretKeyRequiredException();
      }
      await file.safeWriteAsString(
        await _interface.decryptConfig(path, ageSecretKey),
      );
    }
    Future<String> validateSource() async {
      if (ClientProduct.current.expectedCoreId != 'meow-rs')
        return validateConfig(path);
      if (await file.length() > 4 * 1024 * 1024) return validateConfig(path);
      final projection = await projectSubscriptionYamlTask(
        await file.readAsString(),
        coreId: 'meow-rs',
      );
      final candidate = File(await appPath.tempFilePath);
      try {
        final config = trustInbounds == null
            ? projection.config
            : sanitizeSubscriptionConfig(
                projection.config,
                trustInbounds: trustInbounds,
                coreId: 'meow-rs',
              ).config;
        await candidate.safeWriteAsString(await encodeYamlTask(config));
        final message = await validateConfig(candidate.path);
        if (message.isEmpty) onCompatibility?.call(projection.report);
        return message;
      } finally {
        await candidate.safeDelete();
      }
    }

    final String message;
    try {
      message = await validateSource();
    } on SubscriptionSourceFormatException {
      final proxies = await _interface.convertProxies(path);
      if (proxies.isEmpty) rethrow;
      await file.safeWriteAsString(await encodeYamlTask({'proxies': proxies}));
      return validateSource();
    }
    if (ClientProduct.current.expectedCoreId == 'meow-rs') return message;
    if (message.isEmpty) {
      return message;
    }
    final List<Map<String, dynamic>> proxies;
    try {
      proxies = await _interface.convertProxies(path);
    } on Exception {
      return message;
    }
    if (proxies.isEmpty) {
      return message;
    }
    await file.safeWriteAsString(await encodeYamlTask({'proxies': proxies}));
    return validateSource();
  }

  Future<List<String>> validateProxies(List<Map<String, dynamic>> proxies) {
    if (proxies.isEmpty) {
      return Future.value(const []);
    }
    return _interface.validateProxies(proxies);
  }

  Future<List<String>> validateFilters(List<String> filters) {
    if (filters.isEmpty) {
      return Future.value(const []);
    }
    return _interface.validateFilters(filters);
  }

  Future<List<int>> matchFilters(
    String requestId,
    List<String> patterns,
    List<String> names, {
    int timeoutMillis = 10000,
  }) => _interface.matchFilters(
    requestId,
    patterns,
    names,
    timeoutMillis: timeoutMillis,
  );

  Future<bool> cancelFilterMatch(String requestId) =>
      _interface.cancelFilterMatch(requestId);

  Future<List<String>> encodeShareLinks(List<Map<String, dynamic>> proxies) {
    if (proxies.isEmpty) {
      return Future.value(const []);
    }
    return _interface.encodeShareLinks(proxies);
  }

  Future<List<List<Map<String, dynamic>>>> decodeShareLinks(
    List<String> lines,
  ) {
    if (lines.isEmpty) {
      return Future.value(const []);
    }
    return _interface.decodeShareLinks(lines);
  }

  Future<String> validateConfigWithData(List<int> data) async {
    final path = await appPath.tempFilePath;
    final file = File(path);
    await file.safeWriteAsBytes(data);
    final res = await _interface.validateConfig(path);
    await File(path).safeDelete();
    return res;
  }

  Future<String> updateConfig(UpdateParams updateParams) async {
    return _interface.updateConfig(updateParams);
  }

  Future<String> setupConfig({
    required SetupParams params,
    SharedState? sharedState,
    Future<void> Function()? preloadInvoke,
    ValueListenable<bool>? cancellation,
    void Function(CoreRequestQuiescence state)? observeQuiescence,
  }) async {
    if (sharedState != null && _interface is! StagedCoreSetup) {
      throw StateError('Shared setup state requires a staged core');
    }
    final arguments = {
      ...params.toJson(),
      if (sharedState != null)
        'shared-state': sharedState.needSyncSharedState.toJson(),
    };
    Future<String> invoke() async {
      if (cancellation == null && sharedState == null) {
        return _interface.setupConfig(params);
      }
      final owner = _interface;
      if (cancellation != null && owner is! CancellableCoreRequest) {
        throw StateError('Core does not support cancellable setup requests');
      }
      final result = cancellation == null
          ? await owner.invokeMethod<String>(
              method: CoreMethod.setupConfig,
              arguments: arguments,
            )
          : await (owner as CancellableCoreRequest)
                .invokeCancellableMethod<String>(
                  method: CoreMethod.setupConfig,
                  arguments: arguments,
                  cancellation: cancellation,
                  observeQuiescence: observeQuiescence,
                );
      if (result == null)
        throw const CoreMethodException(
          code: 'no_response',
          message: 'Core did not answer setupConfig',
        );
      return result;
    }

    if (preloadInvoke == null) {
      return invoke();
    }
    if (_interface is StagedCoreSetup) {
      // Meow startListener invalidates in-flight calls and requires a staged
      // snapshot. Concurrent preload would cancel this very setup request.
      final result = await invoke();
      if (result.isNotEmpty) return result;
      if (cancellation?.value == true) {
        throw const CoreMethodException(
          code: 'cancelled',
          message: 'Setup was cancelled before listener start',
        );
      }
      await preloadInvoke();
      return result;
    }
    final (result, _) = await (invoke(), preloadInvoke()).wait;
    return result;
  }

  Future<AppliedSetup?> getAppliedSetup() => _interface.getAppliedSetup();

  Future<bool> refreshMeowRuleModules({
    required bool manual,
    required ValueListenable<bool> cancellation,
    void Function(CoreRequestQuiescence state)? observeQuiescence,
  }) async {
    final owner = _interface;
    if (ClientProduct.current.expectedCoreId != 'meow-rs' ||
        owner is! CancellableCoreRequest) {
      throw StateError('Rule module maintenance requires Meow');
    }
    final result = await (owner as CancellableCoreRequest)
        .invokeCancellableMethod<bool>(
          method: CoreMethod.refreshRuleModules,
          arguments: {'manual': manual},
          cancellation: cancellation,
          observeQuiescence: observeQuiescence,
        );
    if (result == null) {
      throw const CoreMethodException(
        code: 'no_response',
        message: 'Meow did not confirm rule module maintenance',
      );
    }
    return result;
  }

  Future<({SetupRecord applied, String revision})>
  readMeowProviderApplied() async {
    if (ClientProduct.current.expectedCoreId != 'meow-rs') {
      throw StateError('Meow provider context is unavailable for this core');
    }
    final raw = await _interface.invokeMethod<Map<String, dynamic>>(
      method: CoreMethod.getAppliedSetup,
    );
    final revision = raw?['revision'];
    final applied = raw?['applied'];
    if (revision is! String || revision.isEmpty || applied is! Map) {
      throw const CoreMethodException(
        code: 'not_running',
        message: 'No actual applied provider runtime is available',
      );
    }
    return (
      applied: SetupRecord.fromJson(Map<String, dynamic>.from(applied)),
      revision: revision,
    );
  }

  Future<Map<String, dynamic>> invokeMeowProviderSource(
    Map<String, dynamic> request, {
    ValueListenable<bool>? cancellation,
    void Function(CoreRequestQuiescence state)? observeQuiescence,
  }) async {
    if (ClientProduct.current.expectedCoreId != 'meow-rs')
      throw StateError('Provider source transactions require Meow');
    Map? reply;
    if (cancellation == null) {
      reply = await _interface.invokeMethod<Map>(
        method: CoreMethod.updateExternalProvider,
        arguments: request,
      );
    } else {
      final owner = _interface;
      if (owner is! CancellableCoreRequest)
        throw StateError(
          'Core does not support cancellable provider source requests',
        );
      reply = await (owner as CancellableCoreRequest)
          .invokeCancellableMethod<Map>(
            method: CoreMethod.updateExternalProvider,
            arguments: request,
            cancellation: cancellation,
            observeQuiescence: observeQuiescence,
          );
    }
    if (reply == null)
      throw const CoreMethodException(
        code: 'no_response',
        message: 'Core did not answer the provider source transaction',
      );
    return Map<String, dynamic>.from(reply);
  }

  Future<bool> refreshAppliedSetup(SetupParams params) =>
      _interface.refreshAppliedSetup(params);

  Future<List<Group>> getProxiesGroups({
    required ProxiesSortType sortType,
    required DelayMap delayMap,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
  }) async {
    final proxiesData = await _interface.getProxies();
    return toGroupsTask(
      ComputeGroupsState(
        proxiesData: proxiesData,
        sortType: sortType,
        delayMap: delayMap,
        selectedMap: selectedMap,
        defaultTestUrl: defaultTestUrl,
      ),
    );
  }

  Future<ChangeProxyResult> changeProxy(ChangeProxyParams changeProxyParams) {
    return _interface.changeProxy(changeProxyParams);
  }

  Future<RouteSnapshot?> watchRoute(bool watch) {
    return _interface.watchRoute(watch);
  }

  Future<RouteCheck?> checkRoutes(CheckRoutesParams params) {
    return _interface.checkRoutes(params);
  }

  Future<void> setUiTelemetryActive(bool active) {
    return _interface.setUiTelemetryActive(active);
  }

  List<TrackerInfo>? _connections;
  final _connectionsClock = Stopwatch()..start();
  Duration? _connectionsRead;
  Future<List<TrackerInfo>>? _connectionsPending;
  int _connectionsRevision = 0;

  void _invalidateConnections() {
    _interface.clearConnectionCache();
    _connectionsRevision++;
    _connections = null;
    _connectionsRead = null;
    _connectionsPending = null;
  }

  Future<List<TrackerInfo>> getConnections() {
    final cached = _connections;
    final read = _connectionsRead;
    if (cached != null &&
        read != null &&
        _connectionsClock.elapsed - read < const Duration(seconds: 1)) {
      return Future.value(cached);
    }
    return _connectionsPending ??= _readConnections(_connectionsRevision);
  }

  Future<List<TrackerInfo>> _readConnections(int revision) async {
    try {
      final items = await _interface.getConnections();
      if (revision == _connectionsRevision) {
        _connections = List.unmodifiable(items);
        _connectionsRead = _connectionsClock.elapsed;
      }
      return items;
    } finally {
      if (revision == _connectionsRevision) _connectionsPending = null;
    }
  }

  Future<int> getConnectionCount() async {
    return _interface.getConnectionCount();
  }

  Future<void> closeConnection(String id) async {
    _invalidateConnections();
    try {
      await _interface.closeConnection(id);
    } finally {
      _invalidateConnections();
    }
  }

  Future<void> closeConnections() async {
    _invalidateConnections();
    try {
      await _interface.closeConnections();
    } finally {
      _invalidateConnections();
    }
  }

  Future<void> resetConnections() async {
    _invalidateConnections();
    try {
      await _interface.resetConnections();
    } finally {
      _invalidateConnections();
    }
  }

  Future<bool> clearDnsCache() async {
    return _interface.clearDnsCache();
  }

  Future<List<ExternalProvider>> getExternalProviders() async {
    return _interface.getExternalProviders();
  }

  Future<ExternalProvider?> getExternalProvider(
    String externalProviderName,
  ) async {
    return _interface.getExternalProvider(externalProviderName);
  }

  Future<MeowGeoReply> updateGeoPrepared(MeowGeoRequest request) =>
      _interface.updateGeoPrepared(request);

  Future<String> updateGeoData(String type) {
    return _interface.updateGeoData(type);
  }

  Future<String> sideLoadExternalProvider({
    required String providerName,
    required String data,
  }) {
    return _interface.sideLoadExternalProvider(
      providerName: providerName,
      data: data,
    );
  }

  Future<String> dumpRuleSet(String path) {
    return _interface.dumpRuleSet(path);
  }

  Future<RuleSetInfo> compileRuleSet(
    String name, {
    String url = '',
    void Function(CoreRequestQuiescence state)? observeQuiescence,
    void Function(String digest)? inspectedDigest,
  }) async {
    if (ClientProduct.current.expectedCoreId != 'meow-rs')
      return _interface.compileRuleSet(name, url: url);
    final owner = _interface;
    if (owner is! CancellableCoreRequest)
      throw StateError('Meow compile requires a joined request owner');
    final cancellation = ValueNotifier<bool>(false);
    try {
      final data = await (owner as CancellableCoreRequest)
          .invokeCancellableMethod<Map>(
            method: CoreMethod.compileRuleSet,
            arguments: {'name': name, 'url': url},
            cancellation: cancellation,
            observeQuiescence: observeQuiescence,
          );
      if (data == null)
        throw StateError('Meow did not inspect the rule candidate');
      final digest = data['sourceSha256'];
      if (digest is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest))
        throw StateError('Meow inspection has no exact source digest');
      inspectedDigest?.call(digest);
      return (
        behavior: RuleProviderBehavior.values.byName(
          data['behavior'] as String,
        ),
        format: RuleProviderFormat.values.byName(data['format'] as String),
      );
    } finally {
      cancellation.dispose();
    }
  }

  Future<String> updateExternalProvider({required String providerName}) async {
    return _interface.updateExternalProvider(providerName);
  }

  Future<bool> startListener() async {
    return _interface.startListener();
  }

  Future<bool> stopListener() async {
    return _interface.stopListener();
  }

  Future<bool> parkListener() async {
    _invalidateConnections();
    try {
      return await _interface.parkListener();
    } finally {
      _invalidateConnections();
    }
  }

  Future<bool> adoptListener() => _interface.adoptListener();

  Future<Delay?> getDelay(
    String url,
    String proxyName,
    Duration timeout,
  ) async {
    return _interface.asyncTestDelay(url, proxyName, timeout);
  }

  Future<List<Delay>> getLatestDelays() => _interface.getLatestDelays();

  Future<ProbeResult?> probe(ProbeParams params) => _interface.probe(params);

  Future<OutboundIpResult?> outboundIp(OutboundIpParams params) =>
      _interface.outboundIp(params);

  Future<List<ServiceCheckItem>> serviceCheck(ServiceCheckParams params) =>
      _interface.serviceCheck(params);

  Future<String> getConfigJson(
    int id, {
    bool projectCompatibility = true,
  }) async {
    final path = await appPath.getProfilePath(id.toString());
    final text = await readSpilledText(await _interface.getConfig(path));
    if (!projectCompatibility ||
        ClientProduct.current.expectedCoreId != 'meow-rs') {
      return text;
    }
    return jsonEncode(
      (await projectSubscriptionYamlTask(text, coreId: 'meow-rs')).config,
    );
  }

  Future<Map<String, dynamic>> getProfileOutbounds(int id) async {
    return _interface.getProfileOutbounds(
      await appPath.getProfilePath(id.toString()),
    );
  }

  Future<Map<String, dynamic>?> getProxyDefinition(String name) {
    return _interface.getProxyDefinition(name);
  }

  Future<String> buildProfile(SetupBase base) async {
    return readSpilledText(await _interface.buildProfile(base));
  }

  Future<({ProfileBase base, String path})> getProfileBase(int id) async {
    final path = await appPath.getProfilePath(id.toString());
    final base = await _interface.getProfileBase(path);
    final config = Map<String, dynamic>.from(base.config)..remove('rule');
    return (base: base.copyWith(config: config), path: path);
  }

  Future<Traffic> getTraffic(bool onlyStatisticsProxy) async {
    return _interface.getTraffic(onlyStatisticsProxy);
  }

  Future<Traffic> getTotalTraffic(bool onlyStatisticsProxy) async {
    return _interface.getTotalTraffic(onlyStatisticsProxy);
  }

  Future<NativeUsageSnapshot> getNativeUsageSnapshot() =>
      _interface.getNativeUsageSnapshot();

  Future<CoreMemoryStats?> getMemoryStats() async {
    return _interface.getMemoryStats();
  }

  void resetTraffic() {
    _interface.resetTraffic();
  }

  void startLog() {
    _interface.startLog();
  }

  void stopLog() {
    _interface.stopLog();
  }

  Future<void> requestGc() async {
    if (!await _interface.forceGc()) {
      throw const CoreMethodException(
        code: 'operation_failed',
        message: 'Core did not confirm memory reclamation',
      );
    }
  }

  Future<void> crash() async {
    await _interface.crash();
  }

  Future<String> clearEffect(int profileId) async {
    return _interface.clearEffect(profileId);
  }
}

final coreController = CoreController();
