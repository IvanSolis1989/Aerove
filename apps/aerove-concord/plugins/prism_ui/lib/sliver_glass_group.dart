import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'context.dart';
import 'liquid_glass.dart';
import 'surface.dart';

/// One card surface around the pinned header and the lazily built rows.
class SliverGlassGroup extends SingleChildRenderObjectWidget {
  SliverGlassGroup({
    super.key,
    required this.radius,
    this.style,
    required List<Widget> slivers,
  }) : super(
         child: Builder(
           builder: (context) => GlassSurfaceScope(
             enabled: LiquidGlassScope.of(context),
             grouped: true,
             child: SliverMainAxisGroup(slivers: slivers),
           ),
         ),
       );

  final BorderRadius radius;
  final LiquidGlassStyle? style;

  _GroupSurface _surfaceOf(BuildContext context) =>
      switch (LiquidGlassScope.of(context)) {
        true when GlassSurfaceScope.of(context) => (
          fill: glassRaisedFillOf(context),
          glass: null,
        ),
        true => (
          fill: const Color(0x00000000),
          glass: (style ?? LiquidGlassStyle.card(context)).forQuality(
            LiquidGlassScope.qualityOf(context),
          ),
        ),
        false => (
          fill: context.raisedSurfaceLevel.colorOf(context.colorScheme),
          glass: null,
        ),
      };

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverGlassGroup(radius, _surfaceOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderSliverGlassGroup).update(
      radius,
      _surfaceOf(context),
    );
  }
}

typedef _GroupSurface = ({Color fill, LiquidGlassStyle? glass});

class _RenderSliverGlassGroup extends RenderProxySliver {
  _RenderSliverGlassGroup(this._radius, this._surface);

  BorderRadius _radius;
  _GroupSurface _surface;
  late final _pane = LiquidGlassPane(markNeedsPaint);
  final _viewportClip = LayerHandle<ClipRectLayer>();
  final _outlineClip = LayerHandle<ClipRSuperellipseLayer>();

  void update(BorderRadius radius, _GroupSurface surface) {
    if (radius == _radius && surface == _surface) return;
    _radius = radius;
    _surface = surface;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void dispose() {
    _pane.dispose();
    _viewportClip.layer = null;
    _outlineClip.layer = null;
    super.dispose();
  }

  void _paintSurface(PaintingContext context, Offset offset, Rect bounds) {
    if (_surface.glass case final glass?) {
      _pane.paint(
        context,
        bounds.shift(offset),
        shape: LiquidGlassCorners(_radius),
        style: glass,
      );
    } else {
      _pane.clear();
      context.canvas.drawRect(
        bounds.shift(offset),
        Paint()..color = _surface.fill,
      );
    }
    super.paint(context, offset);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final group = child! as RenderSliverMainAxisGroup;
    final header = group.firstChild;
    final layout = geometry!;
    if (!layout.visible || header == null) {
      _pane.clear();
      _viewportClip.layer = null;
      _outlineClip.layer = null;
      return;
    }
    assert(constraints.axisDirection == AxisDirection.down);
    final top = (header.parentData! as SliverPhysicalParentData).paintOffset.dy;
    // Use the group's actual tail so it only rounds once it reaches the viewport.
    final bottom = layout.scrollExtent - constraints.scrollOffset;
    final bounds = Rect.fromLTRB(0, top, constraints.crossAxisExtent, bottom);
    if (bounds.isEmpty) {
      _pane.clear();
      _viewportClip.layer = null;
      _outlineClip.layer = null;
      return;
    }
    _viewportClip.layer = context.pushClipRect(
      true,
      offset,
      Rect.fromLTWH(
        0,
        layout.paintOrigin,
        constraints.crossAxisExtent,
        layout.paintExtent,
      ),
      (context, offset) {
        _outlineClip.layer = context.pushClipRSuperellipse(
          true,
          offset,
          bounds,
          _radius.toRSuperellipse(bounds),
          (context, offset) => _paintSurface(context, offset, bounds),
          oldLayer: _outlineClip.layer,
        );
      },
      oldLayer: _viewportClip.layer,
    );
  }
}
