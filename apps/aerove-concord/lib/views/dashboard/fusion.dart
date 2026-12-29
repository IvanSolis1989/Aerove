import 'package:aerove_concord/enum/enum.dart';

const _families = [
  {DashboardWidget.currentOutbound, DashboardWidget.networkSpeed},
  {
    DashboardWidget.outboundMode,
    DashboardWidget.vpnButton,
    DashboardWidget.intranetIp,
  },
  {DashboardWidget.serviceStatus, DashboardWidget.connectionStats},
];

Set<DashboardWidget> _familyOf(DashboardWidget card) => _families.firstWhere(
  (family) => family.contains(card),
  orElse: () => {card},
);

/// Keep the saved member order separate from the order of the visible cards.
Map<DashboardWidget, Set<DashboardWidget>> dashboardGroups(
  Iterable<DashboardWidget> saved,
  SupportPlatform platform,
) {
  final groups = <DashboardWidget, Set<DashboardWidget>>{};
  for (final card in saved) {
    if (!card.platforms.contains(platform)) continue;
    final identity = _familyOf(card).first;
    groups.putIfAbsent(identity, () => {}).add(card);
  }
  return groups;
}

List<DashboardWidget> hideDashboardGroup(
  List<DashboardWidget> saved,
  SupportPlatform platform,
  DashboardWidget identity,
) {
  if (identity == DashboardWidget.currentOutbound) return saved;
  final members = dashboardGroups(saved, platform)[identity];
  return [
    for (final card in saved)
      if (members?.contains(card) != true) card,
  ];
}

List<DashboardWidget> restoreDashboardGroup(
  List<DashboardWidget> saved,
  SupportPlatform platform,
  DashboardWidget identity,
) => [
  ...saved,
  for (final card in _familyOf(identity))
    if (card.platforms.contains(platform) && !saved.contains(card)) card,
];

List<DashboardWidget> moveDashboardGroup(
  List<DashboardWidget> saved,
  SupportPlatform platform,
  DashboardWidget identity,
  DashboardWidget? before,
) {
  final groups = dashboardGroups(saved, platform);
  final order = groups.keys.toList();
  final from = order.indexOf(identity);
  if (from < 0 || identity == before) return saved;
  final next = from + 1 < order.length ? order[from + 1] : null;
  if (next == before) return saved;
  final target = groups[before];
  if (before != null && target == null) return saved;
  final moving = groups[identity]!;
  final result = saved.where((card) => !moving.contains(card)).toList();
  final at = target == null
      ? result.lastIndexWhere((card) => card.platforms.contains(platform)) + 1
      : result.indexWhere(target.contains);
  return result..insertAll(at, moving);
}
