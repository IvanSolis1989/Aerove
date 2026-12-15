import 'dart:io';
import 'dart:typed_data';

import 'package:aerove_standard/standard_product.dart';
import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/theme_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/product.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/navigation_dock.dart';
import 'package:fl_clash/ui/sidebar.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/dashboard/widget_registry.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:fl_clash/views/theme.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../aerove-lite/lib/lite_product.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

Finder _glyph(Glyph glyph) => find.byWidgetPredicate(
  (widget) => widget is GlyphIcon && identical(widget.glyph, glyph),
);

class _LiteAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (key == liteProduct.resources.iconAsset) {
      final bytes = await File(
        'assets_source/images/icon/aerove-ribbon.png',
      ).readAsBytes();
      return ByteData.sublistView(bytes);
    }
    return rootBundle.load(key);
  }
}

void main() {
  test('navigation keeps Prism page grouping and page modes', () {
    final items = navigation.getItems(openLogs: true, hasProxies: true);
    expect(items.map((item) => item.label), const [
      PageLabel.dashboard,
      PageLabel.proxies,
      PageLabel.profiles,
      PageLabel.requests,
      PageLabel.resources,
      PageLabel.connections,
      PageLabel.dns,
      PageLabel.usage,
      PageLabel.logs,
      PageLabel.tools,
    ]);
    expect(items.map((item) => item.glyph), const [
      AppGlyphs.dashboard,
      AppGlyphs.proxies,
      AppGlyphs.profiles,
      AppGlyphs.requests,
      AppGlyphs.resources,
      AppGlyphs.connections,
      AppGlyphs.dns,
      AppGlyphs.usage,
      AppGlyphs.logs,
      AppGlyphs.tools,
    ]);
    final requests = items.firstWhere(
      (item) => item.label == PageLabel.requests,
    );
    expect(requests.modes, [NavigationItemMode.moreFull]);
    final resources = items.firstWhere(
      (item) => item.label == PageLabel.resources,
    );
    expect(resources.modes, [NavigationItemMode.more]);
    final logs = items.firstWhere((item) => item.label == PageLabel.logs);
    expect(
      logs.modes,
      containsAll([NavigationItemMode.desktop, NavigationItemMode.more]),
    );
    final withoutLogs = navigation.getItems(openLogs: false, hasProxies: false);
    expect(
      withoutLogs.firstWhere((item) => item.label == PageLabel.logs).modes,
      isEmpty,
    );
    expect(
      withoutLogs.firstWhere((item) => item.label == PageLabel.proxies).modes,
      isEmpty,
    );
  });

  test('standard and lite keep their product identities and brand assets', () {
    expect(standardProduct.id, 'aerove-standard');
    expect(standardProduct.displayName, 'AEROVE');
    expect(standardProduct.expectedCoreId, 'mihomo');
    expect(standardProduct.minimumAndroidApi, 24);
    expect(standardProduct.releaseTagPrefix, 'v');
    expect(standardProduct.resources.iconBackgroundColor, 0xFF0E1115);
    expect(standardProduct.resources.iconAsset, contains('aerove-ribbon'));

    expect(liteProduct.id, 'aerove-lite');
    expect(liteProduct.displayName, 'AEROVE Lite');
    expect(liteProduct.expectedCoreId, 'meow-rs');
    expect(liteProduct.minimumAndroidApi, 33);
    expect(liteProduct.releaseTagPrefix, 'lite-v');
    expect(liteProduct.resources.iconBackgroundColor, 0xFFFFFFFF);
    expect(liteProduct.resources.iconAsset, contains('aerove_lite'));
    expect(
      standardProduct.resources.iconAsset,
      isNot(liteProduct.resources.iconAsset),
    );
    expect(
      navigation
          .getItems(openLogs: false, hasProxies: true)
          .map((i) => i.label),
      navigation
          .getItems(openLogs: false, hasProxies: true)
          .map((i) => i.label),
    );
  });

  test('status and dashboard cards use the refreshed title glyphs', () {
    expect(DashboardWidget.currentOutbound.glyph, AppGlyphs.status);
    expect(DashboardWidget.serviceStatus.glyph, AppGlyphs.radar);
    expect(DashboardWidget.proxyGroups.glyph, AppGlyphs.nodeGroup);
  });

  testWidgets('home dock keeps Chinese labels, order and semantics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final items = [
      (PageLabel.dashboard, AppGlyphs.dashboard),
      (PageLabel.proxies, AppGlyphs.proxies),
      (PageLabel.profiles, AppGlyphs.profiles),
      (PageLabel.tools, AppGlyphs.tools),
    ];
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWithValue([
          const Profile(id: 1, autoUpdateDuration: Duration.zero),
        ]),
        suspendProvider.overrideWithValue(false),
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              for (final (label, glyph) in items)
                NavigationItem(
                  glyph: glyph,
                  label: label,
                  builder: (_) => Text('page:${label.name}'),
                ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(400, 800);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(floatingNavigationBar: true));
    await AppLocalizations.load(const Locale('zh', 'CN'));
    addTearDown(() => AppLocalizations.load(const Locale('en')));
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            includeNavigatorKey: false,
            locale: const Locale('zh', 'CN'),
            child: const HomePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dock = tester.widget<NavigationDock>(find.byType(NavigationDock));
      expect(dock.destinations.map((destination) => destination.label), [
        '仪表盘',
        '代理',
        '配置',
        '工具',
      ]);
      expect(
        tester.getSemantics(find.bySemanticsLabel('仪表盘')),
        isSemantics(isSelected: true, isButton: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('工具')),
        isSemantics(isSelected: false, isButton: true),
      );

      final tools = tester.widget<Semantics>(
        find.descendant(
          of: find.byType(FloatingNavigationBar),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.button == true &&
                widget.properties.label == '工具' &&
                widget.properties.onTap != null,
          ),
        ),
      );
      tools.properties.onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(container.read(currentPageLabelProvider), PageLabel.tools);
      final toolsIcon = tester.widget<GlyphIcon>(
        find.descendant(
          of: find.byType(FloatingNavigationBar),
          matching: _glyph(AppGlyphs.tools),
        ),
      );
      expect(toolsIcon.fill, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<GlyphIcon>(
              find.descendant(
                of: find.byType(FloatingNavigationBar),
                matching: _glyph(AppGlyphs.tools),
              ),
            )
            .fill,
        1,
      );
      expect(
        tester
            .widget<GlyphIcon>(
              find.descendant(
                of: find.byType(FloatingNavigationBar),
                matching: _glyph(AppGlyphs.dashboard),
              ),
            )
            .fill,
        0,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('工具')),
        isSemantics(isSelected: true, isButton: true),
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
      await AppLocalizations.load(const Locale('en'));
    }
  });

  testWidgets('sidebar selected glyph takes its tone in high contrast', (
    tester,
  ) async {
    const destinations = [
      SidebarDestination(glyph: AppGlyphs.dashboard, label: '仪表盘'),
      SidebarDestination(glyph: AppGlyphs.profiles, label: '配置'),
    ];
    await tester.pumpWidget(
      TestApp(
        child: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(highContrast: true),
              child: SizedBox(
                height: 400,
                child: NavigationSidebar(
                  destinations: destinations,
                  selectedIndex: 0,
                  expanded: true,
                  onSelected: (_) {},
                  onToggle: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final selected = tester.element(
      find.byWidgetPredicate(
        (widget) =>
            widget is AnimatedGlyph &&
            identical(widget.glyph, AppGlyphs.dashboard),
      ),
    );
    final unselected = tester.element(
      find.byWidgetPredicate(
        (widget) =>
            widget is AnimatedGlyph &&
            identical(widget.glyph, AppGlyphs.profiles),
      ),
    );
    final scheme = Theme.of(selected).colorScheme;
    expect(
      IconTheme.of(selected).color,
      glyphToneColor(selected, GlyphTone.connection),
    );
    expect(IconTheme.of(unselected).color, scheme.onSurfaceVariant);
    final selectedMaterial = tester.widget<Material>(
      find
          .ancestor(
            of: find.byWidgetPredicate(
              (widget) =>
                  widget is AnimatedGlyph &&
                  identical(widget.glyph, AppGlyphs.dashboard),
            ),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(selectedMaterial.color, scheme.onSurface.withValues(alpha: 0.16));
  });

  testWidgets('dock lens keeps a high contrast outline', (tester) async {
    await tester.pumpWidget(
      TestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: true),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: NavigationDock(
                  destinations: const [
                    NavigationDockDestination(
                      glyph: AppGlyphs.dashboard,
                      label: '仪表盘',
                    ),
                    NavigationDockDestination(
                      glyph: AppGlyphs.tools,
                      label: '工具',
                    ),
                  ],
                  selectedIndex: 0,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final decorated = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(FloatingNavigationBar),
        matching: find.byType(DecoratedBox),
      ),
    );
    final outlined = decorated.where((box) {
      final decoration = box.decoration;
      if (decoration is! ShapeDecoration) {
        return false;
      }
      final shape = decoration.shape;
      return shape is RoundedSuperellipseBorder && shape.side.width == 1.5;
    });
    expect(outlined, isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tools keeps Chinese settings labels and backup glyph', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(500, 2000);
    await AppLocalizations.load(const Locale('zh', 'CN'));
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(locale: Locale('zh', 'CN'), child: ToolsView()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('工具'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('语言'), findsOneWidget);
      expect(find.text('主题'), findsOneWidget);
      expect(find.text('备份与恢复'), findsOneWidget);
      expect(find.text('常规'), findsOneWidget);
      expect(_glyph(AppGlyphs.backupRestore), findsOneWidget);
      final positions = [
        '语言',
        '主题',
        '备份与恢复',
        '常规',
      ].map((label) => tester.getTopLeft(find.text(label)).dy).toList();
      expect(positions, orderedEquals([...positions]..sort()));
    } finally {
      await AppLocalizations.load(const Locale('en'));
    }
  });

  testWidgets('about keeps its brand, update toggle and tone badges', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    globalState.packageInfo = PackageInfo(
      appName: 'AEROVE',
      packageName: 'dev.aerove.standard',
      version: '1.0.0',
      buildNumber: '1',
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          includeNavigatorKey: false,
          child: ListLeadingStyle(toneOf: glyphToneOf, child: AboutView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AEROVE'), findsOneWidget);
    final brand = tester.widget<Image>(find.byType(Image).first);
    expect(
      (brand.image as AssetImage).assetName,
      ClientProduct.current.resources.iconAsset,
    );
    expect(find.byType(CandidateIdentityPanel), findsNothing);
    expect(find.text('Update'), findsOneWidget);
    expect(find.text('Auto check for updates'), findsOneWidget);
    expect(find.byType(GlyphBadge), findsNWidgets(6));
    await tester.tap(find.text('Auto check for updates'));
    await tester.pump();
    expect(container.read(appSettingProvider).autoCheckUpdate, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('about adapts brand and candidate identity to the lite product', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    globalState.packageInfo = PackageInfo(
      appName: 'AEROVE Lite',
      packageName: 'dev.aerove.lite',
      version: '1.0.0',
      buildNumber: '1',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.follow.clash/app'),
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('com.follow.clash/app'),
        null,
      ),
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          includeNavigatorKey: false,
          child: DefaultAssetBundle(
            bundle: _LiteAssetBundle(),
            child: AboutView(product: liteProduct),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AEROVE Lite'), findsOneWidget);
    expect(find.text('AEROVE'), findsNothing);
    final brand = tester.widget<Image>(find.byType(Image).first);
    expect(
      (brand.image as AssetImage).assetName,
      liteProduct.resources.iconAsset,
    );
    expect(find.byType(CandidateIdentityPanel), findsOneWidget);
    expect(find.text('github.com/meow-rs/meow-rs'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('theme exposes filled prefix icons and applies them globally', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1400, 3000);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: ThemeView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('List icons'), findsOneWidget);
    expect(find.text('Filled icons'), findsOneWidget);
    await tester.ensureVisible(find.text('Filled icons'));
    await tester.pumpAndSettle();
    expect(container.read(themeSettingProvider).filledPrefixIcons, isFalse);
    await tester.tap(find.text('Filled icons'));
    await tester.pumpAndSettle();
    expect(container.read(themeSettingProvider).filledPrefixIcons, isTrue);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ThemeManager(
            child: Scaffold(
              body: ListView(
                children: const [
                  ListItem(
                    leading: GlyphIcon(AppGlyphs.backupRestore),
                    title: Text('Backup'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GlyphBadge), findsOneWidget);
    container
        .read(themeSettingProvider.notifier)
        .update((state) => state.copyWith(filledPrefixIcons: false));
    await tester.pumpAndSettle();
    expect(find.byType(GlyphBadge), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
