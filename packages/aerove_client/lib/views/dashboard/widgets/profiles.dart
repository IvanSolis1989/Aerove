import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/profiles/add.dart';
import 'package:fl_clash/views/profiles/custom/custom.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'card.dart';
import 'profile_detail.dart';

typedef _Usage = ({int used, int total, double share});

_Usage? _usageOf(SubscriptionInfo? info) {
  if (info == null || info.usage == null) {
    return null;
  }
  final used = info.used!;
  return (used: used, total: info.knownTotal!, share: info.usage!);
}

DateTime? _expiryOf(SubscriptionInfo? info) {
  return info?.expireDate;
}

int _daysLeft(DateTime expiry) =>
    math.max(0, expiry.difference(DateTime.now()).inDays);

String _expiryText(BuildContext context, DateTime expiry) =>
    context.appLocalizations.profileExpiresIn(expiry.show, _daysLeft(expiry));

void _openProfile(BuildContext context, Profile? profile) {
  switch (profile) {
    case null:
      showAddProfilePage(context);
    case Profile(type: ProfileType.custom, :final id):
      showCustomProfileSheet(context, id);
    case _:
      showProfileDetailSheet(context);
  }
}

const _nearlyUsedShare = 0.9;

String _percentOf(double share) => '${(share * 100).round()}%';

String _sourceOf(BuildContext context, ProfileType type) => switch (type) {
  ProfileType.url => context.appLocalizations.remote,
  ProfileType.file => context.appLocalizations.local,
  ProfileType.custom => context.appLocalizations.custom,
};

class ProfilesCard extends ConsumerWidget {
  const ProfilesCard({super.key});

  static const _soonDays = 7;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final mobile = !density.isDesktop;
    final compact = density.isCompact;
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(
      currentProfileProvider.select(
        (profile) => profile == null
            ? null
            : (
                id: profile.id,
                type: profile.type,
                realLabel: profile.realLabel,
                subscriptionInfo: profile.sourceSubscriptionInfo,
                lastUpdateDate: profile.lastUpdateDate,
                updatingKey: profile.updatingKey,
              ),
      ),
    );
    final switchable = ref.watch(
      profilesProvider.select((profiles) => profiles.length > 1),
    );
    final usage = _usageOf(profile?.subscriptionInfo);
    final expiry = _expiryOf(profile?.subscriptionInfo);
    final updatedAt = profile?.lastUpdateDate;
    final label = DashboardText.label(context);
    final figure = mobile
        ? AppTextStyle.title3
        : (compact ? AppTextStyle.callout : AppTextStyle.headline);
    final name = mobile || !compact
        ? AppTextStyle.headline
        : AppTextStyle.callout;
    final endText = switch ((profile, expiry)) {
      (_, final expiry?) => appLocalizations.profileDaysLeft(_daysLeft(expiry)),
      (final profile?, null) => _sourceOf(context, profile.type),
      _ => null,
    };
    final Widget? end = switch ((endText, expiry)) {
      (final text?, final expiry?) => Tooltip(
        message: _expiryText(context, expiry),
        child: GlassText(
          text,
          maxLines: 1,
          style: _daysLeft(expiry) <= _soonDays
              ? label.copyWith(color: DashboardColors.of(context).warn)
              : label,
        ),
      ),
      (final text?, null) => GlassText(text, maxLines: 1, style: label),
      _ => null,
    };
    final sync = profile != null && profile.type == ProfileType.url
        ? _SyncButton(profileId: profile.id, updatingKey: profile.updatingKey)
        : null;
    final nameRow = Row(
      children: [
        Flexible(
          child: GlassText.rich(
            EmojiText.spanOf(
              profile?.realLabel ?? appLocalizations.addProfile,
              name.of(context, emphasized: true),
            ),
            inkRole: GlassInkRole.body,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: name.of(context, emphasized: true),
          ),
        ),
        if (profile != null && switchable)
          SizedBox(
            height: name.leading,
            child: DashboardIconButton(
              glyph: AppGlyphs.swap,
              tooltip: appLocalizations.switchProfile,
              onPressed: () => showProfilesSheet(context),
            ),
          ),
      ],
    );
    return DashboardCard(
      semanticLabel: appLocalizations.profile,
      onTap: mobile || profile == null
          ? () => _openProfile(context, ref.read(currentProfileProvider))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: mobile ? MainAxisSize.min : MainAxisSize.max,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.profiles,
            title: appLocalizations.profile,
            chevron: mobile,
            trailing: [
              if (mobile)
                ?sync
              else
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ?sync,
                      DashboardIconButton(
                        glyph: AppGlyphs.chevronForward,
                        tooltip: appLocalizations.details(
                          appLocalizations.profile,
                        ),
                        onPressed: () => _openProfile(
                          context,
                          ref.read(currentProfileProvider),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          SizedBox(height: mobile ? 12 : 10),
          if (compact && end != null)
            DashboardCappedRow(spacing: _rowGap, start: nameRow, end: end)
          else
            nameRow,
          if (profile != null && !compact)
            LayoutBuilder(
              builder: (context, constraints) {
                final time = updatedAt?.getLastUpdateTimeDesc(context);
                final updated = time == null
                    ? null
                    : appLocalizations.profileUpdatedAt(time);
                final fits =
                    updated == null ||
                    _widthOf(updated, label) +
                            _rowGap +
                            _widthOf(endText ?? '', label) <=
                        constraints.maxWidth;
                return Row(
                  spacing: _rowGap,
                  children: [
                    Expanded(
                      child: GlassText(
                        (fits ? updated : time) ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: label,
                      ),
                    ),
                    ?end,
                  ],
                );
              },
            ),
          if (profile != null) ...[
            if (mobile) const SizedBox(height: 14) else const Spacer(),
            if (usage != null)
              _UsageMeter(
                usage: usage,
                figure: figure,
                gap: mobile ? 8 : 6,
                grows: mobile,
              )
            else if (profile.subscriptionInfo case final info?)
              GlassText(
                subscriptionQuotaSummary(context, info),
                style: label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              )
            else
              _ConfigStats(figure: figure),
          ],
        ],
      ),
    );
  }
}

const _rowGap = 12.0;

double _widthOf(String text, TextStyle style) =>
    globalState.measure.computeTextSize(Text(text, style: style)).width;

class _SyncButton extends ConsumerWidget {
  const _SyncButton({required this.profileId, required this.updatingKey});

  final int profileId;
  final String updatingKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(updatingKey));
    if (isUpdating) {
      return const SizedBox.square(
        dimension: 32,
        child: Center(child: CommonCircleLoading(size: 18)),
      );
    }
    return DashboardIconButton(
      glyph: AppGlyphs.sync,
      tooltip: context.appLocalizations.update,
      onPressed: () {
        final latest = ref.read(profilesProvider).getProfile(profileId);
        if (latest != null) syncProfile(ref, latest);
      },
    );
  }
}

class _ConfigStats extends ConsumerStatefulWidget {
  const _ConfigStats({required this.figure});

  final AppTextStyle figure;

  @override
  ConsumerState<_ConfigStats> createState() => _ConfigStatsState();
}

class _ConfigStatsState extends ConsumerState<_ConfigStats>
    with ConfigCountsWatch<_ConfigStats> {
  @override
  Widget build(BuildContext context) {
    watchConfigCounts();
    final providers = ref.watch(providersProvider);
    final appLocalizations = context.appLocalizations;
    final stats = switch (configCounts) {
      final counts? => profileStatsOf(counts, providers),
      null => null,
    };
    final figure = DashboardText.figure(
      context,
      widget.figure,
    ).copyWith(letterSpacing: 0);
    final label = DashboardText.label(context);
    Widget item(int? value, String name, CrossAxisAlignment alignment) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: alignment,
          children: [
            if (value != null)
              GlassText(
                dashboardCount(value),
                inkRole: GlassInkRole.body,
                maxLines: 1,
                style: figure,
              )
            else if (configCountsFailed)
              GlassText(
                '—',
                inkRole: GlassInkRole.body,
                maxLines: 1,
                style: figure,
              )
            else
              SkeletonText(width: widget.figure.size * 1.5, style: figure),
            GlassText(name, maxLines: 1, style: label),
          ],
        );
    return LayoutBuilder(
      builder: (context, constraints) {
        final group = appLocalizations.proxyGroupsShort;
        final proxies = appLocalizations.proxies;
        final rules = appLocalizations.rules;
        double width(int? value, String name) => math.max(
          _widthOf(value == null ? '—' : dashboardCount(value), figure),
          _widthOf(name, label),
        );
        final outer = math.max(
          width(stats?.groups, group),
          width(stats?.rules, rules),
        );
        final minWidth = outer * 2 + width(stats?.proxies, proxies) + 32;
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: math.max(constraints.maxWidth, minWidth),
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: item(stats?.groups, group, CrossAxisAlignment.start),
                  ),
                ),
                item(stats?.proxies, proxies, CrossAxisAlignment.center),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: item(stats?.rules, rules, CrossAxisAlignment.end),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _UsageMeter extends StatelessWidget {
  const _UsageMeter({
    required this.usage,
    required this.figure,
    required this.gap,
    required this.grows,
  });

  final _Usage usage;
  final AppTextStyle figure;
  final double gap;

  /// A desktop card has a fixed height, so its usage scales down instead.
  final bool grows;

  @override
  Widget build(BuildContext context) {
    final glass = LiquidGlassScope.of(context);
    final source = context.colorScheme.onSurface;
    final warning = usage.share >= _nearlyUsedShare;
    Widget progress({bool active = true, bool track = true}) => CustomPaint(
      painter: _WavyProgressPainter(
        value: usage.share,
        active: warning
            ? DashboardColors.of(context).warn
            : glass
            ? source
            : context.colorScheme.primary,
        track: DashboardColors.of(context).tone2,
        paintActive: active,
        paintTrack: track,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final percent = DashboardText.figure(
              context,
              figure,
            ).copyWith(letterSpacing: 0);
            final unit = DashboardText.unit(
              context,
              AppTextStyle.footnote,
            ).copyWith(color: glass ? source : null);
            final used = ' ${context.appLocalizations.usedShort}';
            final traffic =
                '${trafficAmount(usage.used)} / ${trafficAmount(usage.total)}';
            final trafficStyle = AppTextStyle.footnote
                .of(context)
                .toTabular
                .copyWith(color: context.colorScheme.onSurfaceVariant);
            final percentWidth = _widthOf(_percentOf(usage.share), percent);
            final trafficWidth = _widthOf(traffic, trafficStyle);
            final inline =
                percentWidth + _rowGap + trafficWidth <= constraints.maxWidth;
            final showUnit =
                percentWidth + _widthOf(used, unit) + _rowGap + trafficWidth <=
                constraints.maxWidth;
            final share = GlassText.rich(
              TextSpan(
                children: [
                  TextSpan(text: _percentOf(usage.share), style: percent),
                  if (showUnit) TextSpan(text: used, style: unit),
                ],
              ),
              style: glass ? TextStyle(color: source) : null,
              inkRole: GlassInkRole.body,
            );
            final amounts = GlassText(
              traffic,
              textAlign: TextAlign.end,
              style: trafficStyle,
            );
            if (!inline && grows) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  share,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: amounts,
                  ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: _rowGap,
              children: [
                share,
                Expanded(
                  child: inline
                      ? amounts
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: amounts,
                        ),
                ),
              ],
            );
          },
        ),
        SizedBox(height: gap),
        SizedBox(
          height: 12,
          child: glass && !warning
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    progress(active: false),
                    GlassInk(
                      source: source,
                      role: GlassInkRole.icon,
                      child: progress(track: false),
                    ),
                  ],
                )
              : progress(),
        ),
      ],
    );
  }
}

/// The M3 Expressive wavy linear indicator: a wave up to [value], a gap,
/// then a flat track ending in a stop dot.
class _WavyProgressPainter extends CustomPainter {
  const _WavyProgressPainter({
    required this.value,
    required this.active,
    required this.track,
    this.paintActive = true,
    this.paintTrack = true,
  });

  static const _stroke = 4.0;
  static const _amplitude = 3.0;
  static const _wavelength = 12.0;
  static const _gap = 6.0;
  static const _stop = 4.0;

  final double value;
  final Color active;
  final Color track;
  final bool paintActive;
  final bool paintTrack;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    const start = _stroke / 2;
    final end = size.width - _stroke / 2;
    final split = start + (end - start) * value;
    final paint = Paint()
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (paintActive && value > 0) {
      final wave = Path()..moveTo(start, mid);
      for (var x = start; x <= split; x += 1) {
        wave.lineTo(
          x,
          mid + _amplitude * math.sin((x - start) / _wavelength * 2 * math.pi),
        );
      }
      canvas.drawPath(wave, paint..color = active);
    }
    final trackStart = value > 0 ? split + _gap + _stroke : start;
    if (paintTrack && trackStart < end - _stop) {
      canvas.drawLine(
        Offset(trackStart, mid),
        Offset(end - _stop - _gap, mid),
        paint..color = track,
      );
    }
    if (paintActive && value < 1) {
      canvas.drawCircle(
        Offset(end - _stop / 2, mid),
        _stop / 2,
        Paint()..color = active,
      );
    }
  }

  @override
  bool shouldRepaint(_WavyProgressPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.active != active ||
      oldDelegate.track != track ||
      oldDelegate.paintActive != paintActive ||
      oldDelegate.paintTrack != paintTrack;
}
