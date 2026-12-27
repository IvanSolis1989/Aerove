part of 'current_outbound.dart';

class _FlagTurn extends StatefulWidget {
  const _FlagTurn({
    required this.flag,
    required this.size,
    required this.enabled,
    required this.checking,
    required this.rest,
  });

  final String? flag;
  final double size;
  final bool enabled;
  final bool checking;
  final Widget Function(String? flag) rest;

  @override
  State<_FlagTurn> createState() => _FlagTurnState();
}

class _FlagTurnState extends State<_FlagTurn>
    with SingleTickerProviderStateMixin {
  final _frontKey = GlobalKey();
  final _backKey = GlobalKey();
  AnimationController? _turn;
  String? _lastFlag;
  String? _from;
  _FlagGlobe? _globe;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    _lastFlag = widget.flag;
  }

  @override
  void didUpdateWidget(_FlagTurn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.size != oldWidget.size) {
      _clear();
      _lastFlag = widget.flag;
      return;
    }
    final flag = widget.flag;
    if (widget.checking || flag == null) {
      _clear();
      return;
    }
    if (flag == _lastFlag) return;
    final beforeHalf = _globe == null || _turn!.value < 0.5;
    final previous = (beforeHalf ? _from : null) ?? _lastFlag;
    _clear();
    _lastFlag = flag;
    if (previous == null || previous == flag) return;
    _from = previous;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        unawaited(_prepare(generation));
      }
    });
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) setState(_clear);
  }

  void _clear() {
    _generation++;
    _turn?.stop();
    _from = null;
    _globe?.dispose();
    _globe = null;
  }

  Future<void> _prepare(int generation) async {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final front = _frontKey.currentContext?.findRenderObject();
    final back = _backKey.currentContext?.findRenderObject();
    final textures = <ui.Image>[];
    try {
      if (front is! RenderRepaintBoundary || back is! RenderRepaintBoundary) {
        return;
      }
      textures.add(front.toImageSync(pixelRatio: ratio));
      textures.add(back.toImageSync(pixelRatio: ratio));
      final program = await ui.FragmentProgram.fromAsset(
        ClientAssets.key('shaders/flag_globe.frag'),
      );
      for (var index = 0; index < 2; index++) {
        if (!mounted || generation != _generation) return;
        final texture = await _uploadFlag(textures[index]);
        textures[index].dispose();
        textures[index] = texture;
      }
      if (!mounted || generation != _generation) return;
      final globe = _FlagGlobe(
        program.fragmentShader(),
        textures[0],
        textures[1],
      );
      textures.clear();
      final turn = _turn ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1008),
      )..addStatusListener(_onStatus);
      setState(() => _globe = globe);
      unawaited(turn.forward(from: 0));
    } catch (error) {
      commonPrint.log(
        'Exit flag animation unavailable: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    } finally {
      for (final texture in textures) {
        texture.dispose();
      }
      if (mounted && generation == _generation && _globe == null) {
        setState(_clear);
      }
    }
  }

  Future<ui.Image> _uploadFlag(ui.Image source) async {
    // Uploading pixels keeps the texture upright on Impeller OpenGL.
    final bytes = await source.toByteData();
    if (bytes == null) throw const FormatException('Flag texture unavailable');
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    try {
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: source.width,
        height: source.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      try {
        final codec = await descriptor.instantiateCodec();
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  @override
  void dispose() {
    _clear();
    _turn?.dispose();
    super.dispose();
  }

  Widget _texture(String flag, GlobalKey key) => ColorFiltered(
    colorFilter: const ColorFilter.mode(Colors.transparent, BlendMode.srcIn),
    child: RepaintBoundary(
      key: key,
      child: EmojiCover(flag, size: widget.size),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final from = _from;
    final globe = _globe;
    final flag = widget.flag;
    if (from == null || flag == null) {
      return ExcludeSemantics(
        child: widget.rest(
          widget.checking && flag != null ? _lastFlag ?? flag : flag,
        ),
      );
    }
    return ExcludeSemantics(
      child: globe != null
          ? RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('exit-flag-globe'),
                painter: _FlagGlobePainter(globe, _turn!),
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                _texture(from, _frontKey),
                _texture(flag, _backKey),
                widget.rest(from),
              ],
            ),
    );
  }
}

class _FlagGlobe {
  const _FlagGlobe(this.shader, this.front, this.back);

  final ui.FragmentShader shader;
  final ui.Image front;
  final ui.Image back;

  void dispose() {
    shader.dispose();
    front.dispose();
    back.dispose();
  }
}

class _FlagGlobePainter extends CustomPainter {
  _FlagGlobePainter(this.globe, this.progress) : super(repaint: progress);

  final _FlagGlobe globe;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final turn = Curves.easeInOutCubic.transform(progress.value);
    final swell = math.sin(turn * math.pi);
    final shader = globe.shader
      ..setFloat(0, size.shortestSide)
      ..setFloat(1, turn * math.pi)
      ..setFloat(2, swell)
      ..setImageSampler(0, globe.front, filterQuality: FilterQuality.medium)
      ..setImageSampler(1, globe.back, filterQuality: FilterQuality.medium);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_FlagGlobePainter oldDelegate) =>
      globe != oldDelegate.globe || progress != oldDelegate.progress;
}
