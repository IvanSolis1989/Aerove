import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/dns_queries.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

const _locale = Locale('zh', 'CN');

TrackerInfo _tracker({
  required String id,
  String host = 'api.test',
  String destinationIP = '1.2.3.4',
  String destinationPort = '8443',
  String process = 'curl',
  List<String> chains = const ['Node', 'Group'],
  String rule = 'DOMAIN',
  String rulePayload = 'api.test',
  DateTime? start,
}) {
  return TrackerInfo(
    id: id,
    start: start ?? DateTime(2026, 6, 1, 10, 0, 10),
    metadata: Metadata(
      network: 'tcp',
      host: host,
      destinationIP: destinationIP,
      destinationPort: destinationPort,
      process: process,
    ),
    chains: chains,
    rule: rule,
    rulePayload: rulePayload,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final queryTime = DateTime(2026, 6, 1, 10, 0, 6);
  final query = DnsQuery(
    domain: 'api.test',
    type: 'A',
    time: queryTime,
    answers: const ['1.2.3.4'],
    upstream: '8.8.8.8',
    rcode: 'NOERROR',
    delay: 12,
  );
  final target = _tracker(id: 'target');
  final related = _tracker(id: 'related');
  final unrelated = _tracker(
    id: 'unrelated',
    host: 'else.test',
    destinationIP: '5.6.7.8',
    destinationPort: '443',
    chains: const ['Other'],
    rule: 'MATCH',
    rulePayload: '',
  );

  Future<void> pumpDetail(
    WidgetTester tester, {
    required Widget child,
    Size size = const Size(1200, 1800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      TestApp(
        locale: _locale,
        homeBuilder: (child) => Scaffold(body: child),
        child: SheetProvider(type: SheetType.page, child: child),
      ),
    );
    await tester.pump();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }

  testWidgets('detail shows route, linked DNS, timeline and deduped related '
      'connections in Chinese without HTTP placeholders', (tester) async {
    await pumpDetail(
      tester,
      child: TrackerInfoDetailView(
        trackerInfo: target,
        dnsQueries: [query],
        requests: [target, related, related, unrelated],
      ),
    );

    expect(find.text('连接路线'), findsOneWidget);
    expect(find.text('代理链'), findsWidgets);
    expect(find.text('Group'), findsOneWidget);
    expect(find.text('Node'), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('timeline_status_4')));
    expect(find.text('关联DNS查询'), findsOneWidget);
    expect(
      find.byKey(
        ValueKey('linkedDns_A_api.test_${queryTime.microsecondsSinceEpoch}_0'),
      ),
      findsOneWidget,
    );
    expect(find.text('时间线'), findsOneWidget);
    expect(find.text('DNS查询: api.test'), findsOneWidget);
    expect(find.text('规则: DOMAIN(api.test)'), findsOneWidget);
    expect(find.text('代理链: Group → Node'), findsOneWidget);
    expect(find.text('连接建立: TCP 1.2.3.4:8443'), findsOneWidget);
    expect(find.text('状态: 已记录请求'), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline_dns_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline_rule_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline_route_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline_connection_3')), findsOneWidget);
    expect(find.textContaining('HTTP'), findsNothing);

    await scrollTo(
      tester,
      find.byKey(const ValueKey('relatedConnection_related')),
    );
    expect(find.text('相关连接'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('relatedConnection_related')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('relatedConnection_unrelated')),
      findsNothing,
    );
    final relatedRow = find.byKey(const ValueKey('relatedConnection_related'));
    expect(
      find.descendant(of: relatedRow, matching: find.text('相同主机')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: relatedRow, matching: find.text('相同目标')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: relatedRow, matching: find.text('相同DNS查询')),
      findsOneWidget,
    );
    expect(tester.takeException(), null);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('detail degrades when rule, chains and DNS are missing', (
    tester,
  ) async {
    final bare = TrackerInfo(
      id: 'bare',
      start: DateTime(2026, 6, 1, 10),
      metadata: const Metadata(),
      chains: const [],
      rule: '',
      rulePayload: '',
    );
    await pumpDetail(tester, child: TrackerInfoDetailView(trackerInfo: bare));

    await scrollTo(tester, find.byKey(const ValueKey('timeline_status_1')));
    expect(find.text('规则: 未经规则'), findsOneWidget);
    expect(find.text('状态: 已记录请求'), findsOneWidget);
    expect(find.textContaining('代理链:'), findsNothing);
    expect(find.textContaining('DNS查询:'), findsNothing);
    expect(tester.takeException(), null);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('DNS query detail lists its associated connections', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      size: const Size(1200, 1000),
      child: DnsQueryDetailView(
        dnsQuery: query,
        requests: [target, related, related, unrelated],
      ),
    );

    await scrollTo(
      tester,
      find.byKey(const ValueKey('relatedConnection_related')),
    );
    expect(find.text('相关连接'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('relatedConnection_target')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('relatedConnection_related')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('relatedConnection_unrelated')),
      findsNothing,
    );
    expect(tester.takeException(), null);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
