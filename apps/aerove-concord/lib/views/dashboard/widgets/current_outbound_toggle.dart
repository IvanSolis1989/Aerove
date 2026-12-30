import 'dart:math' as math;
import 'dart:ui' show clampDouble, lerpDouble;

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/common/surface_material.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/frame_pacer.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderOffstage, RenderOpacity, RenderProxyBox;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/shapes/shapes.dart' hide Cubic;

import 'card.dart';

part 'outbound_droplet.dart';

const outboundMorphDuration = Duration(milliseconds: 450);
const _stateDuration = Duration(milliseconds: 150);

final _startMorph = Morph(MaterialShapes.circle, MaterialShapes.cookie9Sided);

Path _morphPath(double progress) => _startMorph.toPath(progress: progress);

double _morphTurn(double progress) => progress * 2 * math.pi / 9;

Widget _sampleStartFill({
  required Color color,
  required Color mark,
  required CustomPainter painter,
  double overhang = 0,
}) => Positioned.fill(
  left: -overhang,
  top: -overhang,
  right: -overhang,
  bottom: -overhang,
  child: GlassControlFill(
    source: color,
    mark: mark,
    child: Padding(
      padding: EdgeInsets.all(overhang),
      child: CustomPaint(painter: painter),
    ),
  ),
);

Widget _sampleStartFace({
  required Widget fill,
  CustomPainter? shadow,
  CustomPainter? overlay,
  Widget? disc,
  required Widget child,
}) {
  final content = Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      fill,
      if (overlay != null)
        Positioned.fill(child: CustomPaint(painter: overlay)),
      ?disc,
      child,
    ],
  );
  return shadow == null
      ? content
      : CustomPaint(painter: shadow, child: content);
}

/// What the start buttons share: the tap, the name they announce, and the M3
/// state layer, which each paints inside its shape: the card's decoration
/// covers the button, so ink on the card would never show.
class _StartPress extends ConsumerStatefulWidget {
  const _StartPress({
    required this.running,
    required this.suspended,
    this.elastic = true,
    required this.builder,
  });

  final bool running;
  final bool suspended;
  final bool elastic;
  final Widget Function(double overlay, BorderSide? ring, bool pressed) builder;

  @override
  ConsumerState<_StartPress> createState() => _StartPressState();
}

class _StartPressState extends ConsumerState<_StartPress> {
  var _hovered = false;
  var _focused = false;
  var _pressed = false;

  double get _overlay => _focused
      ? 0.1
      : _hovered
      ? 0.08
      : 0;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final ring = _focused
        ? focusRingSide(colorScheme, fill: colorScheme.primary, standsOff: true)
        : null;
    final requested =
        ref.watch(androidServiceViewProvider.select((s) => s.last?.wanted)) ??
        widget.running;
    final tooltip = widget.suspended
        ? appLocalizations.suspended
        : requested
        ? appLocalizations.stop
        : appLocalizations.start;
    final feedback = TweenAnimationBuilder<double>(
      tween: Tween(end: _overlay),
      duration: context.motionDuration(_stateDuration),
      builder: (_, overlay, _) => widget.builder(overlay, ring, _pressed),
    );
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: true,
        label: tooltip,
        child: PressRegion(
          onTap: () => ref.read(commonActionProvider.notifier).toggleRunning(),
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          onPressChange: (value) => setState(() => _pressed = value),
          child: widget.elastic ? ElasticPress(child: feedback) : feedback,
        ),
      ),
    );
  }
}

/// A circle with a play glyph while stopped that grows the cookie-9 of a
/// running tunnel, the way the M3 Expressive loader morphs between shapes.
class OutboundStartToggle extends StatefulWidget {
  const OutboundStartToggle({
    super.key,
    required this.size,
    required this.running,
    required this.suspended,
    this.droplet = false,
  });

  final double size;
  final bool running;
  final bool suspended;
  final bool droplet;

  @override
  State<OutboundStartToggle> createState() => _OutboundStartToggleState();
}

class _OutboundStartToggleState extends State<OutboundStartToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: outboundMorphDuration,
    value: widget.running ? 1 : 0,
  );
  late final CurvedAnimation _progress = CurvedAnimation(
    parent: _controller,
    curve: widget.droplet ? _dropletSpring : Curves.easeOutBack,
    reverseCurve: widget.droplet ? _dropletFall : Curves.easeInCubic,
  );

  bool get _stillDroplet => widget.droplet && _dropletMotionReduced(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = context.motionDuration(outboundMorphDuration);
    if (_stillDroplet) _controller.value = widget.running ? 1 : 0;
  }

  @override
  void didUpdateWidget(OutboundStartToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.droplet != widget.droplet) {
      _progress
        ..curve = widget.droplet ? _dropletSpring : Curves.easeOutBack
        ..reverseCurve = widget.droplet ? _dropletFall : Curves.easeInCubic;
    }
    if (oldWidget.running != widget.running) {
      if (_stillDroplet) {
        _controller.value = widget.running ? 1 : 0;
      } else {
        widget.running ? _controller.forward() : _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _controller.dispose();
    super.dispose();
  }

  Widget _glyph(Color ink) => SizedBox.square(
    dimension: widget.size,
    child: Center(
      child: widget.suspended
          ? GlyphIcon(
              AppGlyphs.wifiOff,
              size: widget.size * 0.34,
              color: ink,
              fill: 1,
            )
          : TweenAnimationBuilder<double>(
              tween: Tween(end: widget.running ? 1 : 0),
              duration: _stillDroplet
                  ? Duration.zero
                  : context.motionDuration(outboundMorphDuration),
              curve: Curves.easeOutBack,
              builder: (_, progress, _) => GlyphIcon(
                AppGlyphs.playPause(progress),
                size: widget.size * 0.34,
                color: ink,
                fill: 1,
              ),
            ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final material = AeroAppearance.materialOf(context);
    final glass = widget.droplet && material != LiquidGlassMode.none;
    final sampleFill = !glass && GlassControlFill.enabledOf(context);
    final highlight =
        widget.droplet && !glass && !MediaQuery.highContrastOf(context);
    final fill = colorScheme.primary;
    final ink = glass ? colorScheme.onSurfaceVariant : colorScheme.onPrimary;
    final glyph = _glyph(ink);
    final pane = LiquidGlassStyle.regular(colorScheme).copyWith(
      tint: material == LiquidGlassMode.standard
          ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.15)
          : Colors.transparent,
    );
    Widget face(
      double overlay,
      BorderSide? ring,
      bool pressed,
      Widget? child, {
      ({ValueListenable<double> drift, double press})? skin,
    }) => AnimatedBuilder(
      animation: _progress,
      builder: (_, child) {
        final droplet = skin == null
            ? null
            : _DropletShape(_progress.value, skin.press, skin.drift);
        if (sampleFill) {
          return _sampleMorphFace(
            fill: fill,
            mark: ink,
            pressTint: ink.withValues(alpha: overlay),
            shadow: colorScheme.shadow.withValues(alpha: 0.14),
            ring: ring,
            droplet: droplet,
            highlight: highlight,
            child: GlassControlInk(
              fill: fill,
              mark: ink,
              child: DashboardInk(source: ink, child: child!),
            ),
          );
        }
        return CustomPaint(
          painter: _MorphPainter(
            progress: _progress.value,
            color: glass
                ? null
                : Color.alphaBlend(ink.withValues(alpha: overlay), fill),
            shadow: switch (material) {
              LiquidGlassMode.ultra when glass => Colors.transparent,
              LiquidGlassMode.standard when glass =>
                colorScheme.shadow.withValues(alpha: 0.14),
              _ => colorScheme.primary.withValues(alpha: 0.3),
            },
            ring: ring,
            droplet: droplet,
            highlight: highlight,
          ),
          child: glass
              ? LiquidGlass(
                  style: pane,
                  clipper: _DropletClipper(droplet!),
                  pressed: pressed,
                  child: DashboardInk(
                    source: ink,
                    background: pane.tint,
                    child: child!,
                  ),
                )
              : DashboardInk(
                  source: ink,
                  background: Color.alphaBlend(
                    ink.withValues(alpha: overlay),
                    fill,
                  ),
                  child: child!,
                ),
        );
      },
      child: child,
    );
    return _StartPress(
      running: widget.running,
      suspended: widget.suspended,
      elastic: !widget.droplet,
      builder: (overlay, ring, pressed) => widget.droplet
          ? _DropletDrift(
              moving: widget.running && !widget.suspended,
              builder: (drift) => TweenAnimationBuilder<double>(
                tween: Tween(end: pressed ? 1 : 0),
                duration: _stillDroplet
                    ? Duration.zero
                    : pressed
                    ? _dropletPressDuration
                    : _dropletReleaseDuration,
                curve: pressed ? Curves.easeOutCubic : _dropletSpring,
                builder: (_, press, child) => face(
                  overlay,
                  ring,
                  pressed,
                  child,
                  skin: (drift: drift, press: press),
                ),
                child: glyph,
              ),
            )
          : face(overlay, ring, pressed, glyph),
    );
  }

  Widget _sampleMorphFace({
    required Color fill,
    required Color mark,
    required Color pressTint,
    required Color shadow,
    required BorderSide? ring,
    required _DropletShape? droplet,
    required bool highlight,
    required Widget child,
  }) {
    final progress = _progress.value;
    final outline = droplet == null ? _morphPath(progress) : null;
    _MorphPainter painter({
      Color? fill,
      Color? shadow,
      BorderSide? ring,
      bool light = false,
    }) => _MorphPainter(
      progress: progress,
      outline: outline,
      color: fill,
      shadow: shadow ?? Colors.transparent,
      ring: ring,
      droplet: droplet,
      highlight: light,
    );
    return _sampleStartFace(
      shadow: painter(shadow: shadow),
      fill: _sampleStartFill(
        color: fill,
        mark: mark,
        painter: painter(fill: fill),
      ),
      overlay: pressTint.a > 0 || ring != null || highlight
          ? painter(
              fill: pressTint.a > 0 ? pressTint : null,
              ring: ring,
              light: highlight,
            )
          : null,
      child: child,
    );
  }
}

class _MorphPainter extends CustomPainter {
  _MorphPainter({
    required this.progress,
    this.color,
    this.shadow = Colors.transparent,
    this.ring,
    this.droplet,
    this.outline,
    this.highlight = false,
  }) : super(repaint: droplet?.drift);

  static const _shadowOffset = Offset(0, 6);
  static const _shadowBlur = 14.0;

  final double progress;
  final Color? color;
  final Color shadow;
  final BorderSide? ring;
  final _DropletShape? droplet;
  final Path? outline;
  final bool highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final path = droplet?.outline ?? outline ?? _morphPath(progress);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(droplet == null ? _morphTurn(progress) : 0)
      ..scale(size.width, size.height)
      ..translate(-0.5, -0.5);
    if (shadow.a > 0) {
      canvas
        ..save()
        ..translate(
          _shadowOffset.dx / size.width,
          _shadowOffset.dy / size.height,
        )
        ..drawPath(
          path,
          Paint()
            ..color = shadow
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              _shadowBlur / 2 / size.width,
            ),
        )
        ..restore();
    }
    if (color case final fill?) {
      canvas.drawPath(path, Paint()..color = fill);
    }
    if (highlight) {
      canvas.drawPath(path, Paint()..shader = _solidDropletHighlight);
    }
    if (ring case final ring?) {
      strokeUnitShape(canvas, path, size.width, ring);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MorphPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.shadow != shadow ||
      oldDelegate.ring != ring ||
      oldDelegate.highlight != highlight ||
      !(droplet?.matches(oldDelegate.droplet) ?? oldDelegate.droplet == null);
}

const _bloomSpan = Duration(milliseconds: 500);
const _discDelay = Duration(milliseconds: 40);
const _closeDuration = Duration(milliseconds: 420);
const _bloomCurve = Cubic(0.3, 1.25, 0.5, 1);

final _bloomDuration = _bloomSpan + _discDelay;

// How far through its own opening a layer that waits [delay] is at [time].
double _layerAt(double time, [Duration delay = Duration.zero]) {
  final elapsed = time * _bloomDuration.inMicroseconds - delay.inMicroseconds;
  return _bloomCurve.transform(
    clampDouble(elapsed / _bloomSpan.inMicroseconds, 0, 1),
  );
}

class BloomStartToggle extends StatefulWidget {
  const BloomStartToggle({
    super.key,
    required this.size,
    required this.running,
    required this.suspended,
  });

  static const overhang = (_BloomPainter.cookieSize - 1) / 2;

  static const closedShare = 0.92;

  final double size;
  final bool running;
  final bool suspended;

  @override
  State<BloomStartToggle> createState() => _BloomStartToggleState();
}

class _BloomStartToggleState extends State<BloomStartToggle>
    with SingleTickerProviderStateMixin {
  static const _glyphShare = 0.26;

  // The disc has grown past the glyph by here, so the glyph takes the color
  // that reads on it.
  static const _glyphOnDisc = 0.6;

  late final _controller = AnimationController(
    vsync: this,
    value: widget.running ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller
      ..duration = context.motionDuration(_bloomDuration)
      ..reverseDuration = context.motionDuration(_closeDuration);
  }

  @override
  void didUpdateWidget(BloomStartToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) {
      widget.running ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final card = DashboardColors.of(context).card;
    final primary = colorScheme.primary;
    final ink = colorScheme.onPrimary;
    final sampleFill = GlassControlFill.enabledOf(context);
    final size = widget.size;
    final glyph = widget.suspended ? AppGlyphs.wifiOff : AppGlyphs.power;
    return _StartPress(
      running: widget.running,
      suspended: widget.suspended,
      builder: (overlay, ring, _) => AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final time = _controller.value;
          final cookie = _layerAt(time);
          final disc = _layerAt(time, _discDelay);
          final cookieFill = Color.alphaBlend(
            ink.withValues(alpha: overlay),
            primary,
          );
          final mark = SizedBox.square(
            dimension: size,
            child: Center(
              child: _BloomInk(
                disc: disc,
                sampled: sampleFill,
                cookieFill: cookieFill,
                discFill: card,
                cookieMark: ink,
                discMark: primary,
                child: GlyphIcon(
                  glyph,
                  size: size * _glyphShare,
                  color: Color.lerp(
                    ink,
                    primary,
                    clampDouble(disc / _glyphOnDisc, 0, 1),
                  ),
                  fill: 1,
                ),
              ),
            ),
          );
          if (sampleFill) {
            return _sampleBloomFace(
              cookie: cookie,
              disc: disc,
              fill: primary,
              discFill: card,
              mark: ink,
              pressTint: ink.withValues(alpha: overlay),
              ring: ring,
              child: mark,
            );
          }
          return CustomPaint(
            painter: _BloomPainter(
              cookie: cookie,
              disc: disc,
              color: cookieFill,
              discColor: card,
              discShadow: true,
              ring: ring,
            ),
            child: mark,
          );
        },
      ),
    );
  }

  Widget _sampleBloomFace({
    required double cookie,
    required double disc,
    required Color fill,
    required Color discFill,
    required Color mark,
    required Color pressTint,
    required BorderSide? ring,
    required Widget child,
  }) {
    final outline = _morphPath(cookie);
    return _sampleStartFace(
      fill: _sampleStartFill(
        color: fill,
        mark: mark,
        overhang: widget.size * BloomStartToggle.overhang + 1,
        painter: _BloomPainter(cookie: cookie, outline: outline, color: fill),
      ),
      overlay: disc > 0 || pressTint.a > 0 || ring != null
          ? _BloomPainter(
              cookie: cookie,
              outline: outline,
              disc: disc,
              color: pressTint.a > 0 ? pressTint : null,
              discShadow: true,
              ring: ring,
            )
          : null,
      disc: disc > 0
          ? _sampleStartFill(
              color: discFill,
              mark: fill,
              painter: _BloomPainter(disc: disc, discColor: discFill),
            )
          : null,
      child: child,
    );
  }
}

class _BloomInk extends StatelessWidget {
  const _BloomInk({
    required this.disc,
    required this.sampled,
    required this.cookieFill,
    required this.discFill,
    required this.cookieMark,
    required this.discMark,
    required this.child,
  });

  final double disc;
  final bool sampled;
  final Color cookieFill;
  final Color discFill;
  final Color cookieMark;
  final Color discMark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!GlassForeground.enabledOf(context)) return child;
    Widget ink(Color fill, Color mark) => sampled
        ? GlassControlInk(
            fill: fill,
            mark: mark,
            child: DashboardInk(source: mark, child: child),
          )
        : DashboardInk(source: mark, background: fill, child: child);
    if (disc == 0) return ink(cookieFill, cookieMark);
    if (disc >= _BloomStartToggleState._glyphOnDisc) {
      return ink(discFill, discMark);
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        ClipPath(
          clipper: _BloomInkClip(disc, inside: false),
          child: ink(cookieFill, cookieMark),
        ),
        ClipPath(
          clipper: _BloomInkClip(disc, inside: true),
          child: ink(discFill, discMark),
        ),
      ],
    );
  }
}

class _BloomInkClip extends CustomClipper<Path> {
  const _BloomInkClip(this.disc, {required this.inside});

  final double disc;
  final bool inside;

  @override
  Path getClip(Size size) {
    final path = Path()..fillType = PathFillType.evenOdd;
    if (!inside) path.addRect(Offset.zero & size);
    path.addOval(
      Rect.fromCircle(
        center: size.center(Offset.zero),
        radius:
            _BloomPainter._discSize *
            disc *
            size.width /
            (2 * _BloomStartToggleState._glyphShare),
      ),
    );
    return path;
  }

  @override
  bool shouldReclip(_BloomInkClip oldClipper) =>
      oldClipper.disc != disc || oldClipper.inside != inside;
}

class _BloomPainter extends CustomPainter {
  const _BloomPainter({
    this.cookie = 0,
    this.disc = 0,
    this.color,
    this.discColor,
    this.discShadow = false,
    this.ring,
    this.outline,
  });

  static const cookieSize = 1.1;
  static const _discSize = 0.66;

  static const _discShadow = Color(0x29000000);
  static const _discShadowOffset = Offset(0, 2);
  static const _discShadowSigma = 3.0;

  final double cookie;
  final double disc;
  final Color? color;
  final Color? discColor;
  final bool discShadow;
  final BorderSide? ring;
  final Path? outline;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (color != null || ring != null) {
      final path = outline ?? _morphPath(cookie);
      final extent =
          size.width *
          lerpDouble(BloomStartToggle.closedShare, cookieSize, cookie)!;
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate(_morphTurn(cookie))
        ..scale(extent)
        ..translate(-0.5, -0.5);
      if (color case final fill?) canvas.drawPath(path, Paint()..color = fill);
      if (ring case final side?) strokeUnitShape(canvas, path, extent, side);
      canvas.restore();
    }
    if (disc > 0) {
      final radius = size.width * _discSize / 2 * disc;
      if (discShadow) {
        canvas.drawCircle(
          center + _discShadowOffset * disc,
          radius,
          Paint()
            ..color = _discShadow
            ..maskFilter = const MaskFilter.blur(
              BlurStyle.normal,
              _discShadowSigma,
            ),
        );
      }
      if (discColor case final fill?) {
        canvas.drawCircle(center, radius, Paint()..color = fill);
      }
    }
  }

  @override
  bool shouldRepaint(_BloomPainter oldDelegate) =>
      oldDelegate.cookie != cookie ||
      oldDelegate.disc != disc ||
      oldDelegate.color != color ||
      oldDelegate.discColor != discColor ||
      oldDelegate.discShadow != discShadow ||
      oldDelegate.ring != ring;
}
