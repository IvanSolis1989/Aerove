import 'package:aerove_concord/common/surface_material.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/widgets/current_outbound_toggle.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/test_app.dart';

class _RunAction extends CommonAction {
  var toggles = 0;

  @override
  void build() {}

  @override
  void toggleRunning() => toggles++;
}

void main() {
  const size = Size.square(88);
  const viewportKey = ValueKey('droplet-viewport');
  final button = find.byType(OutboundStartToggle);
  final pane = find.descendant(of: button, matching: find.byType(LiquidGlass));
  final glyph = find.descendant(of: button, matching: find.byType(GlyphIcon));
  late ProviderContainer container;
  late _RunAction action;

  setUp(() {
    action = _RunAction();
    container = ProviderContainer(
      overrides: [commonActionProvider.overrideWith(() => action)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pump(
    WidgetTester tester,
    LiquidGlassMode material, {
    bool running = false,
    bool highContrast = false,
    bool reduceMotion = false,
    ScrollController? scroll,
  }) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        child: Builder(
          builder: (context) {
            final droplet = OutboundStartToggle(
              size: size.width,
              running: running,
              suspended: false,
              droplet: true,
            );
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                highContrast: highContrast,
                disableAnimations: reduceMotion,
              ),
              child: AeroAppearance(
                material: material,
                child: LiquidGlassScope(
                  enabled: material != LiquidGlassMode.none,
                  quality: material == LiquidGlassMode.ultra
                      ? LiquidGlassQuality.ultra
                      : LiquidGlassQuality.standard,
                  child: Center(
                    child: scroll == null
                        ? droplet
                        : SizedBox.square(
                            key: viewportKey,
                            dimension: 120,
                            child: SingleChildScrollView(
                              controller: scroll,
                              child: Column(
                                children: [
                                  droplet,
                                  const SizedBox(height: 240),
                                ],
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  Iterable<Invocation> paintedPaths(WidgetTester tester) {
    final paint = find.descendant(
      of: button,
      matching: find.byType(CustomPaint),
    );
    final canvas = TestRecordingCanvas();
    tester.widget<CustomPaint>(paint.first).painter!.paint(canvas, size);
    return canvas.invocations
        .map((record) => record.invocation)
        .where((call) => call.memberName == #drawPath);
  }

  int highlights(WidgetTester tester) => paintedPaths(tester).where((call) {
    final paint = call.positionalArguments[1] as Paint;
    return paint.shader != null;
  }).length;

  Rect outline(WidgetTester tester) {
    if (pane.evaluate().isNotEmpty) {
      return tester
          .widget<LiquidGlass>(pane)
          .clipper!
          .getClip(const Size.square(1))
          .getBounds();
    }
    final fill = paintedPaths(tester).firstWhere((call) {
      final paint = call.positionalArguments[1] as Paint;
      return paint.maskFilter == null && paint.style == PaintingStyle.fill;
    });
    return (fill.positionalArguments.first as Path).getBounds();
  }

  for (final material in LiquidGlassMode.values) {
    testWidgets('a pressed ${material.name} droplet reshapes its own outline', (
      tester,
    ) async {
      await pump(tester, material);
      final rest = outline(tester);
      final center = tester.getCenter(button);
      expect(tester.getSize(button), size);
      expect(tester.getSize(glyph).width, closeTo(29.92, 0.001));
      expect(tester.getCenter(glyph), center);
      expect(highlights(tester), material == LiquidGlassMode.none ? 1 : 0);
      expect(
        find.descendant(of: button, matching: find.byType(ElasticPress)),
        findsNothing,
      );

      final press = await tester.startGesture(center);
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 120));
      final held = outline(tester);
      expect(held.height, lessThan(rest.height));
      expect(held.width, greaterThan(rest.width));
      expect(tester.getSize(button), size);
      expect(tester.getCenter(glyph), center);
      expect(action.toggles, 0);
      if (material != LiquidGlassMode.none) {
        expect(tester.widget<LiquidGlass>(pane).pressed, isTrue);
      }

      await press.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(outline(tester), isNot(rest));
      await tester.pump(const Duration(milliseconds: 450));
      expect(outline(tester), rest);
      expect(action.toggles, 1);
    });
  }

  testWidgets('the running outline freezes offscreen and in the background', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(tester, LiquidGlassMode.ultra, running: true, scroll: scroll);
    await tester.pump();
    final initial = outline(tester);
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 160));
    expect(outline(tester), isNot(initial));

    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(
      tester.getRect(button).bottom,
      lessThan(tester.getRect(find.byKey(viewportKey)).top),
    );
    final offscreen = outline(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(outline(tester), offscreen);

    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 160));
    expect(outline(tester), isNot(offscreen));

    container.read(appVisibleProvider.notifier).shown = false;
    await tester.pump();
    final background = outline(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(outline(tester), background);
    container.read(appVisibleProvider.notifier).shown = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 160));
    expect(outline(tester), isNot(background));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'high contrast keeps solid ink and reduced motion still toggles',
    (tester) async {
      await pump(
        tester,
        LiquidGlassMode.ultra,
        running: true,
        highContrast: true,
      );
      expect(pane, findsNothing);
      expect(highlights(tester), 0);
      final icon = tester.widget<GlyphIcon>(glyph);
      expect(icon.color, tester.element(glyph).colorScheme.onPrimary);
      final highContrast = outline(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(outline(tester), highContrast);

      await pump(
        tester,
        LiquidGlassMode.ultra,
        running: true,
        reduceMotion: true,
      );
      expect(pane, findsOneWidget);
      final reduced = outline(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(outline(tester), reduced);
      await tester.tap(button);
      await tester.pump();
      expect(action.toggles, 1);
    },
  );
}
