import 'package:drift/native.dart';
import 'package:fl_clash/common/usage_recorder.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackerInfo _tracker({int upload = 0, int download = 0}) {
  return TrackerInfo(
    id: 'connection-1',
    upload: upload,
    download: download,
    start: DateTime(2026, 12, 15, 10),
    metadata: const Metadata(host: 'example.com', process: 'com.example.app'),
    chains: const ['HK-01'],
    rule: 'MATCH',
    rulePayload: '',
  );
}

class _FlakyUsageDatabase extends UsageDatabase {
  _FlakyUsageDatabase({this.failIngest = false})
    : super(NativeDatabase.memory());

  bool failIngest;

  @override
  Future<void> ingest(int batch, List<UsageSample> samples) {
    if (failIngest) {
      throw StateError('disk busy');
    }
    return super.ingest(batch, samples);
  }
}

void main() {
  test(
    'recorder commits one delta and never double counts a snapshot',
    () async {
      final database = UsageDatabase(NativeDatabase.memory());
      final recorder = UsageRecorder(database);
      addTearDown(() async {
        await recorder.close();
        await database.close();
      });

      await recorder.observeConnections([_tracker(upload: 10)]);
      await recorder.observeConnections([_tracker(upload: 20)]);
      await recorder.flush();
      await recorder.observeConnections([_tracker(upload: 20)]);
      await recorder.flush();

      final sum = (await database.days(20261215, 20261215))[20261215]!;
      expect(sum.up, 10);
      expect(sum.down, 0);
      expect(recorder.lastError, isNull);
    },
  );

  test('a failed commit keeps its samples for the next batch', () async {
    final database = _FlakyUsageDatabase(failIngest: true);
    final recorder = UsageRecorder(database);
    addTearDown(() async {
      await recorder.close();
      await database.close();
    });

    await recorder.observeConnections([_tracker(upload: 10, download: 10)]);
    await recorder.observeConnections([_tracker(upload: 20, download: 30)]);
    expect(recorder.lastError, isA<StateError>());
    expect(recorder.hasPending, isTrue);

    database.failIngest = false;
    await recorder.observeConnections([_tracker(upload: 30, download: 50)]);
    await recorder.flush();
    expect(recorder.hasPending, isFalse);
    expect(recorder.lastError, isNull);

    final sum = (await database.days(20261215, 20261215))[20261215]!;
    expect(sum.up, 20);
    expect(sum.down, 40);
  });

  test('pending samples are bounded and the drop count is visible', () async {
    final database = _FlakyUsageDatabase(failIngest: true);
    final recorder = UsageRecorder(database, pendingLimit: 2);
    addTearDown(() async {
      await recorder.close();
      await database.close();
    });

    await recorder.observeConnections([_tracker()]);
    await recorder.observeConnections([_tracker(upload: 1)]);
    // The first commit failed and retained one sample; this adds two more.
    expect(recorder.lastError, isA<StateError>());
    await recorder.observeConnections([_tracker(upload: 2)]);
    await recorder.observeConnections([_tracker(upload: 3)]);
    expect(recorder.droppedSamples, greaterThan(0));
  });
}
