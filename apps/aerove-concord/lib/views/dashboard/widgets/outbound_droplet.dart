part of 'current_outbound_toggle.dart';

const _dropletPressDuration = Duration(milliseconds: 120);
const _dropletReleaseDuration = Duration(milliseconds: 500);
final _dropletSpring = SpringCurve(
  const SpringDescription(mass: 1, stiffness: 260, damping: 18),
  seconds: 0.5,
);
final _dropletFall = SpringCurve(
  const SpringDescription(mass: 1, stiffness: 300, damping: 16),
  seconds: 0.5,
).flipped;

bool _dropletMotionReduced(BuildContext context) =>
    context.disableAnimations || MediaQuery.highContrastOf(context);

final _solidDropletHighlight = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Colors.white.withValues(alpha: 0.28),
    Colors.white.withValues(alpha: 0),
    Colors.black.withValues(alpha: 0.06),
  ],
  stops: const [0, 0.46, 1],
).createShader(const Rect.fromLTWH(0, 0, 1, 1));

// The historical AEROVE radial skin, shared by solid paint and the glass
// clip so both follow the same press, transition and drift.
const _surfaceModes = [
  (2, 0.055, 3.1, 0.0, 0.35, 0.4),
  (3, 0.028, 4.7, 1.3, -0.5, 1.1),
  (4, 0.014, 6.3, 2.1, 0.7, 2.3),
  (5, 0.008, 8.9, 0.7, -0.9, 0.5),
];

Path _dropletPath(double progress, double press, double time) {
  const segments = 24;
  const step = 2 * math.pi / segments;
  final phase = progress * 1.2;
  final wobble = 0.55 * progress;
  final squeeze = press + progress * (1 - progress) * 2.4;
  final squash = 0.07 * clampDouble(squeeze, -0.6, 1.0);
  final base = (0.41 + 0.025 * progress) * (1 - 0.1 * wobble.abs());
  final breath = 0.018 * wobble * math.sin(2.3 * time + 0.9);
  final waves = [
    for (final (order, amplitude, rate, offset, drift, axis) in _surfaceModes)
      (
        order,
        wobble * amplitude * math.sin(rate * time + offset),
        axis - order * drift * time,
      ),
  ];

  (Offset, Offset) sample(double angle) {
    final tilt = 2 * angle + 1.1 + phase;
    final lobe = 3 * angle + 0.6 - 0.7 * phase;
    var skin = breath;
    var slope = 0.0;
    for (final (order, swing, axis) in waves) {
      final wave = order * angle + axis;
      skin += swing * math.cos(wave);
      slope += swing * order * math.sin(wave);
    }
    final reach =
        base *
        (1 +
            squash * math.cos(2 * angle) +
            0.025 * math.cos(tilt) +
            0.03 * math.cos(lobe) +
            skin);
    final rise =
        -base *
        (2 * squash * math.sin(2 * angle) +
            0.05 * math.sin(tilt) +
            0.09 * math.sin(lobe) +
            slope);
    final axis = Offset(math.cos(angle), math.sin(angle));
    return (
      const Offset(0.5, 0.5) + axis * reach,
      axis * rise + Offset(-axis.dy, axis.dx) * reach,
    );
  }

  var (point, tangent) = sample(0);
  final path = Path()..moveTo(point.dx, point.dy);
  for (var index = 1; index <= segments; index++) {
    final (end, endTangent) = sample(index * step);
    final out = point + tangent * (step / 3);
    final into = end - endTangent * (step / 3);
    path.cubicTo(out.dx, out.dy, into.dx, into.dy, end.dx, end.dy);
    point = end;
    tangent = endTangent;
  }
  return path..close();
}

/// The painter and clipper read one outline per motion sample.
class _DropletShape {
  _DropletShape(this.progress, this.press, this.drift);

  final double progress;
  final double press;
  final ValueListenable<double> drift;
  double? _time;
  Path? _outline;

  Path get outline {
    final time = drift.value;
    if (time != _time) {
      _time = time;
      _outline = _dropletPath(progress, press, time);
    }
    return _outline!;
  }

  bool matches(_DropletShape? previous) =>
      previous != null &&
      progress == previous.progress &&
      press == previous.press &&
      identical(drift, previous.drift);
}

class _DropletClipper extends CustomClipper<Path> {
  _DropletClipper(this.shape) : super(reclip: shape.drift);

  final _DropletShape shape;

  @override
  Path getClip(Size size) => shape.outline.transform(
    Matrix4.diagonal3Values(size.width, size.height, 1).storage,
  );

  @override
  bool shouldReclip(_DropletClipper oldClipper) =>
      !shape.matches(oldClipper.shape);
}

class _DropletDrift extends ConsumerStatefulWidget {
  const _DropletDrift({required this.moving, required this.builder});

  final bool moving;
  final Widget Function(ValueListenable<double> drift) builder;

  @override
  ConsumerState<_DropletDrift> createState() => _DropletDriftState();
}

class _DropletDriftState extends ConsumerState<_DropletDrift>
    with WidgetsBindingObserver {
  final _drift = ValueNotifier(0.0);
  late final _pacer = FramePacer(_advance, framesPerSecond: 15);
  _DropletViewportBox? _box;
  ScrollPosition? _scroll;
  ValueListenable<bool>? _interaction;
  var _base = 0.0;
  var _active = false;
  var _inView = false;
  var _measurementPending = false;
  late bool _foreground;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (!identical(_scroll, scroll)) {
      _scroll?.removeListener(_measureLater);
      _scroll = scroll?..addListener(_measureLater);
    }
    final interaction = AuroraMotionActivity.interactionOf(context);
    if (!identical(_interaction, interaction)) {
      _interaction?.removeListener(_retune);
      _interaction = interaction?..addListener(_retune);
      _retune();
    }
    _active = isPageActiveOf(context) && !_dropletMotionReduced(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void didUpdateWidget(_DropletDrift oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _retune() =>
      _pacer.framesPerSecond = _interaction?.value == true ? 10 : 15;

  void _sync() {
    final run =
        widget.moving &&
        _active &&
        _inView &&
        _foreground &&
        ref.read(appVisibleProvider);
    if (run == _pacer.isActive) return;
    if (run) {
      _base = _drift.value;
      _pacer.start();
    } else {
      _pacer.stop();
    }
  }

  void _advance(Duration elapsed) {
    if (_box?.inView != true) {
      _inView = false;
      _sync();
      return;
    }
    _drift.value =
        _base + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
  }

  void _measureLater() {
    if (_measurementPending) return;
    _measurementPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementPending = false;
      if (!mounted) return;
      _inView = _box?.inView == true;
      _sync();
    });
  }

  void _painted(_DropletViewportBox box) {
    _box = box;
    if (!_inView) _measureLater();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_measureLater);
    _interaction?.removeListener(_retune);
    _pacer.dispose();
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appVisibleProvider, (_, _) => _sync());
    return _DropletViewport(onPaint: _painted, child: widget.builder(_drift));
  }
}

class _DropletViewport extends SingleChildRenderObjectWidget {
  const _DropletViewport({required this.onPaint, required super.child});

  final ValueChanged<_DropletViewportBox> onPaint;

  @override
  _DropletViewportBox createRenderObject(BuildContext context) =>
      _DropletViewportBox(onPaint);

  @override
  void updateRenderObject(BuildContext context, _DropletViewportBox box) =>
      box.onPaint = onPaint;
}

class _DropletViewportBox extends RenderProxyBox {
  _DropletViewportBox(this.onPaint);

  ValueChanged<_DropletViewportBox> onPaint;

  bool get inView {
    if (!attached || !hasSize || size.isEmpty) return false;
    for (RenderObject? node = this; node != null; node = node.parent) {
      if (node is RenderOffstage && node.offstage ||
          node is RenderOpacity && node.opacity == 0) {
        return false;
      }
    }
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport case final RenderBox box) {
      return MatrixUtils.transformRect(
        getTransformTo(box),
        paintBounds,
      ).overlaps(Offset.zero & box.size);
    }
    return true;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint(this);
    super.paint(context, offset);
  }
}
