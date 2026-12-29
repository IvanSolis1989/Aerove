import 'package:aerove_concord/manager/app_manager.dart';
import 'package:aerove_concord/models/config.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    globalState.appEnv = 'stable';
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool developerBuild,
    bool aurora = false,
    bool highContrast = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        key: ValueKey((developerBuild, aurora)),
        overrides: [
          isDeveloperBuildProvider.overrideWithValue(developerBuild),
          themeSettingProvider.overrideWithBuild(
            (_, _) => ThemeProps(auroraEnabled: aurora),
          ),
        ],
        child: MediaQuery(
          data: MediaQueryData(highContrast: highContrast),
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: AppEnvManager(child: SizedBox(key: Key('child'))),
          ),
        ),
      ),
    );
  }

  testWidgets('a stable build carries no banner', (tester) async {
    await pump(tester, developerBuild: false);

    expect(find.byKey(const Key('child')), findsOneWidget);
    expect(find.byType(Banner), findsNothing);
  });

  testWidgets('a Developer build is bannered on any channel', (tester) async {
    await pump(tester, developerBuild: true, aurora: true);

    final banner = tester.widget<Banner>(find.byType(Banner));
    expect(banner.message, 'DEVELOPER');
    expect(find.byKey(const Key('child')), findsOneWidget);
  });

  testWidgets('the preview ribbon admits the local aurora behind white text', (
    tester,
  ) async {
    globalState.appEnv = 'pre';
    Banner readBanner() => tester.widget<Banner>(find.byType(Banner));

    await pump(tester, developerBuild: false);
    final classic = readBanner();

    await pump(tester, developerBuild: false, aurora: true);
    final aurora = readBanner();
    expect(aurora.message, classic.message);
    expect(aurora.location, classic.location);
    expect(aurora.color.a, inExclusiveRange(0, 1));
    expect(aurora.color.r, aurora.color.b);
    final foreground = aurora.textStyle.color!;
    final background = Color.alphaBlend(aurora.color, const Color(0xFFFFFFFF));
    expect(
      (foreground.computeLuminance() + 0.05) /
          (background.computeLuminance() + 0.05),
      greaterThanOrEqualTo(4.5),
    );

    await pump(tester, developerBuild: false, aurora: true, highContrast: true);
    expect(readBanner().color, classic.color);
  });
}
