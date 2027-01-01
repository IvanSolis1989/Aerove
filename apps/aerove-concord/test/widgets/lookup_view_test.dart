import 'package:aerove_concord/core/api/dto.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/views/lookup.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('looks up the rule, proxy chain and both DNS families', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.matchRule('example.test', port: 8443)).thenAnswer(
      (_) async => const RuleLookupMatch(
        rule: 'DOMAIN,example.test',
        chains: ['Test proxy', 'Proxy group'],
      ),
    );
    when(() => mocks.api.queryDns('example.test', type: 'A')).thenAnswer(
      (_) async => const DnsLookup(rcode: 'NOERROR', addresses: ['192.0.2.10']),
    );
    when(() => mocks.api.queryDns('example.test', type: 'AAAA')).thenAnswer(
      (_) async =>
          const DnsLookup(rcode: 'NOERROR', addresses: ['2001:db8::10']),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coreHandlerProvider.overrideWithValue(mocks.controller),
          isStartProvider.overrideWithValue(true),
        ],
        child: const TestApp(child: LookupView()),
      ),
    );
    await tester.enterText(
      find.byType(EditableText),
      'https://example.test:8443/path',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('DOMAIN,example.test'), findsOneWidget);
    expect(find.text('Proxy group → Test proxy'), findsOneWidget);
    expect(find.text('192.0.2.10'), findsOneWidget);
    expect(find.text('2001:db8::10'), findsOneWidget);
  });
}
