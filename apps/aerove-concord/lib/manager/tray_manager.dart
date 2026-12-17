import 'dart:async';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/common/tray.dart';
import 'package:aerove_concord/common/window.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/action.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rust_api/tray.dart';

class TrayManager extends ConsumerStatefulWidget {
  final Widget child;

  const TrayManager({super.key, required this.child});

  @override
  ConsumerState<TrayManager> createState() => _TrayManagerState();
}

class _TrayManagerState extends ConsumerState<TrayManager> {
  StreamSubscription<TrayEvent>? _subscription;
  bool _isUpdating = false;
  bool _hasPendingUpdate = false;

  @override
  void initState() {
    super.initState();
    _subscription = Tray.instance.events.listen(_handleTrayEvent);
    ref.listenManual(trayStateProvider, (_, _) => _requestUpdate());
    ref.listenManual(loadedLocaleProvider, (prev, next) {
      if (prev != null) {
        _requestUpdate();
      }
    });
    if (trayPort?.listsGroups ?? false) {
      ref.listenManual(trayDelaysProvider, (_, _) => _requestUpdate());
    }
    if (system.isMacOS) {
      ref.listenManual(trayTitleStateProvider, (_, next) {
        _reportFailure(
          appTray?.updateTitle(
            showTrayTitle: next.showTrayTitle,
            traffic: next.traffic,
          ),
        );
      });
    }
  }

  /// A delay test changes the menu per proxy, so updates in flight coalesce.
  void _requestUpdate() {
    if (_isUpdating) {
      _hasPendingUpdate = true;
      return;
    }
    _isUpdating = true;
    _reportFailure(_drainUpdates());
  }

  Future<void> _drainUpdates() async {
    try {
      do {
        _hasPendingUpdate = false;
        await ref.read(systemActionProvider.notifier).updateTray();
      } while (_hasPendingUpdate && mounted);
    } finally {
      _isUpdating = false;
      if (_hasPendingUpdate && mounted) {
        _requestUpdate();
      }
    }
  }

  void _reportFailure(Future<void>? operation) {
    if (operation == null) {
      return;
    }
    unawaited(
      operation.onError<Object>((error, stackTrace) {
        commonPrint.log(
          'Tray operation failed: ${compactError(error)}',
          logLevel: LogLevel.error,
        );
      }),
    );
  }

  void _handleTrayEvent(TrayEvent event) {
    switch (event) {
      case TrayIconActivated():
        window?.show();
      case TrayMenuRequested():
        _reportFailure(Tray.instance.openMenu());
      case TrayMenuItemSelected():
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
