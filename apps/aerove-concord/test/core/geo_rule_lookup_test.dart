import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _files = ['GEOIP.metadb', 'ASN.mmdb', 'GEOSITE.dat'];
const _probes = {
  'geoip-hit': '223.5.5.5:443',
  'asn-hit': '1.1.1.1:443',
  'geosite-hit': 'baidu.com:443',
};
const _wait = Duration(seconds: 8);
typedef _Observed = ({String outbound, String request});

void main() {
  final assets = Platform.environment['CONCORD_GEO_TEST_DIR'];

  test(
    'the recommended Geo data matches all three Concord rule types',
    () async {
      expect(
        Platform.isLinux,
        isTrue,
        reason: 'Run in the isolated Linux CI job',
      );
      final binary = Platform.environment['CONCORD_BIN'];
      expect(
        binary,
        isNot(isNull),
        reason: 'Use the compiled Concord CI binary',
      );
      final executable = File(binary!).absolute;
      expect(await executable.exists(), isTrue, reason: executable.path);
      final source = Directory(assets!).absolute;
      final home = await Directory.systemTemp.createTemp('aerove-geo-check-');
      addTearDown(() => home.delete(recursive: true));

      for (final name in _files) {
        final input = File.fromUri(source.uri.resolve(name));
        expect(await input.exists(), isTrue, reason: 'Missing ${input.path}');
        await input.copy(File.fromUri(home.uri.resolve(name)).path);
      }

      final observations = StreamController<_Observed>.broadcast();
      addTearDown(observations.close);
      final requests = StreamIterator(observations.stream);
      addTearDown(requests.cancel);
      var nextRequest = requests.moveNext();
      final upstreams = <String, int>{};
      for (final name in _probes.keys) {
        final upstream = await _observeLoopback(name, observations);
        addTearDown(upstream.close);
        upstreams[name] = upstream.port;
      }
      final downloads = await _observeLoopback(
        'unexpected-geo-download',
        observations,
      );
      addTearDown(downloads.close);
      final reservation = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = reservation.port;
      await reservation.close();

      final config = File.fromUri(home.uri.resolve('config.yaml'));
      await config.writeAsString('''
mixed-port: $port
bind-address: 127.0.0.1
allow-lan: false
mode: rule
ipv6: false
geo-auto-update: false
tun: {enable: false, auto-route: false}
dns: {enable: false}
ntp: {enable: false}
geox-url:
  mmdb: http://127.0.0.1:${downloads.port}/country
  asn: http://127.0.0.1:${downloads.port}/asn
  geosite: http://127.0.0.1:${downloads.port}/site
proxies:
${upstreams.entries.map((entry) => '  - {name: ${entry.key}, type: http, server: 127.0.0.1, port: ${entry.value}}').join('\n')}
rules:
  - GEOSITE,cn,geosite-hit
  - IP-ASN,13335,asn-hit,no-resolve
  - GEOIP,CN,geoip-hit,no-resolve
  - MATCH,REJECT
''');

      final core = await Process.start(
        executable.path,
        ['run', '-d', home.path, '-c', config.path],
        workingDirectory: home.path,
        includeParentEnvironment: false,
        environment: {'HOME': home.path, 'TOKIO_WORKER_THREADS': '2'},
      );
      final stdoutDone = core.stdout.drain<void>();
      final ready = Completer<void>();
      final logs = <String>[];
      final stderrSubscription = core.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            logs.add(line);
            if (line == '[INFO] started' && !ready.isCompleted) {
              ready.complete();
            }
          });
      addTearDown(() async {
        core.kill();
        await core.exitCode.timeout(
          _wait,
          onTimeout: () {
            core.kill(ProcessSignal.sigkill);
            return core.exitCode.timeout(_wait);
          },
        );
        await stdoutDone;
        await stderrSubscription.cancel();
      });

      await Future.any<void>([
        ready.future,
        core.exitCode.then((code) {
          if (!ready.isCompleted) {
            fail('Concord exited $code\n${logs.join('\n')}');
          }
        }),
      ]).timeout(
        _wait,
        onTimeout: () => fail('Concord did not start\n${logs.join('\n')}'),
      );

      for (final probe in _probes.entries) {
        final client = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: _wait,
        );
        try {
          client.write(
            'CONNECT ${probe.value} HTTP/1.1\r\nHost: ${probe.value}\r\n\r\n',
          );
          await client.flush();
          expect(
            await nextRequest.timeout(
              _wait,
              onTimeout: () =>
                  fail('No outbound for ${probe.value}\n${logs.join('\n')}'),
            ),
            isTrue,
          );
          expect(requests.current.outbound, probe.key);
          expect(requests.current.request, 'CONNECT ${probe.value} HTTP/1.1');
          nextRequest = requests.moveNext();
        } finally {
          client.destroy();
        }
      }
    },
    skip: assets == null
        ? 'Set CONCORD_GEO_TEST_DIR to run the native Geo lookup preflight'
        : false,
  );
}

Future<ServerSocket> _observeLoopback(
  String outbound,
  StreamController<_Observed> observations,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) async {
    try {
      final request = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(_wait);
      if (!observations.isClosed) {
        observations.add((outbound: outbound, request: request));
      }
    } catch (error, stack) {
      if (!observations.isClosed) {
        observations.add((
          outbound: outbound,
          request: 'CONNECT read failed: $error\n$stack',
        ));
      }
    } finally {
      socket.destroy();
    }
  });
  return server;
}
