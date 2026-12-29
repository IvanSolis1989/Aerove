import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:test/test.dart';

import '../../tool/src/package/context.dart';
import '../../tool/src/package/linux.dart';
import '../../tool/src/package/steps.dart';

PackageContext _linux({
  bool preview = false,
  ReleaseArch arch = ReleaseArch.amd64,
}) => PackageContext(
  root: Directory.current.path,
  os: ReleaseOs.linux,
  arch: arch,
  version: preview ? '0.2.1-pre.2.2026123001' : '0.2.0',
  channel: preview ? 'pre' : 'stable',
  commit: '0' * 40,
  pubspecVersion: preview ? '0.2.1-pre.2+2026123001' : '0.2.0+2026122902',
  description: 'AEROVE',
  outputDirectory: 'dist',
  desktopPreview: preview,
);

void main() {
  test(
    'Linux preview installers and the GTK build use a separate identity',
    () {
      final preview = _linux(preview: true, arch: ReleaseArch.arm64);
      final stable = _linux();

      expect(linuxBuildEnvironment(preview)['AEROVE_DESKTOP_PREVIEW'], 'true');
      expect(linuxBuildEnvironment(stable)['AEROVE_DESKTOP_PREVIEW'], 'false');
      final deb = debFiles(preview, preview.makeConfig('deb'));
      expect(
        deb['DEBIAN/control'],
        contains('Package: aerove-concord-preview\n'),
      );
      expect(
        deb['DEBIAN/control'],
        contains('Version: 0.2.1~pre.2+2026123001\n'),
      );
      expect(deb['DEBIAN/control'], contains('Architecture: arm64\n'));
      expect(deb['DEBIAN/postinst'], contains('/opt/aerove-concord-preview/'));
      expect(deb['DEBIAN/postrm'], contains('remove|purge'));
      expect(
        deb['DEBIAN/postrm'],
        contains('aerove-concord-preview-helper.service'),
      );
      expect(
        deb['DEBIAN/postrm'],
        isNot(contains('aerove-concord-helper.service')),
      );
      final desktop =
          deb['usr/share/applications/dev.aerove.concord.preview.desktop'];
      expect(desktop, contains('Exec=aerove-concord-preview %U'));
      expect(
        desktop,
        contains('MimeType=x-scheme-handler/aerove-concord-preview;'),
      );
      expect(desktop, isNot(contains('x-scheme-handler/clash')));

      final rpm = rpmSpec(preview, preview.makeConfig('rpm'));
      expect(rpm, contains('Name: aerove-concord-preview\n'));
      expect(rpm, contains('Version: 0.2.1~pre.2+2026123001\n'));
      expect(rpm, contains('BuildArch: aarch64\n'));
      expect(rpm, contains('aerove-concord-preview-helper.service'));
      expect(rpm, isNot(contains('aerove-concord-helper.service')));
      expect(rpm, contains('dev.aerove.concord.preview.desktop'));
      expect(rpm, contains('%{_datadir}/pixmaps/%{name}.png'));
      expect(rpm, isNot(contains('.appdata.xml')));

      final stableDeb = debFiles(stable, stable.makeConfig('deb'));
      expect(
        stableDeb['DEBIAN/control'],
        contains('Package: aerove-concord\n'),
      );
      expect(
        stableDeb['DEBIAN/postrm'],
        contains('aerove-concord-helper.service'),
      );
      expect(
        stableDeb['usr/share/applications/dev.aerove.concord.desktop'],
        contains('x-scheme-handler/clash;'),
      );
    },
  );

  test('AppImage packages each architecture with an explicit runtime', () {
    for (final arch in [ReleaseArch.amd64, ReleaseArch.arm64]) {
      final context = _linux(preview: true, arch: arch);
      final plan = planAppImage(context);
      final expectedArch = arch == ReleaseArch.amd64 ? 'x86_64' : 'aarch64';
      expect(
        plan.artifacts.single.name,
        'AEROVE-Concord-0.2.1-pre.2.2026123001-linux-${arch.name}.AppImage',
      );
      final pack = plan.steps.whereType<Command>().last;
      expect(pack.executable, endsWith('appimagetool-$expectedArch.AppImage'));
      expect(pack.arguments, contains('--runtime-file'));
      expect(pack.environment['APPIMAGE_EXTRACT_AND_RUN'], '1');
      expect(pack.environment['ARCH'], expectedArch);

      final desktop = appImageDesktopEntry(
        context,
        context.makeConfig('appimage'),
      );
      expect(desktop, contains('Exec=aerove-concord-preview %U'));
      expect(desktop, contains('StartupWMClass=dev.aerove.concord.preview'));
      expect(
        desktop,
        contains('X-AEROVE-Build-Version=0.2.1-pre.2+2026123001'),
      );
      expect(
        appImageAppRun('aerove-concord-preview'),
        contains(r'exec ./aerove-concord-preview "$@"'),
      );
    }
  });
}
