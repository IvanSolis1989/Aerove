part of 'visual_matrix_test.dart';

void _registerInteractionCaptures(
  IntegrationTestWidgetsFlutterBinding binding,
  Map<String, Object?> frames,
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
        tester
            .widget<NavigationDock>(find.byType(NavigationDock))
            .onSelected(index);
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
            ? find.descendant(of: page, matching: find.byType(ListRow)).first
            : find.descendant(
                of: page,
                matching: find.byKey(const ValueKey('演示策略组.演示节点 A')),
              );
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
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}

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
  final pressSurface = find.descendant(
    of: edit,
    matching: find.byType(PressSurface),
  );
  final states = tester.widget<PressSurface>(pressSurface).statesController!;
  final box = tester.renderObject<RenderBox>(edit);
  final restBounds = tester.getRect(edit);
  expect(states.value, isNot(contains(WidgetState.pressed)));
  final dockLabel = _expectDockSelection(tester, 0);
  final idleName = name.replaceFirst('press-', 'idle-');
  final idleWindow = await _captureFrame(binding, tester, idleName, material);
  final gesture = await tester.startGesture(restBounds.center);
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
  final target = find
      .descendant(
        of: dock,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.selected == true &&
              widget.properties.label == label,
        ),
      )
      .hitTestable();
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
