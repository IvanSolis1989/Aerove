import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/glass_foreground.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/theme_data.dart';

enum GlassInkRole {
  action(1),
  actionContrast(0.8),
  controlFill(1),
  controlMark(-1),
  title(0.30),
  section(0.62),
  body(0.92),
  small(0.75),
  icon(1.0);

  const GlassInkRole(this.strength);
  final double strength;
}

class GlassText extends Text {
  const GlassText(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
    this.inkRole,
  });

  const GlassText.rich(
    super.textSpan, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
    this.inkRole,
  }) : super.rich();

  final GlassInkRole? inkRole;

  @override
  Widget build(BuildContext context) {
    late final original = super.build(context);
    if (!ui.ImageFilter.isShaderFilterSupported ||
        !GlassForeground.enabledOf(context)) {
      return original;
    }
    final action = context
        .dependOnInheritedWidgetOfExactType<_GlassActionLabelScope>();
    if (action != null &&
        _ControlInkBackground.of(context) == null &&
        _usesDefaultActionColor(context, this)) {
      return action.paint(context, original);
    }
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    final color = GlassForeground.textSource(
      context,
      resolved,
      text: data,
      span: textSpan,
    );
    final size = resolved.fontSize ?? 17;
    final role =
        inkRole ??
        (size >= 22
            ? GlassInkRole.title
            : size <= 13
            ? GlassInkRole.small
            : (resolved.fontWeight?.value ?? 400) >= 600
            ? GlassInkRole.section
            : GlassInkRole.body);
    if (color == null) {
      return _mixedInk(context, resolved, role, action) ?? original;
    }
    final outset =
        resolved.shadows?.fold<double>(
          0,
          (reach, shadow) => math.max(
            reach,
            shadow.offset.distance + shadow.blurRadius * 2 + 2,
          ),
        ) ??
        0;
    final hasShadows = resolved.shadows?.isNotEmpty == true;
    final fill = hasShadows
        ? _text(resolved.copyWith(shadows: const [])).build(context)
        : original;
    final ink = GlassInk(
      source: color,
      role: role,
      outset: outset,
      child: fill,
    );
    if (!hasShadows) {
      return ink;
    }
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        ExcludeSemantics(
          child: IgnorePointer(
            child: SelectionContainer.disabled(
              child: _text(
                resolved.copyWith(color: Colors.transparent),
                shadowOnly: true,
              ),
            ),
          ),
        ),
        ink,
      ],
    );
  }

  Text _text(TextStyle resolved, {bool shadowOnly = false}) {
    InlineSpan span(InlineSpan value) {
      final text = value as TextSpan;
      return TextSpan(
        text: text.text,
        style: text.style?.copyWith(
          color: shadowOnly ? Colors.transparent : text.style?.color,
          shadows: shadowOnly ? text.style?.shadows : const [],
        ),
        children: text.children?.map(span).toList(),
        recognizer: text.recognizer,
        mouseCursor: text.mouseCursor,
        onEnter: text.onEnter,
        onExit: text.onExit,
        semanticsLabel: text.semanticsLabel,
        locale: text.locale,
        spellOut: text.spellOut,
      );
    }

    return _rich(span(textSpan ?? TextSpan(text: data)), resolved);
  }

  Widget? _mixedInk(
    BuildContext context,
    TextStyle resolved,
    GlassInkRole role,
    _GlassActionLabelScope? action,
  ) {
    final source = GlassForeground.baseTextSource(context, resolved);
    if (source == null || resolved.shadows?.isNotEmpty == true) {
      return null;
    }
    final parts = _splitInk(
      context,
      textSpan ?? TextSpan(text: data),
      source,
      source,
      0,
    );
    if (parts == null || !parts.hasInk || parts.selections.isEmpty) {
      return null;
    }
    final glyphs = _LiteralExclusion(
      selections: parts.selections,
      child: Builder(builder: (context) => super.build(context)),
    );
    final ink =
        action != null &&
            _ControlInkBackground.of(context) == null &&
            actionLabelInheritsColor(this)
        ? action.paint(context, glyphs)
        : GlassInk(source: source, role: role, child: glyphs);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        _rich(parts.literal, resolved).build(context),
        ExcludeSemantics(
          child: IgnorePointer(child: SelectionContainer.disabled(child: ink)),
        ),
      ],
    );
  }

  Text _rich(InlineSpan span, TextStyle resolved) => Text.rich(
    span,
    style: resolved,
    strutStyle: strutStyle,
    textAlign: textAlign,
    textDirection: textDirection,
    locale: locale,
    softWrap: softWrap,
    overflow: overflow,
    textScaler: textScaler,
    maxLines: maxLines,
    semanticsLabel: semanticsLabel,
    semanticsIdentifier: semanticsIdentifier,
    textWidthBasis: textWidthBasis,
    textHeightBehavior: textHeightBehavior,
    selectionColor: selectionColor,
  );
}

typedef _InkParts = ({
  TextSpan literal,
  List<TextSelection> selections,
  int end,
  bool hasInk,
});

final _hiddenGlyph = TextStyle(
  foreground: Paint()
    ..color = Colors.transparent
    ..blendMode = BlendMode.dst,
  decorationColor: Colors.transparent,
);

// Both paragraphs keep every character, preserving shaping, bidi and wrapping.
_InkParts? _splitInk(
  BuildContext context,
  InlineSpan span,
  Color source,
  Color inherited,
  int start,
) {
  if (span is! TextSpan ||
      span.recognizer != null ||
      span.mouseCursor != MouseCursor.defer ||
      span.onEnter != null ||
      span.onExit != null ||
      span.semanticsLabel != null ||
      span.semanticsIdentifier != null) {
    return null;
  }
  final style = span.style;
  if (style?.foreground != null ||
      style?.background != null ||
      style?.backgroundColor != null ||
      style?.shadows?.isNotEmpty == true) {
    return null;
  }
  final color = style?.color ?? inherited;
  final literal = <TextSpan>[];
  final selections = <TextSelection>[];
  var offset = start;
  var hasInk = false;
  void add(String text, bool adaptive) {
    if (text.isEmpty) return;
    literal.add(
      TextSpan(
        text: text,
        style: adaptive ? _hiddenGlyph : null,
        locale: span.locale,
        spellOut: span.spellOut,
      ),
    );
    final end = offset + text.length;
    if (!adaptive) {
      selections.add(TextSelection(baseOffset: offset, extentOffset: end));
    }
    offset = end;
    hasInk = hasInk || adaptive && text.trim().isNotEmpty;
  }

  if (span.text case final text?) {
    if (source == color || GlassForeground.colorsInk(context, color)) {
      var end = 0;
      for (final emoji in GlassForeground.emojiMatches(text)) {
        add(text.substring(end, emoji.start), true);
        add(text.substring(emoji.start, emoji.end), false);
        end = emoji.end;
      }
      add(text.substring(end), true);
    } else {
      add(text, false);
    }
  }
  for (final child in span.children ?? const []) {
    final parts = _splitInk(context, child, source, color, offset);
    if (parts == null) return null;
    literal.add(parts.literal);
    selections.addAll(parts.selections);
    offset = parts.end;
    hasInk |= parts.hasInk;
  }
  return (
    literal: TextSpan(
      style: style,
      children: literal,
      locale: span.locale,
      spellOut: span.spellOut,
    ),
    selections: selections,
    end: offset,
    hasInk: hasInk,
  );
}

class _LiteralExclusion extends SingleChildRenderObjectWidget {
  const _LiteralExclusion({required this.selections, required super.child});

  final List<TextSelection> selections;

  @override
  _RenderLiteralExclusion createRenderObject(BuildContext context) =>
      _RenderLiteralExclusion(selections);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiteralExclusion renderObject,
  ) => renderObject.selections = selections;
}

class _RenderLiteralExclusion extends RenderProxyBox {
  _RenderLiteralExclusion(this._selections);

  List<TextSelection> _selections;
  Path? _visibleInk;
  final _clip = LayerHandle<ClipPathLayer>();

  set selections(List<TextSelection> value) {
    if (listEquals(value, _selections)) return;
    _selections = value;
    _visibleInk = null;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    super.performLayout();
    _visibleInk = null;
  }

  Path _textClip() {
    final omitted = Path();
    RenderObject? paragraph = child;
    while (paragraph is RenderProxyBox) {
      paragraph = paragraph.child;
    }
    if (paragraph is RenderParagraph) {
      final transform = paragraph.getTransformTo(this);
      for (final selection in _selections) {
        for (final box in paragraph.getBoxesForSelection(selection)) {
          final rect = MatrixUtils.transformRect(transform, box.toRect());
          omitted.addRect(
            Rect.fromLTRB(rect.left, rect.top - 2, rect.right, rect.bottom + 2),
          );
        }
      }
    }
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(paintBounds.inflate(2)),
      omitted,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _clip.layer = context.pushClipPath(
      needsCompositing,
      offset,
      paintBounds.inflate(2),
      _visibleInk ??= _textClip(),
      super.paint,
      clipBehavior: Clip.hardEdge,
      oldLayer: _clip.layer,
    );
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}

/// Gives an action's default label contrast against its actual backdrop.
class GlassActionLabel extends StatelessWidget {
  const GlassActionLabel({
    required this.source,
    required this.fill,
    required this.child,
    super.key,
  });

  final Color source;
  final Color fill;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final background = Color.alphaBlend(
      fill,
      GlassInkBackground.of(context) ?? const Color(0x00000000),
    );
    final samplesBackdrop =
        fill.a < 1 || _ControlInkBackground.of(context) != null;
    Widget label = child;
    if (samplesBackdrop &&
        label is Text &&
        label.runtimeType == Text &&
        _usesDefaultActionColor(context, label)) {
      label = _actionInk(context, label, source, background);
    }
    return _GlassActionLabelScope(
      source: samplesBackdrop ? source : null,
      background: background,
      child: label,
    );
  }
}

/// Whether a label's paint is supplied entirely by its button.
bool actionLabelInheritsColor(Text text) {
  bool inheritsColor(TextStyle? style) =>
      style == null ||
      (style.inherit &&
          style.color == null &&
          style.foreground == null &&
          style.background == null &&
          style.backgroundColor == null &&
          style.shadows == null);

  bool inheritsSpanColor(InlineSpan span) =>
      span is TextSpan &&
      inheritsColor(span.style) &&
      (span.children?.every(inheritsSpanColor) ?? true);

  final span = text.textSpan;
  return inheritsColor(text.style) && (span == null || inheritsSpanColor(span));
}

bool _usesDefaultActionColor(BuildContext context, Text text) =>
    actionLabelInheritsColor(text) &&
    GlassForeground.textSource(
          context,
          TextStyle(color: Theme.of(context).colorScheme.onSurface),
          text: text.data,
          span: text.textSpan,
        ) !=
        null;

Widget _actionInk(
  BuildContext context,
  Widget child,
  Color source,
  Color background,
) => GlassInkBackground(
  color: background,
  child: GlassInk(
    source: source,
    role: GlassForeground.colorsInk(context, source)
        ? GlassInkRole.action
        : GlassInkRole.actionContrast,
    child: child,
  ),
);

class _GlassActionLabelScope extends InheritedWidget {
  const _GlassActionLabelScope({
    required this.source,
    required this.background,
    required super.child,
  });

  final Color? source;
  final Color background;

  Widget paint(BuildContext context, Widget label) {
    final source = this.source;
    return source == null
        ? label
        : _actionInk(context, label, source, background);
  }

  @override
  bool updateShouldNotify(_GlassActionLabelScope oldWidget) =>
      source != oldWidget.source || background != oldWidget.background;
}

// Ink samples the backdrop, before a flat control's fill is composited over it.
Widget glassFlatLabel(BuildContext context, Widget child) =>
    !LiquidGlassScope.of(context)
    ? child
    : GlassInkTextContrast(
        contrast: math.max(GlassInkTextContrast.of(context), 9),
        child: child,
      );

class GlassInkTextContrast extends InheritedWidget {
  const GlassInkTextContrast({
    super.key,
    this.contrast = 4.7,
    required super.child,
  }) : assert(contrast >= 1 && contrast <= 21);

  final double contrast;

  static double of(BuildContext context) => math.max(
    4.7,
    context
            .dependOnInheritedWidgetOfExactType<GlassInkTextContrast>()
            ?.contrast ??
        4.7,
  );

  @override
  bool updateShouldNotify(GlassInkTextContrast oldWidget) =>
      contrast != oldWidget.contrast;
}

/// A tint over the sampled backdrop, used for text and icon contrast.
class GlassInkBackground extends InheritedWidget {
  const GlassInkBackground({
    super.key,
    required this.color,
    required super.child,
  });

  final Color color;

  static Color? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassInkBackground>()?.color;

  @override
  bool updateShouldNotify(GlassInkBackground oldWidget) =>
      color != oldWidget.color;
}

/// Samples the shared color field into a control silhouette. The fill is
/// contrasted against any fixed label or mark painted over it.
class GlassControlFill extends StatelessWidget {
  const GlassControlFill({
    super.key,
    required this.source,
    required this.mark,
    required this.child,
  });

  final Color source;
  final Color mark;
  final Widget child;

  static bool enabledOf(BuildContext context) =>
      ui.ImageFilter.isShaderFilterSupported &&
      GlassForeground.enabledOf(context);

  @override
  Widget build(BuildContext context) => GlassInkBackground(
    color: mark,
    child: GlassInk(
      source: source.withValues(alpha: 1),
      role: GlassInkRole.controlFill,
      child: child,
    ),
  );
}

/// Supplies the inputs of the opaque [GlassControlFill] under this content.
/// The foreground shader samples the same pixel and reconstructs that fill.
class GlassControlInk extends StatelessWidget {
  const GlassControlInk({
    super.key,
    required this.fill,
    required this.mark,
    required this.child,
  });

  final Color fill;
  final Color mark;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _ControlInkBackground(fill: fill, mark: mark, child: child);
}

class _ControlInkBackground extends InheritedWidget {
  const _ControlInkBackground({
    required this.fill,
    required this.mark,
    required super.child,
  });

  final Color fill;
  final Color mark;

  static _ControlInkBackground? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControlInkBackground>();

  @override
  bool updateShouldNotify(_ControlInkBackground oldWidget) =>
      fill != oldWidget.fill || mark != oldWidget.mark;
}

class GlassInk extends StatelessWidget {
  const GlassInk({
    super.key,
    required this.source,
    required this.role,
    this.outset = 0,
    required this.child,
  });

  static Future<void> prepare() => _InkProgram.prepare();

  final Color source;
  final GlassInkRole role;
  final double outset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final canInk = switch (role) {
      GlassInkRole.action ||
      GlassInkRole.actionContrast ||
      GlassInkRole.controlFill ||
      GlassInkRole.controlMark => GlassForeground.enabledOf(context),
      _ => GlassForeground.colorsInk(
        context,
        source,
        icon: role == GlassInkRole.icon,
      ),
    };
    if (!canInk || !ui.ImageFilter.isShaderFilterSupported) {
      return child;
    }
    final paired = role == GlassInkRole.controlFill
        ? null
        : _ControlInkBackground.of(context);
    final effectiveRole = paired == null ? role : GlassInkRole.controlMark;
    return _InkBox(
      role: effectiveRole,
      source: paired?.mark.withValues(alpha: source.a) ?? source,
      outset: outset,
      dark: Theme.of(context).brightness == Brightness.dark,
      quality: LiquidGlassScope.qualityOf(context),
      subtle:
          effectiveRole != GlassInkRole.controlFill &&
          effectiveRole != GlassInkRole.controlMark &&
          !LiquidGlassScope.of(context),
      background: paired?.fill ?? GlassInkBackground.of(context),
      contrast: switch (role) {
        GlassInkRole.icon => 3.2,
        GlassInkRole.controlFill => 4.8,
        _ => GlassInkTextContrast.of(context),
      },
      child: child,
    );
  }
}

class _InkBox extends SingleChildRenderObjectWidget {
  const _InkBox({
    required this.role,
    required this.source,
    required this.outset,
    required this.dark,
    required this.quality,
    required this.subtle,
    required this.background,
    required this.contrast,
    required super.child,
  });
  final GlassInkRole role;
  final Color source;
  final double outset;
  final bool dark;
  final LiquidGlassQuality quality;
  final bool subtle;
  final Color? background;
  final double contrast;

  @override
  RenderObject createRenderObject(BuildContext context) => _InkRender(
    role,
    source,
    outset,
    dark,
    quality,
    subtle,
    background,
    contrast,
  );

  @override
  void updateRenderObject(BuildContext context, covariant _InkRender render) {
    if (render.role == role &&
        render.source == source &&
        render.outset == outset &&
        render.dark == dark &&
        render.quality == quality &&
        render.subtle == subtle &&
        render.background == background &&
        render.contrast == contrast) {
      return;
    }
    render
      ..role = role
      ..source = source
      ..outset = outset
      ..dark = dark
      ..quality = quality
      ..subtle = subtle
      ..background = background
      ..contrast = contrast
      ..markNeedsPaint();
  }
}

class _InkRender extends RenderProxyBox {
  _InkRender(
    this.role,
    this.source,
    this.outset,
    this.dark,
    this.quality,
    this.subtle,
    this.background,
    this.contrast,
  );
  GlassInkRole role;
  Color source;
  double outset;
  bool dark;
  LiquidGlassQuality quality;
  bool subtle;
  Color? background;
  double contrast;
  final _layer = LayerHandle<LiquidGlassInkLayer>();

  @override
  bool get alwaysNeedsCompositing => true;

  Rect _contentBounds = Rect.zero;
  bool _boundsNeedUpdate = true;

  @override
  void performLayout() {
    super.performLayout();
    _boundsNeedUpdate = true;
  }

  void _updateContentBounds() {
    Rect? textBounds;
    var overhang = 2.0;
    void visit(RenderObject object) {
      if (object is RenderParagraph) {
        final transform = object.getTransformTo(this);
        final paragraphBounds = MatrixUtils.transformRect(
          transform,
          object.paintBounds,
        );
        textBounds =
            textBounds?.expandToInclude(paragraphBounds) ?? paragraphBounds;
        if (object.text.style?.fontStyle == FontStyle.italic) {
          overhang = math.max(
            overhang,
            (object.text.style?.fontSize ?? 17) * 0.25,
          );
        }
        for (final box in object.getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: object.text
                .toPlainText(includeSemanticsLabels: false)
                .length,
          ),
        )) {
          final bounds = MatrixUtils.transformRect(transform, box.toRect());
          textBounds = textBounds?.expandToInclude(bounds) ?? bounds;
        }
      }
      object.visitChildren(visit);
    }

    if (child case final child?) {
      visit(child);
    }
    _contentBounds = textBounds?.inflate(overhang) ?? (Offset.zero & size);
    _boundsNeedUpdate = false;
  }

  Rect get _inkBounds =>
      _contentBounds.expandToInclude(Offset.zero & size).inflate(outset);

  @override
  Rect get paintBounds => hasSize ? _inkBounds : Rect.zero;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_boundsNeedUpdate) {
      _updateContentBounds();
    }
    final layer = _layer.layer ??= LiquidGlassInkLayer();
    final bounds = _inkBounds;
    layer.configure(
      offset: offset,
      paintBounds: bounds,
      size: Size(
        math.max(size.width, bounds.right),
        math.max(size.height, bounds.bottom),
      ),
      strength: role.strength,
      source: source,
      contrast: contrast,
      dark: dark,
      quality: quality,
      subtle: subtle,
      background: background,
      program: _InkProgram.request(markNeedsPaint),
    );
    context.pushLayer(
      layer,
      super.paint,
      Offset.zero,
      childPaintBounds: bounds,
    );
  }

  @override
  void dispose() {
    _InkProgram.forget(markNeedsPaint);
    _layer.layer = null;
    super.dispose();
  }
}

abstract final class _InkProgram {
  static const _shaderAsset = 'packages/prism_ui/shaders/foreground_ink.frag';
  static ui.FragmentProgram? _program;
  static Future<void>? _loading;
  static final _waiting = <VoidCallback>{};
  static bool _failed = false;

  static Future<void> prepare() {
    request(() {});
    return _loading ?? Future.value();
  }

  static ui.FragmentProgram? request(VoidCallback ready) {
    if (_program != null || _failed) {
      return _program;
    }
    _waiting.add(ready);
    _loading ??= ui.FragmentProgram.fromAsset(_shaderAsset).then(
      (program) {
        _program = program;
        final callbacks = _waiting.toList();
        _waiting.clear();
        for (final callback in callbacks) {
          callback();
        }
      },
      onError: (Object error, StackTrace stack) {
        _failed = true;
        _waiting.clear();
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'foreground ink',
          ),
        );
      },
    );
    return null;
  }

  static void forget(VoidCallback ready) => _waiting.remove(ready);
}
