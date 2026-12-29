import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

final uiSamplingProvider = NotifierProvider<UiSampling, bool>(UiSampling.new);

/// Extra focus gate for optional Android UI sampling. System feeds follow AppVisible.
class UiSampling extends Notifier<bool> {
  var _interactive = true;

  @override
  bool build() {
    ref.listen(appVisibleProvider, (_, visible) {
      state = visible && _interactive;
    });
    return ref.read(appVisibleProvider) && _interactive;
  }

  set interactive(bool interactive) {
    if (_interactive == interactive) return;
    _interactive = interactive;
    state = ref.read(appVisibleProvider) && interactive;
  }
}
