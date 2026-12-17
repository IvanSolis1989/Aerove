import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'cold SQL HTTP rules seed a fresh confined Core cache and preserve request semantics',
    () async {
      final home = await Directory.systemTemp.createTemp('rule-cold-cache-');
      const url = 'https://example.com/rules';
      Future<({String path, File source})> compile(
        int sourceId,
        String body,
      ) async {
        final source = File(
          p.join(home.path, 'providers/rules', '$sourceId@$url'.toMd5()),
        );
        await source.parent.create(recursive: true);
        await source.writeAsString(body, flush: true);
        final digest = sha256.convert(await source.readAsBytes()).toString();
        final result = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: p.join(home.path, 'profiles'),
            profileId: 17,
            rawConfig: const {},
            realPatchConfig: const PatchClashConfig(),
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'fixture',
            injectedRuleProviders: const {
              'Library': {
                'type': 'http',
                'url': url,
                'format': 'text',
                'behavior': 'domain',
                'interval': 3600,
                'header': {
                  'Authorization': ['fixture'],
                },
              },
            },
          ),
          providerFileReferences: (
            proxies: const {},
            rules: {'Library': source.path},
          ),
          ruleSourceRevisions: {
            'Library': (providerId: sourceId, sha256: digest),
          },
        );
        final provider =
            (loadYaml(result.yaml) as YamlMap)['rule-providers']['Library'];
        expect(provider['url'], url);
        expect(provider['format'], 'text');
        expect(provider['interval'], 3600);
        expect(provider['header']['Authorization'], ['fixture']);
        final path = provider['path'] as String;
        expect(
          p.relative(path, from: home.path).replaceAll('\\', '/'),
          matches(r'^profiles/providers/17/rules/[0-9a-f]{32}$'),
        );
        expect(await File(path).readAsString(), body);
        return (path: path, source: source);
      }

      try {
        final first = await compile(11, 'first.example\n');
        await File(
          first.path,
        ).writeAsString('core automatic refresh\n', flush: true);
        expect(await first.source.readAsString(), 'first.example\n');
        final revision = await compile(11, 'newest.example\n');
        final other = await compile(12, 'other.example\n');
        expect(revision.path, isNot(first.path));
        expect(other.path, isNot(revision.path));
        expect(
          await File(first.path).readAsString(),
          'core automatic refresh\n',
        );
        expect(await revision.source.readAsString(), 'newest.example\n');
      } finally {
        await home.delete(recursive: true);
      }
    },
  );
  test(
    'same-name third script definition is not identified as the frozen SQL HTTP source',
    () async {
      final home = await Directory.systemTemp.createTemp(
        'rule-third-definition-',
      );
      const url = 'https://example.com/rules';
      final source = File(
        p.join(home.path, 'providers/rules', '11@$url'.toMd5()),
      );
      final cache = File(
        p.join(
          home.path,
          'profiles/providers/17/rules',
          'Library@$url'.toMd5(),
        ),
      );
      try {
        await source.parent.create(recursive: true);
        await source.writeAsString('sql.example\n');
        await cache.parent.create(recursive: true);
        await cache.writeAsString('third script cache\n');
        final expected = {
          'type': 'http',
          'url': url,
          'path': source.path,
          'behavior': 'domain',
          'format': 'text',
          'header': {
            'Authorization': ['sql'],
          },
        };
        final third = {
          ...expected,
          'header': {
            'Authorization': ['script third'],
          },
        };
        final result = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: p.join(home.path, 'profiles'),
            profileId: 17,
            rawConfig: {
              'rule-providers': {'Library': expected},
            },
            rawConfigJson: jsonEncode({
              'rule-providers': {'Library': third},
            }),
            realPatchConfig: const PatchClashConfig(),
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'fixture',
          ),
          ruleSourceDefinitions: {'Library': expected},
          providerFileReferences: (
            proxies: const {},
            rules: {'Library': source.path},
          ),
          ruleSourceRevisions: {
            'Library': (
              providerId: 11,
              sha256: sha256.convert(await source.readAsBytes()).toString(),
            ),
          },
        );
        final provider =
            (loadYaml(result.yaml) as YamlMap)['rule-providers']['Library'];
        expect(provider['header']['Authorization'], ['script third']);
        expect(
          p.normalize(provider['path'] as String),
          p.normalize(cache.path),
        );
        expect(await cache.readAsString(), 'third script cache\n');
        expect(await source.readAsString(), 'sql.example\n');
      } finally {
        await home.delete(recursive: true);
      }
    },
  );
  test('rule-cache paths on disk must match the live applied YAML', () {
    const yaml =
        'rule-providers:\n  Library:\n    type: http\n    path: /tmp/rules/0123456789abcdef0123456789abcdef\n  Other:\n    type: file\n';
    final live = yaml.toMd5();
    final paths = sqlRuleRuntimePathsFromYaml(yaml, appliedYamlMd5: live);
    expect(paths, {'Library': '/tmp/rules/0123456789abcdef0123456789abcdef'});
    final ahead = yaml.replaceFirst('0123456789abcdef', '123456789abcdef0');
    expect(sqlRuleRuntimePathsFromYaml(ahead, appliedYamlMd5: live), isEmpty);
  });
  test(
    'metadata render reuses the applied SQL cache path without reseeding',
    () async {
      final home = await Directory.systemTemp.createTemp('rule-reuse-cache-');
      const url = 'https://example.com/rules';
      final source = File(
        p.join(home.path, 'providers/rules', '11@$url'.toMd5()),
      );
      try {
        await source.parent.create(recursive: true);
        await source.writeAsString('first.example\n', flush: true);
        final digest = sha256.convert(await source.readAsBytes()).toString();
        final state = MakeRealProfileState(
          profilesPath: p.join(home.path, 'profiles'),
          profileId: 17,
          rawConfig: const {},
          realPatchConfig: const PatchClashConfig(),
          appendSystemDns: false,
          proxyGroups: const [],
          rules: const [],
          addedRules: const [],
          defaultUA: 'fixture',
          injectedRuleProviders: const {
            'Library': {
              'type': 'http',
              'url': url,
              'format': 'text',
              'behavior': 'domain',
              'interval': 3600,
              'header': {
                'Authorization': ['fixture'],
              },
            },
          },
        );
        Future<RealProfile> build({
          Map<String, String> paths = const {},
          SqlRuleRuntimePlan? runtimePlan,
          String? sourceDigest,
        }) => makeRealProfileTask(
          state,
          providerFileReferences: (
            proxies: const {},
            rules: {'Library': source.path},
          ),
          ruleSourceRevisions: {
            'Library': (providerId: 11, sha256: sourceDigest ?? digest),
          },
          sqlRuleRuntimePaths: paths,
          sqlRuleRuntimePlan: runtimePlan,
        );
        final firstPlan = SqlRuleRuntimePlan();
        final first = await build(runtimePlan: firstPlan);
        final path =
            ((loadYaml(first.yaml)
                    as YamlMap)['rule-providers']['Library']['path'])
                as String;
        expect(await File(path).exists(), isFalse);
        await withSqlRuleRuntimeCaches(
          home: home,
          seeds: firstPlan.pending,
          use: (handoff) async => handoff(),
        );
        await File(path).writeAsString('core automatic refresh\n', flush: true);
        final reused = await build(paths: {'Library': path});
        expect(reused.md5, first.md5);
        expect(reused.yaml, first.yaml);
        expect(
          ((loadYaml(reused.yaml)
              as YamlMap)['rule-providers']['Library']['path']),
          path,
        );
        expect(await File(path).readAsString(), 'core automatic refresh\n');
        final secondPlan = SqlRuleRuntimePlan(reusable: firstPlan.bindings);
        final second = await build(runtimePlan: secondPlan);
        expect(second.yaml, first.yaml);
        expect(secondPlan.pending, isEmpty);
        final changedPlan = SqlRuleRuntimePlan(reusable: firstPlan.bindings);
        final changed = await build(
          runtimePlan: changedPlan,
          sourceDigest: sha256.convert(utf8.encode('new revision')).toString(),
        );
        expect(changed.yaml, isNot(first.yaml));
        expect(changedPlan.pending.single.path, isNot(path));
        expect(await File(changedPlan.pending.single.path).exists(), isFalse);
      } finally {
        await home.delete(recursive: true);
      }
    },
  );

  test('an unpublished seed batch releases only files it created', () async {
    final home = await Directory.systemTemp.createTemp('rule-seed-owner-');
    addTearDown(() => home.delete(recursive: true));
    final source = File(p.join(home.path, 'providers', 'rules', 'a' * 32));
    await source.parent.create(recursive: true);
    const body = 'seed.example\n';
    await source.writeAsString(body);
    final digest = sha256.convert(utf8.encode(body)).toString();
    SqlRuleRuntimeSeed seed(String name) => (
      source: source.path,
      path: p.join(
        home.path,
        'profiles',
        'providers',
        '17',
        'rules',
        name * 32,
      ),
      digest: digest,
    );
    final abandoned = seed('b');
    final running = seed('c');
    await File(running.path).parent.create(recursive: true);
    await File(running.path).writeAsString('running Core refresh\n');
    await expectLater(
      withSqlRuleRuntimeCaches(
        home: home,
        seeds: [abandoned, running],
        use: (_) async => fail('Duplicate target must fail before use'),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await File(abandoned.path).exists(), isFalse);
    expect(await File(running.path).readAsString(), 'running Core refresh\n');
    expect(await source.readAsString(), body);
    await withSqlRuleRuntimeCaches(
      home: home,
      seeds: [abandoned],
      use: (_) async {
        expect(await File(abandoned.path).readAsString(), body);
      },
    );
    expect(await File(abandoned.path).exists(), isFalse);
    await expectLater(
      withSqlRuleRuntimeCaches(
        home: home,
        seeds: [abandoned],
        use: (handoff) async {
          handoff();
          throw StateError('Native response lost after publication');
        },
      ),
      throwsStateError,
    );
    expect(await File(abandoned.path).readAsString(), body);
  });
}
