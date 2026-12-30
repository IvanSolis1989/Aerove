import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('plain four-tab dock paints both neighbours of every selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(354, 519);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const labels = ['仪表盘', '代理', '配置', '工具'];
    final frame = GlobalKey();
    for (final selected in [1, 0, 3, 2]) {
      await tester.pumpWidget(
        TestApp(
          child: RepaintBoundary(
            key: frame,
            child: Center(
              child: NavigationDock(
                destinations: [
                  for (final label in labels)
                    NavigationDockDestination(
                      glyph: Glyphs.close,
                      label: label,
                    ),
                ],
                selectedIndex: selected,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(frame),
      );
      final image = await tester.runAsync(
        () => boundary.toImage(pixelRatio: 2),
      );
      try {
        final pixels = await tester.runAsync(() => image!.toByteData());
        for (final label in labels) {
          final box = tester.getRect(find.text(label).first);
          var ink = 0;
          for (
            var y = (box.top * 2).ceil();
            y < (box.bottom * 2).floor();
            y++
          ) {
            for (
              var x = (box.left * 2).ceil();
              x < (box.right * 2).floor();
              x++
            ) {
              final i = 4 * (y * image!.width + x);
              if (pixels!.getUint8(i + 1) < 190) ink++;
            }
          }
          expect(
            ink,
            greaterThan(12),
            reason: 'active ${labels[selected]}, missing $label',
          );
        }
      } finally {
        image?.dispose();
      }
    }
  });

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
    expect(base.style.haze, 0);
    expect(selection.style.blur, base.style.blur);
    expect(selection.style.haze, 0);

    final press = await tester.startGesture(
      tester.getCenter(find.text('First tab').first),
    );
    await tester.pumpAndSettle();
    expect(panes(), hasLength(3));
    final liftedInk = panes().singleWhere(
      (pane) => pane.style.refraction > 0 && pane.style.blur == 0,
    );
    expect(liftedInk.contentBackdrop, isTrue);
    await press.cancel();
    await tester.pumpAndSettle();
    expect(panes(), hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the fixed bar reads page content in clear glass', (
    tester,
  ) async {
    var selected = 0;
    const destinations = [
      NavigationDestination(icon: GlyphIcon(Glyphs.search), label: 'First tab'),
      NavigationDestination(icon: GlyphIcon(Glyphs.close), label: 'Last tab'),
    ];

    Widget bar(LiquidGlassQuality quality) => TestApp(
      liquidGlass: quality,
      child: StatefulBuilder(
        builder: (context, setState) => NavigationBar(
          destinations: destinations,
          selectedIndex: selected,
          onDestinationSelected: (index) => setState(() => selected = index),
        ),
      ),
    );

    final glass = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byType(LiquidGlass),
    );
    final indicator = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byType(GlassInkBackground),
    );

    await tester.pumpWidget(bar(LiquidGlassQuality.ultra));
    await tester.pumpAndSettle();
    final clear = tester.widget<LiquidGlass>(glass);
    expect(clear.contentBackdrop, isTrue);
    expect(clear.style.tint.a, 0);
    expect(clear.style.refraction, greaterThan(0));
    expect(tester.widget<GlassInkBackground>(indicator).color.a, lessThan(1));
    await tester.tap(find.text('Last tab'));
    await tester.pumpAndSettle();
    expect(selected, 1);

    await tester.pumpWidget(bar(LiquidGlassQuality.standard));
    await tester.pumpAndSettle();
    final frosted = tester.widget<LiquidGlass>(glass);
    expect(frosted.contentBackdrop, isFalse);
    final frost = frosted.style.forQuality(LiquidGlassQuality.standard);
    expect(frost.refraction, 0);
    expect(frost.blur, greaterThan(0));
    expect(tester.widget<GlassInkBackground>(indicator).color.a, 1);
  });

  testWidgets('plain Aurora retints the selected glyph and label', (
    tester,
  ) async {
    if (!ImageFilter.isShaderFilterSupported) return;
    await tester.runAsync(GlassInk.prepare);
    tester.view.physicalSize = const Size(354, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final frame = GlobalKey();
    final theme = ThemeData(
      colorScheme: seededColorScheme(
        seedColor: const Color(0xff808080),
        brightness: Brightness.light,
        style: ColorStyle.monochrome,
      ),
    );
    Future<({int icon, int label})> sample(
      Color wallpaper, {
      required bool floating,
      bool aurora = true,
      bool highContrast = false,
    }) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(highContrast: highContrast);
      await tester.pumpWidget(
        TestApp(
          theme: theme,
          child: RepaintBoundary(
            key: frame,
            child: LiquidGlassScope(
              enabled: false,
              foregroundEnabled: aurora,
              child: LiquidGlassHost(
                enabled: aurora,
                wallpaperOnly: true,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LiquidGlassColorField(child: ColoredBox(color: wallpaper)),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: floating
                          ? NavigationDock(
                              destinations: const [
                                NavigationDockDestination(
                                  glyph: Glyphs.close,
                                  label: 'First tab',
                                ),
                                NavigationDockDestination(
                                  glyph: Glyphs.pin,
                                  label: 'Last tab',
                                ),
                              ],
                              selectedIndex: 0,
                              onSelected: (_) {},
                            )
                          : NavigationBar(
                              destinations: const [
                                NavigationDestination(
                                  icon: GlyphIcon(Glyphs.close),
                                  label: 'First tab',
                                ),
                                NavigationDestination(
                                  icon: GlyphIcon(Glyphs.pin),
                                  label: 'Last tab',
                                ),
                              ],
                              selectedIndex: 0,
                              onDestinationSelected: (_) {},
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final icon = tester.getRect(
        find
            .byWidgetPredicate(
              (widget) => widget is GlyphIcon && widget.glyph == Glyphs.close,
            )
            .first,
      );
      final label = tester.getRect(find.text('First tab').first);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(frame),
      );
      final result = await tester.runAsync(() async {
        final bitmap = await boundary.toImage();
        try {
          final data = (await bitmap.toByteData())!;
          int redMinusBlue(Rect region) {
            var chroma = 0;
            for (var y = region.top.ceil(); y < region.bottom.floor(); y++) {
              for (var x = region.left.ceil(); x < region.right.floor(); x++) {
                final offset = 4 * (y * bitmap.width + x);
                chroma += data.getUint8(offset) - data.getUint8(offset + 2);
              }
            }
            return chroma;
          }

          return (icon: redMinusBlue(icon), label: redMinusBlue(label));
        } finally {
          bitmap.dispose();
        }
      });
      return result!;
    }

    const red = Color(0xfff8c0c1);
    const blue = Color(0xffbadcff);
    for (final floating in [true, false]) {
      final warm = await sample(red, floating: floating);
      final cool = await sample(blue, floating: floating);
      final placement = floating ? 'floating' : 'fixed';
      expect(warm.icon, greaterThan(cool.icon), reason: '$placement glyph');
      expect(warm.label, greaterThan(cool.label), reason: '$placement label');
      expect(
        await sample(red, floating: floating, aurora: false),
        await sample(blue, floating: floating, aurora: false),
      );
      expect(
        await sample(red, floating: floating, highContrast: true),
        await sample(blue, floating: floating, highContrast: true),
      );
    }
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
