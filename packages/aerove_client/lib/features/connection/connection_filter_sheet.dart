import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/connection_filters.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/text_context_menu.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showConnectionFilterSheet<T extends Object, S extends Enum>(
  BuildContext context, {
  required ConditionFilterController<T, S> controller,
  required List<T> Function() itemsOf,
  required List<ConnectionOrder> orders,
  required VoidCallback onRestoreSaved,
  required VoidCallback onClearMemory,
}) {
  return showInSheet<void>(
    context,
    builder: (_) => CommonScaffold(
      title: context.appLocalizations.filter,
      body: _ConnectionFilterSheet<T, S>(
        controller: controller,
        itemsOf: itemsOf,
        orders: orders,
        onRestoreSaved: onRestoreSaved,
        onClearMemory: onClearMemory,
      ),
    ),
  );
}

class _ConnectionFilterSheet<T extends Object, S extends Enum>
    extends StatefulWidget {
  final ConditionFilterController<T, S> controller;
  final List<T> Function() itemsOf;
  final List<ConnectionOrder> orders;
  final VoidCallback onRestoreSaved;
  final VoidCallback onClearMemory;

  const _ConnectionFilterSheet({
    required this.controller,
    required this.itemsOf,
    required this.orders,
    required this.onRestoreSaved,
    required this.onClearMemory,
  });

  @override
  State<_ConnectionFilterSheet<T, S>> createState() =>
      _ConnectionFilterSheetState<T, S>();
}

class _ConnectionFilterSheetState<T extends Object, S extends Enum>
    extends State<_ConnectionFilterSheet<T, S>> {
  final _valueController = TextEditingController();
  late RecordField<T> _field = widget.controller.fields.first;
  var _match = ConditionMatch.contains;
  var _excludes = false;

  @override
  void dispose() {
    _valueController.dispose();
    super.dispose();
  }

  void _addCondition() {
    final value = _valueController.text.trim();
    if (value.isEmpty) {
      return;
    }
    widget.controller.addCondition(
      RecordCondition(_field, value, excludes: _excludes, match: _match),
    );
    _valueController.clear();
    setState(() {});
  }

  Widget _section(BuildContext context, String title, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: GlassText(
              title,
              style: AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
          CardGroup(
            child: Padding(padding: const EdgeInsets.all(12), child: child),
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onPressed,
  }) {
    final colorScheme = context.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: TonalChip(
        key: key,
        label: label,
        color: selected
            ? colorScheme.primaryContainer
            : context.raisedSurfaceLevel.colorOf(colorScheme),
        foregroundColor: selected
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurfaceVariant,
        onPressed: onPressed,
      ),
    );
  }

  String _conditionLabel(RecordCondition<T> condition) {
    final appLocalizations = context.appLocalizations;
    final match = condition.match == ConditionMatch.equals
        ? appLocalizations.conditionEquals
        : appLocalizations.conditionContains;
    final mode = condition.excludes
        ? '${appLocalizations.conditionExclude} $match'
        : match;
    return '${condition.field.label}: ${condition.value} ($mode)';
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = widget.itemsOf();
        final facetOptions = controller.facetOptionsOf(items);
        final conditions = controller.conditions;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            context.contentTopPadding + 8,
            16,
            20 + context.bottomInset,
          ),
          children: [
            Semantics(
              container: true,
              label: appLocalizations.filter,
              child: Column(
                key: const ValueKey('connectionFilterSheet'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _section(
                    context,
                    appLocalizations.status,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final status in controller.statuses)
                          _chip(
                            key: ValueKey('filterStatus_${status.name}'),
                            label:
                                '${controller.labelOf(status)} '
                                '${controller.countOf(status, items)}',
                            selected: controller.status == status,
                            onPressed: () => controller.status = status,
                          ),
                      ],
                    ),
                  ),
                  if (widget.orders.length > 1)
                    _section(
                      context,
                      appLocalizations.sort,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final order in widget.orders)
                            _chip(
                              key: ValueKey('filterOrder_${order.name}'),
                              label: order.label,
                              selected: controller.order == order,
                              onPressed: () => controller.order = order,
                            ),
                        ],
                      ),
                    ),
                  for (final facet in controller.facets)
                    if (facetOptions[facet.kind] case final options?)
                      _section(
                        context,
                        facet.kind.label,
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final option in options)
                              Builder(
                                builder: (context) {
                                  final filter = RecordFilter(
                                    facet.kind,
                                    option,
                                  );
                                  final selected = controller.filters.contains(
                                    filter,
                                  );
                                  final count =
                                      facet.countsOf(items)[option] ?? 0;
                                  return _chip(
                                    key: ValueKey(
                                      'filterFacet_${facet.kind.name}_$option',
                                    ),
                                    label: '${facet.label(option)} $count',
                                    selected: selected,
                                    onPressed: () => controller.toggle(filter),
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                  _section(
                    context,
                    appLocalizations.conditions,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        if (conditions.isEmpty)
                          GlassText(
                            appLocalizations.conditionsEmpty,
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(
                                  color: context.colorScheme.onSurfaceVariant,
                                ),
                          )
                        else
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final condition in conditions)
                                CommonChip(
                                  key: ValueKey(
                                    'conditionChip_${condition.field.name}_'
                                    '${condition.value}',
                                  ),
                                  label: _conditionLabel(condition),
                                  onDeleted: () =>
                                      controller.removeCondition(condition),
                                ),
                            ],
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final field in controller.fields)
                              _chip(
                                key: ValueKey('conditionField_${field.name}'),
                                label: field.label,
                                selected: _field == field,
                                onPressed: () => setState(() => _field = field),
                              ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _chip(
                              key: const ValueKey('conditionMatch_contains'),
                              label: appLocalizations.conditionContains,
                              selected: _match == ConditionMatch.contains,
                              onPressed: () => setState(
                                () => _match = ConditionMatch.contains,
                              ),
                            ),
                            _chip(
                              key: const ValueKey('conditionMatch_equals'),
                              label: appLocalizations.conditionEquals,
                              selected: _match == ConditionMatch.equals,
                              onPressed: () => setState(
                                () => _match = ConditionMatch.equals,
                              ),
                            ),
                            _chip(
                              key: const ValueKey('conditionExclude'),
                              label: appLocalizations.conditionExclude,
                              selected: _excludes,
                              onPressed: () =>
                                  setState(() => _excludes = !_excludes),
                            ),
                          ],
                        ),
                        TextField(
                          key: const ValueKey('filterConditionValue'),
                          controller: _valueController,
                          onSubmitted: (_) => _addCondition(),
                          contextMenuBuilder: glassEditableTextContextMenu,
                          magnifierConfiguration:
                              glassTextMagnifierConfiguration,
                          decoration: InputDecoration(
                            labelText: appLocalizations.conditionValue,
                            isDense: true,
                          ),
                        ),
                        TonalButton(
                          key: const ValueKey('addConditionButton'),
                          glyph: AppGlyphs.add,
                          label: appLocalizations.addCondition,
                          onPressed: _addCondition,
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TonalButton(
                        key: const ValueKey('restoreSavedFilters'),
                        glyph: AppGlyphs.refresh,
                        label: appLocalizations.restoreFilters,
                        onPressed: widget.onRestoreSaved,
                      ),
                      TonalButton(
                        key: const ValueKey('clearFilterMemory'),
                        glyph: AppGlyphs.delete,
                        label: appLocalizations.clearFilterMemory,
                        onPressed: widget.onClearMemory,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
