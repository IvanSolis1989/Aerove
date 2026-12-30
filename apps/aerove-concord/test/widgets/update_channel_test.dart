import 'dart:async';
import 'dart:typed_data';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/common/release_asset.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/action.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/release_response.dart';
import 'update_dialog_test.dart' show pumpApp, tapCancel;

class _ReleaseList implements HttpClientAdapter {
  _ReleaseList({this.first});

  final Future<void>? first;
  int reads = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final call = ++reads;
    if (call == 1) await first;
    return concordReleaseListResponse({
      'tag_name': call == 1 ? 'concord-v0.2.1' : 'concord-v0.3.0-pre.1',
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  void installed(String applicationId) {
    globalState.packageInfo = PackageInfo(
      appName: 'AEROVE',
      packageName: applicationId,
      version: '0.2.0',
      buildNumber: '2026122902',
    );
  }

  void serve(_ReleaseList releases) {
    final original = request.dio.httpClientAdapter;
    request.dio.httpClientAdapter = releases;
    addTearDown(() => request.dio.httpClientAdapter = original);
  }

  testWidgets('a channel change coalesces with the active release check', (
    tester,
  ) async {
    installed(packageName);
    final container = await pumpApp(tester);
    final action = container.read(updateActionProvider.notifier);
    final settings = container.read(appSettingProvider.notifier);
    final first = Completer<void>();
    final releases = _ReleaseList(first: first.future);
    serve(releases);

    final original = action.checkUpdate();
    expect(container.read(appUpdateStateProvider), isA<UpdateChecking>());
    settings.update(
      (state) => state.copyWith(updateChannel: UpdateChannel.pre),
    );
    settings.update(
      (state) => state.copyWith(updateChannel: UpdateChannel.stable),
    );
    settings.update(
      (state) => state.copyWith(updateChannel: UpdateChannel.pre),
    );
    await tester.pump();
    expect(releases.reads, lessThanOrEqualTo(1));
    first.complete();
    await tester.pumpAndSettle();
    await original;
    expect(releases.reads, 2);
    expect(find.textContaining('concord-v0.3.0-pre.1'), findsOneWidget);
    expect(find.textContaining('concord-v0.2.1'), findsNothing);
    await tapCancel(tester);
  });

  testWidgets('development APK checks manually through the release page', (
    tester,
  ) async {
    installed('$packageName.dev');
    final container = await pumpApp(tester);
    final originalAsset = resolveSelfUpdateAsset;
    final originalLauncher = launchReleasePage;
    final pages = <Uri>[];
    resolveSelfUpdateAsset = () => (
      os: ReleaseOs.android,
      arch: ReleaseArch.arm64,
      form: null,
      extension: 'apk',
    );
    launchReleasePage = (page) async {
      pages.add(page);
      return true;
    };
    addTearDown(() {
      resolveSelfUpdateAsset = originalAsset;
      launchReleasePage = originalLauncher;
    });
    final action = container.read(updateActionProvider.notifier);
    final releases = _ReleaseList();
    serve(releases);

    await action.checkUpdate();
    expect(releases.reads, 0);
    final manual = action.checkUpdate(user: true);
    await tester.pumpAndSettle();
    expect(releases.reads, 1);
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    await manual;
    expect(pages.single.path, '/$repository/releases/tag/concord-v0.2.1');
  });
}
