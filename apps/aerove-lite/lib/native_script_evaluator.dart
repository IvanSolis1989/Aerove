import 'package:fl_clash/common/javascript.dart';
import 'package:flutter/services.dart';

const _scriptChannel = MethodChannel('dev.aerove.lite/script');

Future<String> evaluateNativeScript({
  required String script,
  required String config,
}) async {
  final result = await _scriptChannel.invokeMethod<String>('evaluate', {
    'script': script,
    'config': config,
  });
  if (result == null) {
    throw PlatformException(
      code: 'empty_result',
      message: 'Native script evaluation returned no configuration',
    );
  }
  return result;
}

void installNativeScriptEvaluator() {
  // ignore: invalid_use_of_visible_for_testing_member
  scriptEvaluator = evaluateNativeScript;
}
