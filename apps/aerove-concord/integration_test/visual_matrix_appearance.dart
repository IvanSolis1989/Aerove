part of 'visual_matrix_test.dart';

const _classicRed = 0xffe82038;
const _classicBlue = 0xff2050ff;

void _registerAppearanceCaptures(
  IntegrationTestWidgetsFlutterBinding binding,
  Map<String, Object?> evidence,
) {
  for (final dark in [false, true]) {
    final suffix = dark ? 'dark' : 'light';
    testWidgets('ultra $suffix aurora suppresses classic colors', (
      tester,
    ) async {
      final theme = defaultThemeProps.copyWith(
        liquidGlass: LiquidGlassMode.ultra,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        primaryColor: _classicRed,
        primaryColors: const [_classicRed, _classicBlue],
        colorStyle: ColorStyle.soft,
        auroraEnabled: true,
        auroraRotationDay: auroraRotationDayOf(DateTime.now()),
      );
      final container = await _mountFixture(tester, theme);
      await binding.convertFlutterSurfaceToImage();
      await _drawFrames(tester);
      expect(find.byType(DashboardView), findsOneWidget);
      expect(container.read(currentProfileIdProvider), isNull);

      final setTheme = container.read(themeSettingProvider.notifier);
      final sections = <String, Object?>{};
      Future<void> compare(String name, Map<String, Finder> targets) async {
        setTheme.update((state) => state.copyWith(primaryColor: _classicRed));
        await _settleAppearance(tester);
        final red = await _appearanceSample(
          binding,
          tester,
          'appearance-$name-$suffix-red',
          targets,
        );
        setTheme.update((state) => state.copyWith(primaryColor: _classicBlue));
        await _settleAppearance(tester);
        final blue = await _appearanceSample(
          binding,
          tester,
          'appearance-$name-$suffix-blue',
          targets,
        );
        final saved = container.read(themeSettingProvider);
        expect(saved.primaryColor, _classicBlue);
        expect(saved.auroraSeed, theme.auroraSeed);
        expect(saved.auroraColors, theme.auroraColors);
        expect(blue.roles, red.roles);
        sections[name] = {
          'frames': [red.name, blue.name],
          'regions': {
            for (final target in targets.keys)
              target: _compareAppearanceRegion(red, blue, target),
          },
          'themeRolesArgb': blue.roles,
        };
      }

      await _openAppearanceTab(tester, container, PageLabel.profiles);
      final profiles = find.byType(ProfilesView).hitTestable();
      final empty = find.descendant(
        of: profiles,
        matching: find.byType(NullStatus),
      );
      final illustration = find.descendant(
        of: empty,
        matching: find.byType(EmptyIllustration),
      );
      expect(
        find.text(currentAppLocalizations.nullProfileDesc),
        findsOneWidget,
      );
      await compare('profiles-empty', {'illustration': illustration});

      await _openAppearanceTab(tester, container, PageLabel.tools);
      final strings = currentAppLocalizations;
      final tools = find.byType(ToolsView).hitTestable();
      final themeItem = find.descendant(
        of: tools,
        matching: find.text(strings.theme),
      );
      await _revealAppearanceTarget(tester, tools, themeItem);
      await tester.tap(themeItem.hitTestable());
      await _settleAppearance(tester);

      final page = find.byType(ThemeView);
      expect(page, findsOneWidget);
      final preview = find.descendant(
        of: page,
        matching: find.byType(ThemeLivePreview),
      );
      final clearMaterial = find.ancestor(
        of: find.text(strings.liquidGlassModeUltra),
        matching: find.byType(DecorationListItem),
      );
      final thumbnail = find.descendant(
        of: clearMaterial,
        matching: find.byType(MiniScreenThumb),
      );
      await compare('theme-preview', {
        'preview': preview,
        'materialThumbnail': thumbnail,
      });

      final activeWallpaper = find.ancestor(
        of: find.text(strings.auroraWallpaper),
        matching: find.byType(DecorationListItem),
      );
      final shuffle = find.ancestor(
        of: find.text(strings.auroraRegenerate),
        matching: find.byType(TextButton),
      );
      await _revealAppearanceTarget(tester, page, shuffle);
      final check = find.descendant(
        of: activeWallpaper,
        matching: find.byType(SelectionCheck),
      );
      expect(check, findsOneWidget);
      await compare('theme-controls', {'selection': check, 'shuffle': shuffle});

      final palette = find.text(strings.themeColor);
      final style = find.text(strings.colorStyle);
      await _revealAppearanceTarget(
        tester,
        page,
        find.text(strings.navigationBarStyle),
      );
      expect(palette, findsNothing);
      expect(style, findsNothing);
      final auroraPrimary = Theme.of(tester.element(page)).colorScheme.primary;

      final classicWallpaper = find.ancestor(
        of: find.text(strings.classicWallpaper),
        matching: find.byType(DecorationListItem),
      );
      await _revealAppearanceTarget(
        tester,
        page,
        classicWallpaper,
        delta: -120,
      );
      await tester.tap(classicWallpaper.hitTestable());
      await _settleAppearance(tester);
      final restored = container.read(themeSettingProvider);
      expect(restored.auroraEnabled, isFalse);
      expect(restored.primaryColor, _classicBlue);
      expect(restored.colorStyle, ColorStyle.soft);
      expect(shuffle, findsNothing);
      final classicBlue = Theme.of(tester.element(page)).colorScheme.primary;
      expect(classicBlue, isNot(auroraPrimary));
      await _revealAppearanceTarget(tester, page, style);
      expect(palette.hitTestable(), findsOneWidget);
      expect(style.hitTestable(), findsOneWidget);
      final picker = {'palette': find.byType(ThemePrimaryColorItem)};
      final bluePicker = await _appearanceSample(
        binding,
        tester,
        'appearance-classic-picker-$suffix-blue',
        picker,
      );

      setTheme.update((state) => state.copyWith(primaryColor: _classicRed));
      await _settleAppearance(tester);
      final classicRed = Theme.of(tester.element(page)).colorScheme.primary;
      expect(classicRed, isNot(classicBlue));
      final redPicker = await _appearanceSample(
        binding,
        tester,
        'appearance-classic-picker-$suffix-red',
        picker,
      );
      final pickerBounds = bluePicker.regions['palette']!;
      expect(redPicker.regions['palette'], pickerBounds);
      final pickerDelta = bluePicker.pixels.delta(
        redPicker.pixels,
        pickerBounds,
      );
      expect(pickerDelta.changed, greaterThan(0));

      expect(container.read(coreStatusProvider), CoreStatus.disconnected);
      evidence['ultra-$suffix'] = {
        'capture': 'Android integration_test FlutterSurface',
        'devicePixelRatio': tester.view.devicePixelRatio,
        'auroraSeed': theme.auroraSeed,
        'auroraColorsArgb': theme.auroraColors,
        'storedClassicColorsArgb': [_classicRed, _classicBlue],
        'hiddenClassicControls': ['palette', 'colorStyle'],
        'classic': {
          'frames': [bluePicker.name, redPicker.name],
          'boundsDp': _bounds(pickerBounds),
          'pixels': pickerDelta.total,
          'changedPixels': pickerDelta.changed,
          'restoredStyle': restored.colorStyle.name,
          'bluePrimaryArgb': classicBlue.toARGB32(),
          'redPrimaryArgb': classicRed.toARGB32(),
        },
        ...sections,
      };
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}

Future<void> _openAppearanceTab(
  WidgetTester tester,
  ProviderContainer container,
  PageLabel label,
) async {
  final items = container.read(currentNavigationItemsStateProvider).value;
  final index = items.indexWhere((item) => item.label == label);
  expect(index, greaterThanOrEqualTo(0));
  final dock = find.byType(NavigationDock);
  final destination = tester.widget<NavigationDock>(dock).destinations[index];
  final tab = _dockTab(dock, destination.label).hitTestable();
  expect(tab, findsOneWidget);
  await tester.tap(tab);
  await _drawFrames(tester);
  expect(container.read(shownPageLabelProvider), label);
  _expectDockSelection(tester, index);
}

Future<void> _settleAppearance(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 40));
  expect(tester.takeException(), isNull);
  expect(find.byType(ErrorWidget), findsNothing);
}

Future<void> _revealAppearanceTarget(
  WidgetTester tester,
  Finder page,
  Finder target, {
  double delta = 120,
}) async {
  final scroll = find
      .descendant(of: page, matching: find.byType(Scrollable))
      .first;
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, delta, scrollable: scroll);
  }
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.45);
  await _settleAppearance(tester);
}

typedef _AppearanceSample = ({
  String name,
  _VisualPixels pixels,
  Map<String, Rect> regions,
  Map<String, int> roles,
});

Future<_AppearanceSample> _appearanceSample(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  String name,
  Map<String, Finder> targets,
) async {
  final regions = <String, Rect>{};
  final roles = <String, int>{};
  final screen =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  final safe = EdgeInsets.fromViewPadding(
    tester.view.padding,
    tester.view.devicePixelRatio,
  ).deflateRect(screen);
  for (final entry in targets.entries) {
    expect(entry.value, findsOneWidget);
    final bounds = tester.getRect(entry.value);
    expect(bounds.isEmpty, isFalse);
    expect(bounds.intersect(safe), bounds);
    regions[entry.key] = bounds;
    final colors = Theme.of(tester.element(entry.value)).colorScheme;
    roles['${entry.key}.primary'] = colors.primary.toARGB32();
    roles['${entry.key}.secondary'] = colors.secondary.toARGB32();
    roles['${entry.key}.tertiary'] = colors.tertiary.toARGB32();
    roles['${entry.key}.primaryContainer'] = colors.primaryContainer.toARGB32();
  }
  final pixels = await _readVisualPixels(binding, name, tester);
  return (name: name, pixels: pixels, regions: regions, roles: roles);
}

Map<String, Object?> _compareAppearanceRegion(
  _AppearanceSample red,
  _AppearanceSample blue,
  String target,
) {
  final bounds = red.regions[target]!;
  expect(
    blue.regions[target],
    bounds,
    reason: '$target moved between readings',
  );
  final delta = red.pixels.delta(blue.pixels, bounds);
  expect(
    delta.changed,
    0,
    reason: '$target changed with the inactive classic color',
  );
  return {
    'boundsDp': _bounds(bounds),
    'pixels': delta.total,
    'changedPixels': delta.changed,
  };
}

Future<_VisualPixels> _readVisualPixels(
  IntegrationTestWidgetsFlutterBinding binding,
  String name,
  WidgetTester tester,
) async {
  final png = await binding.takeScreenshot(name);
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(png));
  try {
    final frame = await codec.getNextFrame();
    try {
      final image = frame.image;
      expect(
        Size(image.width.toDouble(), image.height.toDouble()),
        tester.view.physicalSize,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return _VisualPixels(
        data!,
        image.width,
        image.height,
        tester.view.devicePixelRatio,
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class _VisualPixels {
  const _VisualPixels(this.rgba, this.width, this.height, this.pixelRatio);

  final ByteData rgba;
  final int width;
  final int height;
  final double pixelRatio;

  ({int changed, int total}) delta(_VisualPixels other, Rect bounds) {
    expect(other.width, width);
    expect(other.height, height);
    expect(other.pixelRatio, pixelRatio);
    final left = (bounds.left * pixelRatio).ceil();
    final top = (bounds.top * pixelRatio).ceil();
    final right = (bounds.right * pixelRatio).floor();
    final bottom = (bounds.bottom * pixelRatio).floor();
    expect(left, inInclusiveRange(0, right - 1));
    expect(top, inInclusiveRange(0, bottom - 1));
    expect(right, lessThanOrEqualTo(width));
    expect(bottom, lessThanOrEqualTo(height));
    var changed = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final byte = (y * width + x) * 4;
        if (rgba.getUint32(byte) != other.rgba.getUint32(byte)) changed++;
      }
    }
    return (changed: changed, total: (right - left) * (bottom - top));
  }
}

Future<Map<String, Object?>> _captureScrolledDock(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  Finder page,
  int selectedIndex,
  LiquidGlassMode material,
  String suffix,
) async {
  final dock = find.byType(NavigationDock);
  final bar = find.descendant(
    of: dock,
    matching: find.byType(FloatingNavigationBar),
  );
  final glass = find.descendant(of: bar, matching: find.byType(LiquidGlass));
  final viewport = find
      .descendant(of: page, matching: find.byType(Scrollable))
      .first;
  final scroll = tester.state<ScrollableState>(viewport).position;
  final ultra = material == LiquidGlassMode.ultra;
  expect(glass, findsWidgets);
  expect(
    glass.evaluate().any((pane) {
      final widget = pane.widget as LiquidGlass;
      final style = widget.style.forQuality(LiquidGlassScope.qualityOf(pane));
      return widget.contentBackdrop && style.refraction != 0;
    }),
    ultra,
  );

  final frames = <String, Object?>{};
  Future<({Rect bounds, _VisualPixels pixels})> capture(String stage) async {
    expect(scroll.isScrollingNotifier.value, isFalse);
    _expectDockSelection(tester, selectedIndex);
    final bounds = tester.getRect(bar);
    final overlappingCards = find
        .descendant(of: page, matching: find.byType(ProxyCard))
        .evaluate()
        .where((card) {
          final box = card.findRenderObject()! as RenderBox;
          return (box.localToGlobal(Offset.zero) & box.size).overlaps(bounds);
        })
        .map((card) => (card.widget.key! as ValueKey<String>).value)
        .toList();
    expect(
      overlappingCards,
      isNotEmpty,
      reason: 'The Dock needs visible list content behind it',
    );

    final before = _drawCounts();
    for (final pane in glass.evaluate()) {
      pane.findRenderObject()?.markNeedsPaint();
    }
    await tester.pump();
    final name = 'appearance-dock-$suffix-$stage';
    final pixels = await _readVisualPixels(binding, name, tester);
    final after = _drawCounts();
    final displaced = after.displaced - before.displaced;
    final blurred = after.blur - before.blur;
    expect(displaced, ultra ? greaterThan(0) : 0);
    expect(after.fallback - before.fallback, 0);
    if (!ultra) expect(blurred, greaterThan(0));

    final contentPanes = LiquidGlassDebug.lastCapture?.panes
        .where((pane) {
          final overlap = pane.pane.intersect(bounds);
          return !pane.wallpaper &&
              overlap.width >= bounds.width / 2 &&
              overlap.height >= bounds.height / 2;
        })
        .map((pane) => _bounds(pane.pane))
        .toList();
    expect(
      contentPanes,
      isNotEmpty,
      reason: 'The Dock must capture the page behind it',
    );
    frames[name] = {
      'dockBoundsDp': _bounds(bounds),
      'contentCaptureBoundsDp': contentPanes,
      'scrollOffsetDp': scroll.pixels,
      'overlappingProxyCards': overlappingCards,
      'displacedDraws': displaced,
      'standardBlurDraws': blurred,
    };
    return (bounds: bounds, pixels: pixels);
  }

  final beforeOffset = scroll.pixels;
  final before = await capture('before');
  await tester.timedDrag(
    viewport,
    const Offset(0, -120),
    const Duration(milliseconds: 450),
  );
  await _drawFrames(tester);
  expect(scroll.pixels, greaterThan(beforeOffset));
  final after = await capture('after');
  expect(after.bounds, before.bounds);
  final delta = before.pixels.delta(after.pixels, before.bounds.deflate(4));
  expect(
    delta.changed,
    greaterThan(0),
    reason: 'Visible content under the Dock did not move',
  );
  return {
    'capture': 'Android integration_test FlutterSurface',
    'devicePixelRatio': tester.view.devicePixelRatio,
    'frames': frames,
    'dockPixels': delta.total,
    'changedDockPixels': delta.changed,
  };
}
