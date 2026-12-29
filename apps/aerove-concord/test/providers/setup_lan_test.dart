import 'package:aerove_concord/core/core.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(const ConfigPatch()));

  ProviderContainer scopedWith(CoreMocks mocks) {
    final scoped = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
      ],
    );
    globalState.container = scoped;
    addTearDown(scoped.dispose);
    return scoped;
  }

  test('reports the applied LAN port from the single config patch', () async {
    final mocks = coreMocks();
    when(() => mocks.api.patchConfig(any())).thenAnswer((_) async => 8);
    when(mocks.api.general).thenAnswer(
      (_) async => generalState(
        8,
        general: generalSettings(allowLan: true, mixedPort: 9123),
      ),
    );
    final scoped = scopedWith(mocks);
    final action = scoped.read(setupActionProvider.notifier);
    final confirmed = action.setDashboardLan(true, confirm: true);
    await action.updateConfig();
    expect(await confirmed, 9123);
    final patch =
        verify(() => mocks.api.patchConfig(captureAny())).captured.single
            as ConfigPatch;
    expect(patch.allowLan, true);
    verify(mocks.api.general).called(1);
  });

  test(
    'the LAN receipt rejects a stale readback or a replaced intent',
    () async {
      final mocks = coreMocks();
      when(() => mocks.api.patchConfig(any())).thenAnswer((_) async => 8);
      when(mocks.api.general).thenAnswer(
        (_) async => generalState(7, general: generalSettings(allowLan: true)),
      );
      final scoped = scopedWith(mocks);
      final action = scoped.read(setupActionProvider.notifier);
      final stale = action.setDashboardLan(true, confirm: true);
      await action.updateConfig();
      expect(await stale, isNull);
      verify(mocks.api.general).called(1);

      await action.setDashboardLan(false, confirm: false);
      final cancelled = action.setDashboardLan(true, confirm: true);
      action.cancelDashboardLanConfirmation(cancelled);
      expect(await cancelled, isNull);
      await action.updateConfig();
      verifyNever(mocks.api.general);

      await action.setDashboardLan(false, confirm: false);
      final replaced = action.setDashboardLan(true, confirm: true);
      await action.setDashboardLan(false, confirm: false);
      expect(await replaced, isNull);
      await action.updateConfig();
      verifyNever(mocks.api.general);
    },
  );
}
