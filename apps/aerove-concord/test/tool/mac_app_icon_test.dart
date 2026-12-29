import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'macOS asset catalog contains the branded icon at every declared size',
    () async {
      const catalog = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
      final contents = jsonDecode(
        File('$catalog/Contents.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final images = (contents['images'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final sizes = <int>{};
      for (final image in images) {
        final filename = image['filename'] as String;
        final logicalSize = int.parse(
          (image['size'] as String).split('x').first,
        );
        final scale = int.parse((image['scale'] as String).replaceAll('x', ''));
        final size = logicalSize * scale;
        sizes.add(size);
        final codec = await ui.instantiateImageCodec(
          await File('$catalog/$filename').readAsBytes(),
        );
        final frame = await codec.getNextFrame();
        addTearDown(codec.dispose);
        addTearDown(frame.image.dispose);
        expect((frame.image.width, frame.image.height), (size, size));
        if (size == 1024) {
          final brand = await ui.instantiateImageCodec(
            await File('assets/images/icon.png').readAsBytes(),
          );
          addTearDown(brand.dispose);
          final brandFrame = await brand.getNextFrame();
          addTearDown(brandFrame.image.dispose);
          final pixels = (await frame.image.toByteData())!;
          final brandPixels = (await brandFrame.image.toByteData())!;
          expect(
            pixels.buffer.asUint8List(),
            orderedEquals(brandPixels.buffer.asUint8List()),
          );
        }
      }
      expect(sizes, {16, 32, 64, 128, 256, 512, 1024});
      final project = File('macos/Runner.xcodeproj/project.pbxproj')
          .readAsStringSync();
      expect(
        project,
        contains('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;'),
      );
    },
  );
}
