import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

UsageSample _sample({
  DateTime? slot,
  String app = 'com.example.app',
  String domain = 'example.com',
  String host = 'example.com',
  String node = 'HK-01',
  bool direct = false,
  int up = 10,
  int down = 20,
}) {
  return UsageSample(
    slot: slot ?? DateTime(2026, 12, 15, 10, 15),
    app: app,
    domain: domain,
    host: host,
    node: node,
    direct: direct,
    up: up,
    down: down,
  );
}

void main() {
  late UsageDatabase database;

  setUp(() {
    database = UsageDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  test('batch ingest is idempotent and older batches are skipped', () async {
    await database.ingest(1, [_sample(up: 10, down: 20)]);
    await database.ingest(1, [_sample(up: 10, down: 20)]);
    expect((await database.days(20261215, 20261215))[20261215]!.total, 30);

    await database.ingest(0, [_sample(up: 5, down: 5)]);
    expect((await database.days(20261215, 20261215))[20261215]!.total, 30);
    expect(await database.nextBatch(), 2);

    await database.ingest(2, [_sample(up: 5, down: 5)]);
    expect((await database.days(20261215, 20261215))[20261215]!.total, 40);
  });

  test(
    'out-of-order batch lists commit oldest first and mark the newest',
    () async {
      await database.ingestAll([
        (
          id: 3,
          samples: [_sample(slot: DateTime(2026, 12, 16, 10), up: 3, down: 0)],
        ),
        (
          id: 2,
          samples: [_sample(slot: DateTime(2026, 12, 15, 10), up: 2, down: 0)],
        ),
      ]);
      expect((await database.days(20261215, 20261216))[20261215]!.up, 2);
      expect((await database.days(20261215, 20261216))[20261216]!.up, 3);
      expect(await database.nextBatch(), 4);
    },
  );

  test('a large batch is sliced and still sums every sample', () async {
    await database.ingest(1, [
      for (var index = 0; index < usageIngestSlice * 2 + 10; index++)
        _sample(up: 1, down: 0),
    ]);
    final sum = (await database.days(20261215, 20261215))[20261215]!;
    expect(sum.total, usageIngestSlice * 2 + 10);
  });

  test('hours keep proxy and direct counters in the right slot', () async {
    await database.ingest(1, [
      _sample(slot: DateTime(2026, 12, 15, 10, 15), up: 10, down: 20),
      _sample(
        slot: DateTime(2026, 12, 15, 10, 45),
        direct: true,
        node: 'DIRECT',
        up: 5,
        down: 7,
      ),
      _sample(slot: DateTime(2026, 12, 15, 11, 0), up: 1, down: 1),
    ]);
    final hours = await database.hours(20261215);
    expect(hours[10]!.proxyUp, 10);
    expect(hours[10]!.proxyDown, 20);
    expect(hours[10]!.directUp, 5);
    expect(hours[10]!.directDown, 7);
    expect(hours[11]!.total, 2);
    expect(hours[9], isNull);
  });

  test('days aggregate across the selected calendar range', () async {
    await database.ingest(1, [
      _sample(slot: DateTime(2026, 12, 14, 23, 59), up: 1, down: 1),
      _sample(slot: DateTime(2026, 12, 15, 0, 0), up: 2, down: 2),
      _sample(slot: DateTime(2026, 12, 16, 0, 0), up: 4, down: 4),
    ]);
    final days = await database.days(20261215, 20261215);
    expect(days.keys, [20261215]);
    expect(days[20261215]!.total, 4);
    final allDays = await database.days(20261214, 20261216);
    expect(allDays[20261214], const UsageSum(proxyUp: 1, proxyDown: 1));
    expect(allDays[20261215], const UsageSum(proxyUp: 2, proxyDown: 2));
    expect(allDays[20261216], const UsageSum(proxyUp: 4, proxyDown: 4));
  });

  test('ranking groups each dimension and puts unknown last', () async {
    await database.ingest(1, [
      _sample(
        app: 'com.example.app',
        domain: 'example.com',
        host: 'example.com',
        node: 'HK-01',
        up: 10,
        down: 10,
      ),
      _sample(
        app: 'com.example.app',
        domain: 'cdn.example.com',
        host: 'cdn.example.com',
        node: 'HK-01',
        up: 30,
        down: 30,
      ),
      _sample(
        app: 'com.example.other',
        domain: '',
        host: '',
        node: '',
        up: 5,
        down: 5,
      ),
    ]);
    final apps = await database.ranking(UsageDimension.app, 20261215, 20261215);
    expect(apps.map((row) => row.name), [
      'com.example.app',
      'com.example.other',
    ]);
    expect(apps.first.up, 40);

    final domains = await database.ranking(
      UsageDimension.domain,
      20261215,
      20261215,
    );
    expect(domains.map((row) => row.name), [
      'cdn.example.com',
      'example.com',
      '',
    ]);

    final nodes = await database.ranking(
      UsageDimension.node,
      20261215,
      20261215,
    );
    expect(nodes.map((row) => row.name), ['HK-01', '']);

    expect(
      await database.nameCount(UsageDimension.domain, 20261215, 20261215),
      3,
    );
    expect(
      await database.ranking(
        UsageDimension.host,
        20261215,
        20261215,
        within: (dimension: UsageDimension.app, name: 'com.example.app'),
      ),
      [
        (name: 'cdn.example.com', up: 30, down: 30),
        (name: 'example.com', up: 10, down: 10),
      ],
    );
  });

  test('detail days are limited to one item and its day', () async {
    await database.ingest(1, [
      _sample(
        slot: DateTime(2026, 12, 14, 10),
        domain: 'example.com',
        up: 1,
        down: 1,
      ),
      _sample(
        slot: DateTime(2026, 12, 15, 10),
        domain: 'example.com',
        up: 2,
        down: 2,
      ),
      _sample(
        slot: DateTime(2026, 12, 15, 11),
        domain: 'other.example',
        up: 4,
        down: 4,
      ),
    ]);
    final days = await database.daysOf(
      (dimension: UsageDimension.domain, name: 'example.com'),
      20261214,
      20261215,
    );
    expect(days[20261214]!.total, 2);
    expect(days[20261215]!.total, 4);
  });

  test('small hosts fold without losing their bytes', () async {
    await database.ingest(1, [
      _sample(host: 'a.test', domain: 'a.test', up: 100, down: 100),
      _sample(host: 'b.test', domain: 'b.test', up: 50, down: 50),
      _sample(host: 'c.test', domain: 'c.test', up: 10, down: 10),
    ]);
    final before = (await database.days(20261215, 20261215))[20261215]!;
    await database.foldSmallHosts(20261215, keep: 2);
    final hosts = await database.ranking(
      UsageDimension.host,
      20261215,
      20261215,
    );
    expect(hosts.map((row) => row.name), ['a.test', 'b.test', '']);
    expect(hosts.last.up, 10);
    final after = (await database.days(20261215, 20261215))[20261215]!;
    expect(after.total, before.total);
    final domains = await database.ranking(
      UsageDimension.domain,
      20261215,
      20261215,
    );
    expect(domains.map((row) => row.name), ['a.test', 'b.test', 'c.test']);
  });

  test('daily rows older than the retention window are pruned', () async {
    await database.ingest(1, [
      _sample(slot: DateTime(2023, 1, 1, 12), up: 5, down: 5),
    ]);
    expect((await database.days(20230101, 20230101))[20230101]!.total, 10);
    await database.ingest(2, [
      _sample(slot: DateTime(2026, 12, 15, 12), up: 7, down: 7),
    ]);
    expect(await database.days(20230101, 20230101), isEmpty);
    expect((await database.days(20261215, 20261215))[20261215]!.total, 14);
  });

  test(
    'a closed usage file reopens with schema 1 and its rows intact',
    () async {
      final directory = await Directory.systemTemp.createTemp('usage-reopen-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/usage.sqlite');
      var db = UsageDatabase(NativeDatabase(file));
      await db.ingest(1, [_sample(up: 3, down: 4)]);
      final version = await db
          .customSelect('PRAGMA user_version')
          .getSingle()
          .then((row) => row.read<int>('user_version'));
      expect(version, 1);
      await db.close();

      db = UsageDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect((await db.days(20261215, 20261215))[20261215]!.total, 7);
      expect(await db.nextBatch(), 2);
    },
  );

  test('clear removes all rows and no backup-shaped state', () async {
    await database.ingest(1, [_sample()]);
    expect(await database.recorded(), isTrue);
    await database.clear();
    expect(await database.recorded(), isFalse);
    expect(await database.nextBatch(), 1);
  });
}
