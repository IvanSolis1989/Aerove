import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/print.dart';
import 'package:path/path.dart' as p;
import 'native_lite_migration.dart' show nativeLitePrivateDestination;

typedef SqlRuleRuntimeSeed = ({String source, String path, String digest});

class SqlRuleRuntimePlan {
  SqlRuleRuntimePlan({this.reusable = const {}});

  final Map<String, SqlRuleRuntimeSeed> reusable;
  Map<String, SqlRuleRuntimeSeed> bindings = const {};
  List<SqlRuleRuntimeSeed> pending = const [];

  bool get borrowed => reusable.entries.any(
    (entry) => bindings[entry.key]?.path == entry.value.path,
  );
}

Future<T> withSqlRuleRuntimeCaches<T>({
  required Directory home,
  required Iterable<SqlRuleRuntimeSeed> seeds,
  required Future<T> Function(void Function() handoff) use,
}) async {
  final created = <File>[];
  try {
    for (final seed in seeds) {
      await _seedSqlRuleRuntimeCache(
        home: home,
        source: seed.source,
        target: seed.path,
        digest: seed.digest,
        onCreated: created.add,
      );
    }
    return await use(created.clear);
  } finally {
    for (final file in created) {
      try {
        await nativeLitePrivateDestination(file, home);
        if (await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.file) {
          await file.delete();
        }
      } catch (error, stack) {
        commonPrint.log('Unpublished SQL rule cache cleanup: $error, $stack');
      }
    }
  }
}

Future<void> _seedSqlRuleRuntimeCache({
  required Directory home,
  required String source,
  required String target,
  required String digest,
  required void Function(File file) onCreated,
}) async {
  final relativeSource = p
      .relative(source, from: home.path)
      .replaceAll('\\', '/');
  final relativeTarget = p
      .relative(target, from: home.path)
      .replaceAll('\\', '/');
  if (!RegExp(r'^providers/rules/[0-9a-f]{32}$').hasMatch(relativeSource) ||
      !RegExp(
        r'^profiles/providers/[0-9]+/rules/[0-9a-f]{32}$',
      ).hasMatch(relativeTarget) ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
    throw StateError('Invalid SQL rule/cache ownership witness');
  }
  final input = File(source);
  final output = File(target);
  await nativeLitePrivateDestination(input, home);
  await nativeLitePrivateDestination(output, home);
  if (await input.length() > 64 * 1024 * 1024 ||
      (await sha256.bind(input.openRead()).first).toString() != digest) {
    throw StateError('SQL rule source changed before cold cache capture');
  }
  await output.parent.create(recursive: true);
  await output.create(exclusive: true);
  onCreated(output);
  await input.copy(target);
  final handle = await output.open(mode: FileMode.append);
  try {
    await handle.flush();
  } finally {
    await handle.close();
  }
  await nativeLitePrivateDestination(output, home);
  if ((await sha256.bind(output.openRead()).first).toString() != digest) {
    throw StateError(
      'Core-owned rule cache capture differs from its SQL source',
    );
  }
}
