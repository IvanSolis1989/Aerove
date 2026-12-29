import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/database.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/views/theme.dart';
import 'package:aerove_concord/views/theme_preview.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

  Future<void> pumpThemeView(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ThemeView()),
      ),
    );
    await tester.pumpAndSettle();
  }

  ThemeProps readTheme() => container.read(themeSettingProvider);

  group('surface material and wallpaper', () {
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

      await tester.tap(choice('Soft frost'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.standard);

      await tester.tap(find.text('Living Aurora'));
      await tester.pumpAndSettle();
      expect(readTheme().auroraEnabled, isTrue);
      expect(readTheme().liquidGlass, LiquidGlassMode.standard);

      final seed = readTheme().auroraSeed;
      await tester.tap(find.text('New wallpaper'));
      await tester.pumpAndSettle();
      expect(readTheme().auroraSeed, isNot(seed));

      await tester.tap(choice('Clear shimmer'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.ultra);
      expect(readTheme().auroraEnabled, isTrue);

      await tester.tap(find.text('Classic solid'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.ultra);
      expect(readTheme().auroraEnabled, isFalse);

      await tester.tap(choice('Plain solid'));
      await tester.pumpAndSettle();
      expect(readTheme().liquidGlass, LiquidGlassMode.none);
    });
  });
}
