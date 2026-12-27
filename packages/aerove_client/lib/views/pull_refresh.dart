import 'dart:async';
import 'dart:ui' show PathMetric;

import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class PagePullRefresh extends ConsumerStatefulWidget {
  const PagePullRefresh({
    super.key,
    required this.label,
    required this.progressLabel,
    required this.glyph,
    required this.onRefresh,
    this.canStart,
    this.selectionChanges,
    this.isSelected,
    this.top = 0,
    required this.child,
  });

  final String label;
  final String progressLabel;
  final Glyph glyph;
  final Future<void> Function(ValueListenable<bool> cancellation) onRefresh;
  final bool Function()? canStart;
  final Listenable? selectionChanges;
  final bool Function()? isSelected;
  final double top;
  final Widget child;

  @override
  ConsumerState<PagePullRefresh> createState() => _PagePullRefreshState();
}

class _PagePullRefreshState extends ConsumerState<PagePullRefresh> {
  static const _indicatorSize = 44.0;
  final _drag = ValueNotifier(0.0);
  List<ModalRoute<Object?>> _routes = const [];
  ValueListenable<bool>? _pageActivity;
  ValueNotifier<bool>? _cancellation;
  RefreshIndicatorStatus? _status;
  bool _gestureInvalidated = false;
  bool? _lastActive;

  bool get _running => _cancellation != null;
  bool get _active =>
      ref.read(appVisibleProvider) &&
      (_pageActivity?.value ?? true) &&
      (widget.isSelected?.call() ?? true) &&
      _routes.every((route) => route.isCurrent);
  bool get _canStart =>
      _active && !_running && (widget.canStart?.call() ?? true);

  void _cancelIfInactive() {
    if (_active) return;
    if (_status != null) _gestureInvalidated = true;
    _cancellation?.value = true;
  }

  void _activityChanged() {
    _cancelIfInactive();
    if (_active != _lastActive) setState(() {});
  }

  void _routeCoverChanged(AnimationStatus status) => _activityChanged();

  @override
  void initState() {
    super.initState();
    widget.selectionChanges?.addListener(_activityChanged);
    ref.listenManual(appVisibleProvider, (_, _) => _activityChanged());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pageActivity = PageActivityScope.activityOf(context);
    if (!identical(pageActivity, _pageActivity)) {
      _pageActivity?.removeListener(_activityChanged);
      _pageActivity = pageActivity?..addListener(_activityChanged);
    }
    for (final route in _routes) {
      route.secondaryAnimation?.removeStatusListener(_routeCoverChanged);
    }
    _routes = routesCarrying(context).toList();
    for (final route in _routes) {
      route.secondaryAnimation?.addStatusListener(_routeCoverChanged);
    }
    _cancelIfInactive();
  }

  @override
  void didUpdateWidget(covariant PagePullRefresh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectionChanges != oldWidget.selectionChanges) {
      oldWidget.selectionChanges?.removeListener(_activityChanged);
      widget.selectionChanges?.addListener(_activityChanged);
    }
    _cancelIfInactive();
  }

  Future<void> _refresh() async {
    if (!_canStart) return;
    final cancellation = ValueNotifier(false);
    setState(() => _cancellation = cancellation);
    unawaited(HapticFeedback.selectionClick());
    try {
      await widget.onRefresh(cancellation);
    } finally {
      if (mounted) setState(() => _cancellation = null);
      cancellation.dispose();
    }
  }

  Future<void> _refreshFromDrag() async {
    if (!_gestureInvalidated) await _refresh();
  }

  void _refreshFromSemantics() {
    if (_status == null) unawaited(_refresh());
  }

  void _setStatus(RefreshIndicatorStatus? status) {
    final next = switch (status) {
      RefreshIndicatorStatus.canceled || RefreshIndicatorStatus.done => null,
      _ => status,
    };
    if (next == _status) return;
    if (next == null) {
      _drag.value = 0;
      _gestureInvalidated = false;
    }
    setState(() => _status = next);
  }

  bool _measure(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        _status != RefreshIndicatorStatus.drag &&
            _status != RefreshIndicatorStatus.armed) {
      return false;
    }
    final delta = switch (notification) {
      OverscrollNotification(:final overscroll) => overscroll,
      ScrollUpdateNotification(:final scrollDelta) => scrollDelta ?? 0.0,
      _ => 0.0,
    };
    _drag.value = (_drag.value - delta).clamp(0.0, double.infinity);
    return false;
  }

  @override
  void dispose() {
    widget.selectionChanges?.removeListener(_activityChanged);
    _pageActivity?.removeListener(_activityChanged);
    for (final route in _routes) {
      route.secondaryAnimation?.removeStatusListener(_routeCoverChanged);
    }
    _cancellation?.value = true;
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isActive = _lastActive = _active;
    final visible =
        isActive && (_running || !_gestureInvalidated && _status != null);
    final label = widget.label;
    return Stack(
      children: [
        Semantics(
          customSemanticsActions: isActive
              ? {CustomSemanticsAction(label: label): _refreshFromSemantics}
              : null,
          child: NotificationListener<ScrollNotification>(
            onNotification: _measure,
            child: RefreshIndicator.noSpinner(
              notificationPredicate: (notification) =>
                  notification.depth == 0 && (_status != null || _canStart),
              onStatusChange: _setStatus,
              onRefresh: _refreshFromDrag,
              child: widget.child,
            ),
          ),
        ),
        if (visible)
          Positioned(
            top: widget.top + 6,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: _running
                    ? Semantics(
                        container: true,
                        liveRegion: true,
                        label: widget.progressLabel,
                        excludeSemantics: true,
                        child: _pullDisc(
                          context,
                          const CommonCircleLoading(size: 32),
                        ),
                      )
                    : ExcludeSemantics(
                        child: ValueListenableBuilder<double>(
                          valueListenable: _drag,
                          builder: (context, distance, _) {
                            final progress = switch (_status) {
                              RefreshIndicatorStatus.armed ||
                              RefreshIndicatorStatus.snap => 1.0,
                              RefreshIndicatorStatus.drag =>
                                (distance / 112).clamp(0.0, 1.0),
                              _ => 0.0,
                            };
                            return Opacity(
                              opacity: progress,
                              child: _pullDisc(
                                context,
                                CustomPaint(
                                  size: const Size.square(Glyph.size),
                                  painter: _PullGlyphPainter(
                                    glyph: widget.glyph,
                                    progress: progress,
                                    color: context.colorScheme.primary,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _pullDisc(BuildContext context, Widget child) {
    return Material(
      shape: AppShape.full,
      color: context.colorScheme.surfaceContainerHigh,
      child: SizedBox.square(
        dimension: _indicatorSize,
        child: Center(child: child),
      ),
    );
  }
}

class _PullGlyphPainter extends CustomPainter {
  const _PullGlyphPainter({
    required this.glyph,
    required this.progress,
    required this.color,
  });

  static final _paths = <Glyph, List<PathMetric>>{};
  final Glyph glyph;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) return;
    final paths = _paths.putIfAbsent(
      glyph,
      () => [for (final shape in glyph.shapes) ...shape.path.computeMetrics()],
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = Glyph.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final path in paths) {
      canvas.drawPath(path.extractPath(0, path.length * progress), paint);
    }
  }

  @override
  bool shouldRepaint(_PullGlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.progress != progress ||
      oldDelegate.color != color;
}
