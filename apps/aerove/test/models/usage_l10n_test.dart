import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('usage placeholders resolve in Chinese and English', () async {
    await AppLocalizations.load(const Locale('zh', 'CN'));
    expect(AppLocalizations.current.usageProxyShare(86), '代理占 86%');
    expect(AppLocalizations.current.usageShare(42), '占总流量 42%');
    expect(AppLocalizations.current.usageAllLimitNote(2000), '仅显示前 2000 个名称。');
    expect(AppLocalizations.current.usageDay, '日');
    expect(AppLocalizations.current.usageUnknownNode, '未知节点');

    await AppLocalizations.load(const Locale('en'));
    expect(AppLocalizations.current.usageProxyShare(86), '86% proxied');
    expect(AppLocalizations.current.usageShare(42), '42% of traffic');
    expect(
      AppLocalizations.current.usageAllLimitNote(2000),
      'Only the first 2000 names are shown.',
    );
  });
}
