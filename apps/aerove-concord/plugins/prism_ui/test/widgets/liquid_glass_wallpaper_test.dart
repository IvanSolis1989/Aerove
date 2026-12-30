import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/shape.dart';

const _red = Color(0xFFFF0000);
const _green = Color(0xFF00FF00);
const _blue = Color(0xFF0000FF);
const _glass = LiquidGlassStyle(
  tint: Color(0x00000000),
  blur: 0,
  refraction: 0,
  rim: 0,
);

Widget _scene(LiquidGlassQuality quality, Widget child) => MediaQuery(
  data: const MediaQueryData(devicePixelRatio: 1),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: LiquidGlassScope(
      enabled: true,
      quality: quality,
      child: LiquidGlassHost(enabled: true, wallpaperOnly: true, child: child),
    ),
  ),
);

Future<Color> _pixel(WidgetTester tester, Offset point) async {
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  return (await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final index = (point.dy.toInt() * image.width + point.dx.toInt()) * 4;
      return Color.fromARGB(
        bytes.getUint8(index + 3),
        bytes.getUint8(index),
        bytes.getUint8(index + 1),
        bytes.getUint8(index + 2),
      );
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  test('frost removes the optical edge and refraction from a clear style', () {
    const detail = LiquidGlassStyle(
      tint: Color(0x22776655),
      blur: 0,
      haze: 0.72,
      hazeBlur: 12,
      refraction: 20,
      dispersion: 3,
      endShade: 0.1,
      rimBlur: 1,
      hairline: 0.25,
    );

    final frost = detail.forQuality(LiquidGlassQuality.standard);
    expect(frost.tint, detail.tint);
    expect(frost.blur, 12);
    expect(frost.refraction, 0);
    expect(frost.dispersion, 0);
    expect(frost.rim, 0);
    expect(frost.rimBlur, 0);
    expect(frost.hairline, 0);
    expect(frost.endShade, 0);
    expect(detail.forQuality(LiquidGlassQuality.ultra), same(detail));
  });

  testWidgets('ordinary panes read wallpaper, the content pane reads UI', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _scene(
        LiquidGlassQuality.standard,
        const Stack(
          children: [
            Positioned.fill(
              child: LiquidGlassColorField(child: ColoredBox(color: _red)),
            ),
            Positioned.fill(child: ColoredBox(color: _green)),
            Positioned(
              left: 24,
              top: 24,
              width: 72,
              height: 48,
              child: LiquidGlass(style: _glass),
            ),
            Positioned(
              left: 120,
              top: 24,
              width: 72,
              height: 48,
              child: LiquidGlass(style: _glass, contentBackdrop: true),
            ),
          ],
        ),
      ),
    );

    final panes = LiquidGlassDebug.lastCapture!.panes;
    expect(panes.map((pane) => pane.wallpaper), [true, false]);
    expect(await _pixel(tester, const Offset(60, 48)), _red);
    expect(await _pixel(tester, const Offset(156, 48)), _green);
  });

  testWidgets('a preview field stays local even before a root pane', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _scene(
        LiquidGlassQuality.standard,
        const Stack(
          children: [
            Positioned.fill(
              child: LiquidGlassColorField(child: ColoredBox(color: _red)),
            ),
            Positioned.fill(child: ColoredBox(color: _green)),
            Positioned(
              left: 24,
              top: 24,
              width: 72,
              height: 48,
              child: LiquidGlassHost(
                enabled: true,
                wallpaperOnly: true,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LiquidGlassColorField(child: ColoredBox(color: _blue)),
                    ColoredBox(color: _green),
                    LiquidGlass(style: _glass),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 120,
              top: 24,
              width: 72,
              height: 48,
              child: LiquidGlass(style: _glass),
            ),
          ],
        ),
      ),
    );

    expect(await _pixel(tester, const Offset(60, 48)), _blue);
    expect(await _pixel(tester, const Offset(156, 48)), _red);
  });

  testWidgets('a clipped source keeps the exposed wallpaper underlay', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _scene(
        LiquidGlassQuality.standard,
        const Stack(
          fit: StackFit.expand,
          children: [
            LiquidGlassColorField(
              child: ColoredBox(
                color: _red,
                child: ClipRRect(
                  borderRadius: AppRadius.xl,
                  child: LiquidGlassColorSource(
                    coversUnderlay: true,
                    child: ColoredBox(color: _blue),
                  ),
                ),
              ),
            ),
            ColoredBox(color: _green),
            LiquidGlassBackdrop(),
          ],
        ),
      ),
    );
    expect(LiquidGlassDebug.lastInkCapture!.fallbackCaptures, 1);
    expect(await _pixel(tester, const Offset(1, 1)), _red);
    expect(await _pixel(tester, const Offset(60, 48)), _blue);
  });

  testWidgets('overlapping wallpaper panes share their exact unblurred slot', (
    tester,
  ) async {
    const lower = LiquidGlass(style: _glass);
    Widget scene({required bool sampleContent}) => _scene(
      LiquidGlassQuality.ultra,
      Stack(
        children: [
          const Positioned.fill(
            child: LiquidGlassColorField(
              child: LiquidGlassColorSource(child: ColoredBox(color: _red)),
            ),
          ),
          const Positioned.fill(child: LiquidGlassBackdrop()),
          const Positioned(
            left: 24,
            top: 24,
            width: 72,
            height: 48,
            child: lower,
          ),
          Positioned(
            left: 24,
            top: 24,
            width: 72,
            height: 48,
            child: LiquidGlass(style: _glass, contentBackdrop: sampleContent),
          ),
        ],
      ),
    );

    await tester.pumpWidget(scene(sampleContent: false));
    final capture = LiquidGlassDebug.lastCapture!;
    expect(capture.panes.map((pane) => pane.wallpaper), [true, true]);
    expect(capture.panes.first.place, capture.panes.last.place);
    expect(capture.wallpaperDrawsRecorded, 1);
    expect(capture.bodySourceSearches, 0);
    expect(LiquidGlassDebug.lastInkCapture!.sourceSearches, greaterThan(0));

    await tester.pumpWidget(scene(sampleContent: true));
    final withContent = LiquidGlassDebug.lastCapture!.panes;
    expect(withContent.map((pane) => pane.wallpaper), [true, false]);
    expect(withContent.first.atlas, isNot(same(withContent.last.atlas)));
  });

  testWidgets('glass behind a fully clipped scroll branch resumes on entry', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget scene(double left) => _scene(
      LiquidGlassQuality.standard,
      Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned.fill(
            child: LiquidGlassColorField(child: ColoredBox(color: _red)),
          ),
          const Positioned.fill(child: ColoredBox(color: _green)),
          Positioned(
            left: left,
            top: 24,
            width: 80,
            height: 64,
            child: const ClipRect(child: LiquidGlass(style: _glass)),
          ),
        ],
      ),
    );

    await tester.pumpWidget(scene(-150));
    expect(LiquidGlassDebug.lastCapture!.panes, isEmpty);
    expect(await _pixel(tester, const Offset(50, 50)), _green);

    await tester.pumpWidget(scene(24));
    expect(LiquidGlassDebug.lastCapture!.panes, hasLength(1));
    expect(await _pixel(tester, const Offset(50, 50)), _red);
  });
}
