import 'dart:convert';

import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/common/preferences.dart';
import 'package:aerove_concord/common/recipe.dart';
import 'package:aerove_concord/core/api/mapping.dart';
import 'package:aerove_concord/database/migration.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/action.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/preferences.dart';

const _preferred = {
  'mmdb':
      'https://fastly.jsdelivr.net/gh/Loyalsoldier/geoip@release/Country.mmdb',
  'asn':
      'https://fastly.jsdelivr.net/gh/Loyalsoldier/geoip@release/GeoLite2-ASN.mmdb',
  'geosite':
      'https://fastly.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat',
};

const _former = {
  'mmdb':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb',
  'asn':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/GeoLite2-ASN.mmdb',
  'geosite':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat',
};

Map<String, Object?> _serialized(Map<String, Object?> patch) => {
  ...const Config(themeProps: defaultThemeProps).toJson(),
  'patchClashConfig': patch,
};

void _expectWireSources(PatchClashConfig patch, Map<String, String> expected) {
  final recipe = recipePatchOf(
    PatchInputs(patchConfig: patch, appendSystemDns: false, defaultUA: 'test'),
  );
  expect(
    recipe
        .map((entry) => entry.toJson())
        .singleWhere((entry) => entry['path'] == '/geox-url'),
    {'op': 'replace', 'path': '/geox-url', 'value': expected},
  );
  final live = configPatchOf(
    patch,
    authentication: const [],
    hostCredential: '',
    options: const CoreOptions(testUrl: defaultTestUrl),
  ).toJson();
  expect(live['geoxUrl'], expected);
  expect(live['geoAutoUpdate'], patch.geoAutoUpdate);
  expect(live['geoUpdateInterval'], patch.geoUpdateInterval);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a fresh install loads, saves, and sends the three preferred sources',
    () async {
      await mockPreferences();
      final config = await migration.run();

      expect(config.patchClashConfig.geoXUrl.raw, _preferred);
      expect(await preferences.getUpgradeVersion(), Migration.upgradeVersion);
      final stored = Config.fromJson((await preferences.getConfigMap())!);
      expect(stored.patchClashConfig.geoXUrl.raw, _preferred);
      _expectWireSources(stored.patchClashConfig, _preferred);
    },
  );

  test(
    'installs migrate exact official URLs once and preserve partial custom settings',
    () async {
      final original = _serialized({
        'mixed-port': 7991,
        'geo-auto-update': false,
        'geo-update-interval': 68,
        'geox-url': {
          'mmdb': _former['mmdb'],
          'asn': '${_former['asn']}?custom=exact',
        },
      });
      await mockPreferences({
        configKey: jsonEncode(original),
        'version': Migration.currentVersion,
        'upgradeVersion': 9,
      });

      final config = await migration.run();
      final expected = {..._preferred, 'asn': '${_former['asn']}?custom=exact'};
      expect(config.patchClashConfig.geoXUrl.raw, expected);
      expect(config.patchClashConfig.geoAutoUpdate, isFalse);
      expect(config.patchClashConfig.geoUpdateInterval, 68);
      expect(config.patchClashConfig.mixedPort, 7991);
      expect(await preferences.getUpgradeVersion(), Migration.upgradeVersion);
      final written = (await preferences.getConfigMap())!;
      expect(Config.fromJson(written), config);
      _expectWireSources(config.patchClashConfig, expected);

      expect(await migration.run(), config);
      expect(await preferences.getConfigMap(), written);
    },
  );

  test(
    'a legacy Clash-only installation saves the same migrated sources',
    () async {
      await mockPreferences({
        clashConfigKey: jsonEncode({'geox-url': _former}),
      });
      final config = await migration.run();
      expect(config.patchClashConfig.geoXUrl.raw, _preferred);
      expect(await preferences.getClashConfigMap(), isNull);
      expect(Config.fromJson((await preferences.getConfigMap())!), config);
    },
  );

  test(
    'restoration migrates official fields and preserves carried and omitted settings',
    () async {
      final container = ProviderContainer()..listen(configProvider, (_, _) {});
      addTearDown(container.dispose);
      final patch = container.read(patchClashConfigProvider.notifier);
      const customSite = 'https://example.com/local-site.dat';
      const customAsn = 'https://example.com/restored-asn.mmdb';
      patch.value = defaultClashConfig.copyWith(
        geoXUrl: {...defaultGeoXUrl, GeoResource.GEOSITE: customSite},
        geoAutoUpdate: false,
        geoUpdateInterval: 52,
      );
      final restore = container.read(backupActionProvider.notifier);
      final data = MigrationData(
        configMap: _serialized({
          'mixed-port': 7990,
          'geo-auto-update': true,
          'geox-url': {'mmdb': _former['mmdb'], 'asn': customAsn},
        }),
      );

      await restore.applyRestore(data, RestoreOption.onlyProfiles);
      expect(
        container.read(patchClashConfigProvider).geoXUrl[GeoResource.ASN],
        _preferred['asn'],
      );
      expect(container.read(patchClashConfigProvider).geoAutoUpdate, isFalse);

      await restore.applyRestore(data, RestoreOption.all);
      final updated = container.read(patchClashConfigProvider);
      expect(updated.geoUpdateInterval, 52);
      expect(updated.geoAutoUpdate, isTrue);
      expect(updated.mixedPort, 7990);
      _expectWireSources(updated, {
        'mmdb': _preferred['mmdb']!,
        'asn': customAsn,
        'geosite': customSite,
      });
    },
  );

  for (final carriesAsn in [false, true]) {
    test(
      'restoration preserves omitted old sources (backup carries ASN: $carriesAsn)',
      () async {
        final container = ProviderContainer()
          ..listen(configProvider, (_, _) {});
        addTearDown(container.dispose);
        container
            .read(patchClashConfigProvider.notifier)
            .value = defaultClashConfig.copyWith(
          geoXUrl: {
            ...defaultGeoXUrl,
            GeoResource.MMDB: _former['mmdb']!,
            GeoResource.ASN: _former['asn']!,
          },
        );
        final restore = container.read(backupActionProvider.notifier);
        await restore.applyRestore(
          MigrationData(
            configMap: _serialized({
              if (carriesAsn) 'geox-url': {'asn': _former['asn']},
            }),
          ),
          RestoreOption.all,
        );

        _expectWireSources(container.read(patchClashConfigProvider), {
          ..._preferred,
          'mmdb': _former['mmdb']!,
          'asn': carriesAsn ? _preferred['asn']! : _former['asn']!,
        });
      },
    );
  }
}
