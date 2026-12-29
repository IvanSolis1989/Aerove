import 'package:aerove_concord/ui/ui.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/host_scaffold.dart';

void main() {
  late bool value;
  late int rowTaps;

  setUp(() {
    value = false;
    rowTaps = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    bool glass = false,
    bool rowFlips = false,
  }) async {
    await tester.pumpWidget(
      TestApp(
        child: LiquidGlassScope(
          enabled: glass,
          child: HostScaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ListView(
                children: [
                  PressRegion(
                    onTap: () {
                      rowTaps++;
                      if (rowFlips) {
                        setState(() => value = !value);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Switch(
                          value: value,
                          onChanged: (next) => setState(() => value = next),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder switchFinder() => find.byType(Switch);

  // The track is drawn first, the thumb over it.
  Finder solidThumb() => find
      .descendant(of: switchFinder(), matching: find.byType(DecoratedBox))
      .at(1);

  ({Finder track, Finder thumb}) glassPanes() {
    final panes = find.descendant(
      of: switchFinder(),
      matching: find.byType(LiquidGlass),
    );
    expect(panes, findsNWidgets(2));
    return (track: panes.first, thumb: panes.last);
  }

  void expectRestingGlass(WidgetTester tester, {required bool on}) {
    final (:track, :thumb) = glassPanes();
    final colors = Theme.of(tester.element(switchFinder())).colorScheme;
    final finish = LiquidGlassStyle.regular(colors).copyWith(blur: 0);
    expect(
      tester.getSize(track),
      const Size(Switch.trackWidth, Switch.trackHeight),
    );
    expect(tester.widget<LiquidGlass>(track).pressed, isFalse);
    expect(
      tester.widget<LiquidGlass>(track).style,
      finish.copyWith(
        tint: on
            ? colors.primary.withValues(alpha: 0.18)
            : colors.onSurface.withValues(alpha: 0.06),
      ),
    );
    expect(tester.getSize(thumb), const Size.square(24));
    expect(
      tester.widget<LiquidGlass>(thumb).style,
      finish.copyWith(tint: colors.surface.withValues(alpha: 0.08)),
    );
    expect(tester.widget<LiquidGlass>(thumb).shadows, isEmpty);
  }

  void expectClearLens(WidgetTester tester) {
    final (:track, :thumb) = glassPanes();
    final colors = Theme.of(tester.element(switchFinder())).colorScheme;
    final lens = LiquidGlassStyle.lens(colors);
    final raised = tester.widget<LiquidGlass>(thumb);
    expect(
      tester.getSize(track),
      const Size(Switch.trackWidth, Switch.trackHeight),
    );
    expect(tester.widget<LiquidGlass>(track).pressed, isTrue);
    expect(raised.style.tint.a, 0);
    expect(raised.style.refraction, lens.refraction);
    expect(raised.style.bevel, lens.bevel);
    expect(raised.style.dispersion, lens.dispersion);
    expect(tester.getSize(thumb).height, greaterThan(Switch.trackHeight));
    expect(raised.shadows, hasLength(1));
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    final gesture = await tester.startGesture(tester.getCenter(switchFinder()));
    await tester.pump(kPressTimeout * 3);
    await tester.pump(const Duration(milliseconds: 200));
    return gesture;
  }

  testWidgets('a held switch keeps the ink around it dark and lifts its thumb '
      'out past the track', (tester) async {
    await pump(tester);
    final rest = tester.getSize(solidThumb());

    final gesture = await hold(tester);
    expect(rest, const Size.square(24));
    expect(tester.getSize(solidThumb()), const Size.square(40));
    expect(
      tester.getSize(solidThumb()).height,
      greaterThan(Switch.trackHeight),
    );

    await gesture.up();
    await tester.pumpAndSettle();

    expect(value, isTrue);
    expect(rowTaps, 0);
    expect(tester.getSize(solidThumb()), const Size.square(24));
  });

  testWidgets(
    'a held glass thumb becomes a clear lens above its tinted track',
    (tester) async {
      await pump(tester, glass: true);
      expectRestingGlass(tester, on: false);
      final track = glassPanes().track;
      final restingTrack = tester.widget<LiquidGlass>(track).style;

      final gesture = await hold(tester);
      expectClearLens(tester);
      expect(tester.getSize(glassPanes().thumb), const Size.square(40));
      expect(tester.widget<LiquidGlass>(track).style, restingTrack);
      expect(value, isFalse);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(value, isTrue);
      expect(rowTaps, 0);
      expectRestingGlass(tester, on: true);
    },
  );

  testWidgets('on glass a tap carries the lens across before it settles', (
    tester,
  ) async {
    await pump(tester, glass: true);
    final restX = tester.getCenter(glassPanes().thumb).dx;

    await tester.tap(switchFinder());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(value, isTrue);
    expect(rowTaps, 0);
    expectClearLens(tester);
    expect(tester.getCenter(glassPanes().thumb).dx, greaterThan(restX));

    await tester.pumpAndSettle();

    expectRestingGlass(tester, on: true);
    final (:track, :thumb) = glassPanes();
    expect(tester.getCenter(thumb).dx, greaterThan(tester.getCenter(track).dx));
  });

  testWidgets('on glass a row that flips the switch carries the lens too', (
    tester,
  ) async {
    await pump(tester, glass: true, rowFlips: true);

    await tester.tapAt(
      tester.getTopLeft(find.byType(PressRegion).first) + const Offset(24, 24),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(rowTaps, 1);
    expect(value, isTrue);
    expectClearLens(tester);

    await tester.pumpAndSettle();

    expectRestingGlass(tester, on: true);
  });

  testWidgets('dragging the thumb across flips the switch', (tester) async {
    await pump(tester);
    final gesture = await tester.startGesture(tester.getCenter(switchFinder()));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(6, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(value, isTrue);
    expect(rowTaps, 0);
  });

  testWidgets('a scroll that starts on the switch still scrolls', (
    tester,
  ) async {
    await pump(tester);

    await tester.drag(switchFinder(), const Offset(0, -200));
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(0));
    expect(value, isFalse);
  });

  testWidgets('a scroll that starts on a held switch still scrolls', (
    tester,
  ) async {
    await pump(tester);

    final gesture = await hold(tester);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(0));
    expect(value, isFalse);
  });

  testWidgets('the keyboard focuses and flips it', (tester) async {
    await tester.pumpWidget(
      TestApp(
        child: HostScaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Switch(
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();

    expect(value, isTrue);
  });

  testWidgets('without onChanged it neither presses nor flips', (tester) async {
    await tester.pumpWidget(
      const TestApp(
        child: HostScaffold(
          body: Center(child: Switch(value: false, onChanged: null)),
        ),
      ),
    );
    final rest = tester.getSize(solidThumb());

    final gesture = await hold(tester);
    expect(tester.getSize(solidThumb()), rest);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
