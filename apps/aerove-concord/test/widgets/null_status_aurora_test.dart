import 'dart:ui' as ui;

import 'package:aerove_concord/ui/null_status_illustration.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

const _frame = ValueKey('empty state frame');
const _title = 'No profiles';
const _description = 'Add a profile to get started';

Widget _emptyState({
  required bool aurora,
  bool highContrast = false,
  Illustration illustration = NullStatusIllustration.profile,
}) => HostApp(
  theme: ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFDB1044)),
  ),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: true, highContrast: highContrast),
      child: LiquidGlassScope(
        enabled: false,
        foregroundEnabled: aurora,
        child: Center(
          child: RepaintBoundary(
            key: _frame,
            child: SizedBox.square(
              dimension: 300,
              child: LiquidGlassHost(
                enabled: aurora,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const LiquidGlassColorField(
                      child: LiquidGlassColorSource(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ColoredBox(color: Color(0xFFFFC168)),
                            ),
                            Expanded(
                              child: ColoredBox(color: Color(0xFFAED0FF)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    NullStatus(
                      label: _title,
                      description: _description,
                      illustration: illustration,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Finder _illustration(Illustration type) => find.byKey(ValueKey(type));

void main() {
  testWidgets('profile art and text adapt to the local aurora', (tester) async {
    await tester.runAsync(GlassInk.prepare);
    await tester.pumpWidget(_emptyState(aurora: true));
    await tester.pump();

    final art = _illustration(NullStatusIllustration.profile);
    final artInk = find.ancestor(of: art, matching: find.byType(GlassInk));
    expect(artInk, findsOneWidget);
    for (final text in [_title, _description]) {
      expect(
        find.descendant(of: find.text(text), matching: find.byType(GlassInk)),
        findsOneWidget,
      );
    }

    final frame = find.byKey(_frame);
    final center = tester.getCenter(art) - tester.getTopLeft(frame);
    final hues = await tester.runAsync(() async {
      final image = await tester
          .renderObject<RenderRepaintBoundary>(frame)
          .toImage();
      try {
        final pixels = (await image.toByteData())!;
        var warmInk = false;
        var coolInk = false;
        for (var y = -20; y <= 20; y++) {
          for (var x = -20; x <= 20; x++) {
            final offset =
                ((center.dy.round() + y) * image.width +
                    center.dx.round() +
                    x) *
                4;
            final red = pixels.getUint8(offset);
            final green = pixels.getUint8(offset + 1);
            final blue = pixels.getUint8(offset + 2);
            final color = Color.fromARGB(255, red, green, blue);
            if (color.computeLuminance() > 0.25) {
              continue;
            }
            warmInk |= x < -8 && red - blue > 16;
            coolInk |= x > 8 && blue - red > 16;
          }
        }
        return (warmInk, coolInk);
      } finally {
        image.dispose();
      }
    });
    expect(hues, (true, true));
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('classic, high contrast, and errors keep solid art', (
    tester,
  ) async {
    for (final (aurora, highContrast, type) in [
      (false, false, NullStatusIllustration.profile),
      (true, true, NullStatusIllustration.profile),
      (true, false, NullStatusIllustration.error),
    ]) {
      await tester.pumpWidget(
        _emptyState(
          aurora: aurora,
          highContrast: highContrast,
          illustration: type,
        ),
      );
      final art = _illustration(type);
      final colors = Theme.of(tester.element(art)).colorScheme;
      final solid = type.isError
          ? colors.error
          : highContrast
          ? colors.onSurface
          : colors.primary;
      expect(
        tester.renderObject(art),
        paints..path(color: solid.withValues(alpha: 0.15)),
      );
    }
  });
}
