import 'dart:math' as math;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'current_outbound.dart';
import 'current_outbound_toggle.dart';
import 'run_status.dart';
import 'status_backdrop.dart';
import 'status_metrics.dart';
import 'su_access_glow.dart';
import 'traffic.dart';

typedef _Button = ({double size, double slot, double end});

_Button _buttonOf(StatusCardStyle style, DashboardDensity density) =>
    switch ((density, style)) {
      (DashboardDensity.standard, _) => (size: 104, slot: 120, end: 22),
      (DashboardDensity.compact, _) => (size: 84, slot: 100, end: 20),
      (DashboardDensity.mobile, StatusCardStyle.classic) => (
        size: 88,
        slot: 88,
        end: 16,
      ),
      (DashboardDensity.mobile, StatusCardStyle.bloom) => (
        size: 100,
        slot: 100,
        end: 18,
      ),
    };

CookieBackdrop _cookieOf(DashboardDensity density, {required bool running}) {
  final (size, end, top) = switch (density) {
    DashboardDensity.standard => (290.0, -64.0, -87.0),
    DashboardDensity.compact => (250.0, -64.0, -75.0),
    DashboardDensity.mobile => (240.0, -60.0, -66.0),
  };
  return CookieBackdrop(running: running, size: size, end: end, top: top);
}

Widget _statusBackdrop(
  BuildContext context,
  StatusCardStyle style,
  DashboardDensity density,
  _Button button, {
  required bool droplet,
  required bool running,
}) {
  final glassDroplet =
      droplet && AeroAppearance.materialOf(context) != LiquidGlassMode.none;
  return ClipRSuperellipse(
    borderRadius: AppRadius.all(dashboardCardRadius(density)),
    child: switch (style) {
      StatusCardStyle.classic => _cookieOf(density, running: running),
      StatusCardStyle.bloom when glassDroplet => const SizedBox.expand(),
      StatusCardStyle.bloom => GlowBackdrop(
        running: running,
        centerFromEnd: button.end + button.slot / 2,
        buttonSize: button.size,
      ),
    },
  );
}

Widget _startControl(
  _Button button, {
  required StatusCardStyle style,
  required bool droplet,
  required bool running,
  required bool suspended,
}) => Padding(
  padding: EdgeInsetsDirectional.only(end: button.end),
  child: SizedBox(
    width: button.slot,
    child: Center(
      child: style == StatusCardStyle.classic || droplet
          ? OutboundStartToggle(
              size: button.size,
              running: running,
              suspended: suspended,
              droplet: droplet,
            )
          : BloomStartToggle(
              size: button.size,
              running: running,
              suspended: suspended,
            ),
    ),
  ),
);

/// The card with the start button. Its [StatusCardStyle] sets how it looks;
/// whether the exit address is looked up sets what it says.
class StatusCard extends ConsumerWidget {
  const StatusCard({
    super.key,
    this.style,
    this.preview = false,
    this.aeroveMobile = false,
  });

  /// Drawn in place of the saved style.
  final StatusCardStyle? style;

  /// A preview shows an example exit address and looks nothing up.
  final bool preview;
  final bool aeroveMobile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final saved = ref.watch(
      appSettingProvider.select((state) => state.statusCardStyle),
    );
    final style = this.style ?? saved;
    final exitAddress = ref.watch(
      appSettingProvider.select((state) => state.statusCardExitAddress),
    );
    final running = ref.watch(isStartProvider);
    final suspended = running && ref.watch(servicePausedProvider);
    final active =
        ref.watch(
          androidServiceViewProvider.select(
            (s) => s.last == null ? null : s.last!.run != null,
          ),
        ) ??
        running;
    final animate =
        ref.watch(androidServiceViewProvider.select((s) => s.animation)) ??
        running;
    final metrics = statusMetricsOf(density);
    final droplet = aeroveMobile && style == StatusCardStyle.bloom;
    final button = droplet
        ? _buttonOf(StatusCardStyle.classic, DashboardDensity.mobile)
        : _buttonOf(style, density);
    final radius = dashboardCardRadius(density);
    final header = StatusCardHeader(running: running, suspended: suspended);
    final summary = Row(
      spacing: metrics.gap,
      children: [
        Expanded(
          child: !exitAddress
              ? RunTimeStatusContent(header: header)
              : preview
              ? ExitStatusPreview(
                  header: header,
                  running: active,
                  suspended: suspended,
                )
              : ExitStatusContent(
                  header: header,
                  running: active,
                  suspended: suspended,
                ),
        ),
        _startControl(
          button,
          style: style,
          droplet: droplet,
          running: animate,
          suspended: suspended,
        ),
      ],
    );
    final scaler = MediaQuery.textScalerOf(context);
    final labelHeight = _lineHeight(scaler, AppTextStyle.caption1);
    final valueHeight = _lineHeight(scaler, AppTextStyle.subheadline);
    const lineGap = 2.0;
    final backdrop = _statusBackdrop(
      context,
      style,
      density,
      button,
      droplet: droplet,
      running: animate,
    );
    final content = preview
        ? Stack(
            children: [
              Positioned.fill(child: backdrop),
              summary,
            ],
          )
        : _StatusReadingsLayout(
            geometry: (
              direction: Directionality.of(context),
              end: radius / 2,
              bottom: metrics.padding.bottom,
              footerHeight: labelHeight + lineGap + valueHeight,
              firstInkInset: (labelHeight - scaler.scale(10)) / 2,
              bodyEnd: button.end + button.slot + metrics.gap,
              button: button,
              buttonRadius:
                  button.size /
                  2 *
                  (!animate && style == StatusCardStyle.bloom && !droplet
                      ? BloomStartToggle.closedShare
                      : 1),
            ),
            children: [
              backdrop,
              ClipRSuperellipse(
                borderRadius: AppRadius.all(radius),
                child: const StatusTrafficCurves(),
              ),
              summary,
              StatusTrafficReadings(
                labelHeight: labelHeight,
                valueHeight: valueHeight,
                lineGap: lineGap,
              ),
            ],
          );
    if (!suAccessGlowShown) {
      return DashboardCard(
        padding: EdgeInsets.zero,
        semanticLabel: context.appLocalizations.status,
        child: content,
      );
    }
    return SuAccessGlow(
      granted: ref.watch(rootAccessProvider).value ?? false,
      shape: AppShape.all(radius),
      child: content,
    );
  }
}

double _lineHeight(TextScaler scaler, AppTextStyle style) =>
    (scaler.scale(style.size) * style.leading / style.size).roundToDouble();

typedef _ReadingGeometry = ({
  TextDirection direction,
  double end,
  double bottom,
  double footerHeight,
  double firstInkInset,
  double bodyEnd,
  _Button button,
  double buttonRadius,
});

class _StatusReadingsLayout extends MultiChildRenderObjectWidget {
  const _StatusReadingsLayout({
    required this.geometry,
    required super.children,
  });

  final _ReadingGeometry geometry;

  @override
  _RenderStatusReadings createRenderObject(BuildContext context) =>
      _RenderStatusReadings(geometry);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStatusReadings renderObject,
  ) {
    renderObject.geometry = geometry;
  }
}

class _StatusReadingParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderStatusReadings extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StatusReadingParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StatusReadingParentData> {
  _RenderStatusReadings(this._geometry);

  _ReadingGeometry _geometry;
  set geometry(_ReadingGeometry value) {
    if (value == _geometry) return;
    _geometry = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StatusReadingParentData) {
      child.parentData = _StatusReadingParentData();
    }
  }

  @override
  void performLayout() {
    final backdrop = firstChild!;
    final curves = childAfter(backdrop)!;
    final body = childAfter(curves)!;
    final rates = lastChild!;
    body.layout(constraints, parentUsesSize: true);
    final width = body.size.width;
    final g = _geometry;
    final inset = g.end.clamp(0, width / 4).toDouble();
    rates.layout(
      BoxConstraints(maxWidth: width - 2 * inset),
      parentUsesSize: true,
    );
    var top = body.size.height - g.bottom - g.footerHeight;
    final occupied = rates.size.width + inset;
    final buttonCenter = g.button.end + g.button.slot / 2;
    final reach = math.max(0.0, buttonCenter - occupied);
    // Only clear the curved part of the toggle that the readings reach.
    if (reach < g.buttonRadius) {
      final cleared =
          body.size.height / 2 +
          math.sqrt(g.buttonRadius * g.buttonRadius - reach * reach) -
          g.firstInkInset;
      top = math.max(top, cleared);
    }
    final fits =
        occupied <= g.bodyEnd &&
        top + rates.size.height <= body.size.height - inset / 2;
    if (!fits) {
      final extra = rates.size.height + g.bottom;
      if (constraints.hasBoundedHeight) {
        body.layout(
          constraints.tighten(
            height: (body.size.height - extra)
                .clamp(0, constraints.maxHeight)
                .toDouble(),
          ),
          parentUsesSize: true,
        );
      }
      top = body.size.height;
      size = constraints.constrain(Size(width, top + extra));
    } else {
      size = body.size;
    }
    backdrop.layout(BoxConstraints.tight(body.size));
    curves.layout(BoxConstraints.tight(size));
    final x = g.direction == TextDirection.ltr
        ? width - inset - rates.size.width
        : inset;
    (rates.parentData! as _StatusReadingParentData).offset = Offset(x, top);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The title the status card opens with, beside the tunnel's state.
class StatusCardHeader extends StatelessWidget {
  const StatusCardHeader({
    super.key,
    required this.running,
    required this.suspended,
  });

  final bool running;
  final bool suspended;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final (label, tone) = suspended
        ? (appLocalizations.suspended, DashboardChipTone.warn)
        : running
        ? (appLocalizations.running, DashboardChipTone.ok)
        : (appLocalizations.notRunning, DashboardChipTone.idle);
    return DashboardCardHeader(
      glyph: AppGlyphs.status,
      title: appLocalizations.status,
      leading: [DashboardChip(label: label, tone: tone, dot: running)],
      scalesDown: true,
    );
  }
}
