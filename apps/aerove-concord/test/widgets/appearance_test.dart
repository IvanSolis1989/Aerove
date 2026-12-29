import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/widgets/appearance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  Future<void> pumpSurface(
    WidgetTester tester,
    LiquidGlassMode material, {
    bool highContrast = false,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(highContrast: highContrast),
          child: AeroAppearance(
            material: material,
            child: const Center(
              child: AeroSurface(
                shape: AppShape.lg,
                color: Color(0xFF202020),
                child: SizedBox(width: 120, height: 80),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('solid, frost and clear select different optical paths', (
    tester,
  ) async {
    await pumpSurface(tester, LiquidGlassMode.none);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(LiquidGlass), findsNothing);

    await pumpSurface(tester, LiquidGlassMode.standard);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byType(LiquidGlass), findsNothing);

    await pumpSurface(tester, LiquidGlassMode.ultra);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(LiquidGlass), findsOneWidget);
  });

  testWidgets('high contrast bypasses both optical paths', (tester) async {
    for (final tier in LiquidGlassMode.values) {
      await pumpSurface(tester, tier, highContrast: true);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(LiquidGlass), findsNothing);
    }
  });

  testWidgets('the default application surface displays its normal page', (
    tester,
  ) async {
    const page = Key('default-themed-page');
    const fill = Color(0xFF102030);
    await tester.pumpWidget(
      ProviderScope(
        child: PrismApp(
          theme: ThemeData(scaffoldBackgroundColor: fill),
          builder: (_, child) => AeroApplicationSurface(child: child!),
          home: Builder(
            builder: (context) => ColoredBox(
              key: page,
              color: Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<ColoredBox>(find.byKey(page)).color, fill);
    expect(
      tester.getSize(find.byKey(page)),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
    expect(find.byType(SeededAuroraWallpaper), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
