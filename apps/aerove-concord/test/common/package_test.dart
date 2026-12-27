import 'package:aerove_concord/common/package.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  for (final name in ['clash', 'fl_clash']) {
    test('the User-Agent leads with AEROVE Concord on a build named $name', () {
      final info = PackageInfo(
        appName: name,
        packageName: 'test',
        version: '1.2.3',
        buildNumber: '1',
      );
      expect(
        info.ua,
        startsWith('AEROVE Concord/v1.2.3 clash-verge Platform/'),
      );
    });
  }
}
