import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../tool/src/package/context.dart';
import '../../tool/src/package/macos.dart';
import '../../tool/src/package/steps.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('aerove_macos_candidate_');
    const config = 'macos/packaging/dmg/make_config.yaml';
    final target = File(p.join(root.path, config));
    target.parent.createSync(recursive: true);
    File(config).copySync(target.path);
  });
  tearDown(() => root.deleteSync(recursive: true));

  PackageContext context(ReleaseArch arch, {bool preview = true}) =>
      PackageContext(
        root: root.path,
        os: ReleaseOs.macos,
        arch: arch,
        version: '0.2.1-pre.1.2026122903',
        channel: 'pre',
        commit: 'candidate',
        pubspecVersion: '0.2.1-pre.1+2026122903',
        description: 'AEROVE',
        outputDirectory: p.join(root.path, 'dist'),
        desktopPreview: preview,
      );

  test(
    'only explicit preview redirects the Runner and Core build settings',
    () {
      for (final (arch, slice) in [
        (ReleaseArch.amd64, 'x86_64'),
        (ReleaseArch.arm64, 'arm64'),
      ]) {
        final ordinary = context(arch, preview: false);
        expect(prepareMacosPreview(ordinary), isNull);
        expect(macosBuildEnvironment(ordinary), {
          'FLUTTER_XCODE_ARCHS': slice,
          'FLUTTER_MACOS_ARM64_ONLY': 'false',
        });

        final candidate = context(arch);
        expect(prepareMacosPreview(candidate), isNotNull);
        expect(macosBuildEnvironment(candidate), {
          'FLUTTER_XCODE_ARCHS': slice,
          'FLUTTER_MACOS_ARM64_ONLY': 'false',
          'AEROVE_DESKTOP_PREVIEW': 'true',
          'FLUTTER_XCODE_CODE_SIGN_IDENTITY': '-',
          'FLUTTER_XCODE_AEROVE_MACOS_PRODUCT_NAME': 'AEROVE Concord Preview',
          'FLUTTER_XCODE_AEROVE_MACOS_BUNDLE_ID': 'dev.aerove.concord.preview',
          'FLUTTER_XCODE_AEROVE_MACOS_DISPLAY_NAME': 'AEROVE Preview',
          'FLUTTER_XCODE_AEROVE_MACOS_INFO_PLIST': p.join(
            root.path,
            '.dart_tool',
            'aerove-macos',
            arch.name,
            'Info.plist',
          ),
          'FLUTTER_XCODE_AEROVE_MACOS_MARKETING_VERSION': '0.2.1',
        });
      }
    },
  );

  test('refuses to put the ordinary bundle into a preview DMG', () {
    final stable = context(ReleaseArch.arm64, preview: false);
    final preview = context(ReleaseArch.arm64);
    final stableApp = Directory(
      stable.path('$macosProductsPath/AEROVE Concord.app'),
    )..createSync(recursive: true);
    expect(p.normalize(macosAppPath(stable)), p.normalize(stableApp.path));
    expect(() => macosAppPath(preview), throwsA(isA<PackageError>()));

    final previewApp = Directory(
      preview.path('$macosProductsPath/AEROVE Concord Preview.app'),
    )..createSync();
    expect(p.normalize(macosAppPath(preview)), p.normalize(previewApp.path));
    for (final arch in [ReleaseArch.arm64, ReleaseArch.amd64]) {
      final plans = planDmg(context(arch));
      expect(
        plans.artifacts.single.name,
        'AEROVE-Concord-0.2.1-pre.1.2026122903-macos-${arch.name}.dmg',
      );
    }
  });
}
