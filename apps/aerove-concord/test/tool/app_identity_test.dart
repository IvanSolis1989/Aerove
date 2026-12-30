import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

import '../../tool/src/package/context.dart';
import '../../tool/src/package/macos.dart';
import '../../tool/src/package/steps.dart';
import '../../tool/src/package/windows.dart';

String _read(String path) => File(path).readAsStringSync();

YamlMap _yaml(String path) => loadYaml(_read(path)) as YamlMap;

void main() {
  test('the app displays AEROVE and keeps its package identity', () {
    final pubspec = _yaml('pubspec.yaml');
    expect(appDisplayName, 'AEROVE');
    expect(appName, 'AEROVE Concord');
    expect(packageName, 'dev.aerove.concord');
    expect(pubspec['name'], 'aerove_concord');
    expect(pubspec['description'], contains(appDisplayName));
    expect(pubspec['version'], '0.2.2-pre.2+2026123101');
  });

  test('build config keeps the Concord Core product identity', () {
    final config = _yaml('build_config.yaml');
    expect(config['product_name'], appName);
    expect(config['core_bundle_id'], '$packageName.core');
  });

  test('Android installs under dev.aerove.concord with its own label', () {
    expect(
      _read('android/common/src/main/res/values/strings.xml'),
      contains('<string name="app_name">$appDisplayName</string>'),
    );
    expect(
      _read('android/app/src/debug/AndroidManifest.xml'),
      contains('android:label="$appDisplayName Debug"'),
    );
    final gradle = _read('android/app/build.gradle.kts');
    expect(gradle, contains('applicationId = "$packageName"'));
    expect(
      gradle,
      contains('namespace = "com.follow.clash"'),
      reason: 'internal Kotlin/JNI namespace stays aligned with upstream',
    );
    expect(
      _read(
        'android/common/src/main/java/com/follow/clash/common/Components.kt',
      ),
      contains('const val PACKAGE_NAME = "$packageName"'),
    );
    expect(
      _read(
        'android/common/src/main/java/com/follow/clash/common/Components.kt',
      ),
      contains('private const val NAMESPACE = "com.follow.clash"'),
    );
  });

  test('macOS build, DMG and cask use the same owned app bundle', () {
    const bundle = '$appName.app';
    final appInfo = _read(
      'macos/Runner/Configs/AppInfo.xcconfig',
    ).split(RegExp(r'\r?\n'));
    expect(appInfo, contains('AEROVE_MACOS_PRODUCT_NAME = $appName'));
    expect(appInfo, contains(r'PRODUCT_NAME = $(AEROVE_MACOS_PRODUCT_NAME)'));
    expect(appInfo, contains('AEROVE_MACOS_BUNDLE_ID = $packageName'));
    expect(
      appInfo,
      contains(r'PRODUCT_BUNDLE_IDENTIFIER = $(AEROVE_MACOS_BUNDLE_ID)'),
    );
    expect(appInfo, contains('AEROVE_MACOS_DISPLAY_NAME = $appDisplayName'));
    expect(appInfo, contains('AEROVE_MACOS_INFO_PLIST = Runner/Info.plist'));
    expect(
      appInfo,
      contains(r'AEROVE_MACOS_MARKETING_VERSION = $(FLUTTER_BUILD_NAME)'),
    );
    final project = _read('macos/Runner.xcodeproj/project.pbxproj');
    expect(
      RegExp(
        r'baseConfigurationReference = [A-Z0-9]+ /\* AppInfo\.xcconfig \*/;',
      ).allMatches(project).length,
      3,
    );
    expect(
      r'INFOPLIST_KEY_CFBundleDisplayName = "$(AEROVE_MACOS_DISPLAY_NAME)";'
          .allMatches(project)
          .length,
      3,
    );
    expect(
      r'INFOPLIST_FILE = "$(AEROVE_MACOS_INFO_PLIST)";'
          .allMatches(project)
          .length,
      3,
    );
    final info = _read('macos/Runner/Info.plist');
    expect(
      info,
      matches(
        RegExp(
          r'<key>CFBundleIdentifier</key>\s*'
          r'<string>\$\(PRODUCT_BUNDLE_IDENTIFIER\)</string>',
        ),
      ),
    );
    expect(
      info,
      matches(
        RegExp(
          r'<key>CFBundleShortVersionString</key>\s*'
          r'<string>\$\(AEROVE_MACOS_MARKETING_VERSION\)</string>',
        ),
      ),
    );
    expect(project, contains('path = "$bundle";'));
    expect(
      '/$bundle/\$(BUNDLE_EXECUTABLE_FOLDER_PATH)/$appName'
          .allMatches(project)
          .length,
      3,
    );
    final scheme = _read(
      'macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme',
    );
    expect('BuildableName = "$bundle"'.allMatches(scheme).length, 5);
    final dmg = _yaml('macos/packaging/dmg/make_config.yaml');
    expect(dmg['title'], appDisplayName);
    expect(
      (dmg['contents'] as YamlList)
          .where(
            (item) => item['type'] == 'file' && item['path'].endsWith('.app'),
          )
          .map((item) => item['path']),
      [bundle],
    );
    final cask = _read('.github/homebrew_cask_template.rb');
    const caskToken = 'aerove-concord';
    expect(cask, contains('cask "$caskToken"'));
    expect(cask, contains('name "$appDisplayName"'));
    expect(cask, contains('app "$bundle"'));
    expect(cask, contains('"{{appdir}}/$bundle"'));
    expect(cask, contains('writable_paths: ["$bundle"]'));
    expect(cask, contains('uninstall quit: "$packageName"'));
    expect(
      RegExp(r'"(~/Library/[^"]+)"').allMatches(cask).map((match) => match[1]),
      [
        '~/Library/Application Support/$packageName',
        '~/Library/Caches/$packageName',
        '~/Library/Preferences/$packageName.plist',
        '~/Library/Saved Application State/$packageName.savedState',
      ],
    );
    expect(
      _read('.github/workflows/build.yaml'),
      contains(
        '.github/homebrew_cask_template.rb > ./brew/Casks/$caskToken.rb',
      ),
    );
  });

  test('macOS preview picks a different Runner and staged app bundle', () {
    final root = Directory.systemTemp.createTempSync('aerove-macos-identity-');
    addTearDown(() => root.deleteSync(recursive: true));
    const configPath = 'macos/packaging/dmg/make_config.yaml';
    final configFile = File.fromUri(root.uri.resolve(configPath));
    configFile.parent.createSync(recursive: true);
    File(configPath).copySync(configFile.path);

    PackageContext context({required bool preview}) => PackageContext(
      root: root.path,
      os: ReleaseOs.macos,
      arch: ReleaseArch.arm64,
      version: '0.2.1-pre.6.2026123005',
      channel: 'pre',
      commit: '0000000000000000000000000000000000000000',
      pubspecVersion: '0.2.1-pre.6+2026123005',
      description: appDisplayName,
      outputDirectory: 'dist',
      desktopPreview: preview,
    );

    final baseline = context(preview: false);
    final preview = context(preview: true);
    expect(macosBuildEnvironment(baseline), {
      'FLUTTER_XCODE_ARCHS': 'arm64',
      'FLUTTER_MACOS_ARM64_ONLY': 'false',
    });
    expect(prepareMacosPreview(baseline), isNull);
    final settings = macosBuildEnvironment(preview);
    expect(settings['AEROVE_DESKTOP_PREVIEW'], 'true');
    expect(
      settings['FLUTTER_XCODE_AEROVE_MACOS_PRODUCT_NAME'],
      '$appName Preview',
    );
    expect(
      settings['FLUTTER_XCODE_AEROVE_MACOS_BUNDLE_ID'],
      '$packageName.preview',
    );
    expect(
      settings['FLUTTER_XCODE_AEROVE_MACOS_DISPLAY_NAME'],
      '$appDisplayName Preview',
    );
    expect(settings['FLUTTER_XCODE_AEROVE_MACOS_MARKETING_VERSION'], '0.2.1');
    expect(prepareMacosPreview(preview), isNotNull);

    final ordinaryApp = Directory.fromUri(
      root.uri.resolve('$macosProductsPath/$appName.app/'),
    )..createSync(recursive: true);
    expect(
      FileSystemEntity.identicalSync(macosAppPath(baseline), ordinaryApp.path),
      isTrue,
    );
    expect(() => macosAppPath(preview), throwsA(isA<PackageError>()));
    final previewApp = Directory.fromUri(
      root.uri.resolve('$macosProductsPath/$appName Preview.app/'),
    )..createSync();
    expect(
      FileSystemEntity.identicalSync(macosAppPath(preview), previewApp.path),
      isTrue,
    );
  });

  test('Windows separates installer identity and data directory', () {
    const productDirectory = 'concord';
    const binary = 'FlClash';
    expect(
      _read('windows/CMakeLists.txt'),
      contains('set(BINARY_NAME "$binary")'),
    );
    final runner = _read('windows/runner/Runner.rc');
    expect(runner, contains('"CompanyName", "dev.aerove"'));
    expect(runner, contains('"FileDescription", "$appDisplayName"'));
    expect(runner, contains('"ProductName", "$productDirectory"'));
    expect(runner, contains('"OriginalFilename", "$binary.exe"'));
    expect(runner, contains('"InternalName", "clash"'));
    expect(
      _read('windows/runner/main.cpp'),
      contains('window.Create(L"$appDisplayName"'),
    );

    final installer = _yaml('windows/packaging/exe/make_config.yaml');
    expect(installer['app_name'], appDisplayName);
    expect(installer['display_name'], appDisplayName);
    expect(installer['autostart_id'], appName);
    expect(installer['executable_name'], '$binary.exe');
    expect(
      installer['app_id'],
      isNot('728B3532-C74B-4870-9068-BE70FE12A3E6'),
      reason: 'does not share FlClash uninstall/install identity',
    );
    expect(installer['install_dir_name'], '{autopf64}\\$appName');
    final template = _read('windows/packaging/exe/inno_setup.iss');
    PackageContext context({required bool preview}) => PackageContext(
      root: Directory.current.path,
      os: ReleaseOs.windows,
      arch: ReleaseArch.arm64,
      version: '0.2.1-pre.6.2026123005',
      channel: 'pre',
      commit: '0000000000000000000000000000000000000000',
      pubspecVersion: '0.2.1-pre.6+2026123005',
      description: 'AEROVE',
      outputDirectory: 'dist',
      desktopPreview: preview,
    );
    Map<String, String> variables(PackageContext windows) => innoVariables(
      windows,
      windows.makeConfig('exe'),
      sourceDir: 'stage',
      outputBaseName: 'out',
    );

    final baseline = context(preview: false);
    final inno = renderInnoScript(template, variables(baseline));
    expect(inno, contains('{userappdata}\\dev.aerove\\$productDirectory'));
    expect(inno, contains('{localappdata}\\dev.aerove\\$productDirectory'));
    expect(inno, contains("'$appName'"));
    expect(inno, contains('-Name FlClash,$coreFileName,$appHelperService'));
    expect(windowsBuildEnvironment(baseline), {
      'AEROVE_DESKTOP_PREVIEW': 'false',
    });

    final candidate = context(preview: true);
    final candidateVars = variables(candidate);
    final previewInno = renderInnoScript(template, candidateVars);
    expect(candidateVars['APP_ID'], isNot(installer['app_id']));
    expect(candidateVars['HELPER_NAME'], 'AEROVEConcordPreviewHelperService');
    expect(candidateVars['OTHER_HELPER_NAME'], 'AEROVEConcordHelperService');
    expect(candidateVars['AUTOSTART_ID'], 'AEROVE Concord Preview');
    expect(
      candidateVars['INSTALL_DIR_NAME'],
      '{autopf64}\\AEROVE Concord Preview',
    );
    expect(candidateVars['PROTOCOL_SCHEMES'], "'aerove-concord-preview'");
    expect(previewInno, contains('{userappdata}\\dev.aerove\\concord-preview'));
    expect(
      previewInno,
      contains('{localappdata}\\dev.aerove\\concord-preview'),
    );
    expect(runner, contains('"ProductName", "concord-preview"'));
    expect(windowsBuildEnvironment(candidate), {
      'AEROVE_DESKTOP_PREVIEW': 'true',
    });
    expect(planExe(baseline).evidenceNames, isEmpty);
    expect(
      planExe(candidate).evidenceNames.single,
      endsWith('-windows-arm64-setup.windows-setup.json'),
    );
  });

  test('stable Windows setup records its installer and staged payload', () async {
    final output = await Directory.systemTemp.createTemp('aerove-win-setup-');
    addTearDown(() => output.delete(recursive: true));
    const commit = 'bf01cca0dc1b45dab6f9e66a6887159078dd0e24';
    const appVersion = '0.2.1+2026123007';
    for (final (arch, installArch) in [
      (ReleaseArch.amd64, 'x64'),
      (ReleaseArch.arm64, 'arm64'),
    ]) {
      final context = PackageContext(
        root: Directory.current.path,
        os: ReleaseOs.windows,
        arch: arch,
        version: '0.2.1',
        channel: 'stable',
        commit: commit,
        pubspecVersion: appVersion,
        description: 'AEROVE',
        outputDirectory: output.path,
      );
      final plan = planExe(context);
      final base = 'AEROVE-Concord-0.2.1-windows-${arch.name}-setup';
      expect(plan.artifacts.map((artifact) => artifact.name), ['$base.exe']);
      expect(plan.evidenceNames, ['$base.windows-setup.json']);
      expect(plan.steps, [
        isA<Task>(),
        isA<Command>(),
        isA<Task>(),
        isA<Task>(),
      ]);
      await File(context.outputPath('$base.exe')).writeAsString('abc');
      final payload = File(context.outputPath('${base}_exe/data/app.so'));
      await payload.parent.create(recursive: true);
      await payload.writeAsString('hello');

      // Run only evidence recording. The test does not invoke the compiler.
      await plan.steps[2].run(verbose: false);

      final sidecar = File(context.outputPath(plan.evidenceNames.single));
      expect(jsonDecode(await sidecar.readAsString()), {
        'commit': commit,
        'installerSha256':
            'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
        'appId': '7E9F0B3A-4D5C-4C1E-9B2A-6F8D1E3C5A71',
        'appVersion': appVersion,
        'installDirectory': r'{autopf64}\AEROVE Concord',
        'appDataDirectory': 'concord',
        'helperName': 'AEROVEConcordHelperService',
        'autostartId': 'AEROVE Concord',
        'protocolSchemes': "'clash', 'clashmeta', 'flclash'",
        'architecture': installArch,
        'payloadSha256': {
          'data/app.so':
              '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
        },
      });
    }
  });

  test('Linux uses its own application id and visible package names', () {
    final cmake = _read('linux/CMakeLists.txt');
    expect(cmake, contains('set(BINARY_NAME "aerove-concord")'));
    expect(cmake, contains('set(APPLICATION_ID "$packageName")'));
    expect(linuxUrlHandlerDesktopId, 'aerove-concord-url-handler.desktop');
    expect(
      '"$appDisplayName"'
          .allMatches(_read('linux/runner/my_application.cc'))
          .length,
      2,
    );
    for (final format in ['deb', 'rpm', 'appimage']) {
      final config = _yaml('linux/packaging/$format/make_config.yaml');
      expect(config['display_name'], appDisplayName, reason: format);
      expect(config['generic_name'], appDisplayName, reason: format);
    }
    expect(
      _yaml('linux/packaging/deb/make_config.yaml')['package_name'],
      'aerove-concord',
    );
    expect(
      _yaml('linux/packaging/rpm/make_config.yaml')['package_name'],
      'aerove-concord',
    );
  });
}
