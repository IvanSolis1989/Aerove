import 'dart:math' as math;

import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/frame_pacer.dart';
import 'package:aerove_concord/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show NumberFormat;

double? _shareOf(SubscriptionInfo? info) {
  if (info == null || info.total <= 0 || info.upload < 0 || info.download < 0) {
    return null;
  }
  return info.upload / info.total + info.download / info.total;
}

Path _usageMeniscus({
  required Size size,
  required double share,
  required Duration time,
  bool rtl = false,
}) {
  final level = size.width * share;
  final phase = time.inMicroseconds / Duration.microsecondsPerSecond;
  final depth =
      math.min(4.0, math.min(level, size.width - level) / 3) *
      (1 + math.sin(phase * 1.3) * 0.05);
  final contact = level + depth;
  final shoulder = level + depth * 0.55;
  // The cubic integral balances both contact bends against the flat center.
  final plane = level - depth * (0.0955 / 0.864);
  double x(double value) => rtl ? size.width - value : value;
  return Path()
    ..moveTo(x(contact), 0)
    ..cubicTo(
      x(shoulder),
      0,
      x(plane),
      size.height * 0.08,
      x(plane),
      size.height * 0.22,
    )
    ..cubicTo(
      x(plane),
      size.height * 0.36,
      x(plane),
      size.height * 0.64,
      x(plane),
      size.height * 0.78,
    )
    ..cubicTo(
      x(plane),
      size.height * 0.92,
      x(shoulder),
      size.height,
      x(contact),
      size.height,
    );
}

/// Shares one clock and one visibility sample across a profile scroll view.
class SubscriptionUsageMotion extends StatefulWidget {
  const SubscriptionUsageMotion({
    super.key,
    this.controller,
    required this.child,
  });

  final ScrollController? controller;
  final Widget child;

  @override
  State<SubscriptionUsageMotion> createState() =>
      _SubscriptionUsageMotionState();
}

class _SubscriptionUsageMotionState extends State<SubscriptionUsageMotion>
    with WidgetsBindingObserver {
  late final _pacer = FramePacer(_advance, framesPerSecond: 15);
  final _fills = <_UsageFillRender>{};
  final _visible = <_UsageFillRender>{};
  Listenable? _scroll;
  ValueListenable<bool>? _interaction;
  Duration _elapsed = Duration.zero;
  double? _sampledPixels;
  bool _sampleScheduled = false;
  bool _onPage = false;
  late bool _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);

  static bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  bool get _enabled => _foreground && _onPage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindScroll();
    final interaction = AuroraMotionActivity.interactionOf(context);
    if (_interaction != interaction) {
      _interaction?.removeListener(_syncRate);
      _interaction = interaction;
      _interaction?.addListener(_syncRate);
      _syncRate();
    }
    final onPage =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        LiquidGlassScope.of(context) &&
        !MediaQuery.highContrastOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        PageActivityScope.isActiveOf(context) &&
        !MediaQuery.disableAnimationsOf(context);
    if (_onPage != onPage) {
      _onPage = onPage;
      _syncActivity();
    }
  }

  @override
  void didUpdateWidget(SubscriptionUsageMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _bindScroll();
    }
    _sampleAfterLayout();
  }

  void _bindScroll() {
    final scroll = widget.controller ?? Scrollable.maybeOf(context)?.position;
    if (_scroll == scroll) return;
    _scroll?.removeListener(_sampleAfterLayout);
    _scroll = scroll;
    _sampledPixels = null;
    _scroll?.addListener(_sampleAfterLayout);
    _sampleAfterLayout();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _isForeground(state);
    if (foreground == _foreground) return;
    _foreground = foreground;
    _syncActivity();
  }

  void _syncActivity() {
    if (_enabled) {
      _sampleAfterLayout();
    } else {
      _visible.clear();
      _stop();
    }
  }

  void _syncRate() {
    _pacer.framesPerSecond = _interaction?.value == true ? 10 : 15;
  }

  void _add(_UsageFillRender fill) {
    _fills.add(fill);
    _sampleAfterLayout();
  }

  void _remove(_UsageFillRender fill) {
    _fills.remove(fill);
    _visible.remove(fill);
    if (_visible.isEmpty) _stop();
  }

  void _stop() {
    _pacer.stop();
    _elapsed = Duration.zero;
  }

  double? get _pixels {
    final scroll = _scroll;
    final position = switch (scroll) {
      ScrollController controller when controller.positions.length == 1 =>
        controller.position,
      ScrollPosition position => position,
      _ => null,
    };
    return position != null &&
            position.hasPixels &&
            position.axisDirection == AxisDirection.down
        ? position.pixels
        : null;
  }

  void _sampleAfterLayout() {
    if (!_enabled || _fills.isEmpty || _sampleScheduled) return;
    _sampleScheduled = true;
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      _sampleScheduled = false;
      if (!mounted || !_enabled) return;
      _sampledPixels = _pixels;
      for (final fill in _fills) {
        if (!fill.visible) {
          _visible.remove(fill);
        } else if (_visible.add(fill)) {
          fill.resumeAt(_elapsed);
        }
      }
      if (_visible.isEmpty) {
        _stop();
      } else if (!_pacer.isActive) {
        _pacer.start();
      }
    });
    scheduler.ensureVisualUpdate();
  }

  void _advance(Duration elapsed) {
    _elapsed = elapsed;
    final sampled = _sampledPixels;
    final current = _pixels;
    // A scroll can move a row out before layout and the next visibility sample.
    final shift = sampled == null || current == null ? 0.0 : sampled - current;
    for (final fill in _visible) {
      if (shift == 0 || fill.visibleAfterScroll(shift)) {
        fill.advance(elapsed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _UsageMotionScope(
      motion: this,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) _sampleAfterLayout();
          return false;
        },
        child: widget.child,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_sampleAfterLayout);
    _interaction?.removeListener(_syncRate);
    _pacer.dispose();
    super.dispose();
  }
}

class _UsageMotionScope extends InheritedWidget {
  const _UsageMotionScope({required this.motion, required super.child});

  final _SubscriptionUsageMotionState motion;

  static _SubscriptionUsageMotionState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_UsageMotionScope>()?.motion;

  @override
  bool updateShouldNotify(_UsageMotionScope oldWidget) =>
      motion != oldWidget.motion;
}

class SubscriptionUsageFill extends StatelessWidget {
  const SubscriptionUsageFill({
    super.key,
    required this.info,
    required this.child,
  });

  final SubscriptionInfo? info;
  final Widget child;

  static String? percentageOf(BuildContext context, SubscriptionInfo? info) {
    final share = _shareOf(info);
    return share == null
        ? null
        : NumberFormat.percentPattern(
            Localizations.localeOf(context).toString(),
          ).format(share);
  }

  @override
  Widget build(BuildContext context) {
    final share = _shareOf(info);
    if (share == null) return child;
    if (share >= 1) {
      return ClipRSuperellipse(borderRadius: AppRadius.xl, child: child);
    }
    final glass =
        LiquidGlassScope.of(context) && !MediaQuery.highContrastOf(context);
    final animated = glass && share > 0;
    final motion = animated ? _UsageMotionScope.of(context) : null;
    if (animated && motion == null) {
      return SubscriptionUsageMotion(
        child: Builder(
          builder: (context) =>
              _buildFill(context, share, glass, _UsageMotionScope.of(context)),
        ),
      );
    }
    return _buildFill(context, share, glass, motion);
  }

  Widget _buildFill(
    BuildContext context,
    double share,
    bool glass,
    _SubscriptionUsageMotionState? motion,
  ) {
    final colors = context.colorScheme;
    final fill = _UsageFillBackground(
      level: 1.0 - share,
      used: share,
      color: share >= 0.9 ? colors.warning : colors.primary,
      glass: glass,
      dark: colors.brightness == Brightness.dark,
      rtl: Directionality.of(context) == TextDirection.rtl,
      motion: motion,
    );
    return ClipRSuperellipse(
      borderRadius: AppRadius.xl,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: GlassInk(
              source: colors.onSurface,
              role: GlassInkRole.icon,
              child: fill,
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _UsageFillBackground extends LeafRenderObjectWidget {
  const _UsageFillBackground({
    required this.level,
    required this.used,
    required this.color,
    required this.glass,
    required this.dark,
    required this.rtl,
    required this.motion,
  });

  final double level;
  final double used;
  final Color color;
  final bool glass;
  final bool dark;
  final bool rtl;
  final _SubscriptionUsageMotionState? motion;

  @override
  _UsageFillRender createRenderObject(BuildContext context) =>
      _UsageFillRender(this);

  @override
  void updateRenderObject(BuildContext context, _UsageFillRender render) =>
      render.update(this);
}

/// The liquid tints the card's own frost rather than glazing it again.
double _liquidAlphaOf(_UsageFillBackground settings) => settings.used >= 0.9
    ? (settings.dark ? 0.18 : 0.16)
    : (settings.dark ? 0.075 : 0.08);

class _UsageFillRender extends RenderBox {
  _UsageFillRender(this.settings);

  _UsageFillBackground settings;
  Duration _time = Duration.zero;
  Duration _base = Duration.zero;
  Duration _startedAt = Duration.zero;
  Rect _cavity = Rect.zero;
  Path? _cavityOutline;
  ({double start, double end})? _scrollWindow;
  final _fillPaint = Paint();
  final _rimPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.65;

  @override
  bool get isRepaintBoundary => settings.motion != null;

  bool get visible {
    if (!attached || !hasSize || size.isEmpty) return false;
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport case final RenderBox viewportBox) {
      final bounds = MatrixUtils.transformRect(
        getTransformTo(viewportBox),
        paintBounds,
      );
      _scrollWindow = (
        start: -bounds.bottom,
        end: viewportBox.size.height - bounds.top,
      );
      return bounds.overlaps(Offset.zero & viewportBox.size);
    }
    _scrollWindow = null;
    return true;
  }

  bool visibleAfterScroll(double shift) {
    final window = _scrollWindow;
    return window == null || (shift > window.start && shift < window.end);
  }

  void resumeAt(Duration elapsed) {
    _startedAt = elapsed;
    _base = _time;
  }

  void advance(Duration elapsed) {
    _time = _base + (elapsed - _startedAt);
    markNeedsPaint();
  }

  void update(_UsageFillBackground next) {
    final previous = settings;
    settings = next;
    if (attached && previous.motion != next.motion) {
      previous.motion?._remove(this);
      next.motion?._add(this);
      markNeedsCompositingBitsUpdate();
    }
    next.motion?._sampleAfterLayout();
    if (previous.level != next.level ||
        previous.used != next.used ||
        previous.color != next.color ||
        previous.glass != next.glass ||
        previous.dark != next.dark ||
        previous.rtl != next.rtl ||
        previous.motion != next.motion) {
      markNeedsPaint();
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performResize() {
    super.performResize();
    _cavityOutline = null;
    settings.motion?._sampleAfterLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    settings.motion?._add(this);
  }

  @override
  void detach() {
    settings.motion?._remove(this);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final color = settings.color;
    if (!settings.glass) {
      final level = size.width * settings.level;
      context.canvas.drawRect(
        Rect.fromLTWH(
          settings.rtl ? offset.dx + size.width - level : offset.dx,
          offset.dy,
          level,
          size.height,
        ),
        _fillPaint
          ..color = color.withValues(alpha: settings.dark ? 0.25 : 0.17),
      );
      return;
    }
    var outline = _cavityOutline;
    if (outline == null) {
      final inset = math.min(5.0, size.shortestSide / 4);
      _cavity = (Offset.zero & size).deflate(inset);
      outline = _cavityOutline = AppShape.all(
        math.max(0.0, AppCorner.xl - inset),
      ).getOuterPath(Offset.zero & _cavity.size);
    }
    final cavity = _cavity;
    final canvas = context.canvas;
    final origin = offset + cavity.topLeft;
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..clipPath(outline);
    if (settings.level == 1) {
      canvas.drawRect(
        Offset.zero & cavity.size,
        _fillPaint..color = color.withValues(alpha: _liquidAlphaOf(settings)),
      );
    } else {
      final surface = _usageMeniscus(
        size: cavity.size,
        share: settings.level,
        time: _time,
        rtl: settings.rtl,
      );
      final source = settings.rtl ? cavity.width : 0.0;
      final liquid = Path.from(surface)
        ..lineTo(source, cavity.height)
        ..lineTo(source, 0)
        ..close();
      canvas
        ..drawPath(
          liquid,
          _fillPaint..color = color.withValues(alpha: _liquidAlphaOf(settings)),
        )
        ..drawPath(
          surface,
          _rimPaint
            ..color = Colors.white.withValues(
              alpha: settings.dark ? 0.16 : 0.20,
            ),
        );
    }
    canvas.restore();
  }
}
