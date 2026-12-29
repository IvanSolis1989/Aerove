import 'dart:io';

import 'package:aerove_concord/common/mitm_trust.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

const _pem = '-----BEGIN CERTIFICATE-----\nAQID\n-----END CERTIFICATE-----\n';

final _ca = MitmCertificate(
  pem: _pem,
  fingerprint: '',
  subject: 'Isolated fixture',
  notBefore: DateTime.utc(2026),
  notAfter: DateTime.utc(2027),
);

void main() {
  late Directory root;
  late LinuxMitmTrustStore store;
  late List<List<String>> browser;
  late List<List<String>> elevated;
  late String? entry;

  setUp(() {
    final fixtures = Directory('.dart_tool')..createSync(recursive: true);
    root = fixtures.createTempSync('preview_mitm_test_');
    final bin = relative(join(root.path, 'bin'));
    final home = join(root.path, 'home');
    File(join(bin, 'certutil')).createSync(recursive: true);
    File(join(home, '.pki', 'nssdb', 'cert9.db')).createSync(recursive: true);
    browser = [];
    elevated = [];
    entry = null;
    store = LinuxMitmTrustStore(
      home: home,
      searchPath: bin,
      preview: true,
      run: (_, args) async {
        browser.add(args);
        if (args.contains('-A')) entry = _pem;
        if (args.contains('-D')) entry = null;
        return ProcessResult(
          0,
          args.contains('-L') && entry == null ? 1 : 0,
          entry ?? '',
          '',
        );
      },
      elevate: (args) async {
        elevated.add(args);
        return true;
      },
      writeTemp: (pem) async {
        final temporary = root.createTempSync('pem_');
        final file = await File(
          join(temporary.path, 'cert.pem'),
        ).writeAsString(pem);
        return file.path;
      },
      readFile: (path) async =>
          path == LinuxMitmTrustStore.bundles.first ? _pem : null,
      listDirectory: (_) async => const [],
    );
  });

  tearDown(() => root.deleteSync(recursive: true));

  test(
    'preview trust changes only its own anchor and browser nickname',
    () async {
      expect(await store.install(_ca), MitmInstallOutcome.installed);
      expect(await store.install(_ca), MitmInstallOutcome.installed);
      expect(browser.where((args) => args.contains('-A')), hasLength(1));
      expect(browser.where((args) => args.contains('-M')), hasLength(1));
      expect(browser.where((args) => args.contains('-D')), isEmpty);

      expect(await store.remove(_ca), MitmRemoveOutcome.removed);
      expect(elevated.map((args) => args[4]), ['install', 'install', 'remove']);
      expect(
        elevated.map((args) => args[2]),
        everyElement(
          allOf(
            contains('name=flclash-preview-mitm-ca.crt'),
            contains(r'cmp -s "$2" "$anchor"'),
          ),
        ),
      );
      expect(
        browser,
        everyElement(
          allOf(
            contains(LinuxMitmTrustStore.previewNickname),
            isNot(contains(LinuxMitmTrustStore.nickname)),
          ),
        ),
      );
    },
  );

  test('a different certificate prevents preview trust changes', () async {
    entry = 'different certificate';
    await expectLater(store.install(_ca), throwsStateError);
    expect(elevated, isEmpty);
    expect(browser.single, contains('-L'));
  });
}
