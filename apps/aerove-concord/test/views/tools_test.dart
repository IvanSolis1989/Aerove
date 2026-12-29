import 'dart:ui' show SemanticsAction;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/config/dns.dart';
import 'package:aerove_concord/views/config/general.dart';
import 'package:aerove_concord/views/config/mitm.dart';
import 'package:aerove_concord/views/navigation.dart';
import 'package:aerove_concord/views/profiles/resources.dart';
import 'package:aerove_concord/views/theme.dart';
import 'package:aerove_concord/views/views.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/mitm_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  testWidgets(
    'ToolsView does not invoke navigation item builders until an item is opened',
    (tester) async {
      var builds = 0;
      final item = NavigationItem(
        glyph: AppGlyphs.logs,
        label: PageLabel.logs,
        modes: const [NavigationItemMode.more],
        builder: (_) {
          builds++;
          return const Text('lazy-tool-target');
        },
      );
      final container = ProviderContainer(
        overrides: [
          noMitmCertificate,
          moreToolsSelectorStateProvider.overrideWithValue(
            MoreToolsSelectorState(navigationItems: [item]),
          ),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      tester.view.physicalSize = const Size(420, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      container.read(viewSizeProvider.notifier).value = const Size(420, 840);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ToolsView()),
        ),
      );
      await tester.pump();

      expect(builds, 0);

      await tester.tap(find.text('Logs'));
      await tester.pumpAndSettle();

      expect(builds, 1);
      expect(find.text('lazy-tool-target'), findsOneWidget);
    },
  );

  final toolDestinations = <String, Type>{
    'Theme': ThemeView,
    'Backup and restore': BackupAndRestore,
    'Profile resources': ProfileResourcesView,
    'General': GeneralView,
    'DNS': DnsView,
    'Options': MitmOptionsView,
  };

  testWidgets('scrolled tools expose a single labeled route action', (
    tester,
  ) async {
    const size = Size(400, 720);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        noMitmCertificate,
        profilesProvider.overrideWith(TestProfiles.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: ToolsView()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('General'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final target = find.bySemanticsLabel('General');
    expect(target, findsOneWidget);
    final node = tester.getSemantics(target);
    expect(
      node,
      isSemantics(
        label: 'General',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.byType(GeneralView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final entry in toolDestinations.entries) {
    testWidgets('tools opens ${entry.key}', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          noMitmCertificate,
          profilesProvider.overrideWith(TestProfiles.new),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      container
          .read(viewSizeProvider.notifier)
          .update((_) => const Size(1400, 1000));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ToolsView()),
        ),
      );
      await tester.pump();

      final target = find.text(entry.key);
      for (var i = 0; i < 10 && target.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await tester.pump();
      }
      expect(target, findsOneWidget);
      // A row aligned to the scroll origin sits under the floating app bar.
      await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target);
      await tester.pumpAndSettle();

      expect(find.byType(entry.value), findsOneWidget);
      expect(tester.takeException(), null);
    });
  }

  testWidgets('tools opens the logs without rebuilding for each log', (
    tester,
  ) async {
    const window = Size(390, 844);
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        noMitmCertificate,
        profilesProvider.overrideWith(TestProfiles.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
    container.read(viewSizeProvider.notifier).update((_) => window);
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(openLogs: true));
    final logs = container.read(logsProvider.notifier);
    for (var i = 0; i < 3; i++) {
      logs.add(Log(payload: 'log $i', dateTime: '2024-01-01 12:00:0$i'));
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ToolsView()),
      ),
    );
    await tester.pump();

    var rebuilt = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.findAncestorWidgetOfExactType<ToolsView>() != null) {
        rebuilt++;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    logs.add(const Log(payload: 'log 3', dateTime: '2024-01-01 12:00:03'));
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt, 0);

    await tester.tap(find.text('Logs'));
    await tester.pumpAndSettle();

    expect(find.byType(LogsView), findsOneWidget);
    expect(tester.takeException(), null);
  });
}
