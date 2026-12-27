import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/method.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/usage/usage_all.dart';
import 'package:fl_clash/views/usage/usage_detail.dart';
import 'package:fl_clash/views/usage/usage_shared.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _dimensions = [
  UsageDimension.app,
  UsageDimension.domain,
  UsageDimension.host,
  UsageDimension.node,
];

const _topCount = 5;

typedef UsageTop = ({List<UsageRank> rows, int count});

typedef _Shown = ({
  UsageRange range,
  int? selected,
  int from,
  int to,
  List<UsageSum> bars,
  List<UsageTop> tops,
  UsageSum sum,
});

class UsageView extends ConsumerStatefulWidget {
  const UsageView({
    super.key,
    this.database,
    this.connectionsReader,
    this.now,
    this.collectOnStart = true,
  });

  final UsageDatabase? database;
  final Future<List<TrackerInfo>> Function()? connectionsReader;
  final DateTime Function()? now;
  final bool collectOnStart;

  @override
  ConsumerState<UsageView> createState() => _UsageViewState();
}

class _UsageViewState extends ConsumerState<UsageView>
    with WidgetsBindingObserver, ActivePollingMixin<UsageView> {
  late final ScrollController _controller;
  late final UsageRecorder _recorder;
  late UsagePeriod _period = UsagePeriod.day;
  var _offset = 0;
  late var _today = _currentDay();
  int? _selected;
  _Shown? _shown;
  var _recorded = false;
  var _loaded = false;
  var _generation = 0;

  DateTime _currentDay() {
    final now = widget.now?.call() ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  UsageDatabase get _database => widget.database ?? _recorder.database;

  @override
  Duration get pollInterval => const Duration(seconds: 30);

  @override
  bool get pollOnStart => widget.collectOnStart;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    _recorder = widget.database == null
        ? ref.read(usageRecorderProvider)
        : UsageRecorder(widget.database!);
    unawaited(_reload());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final today = _currentDay();
    if (today != _today) {
      if (!isCurrent()) {
        return;
      }
      setState(() {
        _today = today;
        _selected = null;
      });
    }
    if (!isCurrent()) {
      return;
    }
    await _collect();
    if (!isCurrent()) {
      return;
    }
    await _reload();
  }

  Future<void> _collect() async {
    if (widget.database == null && !ref.read(usageLedgerSupportedProvider)) {
      return;
    }
    final reader = widget.connectionsReader;
    List<TrackerInfo> connections;
    try {
      connections = reader != null
          ? await reader()
          : await ref.read(coreHandlerProvider).getConnections();
    } catch (error) {
      commonPrint.log(
        'usage connection sample failed: ${error.runtimeType}',
        logLevel: coreFailureLogLevel(error),
      );
      return;
    }
    await _recorder.observeConnections(connections);
    await _recorder.flush();
  }

  Future<void> _refresh() async {
    await _collect();
    if (!mounted) {
      return;
    }
    await _reload();
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    final range = UsageRange(_period, _offset, _today);
    final selectedDay = _period == UsagePeriod.day || _selected == null
        ? null
        : usageDay(range.dateOfBar(_selected!));
    final from = selectedDay ?? range.from;
    final to = selectedDay ?? range.to;
    final database = _database;
    final recorded = await database.recorded();
    final List<UsageSum> bars;
    if (!recorded) {
      bars = const <UsageSum>[];
    } else if (range.period == UsagePeriod.day) {
      final hours = await database.hours(range.from);
      bars = [
        for (var hour = 0; hour < range.barCount; hour++)
          hours[hour] ?? const UsageSum(),
      ];
    } else {
      final days = await database.days(range.from, range.to);
      bars = [
        for (var index = 0; index < range.barCount; index++)
          days[usageDay(range.dateOfBar(index))] ?? const UsageSum(),
      ];
    }
    final rankings = await Future.wait([
      for (final dimension in _dimensions)
        database.ranking(dimension, from, to, limit: _topCount),
    ]);
    final counts = await Future.wait([
      for (var index = 0; index < _dimensions.length; index++)
        rankings[index].length < _topCount
            ? Future.value(rankings[index].length)
            : database.nameCount(_dimensions[index], from, to),
    ]);
    final sum = usageSumOf((await database.days(from, to)).values);
    if (!mounted || generation != _generation) {
      return;
    }
    setState(() {
      _recorded = recorded;
      _loaded = true;
      _shown = (
        range: range,
        selected: _selected,
        from: from,
        to: to,
        bars: bars,
        tops: [
          for (var index = 0; index < _dimensions.length; index++)
            (rows: rankings[index], count: counts[index]),
        ],
        sum: sum,
      );
    });
  }

  void _show(UsagePeriod period, int offset) {
    setState(() {
      _period = period;
      _offset = offset;
      _selected = null;
    });
    unawaited(_reload());
  }

  Future<void> _clearHistory() async {
    final l = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      context: context,
      title: l.usageClearHistory,
      message: TextSpan(text: l.usageClearConfirm),
      destructive: true,
      confirmText: l.usageClearHistory,
    );
    if (confirmed != true) {
      return;
    }
    await _recorder.clearPending();
    await _database.clear();
    if (!mounted) {
      return;
    }
    context.showNotifier(l.usageCleared, level: MessageLevel.success);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final shown = _shown;
    final packageLabels = usagePackageLabels(ref.watch(packagesProvider));
    return CommonScaffold(
      title: l.trafficUsage,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: l.usageRefresh,
          onPressed: _refresh,
        ),
        if (_recorded)
          IconButtonData(
            glyph: AppGlyphs.delete,
            tooltip: l.usageClearHistory,
            onPressed: _clearHistory,
          ),
      ],
      body: !_loaded
          ? const SizedBox.expand()
          : !_recorded
          ? NullStatus(
              label: l.usageEmptyTitle,
              description:
                  '${l.usageEmptyDescription}\n\n${l.usagePrivacyNote}',
              illustration: NullStatusIllustration.connections,
              action: TonalButton(
                size: TonalButtonSize.bar,
                label: l.usageRefresh,
                onPressed: _refresh,
              ),
            )
          : ListView(
              controller: _controller,
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: context.contentTopPadding,
                bottom: 20 + context.bottomInset,
              ),
              children: [
                SegmentedControl<UsagePeriod>(
                  segments: [
                    for (final period in UsagePeriod.values)
                      (period, period.periodLabel),
                  ],
                  value: _period,
                  onChanged: (period) => _show(period, 0),
                ),
                const SizedBox(height: 8),
                _RangePicker(
                  title: shown == null
                      ? ''
                      : usageRangeTitle(context, shown.range),
                  canGoNewer: _offset > 0,
                  onOlder: () => _show(_period, _offset + 1),
                  onNewer: () => _show(_period, _offset - 1),
                ),
                const SizedBox(height: 12),
                if (shown != null)
                  UsageSummary(
                    sum: shown.sum,
                    range: shown.range,
                    bars: shown.bars,
                    selected: shown.selected,
                    onSelect:
                        shown.range.period == UsagePeriod.day ||
                            shown.range != UsageRange(_period, _offset, _today)
                        ? null
                        : (index) {
                            setState(() {
                              _selected = _selected == index ? null : index;
                            });
                            unawaited(_reload());
                          },
                  ),
                if (shown != null) ...[
                  const SizedBox(height: 20),
                  for (var index = 0; index < _dimensions.length; index++)
                    _Ranking(
                      database: _database,
                      dimension: _dimensions[index],
                      top: shown.tops[index],
                      range: shown.range,
                      from: shown.from,
                      to: shown.to,
                      selected: shown.selected,
                      packageLabels: packageLabels,
                    ),
                  if (shown.tops.every((top) => top.rows.isEmpty))
                    _EmptyRangeNote(text: l.usageNoRangeData),
                ],
              ],
            ),
    );
  }
}

class _RangePicker extends StatelessWidget {
  const _RangePicker({
    required this.title,
    required this.canGoNewer,
    required this.onOlder,
    required this.onNewer,
  });

  final String title;
  final bool canGoNewer;
  final VoidCallback onOlder;
  final VoidCallback onNewer;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _ArrowButton(
          glyph: AppGlyphs.chevronBack,
          tooltip: MaterialLocalizations.of(context).previousPageTooltip,
          onPressed: onOlder,
        ),
        Expanded(
          child: Center(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline.of(context, emphasized: true),
            ),
          ),
        ),
        _ArrowButton(
          glyph: AppGlyphs.chevronForward,
          tooltip: MaterialLocalizations.of(context).nextPageTooltip,
          onPressed: canGoNewer ? onNewer : null,
        ),
      ],
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.glyph,
    required this.tooltip,
    this.onPressed,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: GlyphIcon(
        glyph,
        size: 18,
        color: onPressed == null
            ? context.colorScheme.onSurface.withValues(alpha: 0.3)
            : context.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _Ranking extends StatelessWidget {
  const _Ranking({
    required this.database,
    required this.dimension,
    required this.top,
    required this.range,
    required this.from,
    required this.to,
    required this.selected,
    required this.packageLabels,
  });

  final UsageDatabase database;
  final UsageDimension dimension;
  final UsageTop top;
  final UsageRange range;
  final int from;
  final int to;
  final int? selected;
  final Map<String, String> packageLabels;

  @override
  Widget build(BuildContext context) {
    final rows = top.rows;
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    final l = context.appLocalizations;
    final largest = usageLargest(rows);
    final scope = selected == null
        ? usageRangeTitle(context, range)
        : usageBarTitle(context, range, selected!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListHeader(
          title: dimension.dimensionLabel,
          trailing: Text(scope, style: context.listCaptionStyle),
        ),
        generateGroup([
          for (final row in rows)
            Builder(
              builder: (context) {
                final label = dimension == UsageDimension.app
                    ? packageLabels[row.name]
                    : null;
                final shownName = usageShownName(
                  l,
                  dimension,
                  row.name,
                  label: label,
                );
                return UsageRankRow(
                  dimension: dimension,
                  rank: row,
                  largest: largest,
                  shownName: shownName,
                  leading: dimension == UsageDimension.app
                      ? UsageAppMark(
                          packageName: row.name,
                          shownName: shownName,
                        )
                      : null,
                  onTap: () => showUsageDetail(
                    context,
                    database: database,
                    dimension: dimension,
                    name: row.name,
                    range: range,
                    from: from,
                    to: to,
                  ),
                );
              },
            ),
          if (top.count > rows.length)
            DecorationListItem(
              title: Text(switch (dimension) {
                UsageDimension.app => l.usageAllApps,
                UsageDimension.domain => l.usageAllDomains,
                UsageDimension.host => l.usageAllHosts,
                UsageDimension.node => l.usageAllNodes,
              }),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    '${top.count}',
                    style: AppTextStyle.subheadline.of(context).toTabular,
                  ),
                  GlyphIcon(
                    AppGlyphs.chevronForward,
                    size: 16,
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              onPressed: () => BaseNavigator.push(
                context,
                UsageAllView(
                  dimension: dimension,
                  range: range,
                  from: from,
                  to: to,
                  scope: scope,
                  database: database,
                ),
              ),
            ),
        ]),
      ],
    );
  }
}

class _EmptyRangeNote extends StatelessWidget {
  const _EmptyRangeNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppTextStyle.footnote
            .of(context)
            .copyWith(color: context.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
