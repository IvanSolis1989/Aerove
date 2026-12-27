part of '../action.dart';

@Riverpod(keepAlive: true)
class CommonAction extends _$CommonAction {
  CoreController get _core => ref.read(coreHandlerProvider);
  bool _isUpdatingTraffic = false;
  bool _isHandlingUpdate = false;
  int _trafficRevision = 0;
  bool? _nativeUsageSupported;
  bool _ledgerWarning = false;
  @visibleForTesting
  LocalUsageLedger? localUsageLedgerOverride;
  LocalUsageLedger get _usageLedger =>
      localUsageLedgerOverride ?? localUsageLedger;

  @override
  void build() {
    ref.listen(appVisibleProvider, (_, next) {
      _trafficRevision++;
      if (!next) unawaited(_flushLocalUsage());
    });
    ref.listen(trafficDemandProvider, (_, next) {
      _trafficRevision++;
      if (!next.contains(TrafficNeed.traffic)) unawaited(_flushLocalUsage());
    });
    ref.listen(coreHandlerProvider, (_, _) {
      _trafficRevision++;
      _nativeUsageSupported = null;
    });
    ref.listen(coreStatusProvider, (_, _) {
      _trafficRevision++;
      _nativeUsageSupported = null;
      unawaited(_flushLocalUsage());
    });
    ref.listen(isStartProvider, (_, next) {
      _trafficRevision++;
      if (!next) unawaited(_flushLocalUsage());
    });
    ref.onDispose(() {
      _trafficRevision++;
      unawaited(_flushLocalUsage());
    });
    ref.listen(appSettingProvider, (previous, next) {
      if (previous?.showTrayTitle != next.showTrayTitle ||
          previous?.onlyStatisticsProxy != next.onlyStatisticsProxy) {
        _trafficRevision++;
      }
    });
    ref.listen(safeModeProvider, (_, _) => _trafficRevision++);
  }

  bool get _trafficVisible =>
      (ref.read(appVisibleProvider) &&
          ref.read(trafficDemandProvider).contains(TrafficNeed.traffic)) ||
      (system.isMacOS &&
          !ref.read(safeModeProvider) &&
          ref.read(appSettingProvider).showTrayTitle);

  void toggleRunning() {
    final running = !ref.read(isStartProvider);
    unawaited(
      globalState.safeRun(
        () => ref
            .read(setupActionProvider.notifier)
            .setRunning(
              running,
              initialize: running && !ref.read(initProvider),
            ),
      ),
    );
  }

  void updateSpeedStatistics() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(showTrayTitle: !state.showTrayTitle));
  }

  void updateMonochromeTrayIcon() {
    ref
        .read(appSettingProvider.notifier)
        .update(
          (state) =>
              state.copyWith(monochromeTrayIcon: !state.monochromeTrayIcon),
        );
  }

  void updateMode() => ref.read(setupActionProvider.notifier).cycleMode();

  Future<void> updateTraffic() async {
    if (_isUpdatingTraffic || !_trafficVisible) {
      return;
    }
    _isUpdatingTraffic = true;
    final revision = _trafficRevision;
    final core = _core;
    bool current() =>
        ref.mounted &&
        _trafficVisible &&
        revision == _trafficRevision &&
        identical(core, _core);
    try {
      final onlyStatisticsProxy = ref
          .read(appSettingProvider)
          .onlyStatisticsProxy;
      final (traffic, usage) = await (
        _readTraffic(() => core.getTraffic(onlyStatisticsProxy)),
        _readUsage(core, onlyStatisticsProxy, current),
      ).wait;
      if (!current()) {
        return;
      }
      FramePacer.publish(this, () {
        if (!ref.mounted || !_trafficVisible || revision != _trafficRevision) {
          return;
        }
        if (traffic != null) {
          ref.read(trafficsProvider.notifier).addTraffic(traffic);
        }
        if (usage.total != null) {
          ref.read(totalTrafficProvider.notifier).value = usage.total!;
        }
      });
      if (usage.snapshot case final snapshot?) {
        try {
          await _usageLedger.observe(snapshot, isCurrent: current);
          _ledgerWarning = false;
        } catch (error) {
          _reportLedgerFailure(error);
        }
      }
    } finally {
      _isUpdatingTraffic = false;
    }
  }

  Future<({Traffic? total, NativeUsageSnapshot? snapshot})> _readUsage(
    CoreController core,
    bool onlyProxy,
    bool Function() current,
  ) async {
    if (_nativeUsageSupported != false) {
      try {
        final snapshot = await core.getNativeUsageSnapshot();
        if (current()) _nativeUsageSupported = true;
        final value = onlyProxy ? snapshot.proxy : snapshot.all;
        return (
          total: Traffic(up: value.up, down: value.down),
          snapshot: snapshot,
        );
      } on CoreMethodException catch (error) {
        if (!{
          'not_implemented',
          'implementation_missing',
          'bad_method',
        }.contains(error.code)) {
          commonPrint.log(
            'Native usage snapshot unavailable: $error',
            logLevel: coreFailureLogLevel(error),
          );
          return (total: null, snapshot: null);
        }
        if (!current()) return (total: null, snapshot: null);
        _nativeUsageSupported = false;
      } catch (error) {
        commonPrint.log(
          'Native usage snapshot invalid: $error',
          logLevel: coreFailureLogLevel(error),
        );
        return (total: null, snapshot: null);
      }
    }
    // Compatibility only. Unqualified legacy totals never enter the persistent ledger.
    return (
      total: await _readTraffic(() => core.getTotalTraffic(onlyProxy)),
      snapshot: null,
    );
  }

  void _reportLedgerFailure(Object error) {
    if (_ledgerWarning) return;
    _ledgerWarning = true;
    commonPrint.log(
      'Local usage checkpoint not confirmed: $error',
      logLevel: LogLevel.warning,
    );
  }

  Future<void> _flushLocalUsage() async {
    try {
      await _usageLedger.flush();
    } catch (error) {
      _reportLedgerFailure(error);
    }
  }

  Future<Traffic?> _readTraffic(Future<Traffic> Function() request) async {
    try {
      return await request();
    } catch (error) {
      commonPrint.log(
        'updateTraffic error: $error',
        logLevel: coreFailureLogLevel(error),
      );
      return null;
    }
  }

  Future<bool> autoCheckUpdate() async {
    if (!ref.read(appSettingProvider).autoCheckUpdate) return false;
    final Map<String, dynamic>? res;
    try {
      res = await request.checkForUpdate();
    } catch (error) {
      commonPrint.log(
        'checkForUpdate failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
    if (res == null) return false;
    final tag = res['tag_name'] as String;
    if (await preferences.getPromptedUpdateTag() == tag) return true;
    await preferences.savePromptedUpdateTag(tag);
    await checkUpdateResultHandle(data: res);
    return true;
  }

  TextSpan _releaseSpan(BuildContext context, String tagName, String? body) {
    final version = parseReleaseChangelog(body, tagName: tagName);
    final notes = releaseNotesText(body, tagName: tagName);
    return TextSpan(
      text: '$tagName \n',
      style: AppTextStyle.title2.of(context),
      children: version == null || version.isEmpty
          ? [
              TextSpan(text: '\n', style: AppTextStyle.subheadline.of(context)),
              if (notes.isEmpty)
                TextSpan(
                  text: currentAppLocalizations.updateNotesUnavailable,
                  style: AppTextStyle.subheadline.of(context),
                )
              else
                for (final line in notes.split('\n'))
                  TextSpan(
                    text: '${line.replaceFirst(RegExp(r'^#{1,6}\s+'), '')}\n',
                    style: AppTextStyle.subheadline.of(
                      context,
                      emphasized: line.startsWith('#'),
                    ),
                  ),
            ]
          : _changelogSpans(context, version),
    );
  }

  List<TextSpan> _changelogSpans(
    BuildContext context,
    ChangelogVersion version,
  ) {
    return [
      for (final group in version.visibleGroups) ...[
        TextSpan(
          text:
              '\n${changelogGroupTitle(currentAppLocalizations, group.type)}\n',
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(
                color: group.type == ChangelogType.breaking
                    ? context.colorScheme.error
                    : context.colorScheme.onSurface,
              ),
        ),
        for (final entry in group.entries)
          TextSpan(
            text: '• ${entry.text}\n',
            style: AppTextStyle.subheadline.of(context),
          ),
      ],
    ];
  }

  Future<void> checkUpdateResultHandle({
    Map<String, dynamic>? data,
    bool isUser = false,
  }) async {
    if (_isHandlingUpdate) return;
    _isHandlingUpdate = true;
    try {
      if (data != null) {
        final context = globalState.navigatorKey.currentContext;
        if (context == null || !context.mounted) return;
        final res = await dialogs.showMessage(
          title: currentAppLocalizations.discoverNewVersion,
          message: _releaseSpan(
            context,
            data['tag_name'] as String,
            data['body'] as String?,
          ),
          confirmText: currentAppLocalizations.goDownload,
          cancelText: isUser ? null : currentAppLocalizations.noLongerRemind,
          autofocusConfirm: true,
        );
        if (!ref.mounted) return;
        if (res == true) {
          await globalState.safeRun(() async {
            try {
              final androidApp = app;
              if (androidApp != null) {
                final asset = selectAndroidUpdateAsset(
                  data,
                  await androidApp.getSupportedAbis(),
                );
                if (asset == null) {
                  throw MessageException(
                    currentAppLocalizations.updateAssetUnavailable,
                  );
                }
                await androidApp.downloadUpdate(asset.url, asset.name);
                dialogs.showNotifier(
                  currentAppLocalizations.updateDownloadStarted,
                );
              } else {
                final opened = await launchUrl(
                  standardReleasePage(data),
                  mode: LaunchMode.externalApplication,
                );
                if (!opened) {
                  throw MessageException(
                    currentAppLocalizations.updateDownloadFailed,
                  );
                }
              }
            } on MessageException {
              rethrow;
            } catch (error) {
              commonPrint.log(
                'Update download failed: ${compactError(error)}',
                logLevel: LogLevel.warning,
              );
              throw MessageException(
                currentAppLocalizations.updateDownloadFailed,
              );
            }
          });
        } else if (!isUser && res == false) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(autoCheckUpdate: false));
        }
      } else if (isUser) {
        unawaited(
          dialogs.showMessage(
            title: currentAppLocalizations.checkUpdate,
            message: TextSpan(text: currentAppLocalizations.checkUpdateError),
          ),
        );
      }
    } finally {
      _isHandlingUpdate = false;
    }
  }
}
