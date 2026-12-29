import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

Finder _inHeader(Type type) => find.descendant(
  of: find.byType(HeaderButtonGlassScope),
  matching: find.byType(type),
);

void main() {
  for (final quality in LiquidGlassQuality.values) {
    testWidgets('${quality.name} header gives each scrolled control one pane', (
      tester,
    ) async {
      final progress = ValueNotifier(0.0);
      addTearDown(progress.dispose);
      var activations = 0;
      await tester.pumpWidget(
        TestApp(
          liquidGlass: quality,
          child: Builder(
            builder: (context) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HeaderButtonGlassScope(
                    progress: progress,
                    child: GooSurface(
                      glass: LiquidGlassStyle.regular(context.colorScheme),
                      color: context.colorScheme.surface,
                      child: TonalButtonTheme(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Find',
                              onPressed: () {},
                              icon: const GlyphIcon(Glyphs.search),
                            ),
                            TonalButtonGroup(
                              children: [
                                IconButton(
                                  tooltip: 'Close',
                                  onPressed: () => activations++,
                                  icon: const GlyphIcon(Glyphs.close),
                                ),
                                IconButton(
                                  tooltip: 'More',
                                  onPressed: () {},
                                  icon: const GlyphIcon(Glyphs.more),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  TonalButtonTheme(
                    child: IconButton(
                      tooltip: 'Ordinary action',
                      onPressed: () {},
                      icon: const GlyphIcon(Glyphs.check),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final panes = _inHeader(LiquidGlass);
      expect(panes, findsNothing);
      expect(find.byType(LiquidGlass), findsOneWidget);
      progress.value = 1;
      await tester.pumpAndSettle();
      expect(panes, findsNWidgets(2));
      expect(_inHeader(GooPane), findsNothing);
      for (final pane in tester.widgetList<LiquidGlass>(panes)) {
        expect(pane.contentBackdrop, isTrue);
      }

      final touch = await tester.startGesture(
        tester.getCenter(find.byTooltip('Close')),
      );
      await tester.pump();
      expect(
        tester.widgetList<LiquidGlass>(panes).where((p) => p.pressed),
        hasLength(1),
      );
      await touch.up();
      await tester.pumpAndSettle();
      expect(activations, 1);

      progress.value = 0;
      await tester.pumpAndSettle();
      expect(panes, findsNothing);
      expect(find.byType(LiquidGlass), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final onGlass in [false, true]) {
    final surface = onGlass ? 'modal glass' : 'solid';
    testWidgets('$surface header reveals a flat backing with reduced motion', (
      tester,
    ) async {
      final progress = ValueNotifier(0.0);
      addTearDown(progress.dispose);
      await tester.pumpWidget(
        TestApp(
          liquidGlass: onGlass ? LiquidGlassQuality.ultra : null,
          homeBuilder: (child) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: onGlass ? GlassSurfaceScope(child: child) : child,
            ),
          ),
          child: Center(
            child: HeaderButtonGlassScope(
              progress: progress,
              child: TonalButtonTheme(
                child: IconButton(
                  tooltip: 'Find',
                  onPressed: () {},
                  icon: const GlyphIcon(Glyphs.search),
                ),
              ),
            ),
          ),
        ),
      );

      final context = tester.element(find.byTooltip('Find'));
      final fill = onGlass
          ? glassFillOf(context.colorScheme)
          : context.raisedSurfaceLevel.colorOf(context.colorScheme);
      final backing = find.byWidgetPredicate((widget) {
        if (widget is! DecoratedBox) return false;
        return widget.decoration ==
            ShapeDecoration(color: fill, shape: AppShape.full);
      });
      expect(backing, findsNothing);
      progress.value = 1;
      await tester.pump();
      expect(backing, findsOneWidget);
      expect(_inHeader(LiquidGlass), findsNothing);
      progress.value = 0;
      await tester.pump();
      expect(backing, findsNothing);
    });
  }
}
