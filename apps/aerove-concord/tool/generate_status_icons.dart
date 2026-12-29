import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'src/icons/ico.dart';

const sourceDir = 'assets_source/images/icon';
const pngOutputDir = 'assets/images/tray/unix';
const icoOutputDir = 'assets/images/tray/windows';
const macosOutputDir = 'assets/images/tray/macos';
const statusIconNames = ['status_1', 'status_2', 'status_3', 'status_4'];
const macosStatusIconSources = {
  'status_1': '$sourceDir/glyph.svg',
  'status_4': '$sourceDir/status_4.svg',
};
const trayBaseSize = 18;
const trayScales = [1, 2, 3, 4];

Future<void> main(List<String> args) async {
  final rsvgConvert = await _findExecutable('rsvg-convert');
  if (rsvgConvert == null) {
    stderr.writeln(
      'rsvg-convert is required. Install librsvg before generating icons.',
    );
    exitCode = 1;
    return;
  }

  await Directory(icoOutputDir).create(recursive: true);
  final tempDir = await Directory.systemTemp.createTemp('status_icons_');
  final renderer = _Renderer(rsvgConvert, tempDir);
  try {
    if (args.contains('--app-icons')) await _writeAppIcons(renderer);
    for (final name in statusIconNames) {
      final source = File('$sourceDir/$name.svg');
      if (!source.existsSync()) {
        stderr.writeln('Missing source SVG: ${source.path}');
        exitCode = 1;
        return;
      }
      await _writeTrayVariants(renderer, source, name, pngOutputDir);
      await _writeIco(
        renderer,
        source,
        File('$icoOutputDir/$name.ico'),
        sizes: trayIcoSizes,
      );
    }
    for (final MapEntry(key: name, value: path)
        in macosStatusIconSources.entries) {
      final source = File(path);
      if (!source.existsSync()) {
        stderr.writeln('Missing source SVG: ${source.path}');
        exitCode = 1;
        return;
      }
      await _writeTrayVariants(
        renderer,
        await renderer.monochrome(source),
        name,
        macosOutputDir,
      );
    }
  } finally {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  }
}

Future<void> _writeAppIcons(_Renderer renderer) async {
  const res = 'android/app/src/main/res';
  const mac = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
  const densities = {
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
  };
  final tile = File('assets/images/icon.png');
  final framed = await renderer.wrapRaster(tile);
  final round = await renderer.wrapRaster(
    File('$sourceDir/aerove-icon-tile.png'),
    round: true,
  );
  final ribbon = await renderer.wrapRaster(
    File('$sourceDir/aerove-ribbon.png'),
  );
  final output = {
    'site/icon.png': 180,
    'android/app/src/main/ic_launcher-playstore.png': 512,
    for (final size in [16, 32, 64, 128, 256, 512])
      '$mac/app_icon_$size.png': size,
    for (final MapEntry(key: density, :value) in densities.entries) ...{
      '$res/mipmap-$density/ic_launcher.png': value,
      '$res/mipmap-television-$density/ic_launcher.png': value * 5 ~/ 3,
    },
  };
  for (final MapEntry(key: path, value: size) in output.entries) {
    await File(path).writeAsBytes(await renderer.render(framed, size));
  }
  for (final MapEntry(key: density, value: size) in densities.entries) {
    await File('$res/mipmap-$density/ic_launcher_round.png')
        .writeAsBytes(await renderer.render(round, size));
  }
  await tile.copy('$mac/app_icon_1024.png');
  await File('$res/drawable-nodpi/aerove_ribbon.png')
      .writeAsBytes(await renderer.render(ribbon, 1024));
  final icon = File('assets/images/icon.ico');
  await _writeIco(renderer, framed, icon, sizes: icoSizes);
  await icon.copy('windows/runner/resources/app_icon.ico');
}

Future<void> _writeTrayVariants(
  _Renderer renderer,
  File source,
  String name,
  String outputDir,
) async {
  for (final scale in trayScales) {
    final directory = scale == 1 ? outputDir : '$outputDir/$scale.0x';
    await Directory(directory).create(recursive: true);
    final output = File('$directory/$name.png');
    await output.writeAsBytes(
      await renderer.render(source, trayBaseSize * scale),
    );
    stdout.writeln('Generated ${output.path}');
  }
}

Future<void> _writeIco(
  _Renderer renderer,
  File source,
  File output, {
  required List<int> sizes,
}) async {
  final entries = [
    for (final size in sizes)
      IcoEntry(size: size, png: await renderer.render(source, size)),
  ];
  await output.parent.create(recursive: true);
  await output.writeAsBytes(buildIco(entries));
  stdout.writeln('Generated ${output.path}');
}

Future<String?> _findExecutable(String executable) async {
  final result = await Process.run('which', [executable]);
  if (result.exitCode != 0) {
    return null;
  }
  return (result.stdout as String).trim();
}

class _Renderer {
  _Renderer(this.rsvgConvert, this.tempDir);

  final String rsvgConvert;
  final Directory tempDir;
  int _sequence = 0;

  Future<File> wrapRaster(File source, {bool round = false}) async {
    final encoded = base64Encode(await source.readAsBytes());
    final file = File('${tempDir.path}/${_sequence++}-raster.svg');
    return file.writeAsString('''
<svg xmlns="http://www.w3.org/2000/svg"
    xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1 1">
  <clipPath id="circle"><circle cx=".5" cy=".5" r=".5"/></clipPath>
  <image ${round ? 'clip-path="url(#circle)"' : ''} width="1" height="1"
      xlink:href="data:image/png;base64,$encoded"/>
</svg>
''');
  }

  Future<Uint8List> render(File source, int size) async {
    final output = File('${tempDir.path}/${_sequence++}-$size.png');
    final result = await Process.run(rsvgConvert, [
      '-w',
      '$size',
      '-h',
      '$size',
      '-o',
      output.path,
      source.path,
    ]);
    if (result.exitCode != 0) {
      stderr
        ..writeln('Failed to render ${source.path} at ${size}px')
        ..writeln(result.stderr);
      exit(result.exitCode);
    }
    return output.readAsBytes();
  }

  Future<File> monochrome(File source) async {
    final copy = File('${tempDir.path}/mono-${_basename(source)}');
    final document = XmlDocument.parse(await source.readAsString());
    document.descendantElements
        .where((element) => element.getAttribute('id') == 'lights')
        .toList()
        .forEach((lights) => lights.remove());
    for (final element in document.descendantElements) {
      for (final paint in element.attributes) {
        if (const {'fill', 'stroke'}.contains(paint.name.local) &&
            paint.value != 'none') {
          paint.value = '#000000';
        }
      }
    }
    await copy.writeAsString(document.toXmlString());
    return copy;
  }

  String _basename(File file) => file.uri.pathSegments.last;
}
