import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/views/dashboard/dashboard.dart';
import 'package:aerove_concord/views/dashboard/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';
import 'editor_test_support.dart';

void main() {
  testWidgets('Android groups saved controls and restores the group together', (
    tester,
  ) async {
    const initial = [
      DashboardWidget.currentOutbound,
      DashboardWidget.vpnButton,
      DashboardWidget.networkTakeover,
      DashboardWidget.profiles,
      DashboardWidget.networkSpeed,
      DashboardWidget.intranetIp,
      DashboardWidget.connectionStats,
    ];
    standStill(tester);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    List<DashboardWidget> saved() =>
        container.read(appSettingProvider).dashboardWidgets;
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(dashboardWidgets: initial));

    const size = Size(412, 1400);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: DashboardView(platform: SupportPlatform.Android),
        ),
      ),
    );
    await tester.pump();

    Finder addRow(String label) => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == 'Add $label',
    );

    Finder control(DashboardWidget card) =>
        find.byKey(ValueKey('dashboard-control-${card.name}'));
    expect(control(DashboardWidget.vpnButton), findsOneWidget);
    expect(control(DashboardWidget.intranetIp), findsOneWidget);
    expect(find.byType(ConnectionStatsCard), findsOneWidget);
    expect(control(DashboardWidget.outboundMode), findsNothing);
    expect(find.byType(ServiceStatusCard), findsNothing);

    await tester.tap(find.byTooltip('Edit'));
    await settle(tester);
    expect(saved(), initial);
    expect(find.byTooltip('Remove Network speed'), findsNothing);
    expect(addRow('Network speed'), findsNothing);
    await tester.tap(find.byTooltip('Remove Network'));
    await settle(tester);
    expect(saved(), [
      DashboardWidget.currentOutbound,
      DashboardWidget.networkTakeover,
      DashboardWidget.profiles,
      DashboardWidget.networkSpeed,
      DashboardWidget.connectionStats,
    ]);
    expect(control(DashboardWidget.vpnButton), findsNothing);
    expect(control(DashboardWidget.intranetIp), findsNothing);

    await tester.ensureVisible(addRow('Network'));
    await tester.tap(addRow('Network'));
    await settle(tester);
    expect(saved().skip(5), [
      DashboardWidget.outboundMode,
      DashboardWidget.vpnButton,
      DashboardWidget.intranetIp,
    ]);
    expect(control(DashboardWidget.outboundMode), findsOneWidget);
    expect(control(DashboardWidget.vpnButton), findsOneWidget);
    expect(control(DashboardWidget.intranetIp), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
