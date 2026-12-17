import 'package:aerove_concord/core/api/connection_book.dart';
import 'package:aerove_concord/providers/core.dart';
import 'package:aerove_concord/widgets/active_polling.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds the Core's connection counters on while the page this state belongs to
/// is the one in view and [showsConnectionTraffic] is true.
mixin ConnectionCountersMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  CounterDemand? _held;
  bool _pageActive = true;

  bool get showsConnectionTraffic => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pageActive = isPageActiveOf(context);
    syncConnectionCounters();
  }

  void syncConnectionCounters() {
    final want = _pageActive && showsConnectionTraffic;
    if (want == (_held != null)) {
      return;
    }
    if (want) {
      _held = ref.read(connectionBookProvider).demand..acquire();
    } else {
      _held?.release();
      _held = null;
    }
  }

  @override
  void dispose() {
    _held?.release();
    _held = null;
    super.dispose();
  }
}
