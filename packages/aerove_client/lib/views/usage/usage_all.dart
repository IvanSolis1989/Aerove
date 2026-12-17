import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/usage/usage_detail.dart';
import 'package:fl_clash/views/usage/usage_shared.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class UsageAllView extends ConsumerStatefulWidget {
  const UsageAllView({
    super.key,
    required this.dimension,
    required this.range,
    required this.from,
    required this.to,
    required this.scope,
    this.database,
  });

  final UsageDimension dimension;
  final UsageRange range;
  final int from;
  final int to;
  final String scope;
  final UsageDatabase? database;

  @override
  ConsumerState<UsageAllView> createState() => _UsageAllViewState();
}

class _UsageAllViewState extends ConsumerState<UsageAllView> {
  List<UsageRank>? _rows;
  var _more = false;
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
    final rows = await _database.ranking(
      widget.dimension,
      widget.from,
      widget.to,
      limit: usageAllLimit + 1,
    );
    if (!mounted || generation != _generation) {
      return;
    }
    setState(() {
      _more = rows.length > usageAllLimit;
      _rows = _more ? rows.sublist(0, usageAllLimit) : rows;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final rows = _rows;
    final packageLabels = usagePackageLabels(ref.watch(packagesProvider));
    final largest = rows == null ? 1 : usageLargest(rows);
    return CommonScaffold(
      title: widget.dimension.dimensionLabel,
      body: rows == null
          ? const SizedBox.expand()
          : ListView.builder(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: context.contentTopPadding,
                bottom: 20 + context.bottomInset,
              ),
              itemCount: rows.length + 1 + (_more ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10, top: 4),
                    child: Text(
                      widget.scope,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    ),
                  );
                }
                if (index > rows.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      l.usageAllLimitNote(usageAllLimit),
                      textAlign: TextAlign.center,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    ),
                  );
                }
                final row = rows[index - 1];
                final label = widget.dimension == UsageDimension.app
                    ? packageLabels[row.name]
                    : null;
                final shownName = usageShownName(
                  l,
                  widget.dimension,
                  row.name,
                  label: label,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: ItemPositionProvider(
                    position: ItemPosition.startAndEnd,
                    child: UsageRankRow(
                      dimension: widget.dimension,
                      rank: row,
                      largest: largest,
                      shownName: shownName,
                      leading: widget.dimension == UsageDimension.app
                          ? UsageAppMark(
                              packageName: row.name,
                              shownName: shownName,
                            )
                          : null,
                      onTap: () => showUsageDetail(
                        context,
                        database: widget.database,
                        dimension: widget.dimension,
                        name: row.name,
                        range: widget.range,
                        from: widget.from,
                        to: widget.to,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
