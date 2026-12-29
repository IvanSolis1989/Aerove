import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/foreground_ink.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/shape.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/theme_data.dart';
import 'package:prism_ui/typography.dart';

/// How a [Slider] looks. It gets the box the slider laid out at, how far along
/// the thumb is, from 0 to 1 in reading direction, and how active it is.
abstract class SliderShape {
  const SliderShape();

  double get height;

  /// How far from either end of the box the thumb's center stops.
  double get thumbInset;

  void paint(
    Canvas canvas,
    Size size, {
    required double value,
    required double activation,
    required bool enabled,
    required int? divisions,
    required TextDirection textDirection,
  });
}

/// A value along a track, dragged or tapped to, or moved with the arrow keys.
class Slider extends StatefulWidget {
  const Slider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.shape,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;

  /// Shown over the thumb while it moves.
  final String? label;

  /// Defaults to a gapped track with a bar for a thumb.
  final SliderShape? shape;

  @override
  State<Slider> createState() => _SliderState();
}

class _SliderState extends State<Slider> with SingleTickerProviderStateMixin {
  static const _activationDuration = Duration(milliseconds: 100);

  late final _activation = AnimationController(
    vsync: this,
    duration: _activationDuration,
  );
  late final _actions = <Type, Action<Intent>>{
    _AdjustIntent: CallbackAction<_AdjustIntent>(
      onInvoke: (intent) => _adjust(intent.direction),
    ),
  };
  double? _dragValue;

  bool get _enabled => widget.onChanged != null;

  double get _range => widget.max - widget.min;

  double get _normalized =>
      _range == 0 ? 0 : ((widget.value - widget.min) / _range).clamp(0.0, 1.0);

  @override
  void dispose() {
    _activation.dispose();
    super.dispose();
  }

  double _snapped(double normalized) {
    final divisions = widget.divisions;
    final clamped = normalized.clamp(0.0, 1.0);
    final fraction = divisions == null
        ? clamped
        : (clamped * divisions).round() / divisions;
    return widget.min + fraction * _range;
  }

  double _normalizedAt(Offset local, Size size, double inset) {
    final extent = size.width - inset * 2;
    if (extent <= 0) {
      return 0;
    }
    final t = (local.dx - inset) / extent;
    return Directionality.of(context) == TextDirection.rtl ? 1 - t : t;
  }

  void _set(double normalized) {
    final value = _snapped(normalized);
    _dragValue = value;
    if (value != widget.value) {
      widget.onChanged?.call(value);
    }
  }

  void _start(Offset local, Size size, double inset) {
    _activation.forward();
    _set(_normalizedAt(local, size, inset));
  }

  void _end() {
    _activation.reverse();
    final value = _dragValue;
    _dragValue = null;
    if (value != null) {
      widget.onChangeEnd?.call(value);
    }
  }

  void _adjust(int direction) {
    if (!_enabled) {
      return;
    }
    final step = 1 / (widget.divisions ?? 10);
    final value = _snapped(_normalized + step * direction);
    if (value != widget.value) {
      widget.onChanged?.call(value);
      widget.onChangeEnd?.call(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass =
        widget.shape == null &&
        LiquidGlassScope.of(context) &&
        !MediaQuery.highContrastOf(context);
    final shape =
        widget.shape ??
        _GappedSliderShape(
          context,
          glass: glass,
          optical: _enabled && GlassControlFill.enabledOf(context),
        );
    final textDirection = Directionality.of(context);
    final towardEnd = textDirection == TextDirection.ltr ? 1 : -1;
    final step = 1 / (widget.divisions ?? 10);
    final percent = (_normalized * 100).round();
    return Semantics(
      slider: true,
      enabled: _enabled,
      value: '$percent%',
      increasedValue:
          '${((_normalized + step).clamp(0.0, 1.0) * 100).round()}%',
      decreasedValue:
          '${((_normalized - step).clamp(0.0, 1.0) * 100).round()}%',
      onIncrease: _enabled ? () => _adjust(1) : null,
      onDecrease: _enabled ? () => _adjust(-1) : null,
      child: FocusableActionDetector(
        enabled: _enabled,
        actions: _actions,
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): _AdjustIntent(
            towardEnd,
          ),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): _AdjustIntent(
            -towardEnd,
          ),
        },
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: SizedBox(
          height: shape.height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final inset = shape.thumbInset;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: _enabled
                    ? (details) => _start(details.localPosition, size, inset)
                    : null,
                onHorizontalDragUpdate: _enabled
                    ? (details) => _set(
                        _normalizedAt(details.localPosition, size, inset),
                      )
                    : null,
                onHorizontalDragEnd: _enabled ? (_) => _end() : null,
                onHorizontalDragCancel: _enabled ? _end : null,
                onTapDown: _enabled
                    ? (details) => _start(details.localPosition, size, inset)
                    : null,
                onTapUp: _enabled ? (_) => _end() : null,
                onTapCancel: _enabled ? _end : null,
                child: RepaintBoundary(
                  child: _paintSlider(
                    context,
                    shape,
                    size,
                    textDirection,
                    glass,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _paintSlider(
    BuildContext context,
    SliderShape shape,
    Size size,
    TextDirection textDirection,
    bool glass,
  ) {
    final colors = context.colorScheme;
    final painting = CustomPaint(
      size: size,
      painter: _SliderPainter(
        shape: shape,
        value: _normalized,
        enabled: _enabled,
        divisions: widget.divisions,
        textDirection: textDirection,
        label: widget.divisions == null ? null : widget.label,
        labelStyle: AppTextStyle.subheadline
            .of(context, emphasized: true)
            .copyWith(
              color: glass ? colors.onSurface : colors.onInverseSurface,
            ),
        labelColor: glass
            ? SurfaceLevel.floatingOf(colors).colorOf(colors)
            : colors.inverseSurface,
        textScaler: MediaQuery.textScalerOf(context),
        activation: _activation,
      ),
    );
    final track = shape is _GappedSliderShape && shape.optical
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: GlassControlFill(
                  source: colors.primary,
                  mark: colors.onPrimary,
                  child: CustomPaint(
                    painter: _SliderAccentPainter(
                      shape: shape,
                      value: _normalized,
                      textDirection: textDirection,
                      activation: _activation,
                    ),
                  ),
                ),
              ),
              painting,
            ],
          )
        : painting;
    if (!glass) {
      return track;
    }
    final inset = shape.thumbInset;
    final position = textDirection == TextDirection.ltr
        ? _normalized
        : 1 - _normalized;
    final x = inset + (size.width - inset * 2) * position;
    final alpha = _enabled ? 1.0 : 0.4;
    final knob = colors.brightness == Brightness.dark
        ? colors.inverseSurface
        : SurfaceLevel.card.colorOf(colors);
    final thumb = GlassSurfaceScope.of(context)
        ? DecoratedBox(
            decoration: ShapeDecoration(
              shape: AppShape.full,
              color: knob.withValues(alpha: alpha),
              shadows: [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: 0.18 * alpha),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
          )
        : LiquidGlass(
            style: LiquidGlassStyle.regular(
              colors,
            ).copyWith(blur: 0, tint: knob.withValues(alpha: 0.6 * alpha)),
          );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        track,
        Positioned.fromRect(
          rect: Rect.fromCenter(
            center: Offset(x, size.height / 2),
            width: _GappedSliderShape.glassThumb.width,
            height: _GappedSliderShape.glassThumb.height,
          ),
          child: thumb,
        ),
      ],
    );
  }
}

class _AdjustIntent extends Intent {
  const _AdjustIntent(this.direction);

  final int direction;
}

class _SliderPainter extends CustomPainter {
  _SliderPainter({
    required this.shape,
    required this.value,
    required this.enabled,
    required this.divisions,
    required this.textDirection,
    required this.label,
    required this.labelStyle,
    required this.labelColor,
    required this.textScaler,
    required this.activation,
  }) : super(repaint: activation);

  final SliderShape shape;
  final double value;
  final bool enabled;
  final int? divisions;
  final TextDirection textDirection;
  final String? label;
  final TextStyle labelStyle;
  final Color labelColor;
  final TextScaler textScaler;
  final Animation<double> activation;

  static const _labelPadding = 8.0;
  static const _labelHeight = 32.0;
  static const _labelGap = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    shape.paint(
      canvas,
      size,
      value: value,
      activation: activation.value,
      enabled: enabled,
      divisions: divisions,
      textDirection: textDirection,
    );
    final label = this.label;
    if (label == null || activation.value == 0) {
      return;
    }
    final painter = TextPainter(
      text: TextSpan(text: label, style: labelStyle),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final inset = shape.thumbInset;
    final t = textDirection == TextDirection.ltr ? value : 1 - value;
    final x = inset + (size.width - inset * 2) * t;
    final width = painter.width + _labelPadding * 2;
    final rect = Rect.fromLTWH(
      x - width / 2,
      -_labelGap - _labelHeight,
      width,
      _labelHeight,
    );
    canvas.save();
    canvas.translate(rect.center.dx, rect.bottom);
    canvas.scale(activation.value);
    canvas.translate(-rect.center.dx, -rect.bottom);
    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndRadius(
        rect,
        const Radius.circular(AppCorner.md),
      ),
      Paint()..color = labelColor,
    );
    painter.paint(
      canvas,
      Offset(rect.left + _labelPadding, rect.center.dy - painter.height / 2),
    );
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(_SliderPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.value != value ||
      oldDelegate.enabled != enabled ||
      oldDelegate.divisions != divisions ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.label != label ||
      oldDelegate.labelStyle != labelStyle ||
      oldDelegate.labelColor != labelColor;
}

class _SliderAccentPainter extends CustomPainter {
  _SliderAccentPainter({
    required this.shape,
    required this.value,
    required this.textDirection,
    required this.activation,
  }) : super(repaint: activation);

  final _GappedSliderShape shape;
  final double value;
  final TextDirection textDirection;
  final Animation<double> activation;

  @override
  void paint(Canvas canvas, Size size) => shape.paint(
    canvas,
    size,
    value: value,
    activation: activation.value,
    enabled: true,
    divisions: null,
    textDirection: textDirection,
    accentOnly: true,
  );

  @override
  bool shouldRepaint(_SliderAccentPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.value != value ||
      oldDelegate.textDirection != textDirection;
}

class _GappedSliderShape extends SliderShape {
  _GappedSliderShape(
    BuildContext context, {
    required this.glass,
    required this.optical,
  }) : _colors = context.colorScheme;

  final ColorScheme _colors;
  final bool glass;
  final bool optical;
  static const glassThumb = Size(12, 32);

  static const _trackHeight = 16.0;
  static const _thumbHeight = 44.0;
  static const _restWidth = 4.0;
  static const _activeWidth = 2.0;
  static const _gap = 6.0;
  static const _outerRadius = Radius.circular(_trackHeight / 2);
  static const _innerRadius = Radius.circular(2);
  static const _tickRadius = 2.0;

  @override
  double get height => _thumbHeight;

  @override
  double get thumbInset => (glass ? glassThumb.width : _restWidth) / 2;

  void _paintTrack(
    Canvas canvas,
    Rect rect,
    Color color, {
    required bool roundsLeft,
    required bool roundsRight,
  }) {
    if (rect.width <= 0) {
      return;
    }
    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndCorners(
        rect,
        topLeft: roundsLeft ? _outerRadius : _innerRadius,
        bottomLeft: roundsLeft ? _outerRadius : _innerRadius,
        topRight: roundsRight ? _outerRadius : _innerRadius,
        bottomRight: roundsRight ? _outerRadius : _innerRadius,
      ),
      Paint()..color = color,
    );
  }

  @override
  void paint(
    Canvas canvas,
    Size size, {
    required double value,
    required double activation,
    required bool enabled,
    required int? divisions,
    required TextDirection textDirection,
    bool accentOnly = false,
  }) {
    final ltr = textDirection == TextDirection.ltr;
    final top = (size.height - _trackHeight) / 2;
    final bottom = top + _trackHeight;
    final travel = size.width - thumbInset * 2;
    final x = thumbInset + travel * (ltr ? value : 1 - value);
    final active = glass
        ? (enabled ? _colors.primary : _colors.onSurface).withValues(
            alpha: enabled ? 0.5 : 0.2,
          )
        : enabled
        ? _colors.primary
        : _colors.onSurface.withValues(alpha: 0.38);
    final inactive = glass
        ? glassFillOf(_colors).withValues(alpha: enabled ? 0.13 : 0.052)
        : enabled
        ? _colors.secondaryContainer
        : _colors.onSurface.withValues(alpha: 0.12);
    final thumbWidth = glass
        ? glassThumb.width
        : _restWidth + (_activeWidth - _restWidth) * activation;
    final gap = glass ? 3.0 : _gap;
    final leftEnd = x - thumbWidth / 2 - gap;
    final rightStart = x + thumbWidth / 2 + gap;
    if (!optical || accentOnly == ltr) {
      _paintTrack(
        canvas,
        Rect.fromLTRB(0, top, leftEnd, bottom),
        ltr ? active : inactive,
        roundsLeft: true,
        roundsRight: false,
      );
    }
    if (!optical || accentOnly != ltr) {
      _paintTrack(
        canvas,
        Rect.fromLTRB(rightStart, top, size.width, bottom),
        ltr ? inactive : active,
        roundsLeft: false,
        roundsRight: true,
      );
    }
    if (glass) {
      return;
    }
    if (divisions != null && divisions > 0) {
      final activeTick = enabled ? _colors.onPrimary : _colors.onInverseSurface;
      final inactiveTick = enabled
          ? _colors.onSecondaryContainer
          : _colors.onSurface;
      for (var i = 0; i <= divisions; i++) {
        final tickX = thumbInset + travel * (i / divisions);
        if (tickX > leftEnd - _tickRadius && tickX < rightStart + _tickRadius) {
          continue;
        }
        final isLeft = tickX < x;
        canvas.drawCircle(
          Offset(tickX, size.height / 2),
          _tickRadius,
          Paint()..color = isLeft == ltr ? activeTick : inactiveTick,
        );
      }
    }
    if (optical && !accentOnly) {
      return;
    }
    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, size.height / 2),
          width: thumbWidth,
          height: _thumbHeight,
        ),
        const Radius.circular(AppCorner.full),
      ),
      Paint()
        ..color = enabled
            ? _colors.primary
            : _colors.onSurface.withValues(alpha: 0.38),
    );
  }
}
