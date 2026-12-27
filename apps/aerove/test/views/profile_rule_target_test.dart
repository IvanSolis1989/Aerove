import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/extend/standard.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _editedId = 42;
const _activeId = 41;
const _catalog = ClashConfig(
  proxyGroups: [
    ProxyGroup(id: 1, name: 'Travel Group', type: GroupType.Selector),
  ],
  proxies: [Proxy(name: 'Travel Node', type: 'ss')],
);

class _RecordingRules extends ProfileRules {
  _RecordingRules(this.initial);

  final List<Rule> initial;
  final saved = <(int, Rule)>[];

  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(initial);

  @override
  void put(Rule rule) => saved.add((profileId, rule));
}

Future<void> _mount(
  WidgetTester tester,
  _RecordingRules rules,
  FutureOr<ClashConfig> Function() loadCatalog,
) async {
  const size = Size(1200, 1000);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    TestApp(
      overrides: [
        viewSizeProvider.overrideWithBuild((_, _) => size),
        currentProfileIdProvider.overrideWithBuild((_, _) => _activeId),
        profilesProvider.overrideWith(
          () => TestProfiles([
            Profile.normal().copyWith(id: _activeId),
            Profile.normal().copyWith(id: _editedId),
          ]),
        ),
        profileRulesProvider.overrideWith2((_) => rules),
        clashConfigProvider(_editedId).overrideWith((_) => loadCatalog()),
        clashConfigProvider(_activeId).overrideWithValue(
          const AsyncData(
            ClashConfig(
              proxies: [Proxy(name: 'Active Node', type: 'ss')],
            ),
          ),
        ),
      ],
      child: const ProfileIdProvider(
        profileId: _editedId,
        child: Scaffold(body: CustomScrollView(slivers: [StandardContent()])),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.text(AppLocalizations.current.splitStrategy));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(
    find.widgetWithText(TextButton, AppLocalizations.current.save),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectTarget(WidgetTester tester, String name) async {
  final picker = find.byType(SelectionSheet<String>);
  final option = find.descendant(of: picker, matching: find.text(name));
  final list = find.descendant(
    of: picker,
    matching: find.byType(CustomScrollView),
  );
  await tester.scrollUntilVisible(
    option.hitTestable(),
    120,
    scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
  );
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

Finder _banner(String text) =>
    find.descendant(of: find.byType(ErrorBanner), matching: find.text(text));

Finder _formText(String text) =>
    find.descendant(of: find.byType(RuleForm), matching: find.text(text));

void main() {
  testWidgets('the picker keeps the draft and uses the edited profile', (
    tester,
  ) async {
    final rules = _RecordingRules(const []);
    await _mount(tester, rules, () => _catalog);
    await tester.tap(find.byTooltip(AppLocalizations.current.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'example.com');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();

    await _openPicker(tester);
    final picker = tester.widget<SelectionSheet<String>>(
      find.byType(SelectionSheet<String>),
    );
    expect(
      picker.sections.expand((section) => section.items),
      containsAll(['Travel Group', 'Travel Node']),
    );
    expect(
      picker.sections.expand((section) => section.items),
      isNot(contains('Active Node')),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionSheet<String>), findsNothing);
    expect(find.byType(RuleForm), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('DIRECT'), findsOneWidget);
    expect(rules.saved, isEmpty);

    await _openPicker(tester);
    await _selectTarget(tester, 'Travel Node');
    expect(find.byType(SelectionSheet<String>), findsNothing);
    expect(find.byType(RuleForm), findsOneWidget);
    await _save(tester);
    final (id, rule) = rules.saved.single;
    expect(id, _editedId);
    expect(rule.rawValue, 'DOMAIN,example.com,Travel Node');
  });

  testWidgets('a missing target stays visible until it is replaced', (
    tester,
  ) async {
    const original = Rule(
      id: 13,
      content: 'example.org',
      ruleTarget: 'Old Node',
    );
    final rules = _RecordingRules([original]);
    await _mount(tester, rules, () => _catalog);
    await tester.tap(find.text('example.org'));
    await tester.pumpAndSettle();
    expect(
      _banner(AppLocalizations.current.invalidPolicy('Old Node')),
      findsOneWidget,
    );
    await _save(tester);
    expect(rules.saved, isEmpty);
    expect(_formText('Old Node'), findsOneWidget);

    await _openPicker(tester);
    final picker = find.byType(SelectionSheet<String>);
    expect(
      find.descendant(of: picker, matching: find.text('Old Node')),
      findsNothing,
    );
    await _selectTarget(tester, 'Travel Group');
    await _save(tester);
    expect(rules.saved.single, (
      _editedId,
      original.copyWith(ruleTarget: 'Travel Group'),
    ));
  });

  testWidgets('a pending or failed read keeps the existing target intact', (
    tester,
  ) async {
    const original = Rule(
      id: 14,
      content: 'example.org',
      ruleTarget: 'Travel Node',
    );
    final rules = _RecordingRules([original]);
    final pending = Completer<ClashConfig>();
    var recovered = false;
    await _mount(tester, rules, () => recovered ? _catalog : pending.future);
    await tester.tap(find.text('example.org'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.current;
    await _save(tester);
    expect(_banner(l10n.loading), findsOneWidget);
    expect(_formText('Travel Node'), findsOneWidget);
    expect(rules.saved, isEmpty);

    pending.completeError(StateError('cannot read profile'));
    await tester.pumpAndSettle();
    expect(_banner(l10n.proxyGroupsUnavailable), findsOneWidget);
    expect(_banner(l10n.invalidPolicy('Travel Node')), findsNothing);
    await _openPicker(tester);
    recovered = true;
    await tester.tap(find.text(l10n.retry));
    await tester.pumpAndSettle();
    await _selectTarget(tester, 'Travel Node');
    await _save(tester);
    expect(rules.saved.single, (_editedId, original));
  });
}
