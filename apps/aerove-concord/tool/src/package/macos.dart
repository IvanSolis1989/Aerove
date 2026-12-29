import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'context.dart';
import 'steps.dart';

const macosProductsPath = 'build/macos/Build/Products/Release';
const _previewProductName = 'AEROVE Concord Preview';
const _previewDisplayName = 'AEROVE Preview';
const _previewBundleId = 'dev.aerove.concord.preview';

String _previewPlist(PackageContext context) => context.path(
  p.join('.dart_tool', 'aerove-macos', context.arch.name, 'Info.plist'),
);

Map<String, dynamic> _dmgConfig(PackageContext context) {
  final config = context.makeConfig('dmg');
  if (context.desktopPreview) {
    config['title'] = _previewDisplayName;
    _appEntry(config)['path'] = '$_previewProductName.app';
  }
  return config;
}

Map<String, dynamic> _appEntry(Map<String, dynamic> config) {
  final entries = config['contents'] as List;
  final bundles = [
    for (final entry in entries)
      if (entry['type'] == 'file' && (entry['path'] as String).endsWith('.app'))
        entry as Map<String, dynamic>,
  ];
  if (bundles.length != 1) {
    throw PackageError(
      'DMG configuration names ${bundles.length} .app bundles, expected 1',
    );
  }
  return bundles.single;
}

String macosAppPath(PackageContext context) {
  final relative = _appEntry(_dmgConfig(context))['path'] as String;
  final bundle = context.path(p.join(macosProductsPath, relative));
  if (!Directory(bundle).existsSync()) {
    throw PackageError('Build product $bundle is missing');
  }
  return bundle;
}

String macosSlice(ReleaseArch arch) =>
    arch == ReleaseArch.arm64 ? 'arm64' : 'x86_64';

Map<String, String> macosBuildEnvironment(PackageContext context) => {
  'FLUTTER_XCODE_ARCHS': macosSlice(context.arch),
  'FLUTTER_MACOS_ARM64_ONLY': 'false',
  if (context.desktopPreview) ...{
    'AEROVE_DESKTOP_PREVIEW': 'true',
    'FLUTTER_XCODE_CODE_SIGN_IDENTITY': '-',
    'FLUTTER_XCODE_AEROVE_MACOS_PRODUCT_NAME': _previewProductName,
    'FLUTTER_XCODE_AEROVE_MACOS_BUNDLE_ID': _previewBundleId,
    'FLUTTER_XCODE_AEROVE_MACOS_DISPLAY_NAME': _previewDisplayName,
    'FLUTTER_XCODE_AEROVE_MACOS_INFO_PLIST': _previewPlist(context),
    'FLUTTER_XCODE_AEROVE_MACOS_MARKETING_VERSION': context.buildName
        .split('-')
        .first,
  },
};

Task? prepareMacosPreview(PackageContext context) {
  if (context.os != ReleaseOs.macos || !context.desktopPreview) return null;
  final plist = _previewPlist(context);
  return Task('prepare the isolated macOS preview Info.plist', () async {
    final appdmg = await Process.run('sh', ['-c', 'command -v appdmg']);
    if (appdmg.exitCode != 0) {
      throw const PackageError(
        'the macOS preview requires appdmg on PATH from a local installation',
      );
    }
    final source = File(context.path('macos/Runner/Info.plist'));
    await File(plist).parent.create(recursive: true);
    await source.copy(plist);
    await capture('plutil', [
      '-replace',
      'CFBundleURLTypes',
      '-json',
      jsonEncode([
        {
          'CFBundleTypeRole': 'Editor',
          'CFBundleURLName': _previewBundleId,
          'CFBundleURLSchemes': ['aerove-concord-preview'],
        },
      ]),
      plist,
    ]);
    if (context.arch == ReleaseArch.amd64) {
      final existing = await Process.run('plutil', [
        '-extract',
        'FLTEnableImpeller',
        'raw',
        '-o',
        '-',
        plist,
      ]);
      await capture('plutil', [
        existing.exitCode == 0 ? '-replace' : '-insert',
        'FLTEnableImpeller',
        '-bool',
        'NO',
        plist,
      ]);
    }
    await capture('plutil', ['-lint', plist]);
  });
}

void checkMacosSlice(String binary, String lipoArchs, String slice) {
  final found = lipoArchs.trim();
  if (found != slice) {
    throw PackageError('$binary is built for $found, not $slice');
  }
}

/// A global `flutter config` outranks [macosBuildEnvironment].
Task verifyMacosSlice(PackageContext context) {
  final slice = macosSlice(context.arch);
  return Task(
    'check that the app, Core and tsnet runtime are $slice',
    () async {
      final app = macosAppPath(context);
      final executable = await capture('plutil', [
        '-extract',
        'CFBundleExecutable',
        'raw',
        '-o',
        '-',
        p.join(app, 'Contents', 'Info.plist'),
      ]);
      for (final name in [executable, coreFileName, 'libconcord_tsnet.dylib']) {
        final binary = p.join(app, 'Contents', 'MacOS', name);
        final result = await Process.run('lipo', ['-archs', binary]);
        if (result.exitCode != 0) {
          throw PackageError('lipo cannot read $binary: ${result.stderr}');
        }
        checkMacosSlice(binary, result.stdout as String, slice);
      }
    },
  );
}

/// appdmg writes the window layout into `.DS_Store` itself, so packaging
/// never drives Finder.
TargetPlan planDmg(PackageContext context) {
  final config = _dmgConfig(context);
  final name = context.assetName(context.arch, 'dmg');
  final stage = context.stagingPath('dmg');
  final spec = p.join(stage, 'appdmg.json');
  final output = context.outputPath(name);

  return TargetPlan(
    steps: [
      Task(
        'copy the .app from $macosProductsPath into $stage and write $spec',
        () async {
          await recreateDirectory(stage);
          final bundle = macosAppPath(context);
          await Command('ditto', [
            bundle,
            p.join(stage, p.basename(bundle)),
          ]).run(verbose: false);
          File(spec).writeAsStringSync(jsonEncode(config));
          final previous = File(output);
          if (previous.existsSync()) previous.deleteSync();
        },
      ),
      Command('appdmg', [spec, output]),
    ],
    artifacts: [PlannedArtifact(name: name, arch: context.arch)],
  );
}
