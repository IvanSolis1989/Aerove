import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/javascript.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../aerove-lite/lib/native_script_evaluator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.aerove.lite/script');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final previous = scriptEvaluator;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    scriptEvaluator = previous;
  });

  test(
    'installs the native evaluator and forwards script and config',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return '{"mode":"global"}';
      });
      installNativeScriptEvaluator();
      expect(scriptEvaluator, same(evaluateNativeScript));

      final result = await handleEvaluate(
        'function main(config) { return config; }',
        '{"mode":"rule"}',
      );

      expect(result, '{"mode":"global"}');
      expect(calls, hasLength(1));
      expect(calls.single.method, 'evaluate');
      expect(calls.single.arguments, {
        'script': 'function main(config) { return config; }',
        'config': '{"mode":"rule"}',
      });
    },
  );

  test(
    'propagates the stable platform error code through handleEvaluate',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'timeout',
          message: 'Script evaluation failed',
        );
      });
      installNativeScriptEvaluator();

      await expectLater(
        evaluateNativeScript(script: 'main', config: '{}'),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'timeout',
          ),
        ),
      );
      await expectLater(
        handleEvaluate('main', '{}'),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            contains('timeout'),
          ),
        ),
      );
    },
  );

  test('propagates missing plugin failures without rewriting them', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw MissingPluginException('No implementation found for evaluate');
    });
    installNativeScriptEvaluator();

    await expectLater(
      evaluateNativeScript(script: 'main', config: '{}'),
      throwsA(isA<MissingPluginException>()),
    );
  });
}
