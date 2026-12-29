import 'package:aerove_concord/common/app_localizations.dart';
import 'package:aerove_concord/common/datetime.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/host_scaffold.dart';

const _expirySeconds = 4102444800;
String get _expiryDate =>
    DateTime.fromMillisecondsSinceEpoch(_expirySeconds * 1000).show;

void main() {
  testWidgets('hides expiry when both values do not fit', (tester) async {
    const trafficLabel = '1KB / 1GB';

    await tester.pumpWidget(
      HostApp(
        builder: (context, child) {
          return wrapAppScopes(context, child!);
        },
        home: const HostScaffold(
          body: SizedBox(
            width: 120,
            child: SubscriptionInfoView(
              subscriptionInfo: SubscriptionInfo(
                upload: 1024,
                total: 1073741824,
                expire: _expirySeconds,
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(trafficLabel), findsOneWidget);
    expect(find.text(_expiryDate), findsNothing);
  });

  testWidgets('keeps expiry at its intrinsic width when both values fit', (
    tester,
  ) async {
    await tester.pumpWidget(
      HostApp(
        builder: (context, child) => wrapAppScopes(context, child!),
        home: const HostScaffold(
          body: SizedBox(
            width: 300,
            child: SubscriptionInfoView(
              subscriptionInfo: SubscriptionInfo(
                upload: 1024,
                total: 1073741824,
                expire: _expirySeconds,
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final traffic = find.text('1KB / 1GB');
    final expiry = find.text(_expiryDate);
    expect(traffic, findsOneWidget);
    expect(expiry, findsOneWidget);
    final box = tester.renderObject<RenderBox>(expiry);
    expect(
      tester.getSize(expiry).width,
      closeTo(box.getMaxIntrinsicWidth(double.infinity), 0.1),
    );
    expect(
      tester.getRect(expiry).left,
      greaterThan(tester.getRect(traffic).left),
    );
  });

  testWidgets('shows full subscription details in information rows', (
    tester,
  ) async {
    await tester.pumpWidget(
      HostApp(
        builder: (context, child) {
          return wrapAppScopes(context, child!);
        },
        home: const HostScaffold(
          body: SubscriptionInfoDetailView(
            subscriptionInfo: SubscriptionInfo(
              upload: 1024,
              download: 2048,
              total: 1073741824,
              expire: _expirySeconds,
            ),
          ),
        ),
      ),
    );

    final appLocalizations = currentAppLocalizations;
    expect(find.text(appLocalizations.trafficUsage), findsOneWidget);
    expect(find.text(appLocalizations.usedTraffic), findsOneWidget);
    expect(find.text(appLocalizations.totalTraffic), findsOneWidget);
    expect(find.text(appLocalizations.expireTime), findsOneWidget);
    expect(find.text('3KB'), findsOneWidget);
    expect(find.text('1GB'), findsOneWidget);
    expect(find.byType(DecorationListItem), findsNWidgets(3));
  });
}
