import 'package:aerove_concord/common/surface_material.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/widgets/card.dart';
import 'package:aerove_concord/views/dashboard/widgets/current_outbound_exit.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/shapes/shapes.dart';

import '../../helpers/test_app.dart';

class _TickPainter extends CustomPainter {
  _TickPainter(this.tick, this.onPaint);

  final int tick;
  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    canvas.drawRect(
      Rect.fromLTWH(0, 0, (tick % 10 + 1).toDouble(), size.height),
      Paint()..color = const Color(0xFF336699),
    );
  }

  @override
  bool shouldRepaint(_TickPainter oldDelegate) => oldDelegate.tick != tick;
}

void main() {
  testWidgets('the retry globe uses a light rim on clear glass', (
    tester,
  ) async {
    var retries = 0;
    final button = find.byTooltip('Retry');
    final paintedRim = find.descendant(
      of: button,
      matching: find.byWidgetPredicate((widget) {
        if (widget is! DecoratedBox || widget.decoration is! ShapeDecoration) {
          return false;
        }
        final decoration = widget.decoration as ShapeDecoration;
        final shape = decoration.shape;
        return shape is CircleBorder && shape.side.width > 0;
      }),
    );
    for (final material in LiquidGlassMode.values) {
      await tester.pumpWidget(
        TestApp(
          child: AeroAppearance(
            material: material,
            child: Center(
              child: SizedBox(
                width: 380,
                child: OutboundExitRow(
                  info: null,
                  flag: const UnknownFlag(),
                  failed: true,
                  loading: false,
                  checking: false,
                  onRefresh: () => retries++,
                  quality: null,
                  active: false,
                  badgeSize: 48,
                  ipStyle: AppTextStyle.title2,
                  large: true,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getSize(button), const Size.square(48));
      expect(
        find.descendant(of: button, matching: find.byType(LiquidGlass)),
        findsNothing,
      );
      expect(
        paintedRim,
        material == LiquidGlassMode.ultra ? findsOneWidget : findsNothing,
      );
      if (material == LiquidGlassMode.ultra) {
        final box = tester.widget<DecoratedBox>(paintedRim);
        expect((box.decoration as ShapeDecoration).shadows, isNull);
      }
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(retries, 3);
  });

  testWidgets('a badge supplies its painted fill to Aurora ink', (
    tester,
  ) async {
    const opaque = Key('opaque');
    const translucent = Key('translucent');
    const opaqueFill = Color(0xFFF44847);
    const translucentFill = Color(0x24F44847);
    await tester.pumpWidget(
      TestApp(
        child: LiquidGlassScope(
          enabled: true,
          child: Row(
            children: [
              ShapeBadge(
                shape: MaterialShapes.circle,
                color: opaqueFill,
                size: 44,
                child: const SizedBox(key: opaque),
              ),
              ShapeBadge(
                shape: MaterialShapes.circle,
                color: translucentFill,
                size: 44,
                child: const SizedBox(key: translucent),
              ),
            ],
          ),
        ),
      ),
    );
    final opaqueContext = tester.element(find.byKey(opaque));
    final translucentContext = tester.element(find.byKey(translucent));
    expect(LiquidGlassScope.foregroundOf(opaqueContext), isTrue);
    expect(GlassInkBackground.of(opaqueContext), opaqueFill);
    expect(LiquidGlassScope.foregroundOf(translucentContext), isTrue);
    expect(GlassInkBackground.of(translucentContext), translucentFill);
  });

  testWidgets('glass cards use their optical rims without a solid shadow', (
    tester,
  ) async {
    final shadow = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter.runtimeType.toString() == '_CardShadowPainter',
    );
    for (final material in LiquidGlassMode.values) {
      await tester.pumpWidget(
        TestApp(
          child: AeroAppearance(
            material: material,
            child: const Center(
              child: DashboardCard(child: SizedBox(width: 300, height: 120)),
            ),
          ),
        ),
      );
      expect(
        shadow,
        material == LiquidGlassMode.none ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('repainting a card child does not repaint the card shadow', (
    tester,
  ) async {
    final tick = ValueNotifier(0);
    addTearDown(tick.dispose);
    var childPaints = 0;

    await tester.pumpWidget(
      TestApp(
        child: Center(
          child: SizedBox(
            width: 300,
            height: 160,
            child: DashboardDensityScope(
              density: DashboardDensity.standard,
              scale: 1,
              child: DashboardCard(
                child: ValueListenableBuilder<int>(
                  valueListenable: tick,
                  builder: (_, value, _) => CustomPaint(
                    painter: _TickPainter(value, () => childPaints++),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    childPaints = 0;
    var shadowPaints = 0;
    final previous = debugOnProfilePaint;
    debugOnProfilePaint = (renderObject) {
      if (renderObject is RenderCustomPaint &&
          renderObject.painter.runtimeType.toString() == '_CardShadowPainter') {
        shadowPaints++;
      }
    };
    try {
      for (var i = 1; i <= 10; i++) {
        tick.value = i;
        await tester.pump();
      }
    } finally {
      debugOnProfilePaint = previous;
    }

    expect(childPaints, 10);
    expect(shadowPaints, 0);
  });
}
