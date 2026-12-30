import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:aerove_concord/common/app_update.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:aerove_concord/common/release_version.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';

void main() {
  String? nameOn(Abi abi, {required bool replaceable}) {
    final asset = selfUpdateAssetFor(abi, replaceable: replaceable);
    return asset == null ? null : updateAssetName('v0.9.4', asset);
  }

  group('selfUpdateAssetFor', () {
    test('names the APK built for the running ABI', () {
      expect(
        nameOn(Abi.androidArm64, replaceable: false),
        'AEROVE-Concord-0.9.4-android-arm64.apk',
      );
      expect(
        nameOn(Abi.androidArm, replaceable: false),
        'AEROVE-Concord-0.9.4-android-armv7.apk',
      );
      expect(
        nameOn(Abi.androidX64, replaceable: false),
        'AEROVE-Concord-0.9.4-android-amd64.apk',
      );
    });

    test('names the Windows installer only for an installed build', () {
      expect(
        nameOn(Abi.windowsX64, replaceable: true),
        'AEROVE-Concord-0.9.4-windows-amd64-setup.exe',
      );
      expect(
        nameOn(Abi.windowsArm64, replaceable: true),
        'AEROVE-Concord-0.9.4-windows-arm64-setup.exe',
      );
      expect(nameOn(Abi.windowsX64, replaceable: false), isNull);
    });

    test('names the macOS dmg only for a bundle the updater can replace', () {
      expect(
        nameOn(Abi.macosArm64, replaceable: true),
        'AEROVE-Concord-0.9.4-macos-arm64.dmg',
      );
      expect(
        nameOn(Abi.macosX64, replaceable: true),
        'AEROVE-Concord-0.9.4-macos-amd64.dmg',
      );
      expect(nameOn(Abi.macosArm64, replaceable: false), isNull);
    });

    test('leaves Linux to the release page', () {
      for (final abi in [Abi.linuxX64, Abi.linuxArm64]) {
        expect(nameOn(abi, replaceable: true), isNull);
      }
    });
  });

  test('asks for the files a rebuild tag published', () {
    final asset = selfUpdateAssetFor(Abi.androidArm64, replaceable: false)!;

    expect(
      updateAssetName('v0.9.4-pre.1+2', asset),
      'AEROVE-Concord-0.9.4-pre.1.2-android-arm64.apk',
    );
    expect(
      updateChecksumsName('v0.9.4-pre.1+2'),
      'AEROVE-Concord-0.9.4-pre.1.2-SHA256SUMS',
    );
  });

  test('the first stable release has an arm64 APK and its checksum list', () {
    const tag = 'concord-v0.2.0';
    final release = ReleaseVersion.tryParse(tag)!;
    final asset = selfUpdateAssetFor(Abi.androidArm64, replaceable: false)!;

    expect(release.isPublished, isTrue);
    expect(release.isPrerelease, isFalse);
    expect(namesReleaseFiles(tag), isTrue);
    expect(namesReleaseFiles('$tag+2026122902'), isFalse);
    expect(
      updateAssetName(tag, asset),
      'AEROVE-Concord-0.2.0-android-arm64.apk',
    );
    expect(updateChecksumsName(tag), 'AEROVE-Concord-0.2.0-SHA256SUMS');
    expect(
      installedReleaseVersion('0.2.0', builtTag: tag).compareTo(release),
      0,
    );
    expect(
      installedReleaseVersion('0.2.0', builtTag: '$tag-alpha.2+2026122901'),
      lessThan(release),
    );
  });

  test('a test runner outside an app bundle has nothing to replace', () async {
    final directory = await Directory.systemTemp.createTemp('app_update');
    addTearDown(() => directory.delete(recursive: true));
    await useAppPaths(directory);
    expect(selfUpdateAsset, isNull);
  });

  group('releaseChecksum', () {
    const digest =
        'ff6a953c0f5c12e6bdc97b49428b565b64c4a62d85e50081823ba297407529b1';

    test('reads the entry sha256sum wrote for a file', () {
      final sums =
          '$digest  AEROVE-Concord-0.9.5-android-arm64.apk\n'
          '${'0' * 64}  AEROVE-Concord-0.9.5-windows-amd64-setup.exe\n';

      expect(
        releaseChecksum(sums, 'AEROVE-Concord-0.9.5-android-arm64.apk'),
        digest,
      );
    });

    test('accepts the binary marker, upper case and CRLF', () {
      final sums = '${digest.toUpperCase()} *FlClash.apk\r\n';

      expect(releaseChecksum(sums, 'FlClash.apk'), digest);
    });

    test('answers null for a file the listing does not name', () {
      expect(releaseChecksum('$digest  other.apk\n', 'FlClash.apk'), isNull);
      expect(releaseChecksum('not a listing', 'FlClash.apk'), isNull);
    });
  });

  test('fileSha256 hashes the file on disk', () async {
    final directory = await Directory.systemTemp.createTemp('app_update');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/package');
    await file.writeAsString('package');

    expect(
      await fileSha256(file.path),
      sha256.convert(utf8.encode('package')).toString(),
    );
  });

  test('restores only an installable, opted-in APK from app storage', () async {
    final root = await Directory.systemTemp.createTemp('pending_update');
    addTearDown(() => root.delete(recursive: true));
    final download = await File('${root.path}/download').writeAsString('apk');
    final digest = await fileSha256(download.path);
    final dir = '${root.path}/update';
    final assets = releaseAssetsFor(Abi.androidArm64, replaceable: false);
    const tag = 'concord-v0.2.1-pre.2';
    final name = updateAssetName(tag, assets.first);
    var verifications = 0;
    Future<void> verify(String path, String sha256) async {
      verifications++;
      if (await fileSha256(path) != sha256) {
        throw const FormatException('Wrong APK checksum');
      }
    }

    final pending = await stageAndroidUpdate(
      directory: dir,
      tag: tag,
      name: name,
      download: (path: download.path, sha256: digest),
      verify: verify,
    );
    await download.delete();

    Future<UpdateReady?> restore(UpdateChannel channel, String installed) {
      return restoreAndroidUpdate(
        directory: dir,
        channel: channel,
        installedVersion: installed,
        assets: assets,
        verify: verify,
      );
    }

    expect(await restore(UpdateChannel.stable, '0.2.0'), isNull);
    expect(await restore(UpdateChannel.pre, '0.2.1'), isNull);
    expect(verifications, 1);
    final restored = (await restore(UpdateChannel.pre, '0.2.0'))!;
    expect(restored.path, pending.path);
    expect(restored.sha256, digest);
    expect(verifications, 2);

    await File(pending.path).writeAsString('corrupted');
    await expectLater(
      restore(UpdateChannel.pre, '0.2.0'),
      throwsFormatException,
    );
    await File('$dir/ready.json').writeAsString(
      jsonEncode({'tag': tag, 'name': '../$name', 'sha256': digest}),
    );
    expect(await restore(UpdateChannel.pre, '0.2.0'), isNull);
    expect(verifications, 3);
  });

  test('windowsUpdateArguments installs silently on behalf of a pid', () {
    final arguments = windowsUpdateArguments(4242).split(' ');

    expect(arguments, containsAll(['/SILENT', '/SUPPRESSMSGBOXES']));
    expect(arguments, contains('/updatefrom=4242'));
  });
}
