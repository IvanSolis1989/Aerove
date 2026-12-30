import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  testWidgets('a solid popup freezes only the ink it covers', (tester) async {
    final program = (await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/foreground_ink.frag'),
    ))!;

    const menu = PopupMenuCard(
      grow: 1,
      origin: null,
      shadows: [],
      fill: Color(0xFFFFFFFF),
      dim: Color(0x00000000),
      glass: null,
      bare: false,
      child: SizedBox.expand(),
    );

    Widget scene({required bool showMenu, bool trim = false}) => MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: LiquidGlassScope(
          enabled: false,
          foregroundEnabled: true,
          child: LiquidGlassHost(
            enabled: true,
            wallpaperOnly: true,
            child: Stack(
              children: [
                Positioned(left: 88, top: 74, child: _InkProbe(program)),
                Positioned(left: 16, top: 74, child: _InkProbe(program)),
                if (showMenu)
                  Positioned(
                    left: 48,
                    top: 48,
                    width: 160,
                    height: 100,
                    child: trim
                        ? const ClipRect(clipper: _TrimMenuClip(), child: menu)
                        : menu,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(scene(showMenu: false));
    final masks = tester.layers.whereType<LiquidGlassInkLayer>().toList();
    expect(masks.map((mask) => mask.inkFrozen), [false, false]);

    await tester.pumpWidget(scene(showMenu: true));
    expect(masks.map((mask) => mask.inkFrozen), [true, false]);

    await tester.pumpWidget(scene(showMenu: true, trim: true));
    expect(masks.map((mask) => mask.inkFrozen), [false, false]);

    await tester.pumpWidget(scene(showMenu: false));
    expect(masks.map((mask) => mask.inkFrozen), [false, false]);
  });

  testWidgets('a permissive snapshot keeps wallpaper ink in the scene', (
    tester,
  ) async {
    final program = (await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/foreground_ink.frag'),
    ))!;
    final controller = SnapshotController(allowSnapshotting: true);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: SnapshotWidget(
          controller: controller,
          mode: SnapshotMode.permissive,
          child: Center(child: _InkProbe(program)),
        ),
      ),
    );

    expect(tester.layers.whereType<LiquidGlassInkLayer>(), hasLength(1));
  });
}

class _TrimMenuClip extends CustomClipper<Rect> {
  const _TrimMenuClip();

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, 32, size.height);

  @override
  bool shouldReclip(_TrimMenuClip oldClipper) => false;
}

class _InkProbe extends SingleChildRenderObjectWidget {
  const _InkProbe(this.program)
    : super(
        child: const ColoredBox(
          color: Color(0xFF202020),
          child: SizedBox.square(dimension: 8),
        ),
      );

  final ui.FragmentProgram program;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _InkProbeBox(program);
}

class _InkProbeBox extends RenderProxyBox {
  _InkProbeBox(this.program);

  final ui.FragmentProgram program;
  final _layer = LayerHandle<LiquidGlassInkLayer>();

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final ink = _layer.layer ??= LiquidGlassInkLayer();
    ink.configure(
      offset: offset,
      size: size,
      strength: 1,
      source: const Color(0xFF202020),
      contrast: 4.7,
      dark: false,
      program: program,
    );
    context.pushLayer(ink, super.paint, Offset.zero);
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }
}
