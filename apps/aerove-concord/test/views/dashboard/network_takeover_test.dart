import 'dart:ui' as ui;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/models/app.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/database.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/widgets/card.dart';
import 'package:aerove_concord/views/dashboard/widgets/network_takeover.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';
import '../../helpers/host_scaffold.dart';

class _RowCase {
  const _RowCase(
    this.name,
    this.card,
    this.title,
    this.read, {
    this.initial = false,
  });

  final String name;
  final Widget card;
  final String title;
  final bool Function(ProviderContainer container) read;
  final bool initial;
}

final _rowCases = <_RowCase>[
  _RowCase(
    'system proxy',
    const NetworkTakeoverCard(),
    'System proxy',
    (container) => container.read(networkSettingProvider).systemProxy,
    initial: true,
  ),
  _RowCase(
    'TUN',
    const NetworkTakeoverCard(),
    'TUN',
    (container) => container.read(patchClashConfigProvider).tun.enable,
  ),
  _RowCase(
    'VPN',
    const VpnCard(),
    'VPN',
    (container) => container.read(vpnSettingProvider).enable,
    initial: true,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(400, 800);
  });

  tearDown(() => container.dispose());

  Future<void> pumpCard(WidgetTester tester, Widget card) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(body: ListView(children: [card])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder switchOf(_RowCase testCase) =>
      find.byType(DashboardSwitch).at(testCase.name == 'TUN' ? 1 : 0);

  for (final testCase in _rowCases) {
    testWidgets('the ${testCase.name} switch flips its setting both ways', (
      tester,
    ) async {
      await pumpCard(tester, testCase.card);

      expect(testCase.read(container), testCase.initial);
      expect(
        tester.widget<DashboardSwitch>(switchOf(testCase)).value,
        testCase.initial,
      );

      await tester.tap(switchOf(testCase));
      await tester.pumpAndSettle();
      expect(testCase.read(container), !testCase.initial);
      expect(
        tester.widget<DashboardSwitch>(switchOf(testCase)).value,
        !testCase.initial,
      );

      await tester.tap(switchOf(testCase));
      await tester.pumpAndSettle();
      expect(testCase.read(container), testCase.initial);
    });

    testWidgets('tapping the ${testCase.name} row flips it in place', (
      tester,
    ) async {
      await pumpCard(tester, testCase.card);

      await tester.tap(find.text(testCase.title).last);
      await tester.pumpAndSettle();

      expect(find.byType(Scaffold), findsNothing);
      expect(testCase.read(container), !testCase.initial);
    });
  }

  testWidgets('enabled takeover and VPN badges sample the local aurora', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const LiquidGlassScope(
        enabled: false,
        foregroundEnabled: true,
        child: Column(children: [NetworkTakeoverCard(), VpnCard()]),
      ),
    );
    final badges = find.byType(ShapeBadge);
    final fills = find.descendant(
      of: badges,
      matching: find.byType(GlassControlFill),
    );
    final expected = ui.ImageFilter.isShaderFilterSupported ? 2 : 0;
    expect(fills, findsNWidgets(expected));

    await tester.tap(switchOf(_rowCases.first));
    await tester.pumpAndSettle();
    expect(container.read(networkSettingProvider).systemProxy, isFalse);
    expect(fills, findsNWidgets(expected == 0 ? 0 : expected - 1));
  });

  testWidgets('the saved TUN stays on and cycling it retries', (tester) async {
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith.tun(enable: true));
    container.read(tunAuthorizationStateProvider.notifier).value =
        const TunDisabled();
    await pumpCard(tester, const NetworkTakeoverCard());
    final tun = switchOf(_rowCases[1]);

    expect(tester.widget<DashboardSwitch>(tun).value, isTrue);
    await tester.tap(tun);
    await tester.pumpAndSettle();
    expect(tester.widget<DashboardSwitch>(tun).value, isFalse);

    await tester.tap(tun);
    await tester.pumpAndSettle();

    expect(tester.widget<DashboardSwitch>(tun).value, isTrue);
    expect(container.read(tunAuthorizationStateProvider), isA<TunUnasked>());
    expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
  });

  for (final aurora in [false, true]) {
    final name = aurora
        ? 'on aurora glass only the held takeover switch lifts its thumb'
        : 'on glass only the held takeover switch lifts its thumb';
    testWidgets(name, (tester) async {
      await pumpCard(
        tester,
        LiquidGlassScope(
          enabled: true,
          foregroundEnabled: aurora,
          child: const NetworkTakeoverCard(),
        ),
      );
      final tun = switchOf(_rowCases[1]);
      final systemProxy = switchOf(_rowCases[0]);
      final panes = find.byType(LiquidGlass);
      ({Finder track, Finder thumb}) switchPanes(Finder toggle) {
        final parts = find.descendant(of: toggle, matching: panes);
        expect(parts, findsNWidgets(2));
        expect(
          tester.getSize(parts.first),
          const Size(Switch.trackWidth, Switch.trackHeight),
        );
        return (track: parts.first, thumb: parts.last);
      }

      final backing = find.ancestor(of: tun, matching: panes);
      final colors = Theme.of(tester.element(tun)).colorScheme;
      final finish = LiquidGlassStyle.regular(colors).copyWith(blur: 0);
      final restThumb = finish.copyWith(
        tint: colors.surface.withValues(alpha: 0.08),
      );
      final offTrack = finish.copyWith(
        tint: colors.onSurface.withValues(alpha: 0.06),
      );
      final samples = aurora && ui.ImageFilter.isShaderFilterSupported;
      final onTrack = finish.copyWith(
        tint: (samples ? colors.onSurface : colors.primary).withValues(
          alpha: 0.18,
        ),
      );
      Finder sampledTrack(Finder toggle) =>
          find.descendant(of: toggle, matching: find.byType(GlassControlFill));

      void expectRestingSwitch(Finder toggle, LiquidGlassStyle trackStyle) {
        final (:track, :thumb) = switchPanes(toggle);
        expect(tester.widget<LiquidGlass>(track).style, trackStyle);
        expect(tester.widget<LiquidGlass>(track).pressed, isFalse);
        expect(tester.widget<LiquidGlass>(thumb).style, restThumb);
        expect(tester.getSize(thumb), const Size.square(24));
        expect(
          sampledTrack(toggle),
          findsNWidgets(samples && trackStyle == onTrack ? 1 : 0),
        );
      }

      expect(panes, findsNWidgets(5));
      expect(backing, findsOneWidget);
      expect(find.ancestor(of: systemProxy, matching: backing), findsOneWidget);
      final backingStyle = tester.widget<LiquidGlass>(backing).style;
      expectRestingSwitch(tun, offTrack);
      expectRestingSwitch(systemProxy, onTrack);

      final gesture = await tester.startGesture(tester.getCenter(tun));
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 200));
      expect(panes, findsNWidgets(5));
      expect(tester.widget<LiquidGlass>(backing).style, backingStyle);
      final (:track, :thumb) = switchPanes(tun);
      expect(tester.widget<LiquidGlass>(track).style, offTrack);
      expect(tester.widget<LiquidGlass>(track).pressed, isTrue);
      expect(sampledTrack(tun), findsNothing);
      final lens = LiquidGlassStyle.lens(colors);
      final raised = tester.widget<LiquidGlass>(thumb);
      expect(raised.style.tint.a, 0);
      expect(raised.style.refraction, lens.refraction);
      expect(raised.style.dispersion, lens.dispersion);
      expect(tester.getSize(thumb).height, greaterThan(Switch.trackHeight));
      expectRestingSwitch(systemProxy, onTrack);
      expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
      expect(tester.widget<DashboardSwitch>(tun).value, isTrue);
      expect(container.read(networkSettingProvider).systemProxy, isTrue);
      expect(panes, findsNWidgets(5));
      expect(tester.widget<LiquidGlass>(backing).style, backingStyle);
      expectRestingSwitch(tun, onTrack);
      expectRestingSwitch(systemProxy, onTrack);
    });
  }

  testWidgets('a row says what it is set to', (tester) async {
    await pumpCard(tester, const NetworkTakeoverCard());

    expect(find.text('Port 7890'), findsOneWidget);
    expect(find.text(currentAppLocalizations.disabled), findsOneWidget);

    await tester.tap(switchOf(_rowCases[1]));
    await tester.pumpAndSettle();

    expect(find.text(currentAppLocalizations.enabled), findsOneWidget);
  });

  testWidgets('narrow tiles drop their icons together before a title is cut '
      'short', (tester) async {
    Future<void> pumpTile(
      double width, [
      TakeoverSwitch kind = TakeoverSwitch.systemProxy,
    ]) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: HostScaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  height: 56,
                  child: DashboardDensityScope(
                    density: DashboardDensity.compact,
                    scale: 1,
                    child: NetworkTakeoverTile(kind),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpTile(400);
    expect(find.byType(ShapeBadge), findsOneWidget);

    await pumpTile(160);
    expect(find.byType(ShapeBadge), findsNothing);
    expect(find.byType(DashboardSwitch), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('System proxy')).dx,
      dashboardCardPadding(DashboardDensity.compact).left,
    );
    expect(tester.takeException(), isNull);

    await pumpTile(200, TakeoverSwitch.tun);
    expect(find.byType(ShapeBadge), findsNothing);
  });
}
