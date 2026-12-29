import 'dart:convert';

import 'package:aerove_concord/common/constant.dart';
import 'package:aerove_concord/common/initial_theme.dart';
import 'package:aerove_concord/common/preferences.dart';
import 'package:aerove_concord/database/migration.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ({LiquidGlassMode material, bool aurora}) recommendation({
    int? ram = 6 * 1024,
    bool lowRam = false,
    int mpc = 33,
    bool shader = true,
  }) {
    final theme = initialThemeForDevice(
      memoryMiB: ram,
      lowRamDevice: lowRam,
      mediaPerformanceClass: mpc,
      shaderFilterSupported: shader,
    );
    return (material: theme.liquidGlass, aurora: theme.auroraEnabled);
  }

  test('low memory, unknown memory and a declared low class select solid', () {
    const expected = (material: LiquidGlassMode.none, aurora: false);
    expect(recommendation(ram: null), expected);
    expect(recommendation(ram: 4 * 1024 - 1), expected);
    expect(recommendation(lowRam: true), expected);
    expect(recommendation(mpc: 29), expected);
  });

  test('frost is the middle tier; clear and aurora require every signal', () {
    const frost = (material: LiquidGlassMode.standard, aurora: false);
    expect(recommendation(ram: 4 * 1024, mpc: 30), frost);
    expect(recommendation(mpc: 0), frost);
    expect(recommendation(ram: 6 * 1024 - 1), frost);
    expect(recommendation(mpc: 32), frost);
    expect(recommendation(shader: false), frost);
    expect(recommendation(), (material: LiquidGlassMode.ultra, aurora: true));
  });

  final recommended = defaultThemeProps.copyWith(
    liquidGlass: LiquidGlassMode.ultra,
    auroraEnabled: true,
  );

  test(
    'first launch persists the recommendation, then keeps a user edit',
    () async {
      await mockPreferences();
      var probes = 0;
      Future<ThemeProps> probe() async {
        probes++;
        return recommended;
      }

      final first = await migration.run(initialTheme: probe);
      expect(first.themeProps, recommended);
      final stored = Config.strictFromJson((await preferences.getConfigMap())!);
      expect(stored.themeProps, recommended);

      final chosen = stored.copyWith(
        themeProps: recommended.copyWith(liquidGlass: LiquidGlassMode.none),
      );
      expect(await preferences.saveConfig(chosen), isTrue);
      expect(
        (await migration.run(initialTheme: probe)).themeProps,
        chosen.themeProps,
      );
      expect(probes, 1);
    },
  );

  test(
    'existing, restored and malformed preferences never trigger the device probe',
    () async {
      final restored = Config.realFromJson(null).copyWith(
        themeProps: defaultThemeProps.copyWith(
          liquidGlass: LiquidGlassMode.none,
          auroraEnabled: true,
        ),
      );
      final records = <Map<String, Object>>[
        {
          configKey: jsonEncode(restored),
          'version': Migration.currentVersion,
          'upgradeVersion': Migration.upgradeVersion,
        },
        {configKey: '{invalid'},
        {clashConfigKey: '{invalid'},
        {'version': 0},
        {'upgradeVersion': 0},
      ];
      for (final values in records) {
        await mockPreferences(values);
        expect(await preferences.isFirstInstall, isFalse);
        final loaded = await migration.run(
          initialTheme: () async {
            fail('device probe ran with stored keys ${values.keys}');
          },
        );
        if (values.containsKey('version') && values.containsKey(configKey)) {
          expect(
            loaded.themeProps.liquidGlass,
            restored.themeProps.liquidGlass,
          );
          expect(
            loaded.themeProps.auroraEnabled,
            restored.themeProps.auroraEnabled,
          );
        }
      }
    },
  );
}
