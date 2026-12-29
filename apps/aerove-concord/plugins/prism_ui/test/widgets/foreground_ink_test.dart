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
}) => HostApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(highContrast: highContrast),
      child: LiquidGlassScope(
        enabled: false,
        foregroundEnabled: enabled,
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
      expect(GlassForeground.colorsInk(context, colors.onPrimary), isFalse);
      expect(GlassForeground.colorsInk(context, colors.error), isFalse);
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
        isFalse,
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
      expect(find.text('Colored mark', findRichText: true), findsOneWidget);
      final ink = find.byType(GlassInk);
      expect(
        find.descendant(of: find.text('Normal text'), matching: ink),
        ui.ImageFilter.isShaderFilterSupported ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: find.text('Emoji 🟢'), matching: ink),
        findsNothing,
      );
      expect(
        find.descendant(of: find.text('Colored mark'), matching: ink),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byType(GlyphIcon), matching: ink),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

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
