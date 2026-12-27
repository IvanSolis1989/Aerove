import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/exit_snapshot.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/common/ip_quality.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/last_exit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

const _ip = '203.0.113.9';
const _cooldown = Duration(milliseconds: 200);
const _maxAge = Duration(milliseconds: 200);

class _Adapter implements HttpClientAdapter {
  _Adapter({required this.succeed});

  final bool succeed;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    if (succeed && options.uri.host == 'iplocate.io') {
      return ResponseBody.fromString(
        jsonEncode({
          'asn': {'asn': 'AS64500', 'type': 'isp'},
        }),
        200,
      );
    }
    return ResponseBody.fromString('', 503);
  }

  @override
  void close({bool force = false}) {}
}

class _PendingAdapter implements HttpClientAdapter {
  int requests = 0;
  int cancellations = 0;
  final _sent = <int, Completer<void>>{};
  final _cancelled = <int, Completer<void>>{};

  Future<void> whenSent(int count) => _wait(count, requests, _sent);

  Future<void> whenCancelled(int count) =>
      _wait(count, cancellations, _cancelled);

  Future<void> _wait(
    int count,
    int current,
    Map<int, Completer<void>> signals,
  ) {
    if (current >= count) return Future.value();
    return signals
        .putIfAbsent(count, Completer<void>.new)
        .future
        .timeout(const Duration(seconds: 5));
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    _sent.remove(++requests)?.complete();
    await cancelFuture;
    _cancelled.remove(++cancellations)?.complete();
    throw DioException.requestCancelled(
      requestOptions: options,
      reason: 'cancelled',
    );
  }

  @override
  void close({bool force = false}) {}
}

const _saved = IpQuality(
  ip: _ip,
  source: IpQualitySource.proxyCheck,
  type: IpType.hosting,
);

void main() {
  late HttpClientAdapter originalAdapter;
  late db.Database testDatabase;

  setUp(() {
    originalAdapter = request.dio.httpClientAdapter;
    testDatabase = db.Database(NativeDatabase.memory());
    db.database = testDatabase;
  });

  tearDown(() async {
    request.dio.httpClientAdapter = originalAdapter;
    await testDatabase.close();
  });

  Future<void> seed(Duration age) => testDatabase.ipQualities.put(
    db.IpQualitiesCompanion.insert(
      ip: _ip,
      quality: _saved,
      checkedAt: DateTime.now().subtract(age),
    ),
  );

  ProviderContainer build(
    HttpClientAdapter adapter, {
    ExitSnapshot? lastExit,
    Duration? maxAge,
  }) {
    request.dio.httpClientAdapter = adapter;
    final container = ProviderContainer(
      overrides: [
        ipQualityFailureCooldownProvider.overrideWithValue(_cooldown),
        lastExitProvider.overrideWithBuild((_, _) => lastExit),
        if (maxAge != null) ipQualityMaxAgeProvider.overrideWithValue(maxAge),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  final provider = ipQualityProvider(_ip);

  test('hiding cancels the active wave and stops hedged requests', () async {
    final adapter = _PendingAdapter();
    final container = build(adapter);
    final visible = container.read(appVisibleProvider.notifier);
    container.listen(provider, (_, _) {});
    await adapter.whenSent(3);
    expect(adapter.requests, 3);

    visible.value = false;
    await adapter.whenCancelled(3);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(adapter.requests, 3);
    expect(adapter.cancellations, 3);

    visible.value = true;
    await adapter.whenSent(6);
    expect(adapter.requests, 6);
    visible.value = false;
    await adapter.whenCancelled(6);
    expect(adapter.cancellations, 6);
  });

  test(
    'a hidden lookup waits for foreground and retains its success',
    () async {
      final adapter = _Adapter(succeed: true);
      final container = build(adapter);
      container.read(appVisibleProvider.notifier).value = false;
      container.listen(provider, (_, _) {});
      await pumpEventQueue();
      expect(adapter.requests, 0);

      container.read(appVisibleProvider.notifier).value = true;
      final quality = await container.read(provider.future);
      final sent = adapter.requests;
      container.read(appVisibleProvider.notifier).value = false;
      container.read(appVisibleProvider.notifier).value = true;
      await pumpEventQueue();
      expect(container.read(provider).value, quality);
      expect(adapter.requests, sent);
    },
  );

  test('keeps a result after the last listener leaves', () async {
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    final subscription = container.listen(provider, (_, _) {});
    final quality = await container.read(provider.future);
    expect(quality.type, IpType.residential);
    final sent = adapter.requests;

    subscription.close();
    await pumpEventQueue();
    container.listen(provider, (_, _) {});

    expect(container.read(provider).value, quality);
    expect(adapter.requests, sent);
  });

  test('a found quality joins the last exit of its address', () async {
    final container = build(
      _Adapter(succeed: true),
      lastExit: const ExitSnapshot(
        profileId: 1,
        proxied: true,
        ip: IpInfo(ip: _ip, countryCode: 'GB'),
      ),
    );
    container.listen(provider, (_, _) {});

    final quality = await container.read(provider.future);

    expect(container.read(lastExitProvider)?.quality, quality);
  });

  test('keeps a failed lookup through the cooldown', () async {
    final adapter = _Adapter(succeed: false);
    final container = build(adapter);
    final subscription = container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    final sent = adapter.requests;

    await Future<void>.delayed(_cooldown ~/ 2);
    expect(adapter.requests, sent);

    subscription.close();
    await pumpEventQueue();
    container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    expect(adapter.requests, sent);
  });

  test('asks again once the cooldown has passed', () async {
    final adapter = _Adapter(succeed: false);
    final container = build(adapter);
    final subscription = container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    final sent = adapter.requests;

    subscription.close();
    await Future<void>.delayed(_cooldown * 2);
    container.listen(provider, (_, _) {});
    await expectLater(
      container.read(provider.future),
      throwsA(isA<IpQualityLookupException>()),
    );
    expect(adapter.requests, sent * 2);
  });

  test('queries again once invalidated', () async {
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    final sent = adapter.requests;

    container.invalidate(provider);
    await container.read(provider.future);

    expect(adapter.requests, sent * 2);
  });

  test('answers from a record an earlier run saved', () async {
    await seed(const Duration(days: 1));
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    container.listen(provider, (_, _) {});

    expect(await container.read(provider.future), _saved);
    expect(adapter.requests, 0);
  });

  test('saves a lookup for the next run', () async {
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    container.listen(provider, (_, _) {});
    final quality = await container.read(provider.future);

    final saved = await testDatabase.ipQualitiesDao.fresh(
      _ip,
      const Duration(days: 3),
    );
    expect(saved?.quality, quality);
  });

  test('asks again once a saved record has expired', () async {
    await seed(const Duration(days: 4));
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    container.listen(provider, (_, _) {});

    expect((await container.read(provider.future)).type, IpType.residential);
    expect(adapter.requests, greaterThan(0));
  });

  test('skips a saved record once invalidated', () async {
    await seed(const Duration(days: 1));
    final adapter = _Adapter(succeed: true);
    final container = build(adapter);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);

    container.invalidate(provider);

    expect((await container.read(provider.future)).type, IpType.residential);
    expect(adapter.requests, greaterThan(0));
  });

  test('asks again when a shown result expires', () async {
    final adapter = _Adapter(succeed: true);
    final container = build(adapter, maxAge: _maxAge);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    final sent = adapter.requests;

    await Future<void>.delayed(_maxAge * 2);
    await container.read(provider.future);

    expect(adapter.requests, greaterThan(sent));
  });
}
