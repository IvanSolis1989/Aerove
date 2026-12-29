import 'dart:ui' as ui;

import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/database.dart';
import 'package:aerove_concord/providers/state.dart'
    show genColorSchemeProvider;
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/views/theme.dart';
import 'package:aerove_concord/views/theme_preview.dart';
import 'package:aerove_concord/widgets/widgets.dart' show Palette;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1400, 2400);
  });

  tearDown(() => container.dispose());

  Future<void> pumpThemeView(
    WidgetTester tester, {
    bool highContrast = false,
    bool glass = false,
  }) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(highContrast: highContrast),
              child: LiquidGlassScope(enabled: glass, child: const ThemeView()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  ThemeProps readTheme() => container.read(themeSettingProvider);

  Finder livePreview(Finder widgets) =>
      find.descendant(of: find.byType(ThemeLivePreview), matching: widgets);

  final sketchInk = find.byWidgetPredicate(
    (widget) => widget is GlassInk && widget.child is CustomPaint,
  );

  group('surface material and wallpaper', () {
    testWidgets('thumbnail controls follow their light and dark wallpaper', (
      tester,
    ) async {
      const red = 0xFFFF0000;
      const blue = 0xFF0000FF;
      final setting = container.read(themeSettingProvider.notifier);
      setting.update(
        (theme) => theme.copyWith(auroraEnabled: true, auroraColors: [red]),
      );
      await pumpThemeView(tester);

      Finder preview(String label) {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(DecorationListItem),
        );
        return find.descendant(of: row, matching: find.byType(MiniScreen));
      }

      Color selectedInk(String label) => tester
          .widget<GlyphIcon>(
            find.descendant(
              of: preview(label),
              matching: find.byWidgetPredicate(
                (widget) => widget is GlyphIcon && widget.fill == 1,
              ),
            ),
          )
          .color!;

      final redLight = selectedInk('Light');
      final redDark = selectedInk('Dark');
      expect(redLight.r, greaterThan(redLight.b));
      expect(redDark.r, greaterThan(redDark.b));

      setting.update((theme) => theme.copyWith(auroraColors: [blue]));
      await tester.pumpAndSettle();
      final blueLight = selectedInk('Light');
      final blueDark = selectedInk('Dark');
      expect(blueLight.b, greaterThan(blueLight.r));
      expect(blueDark.b, greaterThan(blueDark.r));
      expect(
        blueDark.computeLuminance(),
        greaterThan(blueLight.computeLuminance()),
      );

      await pumpThemeView(tester, highContrast: true);
      final highContrastInk = selectedInk('Light');
      setting.update((theme) => theme.copyWith(auroraColors: [red]));
      await tester.pumpAndSettle();
      expect(selectedInk('Light'), highContrastInk);

      setting.update((theme) => theme.copyWith(auroraEnabled: false));
      await tester.pumpAndSettle();
      expect(
        selectedInk('Light'),
        tester.widget<MiniScreen>(preview('Light')).colorScheme.primary,
      );
    });

    testWidgets('the font picker row uses the shared glass card', (
      tester,
    ) async {
      container
          .read(themeSettingProvider.notifier)
          .update((theme) => theme.copyWith(fontFamily: 'Microsoft YaHei'));
      await pumpThemeView(tester, glass: true);
      final fontPicker = find.ancestor(
        of: find.text('Microsoft YaHei'),
        matching: find.byType(Card),
      );
      expect(fontPicker, findsOneWidget);
      final surface = tester.widget<PressSurface>(
        find.descendant(of: fontPicker, matching: find.byType(PressSurface)),
      );
      expect(surface.glassStyle, isNotNull);
    });

    testWidgets('high contrast previews solid and keeps the saved look', (
      tester,
    ) async {
      container
          .read(themeSettingProvider.notifier)
          .update(
            (theme) => theme.copyWith(
              liquidGlass: LiquidGlassMode.ultra,
              auroraEnabled: true,
              themeMode: ThemeMode.dark,
              pureBlack: true,
            ),
          );
      await pumpThemeView(tester, highContrast: true);
      final phone = tester.widget<MiniScreen>(
        livePreview(find.byType(MiniScreen)),
      );
      expect(phone.colorScheme.surface, Colors.black);
      expect(livePreview(find.byType(LiquidGlass)), findsNothing);
      expect(livePreview(find.byType(SeededAuroraWallpaper)), findsNothing);
      expect(sketchInk, findsNothing);
      expect(find.text('Theme color'), findsNothing);
      expect(find.byTooltip('Edit wallpaper color 1'), findsOneWidget);
      expect(readTheme().liquidGlass, LiquidGlassMode.ultra);
      expect(readTheme().auroraEnabled, isTrue);

      await tester.tap(find.text('Classic solid'));
      await tester.pumpAndSettle();
      final classic = container.read(genColorSchemeProvider(Brightness.dark));
      expect(classic.surface, Colors.black);
      expect(
        tester
            .widget<MiniScreen>(livePreview(find.byType(MiniScreen)))
            .colorScheme,
        same(classic),
      );
      for (final label in ['Dark', 'Pure black']) {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(DecorationListItem),
        );
        final preview = tester.widget<MiniScreen>(
          find.descendant(of: row, matching: find.byType(MiniScreen)),
        );
        final expected = label == 'Dark'
            ? classic
            : container.read(
                genColorSchemeProvider(Brightness.dark, pureBlack: true),
              );
        expect(preview.colorScheme, same(expected));
      }
    });

    testWidgets('hides and restores the saved classic colors with Aurora', (
      tester,
    ) async {
      const classicColor = 0xFFE42E46;
      const wallpaperColor = 0xFF1857A2;
      const editedColor = 0xFFFFFFFF;
      container
          .read(themeSettingProvider.notifier)
          .update(
            (theme) => theme.copyWith(
              primaryColor: classicColor,
              primaryColors: [classicColor],
              colorStyle: ColorStyle.soft,
              auroraColors: [wallpaperColor],
            ),
          );
      await pumpThemeView(tester);
      final phone = livePreview(find.byType(MiniScreen));
      final classic = tester.widget<MiniScreen>(phone).colorScheme;
      expect(find.text('Theme color'), findsOneWidget);
      expect(find.text('Color style'), findsOneWidget);
      expect(livePreview(find.text('Soft')), findsOneWidget);

      await tester.tap(find.text('Living Aurora'));
      await tester.pumpAndSettle();
      expect(readTheme().auroraEnabled, isTrue);
      expect(find.text('Theme color'), findsNothing);
      expect(find.text('Color style'), findsNothing);
      expect(livePreview(find.text('Soft')), findsNothing);
      expect(tester.widget<MiniScreen>(phone).colorScheme, isNot(classic));
      expect(readTheme().primaryColor, classicColor);
      expect(readTheme().primaryColors, [classicColor]);
      expect(readTheme().colorStyle, ColorStyle.soft);

      final color = find.byTooltip('Edit wallpaper color 1');
      expect(color, findsOneWidget);
      final swatch = find.descendant(
        of: color,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is ShapeDecoration &&
              (widget.decoration as ShapeDecoration).color ==
                  const Color(wallpaperColor),
        ),
      );
      expect(swatch, findsOneWidget);

      await tester.tap(color);
      await tester.pumpAndSettle();
      final palette = tester.getRect(
        find.descendant(
          of: find.byType(Palette),
          matching: find.byType(AspectRatio),
        ),
      );
      await tester.tapAt(
        palette.topLeft + Offset(palette.width * 0.02, palette.height * 0.02),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Confirm'));
      await tester.pumpAndSettle();
      expect(readTheme().auroraColors, [editedColor]);

      await tester.tap(find.text('Classic solid'));
      await tester.pumpAndSettle();
      expect(find.text('Theme color'), findsOneWidget);
      expect(find.text('Color style'), findsOneWidget);
      expect(livePreview(find.text('Soft')), findsOneWidget);
      expect(tester.widget<MiniScreen>(phone).colorScheme, classic);
      expect(readTheme().auroraColors, [editedColor]);
      expect(readTheme().primaryColor, classicColor);
      expect(readTheme().primaryColors, [classicColor]);
      expect(readTheme().colorStyle, ColorStyle.soft);
      expect(color, findsNothing);
    });

    testWidgets('changes the material and wallpaper independently', (
      tester,
    ) async {
      await pumpThemeView(tester);
      final group = find.ancestor(
        of: find.text('Surface material'),
        matching: find.byType(PreviewChoiceGroup<LiquidGlassMode>),
      );
      Finder choice(String label) =>
          find.descendant(of: group, matching: find.text(label)).last;

      expect(readTheme().liquidGlass, LiquidGlassMode.none);
      expect(readTheme().auroraEnabled, isFalse);
      final pane = livePreview(find.byType(LiquidGlass));
      final wallpaper = livePreview(find.byType(SeededAuroraWallpaper));
      expect(pane, findsNothing);
      expect(wallpaper, findsNothing);

      await tester.tap(choice('Soft frost'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.standard);
      expect(
        LiquidGlassScope.qualityOf(tester.element(pane)),
        LiquidGlassQuality.standard,
      );
      expect(wallpaper, findsNothing);

      await tester.tap(find.text('Living Aurora'));
      await tester.pumpAndSettle();
      expect(readTheme().auroraEnabled, isTrue);
      expect(readTheme().liquidGlass, LiquidGlassMode.standard);
      expect(wallpaper, findsOneWidget);
      expect(
        sketchInk,
        ui.ImageFilter.isShaderFilterSupported ? findsOneWidget : findsNothing,
      );
      if (ui.ImageFilter.isShaderFilterSupported) {
        final silhouette = find.descendant(
          of: sketchInk,
          matching: find.byType(CustomPaint),
        );
        expect(
          silhouette,
          paints..something((method, arguments) {
            if (method != #drawCircle) return false;
            final paint = arguments.last as Paint;
            return paint.blendMode == BlendMode.dstOver &&
                (paint.color.a - 0.1).abs() < 0.001;
          }),
        );
      }

      final seed = readTheme().auroraSeed;
      await tester.tap(find.text('New wallpaper'));
      await tester.pumpAndSettle();
      expect(readTheme().auroraSeed, isNot(seed));

      await tester.tap(choice('Clear shimmer'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.ultra);
      expect(readTheme().auroraEnabled, isTrue);
      expect(
        LiquidGlassScope.qualityOf(tester.element(pane)),
        ui.ImageFilter.isShaderFilterSupported
            ? LiquidGlassQuality.ultra
            : LiquidGlassQuality.standard,
      );
      expect(
        find.text('Displays as Soft frost on this device.'),
        ui.ImageFilter.isShaderFilterSupported ? findsNothing : findsOneWidget,
      );
      expect(wallpaper, findsOneWidget);

      await tester.tap(find.text('Classic solid'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.ultra);
      expect(readTheme().auroraEnabled, isFalse);

      await tester.tap(choice('Plain solid'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.none);
      expect(pane, findsNothing);
    });
  });
}
