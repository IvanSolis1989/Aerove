import 'dart:math' as math;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'edit.dart';
import 'flow.dart';
import 'grid.dart';
import 'layout.dart';
import 'slot_sheet.dart';
import 'status_settings.dart';
import 'style.dart';
import 'widget_registry.dart';
import 'widgets/network_controls.dart';
import 'widgets/widgets.dart';

const _maxColumnWidth = 440.0;
const _gridColumns = 4;
const _dimAlpha = 0.55;
const _dimDuration = Duration(milliseconds: 200);

/// The phone lists the saved cards, a mid-width window flows them into two
/// columns, and a wide one keeps a fixed grid whose third row is the saved
/// cells.
enum _Layout {
  phone,
  flow,
  grid;

  static _Layout of(Size size) {
    if (!DashboardDensity.of(size).isDesktop) {
      return phone;
    }
    return dashboardColumnsOf(size.width) == _gridColumns ? grid : flow;
  }
}

class DashboardView extends ConsumerStatefulWidget {
  const DashboardView({super.key, this.platform});

  /// The host's platform when null.
  final SupportPlatform? platform;

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  /// The layout being edited: turning to another ends the edit.
  _Layout? _editing;
  final _cardKeys = <DashboardWidget, GlobalKey>{};
  late final ScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _edit(_Layout? layout) {
    setState(() => _editing = layout);
  }

  GlobalKey _cardKeyOf(DashboardWidget widget) =>
      _cardKeys.putIfAbsent(widget, GlobalKey.new);

  @override
  Widget build(BuildContext context) {
    final platform = widget.platform ?? SupportPlatform.currentPlatform;
    final viewSize = ref.watch(viewSizeProvider);
    final sideWidth = ref.watch(sideWidthProvider);
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final size = Size(viewSize.width - sideWidth, viewSize.height) / scale;
    final layout = _Layout.of(size);
    if (_editing != layout) {
      _editing = null;
    }
    final editing = _editing != null;
    final gap = cardSpacingOf(context, ref.watch(viewModeProvider));
    final appLocalizations = context.appLocalizations;
    final background = Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      backgroundColor: background == Colors.transparent
          ? background
          : DashboardColors.of(context).page,
      title: appLocalizations.dashboard,
      statusActions: [if (!editing) const LiveStatusButton()],
      confirmationAction: editing
          ? IconButtonData(
              glyph: AppGlyphs.check,
              tooltip: appLocalizations.done,
              onPressed: () => _edit(null),
            )
          : null,
      iconActions: [
        if (!editing)
          IconButtonData(
            glyph: AppGlyphs.edit,
            tooltip: appLocalizations.edit,
            onPressed: () => _edit(layout),
          ),
      ],
      // The providers learn a resize a frame late, too late for the cards.
      body: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.biggest / scale;
          final shown = _Layout.of(room);
          return DashboardDensityScope(
            density: DashboardDensity.of(room),
            scale: scale,
            child: switch (shown) {
              _Layout.phone => _MobileDashboard(
                controller: _controller,
                side: dashboardMobileSideOf(constraints.maxWidth),
                platform: platform,
                gap: gap,
                editing: _editing == shown,
                cardKeyOf: _cardKeyOf,
                onDone: () => _edit(null),
              ),
              _Layout.flow => _FlowDashboard(
                platform: platform,
                gap: gap,
                editing: _editing == shown,
                cardKeyOf: _cardKeyOf,
                onDone: () => _edit(null),
              ),
              _Layout.grid => _DesktopDashboard(
                platform: platform,
                gap: gap,
                editing: _editing == shown,
                onDone: () => _edit(null),
              ),
            },
          );
        },
      ),
    );
  }
}

EdgeInsetsDirectional _desktopPaddingOf(BuildContext context) =>
    EdgeInsetsDirectional.fromSTEB(
      16,
      context.contentTopPadding,
      24,
      24 + MediaQuery.paddingOf(context).bottom,
    );

class _FlowDashboard extends ConsumerWidget {
  const _FlowDashboard({
    required this.platform,
    required this.gap,
    required this.editing,
    required this.cardKeyOf,
    required this.onDone,
  });

  final SupportPlatform platform;
  final double gap;
  final bool editing;
  final GlobalKey Function(DashboardWidget widget) cardKeyOf;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(
      dashboardStateProvider.select((state) => state.dashboardWidgets),
    );
    final padding = _desktopPaddingOf(context);
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding.subtract(DashboardEditBadge.room),
      child: DashboardFlow(
        platform: platform,
        widgets: [
          for (final widget in saved)
            if (widget.platforms.contains(platform)) widget,
        ],
        twoColumns: true,
        gap: gap,
        editing: editing,
        revealPadding: EdgeInsets.only(
          top: padding.top,
          bottom: padding.bottom,
        ),
        cardBuilder: (widget, {required editing, required members}) =>
            RepaintBoundary(
              key: cardKeyOf(widget),
              child: widget.gridCard(gap: gap),
            ),
        onDone: onDone,
      ),
    );
  }
}

/// Four columns fill the window, the tables taking what the rows above them
/// leave; a window too short for the tables gets the summary cards instead,
/// so no list scrolls inside a page that scrolls. An edit swaps the cards of
/// the third row and leaves every other card where it is.
class _DesktopDashboard extends ConsumerWidget {
  const _DesktopDashboard({
    required this.platform,
    required this.gap,
    required this.editing,
    required this.onDone,
  });

  final SupportPlatform platform;
  final double gap;
  final bool editing;
  final VoidCallback onDone;

  Widget _topRow(Widget Function(List<(int, Widget)> cards) row) => row([
    (
      _gridColumns,
      AbsorbPointer(absorbing: editing, child: const StatusCard()),
    ),
  ]);

  Widget _detailsRow() => _Dimmed(
    dimmed: editing,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: const [
        Expanded(
          flex: 3,
          child: RepaintBoundary(child: ConnectionsTableCard()),
        ),
        Expanded(flex: 2, child: RepaintBoundary(child: ProxyGroupsCard())),
      ],
    ),
  );

  List<Widget> _replaceBadges(
    BuildContext context, {
    required List<DashboardWidget> slots,
    required double statusTop,
    required double top,
    required double start,
    required double column,
  }) {
    final badgeStart =
        start + DashboardEditBadge.overhang - DashboardEditBadge.size;
    Widget slotBadges(int index, DashboardWidget slot) {
      final paired =
          slot == DashboardWidget.memoryInfo &&
          platform != SupportPlatform.Android;
      final slotStart = badgeStart + (column + gap) * index + column;
      return PositionedDirectional(
        top: top - DashboardEditBadge.overhang,
        start: slotStart - (paired ? DashboardEditBadge.pairedStep : 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (paired) const MemorySettingsBadge(),
            DashboardEditBadge(
              paired: paired,
              glyph: AppGlyphs.swap,
              tooltip: context.appLocalizations.dashboardReplaceCard(
                slot.label(context),
              ),
              onPressed: () => showDashboardSlotSheet(context, slot: index),
            ),
          ],
        ),
      );
    }

    return [
      // A back press leaves the edit, and the cards keep their places in the
      // tree whether or not one is under way.
      Positioned(
        width: 0,
        height: 0,
        child: BackLayerScope(onBack: onDone, child: const SizedBox.shrink()),
      ),
      PositionedDirectional(
        top: statusTop - DashboardEditBadge.overhang,
        start: badgeStart + column * _gridColumns + gap * (_gridColumns - 1),
        child: const StatusSettingsBadge(),
      ),
      for (final (index, slot) in slots.indexed) slotBadges(index, slot),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final scale = DashboardDensityScope.scaleOf(context);
    final heights = DashboardRowHeights(density, scale);
    final slots = ref.watch(
      appSettingProvider.select((state) => state.dashboardSlots),
    );
    final base = _desktopPaddingOf(context);
    final tablesHeight = connectionsTableMinHeight(density, scale);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room =
            constraints.maxWidth - base.horizontal - gap * (_gridColumns - 1);
        final column = math.min(room / _gridColumns, _maxColumnWidth * scale);
        final inset = (room - column * _gridColumns) / 2;
        final padding = base.copyWith(
          start: base.start + inset,
          end: base.end + inset,
        );
        double span(int columns) => column * columns + gap * (columns - 1);
        Widget row(List<(int, Widget)> cards) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final (columns, card) in cards)
              SizedBox(
                width: span(columns),
                child: RepaintBoundary(child: card),
              ),
          ],
        );
        Widget fixed(double height, Widget child) => _Dimmed(
          dimmed: editing,
          child: SizedBox(height: height, child: child),
        );
        final controls = platform == SupportPlatform.Android
            ? DashboardNetworkControls(
                enabled: !editing,
                members: const {
                  DashboardWidget.outboundMode,
                  DashboardWidget.vpnButton,
                  DashboardWidget.intranetIp,
                },
              )
            : row(const [
                (2, OutboundModeBar()),
                (1, NetworkTakeoverTile(TakeoverSwitch.systemProxy)),
                (1, NetworkTakeoverTile(TakeoverSwitch.tun)),
              ]);
        final summaries = row(const [
          (2, ConnectionStatsCard()),
          (2, ProxyGroupsSummaryCard()),
        ]);
        final cellsTop = padding.top + heights.top + heights.control + gap * 2;
        final rowsHeight = cellsTop + heights.middle + gap + padding.bottom;
        final tablesFit = constraints.maxHeight >= rowsHeight + tablesHeight;
        final fills = constraints.maxHeight >= rowsHeight + heights.summary;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: fills ? constraints.maxHeight : null,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Padding(
                  padding: padding,
                  child: Column(
                    spacing: gap,
                    children: [
                      SizedBox(height: heights.top, child: _topRow(row)),
                      fixed(heights.control, controls),
                      SizedBox(
                        height: heights.middle,
                        child: AbsorbPointer(
                          absorbing: editing,
                          child: row([
                            for (final slot in slots)
                              (1, slot.gridCard(gap: gap)),
                          ]),
                        ),
                      ),
                      if (tablesFit)
                        Expanded(child: _detailsRow())
                      else if (fills)
                        Expanded(
                          child: _Dimmed(dimmed: editing, child: summaries),
                        )
                      else
                        fixed(heights.summary, summaries),
                    ],
                  ),
                ),
                if (editing)
                  ..._replaceBadges(
                    context,
                    slots: slots,
                    statusTop: padding.top,
                    top: cellsTop,
                    start: padding.start,
                    column: column,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Fades its cards toward the page and takes them out of reach. A fill drawn
/// over them costs no layer, where an [Opacity] would add one over cards
/// that repaint for as long as they show.
class _Dimmed extends StatelessWidget {
  const _Dimmed({required this.dimmed, required this.child});

  final bool dimmed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final page = DashboardColors.of(context).page;
    return AbsorbPointer(
      absorbing: dimmed,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: dimmed ? _dimAlpha : 0),
        duration: context.disableAnimations ? Duration.zero : _dimDuration,
        builder: (context, alpha, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: alpha == 0
              ? const BoxDecoration()
              : BoxDecoration(color: page.withValues(alpha: alpha)),
          child: child,
        ),
        child: child,
      ),
    );
  }
}

class _MobileDashboard extends ConsumerStatefulWidget {
  const _MobileDashboard({
    required this.controller,
    required this.side,
    required this.platform,
    required this.gap,
    required this.editing,
    required this.cardKeyOf,
    required this.onDone,
  });

  final ScrollController controller;
  final double side;
  final SupportPlatform platform;
  final double gap;
  final bool editing;
  final GlobalKey Function(DashboardWidget widget) cardKeyOf;
  final VoidCallback onDone;

  @override
  ConsumerState<_MobileDashboard> createState() => _MobileDashboardState();
}

class _MobileDashboardState extends ConsumerState<_MobileDashboard> {
  final _visibility = _CardVisibility();
  var _checkPending = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_checkAfterLayout);
  }

  @override
  void didUpdateWidget(_MobileDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_checkAfterLayout);
      widget.controller.addListener(_checkAfterLayout);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_checkAfterLayout);
    _visibility.dispose();
    super.dispose();
  }

  // Positions can change through scrolling or through the layout of a card
  // above. Check the finished geometry once, without rebuilding the flow.
  void _checkAfterLayout() {
    if (widget.editing || _checkPending) return;
    _checkPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkPending = false;
      if (mounted && !widget.editing) _visibility.check();
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(
      dashboardStateProvider.select((state) => state.dashboardWidgets),
    );
    final top = context.contentTopPadding;
    final bottom = 16 + context.bottomInset;
    final platform = widget.platform;
    final side = widget.side;
    _checkAfterLayout();
    return CustomScrollView(
      controller: widget.controller,
      slivers: [
        SliverPadding(
          padding: EdgeInsetsDirectional.fromSTEB(
            side,
            top,
            side,
            bottom,
          ).subtract(DashboardEditBadge.room),
          // A lazy list estimates the cards it has not laid out from the
          // ones it has; cards this uneven move the scroll end as it goes.
          sliver: SliverToBoxAdapter(
            child: DashboardFlow(
              platform: platform,
              fuseCards: platform == SupportPlatform.Android,
              widgets: [
                for (final card in saved)
                  if (card.platforms.contains(platform)) card,
              ],
              twoColumns: false,
              gap: widget.gap,
              editing: widget.editing,
              revealPadding: EdgeInsets.only(top: top, bottom: bottom),
              cardBuilder: (card, {required editing, required members}) {
                final content = RepaintBoundary(
                  key: widget.cardKeyOf(card),
                  child: members == null
                      ? card.card
                      : card.groupedCard(members, editing: editing),
                );
                return editing
                    ? content
                    : _OnScreen(visibility: _visibility, child: content);
              },
              onDone: widget.onDone,
              onLayout: _checkAfterLayout,
            ),
          ),
        ),
      ],
    );
  }
}

class _CardVisibility extends ChangeNotifier {
  void check() => notifyListeners();
}

/// Stops a card's tickers, polls and provider updates out of view, where an
/// update still costs Impeller a frame of the whole screen.
class _OnScreen extends StatefulWidget {
  const _OnScreen({required this.visibility, required this.child});

  final Listenable visibility;
  final Widget child;

  @override
  State<_OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<_OnScreen> {
  var _shown = true;

  @override
  void initState() {
    super.initState();
    widget.visibility.addListener(_check);
  }

  @override
  void didUpdateWidget(_OnScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visibility != oldWidget.visibility) {
      oldWidget.visibility.removeListener(_check);
      widget.visibility.addListener(_check);
    }
  }

  @override
  void dispose() {
    widget.visibility.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) {
      return;
    }
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox) {
      return;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(viewport),
      Offset.zero & box.size,
    );
    final shown = rect.overlaps(Offset.zero & viewport.size);
    if (shown != _shown) {
      setState(() => _shown = shown);
    }
  }

  @override
  Widget build(BuildContext context) =>
      TickerMode(enabled: _shown, child: widget.child);
}
