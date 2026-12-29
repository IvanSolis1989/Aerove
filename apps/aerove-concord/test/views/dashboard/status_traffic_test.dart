import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/providers/ui_sampling.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/widgets/current_outbound_toggle.dart';
import 'package:aerove_concord/views/dashboard/widgets/status_card.dart';
import 'package:aerove_concord/views/dashboard/widgets/traffic.dart';
import 'package:aerove_concord/widgets/appearance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/foreground_ink.dart' show GlassInk;
import 'package:prism_ui/line_chart.dart' show LineChart, LineChartPart;
import 'package:prism_ui/liquid_glass.dart' show LiquidGlass;

import '../../helpers/core_mocks.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpCard(
    WidgetTester tester,
    Widget card, {
    required Size size,
    Locale? locale,
    double? textScale,
  }) async {
    container.read(viewSizeProvider.notifier).value = size;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          child: Builder(
            builder: (context) {
              final host = HostScaffold(body: ListView(children: [card]));
              if (textScale == null) return host;
              return MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: host,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> teardownCard(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  void addTraffic(Traffic traffic) =>
      container.read(trafficsProvider.notifier).addTraffic(traffic);

  Finder charts() => find.descendant(
    of: find.bySubtype<LineChart>(),
    matching: find.byType(CustomPaint),
  );

  testWidgets('status rates skip equal and hidden samples, then catch up', (
    tester,
  ) async {
    await pumpCard(tester, const StatusCard(), size: const Size(400, 800));
    Finder rate(String text) => find.descendant(
      of: find.byType(StatusTrafficReadings, skipOffstage: false),
      matching: find.text(text, skipOffstage: false),
      skipOffstage: false,
    );

    addTraffic(const Traffic(up: 10, down: 20));
    await tester.pump();
    final upload = tester.widget<Text>(rate('10 B/s'));
    final download = tester.widget<Text>(rate('20 B/s'));
    for (var i = 0; i < 3; i++) {
      addTraffic(const Traffic(up: 10, down: 20));
      await tester.pump();
    }
    expect(tester.widget<Text>(rate('10 B/s')), same(upload));
    expect(tester.widget<Text>(rate('20 B/s')), same(download));

    final navigator = Navigator.of(tester.element(rate('10 B/s')));
    unawaited(
      navigator.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const SizedBox.expand(),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final covered = tester.widget<Text>(rate('10 B/s'));
    addTraffic(const Traffic(up: 30));
    await tester.pump();
    expect(tester.widget<Text>(rate('10 B/s')), same(covered));
    navigator.pop();
    await tester.pump();
    await tester.pump();
    expect(rate('30 B/s'), findsOneWidget);

    final visibility = container.read(appVisibleProvider.notifier);
    visibility.shown = false;
    await tester.pump();
    final background = tester.widget<Text>(rate('30 B/s'));
    addTraffic(const Traffic(up: 40));
    await tester.pump();
    expect(tester.widget<Text>(rate('30 B/s')), same(background));
    visibility.shown = true;
    await tester.pump();
    expect(rate('40 B/s'), findsOneWidget);
    addTraffic(const Traffic(up: 50));
    await tester.pump();
    expect(rate('50 B/s'), findsOneWidget);

    final sampling = container.read(uiSamplingProvider.notifier);
    sampling.interactive = false;
    await tester.pump();
    expect(container.read(appVisibleProvider), isTrue);
    final inactive = tester.widget<Text>(rate('50 B/s'));
    addTraffic(const Traffic(up: 60));
    await tester.pump();
    expect(tester.widget<Text>(rate('50 B/s')), same(inactive));
    sampling.interactive = true;
    await tester.pump();
    expect(rate('60 B/s'), findsOneWidget);

    await teardownCard(tester);
  });

  testWidgets('status shows missing, first, and zero samples distinctly', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: StatusCard(aeroveMobile: true),
      ),
      size: const Size(360, 800),
      locale: const Locale('fr'),
      textScale: 1.15,
    );
    final rates = find.byType(StatusTrafficReadings);
    Finder rateText(String value) =>
        find.descendant(of: rates, matching: find.text(value));
    expect(rateText('—'), findsNWidgets(2));
    expect(find.bySubtype<LineChart>(), findsNothing);
    final toggle = find.byType(OutboundStartToggle);
    final toggleRect = tester.getRect(toggle);
    const mb = 1 << 20;
    addTraffic(const Traffic(up: 999 * mb + mb ~/ 2, down: 78 * mb + mb ~/ 2));
    await tester.pump();
    expect(find.bySubtype<LineChart>(), findsNWidgets(2));
    final card = tester.getRect(find.byType(StatusCard));
    expect(tester.getRect(toggle), toggleRect);
    for (final reading in ['999,5 MB/s', '78,5 MB/s']) {
      final finder = rateText(reading);
      expect(finder, findsOneWidget);
      final bounds = tester.getRect(finder);
      expect(card.contains(bounds.topLeft), isTrue);
      expect(card.contains(bounds.bottomRight), isTrue);
      expect(bounds.height, lessThan(15));
      expect(tester.widget<Text>(finder).style!.fontSize, 10);
    }
    final chartRect = tester.getRect(find.bySubtype<LineChart>().first);
    expect(chartRect, card);
    for (var index = 0; index < 2; index++) {
      final chart = charts().at(index);
      final paths = <Rect>[];
      expect(
        tester.renderObject(chart),
        paints..everything((method, args) {
          if (method == #drawPath) paths.add((args.first as Path).getBounds());
          return true;
        }),
      );
      expect(paths, hasLength(2));
      expect(paths.first.bottom, closeTo(chartRect.height, 0.01));
      expect(paths.last.top, lessThan(chartRect.height));
    }
    addTraffic(const Traffic());
    await tester.pump();
    expect(rateText('0 B/s'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await teardownCard(tester);
  });

  testWidgets('Aurora inks both curve strokes with every surface material', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTraffic(const Traffic(up: 512, down: 2048));
    await tester.runAsync(GlassInk.prepare);
    await pumpCard(
      tester,
      const SizedBox(
        height: 260,
        child: AeroApplicationSurface(
          child: Align(
            alignment: Alignment.topCenter,
            child: StatusCard(aeroveMobile: true),
          ),
        ),
      ),
      size: const Size(400, 800),
    );

    final curves = find.byType(StatusTrafficCurves);
    final charts = find.descendant(
      of: curves,
      matching: find.bySubtype<LineChart>(),
    );
    final ink = find.descendant(of: curves, matching: find.byType(GlassInk));
    final inkedCharts = find.descendant(
      of: ink,
      matching: find.bySubtype<LineChart>(),
    );
    final settings = container.read(themeSettingProvider.notifier);
    Future<void> show(LiquidGlassMode material, {required bool aurora}) async {
      settings.update(
        (theme) => theme.copyWith(liquidGlass: material, auroraEnabled: aurora),
      );
      await tester.pumpAndSettle();
    }

    void expectChartPaint({required bool inked}) {
      expect(ink, inked ? findsOneWidget : findsNothing);
      expect(
        tester.widgetList<LineChart>(charts).map((chart) => chart.part),
        inked
            ? const [
                LineChartPart.fill,
                LineChartPart.fill,
                LineChartPart.stroke,
                LineChartPart.stroke,
              ]
            : const [LineChartPart.both, LineChartPart.both],
      );
      expect(inkedCharts, findsNWidgets(inked ? 2 : 0));
    }

    for (final material in LiquidGlassMode.values) {
      await show(material, aurora: true);
      expectChartPaint(inked: ImageFilter.isShaderFilterSupported);
      if (material == LiquidGlassMode.none) {
        expect(find.byType(LiquidGlass), findsNothing);
      }
    }

    await show(LiquidGlassMode.ultra, aurora: false);
    expectChartPaint(inked: false);
    await show(LiquidGlassMode.ultra, aurora: true);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          highContrast: true,
        );
    await tester.pumpAndSettle();
    expectChartPaint(inked: false);
    await teardownCard(tester);
  });

  testWidgets(
    'desktop status keeps its height and aligns speed to the footer',
    (tester) async {
      final semantics = tester.ensureSemantics();
      addTraffic(const Traffic(up: 512, down: 2048));
      await pumpCard(
        tester,
        const SizedBox(
          height: 208,
          child: DashboardDensityScope(
            density: DashboardDensity.standard,
            scale: 1,
            child: StatusCard(),
          ),
        ),
        size: const Size(960, 900),
        locale: const Locale('en'),
      );
      final ratings = find.byType(StatusTrafficReadings);
      final upload = find.descendant(
        of: ratings,
        matching: find.text('512 B/s'),
      );
      final download = find.descendant(
        of: ratings,
        matching: find.text('2 KB/s'),
      );
      final context = tester.element(ratings);
      final labels = context.appLocalizations;
      final footer = find.text(labels.runTime);
      final value = find
          .descendant(of: find.byType(StatusCard), matching: find.text('—'))
          .first;
      expect(tester.getSize(find.byType(StatusCard)).height, 208);
      expect(
        tester.getCenter(upload).dy,
        closeTo(tester.getCenter(footer).dy, 1),
      );
      expect(
        tester.getCenter(download).dy,
        closeTo(tester.getCenter(value).dy, 1),
      );
      expect(tester.getSemantics(upload).label, labels.upload);
      expect(tester.getSemantics(upload).value, '512 B/s');
      expect(tester.takeException(), isNull);
      await teardownCard(tester);
      semantics.dispose();
    },
  );
}
