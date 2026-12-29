import 'dart:io';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/src/package/context.dart';
import '../../../tool/src/package/linux.dart';
import '../../../tool/src/package/tsnet_pin.dart';

void main() {
  test('the app looks for the names the Helper is built with', () {
    expect(appHelperService, 'AEROVEConcordHelperService');
    expect(helperSocketPath, '/run/aerove-concord/helper.sock');
    expect(helperUnitName, 'aerove-concord-helper.service');
    final names = {
      for (final line in File('services/helper/names.txt').readAsLinesSync())
        line.split('=').first: line.substring(line.indexOf('=') + 1),
    };

    expect(names, {
      'HELPER_SERVICE_NAME': appHelperService,
      'HELPER_PORT_KEY': helperPortKey,
      'HELPER_PORT_VALUE': helperPortValue,
      'HELPER_UNIT_PATH': helperUnitPath,
      'HELPER_SOCKET_PATH': helperSocketPath,
    });
    expect(
      helperServiceKey,
      'SYSTEM\\CurrentControlSet\\Services\\${names['HELPER_SERVICE_NAME']}',
    );
  });

  group('every delivery step reads the names the hook publishes', () {
    final hook = {
      for (final match
          in RegExp(r"^const (\w+) = '([^']*)';$", multiLine: true).allMatches(
            File(
              'plugins/setup/setup_hooks/lib/src/artifact_set.dart',
            ).readAsStringSync(),
          ))
        match[1]!: match[2]!,
    };
    final root = hook['artifactsDir']!;
    final current = hook['currentName']!;
    final manifest = hook['manifestName']!;

    test('the hook publishes the names the app starts', () {
      expect(hook['coreName'], coreFileName);
      expect(hook['helperName'], appHelperService);
      expect(hook['previewHelperName'], 'AEROVEConcordPreviewHelperService');
      expect(manifest, coreManifestName);
    });

    test('the CMake installs read the set the hook publishes', () {
      for (final path in ['windows/CMakeLists.txt', 'linux/CMakeLists.txt']) {
        expect(
          RegExp(
            r'^set\(CORE_ARTIFACTS_DIR "([^"]*)"\)$',
            multiLine: true,
          ).firstMatch(File(path).readAsStringSync())?[1],
          '\${CMAKE_CURRENT_SOURCE_DIR}/../$root/\${FLUTTER_TARGET_PLATFORM}',
          reason: path,
        );
      }
      for (final MapEntry(key: path, value: fragments) in {
        'windows/CMakeLists.txt': [
          '\${CORE_ARTIFACTS_DIR}/$current\\"',
          'set(core_manifest_file \\"\\\${core_set_dir}/$manifest\\")',
        ],
        'linux/CMakeLists.txt': [
          '\${CORE_ARTIFACTS_DIR}/$current\\"',
          'set(core_manifest_file \\"\\\${core_set_dir}/$manifest\\")',
        ],
        'windows/packaging/exe/inno_setup.iss': [
          '-Name FlClash,$coreFileName,{{HELPER_NAME}} -ErrorAction',
          "ExpandConstant('{app}\\\\{{HELPER_NAME}}.exe')",
        ],
      }.entries) {
        final script = File(path).readAsStringSync();
        for (final fragment in fragments) {
          expect(script, contains(fragment), reason: path);
        }
      }
    });

    test('Xcode stages the set the hook publishes and copies what it '
        'staged', () {
      final project = File(
        'macos/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      String phase(String name) => RegExp(
        '/\\* $name \\*/ = \\{\\n(.*?)\\n\\t\\t\\};',
        dotAll: true,
      ).firstMatch(project)![1]!;
      String field(String id, String key) => RegExp(
        '\\t$id /\\* [^*]* \\*/ = \\{[^\\n]*?$key = ([^;\\s]+)',
      ).firstMatch(project)![1]!;

      final copied = [
        for (final build in RegExp(
          r'([0-9A-F]{24}) /\*',
        ).allMatches(phase('Copy Core')))
          field(field(build[1]!, 'fileRef'), 'path'),
      ];
      final stage = phase('Stage Core');
      final outputs =
          RegExp(
            r'\boutputPaths = \((.*?)\);',
            dotAll: true,
          ).firstMatch(stage)?[1] ??
          '';
      final staged = [
        for (final output in RegExp(
          r'"\$\(BUILT_PRODUCTS_DIR\)/([^"]+)"',
        ).allMatches(outputs))
          output[1]!,
      ];

      expect(copied, [coreFileName, tsnetLibraries[ReleaseOs.macos]]);
      expect(staged, copied);
      expect(
        stage,
        allOf(
          contains(
            r'artifacts=\"$SRCROOT/../'
            '$root/macos'
            r'\"',
          ),
          contains(
            r'\"$artifacts/'
            '$current'
            r'\"',
          ),
          contains(
            r'manifest=\"$set_dir/'
            '$manifest'
            r'\"',
          ),
        ),
      );
    });
  });

  test('uninstalling a Linux package removes the unit the app installs', () {
    const previewUnit = 'aerove-concord-preview-helper.service';
    for (final preview in [false, true]) {
      final context = PackageContext(
        root: Directory.current.path,
        os: ReleaseOs.linux,
        arch: ReleaseArch.amd64,
        version: '0.2.1-pre.1',
        channel: 'pre',
        commit: 'fixture',
        pubspecVersion: '0.2.1-pre.1+1',
        description: 'test',
        outputDirectory: 'unused',
        desktopPreview: preview,
      );
      final unit = preview ? previewUnit : helperUnitName;
      final other = preview ? helperUnitName : previewUnit;
      final deb = debFiles(
        context,
        context.makeConfig('deb'),
      )['DEBIAN/postrm']!;
      final rpm = rpmSpec(context, context.makeConfig('rpm'));
      for (final script in [deb, rpm]) {
        expect(script, contains('systemctl disable --now $unit '));
        expect(script, contains('rm -f /etc/systemd/system/$unit'));
        expect(script, isNot(contains(other)));
      }
    }
  });
}
