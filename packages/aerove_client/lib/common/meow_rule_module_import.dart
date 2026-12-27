import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:yaml/yaml.dart';

const maxMeowRuleModuleProfileBytes = 4 * 1024 * 1024;

typedef MeowRuleModuleReference = ({int index, String name, String path});

extension MeowRuleModuleReferenceFile on MeowRuleModuleReference {
  String get filename => path.split('/').last;
}

List<MeowRuleModuleReference> meowRuleModuleReferences(Uint8List profile) {
  final (document, key) = _moduleDocument(utf8.decode(profile));
  final list = document[key];
  if (list is! YamlList) return const [];
  final references = <MeowRuleModuleReference>[];
  for (final (index, row) in list.indexed) {
    if (row is! YamlMap || row['type'] != 'file') continue;
    final name = row['name'];
    final path = row['path'];
    if (name is String && path is String && _isProfileModulePath(path)) {
      references.add((index: index, name: name, path: path));
    }
  }
  return references;
}

Uint8List supplyMeowRuleModuleReference({
  required Uint8List profile,
  required MeowRuleModuleReference reference,
  required String filename,
  required Uint8List module,
}) {
  if (filename != reference.filename) {
    throw FormatException(
      'Expected ${reference.filename} for the selected Surge module',
    );
  }
  final content = _moduleText(module, filename);
  final source = utf8.decode(profile);
  final (document, key) = _moduleDocument(source);
  final list = document[key];
  final index = reference.index;
  if (list is! YamlList || index < 0 || index >= list.length) {
    throw const FormatException('The selected Surge module reference changed');
  }
  final row = list[index];
  if (row is! YamlMap ||
      row['type'] != 'file' ||
      row['name'] != reference.name ||
      row['path'] != reference.path ||
      !_isProfileModulePath(reference.path) ||
      row.containsKey('content')) {
    throw const FormatException('The selected Surge module reference changed');
  }

  final pathKey = row.nodes.keys.cast<YamlNode>().singleWhere(
    (node) => node.value == 'path',
  );
  final typeValue = row.nodes['type']!;
  final pathValue = row.nodes['path']!;
  final edits =
      [
        (node: pathKey, value: _replaceWord(pathKey.span.text, 'content')),
        (node: pathValue, value: jsonEncode(content)),
        (node: typeValue, value: _replaceWord(typeValue.span.text, 'inline')),
      ]..sort(
        (left, right) =>
            right.node.span.start.offset.compareTo(left.node.span.start.offset),
      );
  var updated = source;
  var lastStart = row.span.end.offset;
  for (final edit in edits) {
    final span = edit.node.span;
    if (span.start.offset < row.span.start.offset ||
        span.end.offset > lastStart ||
        span.text.contains('\n')) {
      throw const FormatException(
        r'$.module: selected source fields cannot be edited independently',
      );
    }
    updated = updated.replaceRange(
      span.start.offset,
      span.end.offset,
      edit.value,
    );
    lastStart = span.start.offset;
  }
  final expected = List.of(list);
  expected[index] = Map.of(row)
    ..remove('path')
    ..['type'] = 'inline'
    ..['content'] = content;
  return _verifiedBytes(profile, updated, document, key, expected);
}

Future<Uint8List> readMeowRuleModuleBytes(Stream<List<int>> input) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in input) {
    if (chunk.length > maxMeowRuleModuleProfileBytes - bytes.length) {
      throw const FormatException('Surge module input exceeds 4 MiB');
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

Uint8List appendMeowRuleModule({
  required Uint8List profile,
  required String filename,
  required Uint8List module,
}) {
  final content = _moduleText(module, filename);
  final name = filename.substring(0, filename.length - '.sgmodule'.length);
  if (name.trim().isEmpty ||
      name.codeUnits.any((code) => code < 32 || code == 127)) {
    throw const FormatException(
      'The module filename must provide a valid name',
    );
  }

  final source = utf8.decode(profile);
  final (document, key) = _moduleDocument(source);
  final existing = document.nodes[key];
  final entry = <String, String>{
    'name': name,
    'type': 'inline',
    'content': content,
  };
  final entryText = jsonEncode(entry);
  final lastRootValue = document.nodes.values.last;
  final String updated;
  final List<Object?> prior;
  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  if (existing == null) {
    prior = const [];
    updated = document.style == CollectionStyle.FLOW
        ? source.replaceRange(
            lastRootValue.span.end.offset,
            lastRootValue.span.end.offset,
            ', "$key": [$entryText]',
          )
        : _insertLine(
            source,
            lastRootValue.span.end.offset,
            '$key: [$entryText]',
            newline,
          );
  } else if (existing is YamlList) {
    prior = List.of(existing);
    if (prior.any((row) => row is Map && row['name'] == name)) {
      throw const FormatException(
        r'$.module: a module already uses the selected filename',
      );
    }
    if (existing.style == CollectionStyle.FLOW) {
      final offset = existing.isEmpty
          ? existing.span.end.offset - 1
          : existing.nodes.last.span.end.offset;
      updated = source.replaceRange(
        offset,
        offset,
        existing.isEmpty ? entryText : ', $entryText',
      );
    } else {
      final indent = ' ' * existing.span.start.column;
      updated = _insertLine(
        source,
        existing.nodes.last.span.end.offset,
        '$indent- $entryText',
        newline,
      );
    }
  } else if (existing.value case final String block) {
    final lines = const LineSplitter()
        .convert(block)
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty);
    bool isComment(String line) =>
        line.startsWith('#') || line.startsWith(';') || line.startsWith('//');
    final values = lines.where((line) => !isComment(line)).toList();
    if (values.isEmpty || values.removeAt(0).toLowerCase() != '[module]') {
      throw const FormatException(r'$.module: expected a [Module] URL list');
    }
    prior = values;
    final comments = lines
        .where(isComment)
        .map((line) => '  # ${line.substring(line.startsWith("//") ? 2 : 1)}');
    final items = [
      for (final url in values) '  ${jsonEncode(url)},',
      '  $entryText',
    ];
    final text = ['[', ...comments, ...items, '  ]'].join(newline);
    final needsNewline = existing.span.text.endsWith('\n');
    updated = source.replaceRange(
      existing.span.start.offset,
      existing.span.end.offset,
      '$text${needsNewline ? newline : ''}',
    );
  } else {
    throw const FormatException(r'$.module: expected a list of sources');
  }

  return _verifiedBytes(profile, updated, document, key, [...prior, entry]);
}

String _moduleText(Uint8List bytes, String filename) {
  if (bytes.isEmpty ||
      bytes.length > maxMeowRuleModuleProfileBytes ||
      !filename.toLowerCase().endsWith('.sgmodule')) {
    throw const FormatException('Expected a .sgmodule file up to 4 MiB');
  }
  return utf8.decode(bytes);
}

bool _isProfileModulePath(String path) =>
    path.endsWith('.sgmodule') &&
    !path.contains('\\') &&
    !path.contains(':') &&
    !path.codeUnits.any((code) => code < 32 || (code >= 127 && code <= 159)) &&
    path
        .split('/')
        .every((part) => part.isNotEmpty && part != '.' && part != '..');

String _replaceWord(String original, String word) {
  if (original.startsWith("'")) return "'$word'";
  if (original.startsWith('"')) return '"$word"';
  return word;
}

(YamlMap, String) _moduleDocument(String source) {
  final document = _parseProfile(source);
  if (document is! YamlMap || document.isEmpty) {
    throw const FormatException('Expected a profile mapping');
  }
  if (document.containsKey('module') && document.containsKey('surge-modules')) {
    throw const FormatException(
      r'$.surge-modules: duplicate alias for $.module',
    );
  }
  return (
    document,
    document.containsKey('surge-modules') ? 'surge-modules' : 'module',
  );
}

Uint8List _verifiedBytes(
  Uint8List profile,
  String updated,
  YamlMap document,
  String key,
  List<Object?> expectedModules,
) {
  final saved = _parseProfile(updated);
  if (saved is! YamlMap ||
      saved[key] is! YamlList ||
      !const DeepCollectionEquality().equals(saved[key], expectedModules) ||
      !const DeepCollectionEquality().equals(
        Map.of(saved)..remove(key),
        Map.of(document)..remove(key),
      )) {
    throw const FormatException(
      r'$.module: could not edit the module while preserving the profile',
    );
  }
  final bom =
      profile.length >= 3 &&
      profile[0] == 0xef &&
      profile[1] == 0xbb &&
      profile[2] == 0xbf;
  final bytes = Uint8List.fromList(
    utf8.encode(bom ? '\ufeff$updated' : updated),
  );
  if (bytes.length > maxMeowRuleModuleProfileBytes) {
    throw const FormatException('The resulting profile exceeds 4 MiB');
  }
  return bytes;
}

String _insertLine(String source, int offset, String line, String newline) {
  final lineStart = offset == 0 ? 0 : source.lastIndexOf('\n', offset - 1) + 1;
  if (source.substring(lineStart, offset).trim().isEmpty) {
    return source.replaceRange(lineStart, lineStart, '$line$newline');
  }
  final lineEnd = source.indexOf('\n', offset);
  if (lineEnd == -1) return '$source$newline$line$newline';
  return source.replaceRange(lineEnd + 1, lineEnd + 1, '$line$newline');
}

YamlNode _parseProfile(String source) {
  try {
    return loadYamlNode(source);
  } on YamlException catch (error) {
    final line = error.span?.start.line;
    throw FormatException(
      line == null
          ? 'Invalid profile YAML'
          : 'Invalid profile YAML at line ${line + 1}',
    );
  }
}
