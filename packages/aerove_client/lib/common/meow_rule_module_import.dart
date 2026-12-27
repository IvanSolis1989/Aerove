import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:yaml/yaml.dart';

const maxMeowRuleModuleProfileBytes = 4 * 1024 * 1024;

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
  if (module.isEmpty ||
      module.length > maxMeowRuleModuleProfileBytes ||
      !filename.toLowerCase().endsWith('.sgmodule')) {
    throw const FormatException('Expected a .sgmodule file up to 4 MiB');
  }
  final name = filename.substring(0, filename.length - '.sgmodule'.length);
  if (name.trim().isEmpty ||
      name.codeUnits.any((code) => code < 32 || code == 127)) {
    throw const FormatException(
      'The module filename must provide a valid name',
    );
  }

  final bom =
      profile.length >= 3 &&
      profile[0] == 0xef &&
      profile[1] == 0xbb &&
      profile[2] == 0xbf;
  final source = utf8.decode(profile);
  final document = _parseProfile(source);
  if (document is! YamlMap || document.isEmpty) {
    throw const FormatException('Expected a profile mapping');
  }
  if (document.containsKey('module') && document.containsKey('surge-modules')) {
    throw const FormatException(
      r'$.surge-modules: duplicate alias for $.module',
    );
  }
  final key = document.containsKey('surge-modules')
      ? 'surge-modules'
      : 'module';
  final existing = document.nodes[key];
  final entry = <String, String>{
    'name': name,
    'type': 'inline',
    'content': utf8.decode(module),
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

  final saved = _parseProfile(updated);
  if (saved is! YamlMap ||
      saved[key] is! YamlList ||
      !const DeepCollectionEquality().equals(saved[key], [...prior, entry]) ||
      !const DeepCollectionEquality().equals(
        Map.of(saved)..remove(key),
        Map.of(document)..remove(key),
      )) {
    throw const FormatException(
      r'$.module: could not append a module while preserving the profile',
    );
  }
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
