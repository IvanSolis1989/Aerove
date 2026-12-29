import 'dart:convert';

import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/core.dart';
import 'package:aerove_concord/providers/mitm.dart';
import 'package:aerove_concord/providers/ui_sampling.dart';
import 'package:riverpod/riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';

final _start = DateTime.utc(2026, 10, 29);

MitmExchangeList _list({required bool closed, required bool pending}) =>
    MitmExchangeList(
      capturing: true,
      closed: closed,
      exchanges: [
        MitmExchangeSummary(
          id: 1,
          start: _start,
          pending: pending,
          method: 'GET',
          url: 'https://a.test/',
        ),
      ],
    );

void main() {
  testWidgets('requests are fetched again until the connection settles', (
    tester,
  ) async {
    final answers = [
      _list(closed: false, pending: false),
      _list(closed: true, pending: true),
      _list(closed: true, pending: false),
    ];
    var calls = 0;
    final mocks = coreMocks();
    when(() => mocks.api.mitmExchanges(1)).thenAnswer(
      (_) async => jsonDecode(
        jsonEncode(answers[(calls++).clamp(0, answers.length - 1)]),
      ),
    );
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    container.listen(mitmExchangesProvider(1), (_, _) {});

    for (var second = 0; second < 12; second++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(calls, answers.length);
    expect(container.read(mitmExchangesProvider(1)).value, answers.last);
  });

  testWidgets('both MITM detail polls stop while inactive, locked or hidden', (
    tester,
  ) async {
    var lists = 0;
    var details = 0;
    final list = _list(closed: false, pending: true);
    final detail = MitmExchange(id: 1, start: _start, pending: true);
    final mocks = coreMocks();
    when(() => mocks.api.mitmExchanges(1)).thenAnswer((_) async {
      lists++;
      return jsonDecode(jsonEncode(list));
    });
    when(() => mocks.api.mitmExchange(1)).thenAnswer((_) async {
      details++;
      return detail.toJson();
    });
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    final listProvider = mitmExchangesProvider(1);
    final detailProvider = mitmExchangeProvider(1);
    final listSubscription = container.listen(listProvider, (_, _) {});
    final detailSubscription = container.listen(detailProvider, (_, _) {});
    final visibility = container.read(appVisibleProvider.notifier);
    final screens = container.read(screensSeenProvider.notifier);
    final sampling = container.read(uiSamplingProvider.notifier);
    await tester.pump();
    expect((lists, details), (1, 1));

    sampling.interactive = false;
    expect(container.read(appVisibleProvider), isTrue);
    await tester.pump(const Duration(seconds: 10));
    expect((lists, details), (1, 1));
    expect(container.read(listProvider).value, list);
    expect(container.read(detailProvider).value, detail);

    screens.value = false;
    sampling.interactive = true;
    await tester.pump(const Duration(seconds: 10));
    expect((lists, details), (1, 1));
    visibility.shown = false;
    screens.value = true;
    await tester.pump(const Duration(seconds: 10));
    expect((lists, details), (1, 1));

    visibility.shown = true;
    await tester.pump(const Duration(milliseconds: 1));
    expect((lists, details), (2, 2));
    await tester.pump(const Duration(seconds: 2));
    expect((lists, details), (3, 3));

    detailSubscription.close();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect((lists, details), (4, 3));
    listSubscription.close();
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect((lists, details), (4, 3));
  });
}
