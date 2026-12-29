import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:test/test.dart';

import '../../tool/src/package/context.dart';
import '../../tool/src/package/linux.dart';

PackageContext _linuxContext({required bool preview}) => PackageContext(
  root: Directory.current.path,
  os: ReleaseOs.linux,
  arch: ReleaseArch.amd64,
  version: preview ? '0.2.1-pre.2.2026123001' : '0.2.0',
  channel: preview ? 'pre' : 'stable',
  commit: '0' * 40,
  pubspecVersion: preview ? '0.2.1-pre.2+2026123001' : '0.2.0+2026122902',
  description: 'AEROVE',
  outputDirectory: 'dist',
  desktopPreview: preview,
);

void main() {
  group('Linux packaging teardown', () {
    for (final (channel, name) in [
      ('stable', 'aerove-concord'),
      ('preview', 'aerove-concord-preview'),
    ]) {
      final context = _linuxContext(preview: channel == 'preview');
      final unit = '$name-helper.service';
      final cleanup = [
        'systemctl disable --now $unit >/dev/null 2>&1 || true',
        'rm -f /etc/systemd/system/$unit',
        'systemctl daemon-reload >/dev/null 2>&1 || true',
      ];

      test('$channel deb cleans up its own Helper after remove or purge', () {
        final files = debFiles(context, context.makeConfig('deb'));
        expect(files['DEBIAN/postrm']!.split('\n'), [
          '#!/usr/bin/env sh',
          'set -e',
          r'case "${1:-}" in remove|purge) ;; *) exit 0 ;; esac',
          'rm -f /usr/bin/$name',
          ...cleanup,
          'exit 0',
        ]);
      });

      test('$channel rpm cleans up its own Helper after final uninstall', () {
        final spec = rpmSpec(context, context.makeConfig('rpm'));
        final postun = spec.split('\n%postun\n')[1].split('\n%files\n').first;
        expect(postun.trimRight().split('\n'), [
          'update-mime-database %{_datadir}/mime &> /dev/null || :',
          r'[ "$1" = 0 ] || exit 0',
          ...cleanup,
        ]);
      });

      test('$channel rpm keeps the Core bytes the Helper was built against', () {
        final spec = rpmSpec(context, context.makeConfig('rpm'));
        expect(
          spec,
          startsWith(
            '%global debug_package %{nil}\n%global __os_install_post %{nil}\n',
          ),
        );
      });
    }
  });
}
