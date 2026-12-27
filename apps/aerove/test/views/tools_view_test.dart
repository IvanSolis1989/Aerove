import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/advanced.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  testWidgets('the core section opens network and DNS directly', (
    tester,
  ) async {
    const size = Size(500, 1400);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    final l = await AppLocalizations.load(const Locale('en'));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: ToolsView()),
      ),
    );
    await tester.pumpAndSettle();

    final network = find.text(l.network);
    final dns = find.text('DNS');
    final access = find.text(l.accessControl);
    expect(find.text(l.core), findsOneWidget);
    expect(network, findsOneWidget);
    expect(dns, findsOneWidget);
    expect(access, Platform.isAndroid ? findsOneWidget : findsNothing);
    expect(
      tester.getTopLeft(network).dy,
      greaterThan(tester.getTopLeft(find.text(l.core)).dy),
    );
    expect(
      tester.getTopLeft(dns).dy,
      lessThan(tester.getTopLeft(find.text(l.settings)).dy),
    );

    Future<void> openAndReturn(Finder row, Type destination) async {
      await tester.tap(row);
      await tester.pumpAndSettle();
      final page = find.byType(destination);
      expect(page, findsOneWidget);
      expect(find.byType(AdvancedConfigView), findsNothing);
      Navigator.of(tester.element(page)).pop();
      await tester.pumpAndSettle();
    }

    await openAndReturn(network, NetworkListView);
    await openAndReturn(dns, DnsView);
    if (Platform.isAndroid) await openAndReturn(access, AccessView);

    expect(find.text(l.customProfileResources), findsOneWidget);
    await tester.tap(find.text(l.advancedConfig));
    await tester.pumpAndSettle();
    final advanced = find.byType(AdvancedConfigView);
    expect(advanced, findsOneWidget);
    Finder inAdvanced(Finder matching) =>
        find.descendant(of: advanced, matching: matching);
    expect(inAdvanced(find.text(l.addedRules)), findsOneWidget);
    expect(inAdvanced(find.text(l.script)), findsOneWidget);
    expect(inAdvanced(network), findsNothing);
    expect(inAdvanced(dns), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolled Tools navigation exposes one labeled route action', (
    tester,
  ) async {
    const ratio = 2.625;
    const size = Size(1080 / ratio, 2400 / ratio);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(value: navigation.getItems(openLogs: true)),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    final l = await AppLocalizations.load(const Locale('en'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: ToolsView()),
      ),
    );
    await tester.pumpAndSettle();

    SemanticsNode routeNode(String label) {
      final row = find.bySemanticsLabel(label);
      expect(row, findsOneWidget);
      final node = tester.getSemantics(row);
      expect(
        node,
        isSemantics(
          label: label,
          isButton: true,
          isEnabled: true,
          isHidden: false,
          hasTapAction: true,
        ),
      );
      return node;
    }

    Future<void> openFromSemantics(String label, Type destination) async {
      final node = routeNode(label);
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      final page = find.byType(destination);
      expect(page, findsOneWidget);
      Navigator.of(tester.element(page)).pop();
      await tester.pumpAndSettle();
    }

    await openFromSemantics(l.logs, LogsView);
    await tester.scrollUntilVisible(
      find.text(l.general),
      280,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    routeNode(l.advancedConfig);
    routeNode(l.customProfileResources);
    await openFromSemantics(l.general, GeneralView);
    expect(tester.takeException(), isNull);
  });
}
