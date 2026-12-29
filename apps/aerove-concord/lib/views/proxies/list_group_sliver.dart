part of 'list.dart';

Widget _groupColumn({
  required List<Group> groups,
  required int column,
  required int columnCount,
  required Set<String> active,
  required Widget Function(Group) expanded,
  required Widget Function(List<Group>) folded,
}) {
  final slivers = <Widget>[];
  var run = <Group>[];
  for (var index = column; index < groups.length; index += columnCount) {
    final group = groups[index];
    if (active.contains(group.name)) {
      if (run.isNotEmpty) {
        slivers.add(folded(run));
        run = [];
      }
      slivers.add(expanded(group));
    } else {
      run.add(group);
    }
  }
  if (run.isNotEmpty) slivers.add(folded(run));
  return SliverMainAxisGroup(slivers: slivers);
}

/// Folded headers have a fixed extent and need neither a pinned sliver nor
/// a listener for every offscreen group.
class _CollapsedGroupRun extends StatelessWidget {
  const _CollapsedGroupRun({
    super.key,
    required this.groups,
    required this.gap,
    required this.onChange,
    required this.onScrollToSelected,
    required this.headerKeyOf,
  });

  final List<Group> groups;
  final double gap;
  final ValueChanged<String> onChange;
  final ValueChanged<Group> onScrollToSelected;
  final GlobalKey Function(String) headerKeyOf;

  @override
  Widget build(BuildContext context) {
    final height = listHeaderHeight;
    return SliverPrismList(
      itemCount: groups.length,
      itemExtent: height + gap,
      addAutomaticKeepAlives: false,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final index = groups.indexWhere((group) => group.name == key.value);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) {
        final group = groups[index];
        final shape = AppShape.all(AppCorner.xl.ap(context));
        final header = SizedBox(
          height: height,
          child: KeyedSubtree(
            key: headerKeyOf(group.name),
            child: ListHeader(
              key: ValueKey(group.name),
              group: group,
              onChange: onChange,
              onScrollToSelected: onScrollToSelected,
              isExpand: false,
              unfold: kAlwaysDismissedAnimation,
              enterAnimated: false,
            ),
          ),
        );
        return Padding(
          key: ValueKey(group.name),
          padding: EdgeInsets.only(bottom: gap),
          child: LiquidGlassScope.of(context)
              ? CardGroup(shape: shape, child: header)
              : DecoratedBox(
                  decoration: ShapeDecoration(
                    color: context.raisedSurfaceLevel.colorOf(
                      context.colorScheme,
                    ),
                    shape: shape,
                  ),
                  child: header,
                ),
        );
      },
    );
  }
}

class _GroupSliverKey extends ValueKey<String> {
  const _GroupSliverKey(super.value);
}

/// Watches only its own group's fold state, so folding one group leaves the
/// cards of every other group untouched, and keeps its rows sliver while the
/// inputs that shape it are equal.
class _GroupSliver extends ConsumerStatefulWidget {
  const _GroupSliver({
    super.key,
    required this.group,
    required this.columns,
    required this.cardType,
    required this.gap,
    required this.onChange,
    required this.onScrollToSelected,
    required this.animateOnMount,
    required this.onSettled,
    required this.headerKeyOf,
  });

  final Group group;
  final int columns;
  final ProxyCardType cardType;
  final double gap;
  final void Function(String groupName) onChange;
  final ValueChanged<Group> onScrollToSelected;
  final bool animateOnMount;
  final void Function(String groupName, bool open) onSettled;
  final GlobalKey Function(String) headerKeyOf;

  @override
  ConsumerState<_GroupSliver> createState() => _GroupSliverState();
}

class _GroupSliverState extends ConsumerState<_GroupSliver>
    with SingleTickerProviderStateMixin {
  Widget? _rows;
  (double, double)? _rowsShape;
  late final _controller = AnimationController(
    vsync: this,
    value:
        !widget.animateOnMount &&
            ref.read(unfoldSetProvider).contains(widget.group.name)
        ? 1
        : 0,
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_handleStatus);
    ref.listenManual(
      unfoldSetProvider.select((state) => state.contains(widget.group.name)),
      (_, isExpand) => _handleUnfold(isExpand),
    );
    if (_controller.isDismissed) _notifyFolded();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animateOnMount &&
        _controller.isDismissed &&
        ref.read(unfoldSetProvider).contains(widget.group.name)) {
      _handleUnfold(true);
    }
  }

  void _handleStatus(AnimationStatus status) {
    setState(() {});
    if (status == AnimationStatus.completed) {
      widget.onSettled(widget.group.name, true);
    } else if (status == AnimationStatus.dismissed) {
      _notifyFolded();
    }
  }

  void _notifyFolded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _controller.isDismissed &&
          !ref.read(unfoldSetProvider).contains(widget.group.name)) {
        widget.onSettled(widget.group.name, false);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleUnfold(bool isExpand) {
    UnfoldMotion.run(
      _controller,
      open: isExpand,
      animate: !context.disableAnimations,
    );
  }

  @override
  void didUpdateWidget(_GroupSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.group != oldWidget.group ||
        widget.columns != oldWidget.columns ||
        widget.cardType != oldWidget.cardType) {
      _rows = null;
    }
  }

  Widget _buildCard(Proxy proxy) {
    final group = widget.group;
    final cardType = widget.cardType;
    return MemoBuilder(
      inputs: [proxy, group.name, group.type, group.testUrl, cardType],
      builder: (context) => SurfaceScope(
        level: context.raisedSurfaceLevel,
        child: Padding(
          padding: const EdgeInsets.only(bottom: proxyGridSpacing),
          child: ProxyCard(
            key: ValueKey('${group.name}.${proxy.name}'),
            testUrl: group.testUrl,
            type: cardType,
            groupType: group.type,
            proxy: proxy,
            groupName: group.name,
          ),
        ),
      ),
    );
  }

  /// Rows past the [count] the unfolding shows stay hidden until it settles,
  /// and build one after another behind the ones it shows.
  Widget _buildRows(double extent, double unfoldingExtent, int count) {
    final proxies = widget.group.all;
    final columns = widget.columns;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: _headerInset),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 8,
          mainAxisExtent: extent,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final row = index ~/ columns;
            final proxy = proxies[index];
            return UnfoldRow(
              key: ValueKey(proxy.name),
              motion: _controller,
              buildAfter: row < count
                  ? max(0.0, 1 - (row + 1) * extent / unfoldingExtent)
                  : min(0.6 + 0.1 * (row - count), 0.95),
              builder: (_) => _buildCard(proxy),
            );
          },
          childCount: proxies.length,
          addAutomaticKeepAlives: false,
          findChildIndexCallback: proxyIndexFinder(proxies),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupName = widget.group.name;
    final isExpand = ref.watch(
      unfoldSetProvider.select((state) => state.contains(groupName)),
    );
    Widget? rows;
    if (!_controller.isDismissed && widget.group.all.isNotEmpty) {
      final extent = getRowExtent(widget.cardType);
      final columns = widget.columns;
      final rowCount = (widget.group.all.length + columns - 1) ~/ columns;
      final visible = min(
        rowCount.toDouble(),
        MediaQuery.sizeOf(context).height / extent,
      );
      final count = min(rowCount, visible.floor() + 1);
      final unfoldingExtent =
          count * extent + (count == rowCount ? _lastRowGrowth : 0);
      if (_rows == null || _rowsShape != (extent, unfoldingExtent)) {
        _rows = _buildRows(extent, unfoldingExtent, count);
        _rowsShape = (extent, unfoldingExtent);
      }
      rows = UnfoldSliver(
        motion: _controller,
        unfoldingExtent: unfoldingExtent,
        reach: 0,
        decoration: const BoxDecoration(),
        sliver: SliverMainAxisGroup(
          slivers: [
            _rows!,
            const SliverToBoxAdapter(child: SizedBox(height: _lastRowGrowth)),
          ],
        ),
      );
    } else {
      _rows = null;
    }
    final columns = widget.columns;
    final rowCount = (widget.group.all.length + columns - 1) ~/ columns;
    final groupExtent =
        listHeaderHeight +
        (rows == null
            ? 0
            : _rowsExtent(rowCount, getRowExtent(widget.cardType)));
    bool? headerVisible;
    Widget? header;
    return SliverPadding(
      padding: EdgeInsets.only(bottom: widget.gap),
      sliver: SliverGlassGroup(
        radius: AppRadius.all(AppCorner.xl.ap(context)),
        slivers: [
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final visible =
                  constraints.remainingCacheExtent > 0 &&
                  constraints.scrollOffset + constraints.cacheOrigin <
                      groupExtent;
              if (visible == headerVisible) return header!;
              headerVisible = visible;
              if (!visible) {
                return header = SliverToBoxAdapter(
                  child: SizedBox(height: listHeaderHeight),
                );
              }
              return header = PinnedHeaderSliver(
                child: SizedBox(
                  height: listHeaderHeight,
                  child: RepaintBoundary(
                    child: KeyedSubtree(
                      key: widget.headerKeyOf(groupName),
                      child: ListHeader(
                        key: ValueKey(groupName),
                        enterAnimated: false,
                        onScrollToSelected: widget.onScrollToSelected,
                        isExpand: isExpand,
                        unfold: _controller,
                        group: widget.group,
                        onChange: widget.onChange,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (rows != null) _HeaderClippedRows(sliver: rows),
        ],
      ),
    );
  }
}

/// Leave the portion behind the pinned header clear in translucent materials.
class _HeaderClippedRows extends SingleChildRenderObjectWidget {
  const _HeaderClippedRows({required Widget sliver}) : super(child: sliver);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeaderClippedRows();
}

class _RenderHeaderClippedRows extends RenderProxySliver {
  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final extent = geometry!.paintExtent;
    final covered = min(max(constraints.overlap, 0.0), extent);
    if (covered == 0) {
      _clip.layer = null;
      super.paint(context, offset);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTRB(0, covered, constraints.crossAxisExtent, extent),
      super.paint,
      oldLayer: _clip.layer,
    );
  }
}
