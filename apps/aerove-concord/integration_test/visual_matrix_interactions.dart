part of 'visual_matrix_test.dart';

void _registerInteractionCaptures(
  IntegrationTestWidgetsFlutterBinding binding,
  Map<String, Object?> frames,
  Map<String, Object?> appearanceFrames,
) {
  for (final material in LiquidGlassMode.values) {
    final theme = defaultThemeProps.copyWith(
      liquidGlass: material,
      themeMode: ThemeMode.dark,
      auroraEnabled: true,
      auroraRotationDay: auroraRotationDayOf(DateTime.now()),
    );
    final suffix = '${material.name}-aurora-dark';
    testWidgets('${material.name} dashboard edit held', (tester) async {
      final container = await _mountFixture(tester, theme);
      await binding.convertFlutterSurfaceToImage();
      await _drawFrames(tester);
      _expectOfflineOutbound(tester);
      final size = tester.view.physicalSize;
      final name = 'press-dashboard-edit-$suffix';
      frames[name] = {
        'physicalSize': [size.width, size.height],
        'devicePixelRatio': tester.view.devicePixelRatio,
        'offlineOutbound': _offlineOutboundRecord,
        ...await _captureEditPress(binding, tester, container, material, name),
      };
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('${material.name} scrolling headers', (tester) async {
      final before = _drawCounts();
      final container = await _mountFixture(
        tester,
        theme,
        demoProfiles: true,
        scrollableProxies: true,
      );
      await binding.convertFlutterSurfaceToImage();
      await _drawFrames(tester);
      final size = tester.view.physicalSize;
      final destinations = container
          .read(currentNavigationItemsStateProvider)
          .value;
      for (final (label, view) in const [
        (PageLabel.tools, ToolsView),
        (PageLabel.proxies, ProxiesView),
      ]) {
        final index = destinations.indexWhere((item) => item.label == label);
        expect(index, greaterThanOrEqualTo(0));
        final dock = find.byType(NavigationDock);
        final destination = tester
            .widget<NavigationDock>(dock)
            .destinations[index];
        final tab = _dockTab(dock, destination.label).hitTestable();
        expect(tab, findsOneWidget);
        await tester.tap(tab);
        await _drawFrames(tester);
        expect(container.read(shownPageLabelProvider), label);
        expect(
          tester
              .widget<NavigationDock>(find.byType(NavigationDock))
              .selectedIndex,
          index,
        );
        final page = find.byType(view).hitTestable();
        expect(page, findsOneWidget);
        final row = label == PageLabel.tools
            ? find.ancestor(
                of: find.descendant(
                  of: page,
                  matching: find.text(currentAppLocalizations.resources),
                ),
                matching: find.byType(ListRow),
              )
            : _proxyReferenceRow(page);
        final name = 'scroll-${label.name}-$suffix';
        final scroll = await _alignRowWithToolbar(tester, page, row, material);
        final dockLabel = _expectDockSelection(tester, index);
        final captureWindow = await _captureFrame(
          binding,
          tester,
          name,
          material,
        );
        frames[name] = {
          'page': label.name,
          'dockSelection': label.name,
          'renderedDockLabel': dockLabel,
          'physicalSize': [size.width, size.height],
          'devicePixelRatio': tester.view.devicePixelRatio,
          ...scroll,
          ..._checkOptics(tester.element(page), material, before, aurora: true),
          'captureWindow': captureWindow,
        };
        if (label == PageLabel.proxies && material != LiquidGlassMode.none) {
          appearanceFrames['dock-$suffix'] = await _captureScrolledDock(
            binding,
            tester,
            page,
            index,
            material,
            suffix,
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    if (material == LiquidGlassMode.none) continue;
    testWidgets('${material.name} light aurora scrolling Dock', (tester) async {
      final container = await _mountFixture(
        tester,
        theme.copyWith(themeMode: ThemeMode.light),
        demoProfiles: true,
        scrollableProxies: true,
      );
      await binding.convertFlutterSurfaceToImage();
      await _drawFrames(tester);
      await _openAppearanceTab(tester, container, PageLabel.proxies);
      final page = find.byType(ProxiesView).hitTestable();
      expect(page, findsOneWidget);
      expect(Theme.of(tester.element(page)).brightness, Brightness.light);
      await _alignRowWithToolbar(
        tester,
        page,
        _proxyReferenceRow(page),
        material,
      );

      final index = tester
          .widget<NavigationDock>(find.byType(NavigationDock))
          .selectedIndex;
      final suffix = '${material.name}-aurora-light';
      appearanceFrames['dock-$suffix'] = await _captureScrolledDock(
        binding,
        tester,
        page,
        index,
        material,
        suffix,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}

Finder _proxyReferenceRow(Finder page) => find.descendant(
  of: page,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is ProxyCard && widget.key == const ValueKey('演示策略组.演示节点 A'),
  ),
);

Future<Map<String, Object?>> _captureEditPress(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  ProviderContainer container,
  LiquidGlassMode material,
  String name,
) async {
  final viewport = find
      .descendant(
        of: find.byType(DashboardView),
        matching: find.byType(Scrollable),
      )
      .first;
  final position = tester.state<ScrollableState>(viewport).position;
  const previewOffset = 44.0;
  expect(position.maxScrollExtent, greaterThan(previewOffset));
  position.jumpTo(previewOffset);
  await _drawFrames(tester);

  final edit = find
      .byWidgetPredicate(
        (widget) =>
            widget is IconButton &&
            widget.tooltip == currentAppLocalizations.edit,
      )
      .hitTestable();
  expect(edit, findsOneWidget);
  final pressSurface = find
      .descendant(of: edit, matching: find.byType(PressSurface))
      .hitTestable();
  expect(pressSurface, findsOneWidget);
  final states = tester.widget<PressSurface>(pressSurface).statesController!;
  final box = tester.renderObject<RenderBox>(pressSurface);
  final restBounds = tester.getRect(pressSurface);
  final hit = tester.hitTestOnBinding(restBounds.center);
  expect(hit.path.map((entry) => entry.target), contains(box));
  final tooltip = find.descendant(
    of: pressSurface,
    matching: find.byType(RawTooltip),
  );
  expect(tooltip, findsOneWidget);
  expect(
    tester.widget<RawTooltip>(tooltip).triggerMode,
    TooltipTriggerMode.longPress,
  );
  final editLabel = currentAppLocalizations.edit;
  expect(states.value, isNot(contains(WidgetState.pressed)));
  await _assertTouchPressedAndCancelled(
    tester,
    states,
    box,
    restBounds.center,
    editLabel,
  );
  expect(container.read(shownPageLabelProvider), PageLabel.dashboard);
  expect(edit, findsOneWidget);
  final dockLabel = _expectDockSelection(tester, 0);
  final idleName = name.replaceFirst('press-', 'idle-');
  final idleWindow = await _captureFrame(binding, tester, idleName, material);
  // A sustained mouse press has no touch tooltip deadline on slow renderers.
  final gesture = await tester.startGesture(
    restBounds.center,
    kind: ui.PointerDeviceKind.mouse,
  );
  late final Map<String, int> captureWindow;
  late final double lift;
  late final int buttonPanes;
  try {
    await tester.pump(const Duration(milliseconds: 140));
    await tester.pump(const Duration(milliseconds: 16));
    expect(states.value, contains(WidgetState.pressed));
    lift = ElasticPress.liftOf(box);
    expect(lift, greaterThan(0));
    final panes = find.descendant(of: edit, matching: find.byType(LiquidGlass));
    buttonPanes = panes.evaluate().length;
    expect(buttonPanes, material == LiquidGlassMode.none ? 0 : greaterThan(0));
    for (final pane in panes.evaluate()) {
      final style = (pane.widget as LiquidGlass).style.forQuality(
        LiquidGlassScope.qualityOf(pane),
      );
      expect(
        style.refraction,
        material == LiquidGlassMode.ultra ? isNot(0) : 0,
      );
    }
    captureWindow = await _captureFrame(binding, tester, name, material);
    expect(states.value, contains(WidgetState.pressed));
    expect(find.text(editLabel), findsNothing);
  } finally {
    await gesture.cancel();
  }
  await _drawFrames(tester);
  expect(states.value, isNot(contains(WidgetState.pressed)));
  expect(container.read(shownPageLabelProvider), PageLabel.dashboard);
  expect(container.read(coreStatusProvider), CoreStatus.disconnected);
  expect(edit, findsOneWidget);
  return {
    'page': PageLabel.dashboard.name,
    'action': 'edit',
    'captureInput': 'mouse held',
    'touchPressedAndCancelled': true,
    'renderedDockLabel': dockLabel,
    'pointerCancelled': true,
    'buttonPanes': buttonPanes,
    'pressedLift': lift,
    'buttonBoundsDp': _bounds(restBounds),
    'scrollOffsetDp': position.pixels,
    'idleReference': idleName,
    'idleCaptureWindow': idleWindow,
    'captureWindow': captureWindow,
  };
}

Future<void> _assertTouchPressedAndCancelled(
  WidgetTester tester,
  WidgetStatesController states,
  RenderBox box,
  Offset center,
  String editLabel,
) async {
  final pressed = Completer<void>();
  void onState() {
    if (states.value.contains(WidgetState.pressed) && !pressed.isCompleted) {
      pressed.complete();
    }
  }

  states.addListener(onState);
  final touch = await tester.startGesture(center);
  try {
    // The state can reveal after a scroll-aware delay. Observe it without forcing
    // raster frames that could let a long-press tooltip win the touch arena.
    await pressed.future.timeout(kLongPressTimeout);
    expect(states.value, contains(WidgetState.pressed));
    expect(find.text(editLabel), findsNothing);
  } finally {
    await touch.cancel();
    states.removeListener(onState);
  }
  expect(states.value, isNot(contains(WidgetState.pressed)));
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 40));
    if (ElasticPress.liftOf(box) == 0 && !tester.binding.hasScheduledFrame) {
      break;
    }
  }
  expect(ElasticPress.liftOf(box), 0);
  expect(find.text(editLabel), findsNothing);
}

Future<Map<String, Object?>> _alignRowWithToolbar(
  WidgetTester tester,
  Finder page,
  Finder row,
  LiquidGlassMode material,
) async {
  expect(row, findsOneWidget);
  final toolbar = find.descendant(
    of: page,
    matching: find.byType(NavigationToolbar),
  );
  final viewport = find
      .descendant(of: page, matching: find.byType(Scrollable))
      .first;
  final position = tester.state<ScrollableState>(viewport).position;
  final initialOffset = position.pixels;
  final toolbarBottom = tester.getRect(toolbar).bottom;
  final distance = tester.getRect(row).center.dy - toolbarBottom;
  expect(distance, greaterThan(16));
  expect(position.maxScrollExtent - initialOffset, greaterThan(distance));

  // Scroll with a touch gesture, then pin the real scroll position at the measured row center.
  await tester.timedDrag(
    viewport,
    Offset(0, -distance),
    const Duration(milliseconds: 350),
  );
  final gestureDistance = position.pixels - initialOffset;
  expect(gestureDistance, greaterThan(0));
  position.jumpTo(initialOffset + distance);
  await _drawFrames(tester);
  final toolbarBounds = tester.getRect(toolbar);
  final rowBounds = tester.getRect(row);
  expect(rowBounds.center.dy, closeTo(toolbarBounds.bottom, 1));

  final header = find.descendant(of: page, matching: find.byType(HeaderBlur));
  final paintsBlur = material != LiquidGlassMode.none;
  expect(header, paintsBlur ? findsOneWidget : findsNothing);
  Rect? blurBounds;
  if (paintsBlur) {
    final filter = find.descendant(
      of: header,
      matching: find.byType(BackdropFilter),
    );
    expect(filter, findsOneWidget);
    final layer = tester.renderObject<RenderBackdropFilter>(filter).debugLayer!;
    expect(layer, isA<BackdropFilterLayer>());
    expect(layer.engineLayer, isNotNull);
    blurBounds = tester.getRect(header);
    expect(blurBounds.bottom, greaterThan(toolbarBounds.bottom));
  }
  return {
    'scrollOffsetDp': position.pixels,
    'touchScrollDp': gestureDistance,
    'rowBoundsDp': _bounds(rowBounds),
    'toolbarBoundsDp': _bounds(toolbarBounds),
    'blurBoundsDp': blurBounds == null ? null : _bounds(blurBounds),
    'submittedHeaderBlur': paintsBlur,
  };
}

List<double> _bounds(Rect rect) => [
  rect.left,
  rect.top,
  rect.right,
  rect.bottom,
];

String _expectDockSelection(WidgetTester tester, int index) {
  final dock = find.byType(NavigationDock);
  final navigation = tester.widget<NavigationDock>(dock);
  expect(navigation.selectedIndex, index);
  final label = navigation.destinations[index].label;
  final target = _dockTab(dock, label, selected: true).hitTestable();
  expect(target, findsOneWidget);
  expect(
    find.descendant(
      of: target,
      matching: find.byWidgetPredicate(
        (widget) => widget is GlyphIcon && widget.fill == 1,
      ),
    ),
    findsOneWidget,
  );
  return label;
}

Finder _dockTab(Finder dock, String label, {bool? selected}) => find.descendant(
  of: dock,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.button == true &&
        widget.properties.label == label &&
        (selected == null || widget.properties.selected == selected),
  ),
);
