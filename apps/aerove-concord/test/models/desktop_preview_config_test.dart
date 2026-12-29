import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/core/api/mapping.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:test/test.dart';

void main() {
  test('desktop preview defaults preserve explicit global proxy settings', () {
    for (final config in [Config.realFromJson(null), Config.realFromJson({})]) {
      expect(config.networkProps.systemProxy, !desktopPreviewBuild);
    }
    expect(NetworkProps.fromJson({}).systemProxy, !desktopPreviewBuild);
    for (final choice in [true, false]) {
      expect(
        NetworkProps.fromJson({'systemProxy': choice}).systemProxy,
        choice,
      );
    }
  });

  test('only the built-in Windows preview TUN name is separate', () {
    final preview = desktopPreviewBuild && system.isWindows;
    final cases = <String, String>{
      appName: preview ? '$appName Preview' : appName,
      '': preview ? '$appName Preview' : '',
      'Custom TUN': 'Custom TUN',
    };
    for (final MapEntry(key: device, value: expected) in cases.entries) {
      final patch = configPatchOf(
        PatchClashConfig(tun: Tun(device: device)),
        authentication: const [],
        hostCredential: 'fixture',
        options: const CoreOptions(testUrl: ''),
      );
      expect(patch.tun?.device, expected);
    }
  });
}
