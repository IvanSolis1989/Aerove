import 'dart:io';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/package.dart';
import '../../tool/src/package/context.dart';
import '../../tool/src/package/manifest.dart';
import '../../tool/src/package/steps.dart';

PackageContext _context(
  Directory root, {
  bool preview = false,
  ReleaseOs os = ReleaseOs.linux,
}) => PackageContext(
  root: root.path,
  os: os,
  arch: ReleaseArch.amd64,
  version: releaseVersionOfTag('concord-v0.2.1-pre.2+2026123001'),
  channel: 'pre',
  commit: '0123456789abcdef',
  pubspecVersion: '0.2.1-pre.2+2026123001',
  description: 'Packaging exercise.',
  outputDirectory: p.join(root.path, 'dist'),
  desktopPreview: preview,
);

String _artifactName(PackageContext context, String target) =>
    context.assetName(context.arch, target == 'appimage' ? 'AppImage' : target);

TargetPlan _target(PackageContext context, String target) {
  final name = _artifactName(context, target);
  return TargetPlan(
    steps: [
      Task('write $target', () async {
        if (target == 'rpm') {
          File(
            context.outputPath('rpm-build.log'),
          ).writeAsStringSync('partial');
          File(
            context.outputPath(name),
          ).writeAsStringSync('not a complete rpm');
          throw const PackageError('injected rpmbuild failure');
        }
        File(context.outputPath(name)).writeAsStringSync('complete $target');
      }),
    ],
    artifacts: [PlannedArtifact(name: name, arch: context.arch)],
  );
}

void main() {
  late Directory root;
  setUp(
    () => root = Directory.systemTemp.createTempSync('candidate-packages-'),
  );
  tearDown(() => root.deleteSync(recursive: true));

  test('preview identity is independent of channel and partial packaging', () {
    final parser = createPackageArgParser();
    final plain = parser.parse(['linux', '--env', 'pre']);
    expect(plain['desktop-preview'], isFalse);
    expect(plain['keep-successful-targets'], isFalse);
    final candidate = parser.parse([
      'linux',
      '--env',
      'pre',
      '--desktop-preview',
      '--keep-successful-targets',
    ]);
    expect(candidate['desktop-preview'], isTrue);
    expect(candidate['keep-successful-targets'], isTrue);
    expect(buildDefines(env: 'pre'), {'APP_ENV': 'pre'});
    expect(buildDefines(env: 'pre', desktopPreview: true), {
      'APP_ENV': 'pre',
      'AEROVE_DESKTOP_PREVIEW': 'true',
    });
  });

  test(
    'one shared build and an isolated failure leave reusable artifacts',
    () async {
      final context = _context(root);
      var builds = 0;
      final results = await runCandidateTargets(
        context,
        build: [
          Task('build the bundle', () async {
            builds++;
          }),
        ],
        targets: ['deb', 'rpm', 'appimage'],
        plan: _target,
        verbose: false,
      );
      final entries = readManifest(context.outputDirectory);
      final names = [
        _artifactName(context, 'deb'),
        _artifactName(context, 'appimage'),
      ];
      expect(results, 1);
      expect(builds, 1);
      expect(entries.map((entry) => entry.name), unorderedEquals(names));
      expect(
        Directory(
          context.outputDirectory,
        ).listSync().map((path) => p.basename(path.path)),
        unorderedEquals([
          ...names,
          manifestName,
          releaseChecksumsName(context.version),
        ]),
      );
      expect(root.listSync().map((path) => p.basename(path.path)), ['dist']);
      final gathered = p.join(root.path, 'gathered');
      await mergeManifests([context.outputDirectory], gathered);
      expect(
        readManifest(gathered).map((entry) => entry.toJson()),
        entries.map((entry) => entry.toJson()),
      );
    },
  );

  test('all failures leave no manifest and a nonzero exit', () async {
    final context = _context(root);
    expect(
      await runCandidateTargets(
        context,
        build: [],
        targets: ['rpm'],
        plan: _target,
        verbose: false,
      ),
      1,
    );
    expect(Directory(context.outputDirectory).listSync(), isEmpty);
  });

  test('a zero-byte package cannot become a manifested success', () async {
    final context = _context(root);
    final status = await runCandidateTargets(
      context,
      build: [],
      targets: ['deb'],
      plan: (destination, target) {
        final name = _artifactName(destination, target);
        return TargetPlan(
          steps: [
            Task('create an empty package', () async {
              File(destination.outputPath(name)).createSync();
            }),
          ],
          artifacts: [PlannedArtifact(name: name, arch: destination.arch)],
        );
      },
      verbose: false,
    );
    expect(status, 1);
    expect(Directory(context.outputDirectory).listSync(), isEmpty);
  });

  for (final writesEvidence in [true, false]) {
    test(
      'setup evidence gates its package only (present=$writesEvidence)',
      () async {
        final context = _context(root, os: ReleaseOs.windows);
        final exe = context.assetName(
          context.arch,
          'exe',
          form: ReleaseForm.setup,
        );
        final zip = context.assetName(
          context.arch,
          'zip',
          form: ReleaseForm.portable,
        );
        final sidecar = '${p.basenameWithoutExtension(exe)}.windows-setup.json';
        final status = await runCandidateTargets(
          context,
          build: [],
          targets: ['exe', 'zip'],
          plan: (destination, target) {
            final isSetup = target == 'exe';
            final name = isSetup ? exe : zip;
            return TargetPlan(
              steps: [
                Task('write $target', () async {
                  File(
                    destination.outputPath(name),
                  ).writeAsStringSync('package $target');
                  if (isSetup && writesEvidence) {
                    File(
                      destination.outputPath(sidecar),
                    ).writeAsStringSync('{"receipt":true}');
                  }
                }),
              ],
              artifacts: [
                PlannedArtifact(
                  name: name,
                  arch: destination.arch,
                  form: isSetup ? ReleaseForm.setup : ReleaseForm.portable,
                ),
              ],
              evidenceNames: [if (isSetup) sidecar],
            );
          },
          verbose: false,
        );
        expect(status, writesEvidence ? 0 : 1);
        expect(File(context.outputPath(exe)).existsSync(), writesEvidence);
        expect(File(context.outputPath(sidecar)).existsSync(), writesEvidence);
        if (writesEvidence) {
          expect(
            File(context.outputPath(sidecar)).readAsStringSync(),
            '{"receipt":true}',
          );
        }
        expect(
          readManifest(context.outputDirectory).map((entry) => entry.name),
          unorderedEquals([if (writesEvidence) exe, zip]),
        );
        final checksums = releaseChecksumsName(context.version);
        expect(
          File(context.outputPath(checksums)).readAsStringSync(),
          isNot(contains(sidecar)),
        );
      },
    );
  }

  test('an output with files is refused before rebuilding', () async {
    final context = _context(root);
    Directory(context.outputDirectory).createSync();
    final previous = File(context.outputPath(manifestName))
      ..writeAsStringSync('already present');
    var builds = 0;
    await expectLater(
      runCandidateTargets(
        context,
        build: [
          Task('build the bundle', () async {
            builds++;
          }),
        ],
        targets: ['deb'],
        plan: _target,
        verbose: false,
      ),
      throwsA(isA<PackageError>()),
    );
    expect(builds, 0);
    expect(previous.readAsStringSync(), 'already present');
  });

  const source =
      'name: app\r\nhooks:\r\n  user_defines:\r\n'
      '    setup:\r\n      build_assets: true\r\n';

  for (final failBuild in [false, true]) {
    test(
      'the preview restores its exact build input (failBuild=$failBuild)',
      () async {
        final pubspec = File(p.join(root.path, 'pubspec.yaml'))
          ..writeAsStringSync(source);
        final bytes = pubspec.readAsBytesSync();
        final context = _context(root, preview: true);
        final packaging = runCandidateTargets(
          context,
          build: [
            Task('compile with the preview hook', () async {
              expect(
                pubspec.readAsStringSync(),
                contains('      desktop_preview: true\r\n'),
              );
              if (failBuild) throw const PackageError('compile failed');
            }),
          ],
          targets: ['deb'],
          plan: (destination, target) {
            expect(destination.desktopPreview, isTrue);
            expect(pubspec.readAsBytesSync(), bytes);
            return _target(destination, target);
          },
          verbose: false,
        );
        if (failBuild) {
          await expectLater(packaging, throwsA(isA<PackageError>()));
          expect(Directory(context.outputDirectory).existsSync(), isFalse);
        } else {
          expect(await packaging, 0);
        }
        expect(pubspec.readAsBytesSync(), bytes);
      },
    );
  }

  test('a preview build never overwrites concurrent pubspec edits', () async {
    final pubspec = File(p.join(root.path, 'pubspec.yaml'))
      ..writeAsStringSync(source);
    final context = _context(root, preview: true);
    const changed = '$source# an independent edit\r\n';
    await expectLater(
      runCandidateTargets(
        context,
        build: [
          Task('simulate a concurrent edit', () async {
            pubspec.writeAsStringSync(changed);
          }),
        ],
        targets: ['deb'],
        plan: _target,
        verbose: false,
      ),
      throwsA(
        isA<PackageError>().having(
          (error) => error.message,
          'message',
          contains('changed during the build'),
        ),
      ),
    );
    expect(pubspec.readAsStringSync(), changed);
    expect(Directory(context.outputDirectory).existsSync(), isFalse);
  });
}
