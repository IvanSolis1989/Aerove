import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final path = Platform.environment['VISUAL_EVIDENCE_DIR'];
  if (path == null || path.isEmpty) {
    throw StateError('Set VISUAL_EVIDENCE_DIR to the host evidence directory');
  }
  final screenshots = Directory('$path/screenshots');
  final pages = Directory('$path/supplementary');
  await screenshots.create(recursive: true);
  await pages.create(recursive: true);
  final names = <String>{};
  await integrationDriver(
    onScreenshot: (name, bytes, [_]) async {
      final isDashboard = RegExp(
        r'^(none|standard|ultra)-(plain|aurora)-(light|dark)$',
      ).hasMatch(name);
      final isPage = RegExp(
        r'^(proxies|tools|profiles)-(standard|ultra)-aurora-dark$',
      ).hasMatch(name);
      if ((!isDashboard && !isPage) || !names.add(name)) {
        return false;
      }
      final directory = isDashboard ? screenshots : pages;
      await File('${directory.path}/$name.png').writeAsBytes(bytes);
      return true;
    },
    responseDataCallback: (data) async {
      await File('$path/frames.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(data?['dashboardFrames']),
      );
      await File('$path/page-frames.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(data?['pageFrames']),
      );
    },
    writeResponseOnFailure: true,
  );
}
