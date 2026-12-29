import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aerove_concord/common/app_update.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/mitm.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/widgets/live_status.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  testWidgets('the status badge follows material even on an optical toolbar', (
    tester,
  ) async {
    await tester.runAsync(GlassInk.prepare);
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        mitmModulesToAgreeProvider.overrideWith((ref) => const []),
        separateCoreProvider.overrideWith((ref) => false),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(appUpdateStateProvider.notifier).value =
        const UpdateDownloading('v0.9.4', received: 25, total: 100);

    Future<void> show(
      LiquidGlassMode material, {
      bool highContrast = false,
      bool aurora = true,
    }) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(highContrast: highContrast),
                child: AeroAppearance(
                  material: material,
                  child: LiquidGlassScope(
                    enabled: true,
                    foregroundEnabled: aurora,
                    quality: material == LiquidGlassMode.ultra
                        ? LiquidGlassQuality.ultra
                        : LiquidGlassQuality.standard,
                    child: const Center(
                      child: TonalButtonTheme(
                        glass: true,
                        child: LiveStatusButton(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final badge = find.byType(LiveStatusButton);
    final pane = find.descendant(of: badge, matching: find.byType(LiquidGlass));
    final button = find.descendant(
      of: badge,
      matching: find.byType(PressSurface),
    );
    final progress = find.text('25%');
    final sampledFill = find.descendant(
      of: badge,
      matching: find.byType(GlassControlFill),
    );
    void expectSolid({bool sampled = false}) {
      expect(pane, findsNothing);
      final scheme = tester.element(button).colorScheme;
      expect(
        tester.widget<PressSurface>(button).fill,
        sampled ? Colors.transparent : scheme.primary,
      );
      if (sampled) {
        expect(sampledFill, findsOneWidget);
        final fill = tester.widget<GlassControlFill>(sampledFill);
        expect((fill.source, fill.mark), (scheme.primary, scheme.onPrimary));
      } else {
        expect(sampledFill, findsNothing);
      }
      expect(
        DefaultTextStyle.of(tester.element(progress)).style.color,
        scheme.onPrimary,
      );
    }

    await show(LiquidGlassMode.none);
    expectSolid(sampled: ui.ImageFilter.isShaderFilterSupported);
    await show(LiquidGlassMode.none, aurora: false);
    expectSolid();
    for (final material in [LiquidGlassMode.standard, LiquidGlassMode.ultra]) {
      await show(material);
      expect(pane, findsOneWidget);
      final scheme = tester.element(pane).colorScheme;
      expect(
        tester.widget<LiquidGlass>(pane).style,
        LiquidGlassStyle.tinted(scheme, scheme.primary),
      );
      expect(
        DefaultTextStyle.of(tester.element(progress)).style.color,
        scheme.onPrimary,
      );
      await show(material, highContrast: true);
      expectSolid();
    }
  });

  testWidgets('an Aurora error pill keeps a readable mark and count', (
    tester,
  ) async {
    const frameKey = ValueKey('status frame');
    const wall = Color(0xFFE7F1EA);
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        mitmModulesToAgreeProvider.overrideWith((ref) => const []),
        separateCoreProvider.overrideWith((ref) => false),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    container.read(appUpdateStateProvider.notifier).value =
        const UpdateDownloading('v0.9.4', received: 25, total: 100);
    await tester.runAsync(GlassInk.prepare);

    Future<void> show(
      LiquidGlassMode material, {
      bool highContrast = false,
    }) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(highContrast: highContrast),
                child: AeroAppearance(
                  material: material,
                  child: LiquidGlassScope(
                    enabled: material != LiquidGlassMode.none,
                    foregroundEnabled: true,
                    quality: material == LiquidGlassMode.ultra
                        ? LiquidGlassQuality.ultra
                        : LiquidGlassQuality.standard,
                    child: const Center(
                      child: RepaintBoundary(
                        key: frameKey,
                        child: SizedBox(
                          width: 180,
                          height: 80,
                          child: LiquidGlassHost(
                            enabled: true,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                LiquidGlassColorField(
                                  child: LiquidGlassColorSource(
                                    child: ColoredBox(color: wall),
                                  ),
                                ),
                                Center(
                                  child: TonalButtonTheme(
                                    glass: true,
                                    child: LiveStatusButton(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final badge = find.byType(LiveStatusButton);
    final glyph = find.descendant(
      of: badge,
      matching: find.byWidgetPredicate(
        (widget) => widget is GlyphIcon && widget.glyph == AppGlyphs.error,
      ),
    );
    final adjustment = find.descendant(
      of: badge,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is GlassInk && widget.role == GlassInkRole.actionContrast,
      ),
    );
    for (final material in [LiquidGlassMode.standard, LiquidGlassMode.ultra]) {
      await show(material);
      expect(glyph, findsOneWidget);
      final frame = find.byKey(frameKey);
      final offset = tester.getTopLeft(frame);
      final rect = tester.getRect(glyph).shift(-offset);
      final number = tester.getCenter(find.text('2')) - offset;
      final samples = await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(frame);
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData())!;
          Color pixel(Offset point) {
            final index =
                (point.dy.floor() * image.width + point.dx.floor()) * 4;
            return Color.fromARGB(
              255,
              data.getUint8(index),
              data.getUint8(index + 1),
              data.getUint8(index + 2),
            );
          }

          return (
            mark: pixel(Offset(rect.left + rect.width * 0.32, rect.center.dy)),
            markGround: pixel(Offset(rect.left - 2, rect.center.dy)),
            count: pixel(number),
            countGround: pixel(number.translate(0, -10)),
          );
        } finally {
          image.dispose();
        }
      });
      final (:mark, :markGround, :count, :countGround) = samples!;
      double contrast(Color a, Color b) {
        final one = a.computeLuminance();
        final two = b.computeLuminance();
        return (math.max(one, two) + 0.05) / (math.min(one, two) + 0.05);
      }

      expect(markGround.r, greaterThan(markGround.g));
      expect((mark.r - mark.g).abs(), lessThan(0.03));
      expect((count.r - count.g).abs(), lessThan(0.03));
      expect(contrast(mark, markGround), greaterThanOrEqualTo(4.5));
      expect(contrast(count, countGround), greaterThanOrEqualTo(4.5));
      expect(adjustment, findsOneWidget);
    }

    await show(LiquidGlassMode.ultra, highContrast: true);
    expect(adjustment, findsNothing);
    final glyphContext = tester.element(glyph);
    expect(
      IconTheme.of(glyphContext).color,
      glyphContext.colorScheme.onErrorFill,
    );
    expect(LiquidGlassScope.foregroundOf(glyphContext), isFalse);
  }, skip: !ui.ImageFilter.isShaderFilterSupported);
}
