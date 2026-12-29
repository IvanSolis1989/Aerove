import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';

import 'steps.dart';

Future<bool> _hasCommand(String command) async {
  final result = Platform.isWindows
      ? await Process.run('where', [command])
      : await Process.run('sh', ['-c', 'command -v "\$1"', 'sh', command]);
  return result.exitCode == 0;
}

String appImageToolArch(ReleaseArch arch) {
  return arch == ReleaseArch.arm64 ? 'aarch64' : 'x86_64';
}

/// Installs the native packaging tools a host is missing; CI runners start
/// without them.
Future<void> ensurePackagingTools(
  ReleaseOs os,
  ReleaseArch arch, {
  Iterable<String>? targets,
}) async {
  switch (os) {
    case ReleaseOs.macos:
      if (targets != null && !targets.contains('dmg')) return;
      if (await _hasCommand('appdmg')) return;
      await const Command('npm', [
        'install',
        '-g',
        'appdmg',
      ]).run(verbose: true);
    case ReleaseOs.linux:
      await _ensureLinuxTools(targets);
    case ReleaseOs.windows || ReleaseOs.android:
      return;
  }
}

const _linuxBuildPackages = [
  'clang',
  'cmake',
  'ninja-build',
  'pkg-config',
  'libgtk-3-dev',
  'libx11-dev',
  'libsecret-1-dev',
];

Future<bool> _isDebianPackageInstalled(String package) async {
  final result = await Process.run('dpkg', ['-s', package]);
  return result.exitCode == 0 &&
      (result.stdout as String).contains('Status: install ok installed');
}

Future<void> _ensureLinuxTools(Iterable<String>? targets) async {
  final packages = [
    if (targets == null || targets.isEmpty) ..._linuxBuildPackages,
    if (targets == null || targets.contains('rpm')) ...['rpm', 'patchelf'],
    if (targets == null || targets.contains('appimage')) 'curl',
  ];
  final missing = [
    for (final package in packages)
      if (!await _isDebianPackageInstalled(package)) package,
  ];
  if (missing.isEmpty) return;
  await _sudo(['apt-get', 'update']);
  await _sudo(['apt-get', 'install', '-y', ...missing]);
}

Future<void> _sudo(List<String> command) async {
  final full = [
    'env',
    'DEBIAN_FRONTEND=noninteractive',
    'NEEDRESTART_MODE=a',
    ...command,
  ];
  stdout.writeln('\$ sudo ${full.join(' ')}');
  final process = await Process.start('sudo', full);
  await Future.wait([
    process.stdout.transform(utf8.decoder).forEach(stdout.write),
    process.stderr.transform(utf8.decoder).forEach(stderr.write),
  ]);
  final code = await process.exitCode;
  if (code != 0) {
    throw PackageError('sudo ${command.join(' ')} exited with $code');
  }
}
