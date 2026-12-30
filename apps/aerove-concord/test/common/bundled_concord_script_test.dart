import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/path.dart';
import 'package:aerove_concord/common/recipe.dart';
import 'package:aerove_concord/database/bundled_concord_script.dart';
import 'package:aerove_concord/database/database.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

import '../helpers/app_paths.dart';
import '../helpers/core_compose.dart';

const _updateUrl =
    'https://raw.githubusercontent.com/IvanSolis1989/Smart-Config-Kit/refs/heads/main/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js';
final _shortUpdateUrl = _updateUrl.replaceFirst('/refs/heads/main/', '/main/');
const _sourceDigest =
    '52fea993ad5290b91b4cf4177c52dd8dd42334166d01bf611a6e9ec7d60ddee2';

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
      expect(bytes.length, 183573);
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
