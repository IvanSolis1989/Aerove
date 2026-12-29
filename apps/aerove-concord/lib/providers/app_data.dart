import 'dart:io';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/database/bundled_concord_script.dart';
import 'package:aerove_concord/database/database.dart';
import 'package:aerove_concord/database/usage.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/plugins/service.dart';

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
  try {
    await usageDatabase.close();
  } catch (error) {
    commonPrint.log(
      'close usage database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  for (final path in [
    await appPath.databasePath,
    await appPath.usageDatabasePath,
  ]) {
    await File(path).safeDelete(recursive: true);
    await File('$path-wal').safeDelete(recursive: true);
    await File('$path-shm').safeDelete(recursive: true);
  }
  await Directory(await appPath.profilesPath).safeDelete(recursive: true);
  await clearBundledConcordInstallation();
  await service?.clearUsage();
}
