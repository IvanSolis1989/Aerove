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
  final interactions = Directory('$path/interactions');
  final controls = Directory('$path/interaction-controls');
  final appearance = Directory('$path/appearance');
  final headerTransitions = Directory('$path/header-transitions');
  await screenshots.create(recursive: true);
  await pages.create(recursive: true);
  await interactions.create(recursive: true);
  await controls.create(recursive: true);
  await appearance.create(recursive: true);
  await headerTransitions.create(recursive: true);
  final names = <String>{};
  await integrationDriver(
    onScreenshot: (name, bytes, [_]) async {
      final isDashboard = RegExp(
        r'^(none|standard|ultra)-(plain|aurora)-(light|dark)$',
      ).hasMatch(name);
      final isPage = RegExp(
        r'^(proxies|tools|profiles)-(standard|ultra)-aurora-dark$',
      ).hasMatch(name);
      final isInteraction = RegExp(
        r'^(press-dashboard-edit|scroll-proxies|scroll-tools)-(none|standard|ultra)-aurora-dark$',
      ).hasMatch(name);
      final isControl = RegExp(
        r'^idle-dashboard-edit-(none|standard|ultra)-aurora-dark$',
      ).hasMatch(name);
      final isAppearance = RegExp(
        r'^appearance-((profiles-empty|theme-preview|theme-controls|classic-picker)-(light|dark)-(red|blue)|dock-(standard|ultra)-aurora-(light|dark)-(before|after))$',
      ).hasMatch(name);
      final isHeaderTransition = RegExp(
        r'^header-(standard|ultra)-(uncovered|unfiltered|masked|exiting|dashboard|entering|returned)$',
      ).hasMatch(name);
      if ((!isDashboard &&
              !isPage &&
              !isInteraction &&
              !isControl &&
              !isAppearance &&
              !isHeaderTransition) ||
          !names.add(name)) {
        return false;
      }
      final directory = isDashboard
          ? screenshots
          : isPage
          ? pages
          : isInteraction
          ? interactions
          : isAppearance
          ? appearance
          : isHeaderTransition
          ? headerTransitions
          : controls;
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
      await File('$path/interaction-frames.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(data?['interactionFrames']),
      );
      await File('$path/appearance-frames.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(data?['appearanceFrames']),
      );
      await File('$path/header-transition-frames.json').writeAsString(
        const JsonEncoder.withIndent(
          '  ',
        ).convert(data?['headerTransitionFrames']),
      );
      await File('$path/performance.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(data?['performance']),
      );
    },
    writeResponseOnFailure: true,
  );
}
