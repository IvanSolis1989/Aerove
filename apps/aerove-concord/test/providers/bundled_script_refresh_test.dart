import 'dart:io';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/database/bundled_concord_script.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/database.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => loadAppLocalizations(const Locale('en')));

  test(
    'auto refresh uses a custom URL on a previously bundled script',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      final home = await Directory.systemTemp.createTemp(
        'bundled-script-refresh',
      );
      addTearDown(() => home.delete(recursive: true));
      await useAppPaths(home);
      final store = useTestDatabase();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.uri.path);
        request.response.write('updated');
        await request.response.close();
      });
      final script = Script(
        id: 42,
        label: 'Custom routing',
        url: 'http://127.0.0.1:${server.port}/custom.js',
        lastUpdateTime: DateTime.utc(2000),
      );
      final file = File(await script.path);
      await file.writeAsStringAtomically('old');
      await store.scriptsDao.setAll([script]);
      globalState.packageInfo = PackageInfo(
        appName: 'AEROVE',
        packageName: 'dev.aerove.concord',
        version: '1.0.0',
        buildNumber: '1',
      );
      final container = ProviderContainer(
        overrides: [
          bundledConcordInstallationProvider.overrideWithValue(
            BundledConcordInstallation(script.id),
          ),
          profilesProvider.overrideWith(TestProfiles.new),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;

      await container.read(resourcesActionProvider.notifier).autoUpdate();

      expect(requests, ['/custom.js']);
      expect(await file.readAsString(), 'updated');
    },
  );
}
