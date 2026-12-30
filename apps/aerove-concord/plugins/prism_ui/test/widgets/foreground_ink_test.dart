import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

Widget _foreground(
  Widget child, {
  bool enabled = true,
  bool highContrast = false,
  bool glass = false,
  LiquidGlassQuality quality = LiquidGlassQuality.ultra,
  ThemeData? theme,
}) => HostApp(
  theme: theme,
  themeMode: ThemeMode.light,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(highContrast: highContrast),
      child: LiquidGlassScope(
        enabled: glass,
        foregroundEnabled: enabled,
        quality: quality,
        child: Surface.transparent(child: Center(child: child)),
      ),
    ),
  ),
);

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

void main() {
  testWidgets('loads the bundled foreground shader', (tester) async {
    await tester.runAsync(GlassInk.prepare);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'adaptive foreground preserves semantic colors and high contrast',
    (tester) async {
      const anchor = ValueKey('foreground context');
      const child = SizedBox(key: anchor);
      await tester.pumpWidget(_foreground(child));
      var context = tester.element(find.byKey(anchor));
      final colors = Theme.of(context).colorScheme;

      expect(GlassForeground.colorsInk(context, colors.onSurface), isTrue);
      expect(GlassForeground.colorsInk(context, colors.primary), isTrue);
      expect(GlassForeground.colorsInk(context, colors.onPrimary), isTrue);
      expect(GlassForeground.colorsInk(context, colors.error), isFalse);
      expect(
        GlassForeground.colorsInk(context, const Color(0xFF00AA4F)),
        isFalse,
      );
      expect(
        GlassForeground.colorsInk(context, colors.onErrorContainer),
        isFalse,
      );
      expect(
        GlassForeground.colorsInk(
          context,
          colors.onSurface.withValues(alpha: 0.38),
          icon: true,
        ),
        isTrue,
      );

      await tester.pumpWidget(_foreground(child, highContrast: true));
      context = tester.element(find.byKey(anchor));
      expect(GlassForeground.colorsInk(context, colors.onSurface), isFalse);
    },
  );

  testWidgets(
    'text adapts automatically while emoji and mixed colors stay intact',
    (tester) async {
      await tester.pumpWidget(
        _foreground(
          const Column(
            children: [
              GlassText('Normal text'),
              GlassText('Emoji 🟢'),
              GlassText.rich(
                TextSpan(
                  text: 'Colored ',
                  children: [
                    TextSpan(
                      text: 'mark',
                      style: TextStyle(color: Color(0xFFFF0000)),
                    ),
                  ],
                ),
              ),
              GlyphIcon(Glyphs.search),
            ],
          ),
        ),
      );
      expect(find.text('Normal text'), findsOneWidget);
      expect(find.text('Emoji 🟢'), findsOneWidget);
      final colored = find.byWidgetPredicate(
        (widget) =>
            widget is GlassText &&
            widget.textSpan?.toPlainText() == 'Colored mark',
      );
      expect(colored, findsOneWidget);
      final ink = find.byType(GlassInk);
      final supported = ui.ImageFilter.isShaderFilterSupported;
      expect(
        find.descendant(of: find.text('Normal text'), matching: ink),
        supported ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: find.text('Emoji 🟢'), matching: ink),
        supported ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: colored, matching: ink),
        supported ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: find.byType(GlyphIcon), matching: ink),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('one mixed label adapts its text and preserves brand pixels', (
    tester,
  ) async {
    const frame = ValueKey('mixed ink frame');
    const label = ValueKey('mixed ink label');
    const wallpaper = Color(0xFFF2BAA0);
    const brand = Color(0xFFDC3020);
    Future<(Color, Color)> sample(bool enabled) async {
      await tester.pumpWidget(
        _foreground(
          const RepaintBoundary(
            key: frame,
            child: SizedBox(
              width: 160,
              height: 60,
              child: LiquidGlassHost(
                enabled: true,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LiquidGlassColorField(child: ColoredBox(color: wallpaper)),
                    Center(
                      child: GlassText.rich(
                        key: label,
                        TextSpan(
                          text: 'AB',
                          children: [
                            TextSpan(
                              text: 'CD',
                              style: TextStyle(color: brand),
                            ),
                          ],
                        ),
                        style: TextStyle(
                          color: Colors.black,
                          fontFamily: 'Ahem',
                          fontSize: 20,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          enabled: enabled,
        ),
      );
      await tester.pump();
      expect(
        find.descendant(of: find.byKey(label), matching: find.byType(GlassInk)),
        enabled ? findsOneWidget : findsNothing,
      );
      final offset = tester.getTopLeft(find.byKey(frame));
      final rect = tester.getRect(find.byKey(label)).shift(-offset);
      return (await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(frame))
            .toImage();
        try {
          final bytes = (await image.toByteData())!;
          Color pixel(double x) {
            final index =
                (rect.center.dy.floor() * image.width + x.floor()) * 4;
            return Color.fromARGB(
              255,
              bytes.getUint8(index),
              bytes.getUint8(index + 1),
              bytes.getUint8(index + 2),
            );
          }

          return (pixel(rect.left + 10), pixel(rect.right - 10));
        } finally {
          image.dispose();
        }
      }))!;
    }

    await tester.runAsync(GlassInk.prepare);
    expect(await sample(false), (Colors.black, brand));
    final (ink, literal) = await sample(true);
    expect(literal, brand);
    expect(ink.r, isNot(ink.b));
    expect(_contrast(ink, wallpaper), greaterThanOrEqualTo(4.5));
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('a single ink mask stays readable over different local pixels', (
    tester,
  ) async {
    const boundary = ValueKey('foreground frame');
    const warm = Color(0xFFEF9D79);
    const cool = Color(0xFF9DBFF4);
    await tester.runAsync(GlassInk.prepare);
    await tester.pumpWidget(
      _foreground(
        const RepaintBoundary(
          key: boundary,
          child: SizedBox(
            width: 120,
            height: 60,
            child: LiquidGlassHost(
              enabled: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LiquidGlassColorField(
                    child: LiquidGlassColorSource(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: ColoredBox(color: warm)),
                          Expanded(child: ColoredBox(color: cool)),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: GlassInk(
                      source: Colors.black,
                      role: GlassInkRole.body,
                      child: ColoredBox(
                        color: Colors.black,
                        child: SizedBox(width: 100, height: 20),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final colors = await tester.runAsync(() async {
      final frame = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      final image = await frame.toImage();
      try {
        final data = (await image.toByteData())!;
        Color pixel(int x) {
          final address = (30 * image.width + x) * 4;
          return Color.fromARGB(
            255,
            data.getUint8(address),
            data.getUint8(address + 1),
            data.getUint8(address + 2),
          );
        }

        return (pixel(30), pixel(90));
      } finally {
        image.dispose();
      }
    });
    final (left, right) = colors!;
    expect(left.r, greaterThan(left.b));
    expect(right.b, greaterThan(right.r));
    expect(_contrast(left, warm), greaterThanOrEqualTo(4.5));
    expect(_contrast(right, cool), greaterThanOrEqualTo(4.5));
    expect(tester.takeException(), isNull);
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('theme accents and control fills sample the local field', (
    tester,
  ) async {
    const boundary = ValueKey('optical controls');
    const warm = Color(0xFFEF9D79);
    const cool = Color(0xFF9DBFF4);
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFB80030));
    final theme = ThemeData(colorScheme: scheme);
    final content = RepaintBoundary(
      key: boundary,
      child: SizedBox(
        width: 160,
        height: 140,
        child: LiquidGlassHost(
          enabled: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const LiquidGlassColorField(
                child: LiquidGlassColorSource(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: ColoredBox(color: warm)),
                      Expanded(child: ColoredBox(color: cool)),
                    ],
                  ),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton(onPressed: () {}, child: const Text('HHHHHH')),
                  FilledButton(
                    onPressed: () {},
                    style: const ButtonStyle(minimumSize: Size(140, 40)),
                    child: const Text(
                      'Apply',
                      style: TextStyle(fontFamily: 'Ahem'),
                    ),
                  ),
                  const Row(
                    children: [
                      Expanded(child: Center(child: SelectionCheck())),
                      Expanded(child: Center(child: SelectionCheck())),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    Future<
      (
        (Color, Color),
        (Color, Color),
        (Color, Color),
        (Color, Color),
        (Color, Color),
      )
    >
    sample({
      required bool enabled,
      bool highContrast = false,
      String? pressed,
    }) async {
      await tester.pumpWidget(
        _foreground(
          content,
          enabled: enabled,
          highContrast: highContrast,
          theme: theme,
        ),
      );
      await tester.pumpAndSettle();
      final held = pressed != null
          ? await tester.startGesture(tester.getCenter(find.text(pressed)))
          : null;
      if (held != null) {
        await tester.pumpAndSettle();
      }
      final origin = tester.getTopLeft(find.byKey(boundary));
      final label = tester.getCenter(find.text('HHHHHH')) - origin;
      final fill = tester.getCenter(find.byType(FilledButton)) - origin;
      final fillLabel = tester.getRect(find.text('Apply')).shift(-origin);
      final checks = find.byType(SelectionCheck);
      final leftCheck = tester.getTopLeft(checks.first) - origin;
      final rightCheck = tester.getTopLeft(checks.last) - origin;
      final result = await tester.runAsync(() async {
        final frame = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(boundary),
        );
        final image = await frame.toImage();
        try {
          final data = (await image.toByteData())!;
          Color pixel(double x, double y) {
            final address = (y.floor() * image.width + x.floor()) * 4;
            return Color.fromARGB(
              255,
              data.getUint8(address),
              data.getUint8(address + 1),
              data.getUint8(address + 2),
            );
          }

          return (
            (pixel(label.dx - 21, label.dy), pixel(label.dx + 21, label.dy)),
            (pixel(fill.dx - 48, fill.dy), pixel(fill.dx + 48, fill.dy)),
            (
              pixel(label.dx - 21, label.dy - 12),
              pixel(label.dx + 21, label.dy - 12),
            ),
            (
              pixel(leftCheck.dx + 14, leftCheck.dy + 12),
              pixel(rightCheck.dx + 14, rightCheck.dy + 12),
            ),
            (
              pixel(fillLabel.left + 8, fillLabel.center.dy),
              pixel(fillLabel.right - 8, fillLabel.center.dy),
            ),
          );
        } finally {
          image.dispose();
        }
      });
      await held?.up();
      return result!;
    }

    await tester.runAsync(GlassInk.prepare);
    final (
      (leftLabel, rightLabel),
      (leftFill, rightFill),
      _,
      (left, right),
      (leftFilledLabel, rightFilledLabel),
    ) = await sample(
      enabled: true,
    );
    expect(leftLabel, isNot(rightLabel));
    expect(_contrast(leftLabel, warm), greaterThanOrEqualTo(4.5));
    expect(_contrast(rightLabel, cool), greaterThanOrEqualTo(4.5));
    expect(leftFill, isNot(rightFill));
    expect(leftFilledLabel.r, isNot(leftFilledLabel.b));
    expect(rightFilledLabel.r, isNot(rightFilledLabel.b));
    expect(_contrast(leftFilledLabel, leftFill), greaterThanOrEqualTo(4.5));
    expect(_contrast(rightFilledLabel, rightFill), greaterThanOrEqualTo(4.5));
    expect(left, isNot(right));
    expect(_contrast(left, warm), greaterThanOrEqualTo(3));
    expect(_contrast(right, cool), greaterThanOrEqualTo(3));
    final ((heldLeft, heldRight), _, (heldWarm, heldCool), _, _) = await sample(
      enabled: true,
      pressed: 'HHHHHH',
    );
    expect(heldLeft, isNot(heldRight));
    expect(heldWarm, isNot(warm));
    expect(heldCool, isNot(cool));
    expect(_contrast(heldLeft, heldWarm), greaterThanOrEqualTo(4.5));
    expect(_contrast(heldRight, heldCool), greaterThanOrEqualTo(4.5));
    final (
      _,
      (heldLeftFill, heldRightFill),
      _,
      _,
      (heldLeftLabel, heldRightLabel),
    ) = await sample(
      enabled: true,
      pressed: 'Apply',
    );
    expect(heldLeftFill, isNot(leftFill));
    expect(heldRightFill, isNot(rightFill));
    expect(_contrast(heldLeftLabel, heldLeftFill), greaterThanOrEqualTo(4.5));
    expect(_contrast(heldRightLabel, heldRightFill), greaterThanOrEqualTo(4.5));
    final classic = await sample(enabled: false);
    final highContrast = await sample(enabled: true, highContrast: true);
    expect(classic.$1.$1, classic.$1.$2);
    expect(classic.$2, (scheme.primary, scheme.primary));
    expect(classic.$4, (scheme.primary, scheme.primary));
    expect(highContrast, classic);
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('selected controls retain their tap and semantics with optics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      for (final (glass, quality) in [
        (false, LiquidGlassQuality.ultra),
        (true, LiquidGlassQuality.standard),
        (true, LiquidGlassQuality.ultra),
      ]) {
        var checked = false;
        var toggled = false;
        var segment = 0;
        await tester.pumpWidget(
          _foreground(
            Column(
              children: [
                Checkbox(value: true, onChanged: (value) => checked = !value!),
                Switch(
                  value: true,
                  semanticLabel: 'Background',
                  onChanged: (value) => toggled = !value,
                ),
                SizedBox(
                  width: 200,
                  child: SegmentedControl(
                    segments: const [(0, 'One'), (1, 'Two')],
                    value: 0,
                    onChanged: (value) => segment = value,
                  ),
                ),
              ],
            ),
            glass: glass,
            quality: quality,
          ),
        );
        final check = find.byType(Checkbox);
        final toggle = find.bySemanticsLabel('Background');
        final selectedCheck = tester.getSemantics(check);
        expect(selectedCheck.flagsCollection.isChecked, ui.CheckedState.isTrue);
        expect(
          tester.getSemantics(toggle).flagsCollection.isToggled,
          ui.Tristate.isTrue,
        );
        await tester.tap(check);
        await tester.tap(toggle);
        await tester.tap(find.text('Two'));
        await tester.pumpAndSettle();
        expect((checked, toggled, segment), (true, true, 1));
        expect(tester.takeException(), isNull);
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'selectable ink retains the focused text and its selected range',
    (tester) async {
      const content = 'alpha beta';
      const field = SizedBox(
        width: 240,
        child: GlassSelectableText(TextSpan(text: content)),
      );
      await tester.pumpWidget(_foreground(field, enabled: false));
      final original = tester.widget<EditableText>(find.byType(EditableText));
      original.focusNode.requestFocus();
      const range = TextSelection(baseOffset: 0, extentOffset: 5);
      original.controller.selection = range;
      await tester.pump();
      expect(original.controller.selection.textInside(content), 'alpha');
      final originalSelectionColor = tester
          .widget<EditableText>(find.byType(EditableText))
          .selectionColor;
      expect(originalSelectionColor?.a, greaterThan(0));

      await tester.pumpWidget(_foreground(field));
      final ink = tester.widget<EditableText>(find.byType(EditableText));
      expect(ink.controller, same(original.controller));
      expect(ink.focusNode.hasFocus, isTrue);
      expect(ink.controller.selection, range);
      if (ui.ImageFilter.isShaderFilterSupported) {
        expect(ink.selectionColor, Colors.transparent);
      }

      await tester.pumpWidget(_foreground(field, highContrast: true));
      final fallback = tester.widget<EditableText>(find.byType(EditableText));
      expect(fallback.focusNode.hasFocus, isTrue);
      expect(fallback.controller.selection, range);
      expect(fallback.selectionColor, originalSelectionColor);
      expect(tester.takeException(), isNull);
    },
  );
}
