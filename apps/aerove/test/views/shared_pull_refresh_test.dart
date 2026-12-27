import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/inherited.dart';
import 'package:fl_clash/ui/navigator.dart' show BaseNavigator;
import 'package:fl_clash/ui/scaffold.dart' show AppBarActionButton;
import 'package:fl_clash/views/config/custom_resources.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/views/proxies/tab.dart' show ProxyGroupView;
import 'package:fl_clash/views/pull_refresh.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _PendingProfilesAction extends ProfilesAction {
  final pending = Completer<void>();
  final updated = <int>[];
  final cancelled = <int>[];

  @override
  Future<void> updateProfile(
    Profile profile, {
    bool showLoading = false,
    bool Function()? isCurrent,
  }) {
    updated.add(profile.id);
    return pending.future;
  }

  @override
  Future<void> cancelProfileUpdates(Iterable<int> ids) async {
    cancelled.addAll(ids);
    pending.completeError(const UpdateCancelledException());
  }
}

class _PendingProxiesAction extends ProxiesAction {
  final pending = Completer<void>();
  final tested = <String>[];
  final cancellations = <String, ValueListenable<bool>>{};

  @override
  Future<void> delayTestPageGroup(String groupName, {bool matchSearch = true}) {
    tested.add(groupName);
    return pending.future;
  }

  @override
  Future<void> delayTestVisibleGroup(
    String groupName,
    ValueListenable<bool> cancellation,
  ) {
    cancellations[groupName] = cancellation;
    return delayTestPageGroup(groupName);
  }
}

const _alpha = Group(
  name: 'alpha',
  type: GroupType.Selector,
  all: [Proxy(name: 'alpha node', type: 'ss')],
);
const _beta = Group(
  name: 'beta',
  type: GroupType.Selector,
  all: [Proxy(name: 'beta node', type: 'ss')],
);

ProviderContainer _proxyContainer(
  _PendingProxiesAction action,
  List<Group> groups,
) {
  final profile = Profile.normal().copyWith(
    currentGroupName: groups.first.name,
  );
  return ProviderContainer(
    overrides: [
      currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
      profilesProvider.overrideWith(() => TestProfiles([profile])),
      proxiesStyleSettingProvider.overrideWithBuild(
        (_, _) => const ProxiesStyleProps(type: ProxiesType.tab),
      ),
      currentGroupsStateProvider.overrideWithValue(GroupsState(value: groups)),
      proxiesTabStateProvider.overrideWith(
        (_) => ProxiesTabState(
          groups: groups,
          currentGroupName: groups.first.name,
          proxyCardType: ProxyCardType.standard,
        ),
      ),
      proxiesActionProvider.overrideWith(() => action),
    ],
  );
}

Future<void> _pumpView(
  WidgetTester tester,
  ProviderContainer container,
  Widget view, {
  bool mobile = true,
}) async {
  final size = Size(mobile ? 390 : 1200, 820);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).value = size;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(child: view),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pull(WidgetTester tester, Finder grid) async {
  await tester.drag(grid, const Offset(0, 320));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

Future<void> _activate(WidgetTester tester, String label) async {
  final target = find.byWidgetPredicate((widget) {
    return widget is Semantics &&
        (widget.properties.customSemanticsActions?.keys.any(
              (action) => action.label == label,
            ) ??
            false);
  });
  final node = tester.getSemantics(target);
  final id = node.getSemanticsData().customSemanticsActionIds!.single;
  tester.semantics.performAction(
    find.semantics.byPredicate((other) => other.id == node.id),
    SemanticsAction.customAction,
    args: id,
  );
  await tester.pump();
}

void main() {
  testWidgets('a short subscription grid refreshes once and can be cancelled', (
    tester,
  ) async {
    final remote = Profile.normal(label: 'remote', url: 'https://example.com');
    final local = Profile.normal(label: 'local');
    final action = _PendingProfilesAction();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([remote, local])),
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        profilesActionProvider.overrideWith(() => action),
      ],
    );
    await _pumpView(tester, container, const ProfilesView());

    final strings = currentAppLocalizations;
    final grid = find.descendant(
      of: find.byType(PagePullRefresh),
      matching: find.byType(GridView),
    );
    expect(find.byTooltip(strings.update), findsNothing);
    await _pull(tester, grid);
    expect(action.updated, [remote.id]);
    expect(find.bySemanticsLabel(strings.updatingProfiles), findsOneWidget);

    await _activate(tester, strings.update);
    await _pull(tester, grid);
    expect(action.updated, [remote.id]);
    await tester.tap(find.byTooltip(strings.cancel));
    await tester.pumpAndSettle();
    expect(action.cancelled, [remote.id, local.id]);
    expect(find.bySemanticsLabel(strings.updatingProfiles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile resources opens from an empty subscriptions page', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
      ],
    );
    await _pumpView(tester, container, const ProfilesView());
    final strings = currentAppLocalizations;
    expect(find.byType(PagePullRefresh), findsNothing);
    await tester.tap(find.byTooltip(strings.profileResources));
    await tester.pumpAndSettle();
    expect(find.byType(CustomResourcesView), findsOneWidget);
    expect(find.text(strings.addedRules), findsOneWidget);
    expect(find.text(strings.script), findsOneWidget);
    expect(find.text(strings.ruleProviders), findsOneWidget);
    expect(find.text(strings.iconSets), findsOneWidget);
  });

  testWidgets('leaving subscriptions during rebound drops the pending pull', (
    tester,
  ) async {
    final profile = Profile.normal(label: 'remote', url: 'https://example.com');
    final action = _PendingProfilesAction();
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        profilesActionProvider.overrideWith(() => action),
      ],
    );
    await _pumpView(
      tester,
      container,
      ValueListenableBuilder(
        valueListenable: active,
        builder: (_, active, child) =>
            PageActivityScope(isActive: active, child: child!),
        child: const ProfilesView(),
      ),
    );
    await tester.drag(find.byType(GridView), const Offset(0, 320));
    active.value = false;
    await tester.pumpAndSettle();
    expect(action.updated, isEmpty);
    active.value = true;
    await tester.pumpAndSettle();
    await _pull(tester, find.byType(GridView));
    expect(action.updated, [profile.id]);
    action.pending.complete();
    await tester.pumpAndSettle();
  });

  for (final background in [true, false]) {
    testWidgets(
      '${background ? 'backgrounding' : 'opening resources'} invalidates a pending pull but preserves a started update',
      (tester) async {
        final profile = Profile.normal(
          label: 'remote',
          url: 'https://example.com',
        );
        final action = _PendingProfilesAction();
        final container = ProviderContainer(
          overrides: [
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            currentProfileIdProvider.overrideWithBuild((_, _) => null),
            profilesActionProvider.overrideWith(() => action),
          ],
        );
        await _pumpView(tester, container, const ProfilesView());
        final strings = currentAppLocalizations;
        final appVisible = container.read(appVisibleProvider.notifier);

        Future<void> leave({bool started = false}) async {
          if (background) {
            appVisible.value = false;
            appVisible.value = true;
          } else {
            if (started) {
              unawaited(
                BaseNavigator.push<void>(
                  tester.element(find.byType(ProfilesView)),
                  const CustomResourcesView(includeBasics: true),
                ),
              );
            } else {
              await tester.tap(find.byTooltip(strings.profileResources));
            }
            await tester.pumpAndSettle();
            expect(find.byType(CustomResourcesView), findsOneWidget);
          }
        }

        await tester.drag(find.byType(GridView), const Offset(0, 320));
        await leave();
        await tester.pumpAndSettle();
        expect(action.updated, isEmpty);
        if (!background) {
          globalState.navigatorKey.currentState!.pop();
          await tester.pumpAndSettle();
        }

        await _pull(tester, find.byType(GridView));
        expect(action.updated, [profile.id]);
        await leave(started: true);
        expect(action.cancelled, isEmpty);
        expect(action.pending.isCompleted, isFalse);
        action.pending.complete();
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'changing tabs invalidates a pending pull and cancels a started test',
    (tester) async {
      final action = _PendingProxiesAction();
      final container = _proxyContainer(action, const [_alpha, _beta]);
      await _pumpView(tester, container, const ProxiesView());

      Finder gridFor(String groupName) => find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is ProxyGroupView && widget.group.name == groupName,
        ),
        matching: find.byType(GridView),
      );

      await tester.drag(gridFor(_alpha.name), const Offset(0, 320));
      await tester.tap(find.text(_beta.name));
      await tester.pumpAndSettle();
      expect(action.tested, isEmpty);

      await tester.tap(find.text(_alpha.name));
      await tester.pumpAndSettle();
      await _pull(tester, gridFor(_alpha.name));
      expect(action.tested, [_alpha.name]);
      final alphaCancellation = action.cancellations[_alpha.name]!;
      expect(alphaCancellation.value, isFalse);
      await tester.tap(find.text(_beta.name));
      await tester.pumpAndSettle();
      expect(alphaCancellation.value, isTrue);

      await _pull(tester, gridFor(_beta.name));
      expect(action.tested, [_alpha.name, _beta.name]);
      expect(action.cancellations[_beta.name]?.value, isFalse);
      action.pending.complete();
      await tester.pumpAndSettle();
    },
  );

  for (final mobile in [true, false]) {
    testWidgets(
      'the ${mobile ? 'mobile grid' : 'desktop bar'} tests its group',
      (tester) async {
        final action = _PendingProxiesAction();
        final container = _proxyContainer(action, const [_alpha]);
        await _pumpView(tester, container, const ProxiesView(), mobile: mobile);
        final strings = currentAppLocalizations;
        final barDelay = find.byWidgetPredicate(
          (widget) =>
              widget is AppBarActionButton &&
              widget.data.tooltip == strings.delayTest,
        );

        if (mobile) {
          expect(barDelay, findsNothing);
          await _activate(tester, strings.delayTest);
          await _pull(tester, find.byType(GridView));
          expect(find.bySemanticsLabel(strings.testingDelay), findsOneWidget);
        } else {
          expect(find.byType(PagePullRefresh), findsNothing);
          await tester.tap(barDelay);
        }
        expect(action.tested, [_alpha.name]);
        action.pending.complete();
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(strings.testingDelay), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
