part of '../action.dart';

@Riverpod(keepAlive: true)
class GeoResourceAction extends _$GeoResourceAction {
  /// Whether each manual update announces a success; a failure always shows.
  final _manualUpdates = <GeoResource, bool>{};
  final _operations = <GeoResource, int>{};
  var _checkedDefaultFiles = false;

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  void build() {
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.connected) {
        _manualUpdates.clear();
        _operations.clear();
      }
    });
  }

  int _startUpdating(GeoResource geoResource) {
    return _operations.putIfAbsent(
      geoResource,
      () => ref
          .read(updatingKeysProvider.notifier)
          .start(geoResource.updatingKey, scope: UpdatingScope.core),
    );
  }

  void _stopUpdating(GeoResource geoResource, [int? operation]) {
    final current = _operations[geoResource];
    if (current == null || (operation != null && current != operation)) {
      return;
    }
    _operations.remove(geoResource);
    ref
        .read(updatingKeysProvider.notifier)
        .stop(geoResource.updatingKey, current);
  }

  /// Completes once the Core has accepted the update, not once it finishes.
  /// Completion arrives as a resource update through [handleCoreUpdate];
  /// callers that need it watch [isUpdatingProvider] for the key to clear.
  /// A request the Core turns down leaves an update already running as it
  /// was.
  Future<void> updateGeoResource(
    GeoResource geoResource, {
    bool announceSuccess = true,
  }) async {
    final running = _operations.containsKey(geoResource);
    final previous = _manualUpdates[geoResource];
    _manualUpdates[geoResource] = announceSuccess;
    final operation = _startUpdating(geoResource);
    try {
      await _ensureGeoSettingsApplied();
      await _core.api.updateGeo(geoResource.name);
    } catch (_) {
      if (previous != null) {
        _manualUpdates[geoResource] = previous;
      } else {
        _manualUpdates.remove(geoResource);
      }
      if (!running) {
        _stopUpdating(geoResource, operation);
      }
      rethrow;
    }
  }

  Future<void> updateMissingDefaultFiles() async {
    if (_checkedDefaultFiles ||
        ref.read(coreStatusProvider) != CoreStatus.connected ||
        !ref.read(patchClashConfigProvider).geoAutoUpdate) {
      return;
    }
    _checkedDefaultFiles = true;

    final core = _core;
    final revision = core.lifecycleRevision;
    final Map<GeoResource, String> files;
    try {
      final homePath = await appPath.homeDirPath;
      files = await Isolate.run(() => existingGeoFiles(homePath));
    } catch (error) {
      commonPrint.log(
        'Check missing Geo files: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return;
    }
    for (final type in [GeoResource.MMDB, GeoResource.ASN]) {
      if (!ref.mounted || revision != core.lifecycleRevision) return;
      if (files.containsKey(type) || !_usesDefaultSource(type)) continue;
      try {
        await _ensureGeoSettingsApplied();
        if (!ref.mounted || revision != core.lifecycleRevision) return;
        if (_usesDefaultSource(type)) {
          await core.api.updateGeo(type.name);
        }
      } catch (error) {
        commonPrint.log(
          'Update missing ${type.name}: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
  }

  bool _usesDefaultSource(GeoResource type) {
    final config = ref.read(patchClashConfigProvider);
    return config.geoAutoUpdate && config.geoXUrl[type] == defaultGeoXUrl[type];
  }

  Future<void> _ensureGeoSettingsApplied() async {
    final sync = ref.read(coreStateSyncProvider);
    if (!sync.needsGeoSettingsPatch && !sync.applying) return;
    await ref.read(setupActionProvider.notifier)._ensureGeoSettingsApplied(ref);
  }

  /// A fetch the Core cut short for a newer config or its shutdown ends
  /// without a banner: nothing failed that the user could act on.
  void handleCoreUpdate(String geoType, ResourcePhase phase, String error) {
    final geoResource = GeoResource.fromJson(geoType.toLowerCase());
    final updating = phase == ResourcePhase.updating;
    final announceSuccess = updating
        ? null
        : _manualUpdates.remove(geoResource);
    if (phase == ResourcePhase.failed) {
      if (announceSuccess != null && error != resourceSuperseded) {
        dialogs.showBanner(error, level: BannerLevel.error);
      }
    } else if (announceSuccess == true) {
      final l10n = currentAppLocalizations;
      final message = phase == ResourcePhase.unchanged
          ? l10n.geoSkipped(geoResource.name)
          : l10n.geoUpdated(geoResource.name);
      dialogs.showBanner(message);
    }
    if (updating) {
      _startUpdating(geoResource);
    } else {
      _stopUpdating(geoResource);
    }
  }

  /// An update whose end was among the events lost can be asked about
  /// nowhere, so its key would never clear; it is let go and may run again.
  void forgetUpdates() {
    for (final geoResource in List.of(_operations.keys)) {
      _stopUpdating(geoResource);
    }
    _manualUpdates.clear();
  }

  void updateGeoResourceUrl(GeoResource geoResource, String newUrl) {
    if (!newUrl.isUrl) {
      throw ArgumentError.value(newUrl, 'newUrl', 'Not a valid URL');
    }
    ref.read(patchClashConfigProvider.notifier).update((state) {
      return state.copyWith(geoXUrl: {...state.geoXUrl, geoResource: newUrl});
    });
  }
}

extension _SetupGeoSettings on SetupAction {
  Future<void> _ensureGeoSettingsApplied(Ref ref) async {
    final sync = ref.read(coreStateSyncProvider);
    final result = await _setupScheduler.run(() async {
      if (sync.hasPendingPatch) {
        debouncer.cancel(FunctionTag.updateConfig);
        return _patchConfig();
      }
      if (!sync.needsGeoSettingsPatch) return SetupResult.applied;

      final core = _core;
      final session = core.session;
      if (session == null && core.bindsSessions) {
        return const SetupWithoutSession();
      }
      final revision = sync.geoPatchRevision;
      await core.updateConfig(
        ConfigPatch(geoxUrl: ref.read(patchClashConfigProvider).geoXUrl.raw),
        generation: session?.connectionGeneration,
      );
      sync.geoSettingsPatched(revision);
      return SetupResult.applied;
    });
    if (!await _settleSetup(result)) {
      throw StateError('Failed to apply Geo resource settings to the core');
    }
  }
}
