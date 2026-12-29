import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('the fixed bar shows the new selected destination immediately', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      TestApp(
        child: StatefulBuilder(
          builder: (context, setState) => Align(
            alignment: Alignment.bottomCenter,
            child: NavigationBar(
              destinations: const [
                NavigationDestination(
                  icon: GlyphIcon(Glyphs.search),
                  label: 'First tab',
                ),
                NavigationDestination(
                  icon: GlyphIcon(Glyphs.close),
                  label: 'Last tab',
                ),
              ],
              selectedIndex: selected,
              onDestinationSelected: (index) =>
                  setState(() => selected = index),
            ),
          ),
        ),
      ),
    );

    Finder indicatorFor(Glyph glyph) => find.ancestor(
      of: find.byWidgetPredicate(
        (widget) => widget is GlyphIcon && widget.glyph == glyph,
      ),
      matching: find.byType(GlassInkBackground),
    );
    expect(indicatorFor(Glyphs.search), findsOneWidget);
    expect(indicatorFor(Glyphs.close), findsNothing);

    await tester.tap(find.text('Last tab'));
    await tester.pump();
    expect(selected, 1);
    expect(indicatorFor(Glyphs.search), findsNothing);
    expect(indicatorFor(Glyphs.close), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Last tab'),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      ),
      findsOneWidget,
    );
  });
}
