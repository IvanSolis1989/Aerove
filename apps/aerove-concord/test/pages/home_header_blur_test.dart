import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/pages/home.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

const _size = Size(354, 519);
const _ink = Color(0xFF181822);
const _frame = ValueKey('home-header-frame');

Future<({double header, double body})> _rowContrast(WidgetTester tester) async {
  final layer = tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
  return (await tester.runAsync(() async {
    final image = await layer.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData())!;
      double contrast(int top, int bottom) {
        int red(int y) => data.getUint8((y * image.width + 150) * 4);
        var total = 0;
        for (var y = top; y < bottom; y++) {
          total += (red(y + 1) - red(y)).abs();
        }
        return total / (bottom - top);
      }

      return (header: contrast(60, 130), body: contrast(246, 316));
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('a scrolled glass header stays soft while its tab cross-fades', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = _size * 2;
    tester.view.padding = const FakeViewPadding(top: 80, bottom: 32);
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    final loading = ValueNotifier(false);
    final glass = ValueNotifier(true);
    addTearDown(scroll.dispose);
    addTearDown(loading.dispose);
    addTearDown(glass.dispose);

    Widget page({required bool striped}) => PrismScaffold(
      backgroundColor: Colors.transparent,
      bar: ScaffoldBar(
        isCompact: false,
        loading: loading,
        listenable: loading,
        builder: (_) => const SizedBox.expand(),
      ),
      body: striped
          ? Builder(
              builder: (context) => ListView.builder(
                controller: scroll,
                padding: EdgeInsets.only(top: context.contentTopPadding),
                itemCount: 140,
                itemExtent: 7,
                itemBuilder: (_, _) => const Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: double.infinity,
                    height: 3,
                    child: ColoredBox(color: _ink),
                  ),
                ),
              ),
            )
          : const SizedBox.expand(),
    );

    final container = ProviderContainer(
      overrides: [
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              NavigationItem(
                glyph: AppGlyphs.dashboard,
                label: PageLabel.dashboard,
                builder: (_) => page(striped: false),
              ),
              NavigationItem(
                glyph: AppGlyphs.tools,
                label: PageLabel.tools,
                builder: (_) => page(striped: true),
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = _size;
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(tabAnimation: TabAnimation.fade));
    final selection = container.read(currentPageLabelProvider.notifier);

    await tester.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: UncontrolledProviderScope(
          container: container,
          child: TestApp(
            includeNavigatorKey: false,
            theme: ThemeData(scaffoldBackgroundColor: Colors.transparent),
            homeBuilder: (child) => ValueListenableBuilder(
              valueListenable: glass,
              child: child,
              builder: (_, enabled, child) => LiquidGlassScope(
                enabled: enabled,
                foregroundEnabled: true,
                quality: LiquidGlassQuality.ultra,
                child: LiquidGlassHost(
                  enabled: true,
                  wallpaperOnly: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const LiquidGlassColorField(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFFF0E7F5), Color(0xFFD5F7EE)],
                            ),
                          ),
                        ),
                      ),
                      child!,
                    ],
                  ),
                ),
              ),
            ),
            child: const HomePage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    selection.toPage(PageLabel.tools);
    await tester.pumpAndSettle();
    scroll.jumpTo(101);
    await tester.pumpAndSettle();
    final resting = await _rowContrast(tester);
    expect(resting.body, greaterThan(20));
    expect(resting.header, lessThan(2));

    selection.toPage(PageLabel.dashboard);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final leaving = await _rowContrast(tester);
    expect(leaving.body, greaterThan(5));
    expect(leaving.header, lessThan(2));
    await tester.pumpAndSettle();

    selection.toPage(PageLabel.tools);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 155));
    final entering = await _rowContrast(tester);
    expect(entering.body, greaterThan(5));
    expect(entering.header, lessThan(2));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, 101);
    expect(await _rowContrast(tester), resting);
    final position = scroll.position;
    for (final enabled in [false, true]) {
      glass.value = enabled;
      await tester.pumpAndSettle();
      expect(scroll.position, same(position));
      selection.toPage(PageLabel.dashboard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final pages = tester
          .widgetList<SnapshotWidget>(find.byType(SnapshotWidget))
          .where((page) => page.painter is FadeSnapshotPainter);
      expect(pages, hasLength(2));
      expect(pages.every((page) => !page.controller.allowSnapshotting), isTrue);
      final visible = pages.where(
        (page) => (page.painter as FadeSnapshotPainter).opacity > 0,
      );
      expect(visible, hasLength(1));
      await tester.pumpAndSettle();
      selection.toPage(PageLabel.tools);
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, 101);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
