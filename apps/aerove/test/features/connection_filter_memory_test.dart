import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/connection/connections.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:fl_clash/views/dns_queries.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

TrackerInfo _tracker({
  required String id,
  String host = 'example.com',
  String process = 'curl',
  String network = 'tcp',
  List<String> chains = const ['Proxy'],
  String rule = 'DOMAIN',
  String rulePayload = '',
  DateTime? start,
  int upload = 0,
  int download = 0,
}) {
  return TrackerInfo(
    id: id,
    upload: upload,
    download: download,
    start: start ?? DateTime(2026, 6, 1, 10),
    metadata: Metadata(
      network: network,
      host: host,
      destinationIP: '1.1.1.1',
      destinationPort: '443',
      process: process,
    ),
    chains: chains,
    rule: rule,
    rulePayload: rulePayload,
  );
}

DnsQuery _dns({
  String domain = 'example.com',
  String type = 'A',
  bool cached = false,
  String error = '',
  String rcode = '',
  DateTime? time,
}) {
  return DnsQuery(
    domain: domain,
    type: type,
    cached: cached,
    error: error,
    rcode: rcode,
    time: time ?? DateTime(2026, 6, 1, 10),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connection filter controller saves and restores every field', () {
    final controller = connectionFilters(ConnectionFilterSegment.active);
    expect(controller.status, ConnectionStatus.all);
    expect(controller.order, ConnectionOrder.speed);

    controller.status = ConnectionStatus.proxied;
    controller.order = ConnectionOrder.time;
    controller.toggle(const RecordFilter(RecordFacetKind.network, 'tcp'));
    controller.toggle(const RecordFilter(RecordFacetKind.proxy, 'Proxy'));
    controller.addCondition(
      RecordCondition(
        ConnectionField.host,
        'example.com',
        match: ConditionMatch.equals,
      ),
    );
    controller.addCondition(
      RecordCondition(ConnectionField.app, 'slack', excludes: true),
    );
    final saved = controller.props;
    expect(saved.status, 'proxied');
    expect(saved.order, ConnectionOrder.time);
    expect(saved.facets, hasLength(2));
    expect(saved.conditions, hasLength(2));

    final restored = connectionFilters(ConnectionFilterSegment.recent)
      ..restore(saved);

    expect(restored.status, ConnectionStatus.proxied);
    expect(restored.order, ConnectionOrder.time);
    expect(restored.filters, controller.filters);
    expect(restored.conditions, controller.conditions);
    expect(restored.props, saved);

    restored.reset();
    expect(restored.status, ConnectionStatus.all);
    expect(restored.order, ConnectionOrder.time);
    expect(restored.filters, isEmpty);
    expect(restored.conditions, isEmpty);
  });

  test(
    'connection filters narrow by status, facets and conditions honestly',
    () {
      final proxied = _tracker(
        id: 'proxied',
        host: 'example.com',
        network: 'tcp',
        chains: const ['Proxy'],
        rule: 'DOMAIN',
        rulePayload: 'example.com',
      );
      final direct = _tracker(
        id: 'direct',
        host: 'other.test',
        network: 'udp',
        chains: const ['DIRECT'],
        rule: 'MATCH',
      );
      final unknown = _tracker(
        id: 'unknown',
        host: 'unknown.test',
        network: '',
        chains: const [],
        rule: 'MATCH',
      );
      final items = [proxied, direct, unknown];
      final controller = connectionFilters(ConnectionFilterSegment.recent);

      controller.status = ConnectionStatus.proxied;
      expect(controller.apply(items).map((item) => item.id), ['proxied']);
      controller.status = ConnectionStatus.direct;
      expect(controller.apply(items).map((item) => item.id), ['direct']);
      controller.status = ConnectionStatus.all;
      expect(controller.apply(items).map((item) => item.id), [
        'proxied',
        'direct',
        'unknown',
      ]);

      controller.toggle(const RecordFilter(RecordFacetKind.network, 'tcp'));
      controller.toggle(const RecordFilter(RecordFacetKind.network, 'udp'));
      expect(controller.apply(items).map((item) => item.id), [
        'proxied',
        'direct',
      ]);
      controller.toggle(const RecordFilter(RecordFacetKind.proxy, 'Proxy'));
      expect(controller.apply(items).map((item) => item.id), ['proxied']);

      controller.reset();
      controller.addCondition(RecordCondition(ConnectionField.host, 'example'));
      controller.addCondition(
        RecordCondition(
          ConnectionField.host,
          'other.test',
          match: ConditionMatch.equals,
        ),
      );
      expect(controller.apply(items).map((item) => item.id), [
        'proxied',
        'direct',
      ]);
      controller.addCondition(RecordCondition(ConnectionField.rule, 'MATCH'));
      expect(controller.apply(items).map((item) => item.id), ['direct']);
      controller.addCondition(
        RecordCondition(ConnectionField.host, 'other', excludes: true),
      );
      expect(controller.apply(items), isEmpty);
    },
  );

  test(
    'DNS filter controller restores valid state and drops unknown names',
    () {
      final controller = DnsFilterController();
      controller.status = DnsQueryStatus.failed;
      controller.toggle(const RecordFilter(RecordFacetKind.type, 'AAAA'));
      controller.addCondition(RecordCondition(DnsField.domain, 'test'));
      final saved = controller.props;
      expect(saved.status, 'failed');
      expect(saved.facets.single.kind, RecordFacetKind.type);

      final restored = DnsFilterController()..restore(saved);
      expect(restored.status, DnsQueryStatus.failed);
      expect(restored.filters, controller.filters);
      expect(restored.conditions, controller.conditions);

      final queries = [
        _dns(domain: 'ok.test'),
        _dns(domain: 'bad.test', error: 'timeout'),
        _dns(domain: 'cached.test', cached: true),
      ];
      restored.reset();
      restored.status = DnsQueryStatus.failed;
      expect(restored.apply(queries).map((query) => query.domain), [
        'bad.test',
      ]);
      restored.status = DnsQueryStatus.cached;
      expect(restored.apply(queries).map((query) => query.domain), [
        'cached.test',
      ]);

      restored.restore(
        const RecordFilterProps(
          status: 'bogus',
          conditions: [ConditionProps(field: 'bogus', value: 'x')],
          facets: [FacetProps(kind: RecordFacetKind.network, value: 'tcp')],
        ),
      );
      expect(restored.status, DnsQueryStatus.all);
      expect(restored.conditions, isEmpty);
      expect(restored.filters, isEmpty);
    },
  );

  test('AppSettingProps keeps filter memory per segment through JSON', () {
    const props = AppSettingProps(
      connectionFilters: {
        ConnectionFilterSegment.active: RecordFilterProps(
          status: 'proxied',
          order: ConnectionOrder.speed,
          conditions: [ConditionProps(field: 'host', value: 'api.test')],
          facets: [FacetProps(kind: RecordFacetKind.proxy, value: 'Proxy')],
        ),
        ConnectionFilterSegment.recent: RecordFilterProps(
          order: ConnectionOrder.total,
        ),
        ConnectionFilterSegment.dns: RecordFilterProps(
          status: 'failed',
          facets: [FacetProps(kind: RecordFacetKind.type, value: 'A')],
        ),
      },
    );

    final decoded = AppSettingProps.fromJson(
      Map<String, Object?>.from(jsonDecode(jsonEncode(props.toJson())) as Map),
    );

    expect(
      decoded.connectionFilters[ConnectionFilterSegment.active],
      props.connectionFilters[ConnectionFilterSegment.active],
    );
    expect(
      decoded.connectionFilters[ConnectionFilterSegment.recent]?.order,
      ConnectionOrder.total,
    );
    expect(
      decoded.connectionFilters[ConnectionFilterSegment.dns]?.status,
      'failed',
    );
    expect(AppSettingProps.fromJson(const {}).connectionFilters, isEmpty);
  });

  test('orders recorded and live rows by the chosen order', () {
    final older = _tracker(
      id: 'older',
      download: 100,
      start: DateTime(2026, 6, 1, 10, 0),
    );
    final newer = _tracker(
      id: 'newer',
      download: 300,
      start: DateTime(2026, 6, 1, 10, 1),
    );
    final middle = _tracker(
      id: 'middle',
      download: 200,
      start: DateTime(2026, 6, 1, 10, 2),
    );
    final chronological = [older, newer, middle];

    expect(
      orderRequestTrackerInfos(chronological, ConnectionOrder.time),
      same(chronological),
    );
    expect(
      orderRequestTrackerInfos(
        chronological,
        ConnectionOrder.total,
      ).map((item) => item.id),
      ['older', 'middle', 'newer'],
    );
    expect(
      orderLiveTrackerInfos(
        chronological,
        ConnectionOrder.time,
      ).map((item) => item.id),
      ['middle', 'newer', 'older'],
    );
    expect(
      orderLiveTrackerInfos(
        chronological,
        ConnectionOrder.total,
      ).map((item) => item.id),
      ['newer', 'middle', 'older'],
    );
    expect(
      orderLiveTrackerInfos(chronological, ConnectionOrder.speed),
      same(chronological),
    );
  });

  testWidgets('RequestsView restores, remembers, restores and clears filters', (
    tester,
  ) async {
    const size = Size(1400, 1200);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    final settingSub = container.listen(appSettingProvider, (_, _) {});
    addTearDown(settingSub.close);
    container.read(viewSizeProvider.notifier).update((_) => size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            connectionFilters: const {
              ConnectionFilterSegment.recent: RecordFilterProps(
                status: 'direct',
                order: ConnectionOrder.time,
                facets: [
                  FacetProps(kind: RecordFacetKind.proxy, value: 'DIRECT'),
                ],
              ),
            },
          ),
        );
    final notifier = container.read(requestsProvider.notifier);
    notifier.value = FixedList<TrackerInfo>(500);
    notifier.addRequest(
      _tracker(id: 'alpha', host: 'alpha.test', chains: const ['Proxy']),
    );
    notifier.addRequest(
      _tracker(id: 'beta', host: 'beta.test', chains: const ['DIRECT']),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: RequestsView()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('beta.test'), findsWidgets);
    expect(find.textContaining('alpha.test'), findsNothing);
    expect(
      container
          .read(appSettingProvider)
          .connectionFilters[ConnectionFilterSegment.recent]
          ?.status,
      'direct',
    );

    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('connectionFilterSheet')), findsOneWidget);
    expect(
      tester
          .widget<TonalChip>(find.byKey(const ValueKey('filterStatus_direct')))
          .label,
      'Direct 1',
    );
    expect(
      tester
          .widget<TonalChip>(find.byKey(const ValueKey('filterStatus_proxied')))
          .label,
      'Proxied 1',
    );

    await tester.tap(find.byKey(const ValueKey('filterStatus_proxied')));
    await tester.pumpAndSettle();
    expect(
      container
          .read(appSettingProvider)
          .connectionFilters[ConnectionFilterSegment.recent]
          ?.status,
      'proxied',
    );

    await tester.tap(find.byKey(const ValueKey('clearFilterMemory')));
    await tester.pump();
    expect(
      container.read(appSettingProvider).connectionFilters,
      isNot(contains(ConnectionFilterSegment.recent)),
    );

    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            connectionFilters: const {
              ConnectionFilterSegment.recent: RecordFilterProps(
                status: 'direct',
                facets: [
                  FacetProps(kind: RecordFacetKind.proxy, value: 'DIRECT'),
                ],
              ),
            },
          ),
        );
    await tester.tap(find.byKey(const ValueKey('restoreSavedFilters')));
    await tester.pump();
    expect(
      tester
          .widget<TonalChip>(find.byKey(const ValueKey('filterStatus_direct')))
          .label,
      'Direct 1',
    );

    await tester.tap(find.byKey(const ValueKey('filterStatus_all')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('filterFacet_proxy_DIRECT')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filterFacet_proxy_DIRECT')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('conditionField_host')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('conditionField_host')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('conditionMatch_equals')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('filterConditionValue')),
      'alpha.test',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('addConditionButton')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('addConditionButton')));
    await tester.pumpAndSettle();

    final saved = container
        .read(appSettingProvider)
        .connectionFilters[ConnectionFilterSegment.recent];
    expect(saved?.status, 'all');
    expect(saved?.facets, isEmpty);
    expect(saved?.conditions, hasLength(1));
    expect(saved?.conditions.single.field, 'host');
    expect(saved?.conditions.single.value, 'alpha.test');
    expect(saved?.conditions.single.match, ConditionMatch.equals);
    expect(
      find.byKey(const ValueKey('conditionChip_host_alpha.test')),
      findsOneWidget,
    );

    Navigator.of(
      tester.element(find.byKey(const ValueKey('connectionFilterSheet'))),
    ).pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('alpha.test'), findsWidgets);
    expect(find.textContaining('beta.test'), findsNothing);
    expect(find.byType(RecordMinuteHeader), findsNWidgets(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('DNS page restores its saved filters and clears its segment', (
    tester,
  ) async {
    const size = Size(1400, 1000);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    final settingSub = container.listen(appSettingProvider, (_, _) {});
    addTearDown(settingSub.close);
    container.read(viewSizeProvider.notifier).update((_) => size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            connectionFilters: const {
              ConnectionFilterSegment.active: RecordFilterProps(
                status: 'direct',
              ),
              ConnectionFilterSegment.recent: RecordFilterProps(
                status: 'proxied',
              ),
              ConnectionFilterSegment.dns: RecordFilterProps(
                status: 'failed',
                facets: [FacetProps(kind: RecordFacetKind.type, value: 'A')],
              ),
            },
          ),
        );
    final queries = container.read(dnsQueriesProvider.notifier);
    queries.value = FixedList<DnsQuery>(500);
    queries.addQuery(_dns(domain: 'ok.test'));
    queries.addQuery(_dns(domain: 'bad.test', error: 'timeout'));
    queries.addQuery(_dns(domain: 'cached.test', cached: true));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: DnsQueriesView()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('bad.test'), findsWidgets);
    expect(find.textContaining('ok.test'), findsNothing);
    expect(find.textContaining('cached.test'), findsNothing);

    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TonalChip>(find.byKey(const ValueKey('filterStatus_failed')))
          .label,
      'Failed 1',
    );
    expect(
      tester
          .widget<TonalChip>(find.byKey(const ValueKey('filterStatus_cached')))
          .label,
      'Cached 1',
    );
    await tester.tap(find.byKey(const ValueKey('clearFilterMemory')));
    await tester.pump();
    final remaining = container.read(appSettingProvider).connectionFilters;
    expect(remaining, isNot(contains(ConnectionFilterSegment.dns)));
    expect(remaining, contains(ConnectionFilterSegment.active));
    expect(remaining, contains(ConnectionFilterSegment.recent));

    Navigator.of(
      tester.element(find.byKey(const ValueKey('connectionFilterSheet'))),
    ).pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('ok.test'), findsWidgets);
    expect(find.textContaining('bad.test'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Connections page restores active segment filters and clears '
      'them', (tester) async {
    const size = Size(1400, 1000);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    final settingSub = container.listen(appSettingProvider, (_, _) {});
    addTearDown(settingSub.close);
    container.read(viewSizeProvider.notifier).update((_) => size);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            connectionFilters: const {
              ConnectionFilterSegment.active: RecordFilterProps(
                status: 'direct',
              ),
            },
          ),
        );
    final proxied = _tracker(
      id: 'proxied',
      host: 'proxy.test',
      chains: const ['Proxy'],
    );
    final direct = _tracker(
      id: 'direct',
      host: 'direct.test',
      chains: const ['DIRECT'],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: ConnectionsView(
            connectionsReader: () async => [proxied, direct],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('proxy.test'), findsNothing);
    expect(find.textContaining('direct.test'), findsWidgets);

    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TonalChip>(find.byKey(const ValueKey('filterStatus_direct')))
          .label,
      'Direct 1',
    );
    await tester.tap(find.byKey(const ValueKey('filterStatus_all')));
    await tester.pumpAndSettle();
    expect(
      container
          .read(appSettingProvider)
          .connectionFilters[ConnectionFilterSegment.active]
          ?.status,
      'all',
    );
    await tester.tap(find.byKey(const ValueKey('clearFilterMemory')));
    await tester.pump();
    expect(
      container.read(appSettingProvider).connectionFilters,
      isNot(contains(ConnectionFilterSegment.active)),
    );

    Navigator.of(
      tester.element(find.byKey(const ValueKey('connectionFilterSheet'))),
    ).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('proxy.test'), findsWidgets);
    expect(find.textContaining('direct.test'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
