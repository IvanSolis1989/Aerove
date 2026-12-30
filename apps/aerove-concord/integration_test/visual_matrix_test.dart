import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aerove_concord/common/app_localizations.dart';
import 'package:aerove_concord/common/app_ports.dart';
import 'package:aerove_concord/common/aurora_rotation.dart';
import 'package:aerove_concord/core/service_probe.dart' show routedOutbound;
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/l10n/l10n.dart';
import 'package:aerove_concord/manager/theme_manager.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/pages/home.dart';
import 'package:aerove_concord/providers/ip_quality.dart';
import 'package:aerove_concord/providers/outbound_ip.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/providers/routed_probe.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/icons/icons.dart' show GlyphIcon;
import 'package:aerove_concord/ui/ui.dart';
import 'package:aerove_concord/views/dashboard/dashboard.dart';
import 'package:aerove_concord/views/dashboard/widgets/current_outbound.dart';
import 'package:aerove_concord/views/dashboard/widgets/status_card.dart';
import 'package:aerove_concord/views/dashboard/widgets/traffic.dart';
import 'package:aerove_concord/views/navigation.dart';
import 'package:aerove_concord/views/proxies/card.dart' show ProxyCard;
import 'package:aerove_concord/views/theme.dart';
import 'package:aerove_concord/views/theme_color.dart'
    show ThemePrimaryColorItem;
import 'package:aerove_concord/views/theme_preview.dart';
import 'package:aerove_concord/views/views.dart'
    show ProfilesView, ProxiesView, ToolsView;
import 'package:aerove_concord/widgets/appearance.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase, timeDilation;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:prism_ui/header_blur.dart';

import '../test/helpers/core_mocks.dart';
import '../test/helpers/mitm_fakes.dart';
import '../test/helpers/test_profiles.dart';

part 'visual_matrix_appearance.dart';
part 'visual_matrix_header_transition.dart';
part 'visual_matrix_interactions.dart';
part 'visual_matrix_performance.dart';

const _locale = Locale('zh', 'CN');
const _offlineIp = '192.0.2.25';
const _offlineCountry = 'GB';
const _offlineOrganization = '示例国际网络研究与质量验证中心联合接入及跨区域传输实验室（离线样本）';
const _offlineOutboundRecord = {
  'source': 'offline-synthetic-documentation-address',
  'ip': _offlineIp,
  'countryCode': _offlineCountry,
  'organization': _offlineOrganization,
};
const _offlineQuality = IpQuality(
  ip: _offlineIp,
  type: IpType.residential,
  organization: _offlineOrganization,
  reports: [
    IpSourceReport(
      source: IpQualitySource.ipLocate,
      vpn: false,
      proxy: false,
      tor: false,
      abuser: false,
    ),
  ],
);

class _OfflineOutboundProbe extends OutboundIpProbe {
  @override
  RoutedProbeState<String, IpInfo> build() => const RoutedProbeState({
    routedOutbound: ProbeEntry(
      phase: ProbePhase.fresh,
      value: IpInfo(ip: _offlineIp, countryCode: _offlineCountry),
    ),
  });

  @override
  void watch(String target) {}

  @override
  void unwatch(String target) {}

  @override
  void refresh(Iterable<String> targets) {}
}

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
  final performanceBinding = _enablePerformanceProbe
      ? _VisualPerformanceBinding()
      : null;
  final binding =
      performanceBinding ??
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final frames = <String, Object?>{};
  final pageFrames = <String, Object?>{};
  final interactionFrames = <String, Object?>{};
  final appearanceFrames = <String, Object?>{};
  final headerTransitionFrames = <String, Object?>{};
  final performance = <String, Object?>{};
  binding.reportData = {
    'dashboardFrames': frames,
    'pageFrames': pageFrames,
    'interactionFrames': interactionFrames,
    'appearanceFrames': appearanceFrames,
    'headerTransitionFrames': headerTransitionFrames,
    'performance': performance,
  };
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
          _expectOfflineOutbound(tester);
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
          final inkedCharts = aurora;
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
          final captureWindow = await _captureFrame(
            binding,
            tester,
            name,
            material,
          );
          frames[name] = {
            'capture': 'Android integration_test FlutterSurface',
            'route': 'HomeRoute',
            'locale': 'zh_CN',
            'physicalSize': [view.physicalSize.width, view.physicalSize.height],
            'logicalSize': [logicalSize.width, logicalSize.height],
            'devicePixelRatio': view.devicePixelRatio,
            'auroraSeed': theme.auroraSeed,
            'dockSelection': 'dashboard',
            'offlineOutbound': _offlineOutboundRecord,
            'maskedTrafficStrokes': inkedCharts ? 2 : 0,
            'maskedTrafficReadings': aurora,
            'trafficKiB': [
              for (final (up, down) in _traffic) [up, down],
            ],
            ...optics,
            'captureWindow': captureWindow,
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
        final captureWindow = await _captureFrame(
          binding,
          tester,
          name,
          material,
        );
        final physicalSize = tester.view.physicalSize;
        pageFrames[name] = {
          'page': label.name,
          'dockSelection': label.name,
          'physicalSize': [physicalSize.width, physicalSize.height],
          ...optics,
          'captureWindow': captureWindow,
        };
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
  _registerInteractionCaptures(binding, interactionFrames, appearanceFrames);
  _registerAppearanceCaptures(binding, appearanceFrames);
  _registerHeaderTransitionCaptures(binding, headerTransitionFrames);
  if (performanceBinding != null) {
    _registerPerformanceProbe(performanceBinding, performance);
  }
}

Future<ProviderContainer> _mountFixture(
  WidgetTester tester,
  ThemeProps theme, {
  bool demoProfiles = false,
  bool scrollableProxies = false,
  bool enableAnimations = false,
  List<Group>? proxyGroups,
  Widget Function(Widget)? wrapFixture,
}) async {
  final groups =
      proxyGroups ??
      (scrollableProxies
          ? [
              _sampleGroups.single.copyWith(
                all: [
                  ..._sampleGroups.single.all,
                  for (var number = 1; number <= 40; number++)
                    Proxy(name: '演示节点 $number', type: 'Direct'),
                ],
              ),
            ]
          : _sampleGroups);
  final previousNavigation = navigationPort;
  navigationPort = navigation;
  addTearDown(() => navigationPort = previousNavigation);
  final container = ProviderContainer(
    overrides: [
      noMitmCertificate,
      outboundIpProbeProvider.overrideWith(_OfflineOutboundProbe.new),
      ipQualityProvider.overrideWith((_, _) async => _offlineQuality),
      profilesProvider.overrideWith(
        () => TestProfiles([if (demoProfiles) _sampleProfile]),
      ),
      if (demoProfiles) ...[
        currentProfileIdProvider.overrideWithBuild((_, _) => _sampleProfile.id),
        groupsProvider.overrideWithValue(groups),
        currentGroupsStateProvider.overrideWithValue(
          GroupsState(value: groups),
        ),
      ],
      if (scrollableProxies)
        proxiesStyleSettingProvider.overrideWithBuild(
          (_, _) => const ProxiesStyleProps(type: ProxiesType.list),
        ),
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
  final app = _DashboardApp(
    container: container,
    theme: theme,
    enableAnimations: enableAnimations,
  );
  await tester.pumpWidget(wrapFixture?.call(app) ?? app);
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

void _expectOfflineOutbound(WidgetTester tester) {
  final card = find.byType(StatusCard);
  expect(
    find.descendant(of: card, matching: find.byType(StatusCardHeader)),
    findsOneWidget,
  );
  final outbound = find.descendant(
    of: card,
    matching: find.byType(ExitStatusContent),
  );
  expect(outbound, findsOneWidget);
  expect(
    find.descendant(of: outbound, matching: find.text(_offlineIp)),
    findsOneWidget,
  );
  final organization = find.descendant(
    of: outbound,
    matching: find.text(_offlineOrganization),
  );
  expect(organization, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: organization, matching: find.byType(RichText)),
  );
  expect(paragraph.overflow, TextOverflow.ellipsis);
  expect(paragraph.didExceedMaxLines, isTrue);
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

Future<Map<String, int>> _captureFrame(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  String name,
  LiquidGlassMode material,
) async {
  final before = _drawCounts();
  // Submit the already warmed pane again in the same window as the PNG readback.
  for (final pane in find.byType(LiquidGlass).evaluate()) {
    pane.findRenderObject()?.markNeedsPaint();
  }
  await tester.pump();
  await binding.takeScreenshot(name);
  final after = _drawCounts();
  final displaced = after.displaced - before.displaced;
  final fallback = after.fallback - before.fallback;
  final blurred = after.blur - before.blur;
  if (material == LiquidGlassMode.ultra) {
    expect(
      displaced,
      greaterThan(0),
      reason: '$name did not submit a refracting draw during capture',
    );
    expect(fallback, 0, reason: '$name fell back during screenshot capture');
  }
  if (material == LiquidGlassMode.standard) {
    expect(
      blurred,
      greaterThan(0),
      reason: '$name did not submit a frosted draw during capture',
    );
  }
  return {
    'displacedDraws': displaced,
    'refractionFallbackDraws': fallback,
    'standardBlurDraws': blurred,
    'inkFilterDraws': after.ink - before.ink,
  };
}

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
      expect(LiquidGlassDebug.shaderReady, isTrue);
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
  const _DashboardApp({
    required this.container,
    required this.theme,
    required this.enableAnimations,
  });

  final ProviderContainer container;
  final ThemeProps theme;
  final bool enableAnimations;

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
              data: MediaQuery.of(context).copyWith(
                disableAnimations: !enableAnimations,
                highContrast: false,
              ),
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
