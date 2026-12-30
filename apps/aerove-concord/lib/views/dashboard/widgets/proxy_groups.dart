import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/views/proxies/proxies.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/shapes/shapes.dart';

import 'card.dart';
import 'connections_table.dart';

const _stackedIcons = 4;

/// The inset of a block's corner, so the icon tile inside it is concentric.
const _blockInset = 10.0;

/// The proxies page stays mounted under the dashboard and filters by the same
/// query, so the sheet searches on its own and hands the page's query back.
Future<void> showProxiesSheet(BuildContext context, {String? groupName}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (groupName != null) {
    container
        .read(proxiesActionProvider.notifier)
        .updateCurrentGroupName(groupName);
  }
  final query = queryProvider(QueryTag.proxies);
  final pageQuery = container.read(query);
  container.read(query.notifier).value = '';
  await showNestedSheet<void>(
    context,
    builder: (_) => const ProxiesView(picker: true),
  );
  container.read(query.notifier).value = pageQuery;
}

/// Drawn in the proportions of the proxies page's group header, always
/// filled: the icon style chosen there is that page's own, and the dashboard
/// would look bare without icons.
class _GroupIcon extends StatelessWidget {
  const _GroupIcon({
    required this.group,
    required this.size,
    required this.radius,
    this.preferEmoji = false,
  });

  final Group group;
  final double size;
  final double radius;
  final bool preferEmoji;

  static const _inset = 0.15;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final inset = size * _inset;
    final emoji = preferEmoji ? GroupMonogram.leadingEmoji(group.name) : null;
    return _AvatarSurface(
      size: size,
      radius: radius,
      padding: EdgeInsets.all(inset),
      tone: DashboardColors.of(context).tone2,
      child: Center(
        child: IconTheme.merge(
          data: IconThemeData(
            size: size - inset * 2,
            color: colorScheme.onSurfaceVariant,
          ),
          child: CommonTargetIcon(
            src: group.icon,
            fallback: GroupMonogram(group.name, emoji: emoji),
          ),
        ),
      ),
    );
  }
}

class _AvatarSurface extends StatelessWidget {
  const _AvatarSurface({
    required this.size,
    required this.radius,
    required this.tone,
    required this.child,
    this.padding,
  });

  final double size;
  final double radius;
  final Color tone;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final fill = LiquidGlassScope.surfaceColorOf(context, tone);
    return Container(
      width: size,
      height: size,
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: fill, shape: AppShape.all(radius)),
      child: GlassInkBackground(color: fill, child: child),
    );
  }
}

class _SelectedName extends ConsumerWidget {
  const _SelectedName({required this.group});

  final Group group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(selectedProxyNameProvider(group.name)) ?? '';
    return EmojiText(
      name.isEmpty ? '—' : name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DashboardText.label(context),
    );
  }
}

class _TimeoutChip extends ConsumerWidget {
  const _TimeoutChip({required this.groups});

  final List<Group> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var timedOut = 0;
    for (final group in groups) {
      final delay = ref.watch(
        delayProvider(proxyName: group.name, testUrl: group.testUrl),
      );
      if (delay != null && delay < 0) {
        timedOut++;
      }
    }
    if (timedOut == 0) {
      return const SizedBox.shrink();
    }
    return DashboardChip(
      label: context.appLocalizations.groupTimeoutCount(timedOut),
      tone: DashboardChipTone.warn,
    );
  }
}

(String, String?) _emptyTextsOf(
  BuildContext context, {
  required bool connected,
}) {
  final appLocalizations = context.appLocalizations;
  return connected
      ? (appLocalizations.nullTip(appLocalizations.proxyGroup), null)
      : (
          appLocalizations.memoryCoreNotRunning,
          appLocalizations.proxyGroupsAfterStart,
        );
}

class _GroupsEmpty extends ConsumerWidget {
  const _GroupsEmpty({this.fit = false});

  /// Scales down into whatever height the card has left.
  final bool fit;

  static const _maxWidth = 260.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final (title, subtitle) = _emptyTextsOf(
      context,
      connected: ref.watch(coreStatusProvider) == CoreStatus.connected,
    );
    final content = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxWidth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          ShapeBadge(
            shape: MaterialShapes.cookie9Sided,
            color: LiquidGlassScope.surfaceColorOf(
              context,
              DashboardColors.of(context).tone,
            ),
            size: 64,
            child: GlyphIcon(
              AppGlyphs.nodeGroup,
              size: 26,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          GlassText(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          if (subtitle != null)
            GlassText(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: fit ? FittedBox(fit: BoxFit.scaleDown, child: content) : content,
      ),
    );
  }
}

/// Null until init ends: the groups are not known yet, which is not the same as
/// there being none.
List<Group>? _knownGroups(WidgetRef ref) => ref.watch(initProvider)
    ? ref.watch(visibleGroupsStateProvider).value
    : null;

class ProxyGroupsCard extends ConsumerWidget {
  const ProxyGroupsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    if (!density.isDesktop) {
      return const ProxyGroupsSummaryCard();
    }
    final compact = density.isCompact;
    final scale = DashboardDensityScope.scaleOf(context);
    final known = _knownGroups(ref);
    final padding = dashboardCardPadding(density);
    final tileHeight = (compact ? 52 : 60) * scale;
    final tileGap = compact ? 6.0 : 8.0;
    return DashboardCard(
      semanticLabel: context.appLocalizations.proxyGroup,
      padding: padding.copyWith(bottom: 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tiles = _GroupTiles(
            groups: known,
            columns: _GroupTiles.columnsFor(
              constraints.maxWidth,
              scale: scale,
              gap: tileGap,
            ),
            height: tileHeight,
            gap: tileGap,
            iconSize: tileHeight - _blockInset * 2,
            bottom: padding.bottom,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GroupsHeader(groups: known ?? const [], count: true),
              if (known != null && known.isEmpty)
                const Expanded(child: _GroupsEmpty(fit: true))
              else ...[
                SizedBox(
                  height:
                      connectionsTableTop(density, scale) -
                      padding.top -
                      DashboardCardHeader.height * scale,
                ),
                Expanded(child: tiles),
              ],
            ],
          );
        },
      ),
    );
  }
}

typedef _FigureMetrics = ({AppTextStyle style, double icon});

_FigureMetrics _figureMetricsOf(DashboardDensity density) => density.isCompact
    ? (style: AppTextStyle.largeTitle, icon: 34)
    : (style: AppTextStyle.display, icon: 40);

class _GroupsHeader extends StatelessWidget {
  const _GroupsHeader({required this.groups, this.count = false});

  final List<Group> groups;
  final bool count;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    return DashboardCardHeader(
      glyph: AppGlyphs.nodeGroup,
      title: appLocalizations.proxyGroup,
      chevron: mobile && groups.isNotEmpty,
      leading: [
        if (count && groups.isNotEmpty)
          Tooltip(
            message: appLocalizations.groupCount(groups.length),
            child: DashboardChip(label: '${groups.length}'),
          ),
        _TimeoutChip(groups: groups),
      ],
      trailing: [
        if (!mobile)
          Transform.translate(
            offset: const Offset(8, 0),
            child: DashboardIconButton(
              glyph: AppGlyphs.chevronForward,
              tooltip: appLocalizations.proxyGroup,
              onPressed: groups.isEmpty
                  ? null
                  : () => showProxiesSheet(context),
            ),
          ),
      ],
    );
  }
}

class _GroupsFigure extends StatelessWidget {
  const _GroupsFigure({required this.groups, required this.metrics});

  final List<Group> groups;
  final _FigureMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final count = DashboardInk(
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${groups.length}',
              style: DashboardText.figure(context, metrics.style),
            ),
            TextSpan(
              text: ' ${context.appLocalizations.groupCountUnit}',
              style: DashboardText.unit(context),
            ),
          ],
        ),
        maxLines: 1,
      ),
    );
    return DashboardCappedRow(
      start: count,
      end: _IconStack(
        groups: groups,
        size: metrics.icon,
        ring: DashboardColors.of(context).card,
      ),
    );
  }
}

class _IconStack extends StatelessWidget {
  const _IconStack({
    required this.groups,
    required this.size,
    required this.ring,
  });

  final List<Group> groups;
  final double size;
  final Color ring;

  static const _overlap = 8.0;
  static const _ringWidth = 3.0;
  static const _outerRadius = DashboardCorner.badge + _ringWidth;

  @override
  Widget build(BuildContext context) {
    final shown = groups.take(_stackedIcons).toList();
    final rest = groups.length - shown.length;
    final avatars = [
      for (final group in shown)
        _GroupIcon(
          group: group,
          size: size,
          radius: DashboardCorner.badge,
          preferEmoji: true,
        ),
      if (rest > 0)
        _AvatarSurface(
          size: size,
          radius: DashboardCorner.badge,
          tone: DashboardColors.of(context).tone,
          child: Center(
            child: GlassText(
              '+$rest',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
    ];
    final step = size - _overlap;
    final direction = Directionality.of(context);
    final next = Offset(direction == TextDirection.ltr ? step : -step, 0);
    final outline = AppShape.all(_outerRadius).copyWith(
      side: BorderSide(color: ring, width: _ringWidth),
    );

    Widget framed(int index, Widget avatar) {
      // Keep the whole stroke inside the ink mask, including its top and left.
      final frame = Stack(
        children: [
          Positioned.fill(
            child: DashboardInk(
              source: ring,
              role: GlassInkRole.icon,
              child: DecoratedBox(decoration: ShapeDecoration(shape: outline)),
            ),
          ),
          Padding(padding: const EdgeInsets.all(_ringWidth), child: avatar),
        ],
      );
      if (index == avatars.length - 1 || !LiquidGlassScope.of(context)) {
        return frame;
      }
      return ClipPath(clipper: _BehindAvatar(next), child: frame);
    }

    return SizedBox(
      width: size + (avatars.length - 1) * step,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (index, avatar) in avatars.indexed)
            PositionedDirectional(
              start: index * step - _ringWidth,
              top: -_ringWidth,
              child: framed(index, avatar),
            ),
        ],
      ),
    );
  }
}

/// Keep the previous outline from showing through the next translucent badge.
class _BehindAvatar extends CustomClipper<Path> {
  const _BehindAvatar(this.next);

  final Offset next;

  @override
  Path getClip(Size size) => Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    AppShape.all(_IconStack._outerRadius).getOuterPath(next & size),
  );

  @override
  bool shouldReclip(_BehindAvatar oldClipper) => next != oldClipper.next;
}

class _GroupTiles extends StatelessWidget {
  const _GroupTiles({
    required this.groups,
    required this.columns,
    required this.height,
    required this.gap,
    required this.iconSize,
    required this.bottom,
  });

  final List<Group>? groups;
  final int columns;
  final double height;
  final double gap;
  final double iconSize;
  final double bottom;

  static const _minTileWidth = 172.0;
  static const _placeholderRows = 2;

  static int columnsFor(
    double width, {
    required double scale,
    required double gap,
  }) => width >= _minTileWidth * scale * 2 + gap ? 2 : 1;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final groups = this.groups;
        final count = groups?.length ?? columns * _placeholderRows;
        final rows = (count / columns).ceil();
        final overflows =
            rows * height + (rows - 1) * gap + bottom > constraints.maxHeight;
        final grid = GridView.builder(
          padding: EdgeInsets.only(bottom: bottom),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            mainAxisExtent: height,
          ),
          itemCount: count,
          itemBuilder: (context, index) => groups == null
              ? _GroupTileSkeleton(iconSize: iconSize)
              : _GroupTile(
                  group: groups[index],
                  iconSize: iconSize,
                  onTap: () =>
                      showProxiesSheet(context, groupName: groups[index].name),
                ),
        );
        return overflows ? DashboardFadeOut(child: grid) : grid;
      },
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({
    required this.group,
    required this.iconSize,
    required this.onTap,
  });

  final Group group;
  final double iconSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DashboardBlock(
      radius: DashboardCorner.block,
      padding: const EdgeInsetsDirectional.fromSTEB(_blockInset, 0, 14, 0),
      onTap: onTap,
      semanticLabel: group.name,
      child: Row(
        spacing: 12,
        children: [
          _GroupIcon(
            group: group,
            size: iconSize,
            radius: DashboardCorner.block - _blockInset,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.rowTitle(context),
                ),
                _SelectedName(group: group),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupTileSkeleton extends StatelessWidget {
  const _GroupTileSkeleton({required this.iconSize});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return DashboardBlock(
      radius: DashboardCorner.block,
      padding: const EdgeInsetsDirectional.fromSTEB(_blockInset, 0, 14, 0),
      child: Row(
        spacing: 12,
        children: [
          SkeletonPill(width: iconSize, height: iconSize),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonText(width: 88, style: DashboardText.rowTitle(context)),
                SkeletonText(width: 56, style: DashboardText.label(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupsFigureSkeleton extends StatelessWidget {
  const _GroupsFigureSkeleton({required this.metrics});

  final _FigureMetrics metrics;

  @override
  Widget build(BuildContext context) {
    return DashboardCappedRow(
      start: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: SkeletonText(
          width: metrics.style.size * 1.5,
          style: DashboardText.figure(context, metrics.style),
        ),
      ),
      end: SkeletonPill(width: metrics.icon * 2, height: metrics.icon),
    );
  }
}

/// The group count, for the phone and a desktop page too short for tiles.
class ProxyGroupsSummaryCard extends ConsumerWidget {
  const ProxyGroupsSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final known = _knownGroups(ref);
    final groups = known ?? const <Group>[];
    final isEmpty = known != null && known.isEmpty;
    final density = DashboardDensityScope.of(context);
    final metrics = _figureMetricsOf(density);
    final figure = known == null
        ? _GroupsFigureSkeleton(metrics: metrics)
        : _GroupsFigure(groups: known, metrics: metrics);
    if (density.isDesktop) {
      return DashboardCard(
        semanticLabel: appLocalizations.proxyGroup,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _GroupsHeader(groups: groups),
            const Spacer(),
            if (isEmpty) const _GroupsEmptySummary() else figure,
            const Spacer(),
          ],
        ),
      );
    }
    return DashboardCard(
      semanticLabel: appLocalizations.proxyGroup,
      onTap: groups.isEmpty ? null : () => showProxiesSheet(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GroupsHeader(groups: groups),
          const SizedBox(height: 12),
          if (isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: _GroupsEmpty(),
            )
          else
            figure,
        ],
      ),
    );
  }
}

/// The empty state of the desktop summary, whose fixed height leaves no room
/// for the illustration.
class _GroupsEmptySummary extends ConsumerWidget {
  const _GroupsEmptySummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, subtitle) = _emptyTextsOf(
      context,
      connected: ref.watch(coreStatusProvider) == CoreStatus.connected,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardText.rowTitle(context),
        ),
        if (subtitle != null)
          GlassText(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardText.label(context),
          ),
      ],
    );
  }
}
