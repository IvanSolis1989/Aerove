import 'dart:io';

import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/core/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'seeds GeoSite locally and initializes the Core without MMDB or ASN',
    () async {
      final home = await Directory.systemTemp.createTemp('geo-seed-');
      addTearDown(() => home.delete(recursive: true));
      await useAppPaths(home);
      final mocks = coreMocks();
      when(
        () => mocks.api.init(home: home.path, sdkInt: 34),
      ).thenAnswer((_) async {});

      await CoreController.initGeo();

      expect(await File(join(home.path, GEOSITE)).length(), greaterThan(0));
      expect(await File(join(home.path, MMDB)).exists(), isFalse);
      expect(await File(join(home.path, ASN)).exists(), isFalse);
      verifyZeroInteractions(mocks.api);

      await mocks.controller.init(34);

      verify(() => mocks.api.init(home: home.path, sdkInt: 34)).called(1);
    },
  );
}
