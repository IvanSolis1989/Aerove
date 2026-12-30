import 'dart:ui' show ImageFilter;

import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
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
            child: LiquidGlassScope(
              enabled: material != LiquidGlassMode.none,
              quality: material == LiquidGlassMode.ultra
                  ? LiquidGlassQuality.ultra
                  : LiquidGlassQuality.standard,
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
      ),
    );
  }

  testWidgets('opaque surfaces and both Prism materials keep the card shape', (
    tester,
  ) async {
    await pumpSurface(tester, LiquidGlassMode.none);
    expect(find.byType(LiquidGlass), findsNothing);
    final card = find.byType(AeroSurface);
    expect(tester.getSize(card), const Size(120, 80));

    for (final material in [LiquidGlassMode.standard, LiquidGlassMode.ultra]) {
      await pumpSurface(tester, material);
      final pane = tester.widget<LiquidGlass>(find.byType(LiquidGlass));
      expect((pane.clipper! as ShapeBorderClipper).shape, AppShape.lg);
      expect(tester.getSize(card), const Size(120, 80));
    }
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
          surfaceBuilder: (child) => AeroApplicationSurface(child: child),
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

  testWidgets('Aurora foreground and glass share the global backdrop', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const page = Key('appearance-page');
    final baseTheme = ThemeData(brightness: Brightness.dark);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PrismApp(
          theme: baseTheme,
          surfaceBuilder: (child) => AeroApplicationSurface(child: child),
          onGenerateRoute: (settings) => HomeRoute<void>(
            settings: settings,
            builder: (_) => const SizedBox.expand(key: page),
          ),
        ),
      ),
    );
    final pageElement = tester.element(find.byKey(page));
    final settings = container.read(themeSettingProvider.notifier);
    settings.update((value) => value.copyWith(auroraEnabled: true));
    await tester.pumpAndSettle();
    final host = find.byType(LiquidGlassHost);
    final aurora = find.byType(SeededAuroraWallpaper);
    expect(host, findsOneWidget);
    expect(tester.widget<LiquidGlassHost>(host).wallpaperOnly, isTrue);
    expect(tester.widget<LiquidGlassHost>(host).enabled, isTrue);
    expect(
      find.descendant(of: host, matching: find.byType(Navigator)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: host, matching: find.byType(BannerHost)),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: aurora, matching: find.byType(LiquidGlassColorField)),
      findsOneWidget,
    );
    expect(LiquidGlassScope.of(pageElement), isFalse);
    expect(LiquidGlassScope.foregroundOf(pageElement), isTrue);
    expect(Theme.of(pageElement).colorScheme, same(baseTheme.colorScheme));

    settings.update(
      (value) => value.copyWith(liquidGlass: LiquidGlassMode.ultra),
    );
    await tester.pumpAndSettle();
    expect(LiquidGlassScope.of(pageElement), isTrue);
    expect(
      LiquidGlassScope.qualityOf(pageElement),
      ImageFilter.isShaderFilterSupported
          ? LiquidGlassQuality.ultra
          : LiquidGlassQuality.standard,
    );
    expect(
      container.read(themeSettingProvider).liquidGlass,
      LiquidGlassMode.ultra,
    );
    expect(LiquidGlassScope.foregroundOf(pageElement), isTrue);

    settings.update(
      (value) => value.copyWith(
        liquidGlass: LiquidGlassMode.standard,
        auroraEnabled: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.element(find.byKey(page)), same(pageElement));
    expect(LiquidGlassScope.of(pageElement), isTrue);
    expect(
      LiquidGlassScope.qualityOf(pageElement),
      LiquidGlassQuality.standard,
    );
    expect(LiquidGlassScope.foregroundOf(pageElement), isFalse);
    expect(aurora, findsNothing);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          highContrast: true,
        );
    settings.update((value) => value.copyWith(auroraEnabled: true));
    await tester.pumpAndSettle();
    expect(aurora, findsNothing);
    expect(tester.widget<LiquidGlassHost>(host).enabled, isFalse);
    expect(LiquidGlassScope.of(pageElement), isFalse);
    expect(LiquidGlassScope.foregroundOf(pageElement), isFalse);
    expect(
      Theme.of(pageElement).scaffoldBackgroundColor,
      baseTheme.scaffoldBackgroundColor,
    );

    settings.update((value) => value.copyWith(pureBlack: true));
    await tester.pumpAndSettle();
    expect(Theme.of(pageElement).scaffoldBackgroundColor, Colors.black);
    expect(LiquidGlassScope.foregroundOf(pageElement), isFalse);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpAndSettle();
    expect(tester.widget<SeededAuroraWallpaper>(aurora).pureBlack, isTrue);
    expect(Theme.of(pageElement).colorScheme, same(baseTheme.colorScheme));
    expect(LiquidGlassScope.foregroundOf(pageElement), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only the active wallpaper moves while its display is visible', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PrismApp(
          surfaceBuilder: (child) => AeroApplicationSurface(child: child),
          onGenerateRoute: (settings) => HomeRoute<void>(
            settings: settings,
            builder: (_) => const LiquidGlassBackdrop(),
          ),
        ),
      ),
    );
    final settings = container.read(themeSettingProvider.notifier);
    settings.update((value) => value.copyWith(auroraEnabled: true));
    await tester.pump();
    final outgoing = tester.element(find.byType(SeededAuroraWallpaper));
    expect(TickerMode.valuesOf(outgoing).enabled, isTrue);
    final first = LiquidGlassDebug.lastInkCapture!;
    expect(first.sourceCaptures, 1);
    expect(first.fallbackCaptures, 0);
    await tester.pump(const Duration(milliseconds: 120));
    expect(LiquidGlassDebug.lastInkCapture!.generation, first.generation);

    settings.update(
      (value) => value.copyWith(auroraSeed: value.auroraSeed + 1),
    );
    await tester.pump();
    final active = tester
        .elementList(find.byType(SeededAuroraWallpaper))
        .singleWhere((element) => element != outgoing);
    expect(TickerMode.valuesOf(outgoing).enabled, isFalse);
    expect(TickerMode.valuesOf(active).enabled, isTrue);

    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SeededAuroraWallpaper), findsOneWidget);
    expect(LiquidGlassDebug.lastInkCapture!.sourceCaptures, 2);
    final host = find.byType(LiquidGlassHost);
    final screens = container.read(screensSeenProvider.notifier);
    screens.value = false;
    await tester.pump();
    expect(find.byType(SeededAuroraWallpaper), findsNothing);
    expect(TickerMode.valuesOf(active).enabled, isFalse);
    expect(tester.widget<LiquidGlassHost>(host).enabled, isFalse);

    screens.value = true;
    await tester.pump();
    expect(tester.element(find.byType(SeededAuroraWallpaper)), same(active));
    expect(TickerMode.valuesOf(active).enabled, isTrue);
    expect(tester.widget<LiquidGlassHost>(host).enabled, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
