import 'dart:convert';
import 'dart:io';

import 'package:aerove_concord/common/file.dart';
import 'package:aerove_concord/common/path.dart';
import 'package:aerove_concord/common/print.dart';
import 'package:aerove_concord/common/recipe.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:native/native.dart' as native;

import 'dto.dart';
import 'errors.dart';

class ProfileHost {
  const ProfileHost({this.home});

  final String? home;

  Future<String> _home() async => home ?? await appPath.homeDirPath;

  Future<ProfilePreview> compose(
    Recipe recipe, {
    bool document = false,
    String? output,
  }) async {
    final json =
        jsonDecode(
              await native.composeProfile(
                home: await _home(),
                recipe: jsonEncode(recipe.toJson()),
                document: document,
                output: output,
              ),
            )
            as JsonMap;
    if (json['rejected'] case final String message) {
      throw CoreMethodException(
        code: json['reason'] as String,
        message: message,
        details: const {'kind': 'rejected'},
      );
    }
    for (final entry in json['logs'] as List) {
      if (entry case [final String level, final String message]) {
        commonPrint.log(
          message,
          logLevel: switch (level) {
            'Error' => LogLevel.error,
            'Warn' => LogLevel.warning,
            _ => LogLevel.info,
          },
        );
      }
    }
    return ProfilePreview.fromJson(json);
  }

  Future<TextOutput> decrypt(String path, String key, String? output) async {
    final text = await native.decryptProfile(
      home: await _home(),
      path: path,
      key: key,
    );
    if (output == null) return TextOutput(text: text);
    final bytes = utf8.encode(text);
    await File(output).writeAsBytesAtomically(bytes);
    return TextOutput(file: output, size: bytes.length);
  }

  Future<List<JsonMap>> convert(String path) async {
    final raw =
        jsonDecode(
              await native.convertProfileSubscription(
                home: await _home(),
                path: path,
              ),
            )
            as List;
    return raw.cast<JsonMap>();
  }

  Future<void> clearProviders(int id) async =>
      native.clearProfileProviders(home: await _home(), profileId: id);
}
