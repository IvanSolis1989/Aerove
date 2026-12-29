import 'package:aerove_concord/core/service_probe.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/views/dashboard/dashboard.dart';
import 'package:aerove_concord/views/dashboard/widgets/card.dart';
import 'package:aerove_concord/views/dashboard/widgets/network_controls.dart';
import 'package:aerove_concord/views/dashboard/widgets/profiles.dart';
import 'package:aerove_concord/views/dashboard/widgets/service_status.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<ScrollPosition> pumpDashboard(
    WidgetTester tester,
    Size size,
    SupportPlatform platform,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: DashboardView(platform: platform)),
      ),
    );
    await tester.pump();
    return tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('the phone cards keep their scroll end while scrolling', (
    tester,
  ) async {
    final position = await pumpDashboard(
      tester,
      const Size(412, 700),
      SupportPlatform.Android,
    );
    final end = position.maxScrollExtent;
    expect(end, greaterThan(0));

    final gesture = await tester.startGesture(const Offset(200, 500));
    while (position.pixels < end) {
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 16));
      expect(position.maxScrollExtent, end);
    }
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    expect(position.pixels, end);

    await teardown(tester);
  });

  testWidgets('a phone card out of view stops its tickers until it is back', (
    tester,
  ) async {
    final position = await pumpDashboard(
      tester,
      const Size(412, 500),
      SupportPlatform.Android,
    );
    bool ticking(Finder card) =>
        TickerMode.valuesOf(tester.element(card)).enabled;
    final first = find.byType(DashboardCard).first;
    final last = find.byType(DashboardCard).last;
    final viewport = tester.getRect(find.byType(Viewport).first);
    expect(tester.getRect(first).overlaps(viewport), isTrue);
    expect(tester.getRect(last).top, greaterThanOrEqualTo(viewport.bottom));
    expect(ticking(first), isTrue);
    expect(ticking(last), isFalse);

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(first).bottom, lessThanOrEqualTo(viewport.top));
    expect(tester.getRect(last).overlaps(viewport), isTrue);
    expect(ticking(first), isFalse);
    expect(ticking(last), isTrue);

    container.read(runTimeProvider.notifier).value = 3723000;
    await tester.pump();
    position.jumpTo(0);
    await tester.pump();
    await tester.pump();
    expect(ticking(first), isTrue);
    expect(find.text('01:02:03'), findsOneWidget);

    await teardown(tester);
  });

  testWidgets('scrolling within sight keeps the mounted card configurations', (
    tester,
  ) async {
    final position = await pumpDashboard(
      tester,
      const Size(412, 700),
      SupportPlatform.Android,
    );
    final controls = find.byType(DashboardNetworkControls);
    final services = find.byType(ServiceStatusCard);
    final beforeControls = tester.widget<DashboardNetworkControls>(controls);
    final beforeServices = tester.widget<ServiceStatusCard>(services);

    position.jumpTo(24);
    await tester.pump();
    await tester.pump();
    expect(position.pixels, 24);
    expect(
      tester.widget<DashboardNetworkControls>(controls),
      same(beforeControls),
    );
    expect(tester.widget<ServiceStatusCard>(services), same(beforeServices));

    await teardown(tester);
  });

  testWidgets(
    'a changing card height updates visibility while scroll is still',
    (tester) async {
      final position = await pumpDashboard(
        tester,
        const Size(412, 500),
        SupportPlatform.Android,
      );
      final profile = find.byType(ProfilesCard);
      final viewport = tester.getRect(find.byType(Viewport).first);
      final target = tester.getTopLeft(profile).dy - viewport.bottom - 12;
      position.jumpTo(target);
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(profile).dy, greaterThan(viewport.bottom));
      expect(TickerMode.valuesOf(tester.element(profile)).enabled, isFalse);

      container
          .read(appSettingProvider.notifier)
          .update(
            (settings) => settings.copyWith(
              disabledServices: [
                for (final service in ServiceTarget.values.skip(1)) service.id,
              ],
            ),
          );
      await tester.pump();
      await tester.pump();
      expect(position.pixels, target);
      expect(tester.getRect(profile).overlaps(viewport), isTrue);
      expect(TickerMode.valuesOf(tester.element(profile)).enabled, isTrue);

      await teardown(tester);
    },
  );

  testWidgets('the desktop grid bounces when it fits the window', (
    tester,
  ) async {
    final position = await pumpDashboard(
      tester,
      const Size(1220, 900),
      SupportPlatform.MacOS,
    );
    expect(position.maxScrollExtent, 0);

    final gesture = await tester.startGesture(const Offset(600, 450));
    await gesture.moveBy(const Offset(0, 20));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 16));
    expect(position.pixels, lessThan(0));

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(position.pixels, closeTo(0, 1));

    await teardown(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
