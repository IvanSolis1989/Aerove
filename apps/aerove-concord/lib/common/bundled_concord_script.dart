import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/file.dart';
import 'package:aerove_concord/common/path.dart';
import 'package:aerove_concord/common/print.dart';
import 'package:aerove_concord/common/snowflake.dart';
import 'package:aerove_concord/database/database.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' show join;

const _asset = 'assets/data/smart-config-kit-concord';
const _label = 'Smart-Config-Kit · Concord Smart';
const _updateUrl =
    'https://raw.githubusercontent.com/IvanSolis1989/Smart-Config-Kit/'
    'refs/heads/main/Concord%E5%86%85%E6%A0%B8%E7%B3%BB/FlClash/FlClash%28concord%29.js';
final _officialUrls = {
  for (final url in [
    _updateUrl,
    _updateUrl.replaceFirst('/refs/heads/main/', '/main/'),
  ]) ...{url, url.replaceAll('%28', '(').replaceAll('%29', ')')},
};

typedef _Installation = ({int? scriptId, bool complete});

class BundledConcordInstallation {
  const BundledConcordInstallation([this.scriptId]) : _unknown = false;
  const BundledConcordInstallation._unknown()
    : scriptId = null,
      _unknown = true;

  final int? scriptId;
  final bool _unknown;

  bool requiresManualUpdate(Script script) =>
      (_unknown || script.id == scriptId) && _officialUrls.contains(script.url);
}

Future<File> _journalFile() async =>
    File(join(await appPath.homeDirPath, 'smart-config-kit-concord.json'));

Future<void> clearBundledConcordInstallation() async =>
    (await _journalFile()).safeDelete();

Future<_Installation?> _readInstallation(File file) async {
  final type = await FileSystemEntity.type(file.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  if (type != FileSystemEntityType.file) {
    throw const FormatException('Bundled script installation is not a file');
  }
  return switch (jsonDecode(await file.readAsString())) {
    {'scriptId': final int id, 'complete': final bool complete} => (
      scriptId: id,
      complete: complete,
    ),
    {'scriptId': null, 'complete': true} => (scriptId: null, complete: true),
    _ => throw const FormatException('Invalid bundled script installation'),
  };
}

Future<void> _writeInstallation(File file, _Installation installation) =>
    file.writeAsStringAtomically(
      jsonEncode({
        'scriptId': installation.scriptId,
        'complete': installation.complete,
      }),
    );

Future<BundledConcordInstallation> installBundledConcordScript(
  Database database,
) async {
  final journal = await _journalFile();
  final _Installation? installation;
  try {
    installation = await _readInstallation(journal);
  } on Exception catch (error) {
    if (error is! FormatException && error is! FileSystemException) rethrow;
    commonPrint.log(
      'Bundled Smart-Config-Kit installation record: $error',
      logLevel: LogLevel.warning,
    );
    return const BundledConcordInstallation._unknown();
  }
  if (installation?.complete == true) {
    return BundledConcordInstallation(installation?.scriptId);
  }

  final source = jsonDecode(
    await rootBundle.loadString('$_asset.source.json'),
  ) as Map<String, Object?>;
  if (source['updateUrl'] != _updateUrl) {
    throw StateError('Bundled Smart-Config-Kit update URL does not match');
  }
  final installedId = await database.transaction(() async {
    final scripts = await database.scriptsDao.query().get();
    final pendingId = installation?.scriptId;
    if (pendingId != null && scripts.get(pendingId) != null) return pendingId;

    final data = await rootBundle.load('$_asset.js');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final digest = sha256.convert(bytes).toString();
    if (bytes.length != source['bytes'] || digest != source['sha256']) {
      throw StateError(
        'Bundled Smart-Config-Kit script integrity check failed',
      );
    }
    for (final script in scripts.where(
      (item) => _officialUrls.contains(item.url),
    )) {
      final file = File(await script.path);
      if (await file.exists() &&
          await file.length() == bytes.length &&
          sha256.convert(await file.readAsBytes()).toString() == digest) {
        return null;
      }
    }

    final id = pendingId ?? snowflake.id;
    // Record the ID before publishing either half of the library entry.
    await _writeInstallation(journal, (scriptId: id, complete: false));
    final script = Script(
      id: id,
      label: scripts.uniqueLabel(_label, fallback: _label),
      url: _updateUrl,
      lastUpdateTime: DateTime.now(),
    );
    await File(await script.path).writeAsBytesAtomically(bytes);
    await database.into(database.scripts).insert(script.toCompanion());
    return id;
  });
  await _writeInstallation(journal, (scriptId: installedId, complete: true));
  return BundledConcordInstallation(installedId);
}
