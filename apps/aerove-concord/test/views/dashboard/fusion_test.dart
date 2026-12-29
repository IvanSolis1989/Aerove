import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/views/dashboard/fusion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const android = SupportPlatform.Android;
  const saved = [
    DashboardWidget.currentOutbound,
    DashboardWidget.vpnButton,
    DashboardWidget.networkTakeover,
    DashboardWidget.profiles,
    DashboardWidget.intranetIp,
    DashboardWidget.connectionStats,
  ];

  test(
    'Android projects only applicable saved members in first-seen order',
    () {
      expect(dashboardGroups(saved, android), {
        DashboardWidget.currentOutbound: {DashboardWidget.currentOutbound},
        DashboardWidget.outboundMode: {
          DashboardWidget.vpnButton,
          DashboardWidget.intranetIp,
        },
        DashboardWidget.profiles: {DashboardWidget.profiles},
        DashboardWidget.serviceStatus: {DashboardWidget.connectionStats},
      });
      expect(
        moveDashboardGroup(
          saved,
          android,
          DashboardWidget.outboundMode,
          DashboardWidget.profiles,
        ),
        same(saved),
      );
    },
  );

  test('moving a group preserves its members and independent cards', () {
    expect(
      moveDashboardGroup(saved, android, DashboardWidget.outboundMode, null),
      [
        DashboardWidget.currentOutbound,
        DashboardWidget.networkTakeover,
        DashboardWidget.profiles,
        DashboardWidget.connectionStats,
        DashboardWidget.vpnButton,
        DashboardWidget.intranetIp,
      ],
    );
    expect(
      moveDashboardGroup(
        saved,
        android,
        DashboardWidget.connectionStats,
        DashboardWidget.outboundMode,
      ),
      same(saved),
    );
  });

  test('hide respects platform limits and restore adds the complete group', () {
    expect(
      hideDashboardGroup(saved, android, DashboardWidget.currentOutbound),
      same(saved),
    );
    final hidden = hideDashboardGroup(
      saved,
      android,
      DashboardWidget.outboundMode,
    );
    expect(hidden, [
      DashboardWidget.currentOutbound,
      DashboardWidget.networkTakeover,
      DashboardWidget.profiles,
      DashboardWidget.connectionStats,
    ]);
    expect(
      restoreDashboardGroup(hidden, android, DashboardWidget.outboundMode),
      [
        ...hidden,
        DashboardWidget.outboundMode,
        DashboardWidget.vpnButton,
        DashboardWidget.intranetIp,
      ],
    );
  });
}
