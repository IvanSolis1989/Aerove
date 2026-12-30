import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/header_blur.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

const _wallpaper = Color(0xFF076A55);
const _bodyInk = Color(0xFFE12339);

Future<Color> _pixelAt(WidgetTester tester, int x, int y) async {
  final size = tester.view.physicalSize;
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    try {
      return await image.toByteData();
    } finally {
      image.dispose();
    }
  });
  final offset = (y * size.width.toInt() + x) * 4;
  final [r, g, b, a] = bytes!.buffer.asUint8List(offset, 4);
  return Color.fromARGB(a, r, g, b);
}

void _usePhoneView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 700);
  tester.view.padding = const FakeViewPadding(top: 24);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('the glass header preserves flat colors in light and dark mode', (
    tester,
  ) async {
    _usePhoneView(tester);
    // Channels at 0 and 255 stay exact through the gradient's alpha rounding.
    const backdrop = Color(0xFF00FFFF);
    final loading = ValueNotifier(false);
    addTearDown(loading.dispose);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        TestApp(
          theme: ThemeData(brightness: brightness),
          homeBuilder: (child) => ViewScope(
            size: const Size(400, 700),
            isMobile: true,
            child: LiquidGlassScope(enabled: true, child: child),
          ),
          child: PrismScaffold(
            bar: ScaffoldBar(
              isCompact: false,
              listenable: loading,
              loading: loading,
              builder: (_) => const AppBar(title: Text('Page title')),
            ),
            body: const SizedBox.expand(child: ColoredBox(color: backdrop)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header = tester.getRect(find.byType(HeaderBlur));
      final reference = await _pixelAt(tester, 350, header.bottom.ceil() + 8);
      expect(reference, backdrop);
      expect(
        await _pixelAt(tester, 350, 12),
        reference,
        reason: brightness.name,
      );
      expect(await _pixelAt(tester, 350, header.center.dy.round()), reference);
    }
  });

  testWidgets('a compact glass toolbar softens the scrolling sheet content', (
    tester,
  ) async {
    _usePhoneView(tester);
    final scroll = ScrollController();
    final loading = ValueNotifier(false);
    addTearDown(scroll.dispose);
    addTearDown(loading.dispose);
    await tester.pumpWidget(
      TestApp(
        homeBuilder: (child) => ViewScope(
          size: const Size(400, 700),
          isMobile: true,
          child: ColoredBox(
            color: _wallpaper,
            child: LiquidGlassScope(
              enabled: true,
              quality: LiquidGlassQuality.standard,
              child: Builder(
                builder: (context) => MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: child,
                ),
              ),
            ),
          ),
        ),
        child: SheetProvider(
          type: SheetType.bottomSheet,
          child: PrismScaffold(
            bar: ScaffoldBar(
              isCompact: true,
              listenable: loading,
              loading: loading,
              builder: (_) => const AppBar(
                toolbarHeight: sheetToolbarHeight,
                title: Text('Sheet title'),
              ),
            ),
            body: Builder(
              builder: (context) => ListView(
                controller: scroll,
                padding: EdgeInsets.only(top: context.contentTopPadding),
                children: const [
                  SizedBox(height: 40),
                  SizedBox(
                    height: 40,
                    child: ColoredBox(
                      color: _bodyInk,
                      child: Text('Sheet row'),
                    ),
                  ),
                  SizedBox(height: 900),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final bottom = tester.getRect(find.byType(SheetToolBar)).bottom.round();
    final before = await _pixelAt(tester, 350, bottom - 8);
    expect(find.byType(HeaderBlur), findsNothing);
    scroll.jumpTo(60);
    await tester.pumpAndSettle();
    final after = await _pixelAt(tester, 350, bottom - 8);
    expect(find.byType(HeaderBlur), findsOneWidget);
    expect(after.r, greaterThan(before.r + 0.10));
    expect(after, isNot(_bodyInk));

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.byType(HeaderBlur), findsNothing);
    expect(await _pixelAt(tester, 350, bottom - 8), before);
  });

  testWidgets(
    'a transparent toolbar keeps its safe area clear while scrolling',
    (tester) async {
      _usePhoneView(tester);
      final loading = ValueNotifier(false);
      addTearDown(loading.dispose);
      await tester.pumpWidget(
        TestApp(
          homeBuilder: (child) => ViewScope(
            size: const Size(400, 700),
            isMobile: true,
            child: ColoredBox(color: _wallpaper, child: child),
          ),
          child: PrismScaffold(
            backgroundColor: Colors.transparent,
            bar: ScaffoldBar(
              backgroundColor: Colors.transparent,
              isCompact: false,
              listenable: loading,
              loading: loading,
              builder: (_) => const AppBar(
                statusBackgroundColor: Colors.black,
                title: Text('Page title'),
              ),
            ),
            body: Builder(
              builder: (context) => ListView(
                padding: EdgeInsets.only(top: context.contentTopPadding),
                children: const [
                  SizedBox(height: 1000, child: ColoredBox(color: _bodyInk)),
                ],
              ),
            ),
          ),
        ),
      );

      expect(await _pixelAt(tester, 350, 12), _wallpaper);
      expect(tester.getTopLeft(find.text('Page title')).dy, greaterThan(24));
      final overlay = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      );
      expect(
        tester
            .widget<AnnotatedRegion<SystemUiOverlayStyle>>(overlay)
            .value
            .statusBarIconBrightness,
        Brightness.light,
      );

      await tester.drag(find.byType(ListView), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(await _pixelAt(tester, 350, 40), _wallpaper);
      expect(await _pixelAt(tester, 350, 110), _bodyInk);
    },
  );

  testWidgets(
    'the glass toolbar samples moving body ink and shares its scroll progress',
    (tester) async {
      _usePhoneView(tester);
      final loading = ValueNotifier(false);
      var toolbarBuilds = 0;
      addTearDown(loading.dispose);
      await tester.pumpWidget(
        TestApp(
          homeBuilder: (child) => ViewScope(
            size: const Size(400, 700),
            isMobile: true,
            child: ColoredBox(
              color: _wallpaper,
              child: LiquidGlassScope(
                enabled: true,
                quality: LiquidGlassQuality.standard,
                child: child,
              ),
            ),
          ),
          child: PrismScaffold(
            backgroundColor: Colors.transparent,
            bar: ScaffoldBar(
              isCompact: false,
              listenable: loading,
              loading: loading,
              builder: (context) {
                toolbarBuilds++;
                return AppBar(
                  title: ValueListenableBuilder(
                    valueListenable: HeaderButtonGlassScope.of(
                      context,
                    )!.progress,
                    builder: (_, progress, _) => Text('Scroll $progress'),
                  ),
                );
              },
            ),
            body: Builder(
              builder: (context) => ListView.builder(
                padding: EdgeInsets.only(top: context.contentTopPadding),
                itemCount: 50,
                itemBuilder: (context, index) => SizedBox(
                  height: 22,
                  child: ColoredBox(
                    color: index.isEven ? _bodyInk : _wallpaper,
                    child: Text('DATA $index: AaAaAaAaAaAaAaAaAaAaAaAaAaAaAa'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(HeaderBlur), findsOneWidget);
      expect(find.text('Scroll 0.0'), findsOneWidget);
      final before = await _pixelAt(tester, 350, 12);
      final buildsBeforeScroll = toolbarBuilds;
      await tester.drag(find.byType(ListView), const Offset(0, -190));
      await tester.pumpAndSettle();
      final after = await _pixelAt(tester, 350, 12);
      expect(find.text('Scroll 1.0'), findsOneWidget);
      expect(toolbarBuilds, buildsBeforeScroll);
      expect(after, isNot(before));
      expect(after, isNot(_bodyInk));
    },
  );

  testWidgets(
    'a transparent card page shows wallpaper and can be swiped back',
    (tester) async {
      _usePhoneView(tester);
      final navigation = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        HostApp(
          navigatorKey: navigation,
          theme: ThemeData(scaffoldBackgroundColor: Colors.transparent),
          builder: (_, child) => ColoredBox(color: _wallpaper, child: child),
          home: const SizedBox.expand(child: ColoredBox(color: _bodyInk)),
        ),
      );
      navigation.currentState!.push(
        CardPageRoute<void>(
          builder: (_) =>
              const SizedBox.expand(child: Center(child: Text('New page'))),
        ),
      );
      await tester.pumpAndSettle();
      expect(await _pixelAt(tester, 350, 100), _wallpaper);
      expect(find.text('New page'), findsOneWidget);

      await tester.timedDragFrom(
        const Offset(25, 250),
        const Offset(340, 0),
        const Duration(milliseconds: 500),
      );
      await tester.pumpAndSettle();
      expect(find.text('New page'), findsNothing);
      expect(await _pixelAt(tester, 350, 100), _bodyInk);
    },
  );

  testWidgets('a transparent fade page keeps the previous page covered', (
    tester,
  ) async {
    _usePhoneView(tester);
    final navigation = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      HostApp(
        navigatorKey: navigation,
        theme: ThemeData(scaffoldBackgroundColor: Colors.transparent),
        builder: (_, child) => ColoredBox(color: _wallpaper, child: child),
        home: const SizedBox.expand(child: ColoredBox(color: _bodyInk)),
      ),
    );
    navigation.currentState!.push(
      FadePageRoute<void>(builder: (_) => const SizedBox.expand()),
    );
    await tester.pumpAndSettle();
    expect(await _pixelAt(tester, 350, 100), _wallpaper);

    navigation.currentState!.pop();
    await tester.pumpAndSettle();
    expect(await _pixelAt(tester, 350, 100), _bodyInk);
  });
}
