import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/providers/ui_sampling.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:prism_ui/line_chart.dart' show LineChartSeries;

import 'card.dart';

const _minSpeedScale = 8 * 1024.0;

const _chartBleed = 3.0;
const _uploadInkShare = 0.45;

enum TrafficDirection {
  upload,
  download;

  num of(Traffic traffic) => this == upload ? traffic.up : traffic.down;

  Glyph get glyph => this == upload ? AppGlyphs.arrowUp : AppGlyphs.arrowDown;

  Color colorOf(BuildContext context) => this == upload
      ? DashboardColors.of(context).series2
      : context.colorScheme.primary;

  Color glyphColorOf(BuildContext context) => this == upload
      ? context.colorScheme.onSurfaceVariant
      : context.colorScheme.primary;

  String labelOf(BuildContext context) => this == upload
      ? context.appLocalizations.upload
      : context.appLocalizations.download;
}

String _speedUnit(TrafficShow show) => '${show.unit}/s';

class _Figure extends StatelessWidget {
  const _Figure({
    required this.show,
    required this.unit,
    required this.style,
    required this.unitStyle,
  });

  final TrafficShow show;
  final String unit;
  final AppTextStyle style;
  final AppTextStyle unitStyle;

  @override
  Widget build(BuildContext context) {
    final ink = context.colorScheme.onSurface;
    final text = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: show.value,
            style: DashboardText.figure(context, style),
          ),
          TextSpan(
            text: ' $unit',
            style: DashboardText.unit(context, unitStyle),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.clip,
    );
    return GlassInk(source: ink, role: GlassInkRole.title, child: text);
  }
}

class _SpeedChart extends LineChart {
  _SpeedChart(
    TrafficDirection direction,
    this.traffics, {
    super.minScale = _minSpeedScale,
    required super.part,
    required super.color,
    required super.values,
    required super.series,
  }) : super.monotone(
         key: ValueKey((direction, part)),
         revision: traffics.revision,
         capacity: traffics.maxLength,
       );

  final FixedList<Traffic> traffics;

  @override
  int? appendedSince(_SpeedChart previous) {
    if (revision == previous.revision && traffics != previous.traffics) {
      return null;
    }
    return super.appendedSince(previous);
  }
}

class _TrafficCurves extends StatefulWidget {
  const _TrafficCurves({
    required this.directions,
    required this.samples,
    this.scale = _minSpeedScale,
    this.opacity = 1,
  });

  final List<TrafficDirection> directions;
  final FixedList<Traffic> samples;
  final double scale;
  final double opacity;

  @override
  State<_TrafficCurves> createState() => _TrafficCurvesState();
}

class _TrafficCurvesState extends State<_TrafficCurves> {
  final _series = <TrafficDirection, LineChartSeries>{};
  final _values = <TrafficDirection, List<double>>{};
  FixedList<Traffic>? _projectedSamples;
  bool? _split;

  @override
  Widget build(BuildContext context) {
    final ink = context.colorScheme.onSurface;
    final samplesBackdrop =
        ImageFilter.isShaderFilterSupported &&
        GlassForeground.colorsInk(context, ink, icon: true);
    final samples = widget.samples;
    final directions = widget.directions;
    if (samples != _projectedSamples) {
      _values.clear();
      _projectedSamples = samples;
    }
    if (samplesBackdrop != _split) {
      // Changing chart layers remounts their history at the current window.
      _series.clear();
      _split = samplesBackdrop;
    }
    _series.removeWhere((direction, _) => !directions.contains(direction));
    LineChart chart(
      TrafficDirection direction,
      LineChartPart part,
      Color color,
    ) => _SpeedChart(
      direction,
      samples,
      minScale: widget.scale,
      part: part,
      color: color.withValues(alpha: color.a * widget.opacity),
      values: _values.putIfAbsent(
        direction,
        () => [
          for (final sample in samples.list) direction.of(sample).toDouble(),
        ],
      ),
      series: _series.putIfAbsent(direction, LineChartSeries.new),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        for (final direction in directions)
          chart(
            direction,
            samplesBackdrop ? LineChartPart.fill : LineChartPart.both,
            direction.colorOf(context),
          ),
        if (samplesBackdrop)
          GlassInk(
            source: ink,
            role: GlassInkRole.icon,
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final direction in directions)
                  chart(
                    direction,
                    LineChartPart.stroke,
                    directions.length > 1 &&
                            direction == TrafficDirection.upload
                        ? ink.withValues(alpha: ink.a * _uploadInkShare)
                        : ink,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

bool _trafficVisible(BuildContext context, WidgetRef ref) =>
    ref.watch(uiSamplingProvider) &&
    isPageActiveOf(context) &&
    (ModalRoute.isCurrentOf(context) ?? true);

FixedList<Traffic> _statusSamples(BuildContext context, WidgetRef ref) =>
    _trafficVisible(context, ref)
    ? ref.watch(trafficsProvider)
    : ref.read(trafficsProvider);

Traffic? _latestSample(FixedList<Traffic> samples) =>
    samples.length == 0 ? null : samples[samples.length - 1];

class StatusTrafficCurves extends ConsumerWidget {
  const StatusTrafficCurves({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final samples = _statusSamples(context, ref);
    if (samples.length == 0) return const SizedBox.shrink();
    final scale = samples.list.fold<double>(
      _minSpeedScale,
      (peak, sample) => math.max(
        peak,
        math.max(sample.up.toDouble(), sample.down.toDouble()),
      ),
    );
    final opacity = MediaQuery.highContrastOf(context) ? 0.12 : 0.34;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: _TrafficCurves(
          directions: TrafficDirection.values,
          samples: samples,
          scale: scale,
          opacity: opacity,
        ),
      ),
    );
  }
}

class StatusTrafficReadings extends ConsumerWidget {
  const StatusTrafficReadings({
    super.key,
    required this.labelHeight,
    required this.valueHeight,
    required this.lineGap,
  });

  final double labelHeight;
  final double valueHeight;
  final double lineGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sample = trafficsProvider.select(_latestSample);
    final latest = _trafficVisible(context, ref)
        ? ref.watch(sample)
        : ref.read(sample);
    final ink = context.colorScheme.onSurface;
    final samplesBackdrop =
        ImageFilter.isShaderFilterSupported &&
        GlassForeground.colorsInk(context, ink);
    final style = AppTextStyle.custom(context, size: 10, leading: 10).toTabular;
    final format = NumberFormat.decimalPattern(
      Localizations.maybeLocaleOf(context)?.toLanguageTag(),
    )..maximumFractionDigits = 1;
    final rows = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: lineGap,
      children: [
        for (final direction in TrafficDirection.values)
          _StatusRate(
            direction: direction,
            rate: latest == null ? null : direction.of(latest).traffic,
            format: format,
            style: samplesBackdrop ? style.copyWith(color: ink) : style,
            minHeight: direction == TrafficDirection.upload
                ? labelHeight
                : valueHeight,
          ),
      ],
    );
    if (!samplesBackdrop) return rows;
    return GlassInk(
      source: ink,
      role: GlassInkRole.small,
      child: LiquidGlassScope(
        enabled: LiquidGlassScope.of(context),
        foregroundEnabled: false,
        quality: LiquidGlassScope.qualityOf(context),
        child: rows,
      ),
    );
  }
}

class _StatusRate extends StatelessWidget {
  const _StatusRate({
    required this.direction,
    required this.rate,
    required this.format,
    required this.style,
    required this.minHeight,
  });

  final TrafficDirection direction;
  final TrafficShow? rate;
  final NumberFormat format;
  final TextStyle style;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final rate = this.rate;
    final value = rate == null
        ? '—'
        : '${format.format(num.parse(rate.value))} ${_speedUnit(rate)}';
    return Semantics(
      label: direction.labelOf(context),
      value: rate == null ? context.appLocalizations.noData : value,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            GlyphIcon(
              direction.glyph,
              size: MediaQuery.textScalerOf(context).scale(10),
              color: style.color,
            ),
            Flexible(
              child: GlassText(value, textAlign: TextAlign.end, style: style),
            ),
          ],
        ),
      ),
    );
  }
}

/// The upload or the download on its own desktop card.
class SpeedCard extends ConsumerWidget {
  const SpeedCard({super.key, required this.direction});

  final TrafficDirection direction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final compact = density.isCompact;
    final scale = DashboardDensityScope.scaleOf(context);
    final padding = dashboardCardPadding(density);
    final appLocalizations = context.appLocalizations;
    final visible = _trafficVisible(context, ref);
    final traffics = visible
        ? ref.watch(trafficsProvider)
        : ref.read(trafficsProvider);
    final directionTotal = totalTrafficProvider.select(direction.of);
    final total = visible
        ? ref.watch(directionTotal)
        : ref.read(directionTotal);
    final current = direction.of(traffics.list.safeLast(const Traffic()));
    final peak = traffics.list.fold<num>(
      0,
      (peak, traffic) => math.max(peak, direction.of(traffic)),
    );
    final speed = current.traffic;
    return DashboardCard(
      padding: EdgeInsets.zero,
      semanticLabel: direction.labelOf(context),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            left: -_chartBleed,
            right: -_chartBleed,
            bottom: -_chartBleed,
            height: compact ? 62 : 88,
            child: _TrafficCurves(directions: [direction], samples: traffics),
          ),
          Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 24 * scale,
                  child: Row(
                    spacing: 8,
                    children: [
                      GlyphIcon(
                        direction.glyph,
                        size: 18,
                        color: direction.glyphColorOf(context),
                      ),
                      GlassText(
                        direction.labelOf(context),
                        maxLines: 1,
                        style: DashboardText.cardTitle(context),
                      ),
                      Expanded(
                        child: GlassText(
                          appLocalizations.trafficPeak(
                            '${dashboardTraffic(peak)}/s',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: DashboardText.label(context),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 6 : 10),
                _Figure(
                  show: speed,
                  unit: _speedUnit(speed),
                  style: compact
                      ? AppTextStyle.largeTitle
                      : AppTextStyle.display,
                  unitStyle: AppTextStyle.subheadline,
                ),
                const SizedBox(height: 2),
                GlassText(
                  appLocalizations.trafficTotal(dashboardTraffic(total)),
                  maxLines: 1,
                  style: DashboardText.label(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The phone's single card: both directions side by side.
class NetworkSpeedCard extends ConsumerWidget {
  const NetworkSpeedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = _trafficVisible(context, ref);
    final traffics = visible
        ? ref.watch(trafficsProvider)
        : ref.read(trafficsProvider);
    final total = visible
        ? ref.watch(totalTrafficProvider)
        : ref.read(totalTrafficProvider);
    final latest = traffics.list.safeLast(const Traffic());
    final tiles = Row(
      spacing: 10,
      children: [
        for (final direction in TrafficDirection.values)
          Expanded(
            child: _SpeedTile(
              direction: direction,
              speed: direction.of(latest),
              total: direction.of(total),
              traffics: traffics,
            ),
          ),
      ],
    );
    return DashboardCard(
      semanticLabel: context.appLocalizations.networkSpeed,
      child: Column(
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.speed,
            title: context.appLocalizations.networkSpeed,
          ),
          const SizedBox(height: 12),
          tiles,
        ],
      ),
    );
  }
}

/// Keeps one shape at every width, growing only when the text needs more. The
/// chart fills the tile under the title row, behind the figure and the total.
class _SpeedTile extends StatelessWidget {
  const _SpeedTile({
    required this.direction,
    required this.speed,
    required this.total,
    required this.traffics,
  });

  final TrafficDirection direction;
  final num speed;
  final num total;
  final FixedList<Traffic> traffics;

  static const _aspectRatio = 1.45;
  static const _padding = EdgeInsets.fromLTRB(16, 14, 16, 12);
  static const _titleGap = 4.0;
  static const _bleed = 2.0;

  @override
  Widget build(BuildContext context) {
    final color = direction.glyphColorOf(context);
    final show = speed.traffic;
    final scale = DashboardDensityScope.scaleOf(context);
    final chartTop =
        _padding.top + _titleGap + AppTextStyle.footnote.leading * scale;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Container(
          constraints: BoxConstraints(
            minHeight: constraints.maxWidth / _aspectRatio,
          ),
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: DashboardColors.of(context).tone,
            shape: AppShape.all(DashboardCorner.mobileBlock),
          ),
          child: Stack(
            children: [
              Positioned(
                left: -_bleed,
                right: -_bleed,
                top: chartTop,
                bottom: -_bleed,
                child: _TrafficCurves(
                  directions: [direction],
                  samples: traffics,
                ),
              ),
              Padding(
                padding: _padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: 4,
                      children: [
                        GlyphIcon(direction.glyph, size: 16, color: color),
                        Flexible(
                          child: GlassText(
                            direction.labelOf(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote
                                .of(context, emphasized: true)
                                .copyWith(
                                  color: context.colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: _titleGap),
                    _Figure(
                      show: show,
                      unit: _speedUnit(show),
                      style: AppTextStyle.title1,
                      unitStyle: AppTextStyle.footnote,
                    ),
                    GlassText(
                      context.appLocalizations.trafficTotal(
                        dashboardTraffic(total),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardText.label(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
