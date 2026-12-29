import 'dart:ui' as ui;

import 'package:aerove_concord/views/dashboard/widgets/card.dart';
import 'package:aerove_concord/views/dashboard/widgets/current_outbound_toggle.dart';
import 'package:aerove_concord/views/dashboard/widgets/status_backdrop.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/test_app.dart';

void main() {
  testWidgets('status decoration stays translucent after starting in aurora', (
    tester,
  ) async {
    const accent = Color(0xFFAA1655);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: accent),
    );
    Future<void> pump({required bool aurora, required bool running}) async {
      await tester.pumpWidget(
        HostApp(
          theme: theme,
          home: LiquidGlassScope(
            enabled: false,
            foregroundEnabled: aurora,
            child: Center(
              child: SizedBox(
                width: 320,
                height: 160,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CookieBackdrop(running: running, size: 220, end: 0, top: 0),
                    GlowBackdrop(
                      running: running,
                      centerFromEnd: 36,
                      buttonSize: 80,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Color cookieColor() =>
        tester.widget<ShapeBadge>(find.byType(ShapeBadge)).color;
    await pump(aurora: false, running: true);
    expect(cookieColor().a, 1);
    expect(find.byType(GlassInk), findsNothing);

    await pump(aurora: true, running: false);
    final restOpacity = cookieColor().a;
    await pump(aurora: true, running: true);
    expect(cookieColor().a, inExclusiveRange(restOpacity, 1));
    expect(find.byType(GlassInk), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the opaque start faces sample aurora independently of their marks',
    (tester) async {
      Future<void> pump({required bool aurora, required bool running}) async {
        await tester.pumpWidget(
          TestApp(
            locale: const Locale('en'),
            wrapInProviderScope: true,
            includeNavigatorKey: false,
            child: LiquidGlassScope(
              enabled: false,
              foregroundEnabled: aurora,
              child: Row(
                children: [
                  OutboundStartToggle(
                    size: 88,
                    running: running,
                    suspended: false,
                  ),
                  BloomStartToggle(
                    size: 88,
                    running: running,
                    suspended: false,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder fillsIn(Type type) => find.descendant(
        of: find.byType(type),
        matching: find.byType(GlassControlFill),
      );

      final supported = ui.ImageFilter.isShaderFilterSupported;
      await pump(aurora: false, running: false);
      expect(find.byType(GlassControlFill), findsNothing);
      expect(find.byTooltip('Start'), findsNWidgets(2));

      await pump(aurora: true, running: false);
      expect(fillsIn(OutboundStartToggle), findsNWidgets(supported ? 1 : 0));
      expect(fillsIn(BloomStartToggle), findsNWidgets(supported ? 1 : 0));
      await pump(aurora: true, running: true);
      expect(fillsIn(BloomStartToggle), findsNWidgets(supported ? 2 : 0));
      expect(find.byTooltip('Stop'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}
