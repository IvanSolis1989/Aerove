import 'dart:async';

import 'package:aerove_concord/core/api/core_client.dart';
import 'package:aerove_concord/core/api/dto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_channel.dart';

void main() {
  late FakeFrameChannel channel;
  late CoreClient client;

  setUp(() {
    channel = FakeFrameChannel();
    client = CoreClient(channel, clientVersion: '1.2.3');
    channel.connect();
  });

  tearDown(() async {
    await client.close();
    await channel.close();
  });

  StreamSubscription<WatchFrame<JsonMap, int>> watch(
    String method,
    List<WatchFrame<JsonMap, int>> frames,
  ) {
    final subscription = client
        .watch<JsonMap, int>(
          method,
          decodeSnapshot: (value) => value as JsonMap,
          decodeEvent: (event) => event['n'] as int,
        )
        .listen(frames.add);
    addTearDown(subscription.cancel);
    return subscription;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> ready() async {
    await settle();
    channel.answerHello(
      extra: {
        'methods': ['core.hello', 'traffic.watch', 'events.watch'],
      },
    );
    await settle();
  }

  void answer(String method, int sub, {int total = 1}) =>
      channel.answer(channel.lastCall(method)['id'], {
        'sub': sub,
        'snapshot': {'total': total},
      });

  void resync(int sub) => channel.event(sub, [], extra: {'resync': true});

  List<Object?> credits() => [
    for (final call in channel.calls(r'$/credit')) call['params'],
  ];

  test(
    'a late answer gets no credits until resumed; other feeds stay live',
    () async {
      final screenFrames = <WatchFrame<JsonMap, int>>[];
      final screen = watch('traffic.watch', screenFrames);
      final stateFrames = <WatchFrame<JsonMap, int>>[];
      final state = watch('events.watch', stateFrames);
      await ready();
      screen.pause();
      answer('traffic.watch', 7);
      answer('events.watch', 8);
      await settle();
      expect(screenFrames, isEmpty);
      expect(credits(), [
        {'sub': 8, 'n': 4},
      ]);

      channel.event(8, [
        {'n': 1},
      ]);
      channel.event(8, [
        {'n': 2},
      ]);
      expect(stateFrames.last.events, [2]);
      expect(credits().last, {'sub': 8, 'n': 2});

      screen.resume();
      await settle();
      expect(screenFrames.single.snapshot, {'total': 1});
      expect(credits(), [
        {'sub': 8, 'n': 4},
        {'sub': 8, 'n': 2},
        {'sub': 7, 'n': 4},
      ]);
      expect(channel.calls('traffic.watch'), hasLength(1));
      await screen.cancel();
      await state.cancel();
    },
  );

  for (final gapBeforePause in [false, true]) {
    test(
      'resync waits while paused (gapBeforePause=$gapBeforePause)',
      () async {
        final frames = <WatchFrame<JsonMap, int>>[];
        final screen = watch('traffic.watch', frames);
        await ready();
        answer('traffic.watch', 7);
        await settle();

        if (gapBeforePause) resync(7);
        screen.pause();
        if (!gapBeforePause) resync(7);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(channel.calls('traffic.watch'), hasLength(1));
        expect(credits(), [
          {'sub': 7, 'n': 4},
        ]);

        screen.resume();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(channel.calls('traffic.watch'), hasLength(2));
        screen.pause();
        answer('traffic.watch', 8, total: 9);
        await settle();
        expect(frames.single.snapshot, {'total': 1});
        expect(credits(), [
          {'sub': 7, 'n': 4},
        ]);

        screen.resume();
        await settle();
        expect(frames.last.resynced, isTrue);
        expect(frames.last.snapshot, {'total': 9});
        expect(credits(), [
          {'sub': 7, 'n': 4},
          {'sub': 8, 'n': 4},
        ]);
        expect(channel.calls('traffic.watch'), hasLength(2));
        await screen.cancel();
      },
    );
  }

  test('cancelling a paused resync does not reopen the stream', () async {
    final frames = <WatchFrame<JsonMap, int>>[];
    final screen = watch('traffic.watch', frames);
    await ready();
    answer('traffic.watch', 7);
    await settle();

    screen.pause();
    resync(7);
    await screen.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(channel.calls('traffic.watch'), hasLength(1));
    expect(credits(), [
      {'sub': 7, 'n': 4},
    ]);
    expect(client.watchCount, 0);
  });
}
