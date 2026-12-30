import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/widgets/network_controls.dart';
import 'package:aerove_concord/views/dashboard/widgets/outbound_mode.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/core_mocks.dart';
import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

import 'package:prism_ui/prism_ui.dart';

import '../../helpers/host_scaffold.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileProvider.overrideWithValue(Profile.normal(label: 'p')),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double width = 360,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: MediaQuery.withClampedTextScaling(
                  minScaleFactor: textScale,
                  maxScaleFactor: textScale,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder buttonOf(Mode mode) => find
      .ancestor(of: find.text(mode.label), matching: find.byType(PressRegion))
      .first;

  ShapeDecoration decorationOf(WidgetTester tester, Mode mode) {
    final container = find
        .ancestor(of: buttonOf(mode), matching: find.byType(Container))
        .first;
    return tester.widget<Container>(container).decoration! as ShapeDecoration;
  }

  double startRadiusOf(WidgetTester tester, Mode mode) {
    final shape = decorationOf(tester, mode).shape as RoundedSuperellipseBorder;
    return (shape.borderRadius as BorderRadius).topLeft.x;
  }

  testWidgets(
    'VPN label stays readable across the dashboard materials',
    (tester) async {
      await tester.runAsync(GlassInk.prepare);
      final fixture = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(coreMocks().controller),
          profilesProvider.overrideWith(TestProfiles.new),
        ],
      );
      globalState.container = fixture;
      addTearDown(fixture.dispose);
      const frameKey = ValueKey('network contrast frame');
      const vpnKey = ValueKey('dashboard-control-vpnButton');
      const screenRatio = 2.625;
      tester.view.devicePixelRatio = screenRatio;
      tester.view.physicalSize = const Size(1080, 2400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final ratios = <String, double>{};
      final label = find.text('VPN');
      final control = find.byKey(vpnKey);
      final surface = find.descendant(
        of: control,
        matching: find.byType(PressSurface),
      );

      Future<double> measure() async {
        final frame = find.byKey(frameKey);
        final origin = tester.getTopLeft(frame);
        final center = tester.getCenter(label) - origin;
        final ground =
            tester.getRect(label).topRight - origin + const Offset(6, 8);
        return (await tester.runAsync(() async {
          final image = await tester
              .renderObject<RenderRepaintBoundary>(frame)
              .toImage(pixelRatio: screenRatio);
          try {
            final data = (await image.toByteData())!;
            double luminance(Offset point) {
              final x = (point.dx * screenRatio).floor();
              final y = (point.dy * screenRatio).floor();
              final index = (y * image.width + x) * 4;
              return Color.fromARGB(
                255,
                data.getUint8(index),
                data.getUint8(index + 1),
                data.getUint8(index + 2),
              ).computeLuminance();
            }

            final ink = luminance(center);
            final fill = luminance(ground);
            return (math.max(ink, fill) + 0.05) / (math.min(ink, fill) + 0.05);
          } finally {
            image.dispose();
          }
        }))!;
      }

      for (final brightness in Brightness.values) {
        for (final (aurora, palette, monochrome) in [
          (false, 'classic', null),
          (true, 'aurora', null),
          if (brightness == Brightness.dark) ...[
            (true, 'aurora-white', Colors.white),
            (true, 'aurora-black', Colors.black),
          ],
        ]) {
          for (final material in LiquidGlassMode.values) {
            final tag = '${brightness.name}/$palette/${material.name}';
            final theme = ThemeData(
              colorScheme: seededColorScheme(
                seedColor: Color(
                  aurora ? 0xff808080 : defaultThemeProps.primaryColor!,
                ),
                style: aurora
                    ? ColorStyle.monochrome
                    : defaultThemeProps.colorStyle,
                brightness: brightness,
              ),
            );
            final glass = material != LiquidGlassMode.none;
            fixture
                .read(vpnSettingProvider.notifier)
                .update((setting) => setting.copyWith(enable: false));
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: fixture,
                child: TestApp(
                  theme: theme,
                  darkTheme: theme,
                  themeMode: brightness == Brightness.dark
                      ? ThemeMode.dark
                      : ThemeMode.light,
                  child: RepaintBoundary(
                    key: frameKey,
                    child: AeroAppearance(
                      material: material,
                      child: LiquidGlassScope(
                        enabled: glass,
                        foregroundEnabled: aurora,
                        quality: material == LiquidGlassMode.ultra
                            ? LiquidGlassQuality.ultra
                            : LiquidGlassQuality.standard,
                        child: LiquidGlassHost(
                          enabled: aurora || glass,
                          wallpaperOnly: true,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              LiquidGlassColorField(
                                child: ColoredBox(
                                  color: theme.scaffoldBackgroundColor,
                                  child: aurora
                                      ? SeededAuroraWallpaper(
                                          colors: monochrome == null
                                              ? [
                                                  for (final color
                                                      in defaultThemeProps
                                                          .auroraColors)
                                                    Color(color),
                                                ]
                                              : [monochrome],
                                          seed: monochrome == null
                                              ? defaultThemeProps.auroraSeed
                                              : 21,
                                          brightness: brightness,
                                          pureBlack:
                                              defaultThemeProps.pureBlack,
                                          motion: false,
                                        )
                                      : null,
                                ),
                              ),
                              const Positioned(
                                top: 304,
                                left: 16,
                                right: 16,
                                child: DashboardNetworkControls(
                                  members: {
                                    DashboardWidget.outboundMode,
                                    DashboardWidget.vpnButton,
                                    DashboardWidget.intranetIp,
                                  },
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
            ratios['$tag/rest'] = await measure();
            await tester.tap(control);
            await tester.pumpAndSettle();
            expect(fixture.read(vpnSettingProvider).enable, isTrue);
            ratios['$tag/selected'] = await measure();
            final held = await tester.startGesture(tester.getCenter(control));
            for (var frame = 0; frame < 11; frame++) {
              await tester.pump(const Duration(milliseconds: 32));
            }
            final renderedSurface = tester.widget<CardSurface>(
              find.descendant(of: surface, matching: find.byType(CardSurface)),
            );
            expect(renderedSurface.sparkles?.isEmpty, isFalse);
            ratios['$tag/ripple'] = await measure();
            await tester.pumpAndSettle();
            expect(
              tester.widget<PressSurface>(surface).statesController!.value,
              contains(WidgetState.pressed),
            );
            ratios['$tag/pressed'] = await measure();
            await held.cancel();
            await tester.pumpAndSettle();
            expect(fixture.read(vpnSettingProvider).enable, isTrue);
          }
        }
      }
      expect(
        ratios.entries.where((entry) => entry.value <= 4.5),
        isEmpty,
        reason: ratios.toString(),
      );
    },
    skip: !ui.ImageFilter.isShaderFilterSupported,
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('the dashboard capsule cycles modes and opens direct selection', (
    tester,
  ) async {
    await pump(
      tester,
      const DashboardNetworkControls(members: {DashboardWidget.outboundMode}),
    );
    final mode = find.byKey(const ValueKey('dashboard-control-outboundMode'));
    for (final expected in [Mode.global, Mode.direct, Mode.rule]) {
      await tester.tap(mode);
      await tester.pumpAndSettle();
      expect(container.read(patchClashConfigProvider).mode, expected);
    }

    await tester.longPress(mode);
    await tester.pumpAndSettle();
    await tester.tap(find.text(Mode.direct.label));
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).mode, Mode.direct);
  });

  testWidgets('a glass capsule releases its press when editing disables it', (
    tester,
  ) async {
    Widget capsule({required bool enabled}) => LiquidGlassScope(
      enabled: true,
      child: DashboardNetworkControls(
        members: const {DashboardWidget.vpnButton},
        enabled: enabled,
      ),
    );
    final vpn = find.byKey(const ValueKey('dashboard-control-vpnButton'));
    final pane = find.descendant(of: vpn, matching: find.byType(LiquidGlass));
    final selected = container.read(vpnSettingProvider).enable;
    await pump(tester, capsule(enabled: true));

    final press = await tester.startGesture(tester.getCenter(vpn));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.widget<LiquidGlass>(pane).pressed, isTrue);

    await pump(tester, capsule(enabled: false));
    expect(tester.widget<LiquidGlass>(pane).pressed, isFalse);
    await press.up();
    await tester.pumpAndSettle();
    expect(container.read(vpnSettingProvider).enable, selected);

    await pump(tester, capsule(enabled: true));
    await tester.tap(vpn);
    await tester.pumpAndSettle();
    expect(container.read(vpnSettingProvider).enable, !selected);
    expect(tester.widget<LiquidGlass>(pane).pressed, isFalse);
  });

  testWidgets(
    'the solid VPN selection uses local fill and stays selected to semantics',
    (tester) async {
      const key = ValueKey('dashboard-control-vpnButton');
      final vpn = find.byKey(key);
      final fill = find.descendant(
        of: vpn,
        matching: find.byType(GlassControlFill),
      );
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        const LiquidGlassScope(
          enabled: false,
          foregroundEnabled: true,
          child: DashboardNetworkControls(members: {DashboardWidget.vpnButton}),
        ),
      );
      await tester.pumpAndSettle();
      final supported = ui.ImageFilter.isShaderFilterSupported;
      expect(container.read(vpnSettingProvider).enable, isTrue);
      expect(fill, findsNWidgets(supported ? 1 : 0));
      if (supported) {
        final control = tester.widget<GlassControlFill>(fill);
        expect(
          control.mark,
          Theme.of(tester.element(vpn)).colorScheme.onPrimary,
        );
      }
      expect(
        tester.getSemantics(vpn).flagsCollection.isToggled,
        ui.Tristate.isTrue,
      );

      await tester.tap(vpn);
      await tester.pumpAndSettle();
      expect(container.read(vpnSettingProvider).enable, isFalse);
      expect(fill, findsNothing);
      expect(
        tester.getSemantics(vpn).flagsCollection.isToggled,
        ui.Tristate.isFalse,
      );
      semantics.dispose();
    },
  );

  testWidgets('the card shows every mode with its own glyph', (tester) async {
    await pump(tester, const OutboundModeCard());

    for (final (mode, glyph) in [
      (Mode.rule, AppGlyphs.rules),
      (Mode.global, AppGlyphs.proxies),
      (Mode.direct, AppGlyphs.target),
    ]) {
      expect(
        find.descendant(of: buttonOf(mode), matching: find.byGlyph(glyph)),
        findsOneWidget,
      );
    }
  });

  testWidgets('tapping a mode selects it and turns it into the pill', (
    tester,
  ) async {
    await pump(tester, const OutboundModeCard());
    final colorScheme = Theme.of(
      tester.element(find.byType(OutboundModeCard)),
    ).colorScheme;
    expect(decorationOf(tester, Mode.rule).color, colorScheme.primary);
    final innerRadius = startRadiusOf(tester, Mode.direct);

    await tester.tap(buttonOf(Mode.direct));
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).mode, Mode.direct);
    expect(decorationOf(tester, Mode.direct).color, colorScheme.primary);
    expect(decorationOf(tester, Mode.rule).color, isNot(colorScheme.primary));
    expect(startRadiusOf(tester, Mode.direct), greaterThan(innerRadius));
  });

  testWidgets('the modes keep their fills with glass on', (tester) async {
    await pump(
      tester,
      const LiquidGlassScope(enabled: true, child: OutboundModeCard()),
    );
    final colorScheme = Theme.of(
      tester.element(find.byType(OutboundModeCard)),
    ).colorScheme;

    final pane = find.byType(LiquidGlass);
    expect(pane, findsOneWidget);
    expect(
      find.descendant(of: pane, matching: buttonOf(Mode.rule)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: buttonOf(Mode.rule), matching: pane),
      findsNothing,
    );
    expect(decorationOf(tester, Mode.rule).color, colorScheme.primary);
  });

  testWidgets('a pressed mode swells alone, over its neighbours', (
    tester,
  ) async {
    await pump(tester, const OutboundModeCard());
    final colorScheme = Theme.of(
      tester.element(find.byType(OutboundModeCard)),
    ).colorScheme;
    double swellOf(Mode mode) {
      final box = tester.renderObject<RenderBox>(buttonOf(mode));
      return ElasticPress.paintBoundsOf(box).width / box.size.width;
    }

    final gesture = await tester.startGesture(
      tester.getCenter(buttonOf(Mode.rule)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(swellOf(Mode.rule), greaterThan(1));
    expect(swellOf(Mode.global), moreOrLessEquals(1));
    expect(swellOf(Mode.direct), moreOrLessEquals(1));
    final row = find
        .ancestor(
          of: buttonOf(Mode.rule),
          matching: find.byWidgetPredicate((widget) => widget is Flex),
        )
        .first;
    expect(
      tester.renderObject(row),
      paints
        ..rsuperellipse()
        ..rsuperellipse()
        ..rsuperellipse(color: colorScheme.primary),
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(swellOf(Mode.rule), moreOrLessEquals(1));
  });

  testWidgets('the desktop bar fills its height and switches the mode', (
    tester,
  ) async {
    await pump(
      tester,
      const DashboardDensityScope(
        density: DashboardDensity.standard,
        scale: 1,
        child: SizedBox(height: 64, child: OutboundModeBar()),
      ),
      width: 600,
    );
    expect(tester.getSize(buttonOf(Mode.rule)).height, 64 - 8 * 2);

    await tester.tap(buttonOf(Mode.global));
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).mode, Mode.global);
  });

  testWidgets('without a profile the card and the bar say everything goes '
      'direct instead of offering modes', (tester) async {
    container.dispose();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileProvider.overrideWithValue(null),
      ],
    );
    globalState.container = container;
    for (final widget in const [
      OutboundModeCard(),
      DashboardDensityScope(
        density: DashboardDensity.standard,
        scale: 1,
        child: SizedBox(height: 64, child: OutboundModeBar()),
      ),
    ]) {
      await pump(tester, widget, width: 600);

      expect(
        find.text(currentAppLocalizations.noProfileDirect),
        findsOneWidget,
      );
      expect(find.byType(ConnectedButton), findsNothing);
    }
  });

  testWidgets('large text on a narrow phone still fits', (tester) async {
    await pump(tester, const OutboundModeCard(), width: 300, textScale: 1.4);

    expect(tester.takeException(), isNull);
  });
}
