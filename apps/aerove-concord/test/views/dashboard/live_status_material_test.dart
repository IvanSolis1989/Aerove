import 'package:aerove_concord/common/app_update.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/mitm.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/views/dashboard/widgets/live_status.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  testWidgets('the status badge follows material even on an optical toolbar', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        mitmModulesToAgreeProvider.overrideWith((ref) => const []),
        separateCoreProvider.overrideWith((ref) => false),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(appUpdateStateProvider.notifier).value =
        const UpdateDownloading('v0.9.4', received: 25, total: 100);

    Future<void> show(
      LiquidGlassMode material, {
      bool highContrast = false,
    }) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(highContrast: highContrast),
                child: AeroAppearance(
                  material: material,
                  child: LiquidGlassScope(
                    enabled: true,
                    foregroundEnabled: true,
                    quality: material == LiquidGlassMode.ultra
                        ? LiquidGlassQuality.ultra
                        : LiquidGlassQuality.standard,
                    child: const Center(
                      child: TonalButtonTheme(
                        glass: true,
                        child: LiveStatusButton(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final badge = find.byType(LiveStatusButton);
    final pane = find.descendant(of: badge, matching: find.byType(LiquidGlass));
    final button = find.descendant(
      of: badge,
      matching: find.byType(PressSurface),
    );
    final progress = find.text('25%');
    void expectSolid() {
      expect(pane, findsNothing);
      final scheme = tester.element(button).colorScheme;
      expect(tester.widget<PressSurface>(button).fill, scheme.primary);
      expect(
        DefaultTextStyle.of(tester.element(progress)).style.color,
        scheme.onPrimary,
      );
    }

    await show(LiquidGlassMode.none);
    expectSolid();
    for (final material in [LiquidGlassMode.standard, LiquidGlassMode.ultra]) {
      await show(material);
      expect(pane, findsOneWidget);
      final scheme = tester.element(pane).colorScheme;
      expect(
        tester.widget<LiquidGlass>(pane).style,
        LiquidGlassStyle.tinted(scheme, scheme.primary),
      );
      expect(
        DefaultTextStyle.of(tester.element(progress)).style.color,
        scheme.onPrimary,
      );
      await show(material, highContrast: true);
      expectSolid();
    }
  });
}
