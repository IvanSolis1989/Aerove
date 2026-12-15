import 'dart:io';

import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

String _read(String path) => File(path).readAsStringSync();

YamlMap _yaml(String path) => loadYaml(_read(path)) as YamlMap;

void main() {
  test('the app keeps its own AEROVE Concord package identity', () {
    final pubspec = _yaml('pubspec.yaml');
    expect(appName, 'AEROVE Concord');
    expect(packageName, 'dev.aerove.concord');
    expect(pubspec['name'], 'aerove_concord');
    expect(pubspec['description'], contains(appName));
    expect(pubspec['version'], '0.1.0-alpha.1+2026121501');
  });

  test('build config carries the AEROVE Concord product and core id', () {
    final config = _yaml('build_config.yaml');
    expect(config['product_name'], appName);
    expect(config['core_bundle_id'], '$packageName.core');
  });

  test('Android installs under dev.aerove.concord with its own label', () {
    expect(
      _read('android/common/src/main/res/values/strings.xml'),
      contains('<string name="app_name">$appName</string>'),
    );
    expect(
      _read('android/app/src/debug/AndroidManifest.xml'),
      contains('android:label="$appName Debug"'),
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

  test('macOS keeps its own bundle id and visible display name', () {
    final appInfo = _read('macos/Runner/Configs/AppInfo.xcconfig');
    expect(appInfo, contains('PRODUCT_BUNDLE_IDENTIFIER = $packageName\n'));
    expect(
      'INFOPLIST_KEY_CFBundleDisplayName = $appName;'
          .allMatches(_read('macos/Runner.xcodeproj/project.pbxproj'))
          .length,
      3,
    );
    final dmg = _yaml('macos/packaging/dmg/make_config.yaml');
    expect(dmg['title'], appName);
    expect(
      (dmg['contents'] as YamlList).map((item) => item['path']),
      contains('FlClash.app'),
      reason: 'internal bundle/executable name remains aligned with upstream',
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
    expect(runner, contains('"FileDescription", "$appName"'));
    expect(runner, contains('"ProductName", "$productDirectory"'));
    expect(runner, contains('"OriginalFilename", "$binary.exe"'));
    expect(runner, contains('"InternalName", "clash"'));
    expect(
      _read('windows/runner/main.cpp'),
      contains('window.Create(L"$appName"'),
    );

    final installer = _yaml('windows/packaging/exe/make_config.yaml');
    expect(installer['app_name'], appName);
    expect(installer['display_name'], appName);
    expect(installer['executable_name'], '$binary.exe');
    expect(
      installer['app_id'],
      isNot('728B3532-C74B-4870-9068-BE70FE12A3E6'),
      reason: 'does not share FlClash uninstall/install identity',
    );
    expect(installer['install_dir_name'], isNull);
    final inno = _read('windows/packaging/exe/inno_setup.iss');
    expect(inno, contains('{userappdata}\\dev.aerove\\$productDirectory'));
    expect(inno, contains('{localappdata}\\dev.aerove\\$productDirectory'));
    expect(inno, contains('-Name FlClash,$coreFileName,$appHelperService'));
  });

  test('Linux uses its own application id and visible package names', () {
    final cmake = _read('linux/CMakeLists.txt');
    expect(cmake, contains('set(BINARY_NAME "FlClash")'));
    expect(cmake, contains('set(APPLICATION_ID "$packageName")'));
    expect(
      '"$appName"'.allMatches(_read('linux/runner/my_application.cc')).length,
      2,
    );
    for (final format in ['deb', 'rpm', 'appimage']) {
      final config = _yaml('linux/packaging/$format/make_config.yaml');
      expect(config['display_name'], appName, reason: format);
      expect(config['generic_name'], appName, reason: format);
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
