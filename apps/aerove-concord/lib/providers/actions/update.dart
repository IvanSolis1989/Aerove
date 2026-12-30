part of '../action.dart';

@Riverpod(keepAlive: true)
class UpdateAction extends _$UpdateAction {
  CancelToken? _cancelToken;
  Future<void>? _restoring;
  bool _automaticDownload = false;
  bool _channelCheckPending = false;
  bool _channelCheckScheduled = false;

  @override
  void build() {
    ref.listen(appSettingProvider, (previous, settings) {
      if (previous?.updateChannel != settings.updateChannel) {
        _channelCheckPending = settings.autoCheckUpdate;
      }
      switch (_state) {
        case UpdateDownloading(:final tag):
          if ((!settings.autoCheckUpdate && _automaticDownload) ||
              !allowsUpdateTag(tag, settings.updateChannel)) {
            cancelDownload();
          }
        case UpdateReady(:final tag):
          if (!allowsUpdateTag(tag, settings.updateChannel)) {
            unawaited(discard());
          }
        default:
          break;
      }
      _scheduleChannelCheck();
    });
  }

  UpdateState get _state => ref.read(appUpdateStateProvider);

  set _state(UpdateState value) {
    ref.read(appUpdateStateProvider.notifier).value = value;
    _scheduleChannelCheck();
  }

  bool get _isDevelopmentApk =>
      selfUpdateAsset?.os == ReleaseOs.android &&
      globalState.packageInfo.packageName != packageName;

  UpdateChannel get _channel => ref.read(appSettingProvider).updateChannel;

  void _scheduleChannelCheck() {
    if (!_channelCheckPending || _channelCheckScheduled) return;
    _channelCheckScheduled = true;
    scheduleMicrotask(() {
      _channelCheckScheduled = false;
      if (!ref.mounted || !_channelCheckPending || _restoring != null) return;
      final current = _state;
      if (current is! UpdateIdle && current is! UpdateReady) return;
      _channelCheckPending = false;
      if (!ref.read(appSettingProvider).autoCheckUpdate || _isDevelopmentApk) {
        return;
      }
      _state = const UpdateChecking(user: false);
      unawaited(_check(retained: current is UpdateReady ? current : null));
    });
  }

  /// The only way in: whatever is already going on answers it, so there is
  /// never a second request, prompt or download.
  Future<UpdateCheckOutcome> checkUpdate({bool user = false}) {
    if (_restoring case final restoring?) {
      return restoring.then((_) => checkUpdate(user: user));
    }
    switch (_state) {
      case UpdateChecking(user: final asked):
        if (user && !asked) {
          _state = const UpdateChecking(user: true);
        }
        return Future.value(UpdateCheckOutcome.settled);
      case UpdatePrompted():
        return Future.value(UpdateCheckOutcome.settled);
      case UpdateDownload():
        return Future.value(
          user ? UpdateCheckOutcome.downloading : UpdateCheckOutcome.settled,
        );
      case UpdateIdle():
        break;
    }
    if (!user &&
        (!ref.read(appSettingProvider).autoCheckUpdate || _isDevelopmentApk)) {
      return Future.value(UpdateCheckOutcome.settled);
    }
    _state = UpdateChecking(user: user);
    return _check();
  }

  Future<UpdateCheckOutcome> _check({UpdateReady? retained}) async {
    _channelCheckPending = false;
    final channel = _channel;
    Map<String, dynamic>? release;
    final asset = selfUpdateAsset;
    final compatible = compatibleUpdateAssets;
    try {
      release = await request.checkForUpdate(
        channel,
        installedVersion: globalState.packageInfo.version,
        assets: compatible,
      );
    } catch (error) {
      commonPrint.log(
        'checkForUpdate failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      if (channel == _channel && _askedByUser) {
        _report(currentAppLocalizations.checkUpdate, error);
      }
      return _finishCheck(channel, retained);
    }
    if (release == null || release['tag_name'] == retained?.tag) {
      if (channel == _channel && _askedByUser && retained == null) {
        unawaited(
          dialogs.showAlert(
            title: currentAppLocalizations.checkUpdate,
            message: TextSpan(text: currentAppLocalizations.checkUpdateError),
          ),
        );
      }
      return _finishCheck(channel, retained);
    }
    final tag = release['tag_name'] as String;
    final name = asset == null || _isDevelopmentApk
        ? null
        : chooseUpdateAsset(tag, compatible, release['assets']);
    if (name != null &&
        asset?.os == ReleaseOs.android &&
        !_askedByUser &&
        _updateStillRequested(tag, channel) &&
        await _canAutoDownloadApk() &&
        !_askedByUser &&
        _updateStillRequested(tag, channel)) {
      _channelCheckPending = false;
      unawaited(_download(tag, name, automatic: true));
      return UpdateCheckOutcome.settled;
    }
    if (!_updateStillRequested(tag, channel)) {
      return _finishCheck(channel, retained);
    }
    _channelCheckPending = false;
    return _prompt(release, channel: channel, name: name, retained: retained);
  }

  Future<UpdateCheckOutcome> _finishCheck(
    UpdateChannel channel,
    UpdateReady? retained,
  ) async {
    final manualRecheck = channel != _channel && _askedByUser;
    if (channel == _channel) _channelCheckPending = false;
    _settleCheckState(retained);
    if (manualRecheck) return checkUpdate(user: true);
    return UpdateCheckOutcome.settled;
  }

  void _settleCheckState(UpdateReady? retained) {
    _state = retained ?? const UpdateIdle();
    if (retained != null && !allowsUpdateTag(retained.tag, _channel)) {
      unawaited(discard());
    }
  }

  bool _updateStillRequested(String tag, UpdateChannel channel) {
    final settings = ref.read(appSettingProvider);
    return channel == settings.updateChannel &&
        allowsUpdateTag(tag, channel) &&
        (_askedByUser || settings.autoCheckUpdate);
  }

  Future<bool> _canAutoDownloadApk() async {
    try {
      return await apkInstaller?.canAutoDownloadUpdate() ?? false;
    } on PlatformException catch (error) {
      commonPrint.log(
        'Automatic APK download unavailable: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  bool get _askedByUser => switch (_state) {
    UpdateChecking(:final user) => user,
    _ => false,
  };

  Future<UpdateCheckOutcome> _prompt(
    Map<String, dynamic> release, {
    required UpdateChannel channel,
    String? name,
    UpdateReady? retained,
  }) async {
    final user = _askedByUser;
    final tag = release['tag_name'] as String;
    _state = const UpdatePrompted();
    bool? accepted;
    try {
      accepted = await _ask(
        title: currentAppLocalizations.discoverNewVersion,
        message: _releaseSpan(
          globalState.navigatorKey.currentContext!,
          tag,
          release['body'] as String?,
        ),
        confirmText: name == null
            ? currentAppLocalizations.goDownload
            : currentAppLocalizations.update,
        cancelText: user ? null : currentAppLocalizations.noLongerRemind,
      );
    } finally {
      _settleCheckState(retained);
    }
    if (channel != _channel) return UpdateCheckOutcome.settled;
    if (accepted == true) {
      if (name == null) {
        _openReleasePage(tag);
      } else {
        unawaited(_download(tag, name));
      }
    } else if (!user && accepted == false) {
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(autoCheckUpdate: false));
    }
    return UpdateCheckOutcome.settled;
  }

  void _report(String title, Object error) {
    unawaited(
      dialogs.showAlert(
        title: title,
        message: TextSpan(
          text: userFacingErrorMessage(error, currentAppLocalizations),
        ),
      ),
    );
  }

  /// Downloads the latest release for this build even when it is not newer.
  Future<void> testDownload() async {
    final asset = selfUpdateAsset;
    if (asset == null || _state is! UpdateIdle) return;
    _state = const UpdateChecking(user: true);
    final String tag;
    final String name;
    try {
      final compatible = compatibleUpdateAssets;
      final release = await request.newestRelease(
        ref.read(appSettingProvider).updateChannel,
        assets: compatible,
      );
      tag = release['tag_name'] as String;
      name = chooseUpdateAsset(tag, compatible, release['assets'])!;
    } catch (error) {
      commonPrint.log(
        'update download test failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      _report(currentAppLocalizations.updateDownloadTest, error);
      _state = const UpdateIdle();
      return;
    }
    if (_isDevelopmentApk) {
      _state = const UpdateIdle();
      _openReleasePage(tag);
    } else {
      unawaited(_download(tag, name, test: true));
    }
  }

  TextSpan _releaseSpan(BuildContext context, String tagName, String? body) {
    final version = parseReleaseChangelog(body);
    return TextSpan(
      text: '$tagName \n',
      style: AppTextStyle.title2.of(context),
      children: version == null
          ? [
              TextSpan(text: '\n', style: AppTextStyle.subheadline.of(context)),
              for (final submit in parseReleaseBody(body))
                TextSpan(
                  text: '- $submit \n',
                  style: AppTextStyle.subheadline.of(context),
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
                    : context.colorScheme.primary,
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

  void _openReleasePage(String tag) {
    unawaited(openReleasePage(tag));
  }

  /// Called only from `Idle`, or from the test fetch that holds `Checking`.
  Future<void> _download(
    String tag,
    String name, {
    bool automatic = false,
    bool test = false,
  }) async {
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    _automaticDownload = automatic;
    _state = UpdateDownloading(tag);
    dialogs.showBanner(currentAppLocalizations.updateDownloadStarted);
    try {
      final directory = await appPath.updateDirPath;
      await _discardFiles();
      await Directory(directory).create(recursive: true);
      var shown = 0;
      final download = await request.downloadVerifiedRelease(
        tag: tag,
        name: name,
        directory: directory,
        cancelToken: cancelToken,
        allowMetered: !automatic,
        onReceiveProgress: (received, total) {
          // Every chunk would otherwise rebuild the status on its own frame.
          final step = total > 0 ? total / 100 : 1 << 20;
          if (received - shown < step && received != total) return;
          shown = received;
          _state = UpdateDownloading(tag, received: received, total: total);
        },
      );
      if (cancelToken.cancelError case final cancelled?) throw cancelled;
      if (test &&
          apkInstaller != null &&
          !isNewerUpdateTag(tag, globalState.packageInfo.version)) {
        await clearUpdateDownloads();
        _state = const UpdateIdle();
        dialogs.showBanner(
          currentAppLocalizations.updateDownloadTest,
          level: BannerLevel.success,
        );
        return;
      }
      final ready = switch ((apkInstaller, macosAppUpdate)) {
        (final android?, _) => await _stageApk(android, tag, name, download),
        (_, final macos?) => UpdateReady(
          tag,
          await macos.stage(download.path, directory),
        ),
        _ => UpdateReady(tag, download.path),
      };
      if (cancelToken.cancelError case final cancelled?) throw cancelled;
      _showReady(ready);
    } catch (error) {
      await _discardFiles();
      _state = const UpdateIdle();
      if (error is DioException && CancelToken.isCancel(error)) {
        return;
      }
      if (error is ReleaseFileMissingException) {
        if (!automatic) _openReleasePage(tag);
        dialogs.showBanner(currentAppLocalizations.updateFileMissing);
        return;
      }
      commonPrint.log(
        'Update download failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      if (automatic) {
        dialogs.showBanner(currentAppLocalizations.updateFailed);
      } else {
        await _showUpdateFailure(
          tag,
          userFacingErrorMessage(error, currentAppLocalizations),
        );
      }
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
        _automaticDownload = false;
      }
    }
  }

  Future<UpdateReady> _stageApk(
    App android,
    String tag,
    String name,
    ({String path, String sha256}) download,
  ) async {
    final directory = await androidUpdateDirectory;
    final ready = await stageAndroidUpdate(
      directory: directory,
      tag: tag,
      name: name,
      download: download,
      verify: android.verifyUpdatePackage,
    );
    if (directory != await appPath.updateDirPath) await clearUpdateDownloads();
    return ready;
  }

  void _showReady(UpdateReady ready) {
    _state = ready;
    dialogs.showBanner(
      currentAppLocalizations.updateReadyTip,
      level: BannerLevel.success,
      onTap: () => unawaited(install()),
    );
  }

  void cancelDownload() {
    _cancelToken?.cancel();
  }

  Future<void> discard() async {
    if (_state is! UpdateReady) return;
    _state = const UpdatePrompted();
    try {
      await _discardFiles();
    } finally {
      _state = const UpdateIdle();
    }
  }

  Future<void> _discardFiles() async {
    await clearUpdateDownloads();
    if (apkInstaller == null) return;
    try {
      await safeDeletePath(await androidUpdateDirectory);
    } on FileSystemException catch (error) {
      commonPrint.log(
        'Clearing staged APK failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> install() async {
    final download = _state;
    if (download is! UpdateReady) return;
    if (apkInstaller case final android?) {
      await _installApk(android, download);
      return;
    }
    if (macosAppUpdate case final macos?) {
      await _installMacosUpdate(macos, download);
      return;
    }
    if (windows case final win?) {
      final exitCode = await win.runas(
        download.path,
        windowsUpdateArguments(pid),
      );
      if (exitCode != null) {
        await ref.read(systemActionProvider.notifier).handleExit();
      } else {
        await _showUpdateFailure(
          download.tag,
          currentAppLocalizations.updateInstallFailed,
        );
      }
    }
  }

  /// Holds [download] until it is settled. `Prompted` turns away checks,
  /// downloads, installs and discards in the meantime.
  Future<void> _installApk(App android, UpdateReady download) async {
    _state = const UpdatePrompted();
    if (!await _mayInstallApk(android, download.tag)) {
      _state = download;
      return;
    }
    if (download.sha256 != null &&
        !allowsUpdateTag(
          download.tag,
          ref.read(appSettingProvider).updateChannel,
        )) {
      await _discardFiles();
      _state = const UpdateIdle();
      return;
    }
    var failed = false;
    try {
      final status = await android.installPackage(
        download.path,
        download.sha256,
      );
      if (packageInstallAborted(status)) {
        _state = download;
        return;
      }
      failed = status != null && packageInstallFailed(status);
    } catch (error) {
      _logInstallFailure(error);
      failed = true;
    }
    await _discardFiles();
    _state = const UpdateIdle();
    if (failed) {
      await _showUpdateFailure(
        download.tag,
        currentAppLocalizations.updateInstallFailed,
      );
    }
  }

  Future<bool> _mayInstallApk(App android, String tag) async {
    try {
      if (await android.canRequestPackageInstalls()) return true;
      final open = await _ask(
        title: currentAppLocalizations.updateInstallPermissionRequired,
        message: TextSpan(
          text: currentAppLocalizations.updateInstallPermissionDesc,
        ),
        confirmText: currentAppLocalizations.openSettings,
      );
      if (open != true || await android.openInstallPermissionSettings()) {
        return false;
      }
    } catch (error) {
      _logInstallFailure(error);
    }
    unawaited(
      _showUpdateFailure(tag, currentAppLocalizations.updateInstallFailed),
    );
    return false;
  }

  void _logInstallFailure(Object error) {
    commonPrint.log(
      'Update install failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }

  Future<void> _installMacosUpdate(
    MacosAppUpdate macos,
    UpdateReady download,
  ) async {
    try {
      final started = await macos.install(
        staged: download.path,
        tag: download.tag,
        marker: await macosInstallFailurePath,
      );
      if (!started) return;
    } catch (error) {
      _logInstallFailure(error);
      await _showUpdateFailure(
        download.tag,
        currentAppLocalizations.updateInstallFailed,
      );
      return;
    }
    await ref.read(systemActionProvider.notifier).handleExit();
  }

  /// Clears what an earlier update left behind and reports a macOS install
  /// that could not finish after the app quit.
  Future<void> settle() => _restoring ??= _settle().whenComplete(() {
    _restoring = null;
    _scheduleChannelCheck();
  });

  Future<void> _settle() async {
    if (apkInstaller case final android? when !_isDevelopmentApk) {
      try {
        final update = await restoreAndroidUpdate(
          directory: await androidUpdateDirectory,
          channel: ref.read(appSettingProvider).updateChannel,
          installedVersion: globalState.packageInfo.version,
          assets: compatibleUpdateAssets,
          verify: android.verifyUpdatePackage,
        );
        if (update != null &&
            allowsUpdateTag(
              update.tag,
              ref.read(appSettingProvider).updateChannel,
            )) {
          _showReady(update);
          return;
        }
      } catch (error) {
        _logInstallFailure(error);
      }
    }
    final failure = system.isMacOS
        ? await takeMacosInstallFailure(await macosInstallFailurePath)
        : null;
    await _discardFiles();
    if (failure == null) return;
    commonPrint.log(
      'Update install failed: ${failure.reason}',
      logLevel: LogLevel.warning,
    );
    await _showUpdateFailure(
      failure.tag,
      currentAppLocalizations.updateInstallFailed,
    );
  }

  Future<void> _showUpdateFailure(String tag, String message) async {
    final res = await _ask(
      title: currentAppLocalizations.updateFailed,
      message: TextSpan(text: message),
      confirmText: currentAppLocalizations.goDownload,
    );
    if (res == true) {
      _openReleasePage(tag);
    }
  }

  /// On a remote, opens on confirm: cancel on an automatic check stops checks.
  Future<bool?> _ask({
    required String title,
    required InlineSpan message,
    required String confirmText,
    String? cancelText,
  }) {
    return dialogs.showMessage(
      title: title,
      message: message,
      confirmText: confirmText,
      cancelText: cancelText,
      autofocusConfirm: true,
    );
  }
}
