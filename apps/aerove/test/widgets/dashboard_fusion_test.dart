import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/labels.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/fusion.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/current_outbound.dart';
import 'package:fl_clash/views/dashboard/widgets/traffic.dart';
import 'package:fl_clash/views/dashboard/widgets/outbound_motion.dart';
import 'package:fl_clash/views/dashboard/widgets/status_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/service_status.dart';
import 'package:fl_clash/views/dashboard/widgets/connection_stats.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/system_test_font.dart';
import '../helpers/test_app.dart';

class _Ips extends OutboundIpProbe {
  final refreshed = <String>[];

  @override
  RoutedProbeState<String, IpInfo> build() => const RoutedProbeState({
    routedOutbound: ProbeEntry(
      phase: ProbePhase.fresh,
      value: IpInfo(ip: '203.0.113.9', countryCode: 'GB'),
    ),
  });

  @override
  void watch(String target) {}

  @override
  void unwatch(String target) {}

  @override
  void refresh(Iterable<String> targets) => refreshed.addAll(targets);
}

class _Services extends ServiceStatus {
  int watches = 0;
  int refreshes = 0;

  @override
  RoutedProbeState<ServiceTarget, ServiceCheck> build() => RoutedProbeState({
    for (final target in ServiceTarget.values)
      target: const ProbeEntry(
        phase: ProbePhase.fresh,
        value: ServiceCheck(ServiceProbeStatus.available, delay: 42),
      ),
  });

  @override
  void watch(ServiceTarget target) {
    watches++;
  }

  @override
  void unwatch(ServiceTarget target) {}

  @override
  void refresh(Iterable<ServiceTarget> targets) {
    refreshes++;
  }
}

class _TestFlag extends Notifier<bool> {
  _TestFlag(this.initial);
  final bool initial;
  @override
  bool build() => initial;
  void setValue(bool value) => state = value;
}

final _running = NotifierProvider<_TestFlag, bool>(() => _TestFlag(true));
final _suspended = NotifierProvider<_TestFlag, bool>(() => _TestFlag(false));

/// The default test font draws every glyph a full em wide; figures need real
/// proportions to measure as on a phone.
const _font = 'FusionRoboto';

Iterable<Rect> _paintedBounds(WidgetTester tester, Finder finder) sync* {
  if (tester.widget(finder) is! Text) {
    yield tester.getRect(finder);
    return;
  }
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.descendant(of: finder, matching: find.byType(RichText)),
  )) {
    for (final box in paragraph.getBoxesForSelection(
      TextSelection(
        baseOffset: 0,
        extentOffset: paragraph.text.toPlainText().length,
      ),
    )) {
      yield MatrixUtils.transformRect(
        paragraph.getTransformTo(null),
        box.toRect(),
      );
    }
  }
}

void main() {
  setUpAll(() async {
    final font = FontLoader(_font)..addFont(loadSdkTestFont());
    await font.load();
  });

  test('fusion preserves first position and never restores hidden modules', () {
    final saved = [
      DashboardWidget.profiles,
      DashboardWidget.intranetIp,
      DashboardWidget.currentOutbound,
      DashboardWidget.connectionStats,
      DashboardWidget.outboundMode,
    ];
    final result = fuseDashboard(saved);
    expect(result.map((g) => g.anchor), saved.take(4));
    expect(result[1].members, {
      DashboardWidget.intranetIp,
      DashboardWidget.outboundMode,
    });
    expect(result.expand((g) => g.members).toSet(), saved.toSet());
    expect(result[2].members, {DashboardWidget.currentOutbound});
    expect(result[3].members, {DashboardWidget.connectionStats});
    expect(saved.last, DashboardWidget.outboundMode);
  });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
    double width = 360,
    double? height,
    DashboardDensity density = DashboardDensity.mobile,
    double? densityScale,
    ProviderContainer? existing,
    String? fontFamily,
  }) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container =
        existing ??
        ProviderContainer(
          overrides: [
            profilesProvider.overrideWithValue(const [
              Profile(id: 1, autoUpdateDuration: Duration.zero),
            ]),
            isStartProvider.overrideWith((ref) => ref.watch(_running)),
            suspendProvider.overrideWith((ref) => ref.watch(_suspended)),
            outboundIpProbeProvider.overrideWith(_Ips.new),
            serviceStatusProvider.overrideWith(_Services.new),
            ipQualityProvider.overrideWith(
              (_, _) async => const IpQuality(
                ip: '203.0.113.9',
                source: IpQualitySource.ipLocate,
                type: IpType.residential,
                organization: 'Example Organization',
              ),
            ),
          ],
        );
    globalState.container = container;
    if (existing == null) {
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump();
      });
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('zh', 'CN'),
          theme: fontFamily == null ? null : ThemeData(fontFamily: fontFamily),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                height: height,
                child: MediaQuery.withClampedTextScaling(
                  minScaleFactor: scale,
                  maxScaleFactor: scale,
                  child: DashboardDensityScope(
                    density: density,
                    scale: densityScale ?? scale,
                    child: child is CurrentOutboundCard && height == null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [child],
                          )
                        : child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  testWidgets('traffic adds its lines and figures without adding card height', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final container = await pump(
        tester,
        const CurrentOutboundCard(),
        fontFamily: _font,
      );
      final layout = tester.renderObject<RenderStatusCardLayout>(
        find.byType(StatusCardLayout),
      );
      expect(layout.overlaid, isTrue);
      final body = layout.childAfter(layout.firstChild!)!;
      final originalHeight = body.size.height + 36;
      expect(tester.getSize(find.byType(DashboardCard)).height, originalHeight);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CurrentOutboundCard)),
      );
      final mainParts = [
        find.text(l10n.status),
        find.byType(DashboardChip).first,
        find.text('203.0.113.9'),
        find.byType(EmojiCover),
        find.text(l10n.runTime),
        find.text(l10n.ipOrganization),
        find.text('Example Organization'),
        find.byType(OutboundBubble),
      ];
      final figuresRect = tester.getRect(find.byType(OutboundTrafficFigures));
      final mainRects = [for (final part in mainParts) tester.getRect(part)];
      for (final part in [
        ...mainParts,
        for (var i = 0; i < find.byType(DashboardChip).evaluate().length; i++)
          find.byType(DashboardChip).at(i),
      ]) {
        for (final bound in _paintedBounds(tester, part)) {
          expect(figuresRect.overlaps(bound), isFalse);
        }
      }
      final status = tester.getRect(find.text('状态'));
      final figureTexts = find.descendant(
        of: find.byType(OutboundTrafficFigures),
        matching: find.byType(GlassText),
      );
      expect(figureTexts, findsNWidgets(2));
      final upload = tester.getRect(figureTexts.at(0));
      final download = tester.getRect(figureTexts.at(1));
      expect(upload.height, 10);
      expect(download.height, 10);
      expect(upload.height, lessThan(status.height));
      expect(
        upload.center.dy,
        closeTo(tester.getCenter(find.text(l10n.runTime)).dy, 0.01),
      );
      expect(
        download.center.dy,
        closeTo(
          tester
              .getCenter(
                find.text(getTimeText(container.read(runTimeProvider))),
              )
              .dy,
          0.01,
        ),
      );
      for (final text in tester.widgetList<GlassText>(figureTexts)) {
        expect(text.style?.fontSize, 10);
        expect(text.style?.fontWeight, FontWeight.w400);
      }
      final arrows = tester.widgetList<GlyphIcon>(
        find.descendant(
          of: find.byType(OutboundTrafficFigures),
          matching: find.byType(GlyphIcon),
        ),
      );
      expect(arrows.map((icon) => icon.glyph), [
        AppGlyphs.arrowUp,
        AppGlyphs.arrowDown,
      ]);
      for (final direction in TrafficDirection.values) {
        expect(
          find.descendant(
            of: find.byType(OutboundTrafficFigures),
            matching: find.text(
              direction.labelOf(tester.element(figureTexts.first)),
            ),
          ),
          findsNothing,
        );
      }
      final totals = container.read(totalTrafficProvider);
      final totalValues = [
        for (final direction in TrafficDirection.values)
          trafficAmount(direction.of(totals)),
      ];
      for (final value in totalValues.toSet()) {
        expect(
          find.descendant(
            of: find.byType(OutboundTrafficFigures),
            matching: find.text(value),
          ),
          findsNothing,
        );
        expect(find.bySemanticsLabel(l10n.trafficTotal(value)), findsNothing);
        expect(find.text(l10n.trafficTotal(value)), findsNothing);
      }

      expect(upload.overlaps(status), isFalse);
      expect(download.overlaps(status), isFalse);
      expect(
        tester
            .getRect(find.byType(OutboundTrafficFigures))
            .overlaps(tester.getRect(find.byType(OutboundBubble))),
        isFalse,
      );
      expect(find.byType(LineChart), findsNWidgets(4));
      for (final chart in tester.widgetList<LineChart>(
        find.byType(LineChart),
      )) {
        expect(chart.values, isEmpty);
      }
      container
          .read(trafficsProvider.notifier)
          .addTraffic(const Traffic(up: 1024, down: 4096));
      await tester.pump();
      expect(find.byType(LineChart), findsNWidgets(4));
      final charts = tester.widgetList<LineChart>(find.byType(LineChart));
      expect(charts.map((chart) => chart.minScale).toSet(), {8192.0});
      expect(find.byType(OutboundTrafficFigures), findsOneWidget);
      expect(tester.getSize(find.byType(DashboardCard)).height, originalHeight);
      for (var i = 0; i < mainParts.length; i++) {
        expect(tester.getRect(mainParts[i]), mainRects[i]);
      }
      container.read(trafficsProvider.notifier).clear();
      container.read(trafficsProvider.notifier).addTraffic(const Traffic());
      await tester.pumpAndSettle();
      for (final chart in tester.widgetList<LineChart>(
        find.byType(LineChart),
      )) {
        expect(chart.values, everyElement(0));
      }
      expect(tester.takeException(), null);
    } finally {
      semantics.dispose();
    }
  });

  Future<ProviderContainer> pumpTraffic(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
    double width = 360,
    double? height,
    DashboardDensity density = DashboardDensity.mobile,
    double? densityScale,
    String? fontFamily,
  }) async {
    final container = await pump(
      tester,
      child,
      scale: scale,
      width: width,
      height: height,
      density: density,
      densityScale: densityScale,
      fontFamily: fontFamily,
    );
    container
        .read(trafficsProvider.notifier)
        .addTraffic(const Traffic(up: 1024, down: 2048));
    container.read(totalTrafficProvider.notifier).value = const Traffic(
      up: 4096,
      down: 8 << 20,
    );
    await tester.pump();
    return container;
  }

  List<String> readingOrder(WidgetTester tester) {
    final card = tester.getSemantics(find.byType(DashboardCard));
    bool inCard(SemanticsNode? node) =>
        node != null && (node == card || inCard(node.parent));
    return [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (inCard(node)) node.label,
    ];
  }

  /// Upload before download, with direction and full speed in each stop.
  List<String> trafficStops(
    BuildContext context,
    ProviderContainer container, {
    required String Function(num speed) speed,
  }) {
    final latest = container.read(trafficsProvider).list.last;
    final l10n = AppLocalizations.of(context);
    final stops = [
      l10n.trafficUploadSpeed(speed(latest.up)),
      l10n.trafficDownloadSpeed(speed(latest.down)),
    ];
    expect(stops.toSet(), hasLength(2));
    return stops;
  }

  /// The title once, the state, then what the exit is before the controls
  /// acting on it.
  (List<String>, List<String>) statusStops(
    BuildContext context,
    ProviderContainer container,
  ) {
    final l10n = AppLocalizations.of(context);
    final quality = container
        .read(ipQualityProvider('203.0.113.9'))
        .requireValue;
    final level = '${l10n.ipQualityShort} ${quality.level.label(context)}';
    return (
      [
        l10n.status,
        l10n.running,
        '${quality.type.label(context)}\n$level',
        '${l10n.runTime}\n${getTimeText(container.read(runTimeProvider))}',
        '${l10n.ipOrganization}\nExample Organization',
      ],
      ['${l10n.retry}, GB', '203.0.113.9', l10n.stop],
    );
  }

  for (final (label, width, scale, density, overlay, high) in const [
    ('mobile overlay', 360.0, 1.0, DashboardDensity.mobile, true, false),
    ('mobile large overlay', 328.0, 2.0, DashboardDensity.mobile, true, false),
    (
      'mobile actual full-speed overlay',
      328.0,
      1.15,
      DashboardDensity.mobile,
      true,
      true,
    ),
    (
      'mobile large no-slot append',
      328.0,
      2.0,
      DashboardDensity.mobile,
      false,
      true,
    ),
    ('desktop overlay', 600.0, 0.9, DashboardDensity.standard, true, false),
  ]) {
    testWidgets(
      'a screen reader takes the $label status card in reading order',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          // A desktop card has a fixed height and a density scale of at least
          // one; its header leaves the overlay room only below that text scale.
          final container = await pumpTraffic(
            tester,
            const CurrentOutboundCard(),
            width: width,
            scale: scale,
            height: density.isDesktop ? 208 : null,
            density: density,
            densityScale: density.isDesktop ? 1 : null,
            fontFamily: _font,
          );
          if (high) {
            container
                .read(trafficsProvider.notifier)
                .addTraffic(const Traffic(up: 1048471142, down: 1048471142));
            await tester.pump();
            await tester.pump();
          }
          final layout = tester.renderObject<RenderStatusCardLayout>(
            find.byType(StatusCardLayout),
          );
          expect(layout.footerSlotAvailable, overlay);
          if (!overlay) {
            final body = layout.childAfter(layout.firstChild!)!;
            expect(
              tester.getRect(find.byType(OutboundTrafficFigures)).top,
              closeTo(
                body.localToGlobal(Offset.zero).dy + body.size.height + 8,
                0.01,
              ),
            );
          }
          expect(
            tester
                .renderObject<RenderStatusCardLayout>(
                  find.byType(StatusCardLayout),
                )
                .overlaid,
            overlay,
          );
          final context = tester.element(find.byType(OutboundTrafficFigures));
          final (summary, controls) = statusStops(context, container);
          final traffic = trafficStops(context, container, speed: trafficRate);
          final order = readingOrder(tester);
          expect(
            order,
            overlay
                ? [
                    ...summary.take(2),
                    ...traffic,
                    ...summary.skip(2),
                    ...controls,
                  ]
                : [...summary, ...controls, ...traffic],
            reason: order.join(' / '),
          );
          final retry = find.semantics.byLabel(controls.first);
          expect(
            retry.evaluate().single.getSemanticsData().flagsCollection.isButton,
            isTrue,
          );
          tester.semantics.tap(retry);
          final probe =
              container.read(outboundIpProbeProvider.notifier) as _Ips;
          expect(probe.refreshed, [routedOutbound]);
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  for (final (density, width, height) in const [
    (DashboardDensity.mobile, 360.0, null),
    (DashboardDensity.standard, 600.0, 208.0),
    (DashboardDensity.standard, 1180.0, 208.0),
    (DashboardDensity.compact, 600.0, 176.0),
  ]) {
    testWidgets('the ${density.name} $width status card reads its traffic '
        'where it is drawn', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final container = await pumpTraffic(
          tester,
          const CurrentOutboundCard(),
          width: width,
          height: height,
          density: density,
        );
        final context = tester.element(find.byType(CurrentOutboundCard));
        final (summary, controls) = statusStops(context, container);
        final traffic = trafficStops(context, container, speed: trafficRate);
        final overlaid = tester
            .renderObject<RenderStatusCardLayout>(find.byType(StatusCardLayout))
            .overlaid!;
        final order = readingOrder(tester);
        expect(
          order,
          overlaid
              ? [
                  ...summary.take(2),
                  ...traffic,
                  ...summary.skip(2),
                  ...controls,
                ]
              : [...summary, ...controls, ...traffic],
          reason: order.join(' / '),
        );
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets(
    'service refresh preserves count owner and count events do not refresh services',
    (tester) async {
      final container = await pump(
        tester,
        const ServiceStatusCard(includeStats: true),
      );
      await tester.pump();
      final owner = container.read(serviceStatusProvider.notifier) as _Services;
      final initialWatches = owner.watches;
      final counts = tester.state(find.byType(ConnectionStatsCard));
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ServiceStatusCard)),
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is DashboardIconButton && w.tooltip == l10n.serviceCheckAll,
        ),
      );
      await tester.pump();
      expect(owner.refreshes, 1);
      expect(tester.state(find.byType(ConnectionStatsCard)), same(counts));
      container.read(requestCountProvider.notifier).value = 123;
      container.read(dnsQueryCountProvider.notifier).value = 22;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('123'), findsOneWidget);
      expect(find.text('22'), findsOneWidget);
      expect(owner.watches, initialWatches);
      expect(owner.refreshes, 1);
      expect(tester.state(find.byType(ConnectionStatsCard)), same(counts));
      expect(tester.takeException(), null);
    },
  );

  testWidgets('offscreen background holds samples and catches up on return', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const SingleChildScrollView(
        child: Column(
          children: [
            SizedBox(
              height: 200,
              child: OutboundTrafficBackground(running: true),
            ),
            SizedBox(height: 1600),
          ],
        ),
      ),
    );
    container
        .read(trafficsProvider.notifier)
        .addTraffic(const Traffic(up: 100, down: 300));
    await tester.pump();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -500),
    );
    await tester.pump();
    await tester.pump();
    final held = tester
        .widget<LineChart>(find.byType(LineChart).first)
        .revision;
    container
        .read(trafficsProvider.notifier)
        .addTraffic(const Traffic(up: 200, down: 600));
    await tester.pump();
    expect(
      tester.widget<LineChart>(find.byType(LineChart).first).revision,
      held,
    );
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 500));
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<LineChart>(find.byType(LineChart).first).revision,
      greaterThan(held),
    );
    expect(tester.takeException(), null);
  });

  testWidgets('foreground gaps retain curves and resume at the latest sample', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const SizedBox(
        height: 200,
        child: OutboundTrafficBackground(running: true),
      ),
    );
    container
        .read(trafficsProvider.notifier)
        .addTraffic(const Traffic(up: 1024, down: 4096));
    await tester.pump();
    await tester.pump(fadeTabDuration);
    expect(find.byType(LineChart), findsNWidgets(4));
    List<List<double>> values() => [
      for (final chart in tester.widgetList<LineChart>(find.byType(LineChart)))
        List<double>.of(chart.values),
    ];
    final held = values();
    expect(
      held,
      unorderedEquals([
        [1024.0],
        [1024.0],
        [4096.0],
        [4096.0],
      ]),
    );
    container.read(appVisibleProvider.notifier).value = false;
    await tester.pump();
    container
        .read(trafficsProvider.notifier)
        .addTraffic(const Traffic(up: 2048, down: 8192));
    await tester.pump();
    expect(values(), held);
    expect(tester.binding.transientCallbackCount, 0);
    container.read(appVisibleProvider.notifier).value = true;
    await tester.pump();
    expect(find.byType(LineChart), findsNWidgets(4));
    final resumed = [
      for (final series in held) [...series, series.single * 2],
    ];
    expect(values(), resumed);
    for (final chart in tester.widgetList<LineChart>(find.byType(LineChart))) {
      expect(chart.lift!.value, 1);
    }
    expect(tester.binding.transientCallbackCount, 0);
    container.read(trafficsProvider.notifier).addTraffic(const Traffic());
    await tester.pump();
    expect(container.read(trafficsProvider).list.length, 3);
    expect(values(), [
      for (final series in resumed) [...series, 0.0],
    ]);
    expect(tester.takeException(), null);
  });

  for (final boundary in ['pause', 'stop']) {
    testWidgets('$boundary resume starts a fresh traffic episode', (
      tester,
    ) async {
      final container = await pump(tester, const CurrentOutboundCard());
      container
          .read(trafficsProvider.notifier)
          .addTraffic(const Traffic(up: 1024, down: 4096));
      await tester.pump();
      expect(find.byType(LineChart), findsNWidgets(4));
      double lift() =>
          tester.widget<LineChart>(find.byType(LineChart).first).lift!.value;
      // The first sample raises the curve out of the flat line.
      expect(lift(), 0);
      await tester.pump(fadeTabDuration ~/ 2);
      expect(lift(), inExclusiveRange(0, 1));
      await tester.pump(fadeTabDuration);
      expect(lift(), 1);
      if (boundary == 'pause') {
        container.read(_suspended.notifier).setValue(true);
      } else {
        container.read(_running.notifier).setValue(false);
      }
      await tester.pump();
      await tester.pump(fadeTabDuration ~/ 2);
      expect(lift(), inExclusiveRange(0, 1));
      await tester.pump(fadeTabDuration);
      expect(lift(), 0);
      container
          .read(trafficsProvider.notifier)
          .addTraffic(const Traffic(up: 2048, down: 8192));
      await tester.pump();
      expect(lift(), 0);
      if (boundary == 'pause') {
        container.read(_suspended.notifier).setValue(false);
      } else {
        container.read(_running.notifier).setValue(true);
      }
      await tester.pump();
      for (final chart in tester.widgetList<LineChart>(
        find.byType(LineChart),
      )) {
        expect(chart.values, isEmpty);
      }
      container.read(trafficsProvider.notifier).addTraffic(const Traffic());
      await tester.pump();
      expect(container.read(trafficsProvider).list.length, 3);
      for (final chart in tester.widgetList<LineChart>(
        find.byType(LineChart),
      )) {
        expect(chart.values, [0]);
      }
      expect(tester.takeException(), null);
    });
  }

  for (final width in [328.0, 412.0]) {
    testWidgets(
      'phone status keeps full speed and body geometry at 1.15 text scale and $width width',
      (tester) async {
        const scale = 1.15;
        final container = await pumpTraffic(
          tester,
          const CurrentOutboundCard(showTraffic: false),
          scale: scale,
          width: width,
          fontFamily: _font,
        );
        container
            .read(trafficsProvider.notifier)
            .addTraffic(const Traffic(up: 1048471142, down: 1048471142));
        await tester.pump();
        await tester.pump();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(DashboardCard)),
        );
        final mainParts = [
          find.text('状态'),
          find.byType(DashboardChip).first,
          find.text('203.0.113.9'),
          find.byType(EmojiCover),
          find.byType(OutboundBubble),
          find.text(l10n.runTime),
          find.text(l10n.ipOrganization),
          find.text('Example Organization'),
          find.byTooltip(l10n.stop),
        ];
        final mainBefore = [for (final part in mainParts) tester.getRect(part)];
        final cardBefore = tester.getRect(find.byType(DashboardCard));
        final beforeLayout = tester.renderObject<RenderStatusCardLayout>(
          find.byType(StatusCardLayout),
        );
        final beforeBody = beforeLayout.childAfter(beforeLayout.firstChild!)!;
        final bodyBefore =
            beforeBody.localToGlobal(Offset.zero) & beforeBody.size;
        await pump(
          tester,
          const CurrentOutboundCard(),
          scale: scale,
          width: width,
          fontFamily: _font,
          existing: container,
        );
        final layout = tester.renderObject<RenderStatusCardLayout>(
          find.byType(StatusCardLayout),
        );
        expect(layout.overlaid, isTrue);
        expect(layout.footerSlotAvailable, isTrue);
        final body = layout.childAfter(layout.firstChild!)!;
        final bodyRect = body.localToGlobal(Offset.zero) & body.size;
        expect(bodyRect, bodyBefore);
        expect(tester.getRect(find.byType(DashboardCard)), cardBefore);
        expect([
          for (final part in mainParts) tester.getRect(part),
        ], mainBefore);
        final figures = tester.getRect(find.byType(OutboundTrafficFigures));
        final chip = tester.getRect(find.byType(DashboardChip).first);
        final flag = tester.getRect(find.byType(OutboundBubble));
        final button = tester.getRect(
          find.byTooltip(
            AppLocalizations.of(
              tester.element(find.byType(DashboardCard)),
            ).stop,
          ),
        );
        for (final part in mainParts) {
          final rect = tester.getRect(part);
          expect(bodyRect.intersect(rect), rect, reason: '$part');
        }
        expect(
          tester.getSize(find.byType(DashboardCard)).height,
          body.size.height + 36,
        );
        final speeds = find.descendant(
          of: find.byType(OutboundTrafficFigures),
          matching: find.byType(GlassText),
        );
        expect(speeds, findsNWidgets(2));
        for (final element in speeds.evaluate()) {
          final text = element.widget as GlassText;
          expect(text.data, '999.9 MB/s');
          expect(text.style?.fontSize, 10);
          expect(text.style?.fontWeight, FontWeight.w400);
          expect(
            tester.getSize(find.byWidget(text)).height,
            (10 * scale).ceilToDouble(),
          );
        }
        expect(
          figures.overlaps(chip),
          isFalse,
          reason: 'figures=$figures chip=$chip',
        );
        expect(
          figures.overlaps(flag),
          isFalse,
          reason: 'figures=$figures flag=$flag',
        );
        final buttonPaint = tester
            .renderObjectList<RenderCustomPaint>(
              find.descendant(
                of: find.byTooltip(l10n.stop),
                matching: find.byType(CustomPaint),
              ),
            )
            .where((paint) => paint.painter is OutboundDropletPainter)
            .single;
        final buttonPainter = buttonPaint.painter! as OutboundDropletPainter;
        final buttonPath = buttonPainter
            .pathOf(buttonPaint.size)
            .transform(buttonPaint.getTransformTo(null).storage);
        final buttonBounds = buttonPath.getBounds();
        expect(buttonBounds.isEmpty, isFalse);
        expect(
          [
            buttonBounds.left,
            buttonBounds.top,
            buttonBounds.right,
            buttonBounds.bottom,
          ].every((coordinate) => coordinate.isFinite),
          isTrue,
        );
        final buttonVisualCenter = buttonPaint.localToGlobal(
          buttonPaint.size.center(Offset.zero),
        );
        expect(buttonPath.contains(buttonVisualCenter), isTrue);
        final speedParts = <Rect>[
          for (final element in speeds.evaluate())
            ..._paintedBounds(tester, find.byWidget(element.widget)),
          for (final paint
              in tester
                  .renderObjectList<RenderCustomPaint>(
                    find.descendant(
                      of: find.byType(OutboundTrafficFigures),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .where((paint) => paint.painter is GlyphPainter))
            MatrixUtils.transformRect(
              paint.getTransformTo(null),
              (paint.painter! as GlyphPainter).paintedBounds(
                paint.size,
                pixelRatio: tester.view.devicePixelRatio,
              ),
            ),
        ];
        expect(speedParts, hasLength(4));
        Rect overlapWithButton(Rect part) => Path.combine(
          PathOperation.intersect,
          buttonPath,
          Path()..addRect(part),
        ).getBounds();
        final control = speedParts[0].shift(
          buttonVisualCenter - speedParts[0].center,
        );
        expect(overlapWithButton(control).isEmpty, isFalse);
        for (final part in speedParts) {
          final overlap = overlapWithButton(part);
          expect(
            overlap.isEmpty,
            isTrue,
            reason:
                'speed=$part button=$button path=$buttonBounds phase=${buttonPainter.phase} overlap=$overlap',
          );
        }
        expect(tester.takeException(), null);
      },
    );
  }
}
