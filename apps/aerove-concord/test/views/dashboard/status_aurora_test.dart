import 'dart:ui' as ui;

import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/views/dashboard/widgets/card.dart';
import 'package:aerove_concord/views/dashboard/widgets/current_outbound_toggle.dart';
import 'package:aerove_concord/views/dashboard/widgets/status_backdrop.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  testWidgets('the quality chip keeps its status fill and readable ink', (
    tester,
  ) async {
    if (ui.ImageFilter.isShaderFilterSupported) {
      await tester.runAsync(GlassInk.prepare);
    }
    const good = '优';
    const badge = Key('quality badge');
    for (final (aurora, glass, highContrast, style) in [
      (true, false, false, ColorStyle.monochrome),
      (false, true, false, ColorStyle.vivid),
      (true, false, true, ColorStyle.monochrome),
    ]) {
      final colors = seededColorScheme(
        seedColor: const Color(0xFFF44847),
        brightness: Brightness.light,
        style: style,
      );
      await tester.pumpWidget(
        HostApp(
          theme: ThemeData(colorScheme: colors),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(highContrast: highContrast),
              child: LiquidGlassScope(
                enabled: glass,
                foregroundEnabled: aurora,
                child: const Center(
                  child: DashboardChip(
                    key: badge,
                    label: good,
                    tone: DashboardChipTone.ok,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byKey(badge),
          matching: find.byType(Container),
        ),
      );
      final fill = (container.decoration! as ShapeDecoration).color!;
      expect(fill, colors.successFill.withValues(alpha: glass ? 0.24 : 1));
      final text = tester.widget<Text>(find.text(good));
      expect(text, isNot(isA<GlassText>()));
      expect(
        find.byType(GlassInk),
        aurora && !highContrast ? findsOneWidget : findsNothing,
      );
      final backdrop = SurfaceLevel.card.colorOf(colors);
      final background =
          Color.alphaBlend(fill, backdrop).computeLuminance() + 0.05;
      final foreground = text.style!.color!.computeLuminance() + 0.05;
      final contrast = background > foreground
          ? background / foreground
          : foreground / background;
      expect(contrast, greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('semantic glass chips remain legible over the local aurora', (
    tester,
  ) async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    await tester.runAsync(GlassInk.prepare);
    const frame = Key('semantic glass');
    const labels = {
      DashboardChipTone.ok: 'Good',
      DashboardChipTone.warn: 'Fair',
      DashboardChipTone.error: 'Risk',
    };
    final scheme = seededColorScheme(
      seedColor: const Color(0xFF808080),
      brightness: Brightness.dark,
      style: ColorStyle.monochrome,
    );
    await tester.pumpWidget(
      HostApp(
        theme: ThemeData(colorScheme: scheme),
        home: Center(
          child: RepaintBoundary(
            key: frame,
            child: SizedBox(
              width: 200,
              height: 160,
              child: LiquidGlassScope(
                enabled: true,
                foregroundEnabled: true,
                child: LiquidGlassHost(
                  enabled: true,
                  wallpaperOnly: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const LiquidGlassColorField(
                        child: LiquidGlassColorSource(
                          child: ColoredBox(color: Color(0xFF376450)),
                        ),
                      ),
                      Center(
                        child: AeroSurface(
                          shape: AppShape.lg,
                          color: SurfaceLevel.card.colorOf(scheme),
                          child: SizedBox(
                            width: 160,
                            height: 120,
                            child: Column(
                              spacing: 6,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final entry in labels.entries)
                                  DashboardChip(
                                    key: ValueKey(entry.key),
                                    label: entry.value,
                                    tone: entry.key,
                                  ),
                              ],
                            ),
                          ),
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
    );
    await tester.pumpAndSettle();
    final rendered = find.byKey(frame);
    final origin = tester.getTopLeft(rendered);
    final bounds = {
      for (final tone in labels.keys)
        tone: tester.getRect(find.byKey(ValueKey(tone))).shift(-origin),
    };
    expect(find.byType(GlassInk), findsNWidgets(labels.length));
    for (final ink in tester.widgetList<GlassInk>(find.byType(GlassInk))) {
      expect(ink.role, GlassInkRole.action);
    }
    final ratios = await tester.runAsync(() async {
      final image = await tester
          .renderObject<RenderRepaintBoundary>(rendered)
          .toImage(pixelRatio: 2);
      try {
        final pixels = (await image.toByteData())!;
        Color at(int x, int y) {
          final byte = (y * image.width + x) * 4;
          return Color.fromARGB(
            255,
            pixels.getUint8(byte),
            pixels.getUint8(byte + 1),
            pixels.getUint8(byte + 2),
          );
        }

        return bounds.map((tone, rect) {
          final fill =
              at(
                (rect.left * 2).round() + 14,
                (rect.center.dy * 2).round(),
              ).computeLuminance() +
              0.05;
          var strongest = 1.0;
          var colored = false;
          for (
            var y = (rect.top * 2).round() + 8;
            y < (rect.bottom * 2).round() - 8;
            y++
          ) {
            for (
              var x = (rect.left * 2).round() + 20;
              x < (rect.right * 2).round() - 20;
              x++
            ) {
              final ink = at(x, y);
              final text = ink.computeLuminance() + 0.05;
              final contrast = text > fill ? text / fill : fill / text;
              if (contrast > strongest) {
                strongest = contrast;
                colored = ink.r != ink.g || ink.r != ink.b;
              }
            }
          }
          return MapEntry(tone, (contrast: strongest, colored: colored));
        });
      } finally {
        image.dispose();
      }
    });
    for (final entry in ratios!.entries) {
      expect(
        entry.value.contrast,
        greaterThanOrEqualTo(4.5),
        reason: entry.key.name,
      );
      expect(entry.value.colored, isTrue, reason: entry.key.name);
    }
  });

  testWidgets('status decoration stays translucent after starting in aurora', (
    tester,
  ) async {
    const accent = Color(0xFFAA1655);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: accent),
    );
    Future<void> pump({required bool aurora, required bool running}) async {
      await tester.pumpWidget(
        HostApp(
          theme: theme,
          home: LiquidGlassScope(
            enabled: false,
            foregroundEnabled: aurora,
            child: Center(
              child: SizedBox(
                width: 320,
                height: 160,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CookieBackdrop(running: running, size: 220, end: 0, top: 0),
                    GlowBackdrop(
                      running: running,
                      centerFromEnd: 36,
                      buttonSize: 80,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Color cookieColor() =>
        tester.widget<ShapeBadge>(find.byType(ShapeBadge)).color;
    await pump(aurora: false, running: true);
    expect(cookieColor().a, 1);
    expect(find.byType(GlassInk), findsNothing);

    await pump(aurora: true, running: false);
    final restOpacity = cookieColor().a;
    await pump(aurora: true, running: true);
    expect(cookieColor().a, inExclusiveRange(restOpacity, 1));
    expect(find.byType(GlassInk), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the opaque start faces sample aurora independently of their marks',
    (tester) async {
      Future<void> pump({required bool aurora, required bool running}) async {
        await tester.pumpWidget(
          TestApp(
            locale: const Locale('en'),
            wrapInProviderScope: true,
            includeNavigatorKey: false,
            child: LiquidGlassScope(
              enabled: false,
              foregroundEnabled: aurora,
              child: Row(
                children: [
                  OutboundStartToggle(
                    size: 88,
                    running: running,
                    suspended: false,
                  ),
                  BloomStartToggle(
                    size: 88,
                    running: running,
                    suspended: false,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder fillsIn(Type type) => find.descendant(
        of: find.byType(type),
        matching: find.byType(GlassControlFill),
      );

      final supported = ui.ImageFilter.isShaderFilterSupported;
      await pump(aurora: false, running: false);
      expect(find.byType(GlassControlFill), findsNothing);
      expect(find.byTooltip('Start'), findsNWidgets(2));

      await pump(aurora: true, running: false);
      expect(fillsIn(OutboundStartToggle), findsNWidgets(supported ? 1 : 0));
      expect(fillsIn(BloomStartToggle), findsNWidgets(supported ? 1 : 0));
      await pump(aurora: true, running: true);
      expect(fillsIn(BloomStartToggle), findsNWidgets(supported ? 2 : 0));
      expect(find.byTooltip('Stop'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}
