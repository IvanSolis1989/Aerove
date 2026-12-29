import 'dart:convert';

import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:test/test.dart';

void main() {
  test('Android starts with all members of the grouped dashboard cards', () {
    expect(androidDefaultDashboardWidgets, [
      DashboardWidget.currentOutbound,
      DashboardWidget.networkSpeed,
      DashboardWidget.outboundMode,
      DashboardWidget.vpnButton,
      DashboardWidget.intranetIp,
      DashboardWidget.serviceStatus,
      DashboardWidget.connectionStats,
      DashboardWidget.profiles,
      DashboardWidget.proxyGroups,
    ]);
    final saved = AppSettingProps.fromJson({
      'dashboardWidgets': ['currentOutbound', 'profiles', 'vpnButton'],
    });
    expect(saved.dashboardWidgets, [
      DashboardWidget.currentOutbound,
      DashboardWidget.profiles,
      DashboardWidget.vpnButton,
    ]);
  });

  test('keeps an Aurora palette and seed independent of saved material', () {
    for (final material in LiquidGlassMode.values) {
      final theme = ThemeProps.fromJson({
        'liquidGlass': material.name,
        'pureBlack': true,
        'auroraEnabled': true,
        'auroraColors': [0x0065BDD2, 0xFFC589CA, 0xFF75CCA8, 0xFF123456],
        'auroraSeed': 504472,
        'auroraRotationDay': 20261221,
      });
      expect(theme.auroraColors, [0xFF65BDD2, 0xFFC589CA, 0xFF75CCA8]);
      expect(theme.auroraSeed, 504472);
      expect(theme.auroraRotationDay, 20261221);
      expect(theme.auroraEnabled, isTrue);
      expect(theme.pureBlack, isTrue);
      expect(theme.liquidGlass, material);
      final saved =
          jsonDecode(jsonEncode(theme.toJson())) as Map<String, Object?>;
      expect(ThemeProps.fromJson(saved), theme);
    }
    expect(ThemeProps.fromJson({}).auroraEnabled, isFalse);
    expect(
      ThemeProps.fromJson({
        'auroraColors': ['invalid'],
      }).auroraColors,
      const ThemeProps().auroraColors,
    );
  });
}
