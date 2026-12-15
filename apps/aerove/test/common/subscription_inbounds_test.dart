import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/core_capabilities.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:yaml/yaml.dart';

Map<String, dynamic> _subscription() => {
  'listeners': [
    {'type': 'mixed', 'name': 'extra', 'port': 1234},
  ],
  'tunnels': ['tcp,0.0.0.0:1234,example.test:443,DIRECT'],
  'ss-config': 'ss://cipher:password@:1234',
  'vmess-config': 'vmess://uuid@:1234',
  'tuic-server': {'enable': true, 'listen': '0.0.0.0:1234'},
  'tls': {
    'custom-certificates': ['cert-a'],
    'custom-certifactes': ['cert-b'],
  },
  'dns': {'enable': true, 'listen': '0.0.0.0:53'},
  'ntp': {'enable': true, 'write-to-system': true},
  'iptables': {'enable': true, 'inbound-interface': 'br-lan.10'},
  'proxies': [
    {'name': 'kept', 'type': 'direct'},
  ],
};

const _keptEitherWay = <String, dynamic>{
  'dns': {'enable': true, 'listen': '0.0.0.0:53'},
  'ntp': {'enable': true, 'write-to-system': false},
  'iptables': {'enable': false},
  'proxies': [
    {'name': 'kept', 'type': 'direct'},
  ],
};

Future<RealProfile> _buildProfile({
  required Map<String, dynamic> rawConfig,
  bool trustInbounds = false,
  bool subscriptionProfile = false,
  String coreId = 'mihomo',
  bool safeMode = false,
}) => makeRealProfileTask(
  MakeRealProfileState(
    profilesPath: '/profiles',
    profileId: 14,
    rawConfig: rawConfig,
    realPatchConfig: newPatchClashConfig(coreId),
    appendSystemDns: false,
    proxyGroups: const [],
    rules: const [],
    addedRules: const [],
    defaultUA: 'AEROVE-Test',
    safeMode: safeMode,
    trustInbounds: trustInbounds,
    subscriptionProfile: subscriptionProfile,
  ),
  coreId: coreId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sanitizeSubscriptionConfig', () {
    test('disables and counts inbounds for an untrusted subscription', () {
      final sanitized = sanitizeSubscriptionConfig(
        _subscription(),
        trustInbounds: false,
      );

      expect(sanitized.config, {
        'listeners': <Object>[],
        'tunnels': <Object>[],
        'ss-config': '',
        'vmess-config': '',
        'tuic-server': {'enable': false},
        ..._keptEitherWay,
      });
      expect(sanitized.ignoredInbounds, 5);
    });

    test('keeps inbounds for a trusted subscription and still strips system '
        'effects', () {
      final sanitized = sanitizeSubscriptionConfig(
        _subscription(),
        trustInbounds: true,
      );

      expect(sanitized.config, {
        'listeners': [
          {'type': 'mixed', 'name': 'extra', 'port': 1234},
        ],
        'tunnels': ['tcp,0.0.0.0:1234,example.test:443,DIRECT'],
        'ss-config': 'ss://cipher:password@:1234',
        'vmess-config': 'vmess://uuid@:1234',
        'tuic-server': {'enable': true, 'listen': '0.0.0.0:1234'},
        ..._keptEitherWay,
      });
      expect(sanitized.ignoredInbounds, 0);
    });

    test('counts each inbound that could have opened', () {
      int ignored(Map<String, dynamic> config) => sanitizeSubscriptionConfig(
        config,
        trustInbounds: false,
      ).ignoredInbounds;

      expect(
        ignored({
          'listeners': [
            {'name': 'a'},
            {'name': 'b'},
          ],
          'tunnels': ['one', 'two', 'three'],
        }),
        5,
      );
      expect(
        ignored({
          'listeners': <Object>[],
          'tunnels': null,
          'ss-config': '',
          'vmess-config': '',
          'tuic-server': {'enable': false, 'listen': '0.0.0.0:1234'},
          'iptables': {'enable': true},
        }),
        0,
      );
      expect(ignored({}), 0);
    });

    test('Meow keeps only listener shapes its fixed host can consume', () {
      final sanitized = sanitizeSubscriptionConfig(
        {
          'listeners': [
            {
              'name': 'ok',
              'type': 'mixed',
              'port': 7890,
              'listen': '127.0.0.1',
            },
            {
              'name': 'ss',
              'type': 'ss',
              'port': 8388,
              'cipher': 'aes-128-gcm',
              'password': 'secret',
            },
            {'name': 'dup', 'type': 'http', 'port': 8080},
            {'name': 'dup', 'type': 'http', 'port': 8081},
            {'name': 'tp', 'type': 'tproxy', 'port': 12345, 'firewall': true},
            {'name': 'vless', 'type': 'vless', 'port': 443, 'users': []},
            {'name': 'rule', 'type': 'mixed', 'port': 7891, 'rule': 'x'},
          ],
          'tunnels': ['one', 'two'],
          'ss-config': 'ss://cipher:password@:1234',
          'vmess-config': '',
          'tuic-server': {'enable': true},
          'inbounds': [
            {'name': 'alias'},
          ],
          'inbound-providers': {'p': {}},
        },
        trustInbounds: true,
        coreId: CoreCapabilities.meow.coreId,
      );

      expect(sanitized.config['listeners'], [
        {'name': 'ok', 'type': 'mixed', 'port': 7890, 'listen': '127.0.0.1'},
        {
          'name': 'ss',
          'type': 'ss',
          'port': 8388,
          'cipher': 'aes-128-gcm',
          'password': 'secret',
        },
        {'name': 'dup', 'type': 'http', 'port': 8080},
      ]);
      expect(sanitized.config.containsKey('tunnels'), isFalse);
      expect(sanitized.config.containsKey('ss-config'), isFalse);
      expect(sanitized.config.containsKey('vmess-config'), isFalse);
      expect(sanitized.config.containsKey('tuic-server'), isFalse);
      expect(sanitized.config.containsKey('inbounds'), isFalse);
      expect(sanitized.config.containsKey('inbound-providers'), isFalse);
      expect(sanitized.ignoredInbounds, 10);
    });
  });

  group('makeRealProfileTask inbound policy', () {
    test(
      'closes untrusted subscription inbounds and reports the count',
      () async {
        final result = await _buildProfile(
          rawConfig: _subscription(),
          subscriptionProfile: true,
        );
        final config = loadYaml(result.yaml) as YamlMap;

        expect(config['listeners'], isEmpty);
        expect(config['tunnels'], isEmpty);
        expect(config['ss-config'], '');
        expect(config['vmess-config'], '');
        expect(config['tuic-server']['enable'], false);
        expect(config['iptables']['enable'], false);
        expect(config['ntp']['write-to-system'], false);
        expect(result.ignoredInbounds, 5);
      },
    );

    test('keeps trusted subscription inbounds for Mihomo', () async {
      final result = await _buildProfile(
        rawConfig: _subscription(),
        subscriptionProfile: true,
        trustInbounds: true,
      );
      final config = loadYaml(result.yaml) as YamlMap;

      expect(config['listeners'], [
        {'type': 'mixed', 'name': 'extra', 'port': 1234},
      ]);
      expect(config['tunnels'], ['tcp,0.0.0.0:1234,example.test:443,DIRECT']);
      expect(config['ss-config'], 'ss://cipher:password@:1234');
      expect(config['vmess-config'], 'vmess://uuid@:1234');
      expect(config['tuic-server']['enable'], true);
      expect(result.ignoredInbounds, 0);
    });

    test('leaves local profiles as written', () async {
      final result = await _buildProfile(rawConfig: _subscription());
      final config = loadYaml(result.yaml) as YamlMap;

      expect(config['listeners'], [
        {'type': 'mixed', 'name': 'extra', 'port': 1234},
      ]);
      expect(config['ss-config'], 'ss://cipher:password@:1234');
      expect(result.ignoredInbounds, 0);
    });

    test(
      'Meow drops legacy inbound keys and unusable listeners when trusted',
      () async {
        final result = await _buildProfile(
          rawConfig: {
            'proxies': [
              {
                'name': 'ok',
                'type': 'ss',
                'server': 'a.test',
                'port': 443,
                'cipher': 'aes-128-gcm',
                'password': 'p',
              },
            ],
            'listeners': [
              {'name': 'ok', 'type': 'mixed', 'port': 7890},
              {'name': 'bad', 'type': 'vless', 'port': 443, 'users': []},
            ],
            'tunnels': ['one'],
            'tuic-server': {'enable': true},
          },
          coreId: CoreCapabilities.meow.coreId,
          subscriptionProfile: true,
          trustInbounds: true,
        );
        final config = loadYaml(result.yaml) as YamlMap;

        expect(config['listeners'], [
          {'name': 'ok', 'type': 'mixed', 'port': 7890},
        ]);
        expect(config.containsKey('tunnels'), isFalse);
        expect(config.containsKey('tuic-server'), isFalse);
        expect(result.ignoredInbounds, 3);
        expect(result.yaml, isNot(contains('vless')));
      },
    );

    test('safe mode closes even trusted subscription inbounds', () async {
      final result = await _buildProfile(
        rawConfig: _subscription(),
        subscriptionProfile: true,
        trustInbounds: true,
        safeMode: true,
      );
      final config = loadYaml(result.yaml) as YamlMap;

      expect(config['listeners'], isEmpty);
      expect(config['tunnels'], isEmpty);
      expect(config['tuic-server']['enable'], false);
    });
  });

  group('Profile trustInbounds persistence', () {
    test('round-trips JSON and defaults missing fields to false', () {
      const profile = Profile(
        id: 7,
        label: 'Sub',
        url: 'https://example.com/sub',
        autoUpdateDuration: Duration.zero,
        trustInbounds: true,
      );
      final encoded =
          jsonDecode(jsonEncode(profile.toJson())) as Map<String, Object?>;
      expect(Profile.fromJson(encoded).trustInbounds, isTrue);
      expect(
        Profile.fromJson(
          Map<String, Object?>.from(encoded)..remove('trustInbounds'),
        ).trustInbounds,
        isFalse,
      );
    });

    test(
      'schema 23 profile rows migrate to trust_inbounds default false',
      () async {
        final directory = Directory.systemTemp.createTempSync(
          'trust-inbounds-',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final file = File('${directory.path}/database.sqlite');
        final seed = db.Database(NativeDatabase(file));
        await seed.profiles.put(
          const Profile(
            id: 3,
            label: 'legacy',
            url: 'https://example.com/sub',
            autoUpdateDuration: Duration.zero,
          ).copyWith(trustInbounds: true).toCompanion(),
        );
        await seed.close();

        final raw = sqlite.sqlite3.open(file.path);
        raw.execute('ALTER TABLE profiles DROP COLUMN trust_inbounds');
        raw.execute('PRAGMA user_version = 23');
        raw.dispose();

        final database = db.Database(NativeDatabase(file));
        addTearDown(database.close);
        final migrated = await database.profilesDao.get(3);
        expect(migrated, isNotNull);
        expect(migrated!.label, 'legacy');
        expect(migrated.trustInbounds, isFalse);
        final columns = await database
            .customSelect('PRAGMA table_info("profiles")')
            .get();
        expect(
          columns.map((row) => row.read<String>('name')),
          contains('trust_inbounds'),
        );
        await database.profiles.put(
          migrated.copyWith(trustInbounds: true).toCompanion(),
        );
        expect((await database.profilesDao.get(3))!.trustInbounds, isTrue);
      },
    );

    test(
      'old schema 23 backup snapshots restore with trustInbounds false',
      () async {
        final directory = Directory.systemTemp.createTempSync('old-backup-');
        addTearDown(() => directory.deleteSync(recursive: true));
        final file = File('${directory.path}/database.sqlite');
        final seed = db.Database(NativeDatabase(file));
        await seed.profiles.put(
          const Profile(
            id: 9,
            label: 'backup-legacy',
            url: 'https://example.com/sub',
            autoUpdateDuration: Duration.zero,
          ).toCompanion(),
        );
        await seed.close();
        final raw = sqlite.sqlite3.open(file.path);
        raw.execute('ALTER TABLE profiles DROP COLUMN trust_inbounds');
        raw.execute('PRAGMA user_version = 23');
        raw.dispose();

        final archive = '${directory.path}/backup.zip';
        await writeBackupArchive(
          archivePath: archive,
          configMap: {'version': 1},
          databaseSnapshotPath: file.path,
          homeDirPath: directory.path,
          entries: const [],
        );
        final staging = '${directory.path}${Platform.pathSeparator}staging';
        final data = await readBackupArchive(
          archivePath: archive,
          stagingDirPath: staging,
        );
        expect(data.profiles.single.label, 'backup-legacy');
        expect(data.profiles.single.trustInbounds, isFalse);
      },
    );
  });

  test('group type filtering helper remains available', () {
    expect(GroupType.selectableValues, isNot(contains(GroupType.Relay)));
    expect(CoreCapabilities.meow.supportsLegacyInboundKeys, isFalse);
    expect(CoreCapabilities.mihomo.supportsLegacyInboundKeys, isTrue);
  });
}
