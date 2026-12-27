library;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'form_page.dart';
import 'form_row.dart';
import 'selection_sheet.dart';

const _ruleRowVerticalPadding = 7.0;

/// Rule lists run to thousands of rows, so a rule row is padded tighter than
/// other list rows.
double get ruleItemHeight =>
    globalState.measure.listTitleHeight +
    globalState.measure.listSubtitleHeight +
    2 * _ruleRowVerticalPadding;

class RuleItem extends StatelessWidget {
  static const _targetMaxWidthFactor = 0.5;
  static const _targetMinWidthFactor = 0.3;
  static const _labelTargetGap = 16.0;

  final bool isSelected;
  final bool isEditing;
  final Rule rule;
  final bool hasMatch;
  final void Function() onSelected;
  final void Function(Rule rule) onEdit;
  final String? Function(Rule rule)? invalidMessageOf;

  const RuleItem({
    super.key,
    required this.isSelected,
    required this.rule,
    required this.onSelected,
    required this.onEdit,
    this.invalidMessageOf,
    this.isEditing = false,
    this.hasMatch = false,
  });

  ({bool invalid, Color? color, String? message}) _checkInvalid(
    BuildContext context,
  ) {
    final message = invalidMessageOf?.call(rule);
    if (message == null && rule.ruleAction != RuleAction.SUB_RULE) {
      final ruleTarget = (rule.ruleTarget ?? '').toUpperCase();
      final color = switch (ruleTarget) {
        'DIRECT' || 'COMPATIBLE' => context.colorScheme.success,
        'REJECT' || 'REJECT-DROP' => context.colorScheme.warning,
        'PASS' || 'PASS-RULE' || 'GLOBAL' => context.colorScheme.tertiary,
        'MATCH' when hasMatch => context.colorScheme.tertiary,
        _ => null,
      };
      if (color != null) {
        return (invalid: false, color: color, message: null);
      }
    }
    final invalid = invalidMessageOf == null || message != null;
    return (
      invalid: invalid,
      color: invalid ? context.colorScheme.error : context.colorScheme.tertiary,
      message: message,
    );
  }

  Widget _buildInfoWidget(BuildContext context, String? message) {
    return CommonMinIconButtonTheme(
      child: IconButton(
        tooltip: context.appLocalizations.tip,
        onPressed: () {
          dialogs.showMessage(
            message: TextSpan(
              text:
                  message ??
                  rule.targetErrorTip(
                    context.appLocalizations.invalidSubRule(rule.subRule ?? ''),
                    context.appLocalizations.invalidPolicy(
                      rule.ruleTarget ?? '',
                    ),
                  ),
            ),
          );
        },
        icon: GlyphIcon(
          AppGlyphs.info,
          fill: 1,
          size: 16.ap(context),
          color: context.colorScheme.error,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final checkResult = _checkInvalid(context);
    final invalid = checkResult.invalid;
    return SelectedDecorationListItem(
      minVerticalPadding: 0,
      isSelected: isSelected,
      isEditing: isEditing,
      horizontalTitleGap: 0,
      invalid: invalid,
      onSelected: () {
        onSelected();
      },
      title: Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelStyle = DefaultTextStyle.of(context).style.toTabular;
            final actionWidth = globalState.measure
                .computeTextSize(Text(rule.ruleAction.name, style: labelStyle))
                .width;
            final maxWidth = constraints.maxWidth;
            final targetMaxWidth = (maxWidth - _labelTargetGap - actionWidth)
                .clamp(
                  maxWidth * _targetMinWidthFactor,
                  maxWidth * _targetMaxWidthFactor,
                );
            return Row(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _RuleItemLabel(rule: rule, style: labelStyle),
                ),
                const SizedBox(width: _labelTargetGap),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: targetMaxWidth),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (invalid)
                        _buildInfoWidget(context, checkResult.message),
                      if (rule.realTarget != null)
                        Flexible(
                          child: TooltipText(
                            text: GlassText(
                              hasMatch &&
                                      rule.realTarget!.toUpperCase() ==
                                          RuleAction.MATCH.value
                                  ? context.appLocalizations.matchTarget
                                  : rule.realTarget!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.subheadline
                                  .of(context)
                                  .toTabular
                                  .copyWith(
                                    color: checkResult.color == null
                                        ? null
                                        : checkResult.color!,
                                  ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
      onPressed: () {
        onEdit(rule);
      },
    );
  }
}

class _RuleItemLabel extends StatelessWidget {
  const _RuleItemLabel({required this.rule, required this.style});

  final Rule rule;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final content = rule.realContent ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassText(
          rule.ruleAction.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
        if (content.isNotEmpty)
          Flexible(
            child: TooltipText(
              text: GlassText(
                content,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.listSubtitleStyle.toTabular.copyWith(
                  color: style.color?.opacity60,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class RuleStatusItem extends StatelessWidget {
  final bool status;
  final Rule rule;
  final void Function(bool) onChange;

  const RuleStatusItem({
    super.key,
    required this.status,
    required this.rule,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    return DecorationListItem(
      title: TooltipText(
        text: GlassText(
          rule.rawValue,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline.of(context).toTabular,
        ),
      ),
      trailing: CommonSwitch(value: status, onChanged: onChange),
      onPressed: () {
        onChange(!status);
      },
    );
  }
}

enum _RuleField { content, target }

final _basicTargets = [...RuleTarget.ruleTargetNames, RuleAction.MATCH.value];

class RuleForm extends ConsumerStatefulWidget {
  final Rule? rule;
  final int? profileId;

  const RuleForm({super.key, this.rule, this.profileId});

  @override
  ConsumerState<RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends ConsumerState<RuleForm> {
  late RuleAction _ruleAction;
  late String _ruleTarget;
  late final TextEditingController _contentController;
  late bool _noResolve;
  late bool _src;
  bool _attempted = false;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _ruleAction = rule?.ruleAction ?? RuleAction.addedRuleActions.first;
    _ruleTarget = rule == null ? _basicTargets.first : rule.ruleTarget ?? '';
    _contentController = TextEditingController(text: rule?.content);
    _noResolve = rule?.noResolve ?? false;
    _src = rule?.src ?? false;
  }

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  ({_RuleField field, String message})? _issue(String? targetError) {
    final appLocalizations = context.appLocalizations;
    final content = _contentController.text;
    if (content.isEmpty) {
      return (
        field: _RuleField.content,
        message: appLocalizations.emptyTip(appLocalizations.content),
      );
    }
    final payloadError = Rule(
      ruleAction: _ruleAction,
      content: content,
    ).payloadError;
    if (payloadError != null) {
      return (
        field: _RuleField.content,
        message: payloadError.getMessage(context),
      );
    }
    if (targetError != null) {
      return (field: _RuleField.target, message: targetError);
    }
    return null;
  }

  void _handleSubmit() {
    final profileId = widget.profileId;
    final outbounds = profileId == null
        ? null
        : ref.read(clashConfigProvider(profileId));
    if (_issue(_targetError(outbounds)) != null) {
      setState(() {
        _attempted = true;
      });
      return;
    }
    context.safeNestedPop(
      (widget.rule ?? Rule(id: snowflake.id)).copyWith(
        ruleAction: _ruleAction,
        content: _contentController.text,
        ruleTarget: _ruleTarget,
        noResolve: _noResolve,
        src: _src,
      ),
    );
  }

  String _targetLabel(String target) => switch (target.toUpperCase()) {
    '' => context.appLocalizations.selectSplitStrategy,
    'MATCH' => context.appLocalizations.matchTarget,
    _ => target,
  };

  String? _targetError(AsyncValue<ClashConfig>? outbounds) {
    final appLocalizations = context.appLocalizations;
    if (_ruleTarget.isEmpty) {
      return appLocalizations.splitStrategyNotEmpty;
    }
    if (outbounds == null ||
        RuleTarget.ruleTargets.contains(_ruleTarget) ||
        _ruleTarget.toUpperCase() == RuleAction.MATCH.value) {
      return null;
    }
    if (outbounds.isLoading) return appLocalizations.loading;
    if (outbounds.hasError) return appLocalizations.proxyGroupsUnavailable;
    final config = outbounds.requireValue;
    final exists =
        config.proxyGroups.any((group) => group.name == _ruleTarget) ||
        config.proxies.any((proxy) => proxy.name == _ruleTarget);
    return exists ? null : appLocalizations.invalidPolicy(_ruleTarget);
  }

  void _setTarget(String target) => setState(() => _ruleTarget = target);

  Future<void> _pickProfileTarget(int profileId) async {
    FocusScope.of(context).unfocus();
    final target = await showInSheet<String>(
      context,
      builder: (_) => _ProfileRuleTargets(
        profileId: profileId,
        target: _ruleTarget,
        labelOf: _targetLabel,
      ),
    );
    if (target != null && mounted) _setTarget(target);
  }

  Widget _buildTargetRow(int? profileId, {required bool invalid}) {
    final title = context.appLocalizations.splitStrategy;
    if (profileId == null) {
      return ListItem<String>.options(
        title: GlassText(title),
        options: [
          if (!_basicTargets.contains(_ruleTarget)) _ruleTarget,
          ..._basicTargets,
        ],
        value: _ruleTarget,
        textBuilder: _targetLabel,
        onChanged: _setTarget,
      );
    }
    return FormRow(
      title: title,
      invalid: invalid,
      onPressed: () => _pickProfileTarget(profileId),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: TooltipLabel(
              _targetLabel(_ruleTarget),
              style: context.listSubtitleStyle,
              maxLines: 1,
            ),
          ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
    );
  }

  Widget _buildSwitchRow({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return FormRow(
      title: title,
      onPressed: () => onChanged(!value),
      trailing: CommonSwitch(value: value, onChanged: onChanged),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profileId = widget.profileId;
    final outbounds = profileId == null
        ? null
        : ref.watch(clashConfigProvider(profileId));
    final targetError = _targetError(outbounds);
    final issue = _attempted ? _issue(targetError) : null;
    final missingTarget =
        outbounds is AsyncData<ClashConfig> &&
        _ruleTarget.isNotEmpty &&
        targetError != null;
    return FormPage(
      title: widget.rule != null
          ? appLocalizations.editRule
          : appLocalizations.addRule,
      onSave: _handleSubmit,
      error: issue?.message ?? (missingTarget ? targetError : null),
      children: [
        generateSection(
          title: appLocalizations.basicInfo,
          items: [
            ListItem<RuleAction>.options(
              title: GlassText(appLocalizations.proxyType),
              options: RuleAction.addedRuleActions,
              value: _ruleAction,
              textBuilder: (action) => action.value,
              onChanged: (action) {
                setState(() {
                  _ruleAction = action;
                });
              },
            ),
            FormRow(
              title: appLocalizations.content,
              invalid: issue?.field == _RuleField.content,
              trailing: FormRowTextField(
                controller: _contentController,
                hintText: appLocalizations.inputRuleContent,
                autocorrect: false,
                inputFormatters: TextInputLimits.limit(TextInputLimits.rule),
                onChanged: (_) {
                  if (_attempted) {
                    setState(() {});
                  }
                },
                onFieldSubmitted: (_) => _handleSubmit(),
              ),
            ),
            _buildTargetRow(
              profileId,
              invalid: missingTarget || issue?.field == _RuleField.target,
            ),
          ],
        ),
        if (_ruleAction.hasParams)
          generateSection(
            title: appLocalizations.additionalParameters,
            items: [
              _buildSwitchRow(
                title: appLocalizations.noResolveHostname,
                value: _noResolve,
                onChanged: (value) {
                  setState(() {
                    _noResolve = value;
                  });
                },
              ),
              _buildSwitchRow(
                title: appLocalizations.matchSourceIp,
                value: _src,
                onChanged: (value) {
                  setState(() {
                    _src = value;
                  });
                },
              ),
            ],
          ),
      ],
    );
  }
}

class _ProfileRuleTargets extends ConsumerWidget {
  final int profileId;
  final String target;
  final String Function(String) labelOf;

  const _ProfileRuleTargets({
    required this.profileId,
    required this.target,
    required this.labelOf,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final provider = clashConfigProvider(profileId);
    final outbounds = ref.watch(provider);
    if (outbounds.hasError && !outbounds.isLoading) {
      return CommonScaffold(
        title: appLocalizations.splitStrategy,
        body: NullStatus(
          label: appLocalizations.proxyGroupsUnavailable,
          illustration: NullStatusIllustration.error,
          action: FilledButton(
            onPressed: () => ref.invalidate(provider),
            child: Text(appLocalizations.retry),
          ),
        ),
      );
    }
    final config = outbounds.value;
    final groups = {
      for (final group in config?.proxyGroups ?? const <ProxyGroup>[])
        if (group.name.toUpperCase() != RuleAction.MATCH.value)
          group.name: group.type.name,
    };
    final proxies = {
      for (final proxy in config?.proxies ?? const <Proxy>[])
        if (!groups.containsKey(proxy.name) &&
            proxy.name.toUpperCase() != RuleAction.MATCH.value)
          proxy.name: proxy.type,
    };
    return SelectionSheet<String>(
      title: appLocalizations.splitStrategy,
      loadingStatus: outbounds.isLoading
          ? NullStatus(label: appLocalizations.loading)
          : null,
      sections: [
        SelectionSection(
          label: appLocalizations.basicStrategy,
          items: [
            for (final name in _basicTargets)
              if (!groups.containsKey(name) && !proxies.containsKey(name)) name,
          ],
        ),
        SelectionSection(
          label: appLocalizations.ruleTarget,
          items: groups.keys.toList(),
          subtitleBuilder: (_, name) => groups[name],
        ),
        SelectionSection(
          label: appLocalizations.proxies,
          items: proxies.keys.toList(),
          subtitleBuilder: (_, name) => proxies[name],
        ),
      ],
      labelBuilder: labelOf,
      selectedOf: (_) => target,
      onSelected: (name) => Navigator.of(context).pop(name),
    );
  }
}
