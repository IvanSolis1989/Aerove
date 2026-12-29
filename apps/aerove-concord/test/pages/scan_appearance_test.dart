import 'dart:async';

import 'package:aerove_concord/common/app_localizations.dart';
import 'package:aerove_concord/pages/scan.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/widgets/appearance.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

class _ScannerPlatform extends MobileScannerPlatform {
  final ready = Completer<void>();
  var startCalls = 0;
  var previewBuilds = 0;

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() {
    previewBuilds++;
    return const ColoredBox(color: Color(0xFF336699));
  }

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    startCalls++;
    await ready.future;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(390, 844),
    );
  }

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  Future<BuildContext> mountAurora(
    WidgetTester tester, {
    bool nested = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    late BuildContext opener;
    final page = Builder(
      builder: (context) {
        opener = context;
        return const SizedBox.expand();
      },
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PrismApp(
          localizationsDelegates: const [
            appLocalizationsDelegate,
            AppUiLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (context, child) => wrapViewScopes(context, child!),
          surfaceBuilder: (child) => AeroApplicationSurface(child: child),
          onGenerateRoute: (settings) => HomeRoute<void>(
            settings: settings,
            builder: (_) => nested
                ? Align(
                    child: SizedBox(
                      width: 230,
                      height: 320,
                      child: Navigator(
                        onGenerateRoute: (_) =>
                            HostPageRoute<void>(builder: (_) => page),
                      ),
                    ),
                  )
                : page,
          ),
        ),
      ),
    );
    container
        .read(themeSettingProvider.notifier)
        .update((value) => value.copyWith(auroraEnabled: true));
    await tester.pump();
    return opener;
  }

  _ScannerPlatform mockScanner() {
    final previous = MobileScannerPlatform.instance;
    final scanner = _ScannerPlatform();
    MobileScannerPlatform.instance = scanner;
    addTearDown(() => MobileScannerPlatform.instance = previous);
    return scanner;
  }

  bool sampling(WidgetTester tester) =>
      tester.widget<LiquidGlassHost>(find.byType(LiquidGlassHost)).enabled;

  Future<void> finishScannerArrival(WidgetTester tester) async {
    final page = tester.element(find.byType(ScanPage, skipOffstage: false));
    final transition = ModalRoute.of(page)!.animation!;
    // Prism defers the first tick until the first build has painted.
    for (var frame = 0; frame < 60 && !transition.isCompleted; frame++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(transition.status, AnimationStatus.completed);
    await tester.pump();
  }

  testWidgets('full-screen scanner stops Aurora until back navigation', (
    tester,
  ) async {
    final scanner = mockScanner();
    final opener = await mountAurora(tester);
    final wallpaper = find.byType(SeededAuroraWallpaper);
    final original = tester.element(wallpaper);
    final navigator = Navigator.of(opener);
    unawaited(BaseNavigator.push<void>(opener, const ScanPage()));
    await tester.pump();
    expect(sampling(tester), isTrue);

    await finishScannerArrival(tester);
    expect(scanner.startCalls, 1);
    expect(scanner.previewBuilds, 0);
    expect(sampling(tester), isFalse);
    expect(wallpaper, findsNothing);
    expect(TickerMode.valuesOf(original).enabled, isFalse);

    scanner.ready.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(scanner.previewBuilds, greaterThan(0));
    expect(sampling(tester), isFalse);

    navigator.didStartUserGesture();
    await tester.pump();
    expect(sampling(tester), isTrue);
    navigator.didStopUserGesture();
    await tester.pump();
    expect(sampling(tester), isFalse);

    await tester.tap(find.byTooltip(currentAppLocalizations.close));
    await tester.pump();
    await tester.pump();
    expect(sampling(tester), isTrue);
    expect(tester.element(wallpaper), same(original));
    expect(TickerMode.valuesOf(original).enabled, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ScanPage), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a scanner in a partial navigator leaves Aurora visible', (
    tester,
  ) async {
    final scanner = mockScanner();
    scanner.ready.complete();
    final opener = await mountAurora(tester, nested: true);
    unawaited(BaseNavigator.push<void>(opener, const ScanPage()));
    await tester.pump();
    await finishScannerArrival(tester);
    expect(scanner.startCalls, 1);
    expect(find.byType(ScanPage), findsOneWidget);
    expect(sampling(tester), isTrue);
    expect(find.byType(SeededAuroraWallpaper), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
