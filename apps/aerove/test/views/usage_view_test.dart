import 'package:drift/native.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/usage/usage.dart';
import 'package:fl_clash/views/usage/usage_all.dart';
import 'package:fl_clash/views/usage/usage_shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

UsageSample _sample({
  String app = 'com.example.app',
  String domain = 'example.com',
  String host = 'example.com',
  String node = 'HK-01',
  bool direct = false,
  int up = 30,
  int down = 30,
}) {
  return UsageSample(
    slot: DateTime(2026, 12, 15, 9, 30),
    app: app,
    domain: domain,
    host: host,
    node: node,
    direct: direct,
    up: up,
    down: down,
  );
}

void main() {
  late UsageDatabase database;

  setUp(() {
    database = UsageDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> pumpView(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        locale: const Locale('zh', 'CN'),
        child: UsageView(
          database: database,
          connectionsReader: () async => const [],
          now: () => DateTime(2026, 12, 15, 12),
          collectOnStart: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows period switch, summaries and all four rankings', (
    tester,
  ) async {
    await database.ingest(1, [
      _sample(up: 30, down: 30),
      _sample(app: '', domain: '', host: '', node: '', up: 10, down: 10),
    ]);
    await pumpView(tester);

    expect(find.text('流量统计'), findsOneWidget);
    expect(find.text('日'), findsOneWidget);
    expect(find.text('周'), findsOneWidget);
    expect(find.text('月'), findsOneWidget);
    expect(find.text('com.example.app'), findsOneWidget);
    expect(find.text('example.com'), findsWidgets);
    expect(find.text('HK-01'), findsOneWidget);
    expect(find.text('未知应用'), findsOneWidget);
    expect(find.text('未知域名'), findsOneWidget);
    expect(find.text('未知主机'), findsOneWidget);
    expect(find.text('未知节点'), findsOneWidget);
    expect(find.text('80 B'), findsWidgets);
    expect(find.textContaining('用量仅保存在本机独立数据库'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('周'));
    await tester.pumpAndSettle();
    expect(find.text('本周'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('月'));
    await tester.pumpAndSettle();
    expect(find.text('本月'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty ledger explains the local boundary and can refresh', (
    tester,
  ) async {
    await pumpView(tester);

    expect(find.text('暂无用量记录'), findsOneWidget);
    expect(find.textContaining('开始记录前的流量无法追溯'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing dimensions degrade to unknown, never invented', (
    tester,
  ) async {
    await database.ingest(1, [
      _sample(app: '', domain: '', host: '', node: '', up: 1, down: 2),
    ]);
    await pumpView(tester);

    expect(find.text('未知应用'), findsOneWidget);
    expect(find.text('未知域名'), findsOneWidget);
    expect(find.text('未知主机'), findsOneWidget);
    expect(find.text('未知节点'), findsOneWidget);
    expect(find.text('3 B'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ranking opens a detail summary for its item', (tester) async {
    await database.ingest(1, [
      _sample(up: 30, down: 30),
      _sample(app: '', domain: '', host: '', node: '', up: 10, down: 10),
    ]);
    await pumpView(tester);

    await tester.tap(find.text('com.example.app'));
    await tester.pumpAndSettle();

    expect(find.text('用量详情'), findsOneWidget);
    expect(find.textContaining('占总流量 75%'), findsOneWidget);
    expect(find.text('example.com'), findsWidgets);
    expect(find.text('HK-01'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the all view lists every app for the selected range', (
    tester,
  ) async {
    await database.ingest(1, [
      for (var index = 0; index < 6; index++)
        _sample(app: 'app-$index', up: index + 1, down: 0),
    ]);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        locale: const Locale('zh', 'CN'),
        child: UsageAllView(
          database: database,
          dimension: UsageDimension.app,
          range: UsageRange(UsagePeriod.day, 0, DateTime(2026, 12, 15)),
          from: 20261215,
          to: 20261215,
          scope: '今天',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('应用'), findsWidgets);
    for (var index = 0; index < 6; index++) {
      expect(find.text('app-$index'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary separates proxy from direct and shows the note', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        locale: const Locale('zh', 'CN'),
        child: Scaffold(
          body: SingleChildScrollView(
            child: UsageSummary(
              sum: const UsageSum(
                proxyUp: 30,
                proxyDown: 30,
                directUp: 5,
                directDown: 5,
              ),
              range: UsageRange(UsagePeriod.day, 0, DateTime(2026, 12, 15)),
              bars: const [UsageSum(proxyDown: 30), UsageSum(directUp: 5)],
              selected: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('86%'), findsOneWidget);
    expect(find.text('代理'), findsOneWidget);
    expect(find.text('直连'), findsOneWidget);
    expect(find.textContaining('不随配置备份'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
