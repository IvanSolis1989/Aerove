import 'dart:io';
import 'dart:ui' as ui;

import 'package:aerove_concord/common/app_localizations.dart';
import 'package:aerove_concord/common/app_ports.dart';
import 'package:aerove_concord/common/aurora_rotation.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/l10n/l10n.dart';
import 'package:aerove_concord/manager/theme_manager.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/pages/home.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/ui.dart';
import 'package:aerove_concord/views/dashboard/dashboard.dart';
import 'package:aerove_concord/views/dashboard/widgets/status_card.dart';
import 'package:aerove_concord/views/dashboard/widgets/traffic.dart';
import 'package:aerove_concord/views/navigation.dart';
import 'package:aerove_concord/views/views.dart'
    show ProfilesView, ProxiesView, ToolsView;
import 'package:aerove_concord/widgets/appearance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/core_mocks.dart';
import '../test/helpers/mitm_fakes.dart';
import '../test/helpers/test_profiles.dart';

const _locale = Locale('zh', 'CN');
const _sampleProfile = Profile(
  id: 1,
  label: '演示配置',
  autoUpdateDuration: Duration.zero,
  autoUpdate: false,
  currentGroupName: '演示策略组',
  selectedMap: {'演示策略组': '演示节点 A'},
  unfoldSet: {'演示策略组'},
);
const _sampleGroups = [
  Group(
    name: '演示策略组',
    type: GroupType.Selector,
    hidden: false,
    now: '演示节点 A',
    all: [
      Proxy(name: '演示节点 A', type: 'Direct'),
      Proxy(name: '演示节点 B', type: 'Direct'),
      Proxy(name: '演示节点 C', type: 'Direct'),
    ],
  ),
];
const _traffic = [
  (160, 384),
  (245, 510),
  (177, 1024),
  (340, 620),
  (115, 338),
  (280, 704),
  (409, 1187),
  (293, 932),
  (186, 580),
  (330, 851),
  (249, 691),
  (376, 1260),
];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final frames = <String, Object?>{};
  final pageFrames = <String, Object?>{};
  binding.reportData = {'dashboardFrames': frames, 'pageFrames': pageFrames};
  setUpAll(GlassInk.prepare);

  for (final dark in [false, true]) {
    for (final aurora in [false, true]) {
      for (final material in LiquidGlassMode.values) {
        final name =
            '${material.name}-${aurora ? 'aurora' : 'plain'}-${dark ? 'dark' : 'light'}';
        testWidgets(name, (tester) async {
          expect(Platform.isAndroid, isTrue);
          final view = tester.view;
          final logicalSize = view.physicalSize / view.devicePixelRatio;
          expect(logicalSize.width, inInclusiveRange(380, 450));
          expect(logicalSize.height, greaterThan(800));
          final theme = defaultThemeProps.copyWith(
            liquidGlass: material,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            auroraEnabled: aurora,
            auroraRotationDay: auroraRotationDayOf(DateTime.now()),
          );
          final before = _drawCounts();
          await _mountFixture(tester, theme);
          await binding.convertFlutterSurfaceToImage();
          await _drawFrames(tester);
          expect(find.byType(DashboardView), findsOneWidget);
          expect(find.byType(StatusCard), findsOneWidget);
          expect(
            tester
                .widget<NavigationDock>(find.byType(NavigationDock))
                .selectedIndex,
            0,
          );
          final charts = find.descendant(
            of: find.byType(StatusTrafficCurves),
            matching: find.bySubtype<LineChart>(),
          );
          final inkedCharts = aurora && material != LiquidGlassMode.none;
          expect(charts, findsNWidgets(inkedCharts ? 4 : 2));
          if (aurora) {
            expect(
              find.descendant(
                of: find.byType(StatusTrafficReadings),
                matching: find.byType(GlassInk),
              ),
              findsWidgets,
            );
          }
          if (inkedCharts) {
            final maskedStrokes = find.descendant(
              of: find.descendant(
                of: find.byType(StatusTrafficCurves),
                matching: find.byType(GlassInk),
              ),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is LineChart && widget.part == LineChartPart.stroke,
              ),
            );
            expect(maskedStrokes, findsNWidgets(2));
          }
          expect(
            find.byType(SeededAuroraWallpaper),
            aurora ? findsOneWidget : findsNothing,
          );
          final dashboardContext = tester.element(find.byType(DashboardView));
          expect(ModalRoute.of(dashboardContext), isA<HomeRoute<void>>());
          expect(
            Theme.of(dashboardContext).brightness,
            dark ? Brightness.dark : Brightness.light,
          );
          final optics = _checkOptics(
            dashboardContext,
            material,
            before,
            aurora: aurora,
          );
          await binding.takeScreenshot(name);
          frames[name] = {
            'capture': 'Android integration_test FlutterSurface',
            'route': 'HomeRoute',
            'locale': 'zh_CN',
            'physicalSize': [view.physicalSize.width, view.physicalSize.height],
            'logicalSize': [logicalSize.width, logicalSize.height],
            'devicePixelRatio': view.devicePixelRatio,
            'auroraSeed': theme.auroraSeed,
            'dockSelection': 'dashboard',
            'maskedTrafficStrokes': inkedCharts ? 2 : 0,
            'maskedTrafficReadings': aurora,
            'trafficKiB': [
              for (final (up, down) in _traffic) [up, down],
            ],
            ...optics,
          };
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        });
      }
    }
  }

  for (final material in [LiquidGlassMode.standard, LiquidGlassMode.ultra]) {
    testWidgets('${material.name} dark aurora secondary pages', (tester) async {
      final theme = defaultThemeProps.copyWith(
        liquidGlass: material,
        themeMode: ThemeMode.dark,
        auroraEnabled: true,
        auroraRotationDay: auroraRotationDayOf(DateTime.now()),
      );
      final before = _drawCounts();
      final container = await _mountFixture(tester, theme, demoProfiles: true);
      await binding.convertFlutterSurfaceToImage();
      await _drawFrames(tester);
      final destinations = container
          .read(currentNavigationItemsStateProvider)
          .value;
      for (final (label, page) in const [
        (PageLabel.proxies, ProxiesView),
        (PageLabel.tools, ToolsView),
        (PageLabel.profiles, ProfilesView),
      ]) {
        final index = destinations.indexWhere((item) => item.label == label);
        expect(index, greaterThanOrEqualTo(0));
        tester
            .widget<NavigationDock>(find.byType(NavigationDock))
            .onSelected(index);
        await _drawFrames(tester);
        expect(container.read(shownPageLabelProvider), label);
        expect(
          tester
              .widget<NavigationDock>(find.byType(NavigationDock))
              .selectedIndex,
          index,
        );
        final shown = find.byType(page).hitTestable();
        expect(shown, findsOneWidget);
        final optics = _checkOptics(
          tester.element(shown),
          material,
          before,
          aurora: true,
        );
        final name = '${label.name}-${material.name}-aurora-dark';
        await binding.takeScreenshot(name);
        final physicalSize = tester.view.physicalSize;
        pageFrames[name] = {
          'page': label.name,
          'dockSelection': label.name,
          'physicalSize': [physicalSize.width, physicalSize.height],
          ...optics,
        };
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}

Future<ProviderContainer> _mountFixture(
  WidgetTester tester,
  ThemeProps theme, {
  bool demoProfiles = false,
}) async {
  final previousNavigation = navigationPort;
  navigationPort = navigation;
  addTearDown(() => navigationPort = previousNavigation);
  final container = ProviderContainer(
    overrides: [
      noMitmCertificate,
      profilesProvider.overrideWith(
        () => TestProfiles([if (demoProfiles) _sampleProfile]),
      ),
      if (demoProfiles) ...[
        currentProfileIdProvider.overrideWithBuild((_, _) => _sampleProfile.id),
        groupsProvider.overrideWithValue(_sampleGroups),
        currentGroupsStateProvider.overrideWithValue(
          const GroupsState(value: _sampleGroups),
        ),
      ],
      coreHandlerProvider.overrideWithValue(coreMocks().controller),
      coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.disconnected),
      initProvider.overrideWithBuild((_, _) => true),
      themeSettingProvider.overrideWithBuild((_, _) => theme),
      appSettingProvider.overrideWithBuild(
        (_, _) => const AppSettingProps(
          locale: 'zh_CN',
          dashboardWidgets: androidDefaultDashboardWidgets,
          floatingNavigationBar: true,
        ),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final view = tester.view;
  container.read(viewSizeProvider.notifier).value =
      view.physicalSize / view.devicePixelRatio;
  final samples = container.listen(trafficsProvider, (_, _) {});
  addTearDown(samples.close);
  final traffic = container.read(trafficsProvider.notifier);
  for (final (up, down) in _traffic) {
    traffic.addTraffic(Traffic(up: up * 1024, down: down * 1024));
  }
  await tester.pumpWidget(_DashboardApp(container: container, theme: theme));
  return container;
}

Future<void> _drawFrames(WidgetTester tester) async {
  // Keep pumping actual frames for the asynchronous shader and backdrop capture.
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(tester.takeException(), isNull);
  expect(find.byType(ErrorWidget), findsNothing);
  expect(find.byType(HomePage), findsOneWidget);
  expect(find.byType(LiquidGlassHost), findsOneWidget);
}

typedef _DrawCounts = ({
  int captures,
  int displaced,
  int fallback,
  int blur,
  int ink,
});

_DrawCounts _drawCounts() => (
  captures: LiquidGlassDebug.captures,
  displaced: LiquidGlassDebug.displacedDraws,
  fallback: LiquidGlassDebug.refractionFallbackDraws,
  blur: LiquidGlassDebug.standardBlurDraws,
  ink: LiquidGlassDebug.inkFilterDraws,
);

Map<String, Object?> _checkOptics(
  BuildContext context,
  LiquidGlassMode material,
  _DrawCounts before, {
  required bool aurora,
}) {
  expect(AeroAppearance.materialOf(context), material);
  final paneElements = find.byType(LiquidGlass).evaluate();
  final after = _drawCounts();
  final captures = after.captures - before.captures;
  final displaced = after.displaced - before.displaced;
  final fallback = after.fallback - before.fallback;
  final blurred = after.blur - before.blur;
  final inked = after.ink - before.ink;
  final refractions = [
    for (final pane in paneElements)
      (pane.widget as LiquidGlass).style
          .forQuality(LiquidGlassScope.qualityOf(pane))
          .refraction,
  ];
  switch (material) {
    case LiquidGlassMode.none:
      expect(paneElements, isEmpty);
      expect(displaced, 0);
      expect(fallback, 0);
      expect(blurred, 0);
    case LiquidGlassMode.standard:
      expect(paneElements, isNotEmpty);
      expect(refractions, everyElement(0));
      expect(displaced, 0);
      expect(fallback, 0);
      expect(blurred, greaterThan(0));
    case LiquidGlassMode.ultra:
      expect(ui.ImageFilter.isShaderFilterSupported, isTrue);
      expect(LiquidGlass.debugShaderReady, isTrue);
      expect(refractions.any((value) => value != 0), isTrue);
      expect(captures, greaterThan(0));
      expect(displaced, greaterThan(0));
  }
  expect(inked, aurora ? greaterThan(0) : 0);
  return {
    'glassPanes': paneElements.length,
    'glassCaptures': captures,
    'refractingPanes': refractions.where((value) => value != 0).length,
    'displacedDraws': displaced,
    'refractionFallbackDraws': fallback,
    'standardBlurDraws': blurred,
    'inkFilterDraws': inked,
    'shaderImageFilterSupported': ui.ImageFilter.isShaderFilterSupported,
  };
}

class _DashboardApp extends StatelessWidget {
  const _DashboardApp({required this.container, required this.theme});

  final ProviderContainer container;
  final ThemeProps theme;

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) => PrismApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          onNavigationNotification: (_) => true,
          stackedBanners: !ref.watch(isMobileViewProvider),
          locale: _locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            appLocalizationsDelegate,
            AppUiLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          themeMode: theme.themeMode,
          theme: watchAppTheme(ref, Brightness.light),
          darkTheme: watchAppTheme(ref, Brightness.dark),
          builder: (_, child) => ThemeManager(child: child!),
          surfaceBuilder: (child) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: true, highContrast: false),
              child: AeroApplicationSurface(child: child),
            ),
          ),
          onGenerateRoute: (settings) => HomeRoute<void>(
            settings: settings,
            builder: (_) => const KeyboardInsetHold(child: HomePage()),
          ),
        ),
      ),
    );
  }
}
