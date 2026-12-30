import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/ui/appearance.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'outbound_mode.dart';
import 'status_badge.dart';

/// The three independently saved controls share a row on Android.
class DashboardNetworkControls extends ConsumerStatefulWidget {
  const DashboardNetworkControls({
    super.key,
    required this.members,
    this.enabled = true,
  });

  final Set<DashboardWidget> members;
  final bool enabled;

  @override
  ConsumerState<DashboardNetworkControls> createState() =>
      _DashboardNetworkControlsState();
}

class _DashboardNetworkControlsState
    extends ConsumerState<DashboardNetworkControls> {
  var _intent = 0;
  var _pageActive = true;
  VoidCallback? _cancelLan;

  void _invalidateLan() {
    _intent++;
    _cancelLan?.call();
    _cancelLan = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pageActive =
        isPageActiveOf(context) && (ModalRoute.of(context)?.isCurrent ?? true);
    if (!_pageActive) _invalidateLan();
  }

  @override
  void didUpdateWidget(DashboardNetworkControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled ||
        !widget.members.contains(DashboardWidget.intranetIp)) {
      _invalidateLan();
    }
  }

  @override
  void dispose() {
    _invalidateLan();
    super.dispose();
  }

  Future<void> _toggleLan() async {
    final enable = !ref.read(patchClashConfigProvider).allowLan;
    final confirm =
        _pageActive &&
        ref.read(appVisibleProvider) &&
        ref.read(isStartProvider) &&
        !ref.read(servicePausedProvider) &&
        !ref.read(suspendProvider);
    _invalidateLan();
    final generation = _intent;
    final action = ref.read(setupActionProvider.notifier);
    final receipt = action.setDashboardLan(enable, confirm: confirm);
    if (!enable || !confirm) return;
    _cancelLan = () => action.cancelDashboardLanConfirmation(receipt);
    final port = await receipt;
    if (generation == _intent) _cancelLan = null;

    bool current() =>
        mounted &&
        generation == _intent &&
        _pageActive &&
        widget.enabled &&
        ref.read(appVisibleProvider) &&
        ref.read(isStartProvider) &&
        !ref.read(servicePausedProvider) &&
        !ref.read(suspendProvider) &&
        ref.read(patchClashConfigProvider).allowLan;

    if (!mounted || !current()) return;
    final l10n = context.appLocalizations;
    if (port == null) {
      dialogs.showBanner(
        l10n.failedItem(l10n.allowLan, l10n.error),
        level: BannerLevel.error,
      );
      return;
    }

    String? ip;
    try {
      ip = await getLocalIpAddress();
    } catch (error) {
      commonPrint.log(
        'Dashboard LAN address: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    if (!current()) return;
    if (ip == null || ip.isEmpty) {
      dialogs.showBanner(l10n.noNetwork, level: BannerLevel.error);
      return;
    }
    final address = ip.contains(':') ? '[$ip]:$port' : '$ip:$port';
    try {
      await Clipboard.setData(ClipboardData(text: address));
      if (current()) {
        dialogs.showBanner(
          '${l10n.copySuccess}\n$address',
          level: BannerLevel.success,
        );
      }
    } catch (error) {
      commonPrint.log(
        'Dashboard LAN clipboard: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      if (current()) {
        dialogs.showBanner(
          '${l10n.clipboardWriteFailed}\n$address',
          level: BannerLevel.error,
        );
      }
    }
  }

  void _listenForLanCancellation() {
    ref.listen(appVisibleProvider, (_, active) {
      if (!active) _invalidateLan();
    });
    ref.listen(coreHandlerProvider, (_, _) => _invalidateLan());
    ref.listen(coreStatusProvider, (_, _) => _invalidateLan());
    ref.listen(currentProfileIdProvider, (_, _) => _invalidateLan());
    ref.listen(isStartProvider, (_, _) => _invalidateLan());
    ref.listen(suspendProvider, (_, _) => _invalidateLan());
    ref.listen(servicePausedProvider, (_, _) => _invalidateLan());
    ref.listen(
      patchClashConfigProvider.select(
        (config) => (config.allowLan, config.mixedPort),
      ),
      (before, after) {
        if (!after.$1 || before?.$2 != after.$2) _invalidateLan();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _listenForLanCancellation();
    final members = widget.members;
    final l10n = context.appLocalizations;
    final config = ref.watch(
      patchClashConfigProvider.select(
        (config) => (mode: config.mode, lan: config.allowLan),
      ),
    );
    final hasProfile = ref.watch(
      currentProfileProvider.select((profile) => profile != null),
    );
    final canChangeMode = hasProfile && widget.enabled;
    final vpn = ref.watch(
      vpnSettingProvider.select((settings) => settings.enable),
    );
    final scale = DashboardDensityScope.scaleOf(context);

    final mobile = !DashboardDensityScope.of(context).isDesktop;
    final row = Row(
      crossAxisAlignment: mobile
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      spacing: mobile ? 3 : 8,
      children: [
        if (members.contains(DashboardWidget.outboundMode))
          Expanded(
            child: ContextMenuRegion(
              menuItems: canChangeMode
                  ? [
                      for (final mode in Mode.values)
                        PopupMenuItem(
                          label: mode.label,
                          glyph: outboundModeGlyphOf(mode),
                          checked: mode == config.mode,
                          onPressed: () => changeOutboundMode(ref, mode),
                        ),
                    ]
                  : null,
              child: _Control(
                key: const ValueKey('dashboard-control-outboundMode'),
                label: hasProfile ? config.mode.label : Mode.direct.label,
                semanticLabel: hasProfile
                    ? '${l10n.outboundMode}, ${config.mode.label}'
                    : l10n.noProfileDirect,
                glyph: outboundModeGlyphOf(
                  hasProfile ? config.mode : Mode.direct,
                ),
                onTap: !canChangeMode
                    ? null
                    : () {
                        final mode = ref.read(patchClashConfigProvider).mode;
                        changeOutboundMode(
                          ref,
                          Mode.values[(mode.index + 1) % Mode.values.length],
                        );
                      },
              ),
            ),
          ),
        if (members.contains(DashboardWidget.vpnButton))
          Expanded(
            child: _Control(
              key: const ValueKey('dashboard-control-vpnButton'),
              label: 'VPN',
              glyph: AppGlyphs.vpn,
              toggled: vpn,
              onTap: widget.enabled
                  ? () => ref
                        .read(vpnSettingProvider.notifier)
                        .update(
                          (state) => state.copyWith(enable: !state.enable),
                        )
                  : null,
            ),
          ),
        if (members.contains(DashboardWidget.intranetIp))
          Expanded(
            child: _Control(
              key: const ValueKey('dashboard-control-intranetIp'),
              label: l10n.allowLan,
              glyph: AppGlyphs.devices,
              toggled: config.lan,
              onTap: widget.enabled ? _toggleLan : null,
            ),
          ),
      ],
    );
    final controls = ConstrainedBox(
      constraints: BoxConstraints(minHeight: (mobile ? 52 : 56) * scale),
      child: mobile ? IntrinsicHeight(child: row) : row,
    );
    if (!mobile) return controls;
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.split,
            title: l10n.dashboardNetworkControl,
          ),
          controls,
        ],
      ),
    );
  }
}

class _Control extends StatefulWidget {
  const _Control({
    super.key,
    required this.label,
    this.semanticLabel,
    required this.glyph,
    this.toggled,
    required this.onTap,
  });

  final String label;
  final String? semanticLabel;
  final Glyph glyph;
  final bool? toggled;
  final VoidCallback? onTap;

  @override
  State<_Control> createState() => _ControlState();
}

class _ControlState extends State<_Control> {
  static const _selectionDuration = Duration(milliseconds: 240);

  late final _states = WidgetStatesController()..addListener(_readPress);
  var _pressed = false;

  void _readPress() {
    final pressed = _states.value.contains(WidgetState.pressed);
    if (widget.onTap != null && pressed != _pressed) {
      setState(() => _pressed = pressed);
    }
  }

  @override
  void didUpdateWidget(_Control oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null) _pressed = false;
  }

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.toggled ?? false;
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    final glass = AeroAppearance.materialOf(context) != LiquidGlassMode.none;
    final surface = TweenAnimationBuilder<double>(
      tween: Tween(end: selected ? 1 : 0),
      duration: context.motionDuration(_selectionDuration),
      curve: Curves.easeOutCubic,
      builder: (context, selection, _) => _surface(
        context,
        selection: selection,
        selected: selected,
        mobile: mobile,
        glass: glass,
      ),
    );
    return Semantics(
      button: true,
      label: widget.semanticLabel ?? widget.label,
      toggled: widget.toggled,
      liveRegion: widget.semanticLabel != null,
      enabled: widget.onTap != null,
      onTap: widget.onTap,
      child: mobile
          ? ElasticPress(enabled: widget.onTap != null, child: surface)
          : surface,
    );
  }

  Widget _surface(
    BuildContext context, {
    required double selection,
    required bool selected,
    required bool mobile,
    required bool glass,
  }) {
    final colors = context.colorScheme;
    final adaptive = GlassForeground.enabledOf(context);
    final darkOptical =
        glass && adaptive && colors.brightness == Brightness.dark;
    final glow =
        darkOptical &&
        LiquidGlassScope.qualityOf(context) == LiquidGlassQuality.ultra;
    late final dashboard = DashboardColors.of(context);
    late final resting = dashboard.tone;
    late final flatFill = Color.lerp(resting, colors.primary, selection)!;
    final opticalFill =
        !glass && selection >= 1 && GlassControlFill.enabledOf(context);
    late final flatInk = Color.lerp(
      colors.onSurfaceVariant,
      colors.onPrimary,
      selection,
    )!;
    late final flatGround = flatFill.a == 1 || !mobile
        ? flatFill
        : Color.alphaBlend(flatFill, dashboard.card);
    late final steadyInk = readableDashboardInk(
      flatInk,
      flatGround,
      minimumContrast: 4.7,
    );
    final pressColor = glow
        ? colors.surface
        : darkOptical
        ? Color.lerp(colors.surface, colors.onSurface, 0.5)!
        : glass ||
              opticalFill ||
              defaultTargetPlatform != TargetPlatform.android
        ? colors.onSurface
        : _readablePressColor(colors.onSurface, steadyInk, flatGround);
    late final pressTint = pressColor.withValues(alpha: PressSurface.inkAlpha);
    late final effectiveFlatGround = _pressed
        ? Color.alphaBlend(pressTint, flatGround)
        : flatGround;
    final ink = glass
        ? selected
              ? colors.onSurface
              : colors.onSurfaceVariant
        : opticalFill
        ? flatInk
        : _pressed
        ? readableDashboardInk(
            flatInk,
            effectiveFlatGround,
            minimumContrast: 4.7,
          )
        : steadyInk;
    final button = _button(
      context,
      selected: selected,
      mobile: mobile,
      ink: ink,
      pressColor: pressColor,
    );
    if (!glass) {
      if (opticalFill) {
        return DecoratedBox(
          decoration: ShapeDecoration(color: resting, shape: AppShape.full),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: GlassControlFill(
                  source: colors.primary,
                  mark: ink,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: colors.primary.withValues(alpha: selection),
                      shape: AppShape.full,
                    ),
                  ),
                ),
              ),
              GlassControlInk(fill: colors.primary, mark: ink, child: button),
            ],
          ),
        );
      }
      return DecoratedBox(
        decoration: ShapeDecoration(color: flatFill, shape: AppShape.full),
        child: adaptive
            ? GlassInkBackground(color: effectiveFlatGround, child: button)
            : button,
      );
    }
    return _glassSurface(
      context,
      selection: selection,
      mobile: mobile,
      pressTint: pressTint,
      child: button,
    );
  }

  Widget _glassSurface(
    BuildContext context, {
    required double selection,
    required bool mobile,
    required Color pressTint,
    required Widget child,
  }) {
    final colors = context.colorScheme;
    final adaptive = GlassForeground.enabledOf(context);
    final quality = LiquidGlassScope.qualityOf(context);
    final chosen = adaptive
        ? glassFillOf(colors).withValues(
            alpha: colors.brightness == Brightness.dark ? 0.10 : 0.20,
          )
        : glassChosenFillOf(colors);
    final paneTint = chosen.withValues(alpha: chosen.a * selection);
    late final paneGround = mobile
        ? Color.alphaBlend(paneTint, LiquidGlassStyle.card(context).tint)
        : paneTint;
    return LiquidGlass(
      style: LiquidGlassStyle.regular(colors).copyWith(tint: paneTint, blur: 0),
      clipper: ShapeBorderClipper(
        shape: AppShape.full,
        textDirection: Directionality.of(context),
      ),
      pressed: _pressed,
      child: adaptive
          ? GlassInkBackground(
              color: _pressed
                  ? _glassPressGround(
                      pressTint,
                      paneGround,
                      quality,
                      colors.brightness,
                    )
                  : paneGround,
              child: glassFlatLabel(context, child),
            )
          : child,
    );
  }

  Widget _button(
    BuildContext context, {
    required bool selected,
    required bool mobile,
    required Color ink,
    required Color pressColor,
  }) {
    final foreground = widget.onTap == null ? ink.withValues(alpha: 0.74) : ink;
    final minimum = (mobile ? 52 : 56) * DashboardDensityScope.scaleOf(context);
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.full,
      onPressed: widget.onTap,
      inkColor: pressColor,
      statesController: _states,
      childFills: true,
      minimum: BoxConstraints(minHeight: minimum),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ExcludeSemantics(
        child: DashboardInk(
          source: foreground,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 2,
            children: [
              GlyphIcon(
                widget.glyph,
                size: 18,
                color: foreground,
                fill: selected && !mobile ? 1 : 0,
              ),
              GlassText(
                widget.label,
                style: AppTextStyle.footnote
                    .of(context, emphasized: selected)
                    .copyWith(color: foreground),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _glassPressGround(
  Color tint,
  Color ground,
  LiquidGlassQuality quality,
  Brightness brightness,
) {
  final coated = Color.alphaBlend(tint, ground);
  if (quality != LiquidGlassQuality.ultra) return coated;
  final glow = brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.16)
      : tint;
  return Color.alphaBlend(glow, coated);
}

Color _readablePressColor(Color preferred, Color ink, Color fill) {
  const alpha = PressSurface.inkAlpha;
  // At peak Android draws both the ink layer and the wave over the fill.
  final held = Color.alphaBlend(
    preferred.withValues(alpha: 1 - (1 - alpha) * (1 - alpha)),
    fill,
  );
  if (readableDashboardInk(ink, held, minimumContrast: 4.7) == ink) {
    return preferred;
  }
  final pole = ink.computeLuminance() < fill.computeLuminance()
      ? Colors.white
      : Colors.black;
  return Color.lerp(fill, pole, 0.2)!;
}
