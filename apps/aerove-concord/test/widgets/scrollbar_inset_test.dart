import 'dart:ui' as ui;

import 'package:aerove_concord/ui/ui.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/scrollbar.dart';
import '../helpers/test_app.dart';

Widget _list({ScrollController? controller}) {
  return ListView.builder(
    controller: controller,
    itemCount: 100,
    itemBuilder: (_, index) => SizedBox(height: 40, child: Text('$index')),
  );
}

Widget _sheet(Widget body) {
  return TestApp(
    wrapInProviderScope: true,
    child: SheetProvider(
      type: SheetType.bottomSheet,
      child: Scaffold(title: 'title', body: body),
    ),
  );
}

double _trackTop(WidgetTester tester) =>
    scrollbarPainter(tester).padding.resolve(TextDirection.ltr).top;

Future<Color?> _paintedColorAt(WidgetTester tester, Offset point) =>
    tester.runAsync(() async {
      final root = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final origin = Offset(point.dx.floorToDouble(), point.dy.floorToDouble());
      final image = await root.toImage(origin & const Size(1, 1));
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        return Color.fromARGB(
          bytes.getUint8(3),
          bytes.getUint8(0),
          bytes.getUint8(1),
          bytes.getUint8(2),
        );
      } finally {
        image.dispose();
      }
    });

final _desktop = TargetPlatformVariant.only(TargetPlatform.macOS);
const _everyPlatform = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.android,
});

void main() {
  testWidgets(
    'a padded scroll bar insets its own track only',
    variant: _desktop,
    (tester) async {
      const viewPadding = EdgeInsets.only(top: 20, bottom: 8);
      late EdgeInsets childPadding;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(padding: viewPadding),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Scrollbar(
              controller: ScrollController(),
              padding: const EdgeInsets.only(top: sheetAppBarHeight),
              child: Builder(
                builder: (context) {
                  childPadding = MediaQuery.paddingOf(context);
                  return _list();
                },
              ),
            ),
          ),
        ),
      );

      final scrollBarContext = tester.element(
        find.byWidgetPredicate((widget) => widget is RawScrollbar).first,
      );
      expect(
        MediaQuery.paddingOf(scrollBarContext),
        viewPadding.copyWith(top: viewPadding.top + sheetAppBarHeight),
      );
      expect(childPadding, viewPadding);
    },
  );

  for (final (name, body) in [
    ('the ambient bar', (_) => _list()),
    (
      'a bar under a scroll behavior of its own',
      (_) => ScrollConfiguration(
        behavior: const ShowBarScrollBehavior(),
        child: _list(),
      ),
    ),
    (
      'a bar given its controller',
      (ScrollController controller) => Scrollbar(
        controller: controller,
        child: _list(controller: controller),
      ),
    ),
  ]) {
    testWidgets(
      'a bottom sheet keeps $name below its floating header',
      variant: _everyPlatform,
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_sheet(body(controller)));
        await tester.pumpAndSettle();

        expect(_trackTop(tester), sheetAppBarHeight);
      },
    );
  }

  testWidgets(
    'a page insets the track of a bar given its controller by its bar once',
    variant: _everyPlatform,
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        TestApp(
          wrapInProviderScope: true,
          child: Scaffold(
            title: 'title',
            body: Scrollbar(
              controller: controller,
              child: _list(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_trackTop(tester), tester.getRect(find.byType(AppBar)).bottom);
    },
  );

  testWidgets(
    'a floating scroll bar is the only bar its list gets',
    variant: _everyPlatform,
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _sheet(
          FloatingScrollbar(
            controller: controller,
            hintBuilder: (_) => 'hint',
            child: _list(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Scrollbar), findsOneWidget);
      expect(_trackTop(tester), sheetAppBarHeight);
    },
  );

  testWidgets(
    'a scroll bar given a list leaves a list nested in it the ambient bar',
    variant: _desktop,
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const ambientPadding = EdgeInsets.only(top: 12);

      await tester.pumpWidget(
        TestApp(
          child: ScrollConfiguration(
            behavior: const BaseScrollBehavior(
              scrollbarPadding: ambientPadding,
            ),
            child: Scrollbar(
              controller: controller,
              child: ListView(
                controller: controller,
                children: [
                  SizedBox(height: 200, child: _list()),
                  for (var index = 0; index < 30; index++)
                    SizedBox(height: 40, child: Text('row $index')),
                ],
              ),
            ),
          ),
        ),
      );

      final bars = tester.widgetList<Scrollbar>(find.byType(Scrollbar));
      expect(bars.where((bar) => bar.controller == controller), hasLength(1));
      final nested = bars.singleWhere((bar) => bar.controller != controller);
      expect(nested.padding, ambientPadding);
    },
  );

  testWidgets('a sheet header lets what scrolls under it read through', (
    tester,
  ) async {
    const marker = Color(0xffff4050);
    setTestView(tester, const Size(400, 800));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _sheet(
        Builder(
          builder: (context) => ListView(
            controller: scroll,
            padding: EdgeInsets.only(top: context.contentTopPadding),
            children: const [
              SizedBox(height: 40, child: Text('0')),
              SizedBox(
                height: 40,
                child: ColoredBox(color: marker, child: Text('1')),
              ),
              SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final header = find.byType(SheetToolBar);
    final bounds = tester.getRect(header);
    final point = Offset(bounds.right - 24, bounds.bottom - 10);
    final empty = (await _paintedColorAt(tester, point))!;
    expect(tester.getTopLeft(find.text('0')).dy, bounds.bottom);
    scroll.jumpTo(60);
    await tester.pumpAndSettle();
    expect(tester.getRect(header), bounds);
    final overlap = tester.getRect(find.text('1')).intersect(bounds);
    expect(overlap.contains(point), isTrue);
    final scrolled = (await _paintedColorAt(tester, point))!;
    expect(scrolled.r - scrolled.g, greaterThan(empty.r - empty.g));
    expect(
      find.ancestor(of: header, matching: find.byType(FloatingHeader)),
      findsOneWidget,
    );
  });

  for (final type in [null, SheetType.page, SheetType.sideSheet]) {
    testWidgets(
      '${type?.name ?? 'a page'} floats its bar over the list under it',
      variant: _everyPlatform,
      (tester) async {
        final scaffold = Scaffold(title: 'title', body: _list());
        await tester.pumpWidget(
          TestApp(
            wrapInProviderScope: true,
            child: type == null
                ? scaffold
                : SheetProvider(type: type, child: scaffold),
          ),
        );
        await tester.pumpAndSettle();

        final header = find.ancestor(
          of: find.byType(AppBar),
          matching: find.byType(FloatingHeader),
        );
        expect(header, findsOneWidget);
        if (type == SheetType.sideSheet) {
          expect(
            find.descendant(
              of: header,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is DecoratedBox &&
                    widget.decoration is BoxDecoration &&
                    (widget.decoration as BoxDecoration).gradient != null,
              ),
            ),
            findsNothing,
          );
        }
        final barBottom = tester.getRect(find.byType(AppBar)).bottom;
        expect(tester.getRect(find.text('0')).top, barBottom);

        await tester.drag(find.byType(Scrollable), const Offset(0, -100));
        await tester.pumpAndSettle();

        expect(tester.getRect(find.text('2')).top, lessThan(barBottom));
      },
    );
  }

  testWidgets('a page with a title widget floats its bar as a titled one', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: Scaffold(titleWidget: const TextField(), body: _list()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(TextField),
      ),
      findsOneWidget,
    );

    expect(
      find.ancestor(
        of: find.byType(AppBar),
        matching: find.byType(FloatingHeader),
      ),
      findsOneWidget,
    );
    final barBottom = tester.getRect(find.byType(AppBar)).bottom;
    expect(tester.getRect(find.text('0')).top, barBottom);

    await tester.drag(find.text('0'), const Offset(0, -100));
    await tester.pumpAndSettle();

    expect(tester.getRect(find.text('2')).top, lessThan(barBottom));
  });

  testWidgets(
    'keyboard focus moving up clears the floating bar',
    variant: _everyPlatform,
    (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pumpWidget(
        TestApp(
          wrapInProviderScope: true,
          child: Scaffold(
            title: 'title',
            body: ListView.builder(
              itemCount: 100,
              itemBuilder: (_, index) =>
                  Focus(child: SizedBox(height: 40, child: Text('$index'))),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable), const Offset(0, -410));
      await tester.pumpAndSettle();

      final barBottom = tester.getRect(find.byType(AppBar)).bottom;
      var below = 0;
      while (find.text('$below').evaluate().isEmpty ||
          tester.getRect(find.text('$below')).top < barBottom) {
        below++;
      }
      final above = find.text('${below - 1}');
      expect(tester.getRect(above).top, lessThan(barBottom));

      Focus.of(tester.element(find.text('$below'))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      expect(
        FocusManager.instance.primaryFocus,
        Focus.of(tester.element(above)),
      );
      expect(tester.getRect(above).top, moreOrLessEquals(barBottom));
    },
  );
}
