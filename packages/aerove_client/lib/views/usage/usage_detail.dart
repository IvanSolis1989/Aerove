import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/usage/usage_shared.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef UsageDetail = ({
  UsageSum sum,
  UsageSum total,
  int share,
  List<UsageSum> bars,
  List<(UsageDimension, List<UsageRank>)> parts,
});

void showUsageDetail(
  BuildContext context, {
  required UsageDimension dimension,
  required String name,
  required UsageRange range,
  required int from,
  required int to,
  UsageDatabase? database,
}) {
  showSheet<void>(
    context: context,
    builder: (_) => _UsageDetailSheet(
      database: database,
      dimension: dimension,
      name: name,
      range: range,
      from: from,
      to: to,
    ),
  );
}

class _UsageDetailSheet extends ConsumerStatefulWidget {
  const _UsageDetailSheet({
    required this.dimension,
    required this.name,
    required this.range,
    required this.from,
    required this.to,
    this.database,
  });

  final UsageDatabase? database;
  final UsageDimension dimension;
  final String name;
  final UsageRange range;
  final int from;
  final int to;

  @override
  ConsumerState<_UsageDetailSheet> createState() => _UsageDetailSheetState();
}

class _UsageDetailSheetState extends ConsumerState<_UsageDetailSheet> {
  UsageDetail? _detail;
  var _generation = 0;

  UsageDatabase get _database =>
      widget.database ?? ref.read(usageDatabaseProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final database = _database;
    final item = (dimension: widget.dimension, name: widget.name);
    final days = await database.daysOf(
      item,
      widget.range.from,
      widget.range.to,
    );
    final total = usageSumOf(
      (await database.days(widget.from, widget.to)).values,
    );
    final parts = await Future.wait([
      for (final dimension in usageDetailDimensions(widget.dimension))
        database
            .ranking(dimension, widget.from, widget.to, within: item, limit: 5)
            .then((rows) => (dimension, rows)),
    ]);
    final sum = usageSumOf([
      for (final MapEntry(:key, :value) in days.entries)
        if (key >= widget.from && key <= widget.to) value,
    ]);
    final List<UsageSum> bars;
    if (widget.range.period == UsagePeriod.day) {
      bars = const <UsageSum>[];
    } else {
      bars = [
        for (var index = 0; index < widget.range.barCount; index++)
          days[usageDay(widget.range.dateOfBar(index))] ?? const UsageSum(),
      ];
    }
    if (!mounted || generation != _generation) {
      return;
    }
    setState(() {
      _detail = (
        sum: sum,
        total: total,
        share: sum.total == 0 || total.total == 0
            ? 0
            : math.max(1, (sum.total * 200 + total.total) ~/ (total.total * 2)),
        bars: bars,
        parts: [
          for (final (dimension, rows) in parts)
            if (rows.isNotEmpty) (dimension, rows),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final detail = _detail;
    final packageLabels = usagePackageLabels(ref.watch(packagesProvider));
    final label = widget.dimension == UsageDimension.app
        ? packageLabels[widget.name]
        : null;
    final shownName = usageShownName(
      l,
      widget.dimension,
      widget.name,
      label: label,
    );
    return CommonScaffold(
      title: l.usageDetails,
      body: detail == null
          ? const SizedBox.expand()
          : ListView(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: context.contentTopPadding,
                bottom: 20 + context.bottomInset,
              ),
              children: [
                UsageCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.dimension.dimensionLabel,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        shownName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.title2.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        trafficAmount(detail.sum.total),
                        style: AppTextStyle.largeTitle
                            .of(context)
                            .toTabular
                            .copyWith(color: context.colorScheme.onSurface),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l.usageShare(detail.share),
                        style: AppTextStyle.footnote
                            .of(context)
                            .toTabular
                            .copyWith(
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          _DetailFigure(
                            label: l.upload,
                            value: trafficAmount(detail.sum.up),
                          ),
                          _DetailFigure(
                            label: l.download,
                            value: trafficAmount(detail.sum.down),
                          ),
                          _DetailFigure(
                            label: l.usageProxy,
                            value: trafficAmount(detail.sum.proxy),
                          ),
                          _DetailFigure(
                            label: l.direct,
                            value: trafficAmount(detail.sum.direct),
                          ),
                        ],
                      ),
                      if (detail.bars.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        UsageBars(
                          range: widget.range,
                          bars: detail.bars,
                          selected: null,
                        ),
                      ],
                    ],
                  ),
                ),
                for (final (dimension, rows) in detail.parts) ...[
                  const SizedBox(height: 20),
                  ListHeader(
                    title: dimension.dimensionLabel,
                    trailing: Text(
                      usageRangeTitle(context, widget.range),
                      style: context.listCaptionStyle,
                    ),
                  ),
                  generateGroup([
                    for (final row in rows)
                      Builder(
                        builder: (context) {
                          final rowLabel = dimension == UsageDimension.app
                              ? packageLabels[row.name]
                              : null;
                          final rowName = usageShownName(
                            l,
                            dimension,
                            row.name,
                            label: rowLabel,
                          );
                          return UsageRankRow(
                            dimension: dimension,
                            rank: row,
                            largest: usageLargest(rows),
                            shownName: rowName,
                            leading: dimension == UsageDimension.app
                                ? UsageAppMark(
                                    packageName: row.name,
                                    shownName: rowName,
                                  )
                                : null,
                            onTap: () => showUsageDetail(
                              context,
                              database: widget.database,
                              dimension: dimension,
                              name: row.name,
                              range: widget.range,
                              from: widget.from,
                              to: widget.to,
                            ),
                          );
                        },
                      ),
                  ]),
                ],
              ],
            ),
    );
  }
}

class _DetailFigure extends StatelessWidget {
  const _DetailFigure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final secondary = AppTextStyle.footnote
        .of(context)
        .toTabular
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    return Text('$label $value', style: secondary);
  }
}
