import 'package:collection/collection.dart';
import 'package:fl_clash/common/l10n_labels.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

/// One list's filters and ordering, and how they are remembered in the app
/// settings.
class ConditionFilterController<T extends Object, S extends Enum>
    extends ChangeNotifier {
  final List<RecordFacet<T>> facets;
  final List<S> statuses;
  final List<RecordField<T>> fields;
  final ConnectionOrder defaultOrder;
  final String Function(S status) labelOf;
  final bool Function(S status, T item) _statusHolds;
  final RecordField<T>? Function(RecordFacetKind kind)? _fieldOf;
  late S _status;
  late ConnectionOrder _order;
  var _conditions = <RecordCondition<T>>[];
  var _filters = <RecordFilter>[];

  ConditionFilterController({
    required this.facets,
    required this.statuses,
    required this.fields,
    required this.labelOf,
    required bool Function(S status, T item) statusHolds,
    this.defaultOrder = ConnectionOrder.time,
    RecordField<T>? Function(RecordFacetKind kind)? fieldOf,
  }) : _statusHolds = statusHolds,
       _fieldOf = fieldOf {
    _status = statuses.first;
    _order = defaultOrder;
  }

  bool statusHolds(S status, T item) => _statusHolds(status, item);

  S get status => _status;

  set status(S status) {
    if (status == _status) {
      return;
    }
    _status = status;
    notifyListeners();
  }

  ConnectionOrder get order => _order;

  set order(ConnectionOrder order) {
    if (order == _order) {
      return;
    }
    _order = order;
    notifyListeners();
  }

  RecordFacet<T>? facetOf(RecordFacetKind kind) =>
      facets.firstWhereOrNull((facet) => facet.kind == kind);

  RecordField<T>? fieldOf(RecordFacetKind kind) => _fieldOf?.call(kind);

  List<RecordCondition<T>> get conditions => _conditions;

  List<RecordFilter> get filters => _filters;

  List<String> selectedOf(RecordFacetKind kind) => [
    for (final filter in _filters)
      if (filter.kind == kind) filter.value,
  ];

  bool get narrowsPastStatus => _filters.isNotEmpty || _conditions.isNotEmpty;

  bool get isFiltering =>
      narrowsPastStatus || _status != statuses.first || _order != defaultOrder;

  void add(RecordFilter filter) {
    if (_filters.contains(filter)) {
      return;
    }
    _filters = [..._filters, filter];
    notifyListeners();
  }

  void remove(RecordFilter filter) {
    if (!_filters.contains(filter)) {
      return;
    }
    _filters = [..._filters]..remove(filter);
    notifyListeners();
  }

  void toggle(RecordFilter filter) {
    _filters.contains(filter) ? remove(filter) : add(filter);
  }

  void replaceAll(Iterable<RecordFilter> filters) {
    _filters = [...filters];
    notifyListeners();
  }

  void addCondition(RecordCondition<T> condition) {
    if (_conditions.contains(condition)) {
      return;
    }
    _conditions = [..._conditions, condition];
    notifyListeners();
  }

  void removeCondition(RecordCondition<T> condition) {
    if (!_conditions.contains(condition)) {
      return;
    }
    _conditions = [..._conditions]..remove(condition);
    notifyListeners();
  }

  void clearConditions() {
    if (_conditions.isEmpty) {
      return;
    }
    _conditions = [];
    notifyListeners();
  }

  void clearFacet(RecordFacetKind kind) {
    _filters = [
      for (final filter in _filters)
        if (filter.kind != kind) filter,
    ];
    notifyListeners();
  }

  bool Function(T item)? get shows {
    final status = _status;
    final matches = _matcherOf(_conditions, _filters);
    if (status == statuses.first && matches == null) {
      return null;
    }
    return (item) => statusHolds(status, item) && (matches?.call(item) ?? true);
  }

  List<T> apply(List<T> items) {
    final shows = this.shows;
    if (shows == null) {
      return items;
    }
    return items.where(shows).toList();
  }

  int countOf(S status, Iterable<T> items) {
    var count = 0;
    for (final item in items) {
      if (statusHolds(status, item)) {
        count++;
      }
    }
    return count;
  }

  /// The selected values of every facet and, for a facet being edited, the
  /// values present in [items] that match the other filters.
  Map<RecordFacetKind, List<String>> facetOptionsOf(Iterable<T> items) {
    final offered = items is List<T> ? items : items.toList();
    final result = <RecordFacetKind, List<String>>{};
    for (final facet in facets) {
      final selected = selectedOf(facet.kind);
      final options = facet.optionsOf(offered, selected: selected);
      if (options.isNotEmpty) {
        result[facet.kind] = options;
      }
    }
    return result;
  }

  bool Function(T)? _matcherOf(
    List<RecordCondition<T>> conditions,
    List<RecordFilter> filters,
  ) {
    if (conditions.isEmpty && filters.isEmpty) {
      return null;
    }
    final (:excluding, :rows) = _rowsOf(conditions, filters);
    return conditionsMatcher(excluding, rows.values);
  }

  ConditionRows<T> _rowsOf(
    List<RecordCondition<T>> conditions,
    List<RecordFilter> filters,
  ) {
    final (:excluding, :rows) = conditionRows(conditions);
    for (final filter in filters) {
      final facet = facetOf(filter.kind);
      if (facet != null) {
        final field = fieldOf(filter.kind);
        (rows[field ?? filter.kind] ??= []).add(
          (item) => facet.valuesOf(item).contains(filter.value),
        );
      }
    }
    return (excluding: excluding, rows: rows);
  }

  RecordFilterProps get props => RecordFilterProps(
    status: _status.name,
    order: _order,
    conditions: [
      for (final condition in _conditions)
        ConditionProps(
          field: condition.field.name,
          value: condition.value,
          excludes: condition.excludes,
          match: condition.match,
        ),
    ],
    facets: [
      for (final filter in _filters)
        FacetProps(kind: filter.kind, value: filter.value),
    ],
  );

  /// Restores saved filters; null gives the segment's defaults.
  void restore(RecordFilterProps? props) {
    if (props == null) {
      _status = statuses.first;
      _order = defaultOrder;
      _conditions = [];
      _filters = [];
      notifyListeners();
      return;
    }
    _status = statuses.asNameMap()[props.status] ?? statuses.first;
    _order = props.order;
    final fieldsByName = fields.asNameMap();
    _conditions = [
      for (final saved in props.conditions)
        if (fieldsByName[saved.field] case final field?)
          RecordCondition(
            field,
            saved.value,
            excludes: saved.excludes,
            match: saved.match,
          ),
    ];
    _filters = [
      for (final saved in props.facets)
        if (facetOf(saved.kind) != null && saved.value.isNotEmpty)
          RecordFilter(saved.kind, saved.value),
    ];
    notifyListeners();
  }

  void reset() => restore(null);
}

class ConnectionFilterController
    extends ConditionFilterController<TrackerInfo, ConnectionStatus> {
  ConnectionFilterController({super.defaultOrder})
    : super(
        facets: trackerInfoFacets,
        statuses: ConnectionStatus.values,
        fields: ConnectionField.values,
        labelOf: (status) => status.label,
        statusHolds: _connectionStatusHolds,
        fieldOf: (kind) => switch (kind) {
          RecordFacetKind.app => ConnectionField.app,
          RecordFacetKind.proxy => ConnectionField.exit,
          RecordFacetKind.rule => ConnectionField.rule,
          RecordFacetKind.network => ConnectionField.net,
          _ => null,
        },
      );
}

class DnsFilterController
    extends ConditionFilterController<DnsQuery, DnsQueryStatus> {
  DnsFilterController()
    : super(
        facets: dnsQueryFacets,
        statuses: DnsQueryStatus.values,
        fields: DnsField.values,
        labelOf: (status) => status.label,
        statusHolds: _dnsStatusHolds,
      );
}

bool isDirectTracker(TrackerInfo trackerInfo) =>
    trackerExitOf(trackerInfo).toUpperCase() == 'DIRECT';

bool isProxiedTracker(TrackerInfo trackerInfo) {
  final exit = trackerExitOf(trackerInfo);
  return exit.isNotEmpty && exit.toUpperCase() != 'DIRECT';
}

bool _connectionStatusHolds(ConnectionStatus status, TrackerInfo trackerInfo) =>
    switch (status) {
      ConnectionStatus.all => true,
      ConnectionStatus.proxied => isProxiedTracker(trackerInfo),
      ConnectionStatus.direct => isDirectTracker(trackerInfo),
    };

bool _dnsStatusHolds(DnsQueryStatus status, DnsQuery dnsQuery) =>
    switch (status) {
      DnsQueryStatus.all => true,
      DnsQueryStatus.failed => dnsQuery.isFailed,
      DnsQueryStatus.cached => dnsQuery.cached,
    };

final trackerInfoFacets = <RecordFacet<TrackerInfo>>[
  RecordFacet(
    RecordFacetKind.network,
    (info) => [if (info.metadata.network.isNotEmpty) info.metadata.network],
    labelOf: (value) => value.toUpperCase(),
  ),
  RecordFacet(
    RecordFacetKind.rule,
    (info) => [
      if (connectionRuleText(info).isNotEmpty) connectionRuleText(info),
    ],
  ),
  RecordFacet(
    RecordFacetKind.app,
    (info) => [if (info.metadata.process.isNotEmpty) info.metadata.process],
  ),
  RecordFacet(RecordFacetKind.proxy, (info) => info.chains),
];

final dnsQueryFacets = <RecordFacet<DnsQuery>>[
  RecordFacet(RecordFacetKind.type, (query) => [query.type]),
  RecordFacet(
    RecordFacetKind.initiator,
    (query) => [if (query.initiator != null) query.initiator!.name],
    labelOf: (value) =>
        DnsQueryInitiator.values.asNameMap()[value]?.label ?? value,
  ),
  RecordFacet(
    RecordFacetKind.rcode,
    (query) => [if (query.rcode.isNotEmpty) query.rcode],
  ),
];

int trackerTotalTraffic(TrackerInfo trackerInfo) =>
    trackerInfo.upload + trackerInfo.download;

int trackerSpeed(TrackerInfo trackerInfo) =>
    (trackerInfo.downloadSpeed ?? 0) + (trackerInfo.uploadSpeed ?? 0);

/// Orders recorded requests bottom-up for a reversed list: oldest or smallest
/// first, so the newest or largest shows on top.
List<TrackerInfo> orderRequestTrackerInfos(
  List<TrackerInfo> items,
  ConnectionOrder order,
) {
  if (order == ConnectionOrder.time) {
    return items;
  }
  final indexed = items.indexed.toList();
  indexed.sort((a, b) {
    final left = a.$2;
    final right = b.$2;
    final primary = switch (order) {
      ConnectionOrder.total => trackerTotalTraffic(
        left,
      ).compareTo(trackerTotalTraffic(right)),
      ConnectionOrder.speed => trackerSpeed(
        left,
      ).compareTo(trackerSpeed(right)),
      ConnectionOrder.time => 0,
    };
    if (primary != 0) {
      return primary;
    }
    final total = trackerTotalTraffic(
      left,
    ).compareTo(trackerTotalTraffic(right));
    if (total != 0) {
      return total;
    }
    final start = left.start.compareTo(right.start);
    if (start != 0) {
      return start;
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

/// Orders live connections top-down: [ConnectionOrder.speed] keeps the speed
/// ranker's own order.
List<TrackerInfo> orderLiveTrackerInfos(
  List<TrackerInfo> items,
  ConnectionOrder order,
) {
  if (order == ConnectionOrder.speed) {
    return items;
  }
  if (order == ConnectionOrder.time) {
    return [...items]..sort((a, b) {
      final start = b.start.compareTo(a.start);
      return start != 0 ? start : a.id.compareTo(b.id);
    });
  }
  final sorted = [...items]
    ..sort((a, b) {
      final total = trackerTotalTraffic(b).compareTo(trackerTotalTraffic(a));
      if (total != 0) {
        return total;
      }
      final start = b.start.compareTo(a.start);
      return start != 0 ? start : a.id.compareTo(b.id);
    });
  return sorted;
}

ConnectionFilterController connectionFilters(ConnectionFilterSegment segment) =>
    ConnectionFilterController(
      defaultOrder: segment == ConnectionFilterSegment.active
          ? ConnectionOrder.speed
          : ConnectionOrder.time,
    );
