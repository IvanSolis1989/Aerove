import 'dart:convert';

import 'package:aerove_concord/common/common.dart' show packageName;
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/plugins/service.dart';
import 'package:aerove_concord/providers/actions/setup_run.dart';
import 'package:aerove_concord/providers/actions/setup_service.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ObservationFeed {
  static const _channel = MethodChannel('$packageName/service/observation');
  static const _codec = StandardMethodCodec();

  _ObservationFeed(this.tester, {bool background = false}) {
    Service.resetInstance();
    service = Service();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'listen') {
        listener = call.arguments as int;
        listenCount++;
      }
      return null;
    });
    container.read(appVisibleProvider.notifier).shown = !background;
    final provider = Provider<AndroidRun>((ref) {
      ledger = RunLedger(() => ref);
      return AndroidRun(
        ledger,
        ref,
        service,
        resetTraffic: () {},
        dropPendingApply: () {},
      );
    });
    run = container.read(provider)..observe();
    addTearDown(dispose);
  }

  final WidgetTester tester;
  final container = ProviderContainer();
  late final Service service;
  late final AndroidRun run;
  late final RunLedger ledger;
  var listenCount = 0;
  var listener = 0;
  var _seq = 0;
  var _disposed = false;

  TestDefaultBinaryMessenger get messenger =>
      tester.binding.defaultBinaryMessenger;
  ServiceView get view => container.read(androidServiceViewProvider);

  Future<void> fail({bool error = false}) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      error ? _codec.encodeErrorEnvelope(code: 'unavailable') : null,
      null,
    );
    await tester.pump();
  }

  Future<void> snapshot({int? from, int? seq, int? seen}) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      _codec.encodeSuccessEnvelope({
        'listener': from ?? listener,
        'seen': seen ?? service.minimumSeen,
        'snapshot': json.encode({
          'seq': seq ?? ++_seq,
          'intent': 0,
          'wanted': false,
          'paused': false,
          'settled': true,
        }),
      }),
      null,
    );
    await tester.pump();
  }

  Future<void> reportStop() async {
    await messenger.handlePlatformMessage(
      service.methodChannel.name,
      _codec.encodeMethodCall(const MethodCall('stopped', {'revision': 0})),
      null,
    );
    await tester.pump(Duration.zero);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    container.dispose();
    messenger.setMockMethodCallHandler(_channel, null);
    messenger.setMockMethodCallHandler(service.methodChannel, null);
    Service.resetInstance();
  }
}

void main() {
  const quarter = Duration(milliseconds: 250);

  Future<void> failForAMinute(
    WidgetTester tester,
    _ObservationFeed feed,
  ) async {
    await feed.fail();
    var lastListener = feed.listener;
    for (var tick = 0; tick < 4 * 60; tick++) {
      await tester.pump(quarter);
      if (feed.listener == lastListener) continue;
      lastListener = feed.listener;
      await feed.fail(error: feed.listenCount.isEven);
    }
  }

  testWidgets('confirmed idle observations stop retrying in the background', (
    tester,
  ) async {
    final feed = _ObservationFeed(tester, background: true);
    await feed.snapshot();
    expect(feed.view.known, isTrue);
    await failForAMinute(tester, feed);
    expect(feed.listenCount, 7); // Initial listen plus six reconnects.
    expect(feed.view.known, isFalse);

    feed.container.read(appVisibleProvider.notifier).shown = true;
    await tester.pump(Duration.zero);
    expect(feed.listenCount, 8);
    await feed.snapshot();
    expect(feed.view.known, isTrue);

    await feed.fail(error: true);
    await tester.pump(const Duration(milliseconds: 249));
    expect(feed.listenCount, 8);
    await tester.pump(const Duration(milliseconds: 1));
    expect(feed.listenCount, 9);

    await feed.fail();
    feed.dispose();
    await tester.pump(const Duration(minutes: 1));
    expect(feed.listenCount, 9);
  });

  testWidgets('an unconfirmed run retries slowly and reacts to a native stop', (
    tester,
  ) async {
    final feed = _ObservationFeed(tester, background: true);
    await failForAMinute(tester, feed);
    expect(feed.listenCount, 8); // Initial listen plus seven reconnects.
    expect(feed.view.known, isFalse);

    await feed.reportStop();
    expect(feed.listenCount, 9);
    expect(feed.view.known, isFalse);
    await feed.snapshot();
    expect(feed.view.known, isTrue);
    expect(feed.view.last?.wanted, isFalse);
  });

  testWidgets(
    'fresh recovery signals coalesce and never replace a live observer',
    (tester) async {
      final feed = _ObservationFeed(tester, background: true);
      await feed.snapshot();
      await feed.fail();
      await tester.pump(quarter);
      final oldListener = feed.listener;
      await feed.fail();
      final visibility = feed.container.read(appVisibleProvider.notifier);
      final core = feed.container.read(coreStatusProvider.notifier);
      visibility.shown = true;
      core.value = CoreStatus.connected;
      feed.run.observe();
      await tester.pump(Duration.zero);
      expect(feed.listenCount, 3);

      await feed.snapshot(from: oldListener);
      expect(feed.view.known, isFalse);
      await feed.snapshot(seq: feed.view.last!.seq);
      expect(feed.view.known, isFalse);
      await feed.snapshot();
      expect(feed.view.known, isTrue);

      visibility.shown = false;
      visibility.shown = true;
      core.value = CoreStatus.disconnected;
      core.value = CoreStatus.connected;
      await tester.pump(const Duration(seconds: 10));
      expect(feed.listenCount, 3);
    },
  );

  testWidgets('a latest stop command bypasses pending observation backoff', (
    tester,
  ) async {
    final feed = _ObservationFeed(tester, background: true);
    await feed.snapshot();
    await feed.fail();
    await tester.pump(quarter);
    await feed.fail();

    final calls = <String>[];
    feed.messenger.setMockMethodCallHandler(feed.service.methodChannel, (
      call,
    ) async {
      calls.add(call.method);
      throw PlatformException(code: 'DETACHED');
    });
    final (_, failedStop) = feed.service.stop();
    await expectLater(failedStop, throwsA(isA<PlatformException>()));
    await tester.pump(Duration.zero);
    expect(feed.listenCount, 3);

    await feed.fail();
    feed.messenger.setMockMethodCallHandler(feed.service.methodChannel, (
      call,
    ) async {
      calls.add(call.method);
      return 0;
    });
    final stop = RunRequest(phase: DispatchPhase.stop);
    feed.ledger.latest = stop;
    // AndroidRun only sends the stop it owns. The command itself never waits
    // for the replacement observer.
    await feed.run.send(stop);
    expect(calls, ['stop', 'stop']);
    await tester.pump(Duration.zero);
    expect(feed.listenCount, 4);
    await feed.snapshot();
    expect(feed.view.known, isTrue);
    expect(feed.view.last?.wanted, isFalse);
  });
}
