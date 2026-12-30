import 'dart:async';
import 'dart:io';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/core/core.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/action.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/core.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';

Future<ProviderContainer> _pumpGeoResourceAction(
  WidgetTester tester,
  CoreController core,
) async {
  final container = ProviderContainer(
    overrides: [coreHandlerProvider.overrideWithValue(core)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: HostApp(
        navigatorKey: globalState.navigatorKey,
        builder: (context, child) {
          globalState.measure = Measure.of(context, 1);
          return BannerHost(stacked: false, topInset: 0, child: child!);
        },
        home: const SizedBox(),
      ),
    ),
  );
  return container;
}

void main() {
  testWidgets(
    'a rejected config gets one Geo-only patch before manual updates',
    (tester) async {
      final mocks = coreMocks();
      registerFallbackValue(const ConfigPatch());
      when(
        () =>
            mocks.api.patchConfig(any(), generation: any(named: 'generation')),
      ).thenAnswer((_) async => 1);
      when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
      when(() => mocks.api.updateGeo('ASN')).thenAnswer((_) async {});
      final container = await _pumpGeoResourceAction(tester, mocks.controller);
      final sync = container.read(coreStateSyncProvider);
      sync
        ..applyEnded(null, outcome: ApplyOutcome.rejected)
        ..reset();
      expect(sync.hasPendingPatch, isFalse);
      final action = container.read(geoResourceActionProvider.notifier);

      await action.updateGeoResource(GeoResource.MMDB, announceSuccess: false);
      await action.updateGeoResource(GeoResource.ASN, announceSuccess: false);

      final sent =
          verifyInOrder([
                () => mocks.api.patchConfig(
                  captureAny(),
                  generation: any(named: 'generation'),
                ),
                () => mocks.api.updateGeo('MMDB'),
                () => mocks.api.updateGeo('ASN'),
              ]).first.captured.single
              as ConfigPatch;
      expect(sent.toJson(), {'geoxUrl': defaultGeoXUrl.raw});
      verifyNever(
        () =>
            mocks.api.patchConfig(any(), generation: any(named: 'generation')),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a manual update waits for the new Geo source to be applied', (
    tester,
  ) async {
    final mocks = coreMocks();
    final applied = Completer<int>();
    const url = 'https://example.com/custom.mmdb';
    registerFallbackValue(const ConfigPatch());
    when(
      () => mocks.api.patchConfig(any(), generation: any(named: 'generation')),
    ).thenAnswer((_) => applied.future);
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    addTearDown(container.listen(patchClashConfigProvider, (_, _) {}).close);
    final action = container.read(geoResourceActionProvider.notifier);
    action.updateGeoResourceUrl(GeoResource.MMDB, url);
    await container.read(setupActionProvider.notifier).updateConfigDebounce();

    final update = action.updateGeoResource(GeoResource.MMDB);
    await tester.pump();
    final patch =
        verify(
              () => mocks.api.patchConfig(
                captureAny(),
                generation: any(named: 'generation'),
              ),
            ).captured.single
            as ConfigPatch;
    expect(patch.geoxUrl?['mmdb'], url);
    verifyNever(() => mocks.api.updateGeo('MMDB'));

    applied.complete(1);
    await update;
    verify(() => mocks.api.updateGeo('MMDB')).called(1);
    await tester.pump(const Duration(seconds: 1));
    verifyNever(
      () => mocks.api.patchConfig(any(), generation: any(named: 'generation')),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('startup requests only a missing preferred file once', () async {
    final home = await Directory.systemTemp.createTemp('geo-bootstrap-');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    final ip = File('${home.path}/Country.MMDB');
    await ip.writeAsString('local IP cache');

    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('ASN')).thenAnswer((_) async {});
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    addTearDown(container.listen(patchClashConfigProvider, (_, _) {}).close);
    final config = container.read(patchClashConfigProvider.notifier);
    config.update((settings) => settings.copyWith(geoAutoUpdate: false));
    final action = container.read(geoResourceActionProvider.notifier);
    await action.updateMissingDefaultFiles();
    verifyNever(() => mocks.api.updateGeo(any()));

    config.update((settings) => settings.copyWith(geoAutoUpdate: true));
    await Future.wait([
      action.updateMissingDefaultFiles(),
      action.updateMissingDefaultFiles(),
    ]);
    await action.updateMissingDefaultFiles();

    verify(() => mocks.api.updateGeo('ASN')).called(1);
    verifyNever(() => mocks.api.updateGeo('MMDB'));
    verifyNever(() => mocks.api.updateGeo('GEOSITE'));
    expect(await ip.readAsString(), 'local IP cache');
  });

  test('startup does not prefetch a user-selected Geo URL', () async {
    final home = await Directory.systemTemp.createTemp('geo-custom-');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);

    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    addTearDown(container.listen(patchClashConfigProvider, (_, _) {}).close);
    final action = container.read(geoResourceActionProvider.notifier);
    action.updateGeoResourceUrl(
      GeoResource.ASN,
      'https://example.com/asn.mmdb',
    );

    await action.updateMissingDefaultFiles();

    verify(() => mocks.api.updateGeo('MMDB')).called(1);
    verifyNever(() => mocks.api.updateGeo('ASN'));
  });

  testWidgets('passive updates change progress without surfacing messages', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;
    final subscription = container.listen<bool>(
      isUpdatingProvider(key),
      (_, _) {},
    );
    addTearDown(subscription.close);

    action.handleCoreUpdate('MMDB', ResourcePhase.updating, '');

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.failed, 'background failure');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(find.text('background failure'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a manually skipped update is shown as info', (tester) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.unchanged, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(
      find.text(currentAppLocalizations.geoSkipped(GeoResource.MMDB.name)),
      findsOneWidget,
    );
    expect(find.byGlyph(AppGlyphs.checkCircle), findsNothing);
    expect(find.byGlyph(AppGlyphs.error), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a manual update cut short by a newer config shows nothing', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    action.handleCoreUpdate('MMDB', ResourcePhase.failed, resourceSuperseded);
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(find.text(resourceSuperseded), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a rejected manual request clears progress', (tester) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer(
      (_) async => throw const CoreMethodException(
        code: 'rejected',
        message: 'unknown geo resource',
      ),
    );
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await expectLater(
      action.updateGeoResource(GeoResource.MMDB),
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.message,
          'message',
          'unknown geo resource',
        ),
      ),
    );

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a repeated manual request stays one operation', (tester) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    action.handleCoreUpdate('MMDB', ResourcePhase.updating, '');
    await action.updateGeoResource(GeoResource.MMDB);

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a request the Core turns down leaves a running update be', (
    tester,
  ) async {
    final mocks = coreMocks();
    var requests = 0;
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {
      if (requests++ > 0) {
        throw const CoreMethodException(
          code: 'rejected',
          message: 'geo update already in progress',
        );
      }
    });
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    await expectLater(
      action.updateGeoResource(GeoResource.MMDB, announceSuccess: false),
      throwsA(isA<CoreMethodException>()),
    );

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a core disconnect drops the pending geo operation', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);

    expect(container.read(isUpdatingProvider(key)), isTrue);

    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the stale sweep preserves late manual completion', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    container.read(updatingActionProvider.notifier);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    await tester.pump(updatingStaleTimeout + updatingSweepInterval);

    expect(container.read(isUpdatingProvider(key)), isFalse);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a manual update failure is surfaced as an error', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);

    await action.updateGeoResource(GeoResource.MMDB);
    action.handleCoreUpdate('MMDB', ResourcePhase.failed, 'download failed');
    await tester.pump();

    expect(find.text('download failed'), findsOneWidget);
    final banner = find
        .ancestor(
          of: find.text('download failed'),
          matching: find.byType(Surface),
        )
        .first;
    expect(
      tester.widget<Surface>(banner).color,
      Theme.of(tester.element(banner)).colorScheme.errorContainer,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an update that announces no success still reports failure', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo(any())).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB, announceSuccess: false);
    await action.updateGeoResource(GeoResource.ASN, announceSuccess: false);
    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    action.handleCoreUpdate('ASN', ResourcePhase.failed, 'download failed');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsNothing,
    );
    expect(find.text('download failed'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('leaving the connected Core clears manual feedback', (
    tester,
  ) async {
    final mocks = coreMocks();
    when(() => mocks.api.updateGeo('MMDB')).thenAnswer((_) async {});
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    final action = container.read(geoResourceActionProvider.notifier);

    await action.updateGeoResource(GeoResource.MMDB);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
