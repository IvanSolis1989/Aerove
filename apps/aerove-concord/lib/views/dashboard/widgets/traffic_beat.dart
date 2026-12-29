import 'dart:async';

import 'package:aerove_concord/providers/app.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds a card's update for the Core's next traffic sample, so each second's
/// changes share one frame: Impeller redraws the whole screen for every frame.
mixin TrafficBeatMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  static const _lapse = Duration(milliseconds: 1500);

  var _hasShown = false;
  VoidCallback? _pending;
  VoidCallback? _cancelBeat;
  Timer? _lapseTimer;

  @override
  void initState() {
    super.initState();
    ref.listenManual(runTimeProvider.select((runTime) => runTime == null), (
      _,
      stopped,
    ) {
      if (stopped) {
        _showPending();
      }
    });
  }

  void showOnBeat(VoidCallback show, {bool immediate = false}) {
    if (immediate || !_hasShown || ref.read(runTimeProvider) == null) {
      _show(show);
      return;
    }
    _pending = show;
    if (_lapseTimer != null) return;
    _cancelBeat = ref
        .listenManual(trafficsProvider, (_, _) => _showPending())
        .close;
    _lapseTimer = Timer(_lapse, _showPending);
  }

  void _showPending() {
    final show = _pending;
    if (show != null) {
      _show(show);
    }
  }

  void _show(VoidCallback show) {
    _clearBeat();
    if (!mounted) {
      return;
    }
    _hasShown = true;
    show();
  }

  void _clearBeat() {
    _pending = null;
    _cancelBeat?.call();
    _cancelBeat = null;
    _lapseTimer?.cancel();
    _lapseTimer = null;
  }

  @override
  void dispose() {
    _clearBeat();
    super.dispose();
  }
}
