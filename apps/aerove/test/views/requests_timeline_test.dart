import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

TrackerInfo _tracker({
  required String id,
  required String host,
  required DateTime start,
  int download = 0,
}) {
  return TrackerInfo(
    id: id,
    download: download,
    start: start,
    metadata: Metadata(
      network: 'tcp',
      host: host,
      destinationIP: '1.1.1.1',
      destinationPort: '443',
      process: 'curl',
    ),
    chains: const ['Proxy'],
    rule: 'DOMAIN',
    rulePayload: host,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  void seedRequests(List<TrackerInfo> requests) {
    final notifier = container.read(requestsProvider.notifier);
    notifier.value = FixedList<TrackerInfo>(500);
    for (final request in requests) {
      notifier.addRequest(request);
    }
  }

  Future<void> pumpRequests(WidgetTester tester, {required Size size}) async {
    container.read(viewSizeProvider.notifier).update((_) => size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: RequestsView()),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> teardownView(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  ({DateTime older, DateTime newer}) minuteStarts() {
    final now = DateTime.now();
    final currentMinute = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    );
    return (
      older: currentMinute.subtract(const Duration(minutes: 1)),
      newer: currentMinute.add(const Duration(seconds: 10)),
    );
  }

  Finder headerWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is RecordMinuteHeader && widget.label == label,
  );

  testWidgets('wide requests group by minute, newest minute first, keeping '
      'columns and column sorting', (tester) async {
    final starts = minuteStarts();
    final now = DateTime.now();
    final newestLabel = recordMinuteLabel(
      starts.newer.microsecondsSinceEpoch ~/ Duration.microsecondsPerMinute,
      now,
    );
    final olderLabel = recordMinuteLabel(
      starts.older.microsecondsSinceEpoch ~/ Duration.microsecondsPerMinute,
      now,
    );
    seedRequests([
      _tracker(id: 'old', host: 'old.test', start: starts.older, download: 10),
      _tracker(id: 'new', host: 'new.test', start: starts.newer, download: 30),
    ]);

    await pumpRequests(tester, size: const Size(1400, 1000));

    expect(find.byType(RecordMinuteHeader), findsNWidgets(2));
    for (final label in [
      'Time',
      'Process',
      'Target',
      'Protocol',
      'Rule',
      'Exit',
      'Download',
      'Upload',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    final rows = tester
        .widgetList<TrackerInfoTableRow>(find.byType(TrackerInfoTableRow))
        .toList();
    expect(rows, hasLength(2));
    rows.sort(
      (a, b) => tester
          .getTopLeft(find.byWidget(a))
          .dy
          .compareTo(tester.getTopLeft(find.byWidget(b)).dy),
    );
    expect(rows.map((row) => row.trackerInfo.metadata.host), [
      'new.test',
      'old.test',
    ]);

    double topOf(Finder finder) => tester.getTopLeft(finder).dy;
    final newestHeader = headerWithLabel(newestLabel);
    final olderHeader = headerWithLabel(olderLabel);
    expect(newestHeader, findsOneWidget);
    expect(olderHeader, findsOneWidget);
    expect(topOf(newestHeader), lessThan(topOf(find.byWidget(rows.first))));
    expect(topOf(find.byWidget(rows.first)), lessThan(topOf(olderHeader)));
    expect(topOf(olderHeader), lessThan(topOf(find.byWidget(rows.last))));
    expect(tester.widget<RecordMinuteHeader>(newestHeader).count, 1);

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordMinuteHeader), findsNothing);
    final sortedRows =
        tester
            .widgetList<TrackerInfoTableRow>(find.byType(TrackerInfoTableRow))
            .toList()
          ..sort(
            (a, b) => tester
                .getTopLeft(find.byWidget(a))
                .dy
                .compareTo(tester.getTopLeft(find.byWidget(b)).dy),
          );
    expect(sortedRows.map((row) => row.trackerInfo.metadata.host), [
      'new.test',
      'old.test',
    ]);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is GlyphIcon && widget.glyph == AppGlyphs.arrowDown,
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    final ascendingRows =
        tester
            .widgetList<TrackerInfoTableRow>(find.byType(TrackerInfoTableRow))
            .toList()
          ..sort(
            (a, b) => tester
                .getTopLeft(find.byWidget(a))
                .dy
                .compareTo(tester.getTopLeft(find.byWidget(b)).dy),
          );
    expect(ascendingRows.map((row) => row.trackerInfo.metadata.host), [
      'old.test',
      'new.test',
    ]);

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordMinuteHeader), findsNWidgets(2));
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('narrow requests keep minute headers above stacked rows', (
    tester,
  ) async {
    final starts = minuteStarts();
    final now = DateTime.now();
    final newestLabel = recordMinuteLabel(
      starts.newer.microsecondsSinceEpoch ~/ Duration.microsecondsPerMinute,
      now,
    );
    final olderLabel = recordMinuteLabel(
      starts.older.microsecondsSinceEpoch ~/ Duration.microsecondsPerMinute,
      now,
    );
    seedRequests([
      _tracker(id: 'old', host: 'old.test', start: starts.older),
      _tracker(id: 'new', host: 'new.test', start: starts.newer),
    ]);

    await pumpRequests(tester, size: const Size(600, 1000));

    expect(find.byType(TrackerInfoItem), findsNWidgets(2));
    expect(find.byType(RecordMinuteHeader), findsNWidgets(2));
    expect(find.byType(TrackerInfoTableRow), findsNothing);
    final newestHeader = headerWithLabel(newestLabel);
    final olderHeader = headerWithLabel(olderLabel);
    expect(
      tester.getTopLeft(newestHeader).dy,
      lessThan(tester.getTopLeft(olderHeader).dy),
    );
    expect(
      tester.getTopLeft(newestHeader).dy,
      lessThan(tester.getTopLeft(find.textContaining('new.test').first).dy),
    );
    expect(
      tester.getTopLeft(find.textContaining('new.test').first).dy,
      lessThan(tester.getTopLeft(olderHeader).dy),
    );
    expect(
      tester.getTopLeft(olderHeader).dy,
      lessThan(tester.getTopLeft(find.textContaining('old.test').first).dy),
    );
    expect(tester.takeException(), null);

    await teardownView(tester);
  });
}
