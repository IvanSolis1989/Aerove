import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'steps.dart';

const _toolRelease =
    'https://github.com/AppImage/appimagetool/releases/download/1.9.1';
const _runtimeRelease =
    'https://github.com/AppImage/type2-runtime/releases/download/20251108';

// Release asset digests from the upstream GitHub release APIs.
const _assetDigests = {
  'x86_64': (
    tool: 'ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0',
    runtime: '2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d',
  ),
  'aarch64': (
    tool: 'f0837e7448a0c1e4e650a93bb3e85802546e60654ef287576f46c71c126a9158',
    runtime: '00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444',
  ),
};

List<Step> pinnedAppImageSteps({
  required String stage,
  required String appDir,
  required String output,
  required String arch,
}) {
  final digests = _assetDigests[arch];
  if (digests == null) {
    throw PackageError('unsupported AppImage architecture $arch');
  }
  final toolName = 'appimagetool-$arch.AppImage';
  final runtimeName = 'runtime-$arch';
  final tool = p.join(stage, toolName);
  final runtime = p.join(stage, runtimeName);
  return [
    Task('download pinned AppImage tool 1.9.1 and runtime 20251108', () async {
      await _download('$_toolRelease/$toolName', tool, digests.tool);
      await _download(
        '$_runtimeRelease/$runtimeName',
        runtime,
        digests.runtime,
      );
    }),
    Command('chmod', ['+x', tool]),
    Command(
      tool,
      ['--no-appstream', '--runtime-file', runtime, appDir, output],
      environment: {'ARCH': arch, 'APPIMAGE_EXTRACT_AND_RUN': '1'},
    ),
  ];
}

Future<void> _download(String url, String path, String expected) async {
  await Command('curl', [
    '--fail',
    '--location',
    '--retry',
    '2',
    '--connect-timeout',
    '20',
    '--max-time',
    '180',
    '--output',
    path,
    url,
  ]).run(verbose: false);
  final actual = (await sha256.bind(File(path).openRead()).first).toString();
  if (actual != expected) {
    throw PackageError('SHA-256 mismatch for ${p.basename(path)}');
  }
}
