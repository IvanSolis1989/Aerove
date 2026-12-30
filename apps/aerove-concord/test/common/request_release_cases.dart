part of 'request_test.dart';

void _releaseLookupTests() {
  group('latestRelease', () {
    Request requestAnswering(Map<String, ResponseBody Function()> byHost) {
      return Request()..dio.httpClientAdapter = _HostAdapter(byHost);
    }

    test('reads the release from the API', () async {
      final request = requestAnswering({
        'api.github.com': () => ResponseBody.fromString(
          '{"tag_name":"concord-v1.2.3","body":"notes"}',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      });

      expect(await request.latestRelease(), {
        'tag_name': 'concord-v1.2.3',
        'body': 'notes',
      });
    });

    test(
      'falls back to the release page when the API is rate limited',
      () async {
        final request = requestAnswering({
          'api.github.com': () => ResponseBody.fromString('{}', 403),
          'github.com': () => ResponseBody.fromString(
            '',
            302,
            headers: {
              HttpHeaders.locationHeader: [
                'https://github.com/owner/repo/releases/tag/concord-v1.2.4',
              ],
            },
          ),
        });

        expect(await request.latestRelease(), {'tag_name': 'concord-v1.2.4'});
      },
    );

    test('reads the tag from the first of repeated Location headers', () async {
      final request = requestAnswering({
        'api.github.com': () => ResponseBody.fromString('{}', 403),
        'github.com': () => ResponseBody.fromString(
          '',
          302,
          headers: {
            HttpHeaders.locationHeader: [
              'https://github.com/owner/repo/releases/tag/concord-v1.2.4',
              'https://github.com/owner/repo/releases/tag/concord-v1.2.5',
            ],
          },
        ),
      });

      expect(await request.latestRelease(), {'tag_name': 'concord-v1.2.4'});
    });

    test('fails instead of answering when neither endpoint does', () async {
      final request = requestAnswering({
        'api.github.com': () => ResponseBody.fromString('{}', 403),
        'github.com': () => ResponseBody.fromString('', 503),
      });

      await expectLater(request.latestRelease(), throwsA(isA<DioException>()));
    });
  });

  group('newestRelease', () {
    ResponseBody json(Object body, [int status = 200]) {
      return ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    Request requestAnswering(Map<String, ResponseBody Function()> byUrl) {
      return Request()..dio.httpClientAdapter = _UrlAdapter(byUrl);
    }

    Map<String, Object> listed(
      String tag, {
      bool draft = false,
      String? body,
      bool uploaded = true,
      bool prerelease = false,
      ReleaseArch arch = ReleaseArch.arm64,
    }) {
      return {
        'tag_name': tag,
        'draft': draft,
        'prerelease': prerelease,
        'body': ?body,
        'assets': [
          if (uploaded) {'name': updateChecksumsName(tag)},
          {
            'name':
                'AEROVE-Concord-${releaseVersionOfTag(tag)}-android-${arch.name}.apk',
          },
        ],
      };
    }

    const api = 'api.github.com/repos/$repository/releases';
    const feed = 'github.com/$repository/releases.atom';

    test(
      'checks the formal release after its preview and matches the APK ABI',
      () async {
        const stable = 'concord-v0.2.1';
        final assets = releaseAssetsFor(Abi.androidArm64, replaceable: false);
        final request = requestAnswering({
          api: () => json([
            listed('concord-v0.4.0', prerelease: true),
            listed('concord-v0.3.0', arch: ReleaseArch.amd64),
            listed('concord-v0.3.0-pre.1', prerelease: true),
            listed(stable),
            listed('concord-v0.2.1-pre.1', prerelease: true),
          ]),
        });

        final release = (await request.checkForUpdate(
          UpdateChannel.stable,
          installedVersion: '0.2.1-pre.1',
          assets: assets,
        ))!;
        expect(release['tag_name'], stable);
        expect(
          chooseUpdateAsset(stable, assets, release['assets']),
          'AEROVE-Concord-0.2.1-android-arm64.apk',
        );
        expect(
          await request.checkForUpdate(
            UpdateChannel.stable,
            installedVersion: '0.2.1',
            assets: assets,
          ),
          isNull,
        );
      },
    );

    test('selects the published universal APK for a supported ABI', () async {
      const tag = 'concord-v0.2.1';
      final assets = releaseAssetsFor(Abi.androidArm64, replaceable: false);
      final request = requestAnswering({
        api: () => json([listed(tag, arch: ReleaseArch.universal)]),
      });
      final release = await request.newestRelease(
        UpdateChannel.stable,
        assets: assets,
      );
      expect(
        chooseUpdateAsset(tag, assets, release['assets']),
        'AEROVE-Concord-0.2.1-android-universal.apk',
      );
    });

    test(
      'stable skips prereleases and picks the newest stable release',
      () async {
        final request = requestAnswering({
          api: () => json([
            listed('concord-v1.3.0-pre.1'),
            listed('concord-v1.2.0', body: 'stable'),
            listed('concord-v1.1.0'),
          ]),
        });

        final release = await request.newestRelease(UpdateChannel.stable);
        expect(release['tag_name'], 'concord-v1.2.0');
        expect(release['body'], 'stable');
      },
    );

    test('pre ignores releases from other AEROVE products', () async {
      final request = requestAnswering({
        api: () => json([
          {'tag_name': 'v9.9.9', 'draft': false, 'assets': <Object>[]},
          {'tag_name': 'lite-v9.9.9', 'draft': false, 'assets': <Object>[]},
          listed('concord-v1.2.0-pre.1'),
        ]),
      });

      expect(
        (await request.newestRelease(UpdateChannel.pre))['tag_name'],
        'concord-v1.2.0-pre.1',
      );
    });

    test('pre takes the newest published release from the list', () async {
      final request = requestAnswering({
        api: () => json([
          listed('concord-v1.3.0-rs.4', body: 'rs'),
          listed('concord-v1.3.0-pre.9', draft: true),
          listed('concord-v1.3.0-pre.2', body: 'pre 2'),
          listed('concord-v1.3.0-pre.10', body: 'pre 10'),
          listed('concord-v1.2.0', body: 'stable'),
        ]),
      });

      final release = await request.newestRelease(UpdateChannel.pre);

      expect(release['tag_name'], 'concord-v1.3.0-pre.10');
      expect(release['body'], 'pre 10');
    });

    test('pre passes over the -rs.N tags of the Concord preview', () async {
      final request = requestAnswering({
        api: () => json([
          listed('concord-v0.9.5-rs.3'),
          listed('concord-v0.9.6-pre.1', body: 'pre 1'),
          listed('concord-v0.9.5-rs.1'),
          listed('concord-v0.9.5'),
        ]),
      });

      final release = await request.newestRelease(UpdateChannel.pre);

      expect(release['tag_name'], 'concord-v0.9.6-pre.1');
      expect(release['body'], 'pre 1');
    });

    test('pre answers a stable release newer than every prerelease', () async {
      final request = requestAnswering({
        api: () =>
            json([listed('concord-v1.3.0-pre.2'), listed('concord-v1.3.0')]),
      });

      expect(
        (await request.newestRelease(UpdateChannel.pre))['tag_name'],
        'concord-v1.3.0',
      );
    });

    test(
      'pre looks past a full page with no published release on it',
      () async {
        final request = Request()
          ..dio.httpClientAdapter = _PageAdapter({
            '1': () => json([
              for (var i = 1; i <= 100; i++) listed('concord-v1.3.0-rs.$i'),
            ]),
            '2': () => json([listed('concord-v1.3.0-pre.2')]),
          });

        expect(
          (await request.newestRelease(UpdateChannel.pre))['tag_name'],
          'concord-v1.3.0-pre.2',
        );
      },
    );

    test('pre skips a release still uploading its files', () async {
      final request = requestAnswering({
        api: () => json([
          listed('concord-v1.3.0-pre.3', uploaded: false),
          listed('concord-v1.3.0-pre.2'),
        ]),
      });

      expect(
        (await request.newestRelease(UpdateChannel.pre))['tag_name'],
        'concord-v1.3.0-pre.2',
      );
    });

    String published(String tag) {
      final uri = releaseAssetUri(tag, updateChecksumsName(tag));
      return '${uri.host}${uri.path}';
    }

    ResponseBody redirect() => ResponseBody.fromString('', 302);

    test(
      'stable API fallback accepts only the GitHub stable redirect',
      () async {
        const tag = 'concord-v0.2.1';
        final request = requestAnswering({
          api: () => json({'message': 'rate limited'}, 403),
          'github.com/$repository/releases/latest': () =>
              ResponseBody.fromString(
                '',
                302,
                headers: {
                  HttpHeaders.locationHeader: [
                    '/$repository/releases/tag/$tag',
                  ],
                },
              ),
          published(tag): redirect,
        });
        expect(
          (await request.newestRelease(UpdateChannel.stable))['tag_name'],
          tag,
        );
      },
    );

    test('pre falls back to the feed when the API is rate limited', () async {
      final request = requestAnswering({
        api: () => json({'message': 'rate limited'}, 403),
        feed: () => ResponseBody.fromString(_feed, 200),
        published('concord-v0.9.4-pre.2+2'): redirect,
        published('concord-v0.9.4-pre.1'): redirect,
      });

      expect(await request.newestRelease(UpdateChannel.pre), {
        'tag_name': 'concord-v0.9.4-pre.2+2',
      });
    });

    test('pre skips a feed tag whose release has no files yet', () async {
      final request = requestAnswering({
        api: () => json({'message': 'rate limited'}, 403),
        feed: () => ResponseBody.fromString(_feed, 200),
        published('concord-v0.9.4-pre.1'): redirect,
      });

      expect(await request.newestRelease(UpdateChannel.pre), {
        'tag_name': 'concord-v0.9.4-pre.1',
      });
    });

    const unnamed = ['nightly', 'concord-v1.3.0-beta-1', 'concord-v1.2.0+1'];

    test(
      'pre passes over a listed tag no release files are named after',
      () async {
        final request = requestAnswering({
          api: () => json([
            for (final tag in unnamed)
              {'tag_name': tag, 'draft': false, 'assets': <Object>[]},
            listed('concord-v1.2.0-pre.2'),
          ]),
        });

        expect(
          (await request.newestRelease(UpdateChannel.pre))['tag_name'],
          'concord-v1.2.0-pre.2',
        );
      },
    );

    String entryOf(String tag) =>
        '<entry><link rel="alternate" type="text/html" '
        'href="https://github.com/$repository/releases/tag/'
        '${Uri.encodeComponent(tag)}"/></entry>';

    String feedOf(List<String> tags) => [
      '<feed xmlns="http://www.w3.org/2005/Atom">',
      ...tags.map(entryOf),
      '</feed>',
    ].join('\n');

    test(
      'pre passes over a feed tag no release files are named after',
      () async {
        final request = requestAnswering({
          api: () => json({'message': 'rate limited'}, 403),
          feed: () => ResponseBody.fromString(
            feedOf([...unnamed, 'concord-v1.2.0-pre.2']),
            200,
          ),
          published('concord-v1.2.0-pre.2'): redirect,
        });

        expect(await request.newestRelease(UpdateChannel.pre), {
          'tag_name': 'concord-v1.2.0-pre.2',
        });
      },
    );

    test(
      'pre looks past every feed tag whose release has no files yet',
      () async {
        final request = requestAnswering({
          api: () => json({'message': 'rate limited'}, 403),
          feed: () => ResponseBody.fromString(
            feedOf([for (var n = 5; n > 0; n--) 'concord-v1.2.0-pre.$n']),
            200,
          ),
          published('concord-v1.2.0-pre.1'): redirect,
        });

        expect(await request.newestRelease(UpdateChannel.pre), {
          'tag_name': 'concord-v1.2.0-pre.1',
        });
      },
    );

    test('pre fails when neither the API nor the feed answers', () async {
      final request = requestAnswering({
        api: () => json({}, 403),
        feed: () => ResponseBody.fromString('', 503),
      });

      await expectLater(
        request.newestRelease(UpdateChannel.pre),
        throwsA(isA<DioException>()),
      );
    });
  });

  test('releaseTagsOfFeed reads every entry and decodes the tag', () {
    expect(releaseTagsOfFeed(_feed).toList(), [
      'concord-v0.9.3',
      'concord-v0.9.4-rs.2',
      'concord-v0.9.4-pre.2+2',
      'concord-v0.9.4-pre.1',
    ]);
  });
}
