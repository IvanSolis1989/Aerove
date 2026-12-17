import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'context.dart';
import 'steps.dart';

const macosProductsPath = 'build/macos/Build/Products/Release';

String macosAppPath(PackageContext context) {
  final entries = context.makeConfig('dmg')['contents'] as List;
  final bundles = [
    for (final entry in entries)
      if (entry['type'] == 'file' && (entry['path'] as String).endsWith('.app'))
        entry['path'] as String,
  ];
  if (bundles.length != 1) {
    throw PackageError(
      'DMG configuration names ${bundles.length} .app bundles, expected 1',
    );
  }
  final bundle = context.path(p.join(macosProductsPath, bundles.single));
  if (!Directory(bundle).existsSync()) {
    throw PackageError('Build product $bundle is missing');
  }
  return bundle;
}

String macosSlice(ReleaseArch arch) =>
    arch == ReleaseArch.arm64 ? 'arm64' : 'x86_64';

Map<String, String> macosBuildEnvironment(ReleaseArch arch) => {
  'FLUTTER_XCODE_ARCHS': macosSlice(arch),
  'FLUTTER_MACOS_ARM64_ONLY': 'false',
};

void checkMacosSlice(String binary, String lipoArchs, String slice) {
  final found = lipoArchs.trim();
  if (found != slice) {
    throw PackageError('$binary is built for $found, not $slice');
  }
}

/// A global `flutter config` outranks [macosBuildEnvironment].
Task verifyMacosSlice(PackageContext context) {
  final slice = macosSlice(context.arch);
  return Task('check that the app and its Core are $slice', () async {
    final app = macosAppPath(context);
    for (final name in [p.basenameWithoutExtension(app), coreFileName]) {
      final binary = p.join(app, 'Contents', 'MacOS', name);
      final result = await Process.run('lipo', ['-archs', binary]);
      if (result.exitCode != 0) {
        throw PackageError('lipo cannot read $binary: ${result.stderr}');
      }
      checkMacosSlice(binary, result.stdout as String, slice);
    }
  });
}

/// appdmg writes the window layout into `.DS_Store` itself, so packaging
/// never drives Finder.
TargetPlan planDmg(PackageContext context) {
  final config = context.makeConfig('dmg');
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
          await Command('cp', [
            '-RH',
            macosAppPath(context),
            stage,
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
