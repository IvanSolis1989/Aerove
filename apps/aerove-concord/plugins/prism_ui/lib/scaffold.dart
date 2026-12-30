import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/metrics.dart';
import 'package:prism_ui/models.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/theme_data.dart';
import 'package:prism_ui/typography.dart';
import 'package:prism_ui/view_scope.dart';

import 'button.dart';
import 'common_button.dart';
import 'header_blur.dart';
import 'inherited.dart';
import 'liquid_glass.dart';
import 'loading.dart';
import 'popup.dart';
import 'sheet.dart';
import 'sheet_header.dart';
import 'bar_item_presence.dart';

class TransitionHeaderBackdrop extends InheritedWidget {
  const TransitionHeaderBackdrop({
    super.key,
    required this.moving,
    required super.child,
  });

  final ValueListenable<bool>? moving;

  static ValueListenable<bool>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TransitionHeaderBackdrop>()
      ?.moving;

  @override
  bool updateShouldNotify(TransitionHeaderBackdrop oldWidget) =>
      moving != oldWidget.moving;
}

class ScaffoldSurface {
  const ScaffoldSurface._({
    required this.provider,
    required this.isModal,
    required this.isCompact,
    required this.hasDragHandle,
  });

  factory ScaffoldSurface.of(BuildContext context) {
    final provider = SheetProvider.of(context);
    return ScaffoldSurface._(
      provider: provider,
      isModal: provider != null && provider.type != SheetType.page,
      isCompact: provider?.type.isCompact ?? false,
      hasDragHandle: provider?.type == SheetType.bottomSheet,
    );
  }

  final SheetProvider? provider;
  final bool isModal;
  final bool isCompact;
  final bool hasDragHandle;
}

/// A page's or a sheet's layout, which knows nothing of what fills its slots.
class PrismScaffold extends StatefulWidget {
  const PrismScaffold({
    super.key,
    required this.bar,
    required this.body,
    this.headerListenable,
    this.headerBuilder,
    this.foot,
    this.footHidden = false,
    this.footInset = 0,
    this.footActions,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
  });

  final PreferredSizeWidget bar;
  final Widget body;

  final Listenable? headerListenable;

  /// Under the bar, which the body then no longer runs under; null for none.
  final Widget? Function(BuildContext context)? headerBuilder;
  final Widget? foot;

  /// Takes [foot] out of sight without moving the body in the tree.
  final bool footHidden;

  final double footInset;

  final Widget? footActions;
  final Color? backgroundColor;
  final bool? resizeToAvoidBottomInset;

  @override
  State<PrismScaffold> createState() => _PrismScaffoldState();
}

class _PrismScaffoldState extends State<PrismScaffold> {
  static final _noChange = Listenable.merge(const []);
  static const _headerScrollDistance = 24.0;
  final _headerProgress = ValueNotifier(0.0);
  final _pendingScrolls = <BuildContext, ScrollMetrics>{};
  BuildContext? _headerScroll;
  var _watchingScroll = false;

  void _reportScroll(
    ScrollMetrics metrics,
    BuildContext? source, {
    bool dimensionsChanged = false,
  }) {
    if (metrics.axis != Axis.vertical ||
        source == null ||
        source.getInheritedWidgetOfExactType<PageActivityScope>()?.isActive ==
            false) {
      return;
    }
    final distance = axisDirectionIsReversed(metrics.axisDirection)
        ? metrics.extentAfter
        : metrics.extentBefore;
    if (!dimensionsChanged &&
        identical(source, _headerScroll) &&
        _headerProgress.value == 1 &&
        distance >= _headerScrollDistance) {
      return;
    }
    if (!_isPageScroll(source)) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _applyScroll(metrics, source);
      return;
    }
    final schedule = _pendingScrolls.isEmpty;
    _pendingScrolls[source] = metrics;
    if (schedule) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final pending = Map.of(_pendingScrolls);
        _pendingScrolls.clear();
        for (final MapEntry(key: source, value: metrics) in pending.entries) {
          if (mounted && source.mounted) _applyScroll(metrics, source);
        }
      });
    }
  }

  bool _isPageScroll(BuildContext source) {
    var verticals = 0;
    var ours = false;
    source.visitAncestorElements((element) {
      if (element.widget case Scrollable(axis: Axis.vertical)) {
        return ++verticals < 2;
      }
      if (element case StatefulElement(:final _PrismScaffoldState state)) {
        ours = identical(state, this);
        return false;
      }
      return true;
    });
    return ours;
  }

  void _applyScroll(ScrollMetrics metrics, BuildContext source) {
    final scope = source
        .getElementForInheritedWidgetOfExactType<FloatingBarScope>();
    final inset = (scope?.widget as FloatingBarScope?)?.inset ?? 0;
    final origin = scope?.findRenderObject();
    final viewport = source.findRenderObject();
    final below =
        origin is RenderBox &&
        viewport is RenderBox &&
        origin.hasSize &&
        viewport.hasSize &&
        viewport.localToGlobal(Offset.zero).dy >=
            origin.localToGlobal(Offset.zero).dy + inset;
    if (below && _headerScroll?.mounted == true && _headerScroll != source) {
      return;
    }
    _headerScroll = source;
    final distance = axisDirectionIsReversed(metrics.axisDirection)
        ? metrics.extentAfter
        : metrics.extentBefore;
    _headerProgress.value = inset <= 0 || below
        ? 0
        : (distance / _headerScrollDistance).clamp(0.0, 1.0);
    _watchScroll();
  }

  void _watchScroll() {
    if (_watchingScroll || _headerProgress.value == 0) return;
    _watchingScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _watchingScroll = false;
      if (!mounted) return;
      if (_headerScroll?.mounted != true) {
        _headerScroll = null;
        _headerProgress.value = 0;
      }
      _watchScroll();
    });
  }

  @override
  void dispose() {
    _headerProgress.dispose();
    _pendingScrolls.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PrismScaffold(
      :bar,
      :body,
      :headerListenable,
      :headerBuilder,
      :foot,
      :footHidden,
      :footInset,
      :footActions,
      :backgroundColor,
      :resizeToAvoidBottomInset,
    ) = widget;
    final surface = ScaffoldSurface.of(context);
    final isCompact = surface.isCompact;
    final bottomInset = BottomInsetScope.of(context);
    // A detent sheet fills the height its detent gives it and clips its own
    // corners; any other bottom sheet sizes to its content and brings both.
    final hugsContent = isCompact && !SheetOverhangScope.fillsDetentOf(context);
    // The page's bar floats over its body, which finds the bar's height in
    // its MediaQuery top padding.
    final barFloats = !isCompact;
    final highContrast = MediaQuery.highContrastOf(context);
    final tracksHeader = !highContrast;
    final samplesBody =
        tracksHeader && (surface.isModal || LiquidGlassScope.of(context));
    final scrollingBody = tracksHeader
        ? NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollUpdateNotification) {
                _reportScroll(notification.metrics, notification.context);
              }
              return false;
            },
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                _reportScroll(
                  notification.metrics,
                  notification.context,
                  dimensionsChanged: true,
                );
                return false;
              },
              child: body,
            ),
          )
        : body;
    final bodyLayer = SafeArea(
      top: !barFloats,
      bottom: false,
      child: ListenableBuilder(
        listenable: headerListenable ?? _noChange,
        builder: (context, _) {
          final header = headerBuilder?.call(context);
          final hasHeader = header != null;
          final barInset = MediaQuery.paddingOf(context).top;
          final overlap = barFloats
              ? barInset
              : isCompact
              ? sheetAppBarHeight
              : 0.0;
          // A wrapper toggled with the header would remount the body.
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: hugsContent ? MainAxisSize.min : MainAxisSize.max,
            children: [
              if (hasHeader)
                RepaintBoundary(
                  child: Padding(
                    padding: EdgeInsets.only(top: overlap),
                    child: header,
                  ),
                ),
              Flexible(
                fit: hugsContent ? FlexFit.loose : FlexFit.tight,
                child: RepaintBoundary(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: hasHeader,
                    child: FloatingBarScope(
                      inset: hasHeader ? 0 : overlap,
                      child: scrollingBody,
                    ),
                  ),
                ),
              ),
            ],
          );
          return TopInsetScope(
            inset: hasHeader ? 0 : TopInsetScope.of(context),
            child: FloatingBarScope(
              inset: overlap,
              child: overlap > 0
                  ? _ToolbarBodyClearance(
                      inset: overlap,
                      allowPaintBehind: samplesBody,
                      child: _FocusClearOfBar(inset: overlap, child: content),
                    )
                  : content,
            ),
          );
        },
      ),
    );
    final content = foot != null
        ? BottomInsetScope(inset: bottomInset + footInset, child: bodyLayer)
        : bodyLayer;
    if (!isCompact) {
      return _ScaffoldFrame(
        bar: bar,
        headerProgress: tracksHeader ? _headerProgress : null,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        backgroundColor: backgroundColor,
        body: _BodyScope(
          child: foot == null
              ? content
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    content,
                    if (!footHidden)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: RepaintBoundary(
                          child: BarItemPresence.foot(child: foot),
                        ),
                      ),
                  ],
                ),
        ),
      );
    }
    final sheetToolbar = SheetToolBar(
      appBar: tracksHeader
          ? HeaderButtonGlassScope(progress: _headerProgress, child: bar)
          : bar,
      dragHandle: surface.hasDragHandle,
    );
    final sheetBody = FloatingHeaderBody(
      header: tracksHeader
          ? _sheetFloatingHeader(
              context,
              backgroundColor,
              _headerProgress,
              sheetToolbar,
            )
          : sheetToolbar,
      footer: foot == null || footHidden
          ? null
          : BarItemPresence.foot(child: foot),
      body: content,
    );
    final footed = footActions != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                fit: hugsContent ? FlexFit.loose : FlexFit.tight,
                child: sheetBody,
              ),
              footActions,
            ],
          )
        : sheetBody;
    if (!hugsContent) {
      return _ScaffoldFrame(
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        backgroundColor: backgroundColor,
        body: footed,
      );
    }
    final hugging = Column(
      mainAxisSize: MainAxisSize.min,
      children: [Flexible(child: footed)],
    );
    return surface.hasDragHandle
        ? ClipRSuperellipse(
            borderRadius: bottomSheetRadiusOf(context),
            child: hugging,
          )
        : hugging;
  }
}

/// The bar a [PrismScaffold] lays out: what [builder] draws, floating over a
/// page and clear of the window's controls, above a loading line.
class ScaffoldBar extends StatelessWidget implements PreferredSizeWidget {
  const ScaffoldBar({
    super.key,
    required this.isCompact,
    required this.listenable,
    required this.builder,
    required this.loading,
    this.backgroundColor,
  });

  final bool isCompact;

  final Listenable listenable;
  final WidgetBuilder builder;
  final ValueListenable<bool> loading;
  final Color? backgroundColor;

  @override
  Size get preferredSize =>
      Size.fromHeight(isCompact ? sheetToolbarHeight : pageToolbarHeight);

  Widget _floating(BuildContext context, Widget bar) {
    final content = _WindowControlsClearance(child: bar);
    if (ScaffoldSurface.of(context).isModal) {
      final header = HeaderButtonGlassScope.of(context);
      return header == null
          ? content
          : _sheetFloatingHeader(
              context,
              backgroundColor,
              header.progress,
              content,
            );
    }
    final top = MediaQuery.paddingOf(context).top;
    final glass =
        LiquidGlassScope.of(context) && !MediaQuery.highContrastOf(context);
    return FloatingHeader(
      backgroundColor:
          backgroundColor ?? Theme.of(context).scaffoldBackgroundColor,
      fadeStart: top / (top + pageToolbarHeight),
      overhang: _headerOverhang,
      glass: glass,
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        ListenableBuilder(
          listenable: listenable,
          builder: (context, _) {
            final bar = builder(context);
            return isCompact ? bar : _floating(context, bar);
          },
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: -LoadingBar.extent,
          height: LoadingBar.extent,
          child: ValueListenableBuilder(
            valueListenable: loading,
            builder: (_, value, _) => LoadingBar(active: value),
          ),
        ),
      ],
    );
  }
}

Widget _sheetFloatingHeader(
  BuildContext context,
  Color? backgroundColor,
  ValueListenable<double> progress,
  Widget child,
) {
  return FloatingHeader(
    backgroundColor:
        backgroundColor ?? SurfaceLevel.page.colorOf(context.colorScheme),
    fadeStart: 0.72,
    overhang: _headerOverhang,
    glass: LiquidGlassScope.of(context),
    scrollProgress: progress,
    child: child,
  );
}

class _ToolbarBodyClearance extends SingleChildRenderObjectWidget {
  const _ToolbarBodyClearance({
    required this.inset,
    required this.allowPaintBehind,
    required super.child,
  });

  final double inset;
  final bool allowPaintBehind;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderToolbarBodyClearance(_ToolbarBodyClipper(inset), allowPaintBehind);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderToolbarBodyClearance renderObject,
  ) {
    renderObject
      ..clipper = _ToolbarBodyClipper(inset)
      ..allowPaintBehind = allowPaintBehind;
  }
}

/// Retains the toolbar's hit boundary while allowing glass to sample body ink.
class _RenderToolbarBodyClearance extends RenderClipRect {
  _RenderToolbarBodyClearance(
    CustomClipper<Rect> clipper,
    this._allowPaintBehind,
  ) : super(clipper: clipper);

  bool _allowPaintBehind;

  set allowPaintBehind(bool value) {
    if (_allowPaintBehind == value) return;
    _allowPaintBehind = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_allowPaintBehind) {
      super.paint(context, offset);
    } else if (child case final body?) {
      layer = null;
      context.paintChild(body, offset);
    }
  }
}

class _ToolbarBodyClipper extends CustomClipper<Rect> {
  const _ToolbarBodyClipper(this.inset);

  final double inset;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, math.min(inset, size.height), size.width, size.height);

  @override
  bool shouldReclip(_ToolbarBodyClipper oldClipper) =>
      inset != oldClipper.inset;
}

class AppBarClearance extends StatelessWidget {
  const AppBarClearance({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: context.appBarInset),
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: FloatingBarScope(inset: 0, child: child),
      ),
    );
  }
}

/// Keeps rebuilds in the body to its own layer (.agents/architecture.md).
class _BodyScope extends StatelessWidget {
  const _BodyScope({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _BodyBoundary(child: LayoutBuilder(builder: (_, _) => child));
  }
}

class _BodyBoundary extends SingleChildRenderObjectWidget {
  const _BodyBoundary({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBodyBoundary();
}

class _RenderBodyBoundary extends RenderProxyBox {
  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    child?.layout(constraints);
  }
}

/// Flutter reveals a focused control against the viewport alone, which runs
/// under a floating bar, so keyboard and remote traversal would park it there.
class _FocusClearOfBar extends StatefulWidget {
  const _FocusClearOfBar({required this.inset, required this.child});

  final double inset;
  final Widget child;

  @override
  State<_FocusClearOfBar> createState() => _FocusClearOfBarState();
}

class _FocusClearOfBarState extends State<_FocusClearOfBar> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_handleFocusChange);
    super.dispose();
  }

  void _handleFocusChange() {
    final manager = FocusManager.instance;
    final focused = manager.primaryFocus?.context;
    if (manager.highlightMode != FocusHighlightMode.traditional ||
        focused == null ||
        focused.findAncestorStateOfType<_FocusClearOfBarState>() != this) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(focused));
  }

  void _reveal(BuildContext focused) {
    if (!mounted || !focused.mounted) {
      return;
    }
    var scrollable = Scrollable.maybeOf(focused);
    while (scrollable != null && scrollable.position.axis != Axis.vertical) {
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
    final body = context.findRenderObject();
    final target = focused.findRenderObject();
    final viewport = scrollable?.context.findRenderObject();
    if (scrollable == null ||
        body is! RenderBox ||
        target is! RenderBox ||
        viewport is! RenderBox) {
      return;
    }
    final barBottom = body.localToGlobal(Offset.zero).dy + widget.inset;
    final covered = barBottom - target.localToGlobal(Offset.zero).dy;
    if (covered <= 0 || viewport.localToGlobal(Offset.zero).dy >= barBottom) {
      return;
    }
    final position = scrollable.position;
    final delta = axisDirectionIsReversed(position.axisDirection)
        ? covered
        : -covered;
    position.jumpTo(
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// An app bar action from [IconButtonData], standing in a spinner while the
/// action runs.
class AppBarActionButton extends StatelessWidget {
  const AppBarActionButton({super.key, required this.data, this.icon});

  final IconButtonData data;

  /// Stands in for the glyph of [data].
  final Widget? icon;

  Widget _button(BuildContext context, VoidCallback? onPressed) {
    final colorScheme = context.colorScheme;
    final header = HeaderButtonGlassScope.of(context) != null;
    return IconButton(
      tooltip: data.tooltip,
      isSelected: data.isSelected,
      style: data.isSelected == true
          ? ButtonStyle.from(
              backgroundColor: header
                  ? Colors.transparent
                  : TonalButtonTheme.glassOf(context)
                  ? null
                  : colorScheme.primary,
              foregroundColor: header
                  ? colorScheme.primary
                  : colorScheme.onPrimary,
            )
          : null,
      onPressed: data.isLoading ? null : onPressed,
      icon: data.isLoading
          ? ActivityIndicator(size: TonalButtonSize.bar.icon)
          : BarItemGlyph(child: icon ?? GlyphIcon(data.resolveGlyph())),
    );
  }

  @override
  Widget build(BuildContext context) {
    final menuItems = data.menuItems;
    if (menuItems == null) {
      return _button(context, data.onPressed);
    }
    return PopupAnchor(
      targetBuilder: (open) => _button(context, open),
      popupBuilder: (_) => PopupMenu(items: menuItems()),
    );
  }
}

const double appBarActionSpace = 4;

const double barButtonGap = 8;
const double _headerOverhang = 16;
const double _iconButtonTapPadding = 4;

/// Where a filled button sits from the app bar edge, leading included: the
/// bar's layout margin. On a phone iOS 27 sets it to the list's inner inset at
/// every width; a desktop sheet keeps the compact margin.
double appBarActionInset(BuildContext context, bool compact) {
  if (!compact) return ListInsets.wide.leading;
  return ViewScope.isMobileOf(context)
      ? ListInsets.of(context).leading
      : ListInsets.compact.leading;
}

double _iconActionInset(bool isMobileView) => isMobileView ? 4 : 8;

double appBarLeadingWidth(BuildContext context, bool compact) =>
    TonalButtonSize.bar.button + appBarActionInset(context, compact) * 2;

/// A phone view or a sheet: an iOS compact width.
bool isCompactBar(BuildContext context, bool isMobileView) {
  final sheet = SheetProvider.of(context)?.type;
  return isMobileView || (sheet != null && sheet != SheetType.page);
}

enum AppBarActionEdge {
  icon,
  container;

  double spaceOf(BuildContext context, bool isMobileView) => switch (this) {
    icon => _iconActionInset(isMobileView) - _tapPaddingOf(context),
    container => appBarActionInset(
      context,
      isCompactBar(context, isMobileView),
    ),
  };

  double get gap => switch (this) {
    icon => appBarActionSpace,
    container => barButtonGap,
  };
}

/// Only the touch platforms ask for the 48 dp target that pads the container out.
double _tapPaddingOf(BuildContext context) =>
    Theme.of(context).tapTargetSize == TapTargetSize.padded
    ? _iconButtonTapPadding
    : 0;

List<Widget> genActions(
  List<Widget> actions, {
  required AppBarActionEdge edge,
}) {
  return <Widget>[
    ...separatedBy(actions, SizedBox(width: edge.gap)),
    ActionEdgeGap(edge),
  ];
}

class ActionEdgeGap extends StatelessWidget {
  const ActionEdgeGap(this.edge, {super.key});

  final AppBarActionEdge edge;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: edge.spaceOf(context, ViewScope.isMobileOf(context)),
    );
  }
}

/// The surface a page or a sheet lays out on, with [bar] over the top of
/// [body], which runs under it with the bar's height as its top padding.
class _ScaffoldFrame extends StatelessWidget {
  const _ScaffoldFrame({
    this.bar,
    this.headerProgress,
    required this.resizeToAvoidBottomInset,
    required this.backgroundColor,
    required this.body,
  });

  final PreferredSizeWidget? bar;
  final ValueListenable<double>? headerProgress;
  final bool? resizeToAvoidBottomInset;
  final Color? backgroundColor;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final resize = resizeToAvoidBottomInset ?? true;
    final bar = this.bar;
    final headerProgress = this.headerProgress;
    final barHeight = bar == null
        ? 0.0
        : mediaQuery.padding.top + bar.preferredSize.height;
    var bodyData = mediaQuery.removePadding(removeTop: bar != null);
    if (resize) {
      bodyData = bodyData.removeViewInsets(removeBottom: true);
    }
    if (bar != null) {
      bodyData = bodyData.copyWith(
        padding: bodyData.padding.copyWith(top: barHeight),
      );
    }
    final color = GlassSurfaceScope.of(context)
        ? Colors.transparent
        : backgroundColor ?? Theme.of(context).scaffoldBackgroundColor;
    final moving = bar is ScaffoldBar && color.a < 1
        ? TransitionHeaderBackdrop.of(context)
        : null;
    final headerExtent = barHeight + _headerOverhang;
    final backdropExtent = headerExtent + HeaderBlur.samplingOutset;
    return Surface(
      color: color,
      child: Stack(
        children: [
          if (moving != null)
            Positioned(
              key: const ValueKey('transition-header-backdrop'),
              top: 0,
              left: 0,
              right: 0,
              height: backdropExtent,
              child: ValueListenableBuilder(
                valueListenable: moving,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [Colors.white, Colors.transparent],
                    stops: [headerExtent / backdropExtent, 1],
                  ).createShader(bounds),
                  child: const LiquidGlassBackdrop(),
                ),
                builder: (_, value, child) =>
                    value ? child! : const SizedBox.shrink(),
              ),
            ),
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            bottom: resize ? mediaQuery.viewInsets.bottom : 0,
            child: Align(
              alignment: Alignment.topLeft,
              child: MediaQuery(data: bodyData, child: body),
            ),
          ),
          if (bar != null)
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: barHeight),
                child: MediaQuery(
                  data: mediaQuery.removePadding(removeBottom: true),
                  child: RepaintBoundary(
                    child: headerProgress == null
                        ? bar
                        : HeaderButtonGlassScope(
                            progress: headerProgress,
                            child: bar,
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A page's or a sheet's bar: the toolbar Material 3's app bar lays out, on
/// no surface of its own. Below the top padding it is [toolbarHeight] tall,
/// a page's bar by default.
class AppBar extends StatelessWidget {
  const AppBar({
    super.key,
    this.leading,
    this.title,
    this.actions = const [],
    this.centerTitle = false,
    this.titleSpacing,
    this.toolbarHeight,
    this.titleTextStyle,
    this.statusBackgroundColor,
    this.systemOverlayStyle,
    this.clipBehavior = Clip.hardEdge,
  });

  static const _maxTitleTextScale = 1.34;

  final Widget? leading;
  final Widget? title;
  final List<Widget> actions;
  final bool centerTitle;
  final double? titleSpacing;
  final double? toolbarHeight;
  final TextStyle? titleTextStyle;

  /// The base tone behind the status icons when the page overrides its fill.
  final Color? statusBackgroundColor;

  /// The status bar style over the bar. Its default follows the page's tone.
  final SystemUiOverlayStyle? systemOverlayStyle;
  final Clip clipBehavior;

  static SystemUiOverlayStyle _overlayStyleOn(Color color) {
    final luminance = color.computeLuminance() + 0.05;
    final style = luminance / 0.05 >= 1.05 / luminance
        ? SystemUiOverlayStyle.dark
        : SystemUiOverlayStyle.light;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarBrightness: style.statusBarBrightness,
      statusBarIconBrightness: style.statusBarIconBrightness,
      systemStatusBarContrastEnforced: style.systemStatusBarContrastEnforced,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final background =
        statusBackgroundColor ?? Theme.of(context).scaffoldBackgroundColor;
    final compact = isCompactBar(context, ViewScope.isMobileOf(context));
    final leading = this.leading;
    Widget? title = this.title;
    if (title != null) {
      title = MediaQuery.withClampedTextScaling(
        maxScaleFactor: _maxTitleTextScale,
        child: DefaultTextStyle(
          style:
              titleTextStyle ??
              AppTextStyle.title3
                  .of(context)
                  .copyWith(color: colorScheme.onSurface),
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          child: Semantics(
            namesRoute: switch (defaultTargetPlatform) {
              TargetPlatform.iOS || TargetPlatform.macOS => null,
              _ => true,
            },
            header: true,
            child: _AppBarTitleBox(child: title),
          ),
        ),
      );
    }
    final toolbar = NavigationToolbar(
      leading: leading == null
          ? null
          : ConstrainedBox(
              constraints: BoxConstraints.tightFor(
                width: appBarLeadingWidth(context, compact),
              ),
              child: leading,
            ),
      middle: title,
      trailing: actions.isEmpty
          ? null
          : IconTheme.merge(
              data: IconThemeData(
                color: colorScheme.onSurfaceVariant,
                size: 24,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: actions),
            ),
      centerMiddle: centerTitle,
      middleSpacing: titleSpacing ?? NavigationToolbar.kMiddleSpacing,
    );
    return Semantics(
      container: true,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            systemOverlayStyle ??
            _overlayStyleOn(Color.alphaBlend(background, colorScheme.surface)),
        // The ink of a control in the bar, which would fall under the
        // header's fade on the page's own surface.
        child: Surface.transparent(
          child: Semantics(
            explicitChildNodes: true,
            child: Align(
              alignment: Alignment.topCenter,
              child: SafeArea(
                bottom: false,
                child: ClipRect(
                  clipBehavior: clipBehavior,
                  child: CustomSingleChildLayout(
                    delegate: _ToolbarLayout(
                      toolbarHeight ?? pageToolbarHeight,
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(
                        color: colorScheme.onSurface,
                        size: 24,
                      ),
                      child: DefaultTextStyle(
                        style: AppTextStyle.subheadline
                            .of(context)
                            .copyWith(color: colorScheme.onSurface),
                        child: toolbar,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays the toolbar out at the foot of a bar that may be cut short.
class _ToolbarLayout extends SingleChildLayoutDelegate {
  const _ToolbarLayout(this.toolbarHeight);

  final double toolbarHeight;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.tighten(height: toolbarHeight);

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, toolbarHeight);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(0, size.height - childSize.height);

  @override
  bool shouldRelayout(_ToolbarLayout oldDelegate) =>
      toolbarHeight != oldDelegate.toolbarHeight;
}

/// Centres the title in its slot without capping its height.
class _AppBarTitleBox extends SingleChildRenderObjectWidget {
  const _AppBarTitleBox({required Widget super.child});

  @override
  _RenderAppBarTitleBox createRenderObject(BuildContext context) =>
      _RenderAppBarTitleBox(textDirection: Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAppBarTitleBox renderObject,
  ) {
    renderObject.textDirection = Directionality.of(context);
  }
}

class _RenderAppBarTitleBox extends RenderAligningShiftedBox {
  _RenderAppBarTitleBox({super.textDirection})
    : super(alignment: Alignment.center);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final inner = constraints.copyWith(maxHeight: double.infinity);
    return constraints.constrain(child!.getDryLayout(inner));
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final inner = constraints.copyWith(maxHeight: double.infinity);
    final child = this.child;
    if (child == null) {
      return null;
    }
    final result = child.getDryBaseline(inner, baseline);
    if (result == null) {
      return null;
    }
    final childSize = child.getDryLayout(inner);
    return result +
        resolvedAlignment
            .alongOffset(getDryLayout(constraints) - childSize as Offset)
            .dy;
  }

  @override
  void performLayout() {
    child!.layout(
      constraints.copyWith(maxHeight: double.infinity),
      parentUsesSize: true,
    );
    size = constraints.constrain(child!.size);
    alignChild();
  }
}

class _WindowControlsClearance extends StatelessWidget {
  const _WindowControlsClearance({required this.child});

  final Widget child;

  static bool _fillsWindow(BuildContext context) {
    final route = ModalRoute.of(context);
    return route != null &&
        route.opaque &&
        !route.isFirst &&
        route.navigator == Navigator.maybeOf(context, rootNavigator: true);
  }

  @override
  Widget build(BuildContext context) {
    final controls = ViewScope.windowControlsOf(context);
    if (controls.isEmpty || !_fillsWindow(context)) {
      return child;
    }
    final mediaQuery = MediaQuery.of(context);
    final padding = mediaQuery.padding;
    return MediaQuery(
      data: mediaQuery.copyWith(
        padding: padding.copyWith(left: math.max(padding.left, controls.width)),
      ),
      child: child,
    );
  }
}

Iterable<Widget> separatedBy(Iterable<Widget> items, Widget separator) sync* {
  final iterator = items.iterator;
  if (!iterator.moveNext()) {
    return;
  }
  yield iterator.current;
  while (iterator.moveNext()) {
    yield separator;
    yield iterator.current;
  }
}
