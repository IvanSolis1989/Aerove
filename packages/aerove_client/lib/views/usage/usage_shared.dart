import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

String usageRangeTitle(BuildContext context, UsageRange range) {
  final l = context.appLocalizations;
  final named = switch ((range.period, range.offset)) {
    (UsagePeriod.day, 0) => l.usageToday,
    (UsagePeriod.day, 1) => l.usageYesterday,
    (UsagePeriod.week, 0) => l.usageThisWeek,
    (UsagePeriod.week, 1) => l.usageLastWeek,
    (UsagePeriod.month, 0) => l.usageThisMonth,
    (UsagePeriod.month, 1) => l.usageLastMonth,
    _ => null,
  };
  if (named != null) {
    return named;
  }
  final material = MaterialLocalizations.of(context);
  return switch (range.period) {
    UsagePeriod.day => material.formatFullDate(range.first),
    UsagePeriod.week =>
      '${material.formatMediumDate(range.first)} – '
          '${material.formatMediumDate(range.last)}',
    UsagePeriod.month => material.formatMonthYear(range.first),
  };
}

String usageBarTitle(BuildContext context, UsageRange range, int index) {
  final date = range.dateOfBar(index);
  final material = MaterialLocalizations.of(context);
  if (range.period == UsagePeriod.day) {
    final hour = index.toString().padLeft(2, '0');
    final next = (index + 1).toString().padLeft(2, '0');
    return '${material.formatFullDate(date)} $hour:00 – $next:00';
  }
  return material.formatFullDate(date);
}

String usageShownName(
  AppLocalizations l,
  UsageDimension dimension,
  String name, {
  String? label,
}) {
  if (name.isEmpty) {
    return switch (dimension) {
      UsageDimension.app => l.usageUnknownApp,
      UsageDimension.domain => l.usageUnknownDomain,
      UsageDimension.host => l.usageUnknownHost,
      UsageDimension.node => l.usageUnknownNode,
    };
  }
  if (dimension == UsageDimension.node && name == 'DIRECT') {
    return l.direct;
  }
  return label ?? name;
}

/// The other dimensions summarized under one selected name.
List<UsageDimension> usageDetailDimensions(UsageDimension dimension) =>
    switch (dimension) {
      UsageDimension.app => const [
        UsageDimension.domain,
        UsageDimension.host,
        UsageDimension.node,
      ],
      UsageDimension.domain => const [
        UsageDimension.app,
        UsageDimension.host,
        UsageDimension.node,
      ],
      UsageDimension.host => const [
        UsageDimension.app,
        UsageDimension.domain,
        UsageDimension.node,
      ],
      UsageDimension.node => const [
        UsageDimension.app,
        UsageDimension.domain,
        UsageDimension.host,
      ],
    };

class UsageCard extends StatelessWidget {
  const UsageCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CommonCard(
      radius: AppCorner.xl,
      padding: const EdgeInsets.all(18),
      child: child,
    );
  }
}

class UsageSummary extends StatelessWidget {
  const UsageSummary({
    super.key,
    required this.sum,
    required this.range,
    required this.bars,
    required this.selected,
    this.onSelect,
  });

  final UsageSum sum;
  final UsageRange range;
  final List<UsageSum> bars;
  final int? selected;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final secondary = AppTextStyle.footnote
        .of(context)
        .toTabular
        .copyWith(color: colorScheme.onSurfaceVariant);
    final selected = this.selected;
    return UsageCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 16,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.totalTraffic, style: secondary),
                    const SizedBox(height: 2),
                    Text(
                      trafficAmount(sum.total),
                      maxLines: 1,
                      style: AppTextStyle.largeTitle
                          .of(context)
                          .toTabular
                          .copyWith(color: colorScheme.onSurface),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        _Figure(
                          glyph: AppGlyphs.arrowDown,
                          label: l.download,
                          value: trafficAmount(sum.down),
                        ),
                        _Figure(
                          glyph: AppGlyphs.arrowUp,
                          label: l.upload,
                          value: trafficAmount(sum.up),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Semantics(
                label: l.usageProxyShare(sum.proxyPercent),
                child: SizedBox.square(
                  dimension: 66,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 62,
                        child: CircularProgressIndicator(
                          value: sum.proxyPercent / 100,
                          strokeWidth: 7,
                          strokeCap: StrokeCap.round,
                          backgroundColor: SurfaceLevel.inset.colorOf(
                            colorScheme,
                          ),
                          color: colorScheme.primary,
                        ),
                      ),
                      Text(
                        '${sum.proxyPercent}%',
                        style: AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .toTabular,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: _FigureCard(
                  label: l.usageProxy,
                  value: trafficAmount(sum.proxy),
                  color: colorScheme.primary,
                ),
              ),
              Expanded(
                child: _FigureCard(
                  label: l.direct,
                  value: trafficAmount(sum.direct),
                  color: DashboardColors.of(context).series2,
                ),
              ),
            ],
          ),
          if (bars.isNotEmpty) ...[
            const SizedBox(height: 18),
            UsageBars(
              range: range,
              bars: bars,
              selected: selected,
              onSelect: onSelect,
            ),
            if (selected != null) ...[
              const SizedBox(height: 8),
              Text(usageBarTitle(context, range, selected), style: secondary),
            ],
          ],
          const SizedBox(height: 10),
          Text(l.usagePrivacyNote, style: secondary),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.glyph,
    required this.label,
    required this.value,
  });

  final Glyph glyph;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyle.footnote
        .of(context)
        .toTabular
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    return Semantics(
      label: '$label $value',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          GlyphIcon(glyph, size: 14, color: style.color),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _FigureCard extends StatelessWidget {
  const _FigureCard({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final secondary = AppTextStyle.footnote
        .of(context)
        .toTabular
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: ShapeDecoration(
        color: SurfaceLevel.inset.colorOf(context.colorScheme),
        shape: AppShape.all(AppCorner.md),
      ),
      child: Row(
        spacing: 8,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: secondary),
                Text(
                  value,
                  maxLines: 1,
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .toTabular,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class UsageBars extends StatelessWidget {
  const UsageBars({
    super.key,
    required this.range,
    required this.bars,
    required this.selected,
    this.onSelect,
  });

  final UsageRange range;
  final List<UsageSum> bars;
  final int? selected;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final peak = bars.fold<int>(0, (value, bar) => math.max(value, bar.total));
    final colorScheme = context.colorScheme;
    final l = context.appLocalizations;
    final material = MaterialLocalizations.of(context);
    final narrowWeekdays = material.narrowWeekdays;
    return SizedBox(
      height: 92,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: range.period == UsagePeriod.week ? 8 : 2,
        children: [
          for (var index = 0; index < bars.length; index++)
            Expanded(
              child: Semantics(
                label: usageBarTitle(context, range, index),
                selected: selected == index,
                button: onSelect != null,
                child: InkWell(
                  borderRadius: AppRadius.sm,
                  onTap: onSelect == null ? null : () => onSelect!(index),
                  child: Column(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: ClipRRect(
                            borderRadius: AppRadius.top(AppCorner.sm),
                            child: SizedBox(
                              width: double.infinity,
                              height: peak == 0
                                  ? 0
                                  : 64 * bars[index].total / peak,
                              child: _BarFill(
                                sum: bars[index],
                                selected: selected == null || selected == index,
                                color: colorScheme.primary,
                                directColor: DashboardColors.of(
                                  context,
                                ).series2,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      SizedBox(
                        height: 14,
                        child: Text(
                          _barLabel(
                            context,
                            range,
                            index,
                            narrowWeekdays,
                            material,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          textAlign: TextAlign.center,
                          style: AppTextStyle.caption2
                              .of(context)
                              .copyWith(
                                color: selected == index
                                    ? colorScheme.onSurface
                                    : colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _barLabel(
    BuildContext context,
    UsageRange range,
    int index,
    List<String> narrowWeekdays,
    MaterialLocalizations material,
  ) {
    return switch (range.period) {
      UsagePeriod.day => index % 6 == 0 ? '$index' : '',
      UsagePeriod.week => narrowWeekdays[range.dateOfBar(index).weekday % 7],
      UsagePeriod.month =>
        index == 0 ||
                range.dateOfBar(index).day % 5 == 0 ||
                index == range.barCount - 1
            ? '${range.dateOfBar(index).day}'
            : '',
    };
  }
}

class _BarFill extends StatelessWidget {
  const _BarFill({
    required this.sum,
    required this.selected,
    required this.color,
    required this.directColor,
  });

  final UsageSum sum;
  final bool selected;
  final Color color;
  final Color directColor;

  @override
  Widget build(BuildContext context) {
    final proxy = sum.proxy;
    final direct = sum.direct;
    if (sum.total == 0) {
      return const SizedBox.shrink();
    }
    final fill = selected ? 1.0 : 0.45;
    return Column(
      children: [
        if (proxy > 0)
          Expanded(
            flex: proxy,
            child: ColoredBox(color: color.withValues(alpha: fill)),
          ),
        if (direct > 0)
          Expanded(
            flex: direct,
            child: ColoredBox(color: directColor.withValues(alpha: fill)),
          ),
      ],
    );
  }
}

class UsageRankRow extends StatelessWidget {
  const UsageRankRow({
    super.key,
    required this.dimension,
    required this.rank,
    required this.largest,
    required this.shownName,
    this.leading,
    this.onTap,
  });

  final UsageDimension dimension;
  final UsageRank rank;
  final int largest;
  final String shownName;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final total = rank.up + rank.down;
    final colorScheme = context.colorScheme;
    return DecorationListItem(
      minVerticalPadding: 11,
      horizontalTitleGap: 12,
      leading: leading,
      onPressed: onTap,
      title: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text(
              shownName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: rank.name.isEmpty
                  ? TextStyle(color: colorScheme.onSurfaceVariant)
                  : null,
            ),
          ),
          Text(
            trafficAmount(total),
            style: AppTextStyle.subheadline.of(context).toTabular,
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 7),
        child: ClipRSuperellipse(
          borderRadius: AppRadius.full,
          child: SizedBox(
            height: 4,
            child: ColoredBox(
              color: SurfaceLevel.inset.colorOf(colorScheme),
              child: FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: (total / math.max(largest, 1)).clamp(0.02, 1),
                child: ColoredBox(color: colorScheme.primary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UsageAppMark extends StatelessWidget {
  const UsageAppMark({
    super.key,
    required this.packageName,
    required this.shownName,
    this.size = 36,
  });

  final String packageName;
  final String shownName;
  final double size;

  bool get _looksLikePackage =>
      packageName.contains('.') &&
      !packageName.contains('/') &&
      !packageName.contains('\\');

  @override
  Widget build(BuildContext context) {
    final initial = shownName.characters.isEmpty
        ? '?'
        : shownName.characters.first.toUpperCase();
    return ClipRRect(
      borderRadius: AppRadius.sm,
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: SurfaceLevel.inset.colorOf(context.colorScheme),
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              Center(
                child: Text(
                  initial,
                  style: AppTextStyle.footnote.of(context, emphasized: true),
                ),
              ),
              if (system.isAndroid && _looksLikePackage)
                PackageIcon(packageName: packageName, size: size),
            ],
          ),
        ),
      ),
    );
  }
}

int usageLargest(List<UsageRank> rows) =>
    rows.fold(1, (value, row) => math.max(value, row.up + row.down));

Map<String, String> usagePackageLabels(Iterable<Package> packages) => {
  for (final package in packages) package.packageName: package.label,
};
