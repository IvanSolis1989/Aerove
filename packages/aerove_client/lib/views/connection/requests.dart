import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RequestsView extends ConsumerStatefulWidget {
  final ScrollController? scrollController;

  const RequestsView({super.key, this.scrollController});

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView>
    with RouteMotionHoldMixin<RequestsView> {
  final _listController = TrackerInfoListController();
  late final ConnectionFilterController _filters;
  var _restoringFilters = false;
  RecordSort? _columnSort;
  late final ScrollController _scrollController;
  late final _physics = FollowEndScrollPhysics(
    isFollowing: () => _listController.value.autoScrollToEnd,
  );
  Timer? _feedTimer;

  @override
  void initState() {
    super.initState();
    _scrollController =
        widget.scrollController ??
        sheetScrollController(context, initialScrollOffset: double.maxFinite);
    _filters = connectionFilters(ConnectionFilterSegment.recent)
      ..restore(ref.savedConnectionFilters(ConnectionFilterSegment.recent))
      ..addListener(_onFiltersChanged);
    ref.listenManual(
      appSettingProvider.select((state) => state.connectionFilters),
      (_, _) {},
    );
    _listController.setTrackerInfos(ref.read(requestsProvider).list);
    ref.listenManual(requestsProvider.select((state) => state.revision), (
      _,
      _,
    ) {
      updateRequestsThrottler();
    });
  }

  @override
  void dispose() {
    _feedTimer?.cancel();
    _filters
      ..removeListener(_onFiltersChanged)
      ..dispose();
    _listController.dispose();
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  void _onFiltersChanged() {
    if (_restoringFilters) {
      return;
    }
    ref.saveConnectionFilters(ConnectionFilterSegment.recent, _filters.props);
  }

  Future<void> _showFilters() {
    return showConnectionFilterSheet<TrackerInfo, ConnectionStatus>(
      context,
      controller: _filters,
      itemsOf: () => _listController.value.list,
      orders: ConnectionOrder.values,
      onRestoreSaved: _restoreSavedFilters,
      onClearMemory: _clearFilterMemory,
    );
  }

  void _restoreSavedFilters() {
    final saved = ref.savedConnectionFilters(ConnectionFilterSegment.recent);
    _restoringFilters = true;
    _filters.restore(saved);
    _restoringFilters = false;
    if (!mounted) {
      return;
    }
    context.showNotifier(
      saved == null
          ? context.appLocalizations.filterMemoryEmpty
          : context.appLocalizations.filterMemoryRestored,
    );
  }

  void _clearFilterMemory() {
    _restoringFilters = true;
    _filters.reset();
    _restoringFilters = false;
    ref.clearSavedConnectionFilters(ConnectionFilterSegment.recent);
    if (!mounted) {
      return;
    }
    context.showNotifier(
      context.appLocalizations.filterMemoryCleared,
      level: MessageLevel.success,
    );
  }

  List<IconButtonData> _buildActions(BuildContext context) {
    return [
      IconButtonData(
        glyph: AppGlyphs.filter,
        tooltip: context.appLocalizations.filter,
        isSelected: _filters.isFiltering,
        onPressed: _showFilters,
      ),
    ];
  }

  void _showLatestRequests() =>
      _listController.setTrackerInfos(ref.read(requestsProvider).list);

  void updateRequestsThrottler() {
    if (pageHidden) {
      updateWhenRouteSettled(_showLatestRequests);
      return;
    }
    _feedTimer ??= Timer(renderThrottleDuration, () {
      _feedTimer = null;
      if (!mounted) {
        return;
      }
      updateWhenRouteSettled(_showLatestRequests);
    });
  }

  Widget _buildRequestItem(
    BuildContext context,
    TrackerInfo trackerInfo, {
    required RecordTable<TrackerInfo>? table,
    required String detailTitle,
    required bool striped,
  }) {
    if (table != null) {
      return TrackerInfoTableRow(
        key: Key(trackerInfo.id),
        trackerInfo: trackerInfo,
        table: table,
        striped: striped,
        isLive: false,
        detailTitle: detailTitle,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: recordListGap),
      child: TrackerInfoItem(
        key: Key(trackerInfo.id),
        trackerInfo: trackerInfo,
        isLive: false,
        onClickKeyword: (value) {
          context.commonScaffoldState?.addKeyword(value);
        },
        detailTitle: detailTitle,
      ),
    );
  }

  Widget _buildMinuteList(
    BuildContext context,
    List<TrackerInfo> requests, {
    required RecordTable<TrackerInfo>? table,
    required String detailTitle,
    required EdgeInsetsGeometry padding,
  }) {
    final groups = recordMinuteGroups(
      requests,
      (trackerInfo) => trackerInfo.start,
      DateTime.now(),
    );
    final rows = GroupedMinuteRows<TrackerInfo>(
      groups,
      (trackerInfo) => ValueKey('request_${trackerInfo.id}'),
    );
    final stripes = <String, bool>{};
    for (var index = 0; index < rows.length; index++) {
      final row = rows.rowAt(index);
      if (row is MinuteRecord<TrackerInfo>) {
        stripes[row.item.id] = row.index.isOdd;
      }
    }
    return RecordMinuteList<TrackerInfo>(
      rows: rows,
      controller: _scrollController,
      physics: _physics,
      padding: padding,
      recordExtent: table?.rowHeight ?? 104,
      itemBuilder: (trackerInfo) => _buildRequestItem(
        context,
        trackerInfo,
        table: table,
        detailTitle: detailTitle,
        striped: stripes[trackerInfo.id] ?? false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _filters,
      builder: (context, _) {
        final appLocalizations = context.appLocalizations;
        return CommonScaffold(
          title: PageLabel.requests.label,
          iconActions: _buildActions(context),
          searchState: AppBarSearchState(onSearch: _listController.search),
          onKeywordsUpdate: _listController.updateKeywords,
          body: ValueListenableBuilder<TrackerInfosState>(
            valueListenable: _listController,
            builder: (context, state, _) {
              final requests = orderRequestTrackerInfos(
                _filters.apply(state.list),
                _filters.order,
              );
              final grouped =
                  _filters.order == ConnectionOrder.time && _columnSort == null;
              final detailTitle = appLocalizations.details(
                appLocalizations.request,
              );
              final listPadding = EdgeInsets.only(
                top: context.contentTopPadding,
                bottom: 16 + context.bottomInset,
              );
              return NullStatusSwitcher(
                isEmpty: requests.isEmpty,
                isSearching: state.isSearching || _filters.narrowsPastStatus,
                nullStatus: NullStatus(
                  label: appLocalizations.nullTip(appLocalizations.requests),
                  illustration: NullStatusIllustration.requests,
                ),
                child: RecordTableFrame<TrackerInfo>(
                  tableId: 'requests',
                  items: requests,
                  reverse: true,
                  onSortChanged: (sort) {
                    if (sort == _columnSort) {
                      return;
                    }
                    setState(() => _columnSort = sort);
                  },
                  columnsOf: (width) =>
                      trackerInfoColumns(context, width: width, isLive: false),
                  builder: (context, table, requests) => Align(
                    alignment: Alignment.topCenter,
                    child: FloatingScrollbar(
                      controller: _scrollController,
                      hintBuilder: (fraction) {
                        final index = (fraction * (requests.length - 1))
                            .round();
                        return requests[index].start.showFull;
                      },
                      child: ScrollToEndBox(
                        controller: _scrollController,
                        enable: state.autoScrollToEnd,
                        onCancelToEnd: () {
                          _listController.setAutoScrollToEnd(false);
                        },
                        onResumeToEnd: () {
                          _listController.resumeAutoScrollToEnd(
                            ref.read(requestsProvider).list,
                          );
                        },
                        child: grouped
                            ? _buildMinuteList(
                                context,
                                requests,
                                table: table,
                                detailTitle: detailTitle,
                                padding: listPadding,
                              )
                            : TrackerInfoList(
                                reverse: true,
                                shrinkWrap: true,
                                physics: _physics,
                                controller: _scrollController,
                                padding: listPadding,
                                trackerInfos: requests,
                                table: table,
                                detailTitle: detailTitle,
                              ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
