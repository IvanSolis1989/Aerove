import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/meow_rule_module_import.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));
  const rules = '[Rule]\nDOMAIN,synthetic.test,REJECT\n';
  String add(String yaml, {String file = 'local.sgmodule'}) => utf8.decode(
    appendMeowRuleModule(
      profile: bytes(yaml),
      filename: file,
      module: bytes(rules),
    ),
  );

  test(
    'appends selected module while preserving comments and unrelated source',
    () {
      const source = '# original\nrules: [MATCH,DIRECT]  # fall-through\n';
      final added = add(source);
      expect(added, startsWith(source));
      expect(loadYaml(added)['module'].single, {
        'name': 'local',
        'type': 'inline',
        'content': rules,
      });
    },
  );

  test('appends to block and flow lists in their original order', () {
    for (final source in [
      'module:\n  - {name: first, type: file, path: existing.sgmodule} # original\nrules: []\n',
      '{module: [{name: first, type: file, path: existing.sgmodule}], rules: []}',
      'module: [{name: first, type: file, path: existing.sgmodule},]\nrules: []\n',
    ]) {
      final document = loadYaml(add(source));
      expect(document['module'].map((row) => row['name']), ['first', 'local']);
      expect(document['module'].first['path'], 'existing.sgmodule');
      expect(document['rules'], isEmpty);
    }
  });

  test('combines pasted modules and retains embedded comments', () {
    const source =
        'surge-modules: |\n  [Module]\n  # original comment\n'
        '  https://example.invalid/remote.sgmodule\nrules: []\n';
    final added = add(source);
    expect(added, contains('original comment'));
    final document = loadYaml(added);
    expect(
      document['surge-modules'].first,
      'https://example.invalid/remote.sgmodule',
    );
    expect(document['surge-modules'].last['content'], rules);
    expect(document['rules'], isEmpty);
  });

  test(
    'rejects replacement, aliased changes, and over-limit picked data',
    () async {
      expect(() => add(add('rules: []')), throwsFormatException);
      expect(
        () => add(
          'preserved: &sources [https://example.invalid/one]\nmodule: *sources\nrules: []\n',
        ),
        throwsFormatException,
      );
      await expectLater(
        readMeowRuleModuleBytes(
          Stream.value(Uint8List(maxMeowRuleModuleProfileBytes + 1)),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'supplies the explicitly selected reference and preserves other source',
    () {
      const source =
          'surge-modules:\n'
          '  - {name: First, type: file, path: other/local.sgmodule} # untouched\n'
          '  - name: Selected # module identity\n'
          "    type: 'file' # source comment\n"
          '    "path": "modules/local.sgmodule" # original path comment\n'
          '    arguments: {policy: REJECT}\n'
          '    enabled: false\n'
          'rules: [MATCH,DIRECT] # fall-through\n';
      final profile = bytes(source);
      final references = meowRuleModuleReferences(profile);
      expect(references.map((reference) => reference.path), [
        'other/local.sgmodule',
        'modules/local.sgmodule',
      ]);
      final updated = utf8.decode(
        supplyMeowRuleModuleReference(
          profile: profile,
          reference: references.last,
          filename: 'local.sgmodule',
          module: bytes(rules),
        ),
      );
      expect(
        updated,
        source
            .replaceFirst(
              "'file' # source comment",
              "'inline' # source comment",
            )
            .replaceFirst(
              '"path": "modules/local.sgmodule"',
              '"content": ${jsonEncode(rules)}',
            ),
      );
      expect(loadYaml(updated)['surge-modules'][1], {
        'name': 'Selected',
        'type': 'inline',
        'content': rules,
        'arguments': {'policy': 'REJECT'},
        'enabled': false,
      });
      expect(utf8.decode(profile), source);
    },
  );

  test(
    'refuses a mismatched, stale, or aliased reference without altering input',
    () {
      const source =
          '{module: [{name: first, type: file, path: local.sgmodule}], rules: []}';
      final profile = bytes(source);
      final reference = meowRuleModuleReferences(profile).single;
      Uint8List supply(Uint8List input, String file) =>
          supplyMeowRuleModuleReference(
            profile: input,
            reference: reference,
            filename: file,
            module: bytes(rules),
          );
      expect(() => supply(profile, 'other.sgmodule'), throwsFormatException);
      expect(
        () => supply(
          bytes(source.replaceFirst('first', 'renamed')),
          'local.sgmodule',
        ),
        throwsFormatException,
      );
      expect(
        meowRuleModuleReferences(
          bytes(source.replaceFirst('local.sgmodule', '../outside.sgmodule')),
        ),
        isEmpty,
      );
      final sharedPath = bytes(
        'storedPath: &shared local.sgmodule\nmodule: [{name: first, type: file, path: *shared}]\nrules: []\n',
      );
      expect(() => supply(sharedPath, 'local.sgmodule'), throwsFormatException);
      final updated = utf8.decode(supply(profile, 'local.sgmodule'));
      expect(loadYaml(updated)['module'][0]['content'], rules);
      expect(loadYaml(updated)['rules'], isEmpty);
      expect(utf8.decode(profile), source);
    },
  );
}
