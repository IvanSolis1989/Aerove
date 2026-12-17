import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/edit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/test_app.dart';

class _NoopSetupAction extends SetupAction {
  @override
  void autoApplyProfile() {}
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('edit_profile_discard_');
    await useAppPaths(tempDir);
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> openEditor(
    WidgetTester tester, {
    required Profile profile,
  }) async {
    final container = ProviderContainer(
      overrides: [setupActionProvider.overrideWith(() => _NoopSetupAction())],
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
  }

  testWidgets('leaving an edited profile asks before discarding changes', (
    tester,
  ) async {
    const profile = Profile(
      id: 41,
      label: 'Original',
      url: 'https://example.com/sub',
      autoUpdateDuration: Duration.zero,
    );
    await openEditor(tester, profile: profile);

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.controller?.text == 'Original',
      ),
      'Changed',
    );
    await tester.pump();

    final navigator = Navigator.of(
      tester.element(find.byType(EditProfileView)),
    );
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.text(currentAppLocalizations.saveChanges), findsOneWidget);

    await tester.tap(find.text(currentAppLocalizations.cancel));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving an untouched profile does not ask to save', (
    tester,
  ) async {
    const profile = Profile(
      id: 41,
      label: 'Original',
      url: 'https://example.com/sub',
      autoUpdateDuration: Duration.zero,
    );
    await openEditor(tester, profile: profile);

    final navigator = Navigator.of(
      tester.element(find.byType(EditProfileView)),
    );
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.text(currentAppLocalizations.saveChanges), findsNothing);
    expect(find.byType(EditProfileView), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
