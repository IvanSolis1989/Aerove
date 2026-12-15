import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';

Future<void> clearAppData() async {
  await preferences.clearPreferences();
  try {
    await database.close();
  } catch (error) {
    // Drift rethrows a failed open from close; that file still has to go.
    commonPrint.log(
      'close database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  await File(await appPath.databasePath).safeDelete(recursive: true);
  await Directory(await appPath.profilesPath).safeDelete(recursive: true);
  // Usage history is a separate local file. An open reader on Windows may hold
  // it, so a failed delete must not turn a successful data clear into an error.
  final usagePath = await appPath.usageDatabasePath;
  for (final path in [usagePath, '$usagePath-wal', '$usagePath-shm']) {
    try {
      await File(path).safeDelete();
    } catch (error) {
      commonPrint.log(
        'delete usage database failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }
}
