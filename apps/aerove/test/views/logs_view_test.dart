import 'dart:math';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/selection_sheet.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/views.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/scrollbar.dart';
import '../helpers/test_app.dart';

void main() {
  const logCount = 200;

  late ProviderContainer container;

  List<Log> seedLogs() => List.generate(
    logCount,
    (i) => Log(payload: 'log $i', dateTime: '2024-01-01 12:00:$i'),
  );

  Future<void> pumpLogsView(
    WidgetTester tester, {
    Size size = const Size(1400, 1000),
    List<Log>? logs,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: LogsView()),
      ),
    );
    final notifier = container.read(logsProvider.notifier);
    for (final log in logs ?? seedLogs()) {
      notifier.add(log);
    }
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pumpAndSettle();
  }

  const hintKey = ValueKey('scrollbarHintPill');

  Finder hintFinder() => find.byKey(hintKey);

  const filterLogs = [
    Log(logLevel: LogLevel.debug, payload: 'alpha debug', dateTime: '10:00:00'),
    Log(
      logLevel: LogLevel.info,
      payload: 'alpha warning-word',
      dateTime: '10:00:01',
    ),
    Log(
      logLevel: LogLevel.warning,
      payload: 'alpha warning',
      dateTime: '10:00:02',
    ),
    Log(
      logLevel: LogLevel.warning,
      payload: 'beta warning',
      dateTime: '10:00:03',
    ),
    Log(logLevel: LogLevel.error, payload: 'beta error', dateTime: '10:00:04'),
  ];

  List<String> shownPayloads(WidgetTester tester) => tester
      .widgetList<LogItem>(find.byType(LogItem))
      .map((item) => item.log.payload)
      .toList();

  Future<void> chooseLogFilter(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SelectionSheet<LogLevel?>),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [
    ('phone', const Size(390, 844)),
    ('desktop', const Size(1400, 1000)),
  ]) {
    testWidgets('$name filters displayed levels alongside search and reset', (
      tester,
    ) async {
      await pumpLogsView(tester, size: size, logs: filterLogs);
      final originalConfig = container.read(patchClashConfigProvider);
      var configWrites = 0;
      final subscription = container.listen(
        patchClashConfigProvider,
        (_, _) => configWrites++,
      );
      addTearDown(subscription.close);
      expect(find.byTooltip('Export logs'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byTooltip('Filter'),
          matching: find.byType(TonalButtonGroup),
        ),
        findsOneWidget,
      );

      await chooseLogFilter(tester, 'warning');
      expect(
        shownPayloads(tester),
        unorderedEquals(['alpha warning', 'beta warning']),
      );

      await tester.tap(find.byTooltip('Filter'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        shownPayloads(tester),
        unorderedEquals(['alpha warning', 'beta warning']),
      );

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'alpha');
      await tester.pumpAndSettle();
      expect(shownPayloads(tester), ['alpha warning']);

      await chooseLogFilter(tester, 'Reset');
      expect(
        shownPayloads(tester),
        unorderedEquals(['alpha debug', 'alpha warning-word', 'alpha warning']),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'alpha',
      );
      expect(container.read(patchClashConfigProvider), originalConfig);
      expect(configWrites, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  testWidgets(
    'level filtering intersects existing keyword chips and new logs',
    (tester) async {
      await pumpLogsView(tester, logs: filterLogs);
      await tester.tap(
        find
            .descendant(
              of: find.byType(LogItem),
              matching: find.text('warning'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(CommonChip, 'warning'), findsOneWidget);
      await chooseLogFilter(tester, 'debug');
      expect(shownPayloads(tester), isEmpty);
      await chooseLogFilter(tester, 'Reset');
      expect(
        shownPayloads(tester),
        unorderedEquals(['alpha warning', 'beta warning']),
      );
      await tester.tap(find.widgetWithText(CommonChip, 'warning'));
      await tester.pumpAndSettle();
      await chooseLogFilter(tester, 'warning');
      container.read(logsProvider.notifier)
        ..add(const Log(payload: 'new info', dateTime: '10:00:05'))
        ..add(
          const Log(
            logLevel: LogLevel.warning,
            payload: 'new warning',
            dateTime: '10:00:06',
          ),
        );
      await tester.pump(const Duration(milliseconds: 301));
      await tester.pumpAndSettle();
      expect(
        shownPayloads(tester),
        unorderedEquals(['alpha warning', 'beta warning', 'new warning']),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('holding the scrollbar thumb floats the time hint beside it', (
    tester,
  ) async {
    await pumpLogsView(tester);
    expect(hintFinder(), findsNothing);

    final thumb = await revealScrollbarThumb(tester);
    final gesture = await tester.startGesture(thumb);
    await gesture.moveBy(const Offset(0, -1));
    await tester.pump();

    expect(hintFinder(), findsOneWidget);
    final label = tester.widget<Text>(
      find.descendant(
        of: find.byKey(hintKey),
        matching: find.bySubtype<Text>(),
      ),
    );
    expect(seedLogs().map((log) => log.dateTime), contains(label.data));

    final scrollableRect = tester.getRect(find.byType(Scrollable).first);
    // The list runs under the bar, so the scrollbar track starts at the
    // bar's foot. The minimum thumb length is 48, so at the newest end the
    // thumb center rests 24 dp below the track's top edge.
    final trackTop = tester.getRect(find.byType(AppBar)).bottom;
    expect(tester.getCenter(find.byKey(hintKey)).dy, closeTo(trackTop + 24, 6));

    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    // Nothing floats over the foot, so the pill follows the thumb all the
    // way down and rests centred on it, the thumb being the track's share of
    // the content, both less the part under the bar.
    final position = tester
        .widget<Scrollable>(find.byType(Scrollable).first)
        .controller!
        .position;
    final underBar = trackTop - scrollableRect.top;
    final thumbExtent = max(
      48.0,
      (scrollableRect.bottom - trackTop) *
          (position.viewportDimension - underBar) /
          (position.maxScrollExtent + position.viewportDimension - underBar),
    );
    expect(
      tester.getCenter(find.byKey(hintKey)).dy,
      closeTo(scrollableRect.bottom - thumbExtent / 2, 2),
    );

    await gesture.up();
    // The pill outlives the gesture briefly so letting go and grabbing again
    // does not blink it.
    await tester.pump(const Duration(milliseconds: 100));
    expect(hintFinder(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(hintFinder(), findsNothing);
  });

  testWidgets('auto scroll-to-end on new logs keeps the hint hidden', (
    tester,
  ) async {
    await pumpLogsView(tester);
    expect(hintFinder(), findsNothing);

    container
        .read(logsProvider.notifier)
        .add(const Log(payload: 'log new', dateTime: '2024-01-01 12:00:new'));
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pumpAndSettle();

    expect(hintFinder(), findsNothing);
  });

  testWidgets('a one-line log is only as tall as its content', (tester) async {
    await tester.pumpWidget(
      const TestApp(
        child: Scaffold(
          body: Column(
            children: [
              LogItem(
                log: Log(payload: 'short', dateTime: '2024-01-01 12:00:00'),
              ),
            ],
          ),
        ),
      ),
    );

    final item = tester.getRect(find.byType(LogItem));
    final header = tester.getRect(find.byType(RecordHeader));
    final body = tester.getRect(find.byType(SelectableText));
    expect(header.top - item.top, 10);
    expect(item.bottom - body.bottom, 12);
  });

  testWidgets('tapping the level reports it for filtering', (tester) async {
    String? clicked;
    await tester.pumpWidget(
      TestApp(
        child: Scaffold(
          body: LogItem(
            log: const Log(
              logLevel: LogLevel.warning,
              payload:
                  '[TCP] dial Proxy 10.0.0.2:1 --> a.example:443 error: EOF',
              dateTime: '2024-01-01 12:00:00',
            ),
            onClick: (value) => clicked = value,
          ),
        ),
      ),
    );

    await tester.tap(find.text('warning'));

    expect(clicked, 'warning');
  });

  group('LogListController', () {
    final logs = seedLogs();

    test('keeps trimmed logs while auto scroll is off', () {
      final controller = LogListController();
      addTearDown(controller.dispose);
      controller.setLogs(logs.sublist(0, 100));
      controller.setAutoScrollToEnd(false);

      controller.setLogs(logs.sublist(10, 110));

      expect(controller.value.logs, logs.sublist(0, 110));
    });

    test('resume replaces the retained logs and follows the end', () {
      final controller = LogListController();
      addTearDown(controller.dispose);
      controller.setLogs(logs.sublist(0, 100));
      controller.setAutoScrollToEnd(false);
      controller.setLogs(logs.sublist(10, 110));

      final latest = logs.sublist(20, 120);
      controller.resumeAutoScrollToEnd(latest);

      expect(controller.value.autoScrollToEnd, isTrue);
      expect(controller.value.logs, latest);
      controller.setLogs(logs.sublist(30, 130));
      expect(controller.value.logs, logs.sublist(30, 130));
    });
  });
}
