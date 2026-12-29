import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('the dock protects labels while keeping its lifted optics', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        liquidGlass: LiquidGlassQuality.ultra,
        child: Center(
          child: NavigationDock(
            destinations: const [
              NavigationDockDestination(
                glyph: Glyphs.search,
                label: 'First tab',
              ),
              NavigationDockDestination(glyph: Glyphs.close, label: 'Last tab'),
            ],
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final glass = find.descendant(
      of: find.byType(FloatingNavigationBar),
      matching: find.byType(LiquidGlass),
    );
    Iterable<LiquidGlass> panes() => tester.widgetList<LiquidGlass>(glass);
    expect(panes(), hasLength(2));
    final base = panes().singleWhere((pane) => pane.style.refraction > 0);
    final selection = panes().singleWhere((pane) => pane.style.refraction < 0);
    expect(base.contentBackdrop && selection.contentBackdrop, isTrue);
    expect(base.style.blur, greaterThan(0));
    expect(base.style.haze, greaterThan(0));
    expect(selection.style.blur, greaterThan(base.style.blur));

    final press = await tester.startGesture(
      tester.getCenter(find.text('First tab').first),
    );
    await tester.pumpAndSettle();
    expect(panes(), hasLength(3));
    final liftedInk = panes().singleWhere(
      (pane) => pane.contentBackdrop && pane.style.blur == 0,
    );
    expect(liftedInk.style.refraction, greaterThan(0));
    await press.cancel();
    await tester.pumpAndSettle();
    expect(panes(), hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dock keeps committed glyphs while dragging and cancelling', (
    tester,
  ) async {
    final selections = <int>[];
    var selected = 0;
    await tester.pumpWidget(
      TestApp(
        child: StatefulBuilder(
          builder: (context, setState) => Center(
            child: NavigationDock(
              destinations: const [
                NavigationDockDestination(
                  glyph: Glyphs.search,
                  label: 'First tab',
                ),
                NavigationDockDestination(
                  glyph: Glyphs.close,
                  label: 'Last tab',
                ),
              ],
              selectedIndex: selected,
              onSelected: (index) => setState(() {
                selections.add(index);
                selected = index;
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder glyph(Glyph glyph) => find.byWidgetPredicate(
      (widget) => widget is GlyphIcon && widget.glyph == glyph,
    );
    double? fill(Glyph icon) =>
        tester.widget<GlyphIcon>(glyph(icon).first).fill;
    final first = find.text('First tab').first;
    final last = find.text('Last tab').first;
    expect(fill(Glyphs.search), 1);
    expect(fill(Glyphs.close), 0);

    final drag = await tester.startGesture(tester.getCenter(first));
    await drag.moveTo(tester.getCenter(last));
    await tester.pumpAndSettle();
    expect(selections, isEmpty);
    expect(fill(Glyphs.search), 1);
    expect(fill(Glyphs.close), 0);
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(selections, isEmpty);

    await tester.tap(last);
    await tester.pump();
    expect(selections, [1]);
    expect(fill(Glyphs.search), 0);
    expect(fill(Glyphs.close), 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the collapsed dock preserves safe insets and reachable tabs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 47, bottom: 31);
    addTearDown(tester.view.reset);
    var selected = 0;
    await tester.pumpWidget(
      TestApp(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: NavigationDock(
            collapsed: true,
            destinations: const [
              NavigationDockDestination(
                glyph: Glyphs.search,
                label: 'First tab',
              ),
              NavigationDockDestination(glyph: Glyphs.close, label: 'Last tab'),
            ],
            selectedIndex: selected,
            onSelected: (index) => selected = index,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dock = find.byType(NavigationDock);
    final bar = tester.getRect(find.byType(FloatingNavigationBar));
    final frame = tester.getRect(dock);
    expect(frame.height, NavigationDock.insetOf(tester.element(dock)));
    expect(frame.bottom - bar.bottom, 31);
    expect(bar.center.dx, (frame.width + 47 - 21) / 2);
    expect(find.text('Last tab'), findsNothing);
    final last = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Last tab',
    );
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(selected, 1);
  });

  testWidgets('the dock cancels a press on a removed destination', (
    tester,
  ) async {
    final selected = <int>[];
    Future<void> pump(List<int> tabs) => tester.pumpWidget(
      TestApp(
        child: Center(
          child: SizedBox(
            width: 320,
            height: 62,
            child: FloatingNavigationBar(
              destinations: [
                for (final i in tabs)
                  NavigationDockDestination(
                    glyph: Glyphs.close,
                    label: 'Tab $i',
                  ),
              ],
              selectedIndex: 0,
              onSelected: selected.add,
            ),
          ),
        ),
      ),
    );

    await pump([0, 1, 2, 3]);
    await tester.pumpAndSettle();
    final press = await tester.startGesture(
      tester.getCenter(find.text('Tab 3').first),
    );
    await pump([0, 1]);
    await press.up();
    await tester.pumpAndSettle();
    expect(selected, isEmpty);
    await pump([0, 1, 2, 3]);
    await tester.pumpAndSettle();
    final middle = await tester.startGesture(
      tester.getCenter(find.text('Tab 1').first),
    );
    await pump([0, 2, 3]);
    await middle.up();
    await tester.pumpAndSettle();
    expect(selected, isEmpty);

    final retained = await tester.startGesture(
      tester.getCenter(find.text('Tab 2').first),
    );
    await pump([0, 2, 3]);
    await retained.up();
    await tester.pumpAndSettle();
    expect(selected, [1]);
  });
}
