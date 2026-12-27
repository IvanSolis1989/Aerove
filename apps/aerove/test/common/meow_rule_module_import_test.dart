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
}
