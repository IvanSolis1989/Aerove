import 'dart:async';

import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/providers/app.dart';
import 'package:aerove_concord/views/dashboard/layout.dart';
import 'package:aerove_concord/views/dashboard/style.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'card.dart';
import 'connections_table.dart';
import 'traffic_beat.dart';

/// The counts of the three feeds, each opening its list, for the phone and
/// for a desktop page too short for the table.
class ConnectionStatsCard extends ConsumerStatefulWidget {
  const ConnectionStatsCard({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<ConnectionStatsCard> createState() =>
      _ConnectionStatsCardState();
}

class _ConnectionStatsCardState extends ConsumerState<ConnectionStatsCard>
    with
        WidgetsBindingObserver,
        ActivePollingMixin<ConnectionStatsCard>,
        RouteMotionHoldMixin<ConnectionStatsCard>,
        ConnectionsPolling<ConnectionStatsCard>,
        TrafficBeatMixin<ConnectionStatsCard> {
  static const _inset = 8.0;

  late var _connections = connectionCount.value;
  late var _requests = ref.read(requestCountProvider);
  late var _dns = ref.read(dnsQueryCountProvider);
  Timer? _throttle;

  @override
  bool get pollsConnections => false;

  @override
  void initState() {
    super.initState();
    connectionCount.addListener(_connectionsMoved);
    ref.listenManual(requestCountProvider, (_, _) => _eventsCounted());
    ref.listenManual(dnsQueryCountProvider, (_, _) => _eventsCounted());
  }

  void _connectionsMoved() => showOnBeat(_showCounts);

  // Requests and queries move per event, too often to redraw for each.
  void _eventsCounted() {
    if (ref.read(runTimeProvider) != null) {
      showOnBeat(_showCounts);
    } else {
      _throttle ??= Timer(renderThrottleDuration, _showCounts);
    }
  }

  void _showCounts() {
    _throttle?.cancel();
    _throttle = null;
    if (!mounted) {
      return;
    }
    setState(() {
      _connections = connectionCount.value;
      _requests = ref.read(requestCountProvider);
      _dns = ref.read(dnsQueryCountProvider);
    });
  }

  @override
  void dispose() {
    _throttle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final radius =
        dashboardCardRadius(DashboardDensityScope.of(context)) - _inset;
    Widget stat(DashboardFeed feed, int count) => MemoBuilder(
      inputs: [feed, radius, count, appLocalizations],
      builder: (_) =>
          _Stat(feed: feed, shape: AppShape.all(radius), count: _Count(count)),
    );
    final counts = Row(
      children: [
        stat(DashboardFeed.connections, _connections),
        stat(DashboardFeed.requests, _requests),
        stat(DashboardFeed.dns, _dns),
      ],
    );
    if (widget.embedded) return counts;
    return DashboardCard(
      semanticLabel: appLocalizations.connectionStats,
      padding: const EdgeInsets.all(_inset),
      child: counts,
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    return GlassText(
      dashboardCount(count),
      inkRole: GlassInkRole.body,
      maxLines: 1,
      style: DashboardText.figure(
        context,
        AppTextStyle.title2,
      ).copyWith(letterSpacing: 0),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.feed, required this.shape, required this.count});

  final DashboardFeed feed;
  final OutlinedBorder shape;
  final Widget count;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PressSurface(
        fill: Colors.transparent,
        shape: shape,
        padding: const EdgeInsets.symmetric(vertical: 10),
        childFills: true,
        onPressed: () => openDashboardFeed(context, feed),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 2,
          children: [
            count,
            GlassText(
              feed.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DashboardText.label(context),
            ),
          ],
        ),
      ),
    );
  }
}
