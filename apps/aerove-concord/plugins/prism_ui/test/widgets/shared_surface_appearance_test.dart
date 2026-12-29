import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('animated settings rows keep one surface when edited', (
    tester,
  ) async {
    final pressed = <String>[];
    Widget app(List<String> labels) => TestApp(
      liquidGlass: LiquidGlassQuality.ultra,
      child: Center(
        child: SizedBox(
          width: 300,
          child: generateAnimatedSection(
            title: 'Settings',
            items: [
              for (final label in labels)
                DecorationListItem(
                  key: ValueKey(label),
                  title: Text(label),
                  onPressed: () => pressed.add(label),
                ),
            ],
          ),
        ),
      ),
    );
    final entries = find.byType(AnimatedEntries);
    final panes = find.descendant(
      of: entries,
      matching: find.byType(LiquidGlass),
    );
    final rows = find.descendant(
      of: entries,
      matching: find.byType(CardSurface),
    );

    await tester.pumpWidget(app(['Existing row', 'Add row']));
    await tester.pumpAndSettle();
    expect(panes, findsOneWidget);
    expect(tester.widgetList<CardSurface>(rows).map((row) => row.glassStyle), [
      null,
      null,
    ]);

    await tester.pumpWidget(app(['Existing row', 'New row', 'Add row']));
    await tester.pumpAndSettle();
    expect(panes, findsOneWidget);
    expect(tester.widgetList<CardSurface>(rows).map((row) => row.glassStyle), [
      null,
      null,
      null,
    ]);
    await tester.tap(find.text('Add row'));
    expect(pressed, ['Add row']);
  });

  testWidgets('grouped cards and actions share the pane in either glass mode', (
    tester,
  ) async {
    var activations = 0;
    Widget app(LiquidGlassQuality? quality) => TestApp(
      liquidGlass: quality,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CardGroup(
              child: Card(
                grouped: true,
                inert: true,
                child: TonalButton(
                  label: 'Grouped action',
                  onPressed: () => activations++,
                ),
              ),
            ),
            const Card(inert: true, child: Text('Standalone card')),
          ],
        ),
      ),
    );

    final grouped = find.descendant(
      of: find.byType(CardGroup),
      matching: find.byType(LiquidGlass),
    );
    final standalone = find.ancestor(
      of: find.text('Standalone card'),
      matching: find.byType(CardSurface),
    );

    await tester.pumpWidget(app(null));
    expect(grouped, findsNothing);
    expect(tester.widget<CardSurface>(standalone).glassStyle, isNull);

    await tester.pumpWidget(app(LiquidGlassQuality.standard));
    await tester.pumpAndSettle();
    expect(grouped, findsOneWidget);
    expect(tester.widget<CardSurface>(standalone).glassStyle?.refraction, 0);

    await tester.pumpWidget(app(LiquidGlassQuality.ultra));
    await tester.pumpAndSettle();
    expect(grouped, findsOneWidget);
    expect(
      tester.widget<CardSurface>(standalone).glassStyle!.refraction,
      greaterThan(0),
    );
    await tester.tap(find.text('Grouped action'));
    await tester.pumpAndSettle();
    expect(activations, 1);
  });

  testWidgets('a frosted switch responds to its own tap', (tester) async {
    var value = false;
    await tester.pumpWidget(
      TestApp(
        liquidGlass: LiquidGlassQuality.standard,
        child: Center(
          child: StatefulBuilder(
            builder: (context, setState) => Switch(
              value: value,
              onChanged: (changed) => setState(() => value = changed),
            ),
          ),
        ),
      ),
    );
    final control = find.byType(Switch);
    expect(
      find.descendant(of: control, matching: find.byType(LiquidGlass)),
      findsNWidgets(2),
    );
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(control).value, isTrue);
  });
}
