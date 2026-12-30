import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/widgets/subscription_usage_fill.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

class _PaintProbe extends CustomPainter {
  const _PaintProbe(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_PaintProbe oldDelegate) => false;
}

Future<Uint8List> _capture(WidgetTester tester, Key key) async {
  final result = await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bytes!.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
    } finally {
      image.dispose();
    }
  });
  return result!;
}

Future<void> _pumpSecond(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('solid Aurora routes the fill alone through foreground ink', (
    tester,
  ) async {
    const label = Key('usage-label');
    await tester.pumpWidget(
      const HostApp(
        home: LiquidGlassScope(
          enabled: false,
          foregroundEnabled: true,
          child: SubscriptionUsageFill(
            info: SubscriptionInfo(upload: 160, total: 1000),
            child: SizedBox(key: label, width: 300, height: 100),
          ),
        ),
      ),
    );
    final fill = find.descendant(
      of: find.byType(SubscriptionUsageFill),
      matching: find.byType(GlassInk),
    );
    expect(fill, findsOneWidget);
    expect(
      find.descendant(of: fill, matching: find.byKey(label)),
      findsNothing,
    );
    expect(find.byKey(label), findsOneWidget);
  });

  testWidgets('a moving subscription fill repaints independently and pauses', (
    tester,
  ) async {
    var contentPaints = 0;
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    const scene = ValueKey('usage');
    await tester.pumpWidget(
      HostApp(
        home: LiquidGlassScope(
          enabled: true,
          child: ValueListenableBuilder(
            valueListenable: active,
            builder: (_, enabled, child) =>
                PageActivityScope(isActive: enabled, child: child!),
            child: SubscriptionUsageMotion(
              child: Center(
                child: RepaintBoundary(
                  key: scene,
                  child: SizedBox(
                    width: 300,
                    height: 100,
                    child: SubscriptionUsageFill(
                      info: const SubscriptionInfo(
                        upload: 160,
                        download: 340,
                        total: 1000,
                      ),
                      child: CustomPaint(
                        painter: _PaintProbe(() => contentPaints++),
                        child: const Center(
                          child: Text('Usage remains readable'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Usage remains readable'), findsOneWidget);
    final start = await _capture(tester, scene);
    final afterInitialPaint = contentPaints;
    await _pumpSecond(tester);
    expect(await _capture(tester, scene), isNot(orderedEquals(start)));
    expect(contentPaints, afterInitialPaint);

    active.value = false;
    await tester.pump();
    final paused = await _capture(tester, scene);
    await _pumpSecond(tester);
    expect(await _capture(tester, scene), orderedEquals(paused));

    active.value = true;
    await tester.pump();
    await _pumpSecond(tester);
    expect(await _capture(tester, scene), isNot(orderedEquals(paused)));
    expect(contentPaints, afterInitialPaint);
    expect(tester.takeException(), isNull);
  });
}
