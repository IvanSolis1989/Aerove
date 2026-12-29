part of 'current_outbound_test.dart';

class _RecordingSetupAction extends SetupAction {
  final requests = <bool>[];

  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) {
    requests.add(running);
    ref.read(runTimeProvider.notifier).value = running ? 1 : null;
    return Future.value(true);
  }
}

const _ip = '203.0.113.9';

const _profile = Profile(id: 1, autoUpdateDuration: Duration.zero);

const _clean = IpSourceReport(
  source: IpQualitySource.ipLocate,
  vpn: false,
  proxy: false,
  tor: false,
  abuser: false,
);

const _residential = IpQuality(
  ip: _ip,
  type: IpType.residential,
  reports: [_clean],
  organization: 'Example Broadband',
  asn: 64500,
);
