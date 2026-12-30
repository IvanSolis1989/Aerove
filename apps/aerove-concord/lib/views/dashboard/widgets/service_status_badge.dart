import 'dart:math';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/core/service_probe.dart';
import 'package:aerove_concord/providers/routed_probe.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:prism_ui/prism_ui.dart';

String _statusLabel(BuildContext context, ServiceProbeStatus status) {
  final localizations = context.appLocalizations;
  return switch (status) {
    ServiceProbeStatus.available => localizations.serviceAvailable,
    ServiceProbeStatus.restricted => localizations.serviceRestricted,
    ServiceProbeStatus.unavailable => localizations.serviceUnavailable,
    ServiceProbeStatus.disallowedIsp => localizations.serviceDisallowedIsp,
    ServiceProbeStatus.blocked => localizations.serviceBlocked,
    ServiceProbeStatus.unsupportedRegion =>
      localizations.serviceUnsupportedRegion,
    ServiceProbeStatus.originalsOnly => localizations.serviceOriginalsOnly,
    ServiceProbeStatus.comingSoon => localizations.serviceComingSoon,
    ServiceProbeStatus.timeout => localizations.timeout,
    ServiceProbeStatus.failed => localizations.serviceFailed,
  };
}

typedef _StatusColors = ({Color color, Color fill, Color ink});

_StatusColors _statusColors(BuildContext context, ServiceProbeStatus status) {
  final colorScheme = context.colorScheme;
  return switch (status) {
    ServiceProbeStatus.available => (
      color: colorScheme.success,
      fill: colorScheme.successContainer,
      ink: colorScheme.onSuccessContainer,
    ),
    ServiceProbeStatus.restricted ||
    ServiceProbeStatus.disallowedIsp ||
    ServiceProbeStatus.blocked ||
    ServiceProbeStatus.unsupportedRegion ||
    ServiceProbeStatus.originalsOnly ||
    ServiceProbeStatus.comingSoon => (
      color: colorScheme.warning,
      fill: colorScheme.warningContainer,
      ink: colorScheme.onWarningContainer,
    ),
    ServiceProbeStatus.unavailable ||
    ServiceProbeStatus.timeout ||
    ServiceProbeStatus.failed => (
      color: colorScheme.error,
      fill: colorScheme.errorContainer,
      ink: colorScheme.onErrorContainer,
    ),
  };
}

Color _statusColor(BuildContext context, ServiceProbeStatus status) =>
    _statusColors(context, status).color;

(String, Color) _statusOf(
  BuildContext context,
  ServiceCheck? check,
  ProbePhase phase,
) {
  final localizations = context.appLocalizations;
  final idle = context.colorScheme.onSurfaceVariant;
  if (phase == ProbePhase.probing) {
    return (localizations.loading, idle);
  }
  if (check != null) {
    return (
      _statusLabel(context, check.status),
      _statusColor(context, check.status),
    );
  }
  if (phase == ProbePhase.failed) {
    return (
      _statusLabel(context, ServiceProbeStatus.failed),
      context.colorScheme.error,
    );
  }
  return (localizations.servicePending, idle);
}

class ServiceStatusEntry {
  ServiceStatusEntry(this.target, ProbeEntry<ServiceCheck> entry)
    : phase = entry.phase,
      check = entry.value;

  final ServiceTarget target;
  final ProbePhase phase;
  final ServiceCheck? check;

  bool get loading => phase == ProbePhase.probing && check == null;

  bool get abnormal => switch (check) {
    final check? => check.status != ServiceProbeStatus.available,
    null => phase == ProbePhase.failed,
  };

  ({String label, Color fill, Color ink}) pillOf(BuildContext context) {
    final status =
        check?.status ??
        (phase == ProbePhase.failed ? ServiceProbeStatus.failed : null);
    if (status != null) {
      final colors = _statusColors(context, status);
      return (
        label: _statusLabel(context, status),
        fill: colors.fill,
        ink: colors.ink,
      );
    }
    final scheme = context.colorScheme;
    final (label, _) = _statusOf(context, check, phase);
    return (
      label: label,
      fill: context.raisedSurfaceLevel.colorOf(scheme),
      ink: scheme.onSurfaceVariant,
    );
  }

  (String, Color) statusOf(BuildContext context) => switch (check) {
    ServiceCheck(status: ServiceProbeStatus.available, :final delay) => (
      delay != null
          ? '$delay ms'
          : _statusLabel(context, ServiceProbeStatus.available),
      context.colorScheme.onSurfaceVariant,
    ),
    final ServiceCheck check => (
      _statusLabel(context, check.status),
      _statusColor(context, check.status),
    ),
    null => _statusOf(context, null, phase),
  };

  Color? dotOf(BuildContext context) => switch (check) {
    final check? => _statusColor(context, check.status),
    null when phase == ProbePhase.failed => context.colorScheme.error,
    null => null,
  };
}

/// The status dot sits in a notch cleared from the tile rather than on a ring
/// painted in the surface colour, which differs between the card and the rows.
class ServiceBadge extends StatelessWidget {
  const ServiceBadge({
    super.key,
    required this.target,
    required this.size,
    this.radius,
    this.dot,
    this.enabled = true,
    this.color,
    this.ink,
  });

  static const _glyphShare = 0.56;

  final ServiceTarget target;
  final double size;
  final double? radius;
  final Color? dot;
  final bool enabled;
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground =
        ink ??
        (enabled
            ? colorScheme.onSurfaceVariant
            : colorScheme.onSurfaceVariant.opacity38);
    final fill = LiquidGlassScope.surfaceColorOf(
      context,
      color ?? context.raisedSurfaceLevel.colorOf(colorScheme),
      opacity: 0.08,
    );
    return CustomPaint(
      size: Size.square(size),
      painter: _BadgePainter(
        color: fill,
        radius: radius ?? AppCorner.fit(size),
        dot: dot,
        dotRadius: max(size / 10, 4),
        ring: max(size / 16, 2),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: DashboardInk(
            source: foreground,
            background: fill,
            child: SvgPicture.asset(
              'assets/images/services/${target.icon}.svg',
              width: size * _glyphShare,
              height: size * _glyphShare,
              excludeFromSemantics: true,
              theme: SvgTheme(currentColor: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

class _BadgePainter extends CustomPainter {
  const _BadgePainter({
    required this.color,
    required this.radius,
    required this.dot,
    required this.dotRadius,
    required this.ring,
  });

  final Color color;
  final double radius;
  final Color? dot;
  final double dotRadius;
  final double ring;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final tile = RSuperellipse.fromRectAndRadius(
      bounds,
      Radius.circular(radius),
    );
    final dot = this.dot;
    if (dot == null) {
      canvas.drawRSuperellipse(tile, Paint()..color = color);
      return;
    }
    final center = size.bottomRight(Offset(-dotRadius, -dotRadius));
    final gap = Path()
      ..addOval(Rect.fromCircle(center: center, radius: dotRadius + ring));
    canvas
      ..drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRSuperellipse(tile),
          gap,
        ),
        Paint()..color = color,
      )
      ..drawCircle(center, dotRadius, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_BadgePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.dot != dot ||
      oldDelegate.dotRadius != dotRadius ||
      oldDelegate.ring != ring;
}
