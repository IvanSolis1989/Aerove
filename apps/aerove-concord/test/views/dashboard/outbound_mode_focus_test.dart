import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/widgets/network_controls.dart';
import 'package:aerove_concord/views/dashboard/widgets/outbound_mode.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';
import '../../helpers/host_scaffold.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileProvider.overrideWithValue(Profile.normal(label: 'p')),
      ],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1200, 1000);
  });

  tearDown(() => container.dispose());

  Widget neighbor(String label) {
    return SizedBox(
      height: 80,
      child: Card(onPressed: () {}, child: Text(label)),
    );
  }

  Future<void> pumpDashboard(
    WidgetTester tester, {
    Widget controls = const OutboundModeCard(),
    bool glass = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: FocusTraversalGroup(
              policy: PageTraversalPolicy(),
              child: PageFocusScope(
                child: Column(
                  children: [
                    neighbor('above'),
                    Row(
                      children: [
                        Expanded(child: neighbor('left')),
                        Expanded(
                          child: LiquidGlassScope(
                            enabled: glass,
                            foregroundEnabled: glass,
                            child: controls,
                          ),
                        ),
                        Expanded(child: neighbor('right')),
                      ],
                    ),
                    neighbor('below'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String? focusedLabel() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) {
      return null;
    }
    final texts = find
        .descendant(
          of: find.byWidget(context.widget),
          matching: find.byWidgetPredicate((widget) => widget is Text),
        )
        .evaluate()
        .map((element) {
          final text = element.widget as Text;
          return text.data ?? text.textSpan?.toPlainText();
        })
        .whereType<String>()
        .toList();
    if (texts.isEmpty) {
      return '<unlabelled ${context.widget.runtimeType}>';
    }
    return texts.length == 1 ? texts.single : texts.join('+');
  }

  Future<void> focusNeighbor(WidgetTester tester, String label) async {
    for (var i = 0; i < 12 && focusedLabel() != label; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focusedLabel(), label, reason: 'seed focus on the $label card');
  }

  Future<List<String?>> walk(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    int steps = 6,
  }) async {
    final trail = <String?>[];
    for (var i = 0; i < steps; i++) {
      await tester.sendKeyEvent(key);
      await tester.pump();
      trail.add(focusedLabel());
    }
    return trail;
  }

  testWidgets('arrow right walks every mode and leaves the card', (
    tester,
  ) async {
    await pumpDashboard(tester);
    await focusNeighbor(tester, 'left');

    final trail = await walk(tester, LogicalKeyboardKey.arrowRight, steps: 4);

    expect(
      trail,
      <String>['Rule', 'Global', 'Direct', 'right'],
      reason:
          'arrow right should step through the modes, the selected one '
          'included, without the card itself taking a turn, got $trail',
    );
  });

  testWidgets('arrow down enters a mode button and leaves through it', (
    tester,
  ) async {
    await pumpDashboard(tester);
    await focusNeighbor(tester, 'above');

    final trail = await walk(tester, LogicalKeyboardKey.arrowDown, steps: 2);

    expect(
      trail.first,
      anyOf('Rule', 'Global', 'Direct'),
      reason: 'arrow down should land on a mode button, got $trail',
    );
    expect(trail.last, 'below');
  });

  testWidgets('navigating the card does not change the mode', (tester) async {
    await pumpDashboard(tester);
    await focusNeighbor(tester, 'left');

    final modes = <Mode>[];
    for (final key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
      modes.add(container.read(patchClashConfigProvider).mode);
    }

    expect(
      modes,
      everyElement(Mode.rule),
      reason: 'arrow keys must move focus, never the selection',
    );
  });

  testWidgets('activating a mode button selects it', (tester) async {
    await pumpDashboard(tester);
    await focusNeighbor(tester, 'left');

    for (var i = 0; i < 6 && focusedLabel() != 'Global'; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(focusedLabel(), 'Global');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).mode, Mode.global);
  });

  testWidgets('the keyboard-selected mode keeps its ink on the painted fill', (
    tester,
  ) async {
    await pumpDashboard(tester, glass: true);
    await focusNeighbor(tester, 'left');
    expect(await walk(tester, LogicalKeyboardKey.arrowRight, steps: 2), [
      'Rule',
      'Global',
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(container.read(patchClashConfigProvider).mode, Mode.global);

    final label = find.text('Global');
    final selected = find.ancestor(
      of: label,
      matching: find.byType(PressRegion),
    );
    final fill = find
        .ancestor(of: selected, matching: find.byType(Container))
        .first;
    final element = tester.element(label);
    final scheme = element.colorScheme;
    expect(
      (tester.widget<Container>(fill).decoration! as ShapeDecoration).color,
      scheme.primary,
    );
    expect(tester.widget<Text>(label).style?.color, scheme.onPrimary);
    final glyph = find.descendant(
      of: selected,
      matching: find.byType(GlyphIcon),
    );
    expect(tester.widget<GlyphIcon>(glyph).color, scheme.onPrimary);
    final sampledInk = find.ancestor(
      of: label,
      matching: find.byType(GlassInk),
    );
    expect(sampledInk, findsOneWidget);
    expect(tester.widget<GlassInk>(sampledInk).role, GlassInkRole.action);
    final unselectedInk = find.ancestor(
      of: find.text('Rule'),
      matching: find.byType(GlassInk),
    );
    expect(unselectedInk, findsOneWidget);
    expect(tester.widget<GlassInk>(unselectedInk).role, GlassInkRole.action);
  });

  testWidgets(
    'Android capsules traverse independently and retain direct selection',
    (tester) async {
      await pumpDashboard(
        tester,
        controls: const DashboardNetworkControls(
          members: {
            DashboardWidget.outboundMode,
            DashboardWidget.vpnButton,
            DashboardWidget.intranetIp,
          },
        ),
      );
      await focusNeighbor(tester, 'left');
      expect(await walk(tester, LogicalKeyboardKey.arrowRight, steps: 4), [
        'Rule',
        'VPN',
        'Allow LAN',
        'right',
      ]);
      expect(container.read(patchClashConfigProvider).mode, Mode.rule);

      expect(await walk(tester, LogicalKeyboardKey.arrowLeft, steps: 3), [
        'Allow LAN',
        'VPN',
        'Rule',
      ]);
      for (final (mode, label) in [
        (Mode.global, 'Global'),
        (Mode.direct, 'Direct'),
        (Mode.rule, 'Rule'),
      ]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(container.read(patchClashConfigProvider).mode, mode);
        expect(focusedLabel(), label);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      final menu = find.byType(PopupMenu);
      expect(menu, findsOneWidget);
      Finder item(String label) =>
          find.descendant(of: menu, matching: find.text(label));
      for (final label in ['Rule', 'Global', 'Direct']) {
        expect(item(label), findsOneWidget);
      }
      await focusNeighbor(tester, 'Direct');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(container.read(patchClashConfigProvider).mode, Mode.direct);
      expect(focusedLabel(), 'Direct');
    },
  );
}
