import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/edit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _NoopSetupAction extends SetupAction {
  @override
  void autoApplyProfile() {}
}

class _RecordingProfilesAction extends ProfilesAction {
  Profile? saved;

  @override
  Future<Profile> saveProfileEdit(
    Profile profile, {
    Uint8List? fileData,
  }) async {
    saved = profile;
    return profile;
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('edit_profile_trust_');
    await useAppPaths(tempDir);
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<(_RecordingProfilesAction, ProviderContainer)> openEditor(
    WidgetTester tester, {
    required Profile profile,
  }) async {
    final action = _RecordingProfilesAction();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        profilesActionProvider.overrideWith(() => action),
        setupActionProvider.overrideWith(() => _NoopSetupAction()),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
    });
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => EditProfileView(profile: profile),
                      ),
                    ),
                    child: const Text('open editor'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open editor'));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileView), findsOneWidget);
    return (action, container);
  }

  testWidgets('URL profile exposes the trust toggle and saves it', (
    tester,
  ) async {
    const profile = Profile(
      id: 41,
      type: ProfileType.url,
      label: 'Original',
      url: 'https://example.com/sub',
      autoUpdate: false,
      autoUpdateDuration: Duration.zero,
    );
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final (action, _) = await openEditor(tester, profile: profile);
    final l10n = currentAppLocalizations;

    expect(find.text(l10n.trustSubscription), findsOneWidget);
    expect(find.text(l10n.trustSubscriptionDesc), findsOneWidget);
    await tester.tap(find.text(l10n.trustSubscription));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip(l10n.save));
    await tester.pumpAndSettle();
    expect(action.saved?.trustInbounds, isTrue);
    expect(find.byType(EditProfileView), findsNothing);
  });

  testWidgets('file profile does not show the subscription trust toggle', (
    tester,
  ) async {
    const profile = Profile(
      id: 42,
      label: 'Local',
      autoUpdateDuration: Duration.zero,
    );
    await openEditor(tester, profile: profile);
    expect(find.text(currentAppLocalizations.trustSubscription), findsNothing);
  });

  test('ignored inbounds notice records the latest dropped profile count', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(ignoredInboundsProvider.notifier);
    expect(container.read(ignoredInboundsProvider), isNull);

    notifier.report(7, 5);
    expect(container.read(ignoredInboundsProvider), (profileId: 7, count: 5));
    notifier.report(7, 0);
    expect(container.read(ignoredInboundsProvider), isNull);
  });
}
