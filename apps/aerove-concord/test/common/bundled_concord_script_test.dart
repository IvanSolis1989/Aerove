import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/path.dart';
import 'package:aerove_concord/common/recipe.dart';
import 'package:aerove_concord/core/api/core_api.dart';
import 'package:aerove_concord/core/api/core_client.dart';
import 'package:aerove_concord/core/api/dto.dart';
import 'package:aerove_concord/core/api/errors.dart';
import 'package:aerove_concord/core/api/rpc_core_api.dart';
import 'package:aerove_concord/database/bundled_concord_script.dart';
import 'package:aerove_concord/database/database.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' show join;

import '../helpers/app_paths.dart';
import '../core/api/fake_channel.dart';
import '../helpers/core_mocks.dart';
import '../helpers/core_compose.dart';

const _updateUrl =
    'https://raw.githubusercontent.com/IvanSolis1989/Smart-Config-Kit/refs/heads/main/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js';
final _shortUpdateUrl = _updateUrl.replaceFirst('/refs/heads/main/', '/main/');
const _sourceDigest =
    '139ce4f8b72fad8f386d1051b100e0d3c8c6589b648a917cd9b6ac6d463212f6';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late Directory home;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('aerove-bundled-script-');
    await useAppPaths(home);
    db = Database(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    await home.delete(recursive: true);
  });

  test(
    'installs exact bytes once and preserves edits, selections and deletion',
    () async {
      final installation = await installBundledConcordScript(db);

      final bundled = (await db.scriptsDao.query().get()).single;
      final file = File(await bundled.path);
      final bytes = await file.readAsBytes();
      expect(bundled.label, 'Smart-Config-Kit · Concord Smart');
      expect(bundled.url, _updateUrl);
      expect(bytes.length, 184562);
      expect(sha256.convert(bytes).toString(), _sourceDigest);
      expect(installation.scriptId, bundled.id);
      expect(installation.requiresManualUpdate(bundled), isTrue);
      expect(
        installation.requiresManualUpdate(
          bundled.copyWith(url: 'https://example.invalid/custom.js'),
        ),
        isFalse,
      );

      final existing = Profile.normal(label: 'no extension');
      final selected = Profile.normal(
        label: 'manually selected',
      ).copyWith(scriptId: bundled.id);
      await db.into(db.profiles).insert(existing.toCompanion());
      await db.into(db.profiles).insert(selected.toCompanion());
      const edit = 'function main(config) { return config }';
      await file.writeAsString(edit);
      expect((await installBundledConcordScript(db)).scriptId, bundled.id);

      expect((await db.scriptsDao.query().get()).single, bundled);
      expect(await file.readAsString(), edit);
      expect(
        {
          for (final profile in await db.profilesDao.query().get())
            profile.id: profile.scriptId,
        },
        {existing.id: null, selected.id: bundled.id},
      );

      await db.delete(db.scripts).go();
      await file.delete();
      await installBundledConcordScript(db);
      expect(await db.scriptsDao.query().get(), isEmpty);
      expect(await file.exists(), isFalse);
    },
  );

  test(
    'offers Smart beside an older or edited script with the same URL',
    () async {
      final original = Script.create(label: 'My routing', url: _shortUpdateUrl);
      await db.into(db.scripts).insert(original.toCompanion());
      final selected = Profile.normal().copyWith(scriptId: original.id);
      await db.into(db.profiles).insert(selected.toCompanion());
      const edit = 'function main(config) { return config }';
      final file = await File(await original.path).create(recursive: true);
      await file.writeAsString(edit);

      final installation = await installBundledConcordScript(db);

      final scripts = await db.scriptsDao.query().get();
      expect(scripts, hasLength(2));
      final retained = scripts.singleWhere(
        (script) => script.id == original.id,
      );
      expect(retained.url, original.url);
      expect(retained.label, original.label);
      expect(await file.readAsString(), edit);
      expect((await db.profilesDao.query().get()).single.scriptId, original.id);
      expect(installation.scriptId, isNot(original.id));
      expect(installation.requiresManualUpdate(retained), isFalse);
    },
  );

  test('reuses an existing byte-identical Smart import', () async {
    final original = Script.create(label: 'My routing', url: _shortUpdateUrl);
    await db.into(db.scripts).insert(original.toCompanion());
    final data = await rootBundle.load(
      'assets/data/smart-config-kit-concord.js',
    );
    final file = await File(await original.path).create(recursive: true);
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );

    final installation = await installBundledConcordScript(db);

    expect((await db.scriptsDao.query().get()).single.id, original.id);
    expect(installation.scriptId, isNull);
    expect(installation.requiresManualUpdate(original), isFalse);
  });

  test(
    'invalid installation state preserves deletion and custom update URLs',
    () async {
      await installBundledConcordScript(db);
      final script = (await db.scriptsDao.query().get()).single;
      await db.delete(db.scripts).go();
      final journal = File(join(home.path, 'smart-config-kit-concord.json'));
      await journal.writeAsString('{');

      final installation = await installBundledConcordScript(db);

      expect(await db.scriptsDao.query().get(), isEmpty);
      expect(await journal.readAsString(), '{');
      expect(installation.requiresManualUpdate(script), isTrue);
      expect(
        installation.requiresManualUpdate(
          script.copyWith(url: 'https://example.invalid/custom.js'),
        ),
        isFalse,
      );
    },
  );

  test(
    'resumes a committed script after interruption before completion',
    () async {
      await installBundledConcordScript(db);
      final id = (await db.scriptsDao.query().get()).single.id;
      final journal = File(join(home.path, 'smart-config-kit-concord.json'));
      await journal.writeAsString(
        jsonEncode({'scriptId': id, 'complete': false}),
      );

      final resumedId = await installBundledConcordScript(db);

      expect((await db.scriptsDao.query().get()).single.id, id);
      expect(resumedId.scriptId, id);
    },
  );

  composedTest(
    'imports a share-link subscription after the host rejects it as YAML',
    () async {
      await initProfileHostForTest();
      final client = CoreClient(FakeFrameChannel());
      addTearDown(client.close);
      final mocks = coreMocks();
      when(() => mocks.backend.api).thenReturn(RpcCoreApi(client));
      final file = File(join(home.path, 'imported-profile.yaml'));
      await file.writeAsString(
        base64Encode(utf8.encode('socks5://192.0.2.10:1080#Fixture')),
      );
      expect(await mocks.controller.validateProfile(file.path), isNull);
      expect(await file.readAsString(), contains('Fixture'));
    },
  );

  composedTest(
    'sends a whole profile and applies fallback after a script rejection',
    () async {
      await initProfileHostForTest();
      final channel = FakeFrameChannel()..connect();
      final client = CoreClient(channel);
      addTearDown(client.close);
      String? preparedPath;
      channel.sentListener = (message) {
        switch (message['method']) {
          case 'core.hello':
            channel.answerHello();
          case 'config.apply':
            final params = message['params'] as Map;
            if ((params['source'] as Map)['whole'] case final Map whole) {
              preparedPath = whole['path'] as String;
              final file = File(preparedPath!);
              expect(
                whole['sha256'],
                sha256.convert(file.readAsBytesSync()).toString(),
              );
              expect(file.readAsStringSync(), contains('MATCH,DIRECT'));
            }
            channel.answer(message['id'], {'warnings': []});
        }
      };
      final api = RpcCoreApi(client);
      final profileFile = File(join(home.path, 'source.yaml'));
      await profileFile.writeAsString('rules: ["MATCH,DIRECT"]');
      Future<ConfigApplyResult> apply(Recipe recipe) => api.applyConfig(
        profile: ComposeProfile(recipe),
        selection: const {},
        options: const CoreOptionsArg(testUrl: 'https://example.test'),
        host: const HostSettings(
          externalController: '',
          secret: '',
          externalControllerCors: ControllerCorsArg(
            allowOrigins: [],
            allowPrivateNetwork: false,
          ),
          hostCredential: '',
        ),
        tailscaleInbound: const {},
      );
      final prepared = await apply(Recipe(source: profileFile.path));
      expect(prepared.digest, isNotNull);
      expect(File(preparedPath!).existsSync(), isFalse);
      final scriptFile = File(join(home.path, 'bad.js'));
      await scriptFile.writeAsString(
        "function main() { throw new Error('bad test script') }",
      );
      await expectLater(
        apply(Recipe(source: profileFile.path, script: scriptFile.path)),
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.details,
            'details',
            {'kind': 'rejected', 'fellBack': true},
          ),
        ),
      );
      final params = channel.lastCall('config.apply')['params'] as Map;
      expect((params['source'] as Map)['fallback'], isA<Map>());
    },
  );

  for (final type in [ProfileType.url, ProfileType.file]) {
    composedTest(
      'runs the bundled JS with a regular ${type.name} recipe',
      () async {
        await installBundledConcordScript(db);
        final script = (await db.scriptsDao.query().get()).single;
        final profile = Profile.normal(
          label: 'Test subscription',
          url: type == ProfileType.url ? 'https://example.invalid/profile' : '',
        ).copyWith(scriptId: script.id);
        final source = File(await appPath.getProfilePath('${profile.id}'));
        await source.create(recursive: true);
        await source.writeAsString(
          jsonEncode({
            'proxies': [
              {
                'name': 'US fixture',
                'type': 'http',
                'server': '192.0.2.10',
                'port': 8080,
              },
            ],
          }),
        );
        final recipe = await sourceRecipeOf(
          profileId: profile.id,
          type: profile.type,
          trustInbounds: profile.trustInbounds,
          scriptId: profile.scriptId,
        );

        expect(recipe.script, await script.path);
        final configuration = await composedRecipeByCore(
          recipe,
          home,
          android: true,
        );
        final groups = (configuration['proxy-groups'] as List).cast<Map>();
        final auto = groups.singleWhere((group) => group['name'] == '♻️ 全球自动');
        expect(auto['type'], 'smart');
        expect(auto['proxies'], contains('US fixture'));
        expect(auto['icon'], anyOf(isNull, isEmpty));
        expect(configuration['rules'], isNotEmpty);
        expect(configuration['rule-providers'], isNotEmpty);
      },
    );
  }
}
