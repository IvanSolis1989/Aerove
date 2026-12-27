part of 'usage_shared.dart';

const _usageSpring = SpringDescription(mass: 1, stiffness: 285, damping: 31);

class _UsageProxyRing extends StatefulWidget {
  const _UsageProxyRing({required this.percent});

  final int percent;

  @override
  State<_UsageProxyRing> createState() => _UsageProxyRingState();
}

class _UsageProxyRingState extends State<_UsageProxyRing>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController.unbounded(
    value: widget.percent / 100,
    vsync: this,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.disableAnimations) _progress.value = widget.percent / 100;
  }

  @override
  void didUpdateWidget(covariant _UsageProxyRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.percent == oldWidget.percent) return;
    final target = widget.percent / 100;
    if (context.disableAnimations) {
      _progress.value = target;
    } else {
      _progress.animateWith(
        SpringSimulation(
          _usageSpring,
          _progress.value,
          target,
          _progress.velocity,
          snapToEnd: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Semantics(
      label: context.appLocalizations.usageProxyShare(widget.percent),
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 66,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _progress,
            builder: (context, _) {
              final value = _progress.value.clamp(0.0, 1.0);
              return Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.square(
                    dimension: 62,
                    child: CustomPaint(
                      painter: _UsageRingPainter(
                        value,
                        colorScheme.primary,
                        SurfaceLevel.inset.colorOf(colorScheme),
                      ),
                    ),
                  ),
                  Text(
                    '${(value * 100).round()}%',
                    style: AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .toTabular,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _UsageRingPainter extends CustomPainter {
  const _UsageRingPainter(this.value, this.color, this.trackColor);

  final double value;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 7.0;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = trackColor;
    canvas.drawCircle(center, radius, brush);
    if (value == 0) return;
    brush.color = color;
    if (value == 1) {
      canvas.drawCircle(center, radius, brush);
    } else {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * value,
        false,
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _UsageRingPainter oldDelegate) =>
      value != oldDelegate.value ||
      color != oldDelegate.color ||
      trackColor != oldDelegate.trackColor;
}

class UsageBars extends StatefulWidget {
  const UsageBars({
    super.key,
    required this.range,
    required this.bars,
    required this.selected,
    this.onSelect,
  });

  final UsageRange range;
  final List<UsageSum> bars;
  final int? selected;
  final ValueChanged<int>? onSelect;

  @override
  State<UsageBars> createState() => _UsageBarsState();
}

class _UsageBarsState extends State<UsageBars>
    with SingleTickerProviderStateMixin {
  static const _slots = 31;
  static const _labelHeight = 19.0;
  static const _maxBarHeight = 64.0;

  final _motion = List.generate(_slots, (_) => _UsageColumnMotion());
  final _clock = ValueNotifier(0.0);
  late final Ticker _ticker = createTicker(_tick);
  double _origin = 0;
  double? _width;
  UsageRange? _range;
  List<UsageSum>? _bars;
  bool? _reduceMotion;

  int _slot(int index) => ((index + 0.5) * _slots / widget.bars.length).floor();

  void _tick(Duration elapsed) {
    final time =
        _origin + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_motion.every((column) => column.settled(time))) _ticker.stop();
    _clock.value = time;
  }

  void _updateColumns(double width, double spacing, bool reduceMotion) {
    final snap = width != _width || reduceMotion;
    if (width == _width &&
        _range == widget.range &&
        listEquals(_bars, widget.bars) &&
        _reduceMotion == reduceMotion) {
      return;
    }
    _width = width;
    _range = widget.range;
    _bars = widget.bars;
    _reduceMotion = reduceMotion;
    final bars = widget.bars;
    final time = _clock.value;
    final peak = bars.fold(0, (peak, bar) => math.max(peak, bar.total));
    final barWidth = bars.isEmpty
        ? 0.0
        : math.max(0.0, (width - spacing * (bars.length - 1)) / bars.length);
    final targets = {for (var i = 0; i < bars.length; i++) _slot(i): i};

    for (final (slot, column) in _motion.indexed) {
      final index = targets[slot];
      if (index == null) {
        final center = (column.left.at(time) + column.right.at(time)) / 2;
        column.move(center, center, 0, 0, time, snap: snap);
      } else {
        final left = index * (barWidth + spacing);
        final total = peak == 0
            ? 0.0
            : _maxBarHeight * bars[index].total / peak;
        final proxy = peak == 0
            ? 0.0
            : _maxBarHeight * bars[index].proxy / peak;
        column.move(left, left + barWidth, total, proxy, time, snap: snap);
      }
    }

    if (snap) {
      _ticker.stop();
    } else if (!_ticker.isActive &&
        _motion.any((column) => !column.settled(time))) {
      _origin = time;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final range = widget.range;
    final spacing = range.period == UsagePeriod.week ? 8.0 : 2.0;
    final colorScheme = context.colorScheme;
    final material = MaterialLocalizations.of(context);
    final selected = widget.selected;
    final onSelect = widget.onSelect;
    final direction = Directionality.of(context);
    final secondary = DashboardColors.of(context).series2;
    final reduceMotion = context.disableAnimations;
    return SizedBox(
      height: 92,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _updateColumns(constraints.maxWidth, spacing, reduceMotion);
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                bottom: _labelHeight,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _UsageColumnsPainter(
                      columns: _motion,
                      clock: _clock,
                      selected: selected == null ? null : _slot(selected),
                      proxy: colorScheme.primary,
                      direct: secondary,
                      direction: direction,
                    ),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: spacing,
                children: [
                  for (var index = 0; index < widget.bars.length; index++)
                    Expanded(
                      child: Semantics(
                        label: usageBarTitle(context, range, index),
                        selected: selected == index,
                        button: onSelect != null,
                        child: InkWell(
                          customBorder: AppShape.sm,
                          onTap: onSelect == null
                              ? null
                              : () => onSelect(index),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: SizedBox(
                              height: 14,
                              child: Text(
                                _barLabel(
                                  range,
                                  index,
                                  material.narrowWeekdays,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                textAlign: TextAlign.center,
                                style: AppTextStyle.caption2
                                    .of(context)
                                    .copyWith(
                                      color: selected == index
                                          ? colorScheme.onSurface
                                          : colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  String _barLabel(UsageRange range, int index, List<String> narrowWeekdays) =>
      switch (range.period) {
        UsagePeriod.day => index % 6 == 0 ? '$index' : '',
        UsagePeriod.week => narrowWeekdays[range.dateOfBar(index).weekday % 7],
        UsagePeriod.month =>
          index == 0 ||
                  range.dateOfBar(index).day % 5 == 0 ||
                  index == range.barCount - 1
              ? '${range.dateOfBar(index).day}'
              : '',
      };
}

class _UsageColumnsPainter extends CustomPainter {
  _UsageColumnsPainter({
    required this.columns,
    required this.clock,
    required this.selected,
    required this.proxy,
    required this.direct,
    required this.direction,
  }) : super(repaint: clock);

  final List<_UsageColumnMotion> columns;
  final ValueNotifier<double> clock;
  final int? selected;
  final Color proxy;
  final Color direct;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final time = clock.value;
    final paint = Paint();
    final rtl = direction == TextDirection.rtl;
    for (final (slot, column) in columns.indexed) {
      final left = column.left.at(time).clamp(0.0, size.width);
      final right = column.right.at(time).clamp(0.0, size.width);
      final height = column.total.at(time).clamp(0.0, size.height);
      if (right <= left || height <= 0) continue;
      final top = size.height - height;
      final rect = Rect.fromLTRB(
        rtl ? size.width - right : left,
        top,
        rtl ? size.width - left : right,
        size.height,
      );
      final shape = AppRadius.top(AppCorner.sm).toRSuperellipse(rect);
      final alpha = selected == null || selected == slot ? 1.0 : 0.45;
      final proxyHeight = column.proxy.at(time).clamp(0.0, height);
      canvas.drawRSuperellipse(
        shape,
        paint..color = direct.withValues(alpha: alpha),
      );
      if (proxyHeight > 0) {
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(
            rect.left,
            rect.top,
            rect.right,
            rect.top + proxyHeight,
          ),
        );
        canvas.drawRSuperellipse(
          shape,
          paint..color = proxy.withValues(alpha: alpha),
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _UsageColumnsPainter oldDelegate) => true;
}

class _UsageColumnMotion {
  final left = _UsageValue();
  final right = _UsageValue();
  final total = _UsageValue();
  final proxy = _UsageValue();

  bool settled(double time) =>
      left.settled(time) &&
      right.settled(time) &&
      total.settled(time) &&
      proxy.settled(time);

  void move(
    double start,
    double end,
    double height,
    double proxied,
    double time, {
    required bool snap,
  }) {
    final hidden = total.at(time) <= 0 && total.target <= 0;
    left.move(start, time, snap: snap || hidden);
    right.move(end, time, snap: snap || hidden);
    total.move(height, time, snap: snap);
    proxy.move(proxied, time, snap: snap);
  }
}

class _UsageValue {
  double target = 0;
  double _origin = 0;
  SpringSimulation? _motion;

  double at(double time) => _motion?.x(time - _origin) ?? target;

  bool settled(double time) => _motion?.isDone(time - _origin) ?? true;

  void move(double value, double time, {required bool snap}) {
    if (snap) {
      target = value;
      _motion = null;
    } else if (value != target) {
      _motion = SpringSimulation(
        _usageSpring,
        at(time),
        value,
        _motion?.dx(time - _origin) ?? 0,
        snapToEnd: true,
      );
      _origin = time;
      target = value;
    }
  }
}
