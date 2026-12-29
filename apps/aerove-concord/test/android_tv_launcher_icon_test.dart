import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aerove_concord/common/constant.dart';
import 'package:flutter_test/flutter_test.dart';

const _res = 'android/app/src/main/res';

String _resource(String name) => File('$_res/$name.xml').readAsStringSync();

String _androidAttribute(String source, String element, String attribute) {
  final tag = RegExp('<$element\\b[^>]*>').firstMatch(source)![0]!;
  return RegExp('android:$attribute="([^"]+)"').firstMatch(tag)![1]!;
}

Future<ui.Image> _image(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('launcher artwork provides every phone and TV density', () async {
    const sizes = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };
    for (final MapEntry(key: density, value: size) in sizes.entries) {
      final paths = {
        'mipmap-$density/ic_launcher': size,
        'mipmap-$density/ic_launcher_round': size,
        'mipmap-television-$density/ic_launcher': size * 5 ~/ 3,
      };
      for (final MapEntry(key: path, value: width) in paths.entries) {
        final image = await _image('$_res/$path.png');
        addTearDown(image.dispose);
        expect((image.width, image.height), (width, width), reason: path);
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        expect(rgba.getUint8(3), 0, reason: path);
      }
    }
    final banner = await _image('$_res/mipmap-xhdpi/ic_banner.png');
    addTearDown(banner.dispose);
    expect((banner.width, banner.height), (320, 180));
  });

  test('all adaptive icons point to the inset AEROVE ribbon', () async {
    for (final MapEntry(key: path, value: foreground) in {
      'mipmap-anydpi-v26/ic_launcher': 'ic_launcher_foreground',
      'mipmap-anydpi-v26/ic_launcher_round': 'ic_launcher_foreground',
      'mipmap-television-anydpi-v26/ic_launcher': 'ic_launcher_foreground_tv',
    }.entries) {
      final adaptive = _resource(path);
      expect(
        _androidAttribute(adaptive, 'background', 'drawable'),
        '@color/ic_launcher_background',
      );
      expect(
        _androidAttribute(adaptive, 'foreground', 'drawable'),
        '@drawable/$foreground',
      );
      expect(
        _androidAttribute(adaptive, 'monochrome', 'drawable'),
        '@drawable/ic_launcher_monochrome',
      );
      final vector = _resource('drawable/$foreground');
      for (final edge in ['Left', 'Top', 'Right', 'Bottom']) {
        expect(_androidAttribute(vector, 'inset', 'inset$edge'), '16.666667%');
      }
      expect(
        _androidAttribute(vector, 'bitmap', 'src'),
        '@drawable/aerove_ribbon',
      );
    }

    final image = await _image('$_res/drawable-nodpi/aerove_ribbon.png');
    addTearDown(image.dispose);
    expect((image.width, image.height), (1024, 1024));
    final pixels = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    var radiusSquared = 0.0;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        if (pixels.getUint8((y * image.width + x) * 4 + 3) < 16) continue;
        final dx = ((x + 0.5 - image.width / 2).abs() + 0.5) * 72 / image.width;
        final dy =
            ((y + 0.5 - image.height / 2).abs() + 0.5) * 72 / image.height;
        radiusSquared = math.max(radiusSquared, dx * dx + dy * dy);
      }
    }
    expect(math.sqrt(radiusSquared), inInclusiveRange(30.0, 33.0));
  });

  test('light and dark launches use the same full-window brand treatment', () {
    expect(
      _resource('values/ic_launcher_background'),
      contains('<color name="ic_launcher_background">#0E1115</color>'),
    );
    expect(
      _resource('values/colors'),
      contains(
        '<color name="launch_background">@color/ic_launcher_background</color>',
      ),
    );
    final legacy = _resource('drawable/launch_background');
    expect(legacy, contains('android:drawable="@color/launch_background"'));
    expect(legacy, contains('android:gravity="center"'));
    expect(legacy, contains('android:src="@drawable/aerove_ribbon"'));
    for (final variant in [
      'values',
      'values-night',
      'values-v27',
      'values-night-v27',
    ]) {
      final launch = RegExp(r'<style name="LaunchTheme"[^>]*>[\s\S]*?</style>')
          .firstMatch(_resource('$variant/styles'))![0]!;
      expect(
        launch,
        contains('>@drawable/launch_background</item>'),
        reason: variant,
      );
      for (final bar in ['statusBarColor', 'navigationBarColor']) {
        expect(
          launch,
          contains('name="android:$bar">@color/launch_background</item>'),
        );
      }
      for (final bar in ['Status', 'Navigation']) {
        expect(launch, contains('android:windowLight${bar}Bar"'));
        expect(
          launch,
          isNot(contains('android:windowLight${bar}Bar">true</item>')),
        );
      }
      if (variant.endsWith('-v27')) {
        expect(
          launch,
          contains(
            'name="android:windowSplashScreenBackground" tools:targetApi="s">@color/launch_background</item>',
          ),
        );
        expect(
          launch,
          contains(
            'name="android:windowSplashScreenAnimatedIcon" tools:targetApi="s">@drawable/ic_launcher_foreground</item>',
          ),
        );
      }
    }
  });

  test('launcher shortcuts sit on the default primary color', () {
    final color = RegExp(
      r'<color name="shortcut_background">#([0-9A-F]{6})</color>',
    ).firstMatch(_resource('values/colors'))![1]!;
    expect(int.parse('FF$color', radix: 16), defaultPrimaryColor);
    for (final action in ['start', 'stop', 'toggle']) {
      final circle = RegExp(r'<path\b[^>]*>')
          .firstMatch(_resource('drawable/ic_shortcut_$action'))![0]!;
      expect(
        _androidAttribute(circle, 'path', 'fillColor'),
        '@color/shortcut_background',
        reason: action,
      );
    }
  });
}
