import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'context.dart';
import 'steps.dart';

String windowsBundlePath(PackageContext context) {
  final flutterArch = context.arch == ReleaseArch.arm64 ? 'arm64' : 'x64';
  return context.path('build/windows/$flutterArch/runner/Release');
}

Map<String, String> windowsBuildEnvironment(PackageContext context) => {
  'AEROVE_DESKTOP_PREVIEW': context.desktopPreview.toString(),
};

final _placeholder = RegExp(r'\{\{([A-Z_]+)\}\}');

/// Fills `{{NAME}}` placeholders; Inno Setup's own `{constant}` and `{{`
/// escapes never take that shape, so they pass through.
String renderInnoScript(String template, Map<String, String> variables) {
  final rendered = template.replaceAllMapped(_placeholder, (match) {
    final value = variables[match[1]];
    if (value == null) {
      throw PackageError(
        'inno_setup.iss uses {{${match[1]}}}, which has no value',
      );
    }
    return value;
  });
  if (rendered.contains('{%')) {
    throw const PackageError('inno_setup.iss still holds a {% %} tag');
  }
  return rendered;
}

String isccPath() {
  final configured = Platform.environment['INNO_SETUP_PATH'];
  for (final dir in [?configured, r'C:\Program Files (x86)\Inno Setup 6']) {
    final iscc = p.join(dir, 'ISCC.exe');
    if (File(iscc).existsSync()) return iscc;
  }
  return 'iscc';
}

Map<String, String> innoVariables(
  PackageContext context,
  Map<String, dynamic> config, {
  required String sourceDir,
  required String outputBaseName,
}) {
  final preview = config['preview'] as Map<String, dynamic>;
  final identity = context.desktopPreview ? {...config, ...preview} : config;
  final otherIdentity = context.desktopPreview ? config : preview;
  final appName = identity['app_name'] as String;
  return {
    'APP_ID': identity['app_id'] as String,
    'APP_NAME': appName,
    'APP_VERSION': context.pubspecVersion,
    'DISPLAY_NAME': identity['display_name'] as String,
    'AUTOSTART_ID': identity['autostart_id'] as String,
    'APP_DATA_DIR': identity['data_dir_name'] as String,
    'HELPER_NAME': identity['helper_name'] as String,
    'OTHER_HELPER_NAME': otherIdentity['helper_name'] as String,
    'PROTOCOL_SCHEMES': stringList(
      identity['protocol_schemes'],
    ).map((scheme) => "'$scheme'").join(', '),
    'DESKTOP_PREVIEW': context.desktopPreview ? 'True' : 'False',
    'PUBLISHER_NAME': identity['publisher'] as String,
    'PUBLISHER_URL': identity['publisher_url'] as String,
    'INSTALL_DIR_NAME':
        identity['install_dir_name'] as String? ?? '{autopf64}\\$appName',
    'EXECUTABLE_NAME': identity['executable_name'] as String,
    'OUTPUT_BASE_FILENAME': outputBaseName,
    'SOURCE_DIR': sourceDir,
    'SETUP_ICON_FILE': context.path(identity['setup_icon_file'] as String),
    'CHINESE_SIMPLIFIED_MESSAGES': p.join(
      context.root,
      'windows',
      'packaging',
      'exe',
      'ChineseSimplified.isl',
    ),
    'ARCH': context.arch == ReleaseArch.arm64 ? 'arm64' : 'x64',
  };
}

TargetPlan planExe(PackageContext context) {
  final config = context.makeConfig('exe');
  final name = context.assetName(context.arch, 'exe', form: ReleaseForm.setup);
  final baseName = p.basenameWithoutExtension(name);
  final evidenceName = '$baseName.windows-setup.json';
  final recordEvidence = context.desktopPreview || context.channel == 'stable';
  final stage = context.outputPath('${baseName}_exe');
  final script = context.outputPath('$baseName.iss');
  final variables = innoVariables(
    context,
    config,
    sourceDir: p.basename(stage),
    outputBaseName: baseName,
  );
  final template = context.path(
    'windows/packaging/exe/${config['script_template']}',
  );

  return TargetPlan(
    steps: [
      Task(
        'copy ${windowsBundlePath(context)} to $stage and render $script',
        () async {
          await recreateDirectory(stage);
          await _copyTree(windowsBundlePath(context), stage);
          final content = renderInnoScript(
            File(template).readAsStringSync(),
            variables,
          );
          File(script).writeAsBytesSync(utf8.encode('\uFEFF$content'));
        },
      ),
      Command(isccPath(), [script]),
      if (recordEvidence)
        Task('record the setup identity and its staged payload', () async {
          final payload = <String, String>{};
          for (final entity in Directory(stage).listSync(recursive: true)) {
            if (entity is File) {
              final path = p.relative(entity.path, from: stage);
              payload[p.split(path).join('/')] = await _fileDigest(entity);
            }
          }
          final evidence = {
            'commit': context.commit,
            'installerSha256': await _fileDigest(
              File(context.outputPath(name)),
            ),
            'appId': variables['APP_ID'],
            'appVersion': variables['APP_VERSION'],
            'installDirectory': variables['INSTALL_DIR_NAME'],
            'appDataDirectory': variables['APP_DATA_DIR'],
            'helperName': variables['HELPER_NAME'],
            'autostartId': variables['AUTOSTART_ID'],
            'protocolSchemes': variables['PROTOCOL_SCHEMES'],
            'architecture': variables['ARCH'],
            'payloadSha256': payload,
          };
          File(context.outputPath(evidenceName)).writeAsStringSync(
            '${const JsonEncoder.withIndent('  ').convert(evidence)}\n',
          );
        }),
      Task('remove $stage and $script', () async {
        Directory(stage).deleteSync(recursive: true);
        File(script).deleteSync();
      }),
    ],
    artifacts: [
      PlannedArtifact(name: name, arch: context.arch, form: ReleaseForm.setup),
    ],
    evidenceNames: [if (recordEvidence) evidenceName],
  );
}

Future<String> _fileDigest(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

TargetPlan planZip(PackageContext context) {
  final name = context.assetName(
    context.arch,
    'zip',
    form: ReleaseForm.portable,
  );
  final bundle = windowsBundlePath(context);
  return TargetPlan(
    steps: [
      Task(
        'zip the contents of $bundle into ${context.outputPath(name)}',
        () async {
          final encoder = ZipFileEncoder();
          await encoder.zipDirectory(
            Directory(bundle),
            filename: context.outputPath(name),
          );
        },
      ),
    ],
    artifacts: [
      PlannedArtifact(
        name: name,
        arch: context.arch,
        form: ReleaseForm.portable,
      ),
    ],
  );
}

Future<void> _copyTree(String from, String to) async {
  await for (final entity in Directory(from).list(recursive: true)) {
    final target = p.join(to, p.relative(entity.path, from: from));
    if (entity is Directory) {
      Directory(target).createSync(recursive: true);
    } else if (entity is File) {
      Directory(p.dirname(target)).createSync(recursive: true);
      entity.copySync(target);
    }
  }
}
