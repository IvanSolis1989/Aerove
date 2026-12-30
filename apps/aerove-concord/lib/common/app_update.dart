import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/common/file.dart';
import 'package:aerove_concord/common/macos_update.dart';
import 'package:aerove_concord/common/path.dart';
import 'package:aerove_concord/common/print.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:aerove_concord/common/release_version.dart';
import 'package:aerove_concord/common/system.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/plugins/app.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart';
import 'package:url_launcher/url_launcher.dart';

sealed class UpdateState {
  const UpdateState();
}

final class UpdateIdle extends UpdateState {
  const UpdateIdle();
}

final class UpdateChecking extends UpdateState {
  const UpdateChecking({required this.user});

  final bool user;
}

final class UpdatePrompted extends UpdateState {
  const UpdatePrompted();
}

enum UpdateCheckOutcome {
  settled,

  /// The person asked while an update was downloading or downloaded.
  downloading,
}

sealed class UpdateDownload extends UpdateState {
  const UpdateDownload(this.tag);

  final String tag;
}

final class UpdateDownloading extends UpdateDownload {
  const UpdateDownloading(super.tag, {this.received = 0, this.total = 0});

  final int received;

  /// Zero until the server reports a length.
  final int total;
}

final class UpdateReady extends UpdateDownload {
  const UpdateReady(super.tag, this.path, {this.sha256});

  final String path;
  final String? sha256;
}

@visibleForTesting
SelfUpdateAsset? Function() resolveSelfUpdateAsset = () => selfUpdateAssetFor(
  Abi.current(),
  replaceable: system.isWindows
      ? isInstalledWindowsBuild
      : macosAppUpdate?.canReplace ?? false,
);

final MacosAppUpdate? macosAppUpdate = switch (system.isMacOS
    ? appBundleOf(Platform.resolvedExecutable)
    : null) {
  final bundle? => MacosAppUpdate(bundle),
  null => null,
};

Future<String> get macosInstallFailurePath async {
  return join(await appPath.updateDirPath, 'install-failed');
}

SelfUpdateAsset? get selfUpdateAsset =>
    desktopPreviewBuild ? null : resolveSelfUpdateAsset();

List<SelfUpdateAsset> get compatibleUpdateAssets => releaseAssetsFor(
  Abi.current(),
  replaceable: false,
  preferred: selfUpdateAsset,
);

@visibleForTesting
Future<bool> Function(Uri uri) launchReleasePage = launchUrl;

@visibleForTesting
App? Function() resolveApkInstaller = () => app;

App? get apkInstaller => resolveApkInstaller();

const _builtReleaseTag = String.fromEnvironment('RELEASE_TAG');

/// A prerelease build carries only `X.Y.Z` as its version name, so the tag
/// tool/package.dart writes into env.json is what tells it apart.
ReleaseVersion installedReleaseVersion(
  String packageVersion, {
  String builtTag = _builtReleaseTag,
}) {
  return ReleaseVersion.tryParse(builtTag) ??
      ReleaseVersion.tryParse(packageVersion) ??
      const ReleaseVersion(0, 0, 0);
}

bool allowsUpdateTag(String tag, UpdateChannel channel) {
  if (!namesReleaseFiles(tag)) return false;
  final version = ReleaseVersion.tryParse(tag);
  return version != null &&
      version.isPublished &&
      (channel == UpdateChannel.pre || !version.isPrerelease);
}

bool isNewerUpdateTag(String tag, String installedVersion) {
  final version = ReleaseVersion.tryParse(tag);
  return version != null && version > installedReleaseVersion(installedVersion);
}

/// About names a prerelease by its tag, which its version name leaves out.
String installedVersionLabel(
  String packageVersion, {
  String builtTag = _builtReleaseTag,
}) => ReleaseVersion.tryParse(builtTag)?.toString() ?? 'v$packageVersion';

/// The installed version as the update card sets it beside a tag without its
/// leading `v`.
String installedVersionName(
  String packageVersion, {
  String builtTag = _builtReleaseTag,
}) => installedVersionLabel(
  packageVersion,
  builtTag: builtTag,
).replaceFirst(RegExp('^v'), '');

Future<bool> openReleasePage(String tag) {
  return launchReleasePage(
    Uri.https('github.com', '/$repository/releases/tag/$tag'),
  );
}

Uri releaseAssetUri(String tag, String name) {
  return Uri.https('github.com', '/$repository/releases/download/$tag/$name');
}

Future<String> fileSha256(String path) {
  return Isolate.run(() async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  });
}

// The installer that relaunched the app may still hold its file open.
Future<void> clearUpdateDownloads() async {
  try {
    await app?.clearDownloads();
    await safeDeletePath(await appPath.updateDirPath);
  } on PlatformException catch (error) {
    commonPrint.log(
      'Clearing system downloads failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  } on FileSystemException catch (error) {
    commonPrint.log(
      'Clearing update downloads failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }
}

Future<String> get androidUpdateDirectory async =>
    join(await appPath.homeDirPath, 'update');

File _pendingApkRecord(String directory) => File(join(directory, 'ready.json'));

Future<UpdateReady> stageAndroidUpdate({
  required String directory,
  required String tag,
  required String name,
  required ({String path, String sha256}) download,
  required Future<void> Function(String path, String sha256) verify,
}) async {
  if (!namesReleaseFiles(tag) || basename(name) != name) {
    throw FormatException('Invalid staged APK name', name);
  }
  await Directory(directory).create(recursive: true);
  final pendingPath = join(directory, name);
  final temporary = await File(download.path).copy('$pendingPath.partial');
  await temporary.rename(pendingPath);
  await verify(pendingPath, download.sha256);
  final record = _pendingApkRecord(directory);
  final pending = File('${record.path}.partial');
  await pending.writeAsString(
    jsonEncode({'tag': tag, 'name': name, 'sha256': download.sha256}),
    flush: true,
  );
  await pending.rename(record.path);
  return UpdateReady(tag, pendingPath, sha256: download.sha256);
}

Future<UpdateReady?> restoreAndroidUpdate({
  required String directory,
  required UpdateChannel channel,
  required String installedVersion,
  required Iterable<SelfUpdateAsset> assets,
  required Future<void> Function(String path, String sha256) verify,
}) async {
  final record = _pendingApkRecord(directory);
  if (!await record.exists()) return null;
  final data = jsonDecode(await record.readAsString());
  if (data
      case {
        'tag': final String tag,
        'name': final String name,
        'sha256': final String digest,
      }
      when allowsUpdateTag(tag, channel) &&
          isNewerUpdateTag(tag, installedVersion) &&
          RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) &&
          assets.any(
            (asset) =>
                asset.os == ReleaseOs.android &&
                updateAssetName(tag, asset) == name,
          )) {
    final path = join(directory, name);
    await verify(path, digest);
    return UpdateReady(tag, path, sha256: digest);
  }
  return null;
}

// Inno Setup writes unins000.exe beside the app; the portable zip has none.
bool get isInstalledWindowsBuild {
  return File(join(appPath.executableDirPath, 'unins000.exe')).existsSync();
}

// inno_setup.iss waits for `updatefrom` to exit, then relaunches the app.
String windowsUpdateArguments(int pid) {
  return '/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=$pid';
}
