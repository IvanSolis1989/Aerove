import 'dart:ui' as ui;

import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/database.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/views/theme.dart';
import 'package:aerove_concord/views/theme_preview.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  group('surface material and wallpaper', () {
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
            ),
          );
      await pumpThemeView(tester, highContrast: true);
      expect(livePreview(find.byType(LiquidGlass)), findsNothing);
      expect(livePreview(find.byType(SeededAuroraWallpaper)), findsNothing);
      expect(readTheme().liquidGlass, LiquidGlassMode.ultra);
      expect(readTheme().auroraEnabled, isTrue);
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
