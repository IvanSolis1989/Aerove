// Usage ledger adapted from FlClash v0.9.6-pre.4 commit 58bf395f
// (`lib/database/usage.dart`, GPL-3.0); see docs/development/upstreams.md.
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/models/usage.dart';

part 'generated/usage.g.dart';

const usageHostsPerDay = 1000;

const usageRetentionDays = 730;

const usageIngestSlice = 200;

const _openDayMark = 'openDay';
const _batchMark = 'batch';

const usageAllLimit = 2000;

typedef UsageStored = ({int id, List<UsageSample> samples});

@DataClassName('UsageHourRow')
class UsageHours extends Table {
  IntColumn get day => integer()();
  IntColumn get hour => integer()();
  BoolColumn get direct => boolean()();
  IntColumn get up => integer()();
  IntColumn get down => integer()();

  @override
  Set<Column> get primaryKey => {day, hour, direct};
}

@DataClassName('UsageRecordRow')
class UsageRecords extends Table {
  IntColumn get day => integer()();
  TextColumn get app => text()();
  TextColumn get domain => text()();
  TextColumn get host => text()();
  TextColumn get node => text()();
  BoolColumn get direct => boolean()();
  IntColumn get up => integer()();
  IntColumn get down => integer()();

  @override
  Set<Column> get primaryKey => {day, app, domain, host, node, direct};
}

@DataClassName('UsageMarkRow')
class UsageMarks extends Table {
  TextColumn get name => text()();
  IntColumn get value => integer()();

  @override
  Set<Column> get primaryKey => {name};
}

/// A file of its own, so a backup of the app's profile database carries no
/// browsing history and neither a migration nor damage here reaches user data.
@DriftDatabase(tables: [UsageHours, UsageRecords, UsageMarks])
class UsageDatabase extends _$UsageDatabase {
  UsageDatabase([QueryExecutor? executor])
    : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      return NativeDatabase.createInBackground(
        File(await appPath.usageDatabasePath),
        setup: (raw) {
          raw.execute('PRAGMA journal_mode = WAL');
          raw.execute('PRAGMA busy_timeout = 5000');
        },
      );
    });
  }

  /// Adds a batch once: one that was stored but never acknowledged comes again
  /// under the same [batch].
  Future<void> ingest(int batch, List<UsageSample> samples) =>
      ingestAll([(id: batch, samples: samples)]);

  /// Adds [batches], oldest first, in one transaction. Those stored but not
  /// dropped come again with the newest of them still among them, so everything
  /// up to the one marked as stored last is skipped.
  Future<void> ingestAll(List<UsageStored> batches) {
    return transaction(() async {
      final stored = await _mark(_batchMark);
      final added =
          batches
              .where((batch) => stored == null || batch.id > stored)
              .where((batch) => batch.samples.isNotEmpty)
              .toList()
            ..sort((a, b) => a.id.compareTo(b.id));
      if (added.isEmpty) {
        return;
      }
      int? earliest;
      var latest = 0;
      for (final batch in added) {
        final samples = batch.samples;
        for (var from = 0; from < samples.length; from += usageIngestSlice) {
          final slice = samples.skip(from).take(usageIngestSlice);
          await this.batch((writes) {
            for (final sample in slice) {
              final day = _add(writes, sample);
              earliest = min(earliest ?? day, day);
              latest = max(latest, day);
            }
          });
        }
      }
      await _setMark(_batchMark, added.last.id);
      await _closeDaysBefore(latest, earliest: earliest!);
    });
  }

  int _add(Batch writes, UsageSample sample) {
    final time = sample.slot.toLocal();
    final day = usageDay(time);
    final up = Constant(sample.up);
    final down = Constant(sample.down);
    writes.insert(
      usageHours,
      UsageHoursCompanion.insert(
        day: day,
        hour: time.hour,
        direct: sample.direct,
        up: sample.up,
        down: sample.down,
      ),
      onConflict: DoUpdate<$UsageHoursTable, UsageHourRow>(
        (old) =>
            UsageHoursCompanion.custom(up: old.up + up, down: old.down + down),
      ),
    );
    writes.insert(
      usageRecords,
      UsageRecordsCompanion.insert(
        day: day,
        app: sample.app,
        domain: sample.domain,
        host: sample.host,
        node: sample.node,
        direct: sample.direct,
        up: sample.up,
        down: sample.down,
      ),
      onConflict: DoUpdate<$UsageRecordsTable, UsageRecordRow>(
        (old) => UsageRecordsCompanion.custom(
          up: old.up + up,
          down: old.down + down,
        ),
      ),
    );
    return day;
  }

  /// The next batch identity, persisted so a restarted recorder never reuses a
  /// mark that would make its first new batch look stored.
  Future<int> nextBatch() async => (await _mark(_batchMark) ?? 0) + 1;

  Future<bool> recorded() async =>
      await (select(usageHours)..limit(1)).getSingleOrNull() != null;

  Future<Map<int, UsageSum>> hours(int day) {
    return _hourSums(usageHours.hour, usageHours.day.equals(day));
  }

  Future<Map<int, UsageSum>> days(int from, int to) {
    return _hourSums(usageHours.day, usageHours.day.isBetweenValues(from, to));
  }

  Future<Map<int, UsageSum>> _hourSums(
    GeneratedColumn<int> key,
    Expression<bool> where,
  ) {
    return _sums(
      usageHours,
      key: key,
      direct: usageHours.direct,
      up: usageHours.up,
      down: usageHours.down,
      where: where,
    );
  }

  Future<int> nameCount(UsageDimension dimension, int from, int to) async {
    final count = _nameOf(dimension).count(distinct: true);
    final query = selectOnly(usageRecords)
      ..addColumns([count])
      ..where(usageRecords.day.isBetweenValues(from, to));
    return (await query.getSingle()).read(count)!;
  }

  static final _likeWildcard = RegExp(r'[\\%_]');

  GeneratedColumn<String> _nameOf(UsageDimension dimension) {
    return switch (dimension) {
      UsageDimension.app => usageRecords.app,
      UsageDimension.domain => usageRecords.domain,
      UsageDimension.host => usageRecords.host,
      UsageDimension.node => usageRecords.node,
    };
  }

  /// Largest first; the unknown name, if any, comes last. A name kept holds
  /// every one of [terms], ASCII case aside.
  Future<List<UsageRank>> ranking(
    UsageDimension dimension,
    int from,
    int to, {
    UsageItem? within,
    List<String> terms = const [],
    int? limit,
  }) async {
    final name = _nameOf(dimension);
    final up = usageRecords.up.sum();
    final down = usageRecords.down.sum();
    final query = selectOnly(usageRecords)
      ..addColumns([name, up, down])
      ..where(usageRecords.day.isBetweenValues(from, to))
      ..groupBy([name])
      ..orderBy([
        OrderingTerm.asc(name.equals('')),
        OrderingTerm.desc(usageRecords.up.sum() + usageRecords.down.sum()),
        OrderingTerm.asc(name),
      ]);
    if (within != null) {
      query.where(_nameOf(within.dimension).equals(within.name));
    }
    for (final term in terms) {
      final literal = term.replaceAllMapped(
        _likeWildcard,
        (match) => '\\${match[0]}',
      );
      query.where(name.like('%$literal%', escapeChar: r'\'));
    }
    if (limit != null) {
      query.limit(limit);
    }
    final rows = await query.get();
    return [
      for (final row in rows)
        (name: row.read(name)!, up: row.read(up)!, down: row.read(down)!),
    ];
  }

  Future<Map<int, UsageSum>> daysOf(UsageItem item, int from, int to) {
    return _sums(
      usageRecords,
      key: usageRecords.day,
      direct: usageRecords.direct,
      up: usageRecords.up,
      down: usageRecords.down,
      where:
          usageRecords.day.isBetweenValues(from, to) &
          _nameOf(item.dimension).equals(item.name),
    );
  }

  Future<Map<int, UsageSum>> _sums(
    TableInfo<Table, Object?> table, {
    required GeneratedColumn<int> key,
    required GeneratedColumn<bool> direct,
    required GeneratedColumn<int> up,
    required GeneratedColumn<int> down,
    required Expression<bool> where,
  }) async {
    final upSum = up.sum();
    final downSum = down.sum();
    final query = selectOnly(table)
      ..addColumns([key, direct, upSum, downSum])
      ..where(where)
      ..groupBy([key, direct]);
    final sums = <int, UsageSum>{};
    for (final row in await query.get()) {
      final sum = row.read(direct)!
          ? UsageSum(directUp: row.read(upSum)!, directDown: row.read(downSum)!)
          : UsageSum(proxyUp: row.read(upSum)!, proxyDown: row.read(downSum)!);
      sums.update(row.read(key)!, (old) => old + sum, ifAbsent: () => sum);
    }
    return sums;
  }

  Future<int?> _mark(String name) async {
    final query = select(usageMarks)..where((t) => t.name.equals(name));
    return (await query.getSingleOrNull())?.value;
  }

  Future<void> _setMark(String name, int value) {
    return into(
      usageMarks,
    ).insertOnConflictUpdate(UsageMarkRow(name: name, value: value));
  }

  Future<void> _closeDaysBefore(int latest, {required int earliest}) async {
    final open = await _mark(_openDayMark) ?? earliest;
    if (latest < open) {
      return;
    }
    if (latest > open) {
      final query = selectOnly(usageRecords, distinct: true)
        ..addColumns([usageRecords.day])
        ..where(
          usageRecords.day.isBiggerOrEqualValue(open) &
              usageRecords.day.isSmallerThanValue(latest),
        );
      for (final row in await query.get()) {
        await foldSmallHosts(row.read(usageRecords.day)!);
      }
      final cutoff = _dayOffsetDays(_dateOfDay(latest), usageRetentionDays);
      await (delete(
        usageHours,
      )..where((t) => t.day.isSmallerThanValue(cutoff))).go();
      await (delete(
        usageRecords,
      )..where((t) => t.day.isSmallerThanValue(cutoff))).go();
    }
    await _setMark(_openDayMark, latest);
  }

  static DateTime _dateOfDay(int day) =>
      DateTime(day ~/ 10000, day % 10000 ~/ 100, day % 100);

  static int _dayOffsetDays(DateTime date, int days) =>
      usageDay(DateTime(date.year, date.month, date.day - days));

  /// Drops the names of all but the [keep] largest hosts of [day]; their bytes
  /// stay with their domain, app and node.
  Future<void> foldSmallHosts(int day, {int keep = usageHostsPerDay}) async {
    const small =
        'SELECT host FROM usage_records WHERE day = ?1 AND host <> \'\' '
        'GROUP BY host ORDER BY SUM(up + down) DESC, host LIMIT -1 OFFSET ?2';
    final variables = [Variable(day), Variable(keep)];
    await customInsert(
      'INSERT INTO usage_records '
      '(day, app, domain, host, node, direct, up, down) '
      'SELECT day, app, domain, \'\', node, direct, SUM(up), SUM(down) '
      'FROM usage_records WHERE day = ?1 AND host IN ($small) '
      'GROUP BY day, app, domain, node, direct '
      'ON CONFLICT (day, app, domain, host, node, direct) '
      'DO UPDATE SET up = up + excluded.up, down = down + excluded.down',
      variables: variables,
      updates: {usageRecords},
    );
    await customUpdate(
      'DELETE FROM usage_records WHERE day = ?1 AND host IN ($small)',
      variables: variables,
      updates: {usageRecords},
      updateKind: UpdateKind.delete,
    );
  }

  /// Removes every locally recorded usage row. The file stays so an open reader
  /// never sees a deleted database.
  Future<void> clear() {
    return transaction(() async {
      await delete(usageHours).go();
      await delete(usageRecords).go();
      await delete(usageMarks).go();
    });
  }
}
