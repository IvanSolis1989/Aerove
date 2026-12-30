import 'dart:async';
import 'dart:math';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'common.dart';
import 'unfold.dart';

part 'list_group_sliver.dart';

const _headerInset = 10.0;
const _headerButtonInset = 4.0;
const _lastRowGrowth = _headerInset - proxyGridSpacing;

class ProxiesListView extends ConsumerWidget {
  const ProxiesListView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final groups = ref.watch(
      proxiesListStateProvider.select((state) => state.groups),
    );
    final isSearching = ref.watch(
      queryProvider(
        QueryTag.proxies,
      ).select((query) => SearchQuery(query).isNotEmpty),
    );
    return NullStatusSwitcher(
      isEmpty: groups.isEmpty,
      isSearching: isSearching,
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.proxies,
        label: appLocalizations.nullTip(appLocalizations.proxies),
      ),
      child: _GroupList(groups),
    );
  }
}

class _GroupList extends ConsumerStatefulWidget {
  final List<Group> groups;

  const _GroupList(this.groups);

  @override
  ConsumerState<_GroupList> createState() => _GroupListState();
}

class _GroupListState extends ConsumerState<_GroupList> {
  late final ScrollController _controller;
  final _opening = <String>{};
  final _closing = <String>{};
  final _headerKeys = <String, GlobalKey>{};
  late Set<String> _groupNames = {
    for (final group in widget.groups) group.name,
  };
  int _columns = 1;
  int _groupColumns = 1;
  double _gap = 0;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    FocusManager.instance.addListener(_revealFocusedProxyCard);
    ref.listenManual(unfoldSetProvider, _handleFoldChange);
  }

  @override
  void didUpdateWidget(_GroupList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.groups, oldWidget.groups)) return;
    _groupNames = {for (final group in widget.groups) group.name};
    _opening.removeWhere((name) => !_groupNames.contains(name));
    _closing.removeWhere((name) => !_groupNames.contains(name));
    _headerKeys.removeWhere((name, _) => !_groupNames.contains(name));
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_revealFocusedProxyCard);
    _controller.dispose();
    super.dispose();
  }

  GlobalKey _headerKeyOf(String name) =>
      _headerKeys.putIfAbsent(name, GlobalKey.new);

  void _handleFoldChange(Set<String>? previous, Set<String> next) {
    if (previous == null) return;
    final opening = next.difference(previous).difference(_closing);
    opening.retainAll(_groupNames);
    _opening.addAll(opening);
    _closing
      ..addAll(previous.difference(next).where(_groupNames.contains))
      ..removeAll(next);
    // Closing groups keep their position in the column until the spring ends.
    if (opening.isNotEmpty) setState(() {});
  }

  void _handleSettled(String name, bool open) {
    _opening.remove(name);
    if (!open && _closing.contains(name)) {
      setState(() => _closing.remove(name));
    }
  }

  /// Flutter reveals the inner focus box. Use the card's outer bounds where
  /// the pinned group header could otherwise cover its padding and focus ring.
  void _revealFocusedProxyCard() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || !focused.mounted) return;
    Element? card;
    focused.visitAncestorElements((element) {
      if (element.widget is! ProxyCard) return true;
      card = element;
      return false;
    });
    final target = card;
    if (target == null) return;
    final position = Scrollable.maybeOf(target)?.position;
    if (position == null ||
        !_controller.positions.contains(position) ||
        !position.hasContentDimensions) {
      return;
    }
    final box = target.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    unawaited(
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ),
    );
  }

  void _handleChange(String groupName) {
    _autoScrollToGroup(groupName);
    final unfolded = Set.of(ref.read(unfoldSetProvider))
      ..addOrRemove(groupName);
    ref.read(proxiesActionProvider.notifier).updateCurrentUnfoldSet(unfolded);
  }

  double _getGroupOffset(String groupName) {
    if (!_controller.hasClients || _controller.position.maxScrollExtent == 0) {
      return 0;
    }
    final state = ref.read(proxiesListStateProvider);
    final rowExtent = getRowExtent(state.proxyCardType);
    final headerExtent = listHeaderHeight + _gap;
    return groupOffset(
      groups: widget.groups,
      groupName: groupName,
      groupColumns: _groupColumns,
      extentOf: (group) {
        if (!state.currentUnfoldSet.contains(group.name)) {
          return headerExtent;
        }
        final rowCount = (group.all.length + _columns - 1) ~/ _columns;
        return headerExtent + _rowsExtent(rowCount, rowExtent);
      },
    );
  }

  void _autoScrollToGroup(String groupName) {
    final pixels = _controller.position.pixels;
    final offset = _getGroupOffset(groupName);
    scrollToMakeVisible(
      _controller,
      containerHeight: max(
        _controller.position.viewportDimension - context.contentTopPadding,
        0,
      ),
      pixels: pixels,
      start: offset,
      end: offset + listHeaderHeight,
    );
  }

  void _scrollToGroupSelected(Group group) {
    final rowOffset = selectedRowOffset(
      proxies: group.all,
      selectedProxyName: ref.read(selectedProxyNameProvider(group.name)),
      columns: _columns,
      rowExtent: getRowExtent(ref.read(proxiesListStateProvider).proxyCardType),
    );
    if (rowOffset == null) {
      return;
    }
    animateScrollTo(_controller, _getGroupOffset(group.name) + rowOffset);
  }

  @override
  Widget build(BuildContext context) {
    final groups = widget.groups;
    final active = {...ref.read(unfoldSetProvider), ..._closing};
    final cardType = ref.watch(
      proxiesListStateProvider.select((state) => state.proxyCardType),
    );
    ref.watch(themeSettingProvider.select((state) => state.textScale));
    final viewMode = ref.watch(viewModeProvider);
    final proxiesLayout = ref.watch(
      proxiesStyleSettingProvider.select((state) => state.layout),
    );
    return WidthBuilder(
      builder: (_, maxWidth) {
        final gap = cardSpacingOf(context, viewMode);
        final margin = context.listInsets.margin;
        final width = max(maxWidth - margin * 2, 0.0);
        final groupColumns = getGroupColumns(viewMode, width, gap);
        final groupWidth = (width - gap * (groupColumns - 1)) / groupColumns;
        final columns = getProxiesColumns(
          max(groupWidth - _headerInset * 2, 0),
          proxiesLayout,
        );
        _columns = columns;
        _groupColumns = groupColumns;
        _gap = gap;
        Widget buildColumn(int column) => _groupColumn(
          groups: groups,
          column: column,
          columnCount: groupColumns,
          active: active,
          expanded: (group) => _GroupSliver(
            key: _GroupSliverKey(group.name),
            group: group,
            columns: columns,
            cardType: cardType,
            gap: gap,
            onChange: _handleChange,
            onScrollToSelected: _scrollToGroupSelected,
            animateOnMount: _opening.contains(group.name),
            onSettled: _handleSettled,
            headerKeyOf: _headerKeyOf,
          ),
          folded: (run) => _CollapsedGroupRun(
            key: ValueKey(('collapsed', run.first.name)),
            groups: run,
            gap: gap,
            onChange: _handleChange,
            onScrollToSelected: _scrollToGroupSelected,
            headerKeyOf: _headerKeyOf,
          ),
        );
        Widget buildList({required List<Widget> slivers}) =>
            ArrivalCacheExtentBuilder(
              builder: (cacheExtent) => CustomScrollView(
                key: proxiesListStoreKey,
                controller: _controller,
                scrollCacheExtent: cacheExtent,
                slivers: slivers,
              ),
            );
        return Scrollbar(
          controller: _controller,
          thumbVisibility: true,
          child: buildList(
            slivers: [
              PinnedHeaderSliver(
                child: SizedBox(height: context.contentTopPadding),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                sliver: groupColumns == 1
                    ? buildColumn(0)
                    : SliverCrossAxisGroup(
                        slivers: [
                          for (
                            var column = 0;
                            column < groupColumns;
                            column++
                          ) ...[
                            if (column > 0)
                              SliverConstrainedCrossAxis(
                                maxExtent: gap,
                                sliver: const SliverToBoxAdapter(),
                              ),
                            SliverCrossAxisExpanded(
                              flex: 1,
                              sliver: buildColumn(column),
                            ),
                          ],
                        ],
                      ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(height: 16 + context.bottomInset),
              ),
            ],
          ),
        );
      },
    );
  }
}

double _rowsExtent(int rowCount, double rowExtent) =>
    rowCount == 0 ? 0 : rowCount * rowExtent + _lastRowGrowth;

class ListHeader extends ConsumerWidget {
  final Group group;

  final Function(String groupName) onChange;
  final ValueChanged<Group> onScrollToSelected;
  final bool isExpand;

  final bool enterAnimated;

  final Animation<double> unfold;

  const ListHeader({
    super.key,
    this.enterAnimated = true,
    required this.group,
    required this.onChange,
    required this.onScrollToSelected,
    required this.isExpand,
    required this.unfold,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupName = group.name;
    final iconStyle = ref.watch(
      proxiesStyleSettingProvider.select((state) => state.iconStyle),
    );
    final emoji = iconStyle == ProxiesIconStyle.hidden
        ? null
        : GroupMonogram.leadingEmoji(groupName);
    // Selection, folding and delay tests still use the full configuration key.
    final title = emoji != null && group.icon.isEmpty
        ? groupName.trimLeft().substring(emoji.length).trimLeft()
        : groupName;
    final isDelayTesting = ref.watch(
      delayTestingGroupsProvider.select((state) => state.contains(groupName)),
    );
    final radius = AppCorner.xl.ap(context);
    final card = Card(
      grouped: true,
      enterActionsOnRight: true,
      enterAnimated: enterAnimated,
      key: key,
      radius: radius - _headerButtonInset,
      fill: const Color(0x00000000),
      child: Padding(
        padding: const EdgeInsets.all(_headerInset - _headerButtonInset),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Row(
                children: [
                  _GroupIcon(
                    style: iconStyle,
                    child: CommonTargetIcon(
                      src: group.icon,
                      fallback: GroupMonogram(groupName, emoji: emoji),
                    ),
                  ),
                  Flexible(
                    child: _GroupSummary(
                      groupName: groupName,
                      title: title.isEmpty ? groupName : title,
                    ),
                  ),
                ],
              ),
            ),
            _GroupActions(
              isExpand: isExpand,
              unfold: unfold,
              isDelayTesting: isDelayTesting,
              groupType: group.type.name,
              onScrollToSelected: () => onScrollToSelected(group),
              onDelayTest: () {
                ref
                    .read(proxiesActionProvider.notifier)
                    .delayTestPageGroup(groupName);
              },
              onToggle: () {
                onChange(groupName);
              },
            ),
          ],
        ),
      ),
      onPressed: () {
        onChange(groupName);
      },
    );
    return Padding(
      padding: const EdgeInsets.all(_headerButtonInset),
      child: card,
    );
  }
}

class _GroupIcon extends StatelessWidget {
  const _GroupIcon({required this.style, required this.child});

  final ProxiesIconStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return switch (style) {
      ProxiesIconStyle.filled => LayoutBuilder(
        builder: (_, constraints) {
          return Container(
            margin: const EdgeInsets.only(right: 12),
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                height: constraints.maxHeight,
                width: constraints.maxWidth,
                alignment: Alignment.center,
                padding: EdgeInsets.all(6.ap(context)),
                decoration: ShapeDecoration(
                  color: LiquidGlassScope.of(context)
                      ? Colors.transparent
                      : context.raisedSurfaceLevel.colorOf(context.colorScheme),
                  shape: AppShape.all(AppCorner.xl.ap(context) - _headerInset),
                ),
                clipBehavior: Clip.antiAlias,
                child: IconTheme.merge(
                  data: IconThemeData(
                    size: constraints.maxHeight - 12.ap(context),
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
      ),
      ProxiesIconStyle.plain => Container(
        margin: const EdgeInsets.only(left: 2, right: 10),
        child: LayoutBuilder(
          builder: (_, constraints) {
            return IconTheme.merge(
              data: IconThemeData(
                size: constraints.maxHeight,
                color: context.colorScheme.primary,
              ),
              child: child,
            );
          },
        ),
      ),
      // Lines the title up with the proxy card names below, which sit at the
      // row inset plus the card padding.
      ProxiesIconStyle.hidden => const SizedBox(width: 4),
    };
  }
}

class _GroupSummary extends StatelessWidget {
  const _GroupSummary({required this.groupName, required this.title});

  final String groupName;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EmojiText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.callout.of(context, emphasized: true),
        ),
        const SizedBox(height: 2),
        Flexible(flex: 1, child: _SelectedProxyName(groupName: groupName)),
      ],
    );
  }
}

class _SelectedProxyName extends ConsumerWidget {
  const _SelectedProxyName({required this.groupName});

  final String groupName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final proxyName = ref
        .watch(selectedProxyNameProvider(groupName))
        .takeFirstValid([]);
    if (proxyName.isEmpty) {
      return const SizedBox.shrink();
    }
    return EmojiText(
      proxyName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyle.caption1.of(context, emphasized: true).toLight,
    );
  }
}

class _GroupActions extends StatelessWidget {
  const _GroupActions({
    required this.isExpand,
    required this.unfold,
    required this.isDelayTesting,
    required this.groupType,
    required this.onScrollToSelected,
    required this.onDelayTest,
    required this.onToggle,
  });

  final bool isExpand;
  final Animation<double> unfold;
  final bool isDelayTesting;
  final String groupType;
  final VoidCallback onScrollToSelected;
  final VoidCallback onDelayTest;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return TonalButtonTheme(
      size: TonalButtonSize.compact,
      child: Row(
        children: [
          if (isExpand)
            TonalButtonGroup(
              size: TonalButtonSize.compact,
              children: [
                IconButton(
                  tooltip: context.appLocalizations.scrollToSelected,
                  onPressed: onScrollToSelected,
                  iconSize: 19,
                  icon: const GlyphIcon(AppGlyphs.locate),
                ),
                IconButton(
                  tooltip: context.appLocalizations.delayTest,
                  onPressed: isDelayTesting ? null : onDelayTest,
                  icon: isDelayTesting
                      ? const ActivityIndicator(size: 24)
                      : const GlyphIcon(AppGlyphs.bolt),
                ),
              ],
            )
          else
            GlassText(
              groupType,
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .toLight,
            ),
          const SizedBox(width: 6),
          ElasticPress(
            child: IconButton(
              tooltip: isExpand
                  ? context.appLocalizations.showLess
                  : context.appLocalizations.showMore,
              onPressed: onToggle,
              icon: RotationTransition(
                turns: unfold.drive(UnfoldMotion.chevronTurns),
                child: const GlyphIcon(Glyphs.caretDown, fill: 1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
