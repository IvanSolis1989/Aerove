import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

class _Entry {
  final String id;
  final DateTime at;

  const _Entry(this.id, this.at);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('groups records by minute boundaries with newest minute first', () {
    final beforeMidnight = DateTime(2026, 6, 1, 23, 59, 59, 999);
    final midnight = DateTime(2026, 6, 2, 0, 0, 0);
    final laterInMinute = DateTime(2026, 6, 2, 0, 0, 59);
    final items = [
      _Entry('old', beforeMidnight),
      _Entry('midnight', midnight),
      _Entry('later', laterInMinute),
    ];
    final now = DateTime(2026, 6, 2, 12);

    final groups = recordMinuteGroups(items, (entry) => entry.at, now);

    expect(groups, hasLength(2));
    expect(groups.first.label, '00:00');
    expect(groups.first.items.map((entry) => entry.id), ['later', 'midnight']);
    expect(groups.last.label, '06-01 23:59');
    expect(groups.last.items.map((entry) => entry.id), ['old']);
  });

  test('separates one minute from the next and keeps sub-minute order', () {
    final base = DateTime(2026, 6, 1, 10, 1);
    final items = [
      _Entry('a', base),
      _Entry('b', base.add(const Duration(seconds: 59))),
      _Entry('c', base.add(const Duration(minutes: 1))),
      _Entry('d', base.subtract(const Duration(microseconds: 1))),
    ];

    final groups = recordMinuteGroups(
      items,
      (entry) => entry.at,
      DateTime(2026, 6, 1),
    );

    expect(groups.map((group) => group.label), ['10:02', '10:01', '10:00']);
    expect(groups[1].items.map((entry) => entry.id), ['b', 'a']);
    expect(groups[2].items.map((entry) => entry.id), ['d']);
  });

  testWidgets('renders minute headers above their records, newest on top', (
    tester,
  ) async {
    final base = DateTime(2026, 6, 1, 10, 0);
    final items = [
      _Entry('older', base),
      _Entry('newer', base.add(const Duration(minutes: 1))),
    ];
    final groups = recordMinuteGroups(
      items,
      (entry) => entry.at,
      DateTime(2026, 6, 1),
    );
    final rows = GroupedMinuteRows<_Entry>(
      groups,
      (entry) => ValueKey(entry.id),
    );

    await tester.pumpWidget(
      TestApp(
        homeBuilder: (child) => Scaffold(body: child),
        child: RecordMinuteList<_Entry>(
          rows: rows,
          itemBuilder: (entry) => SizedBox(height: 40, child: Text(entry.id)),
        ),
      ),
    );
    await tester.pump();

    final headers = find.byType(RecordMinuteHeader);
    expect(headers, findsNWidgets(2));
    final headerWidgets = tester.widgetList<RecordMinuteHeader>(headers);
    expect(headerWidgets.map((header) => header.label), ['10:00', '10:01']);
    expect(headerWidgets.map((header) => header.count), [1, 1]);

    double topOf(Finder finder) => tester.getTopLeft(finder).dy;
    final newestHeader = find.byWidgetPredicate(
      (widget) => widget is RecordMinuteHeader && widget.label == '10:01',
    );
    final oldestHeader = find.byWidgetPredicate(
      (widget) => widget is RecordMinuteHeader && widget.label == '10:00',
    );
    expect(topOf(newestHeader), lessThan(topOf(find.text('newer'))));
    expect(topOf(find.text('newer')), lessThan(topOf(oldestHeader)));
    expect(topOf(oldestHeader), lessThan(topOf(find.text('older'))));

    final semantics = tester.widget<Semantics>(
      find.descendant(of: newestHeader, matching: find.byType(Semantics)).first,
    );
    expect(semantics.properties.label, '10:01 1');
    expect(semantics.properties.header, isTrue);
    expect(tester.takeException(), null);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
