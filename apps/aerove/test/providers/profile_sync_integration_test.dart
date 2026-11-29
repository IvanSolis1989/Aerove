import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';

const _oldGroup = 'AEROVE-LAB-READBACK';
const _newGroup = 'AEROVE-LAB-READBACK-UPDATED';
const _sourcePath = '/test/profile.yaml';
const _deadline = Duration(seconds: 10);

String _yaml(String group) =>
    'proxies: []\n'
    'proxy-groups:\n'
    '  - name: $group\n'
    '    type: select\n'
    '    proxies: [DIRECT, REJECT]\n'
    'rules: ["MATCH,REJECT"]\n';

class _Core extends Mock implements CoreHandlerInterface {}

class _LoopbackHttp extends HttpOverrides {}

enum _Outcome { applied, notApplied, invalid }

class _ConfirmationBoundary extends SetupAction {
  final started = Completer<void>();
  final receipt = Completer<bool>();
  int calls = 0;
  bool activeAtRequest = false;
  bool requestedSilent = false;

  @override
  void build() {}

  @override
  Future<bool> applyProfileConfirmed({
    bool silence = false,
    bool force = false,
    bool Function()? isCurrent,
  }) async {
    calls++;
    requestedSilent = silence;
    activeAtRequest = isCurrent?.call() ?? false;
    if (!started.isCompleted) started.complete();
    final confirmed = await receipt.future;
    return confirmed && (isCurrent?.call() ?? false);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final outcome in _Outcome.values) {
    test(
      'URL profile Sync distinguishes durable source and apply: $outcome',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'profile-sync-test-',
        );
        addTearDown(() => root.delete(recursive: true));
        await useAppPaths(root);
        final previousDatabase = db.database;
        final database = db.Database(
          NativeDatabase(File(await appPath.databasePath)),
        );
        db.database = database;
        addTearDown(() async {
          await waitForDatabaseWrites();
          db.database = previousDatabase;
          await database.close();
        });
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        final requestedPaths = <String>[];
        var served = _yaml(_oldGroup);
        server.listen((request) async {
          requestedPaths.add('${request.method} ${request.uri}');
          if (request.method != 'GET' ||
              request.uri.toString() != _sourcePath) {
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.headers.contentType = ContentType.text;
            request.response.headers.set(
              HttpHeaders.cacheControlHeader,
              'no-store',
            );
            request.response.write(served);
          }
          await request.response.close();
        });

        final profile = Profile.normal(
          label: 'Local Sync fixture',
          url: 'http://127.0.0.1:${server.port}$_sourcePath',
        ).copyWith(lastUpdateDate: DateTime.utc(2020));
        await database.profiles.put(profile.toCompanion());
        final raw = await profile.file;
        await raw.writeAsString(served);

        final validated = <String>[];
        final validating = Completer<void>();
        final validation = Completer<String>();
        final core = _Core();
        when(() => core.convertProxies(any())).thenAnswer((_) async => []);
        when(() => core.validateConfig(any())).thenAnswer((invocation) async {
          final path = invocation.positionalArguments.single as String;
          validated.add(await File(path).readAsString());
          if (!validating.isCompleted) validating.complete();
          return validation.future;
        });
        final boundary = _ConfirmationBoundary();
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            setupActionProvider.overrideWith(() => boundary),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        globalState.packageInfo = PackageInfo(
          appName: 'Aerove',
          packageName: 'com.follow.clash',
          version: '0.0.0',
          buildNumber: '1',
        );
        container.listen(profilesProvider, (_, _) {});
        await container.read(profilesStreamProvider.future);
        final before = (await database.profilesDao.get(profile.id))!;

        served = _yaml(_newGroup);
        var completed = false;
        Object? earlyError;
        StackTrace? earlyStack;
        final result =
            HttpOverrides.runWithHttpOverrides(
              () => container
                  .read(profilesActionProvider.notifier)
                  .updateProfile(before, showLoading: true),
              _LoopbackHttp(),
            ).then<Object?>(
              (_) {
                completed = true;
                return null;
              },
              onError: (Object error, StackTrace stack) {
                earlyError = error;
                earlyStack = stack;
                completed = true;
                return error;
              },
            );
        try {
          await Future.any([validating.future, result]).timeout(_deadline);
          expect(
            validating.isCompleted,
            isTrue,
            reason: '$earlyError\n$earlyStack',
          );
          expect(requestedPaths, ['GET $_sourcePath']);
          expect(
            container.read(isUpdatingProvider(before.updatingKey)),
            isTrue,
          );
          expect(validated, [_yaml(_newGroup)]);
          expect(await raw.readAsString(), _yaml(_oldGroup));
          expect(await database.profilesDao.get(profile.id), before);
          expect(boundary.calls, 0);

          if (outcome == _Outcome.invalid) {
            validation.complete('fixture validation rejected');
            final error = await result.timeout(_deadline);
            expect(error, isA<MessageException>());
            expect(error.toString(), 'fixture validation rejected');
            expect(boundary.calls, 0);
            expect(await raw.readAsString(), _yaml(_oldGroup));
            expect(await database.profilesDao.get(profile.id), before);
            return;
          }

          validation.complete('');
          await Future.any([boundary.started.future, result])
              .timeout(_deadline);
          expect(
            boundary.started.isCompleted,
            isTrue,
            reason: '$earlyError\n$earlyStack',
          );
          expect(boundary.calls, 1);
          expect(boundary.activeAtRequest, isTrue);
          expect(boundary.requestedSilent, isTrue);
          expect(completed, isFalse);
          expect(
            container.read(isUpdatingProvider(before.updatingKey)),
            isTrue,
          );
          expect(await raw.readAsString(), _yaml(_newGroup));
          final stored = (await database.profilesDao.get(profile.id))!;
          expect(stored.id, before.id);
          expect(stored.url, before.url);
          expect(
            stored.lastUpdateDate!.isAfter(before.lastUpdateDate!),
            isTrue,
          );
          expect(container.read(profilesProvider).single, stored);

          boundary.receipt.complete(outcome == _Outcome.applied);
          final error = await result.timeout(_deadline);
          if (outcome == _Outcome.applied) {
            expect(error, isNull);
          } else {
            expect(error, isA<SourceSavedNotAppliedException>());
          }
          expect(await raw.readAsString(), _yaml(_newGroup));
          expect(await database.profilesDao.get(profile.id), stored);
        } finally {
          if (!validation.isCompleted) validation.complete('test stopped');
          if (!boundary.receipt.isCompleted) boundary.receipt.complete(false);
          await result.timeout(_deadline);
          expect(
            container.read(isUpdatingProvider(before.updatingKey)),
            isFalse,
          );
        }
      },
    );
  }
}
