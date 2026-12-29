import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

const _scene = ValueKey('scene');
const _header = ValueKey('header');
const _backdrop = Color(0xFF135686);

Future<Map<Offset, Color>> _readPixels(
  WidgetTester tester,
  List<Offset> offsets,
) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_scene),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return {
        for (final offset in offsets)
          offset: _pixelAt(bytes, image.width, offset),
      };
    } finally {
      image.dispose();
    }
  }))!;
}

Color _pixelAt(ByteData bytes, int width, Offset point) {
  final index = (point.dy.toInt() * width + point.dx.toInt()) * 4;
  return Color.fromARGB(
    bytes.getUint8(index + 3),
    bytes.getUint8(index),
    bytes.getUint8(index + 1),
    bytes.getUint8(index + 2),
  );
}

void main() {
  testWidgets('a pinned frosted group keeps its corners and joined seam', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(240, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      TestApp(
        liquidGlass: LiquidGlassQuality.standard,
        child: RepaintBoundary(
          key: _scene,
          child: ColoredBox(
            color: _backdrop,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverGlassGroup(
                    radius: AppRadius.xl,
                    slivers: const [
                      PinnedHeaderSliver(
                        child: SizedBox(key: _header, height: 80),
                      ),
                      SliverToBoxAdapter(child: SizedBox(height: 340)),
                    ],
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 400)),
              ],
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(150);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(_header)).dy, 0);

    const corner = Offset(21, 1);
    const headerEdge = Offset(22, 78);
    const bodyEdge = Offset(22, 82);
    const tailCorner = Offset(21, 268);
    const tailCenter = Offset(120, 268);
    final pixels = await _readPixels(tester, [
      corner,
      headerEdge,
      bodyEdge,
      tailCorner,
      tailCenter,
    ]);
    expect(pixels[corner], _backdrop);
    expect(pixels[tailCorner], _backdrop);
    expect(pixels[tailCenter], isNot(_backdrop));
    expect(pixels[headerEdge], isNot(_backdrop));
    expect(pixels[bodyEdge], pixels[headerEdge]);
  });
}
