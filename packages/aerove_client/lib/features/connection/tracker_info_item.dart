import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _ruleText(TrackerInfo trackerInfo) {
  final rule = trackerInfo.rule;
  final rulePayload = trackerInfo.rulePayload;
  if (rulePayload.isNotEmpty) {
    return '$rule($rulePayload)';
  }
  return rule;
}

String _endpointText(String ip, String port) {
  if (ip.isEmpty) {
    return '';
  }
  if (port.isNotEmpty) {
    return '$ip:$port';
  }
  return ip;
}

void showTrackerInfoDetail(
  BuildContext context,
  TrackerInfo trackerInfo,
  String title, {
  bool isLive = false,
}) {
  showInSheet<void>(
    context,
    builder: (_) {
      return Consumer(
        builder: (context, ref, _) {
          final requests = ref.watch(
            requestsProvider.select((state) => state.list),
          );
          final dnsQueries = ref.watch(
            dnsQueriesProvider.select((state) => state.list),
          );
          return CommonScaffold(
            body: TrackerInfoDetailView(
              trackerInfo: trackerInfo,
              requests: requests,
              dnsQueries: dnsQueries,
              isLive: isLive,
            ),
            title: title,
          );
        },
      );
    },
  );
}

class TrackerInfoItem extends ConsumerWidget {
  final TrackerInfo trackerInfo;
  final bool isLive;
  final Function(String)? onClickKeyword;
  final Widget? action;
  final String detailTitle;

  const TrackerInfoItem({
    super.key,
    required this.trackerInfo,
    this.isLive = false,
    this.onClickKeyword,
    this.action,
    required this.detailTitle,
  });

  @override
  Widget build(BuildContext context, ref) {
    final showIcon = ref.watch(
      patchClashConfigProvider.select(
        (state) =>
            state.findProcessMode == FindProcessMode.always && system.isAndroid,
      ),
    );
    return RecordListItem(
      onTap: () => showTrackerInfoDetail(
        context,
        trackerInfo,
        detailTitle,
        isLive: isLive,
      ),
      header: _buildHeader(context),
      body: _TrackerInfoBody(
        trackerInfo: trackerInfo,
        showIcon: showIcon,
        onClickKeyword: onClickKeyword,
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final network = GlassText(
      trackerInfo.metadata.network.toUpperCase(),
      style: AppTextStyle.caption1
          .of(context, emphasized: true)
          .copyWith(color: context.colorScheme.onSurfaceVariant),
    );
    if (!isLive) {
      return RecordHeader(
        trailing: action,
        children: [RecordTimestamp(trackerInfo.start.showFull), network],
      );
    }
    final color = context.colorScheme.onSurfaceVariant;
    WidgetSpan arrow(Glyph glyph) => WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: GlyphIcon(glyph, size: 12, color: color),
    );
    return RecordHeader(
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          GlassText.rich(
            TextSpan(
              children: [
                arrow(AppGlyphs.arrowUp),
                TextSpan(
                  text: ' ${trafficRate(trackerInfo.uploadSpeed ?? 0)}   ',
                ),
                arrow(AppGlyphs.arrowDown),
                TextSpan(
                  text: ' ${trafficRate(trackerInfo.downloadSpeed ?? 0)}',
                ),
              ],
            ),
          ),
          ?action,
        ],
      ),
      children: [
        GlassText(
          trackerInfo.start.getLastUpdateTimeDesc(context, compact: true),
        ),
        network,
      ],
    );
  }
}

class _TrackerInfoBody extends StatelessWidget {
  final TrackerInfo trackerInfo;
  final bool showIcon;
  final Function(String)? onClickKeyword;

  const _TrackerInfoBody({
    required this.trackerInfo,
    required this.showIcon,
    this.onClickKeyword,
  });

  Widget _buildTitle(RecordTextStyles styles) {
    final metadata = trackerInfo.metadata;
    final title = GlassText.rich(
      TextSpan(
        children: [
          TextSpan(
            text: _endpointText(trackerInfo.title, metadata.destinationPort),
            style: styles.title,
          ),
          if (metadata.host.isNotEmpty && metadata.destinationIP.isNotEmpty)
            TextSpan(
              text: '  ${metadata.destinationIP}',
              style: styles.secondary,
            ),
        ],
      ),
    );
    final process = metadata.process;
    if (!showIcon || process.isEmpty) {
      return title;
    }
    return Row(
      spacing: 8,
      children: [
        GestureDetector(
          onTap: () => onClickKeyword?.call(process),
          child: PackageIcon(packageName: process, size: 24),
        ),
        Flexible(child: title),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final styles = RecordTextStyles.of(context);
    final metadata = trackerInfo.metadata;
    final rule = _ruleText(trackerInfo);
    final source = [
      trackerInfo.progressText,
      _endpointText(metadata.sourceIP, metadata.sourcePort),
    ].where((text) => text.isNotEmpty).join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        _buildTitle(styles),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (rule.isNotEmpty) GlassText(rule, style: styles.secondary),
            for (final (index, chain) in trackerInfo.chains.reversed.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (index > 0 || rule.isNotEmpty) const RecordArrow(),
                  Flexible(
                    child: TonalChip(
                      label: chain,
                      color: context.raisedSurfaceLevel.colorOf(colorScheme),
                      foregroundColor: colorScheme.onSurfaceVariant,
                      onPressed: () => onClickKeyword?.call(chain),
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (source.isNotEmpty) GlassText(source, style: styles.secondary),
      ],
    );
  }
}

class TrackerInfoDetailView extends StatelessWidget {
  final TrackerInfo trackerInfo;
  final List<TrackerInfo> requests;
  final List<DnsQuery> dnsQueries;
  final bool isLive;

  const TrackerInfoDetailView({
    super.key,
    required this.trackerInfo,
    this.requests = const [],
    this.dnsQueries = const [],
    this.isLive = false,
  });

  Widget _buildChains(BuildContext context) {
    return DetailRow(
      title: context.appLocalizations.proxyChains,
      value: Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (index, chain) in trackerInfo.chains.reversed.indexed)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (index > 0) const RecordArrow(),
                Flexible(child: MetaChip(label: chain)),
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> _buildRows(List<(String, String)> entries) {
    return [
      for (final (title, value) in entries)
        if (value.isNotEmpty) DetailRow.text(title: title, value: value),
    ];
  }

  List<Widget> _buildLinkedDns(BuildContext context, List<DnsQuery> linkedDns) {
    final appLocalizations = context.appLocalizations;
    return [
      for (final (index, query) in linkedDns.indexed)
        DetailRow(
          key: ValueKey(
            'linkedDns_${query.type}_${query.domain}_${query.time.microsecondsSinceEpoch}_$index',
          ),
          title: '${query.type}  ${query.domain}',
          value: GlassText(
            [
              if (query.summary.isNotEmpty) query.summary,
              if (query.cached) appLocalizations.cache,
              '${query.delay} ms',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
  }

  List<Widget> _buildTimeline(
    BuildContext context,
    List<ConnectionTimelineEvent> events,
  ) {
    final appLocalizations = context.appLocalizations;
    String kindLabel(ConnectionTimelineKind kind) => switch (kind) {
      ConnectionTimelineKind.dns => appLocalizations.timelineDns,
      ConnectionTimelineKind.rule => appLocalizations.timelineRule,
      ConnectionTimelineKind.route => appLocalizations.timelineProxy,
      ConnectionTimelineKind.connection => appLocalizations.timelineConnection,
      ConnectionTimelineKind.status => appLocalizations.timelineStatus,
    };
    return [
      for (final (index, event) in events.indexed)
        DecorationListItem(
          key: ValueKey('timeline_${event.kind.name}_$index'),
          title: GlassText(
            '${kindLabel(event.kind)}: ${event.title}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: event.notes.isEmpty
              ? null
              : GlassText(
                  event.notes.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(
                        color: event.tone == RecordTone.error
                            ? context.colorScheme.error
                            : context.colorScheme.onSurfaceVariant,
                      ),
                ),
          trailing: event.at == null ? null : GlassText(event.at!.showFull),
        ),
    ];
  }

  List<Widget> _buildRelated(
    BuildContext context,
    List<RelatedConnection> related,
  ) {
    final appLocalizations = context.appLocalizations;
    String reasonLabel(RelatedConnectionReason reason) => switch (reason) {
      RelatedConnectionReason.sameHost => appLocalizations.relatedSameHost,
      RelatedConnectionReason.sameTarget => appLocalizations.relatedSameTarget,
      RelatedConnectionReason.sameDns => appLocalizations.relatedSameDns,
      RelatedConnectionReason.sameRule => appLocalizations.relatedSameRule,
      RelatedConnectionReason.sameExit => appLocalizations.relatedSameExit,
    };
    return [
      for (final entry in related)
        DecorationListItem(
          key: ValueKey('relatedConnection_${entry.trackerInfo.id}'),
          title: GlassText(
            entry.trackerInfo.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final reason in entry.reasons)
                RecordLabel(label: reasonLabel(reason)),
            ],
          ),
          trailing: entry.trackerInfo.start.showTime.trim().isEmpty
              ? null
              : GlassText(entry.trackerInfo.start.showTime.trim()),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final metadata = trackerInfo.metadata;
    final rule = _ruleText(trackerInfo);
    final linkedDns = linkedDnsQueriesOf(trackerInfo, dnsQueries);
    final related = relatedConnectionsOf(
      trackerInfo,
      requests,
      dnsQueries: dnsQueries,
    );
    final timeline = connectionTimelineEvents(
      appLocalizations: appLocalizations,
      trackerInfo: trackerInfo,
      dnsQueries: dnsQueries,
      linkedQueries: linkedDns,
      isLive: isLive,
    );
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
        bottom: 20 + context.bottomInset,
        top: context.contentTopPadding,
      ),
      children: [
        generateSection(
          title: appLocalizations.basicInfo,
          items: _buildRows([
            (appLocalizations.creationTime, trackerInfo.start.showFull),
            (appLocalizations.networkType, metadata.network),
            (appLocalizations.process, trackerInfo.progressText),
            (appLocalizations.rule, rule),
            (appLocalizations.upload, trafficAmount(trackerInfo.upload)),
            (appLocalizations.download, trafficAmount(trackerInfo.download)),
          ]),
        ),
        generateSection(
          title: appLocalizations.address,
          items: _buildRows([
            (appLocalizations.host, metadata.host),
            (
              appLocalizations.source,
              _endpointText(metadata.sourceIP, metadata.sourcePort),
            ),
            (
              appLocalizations.destination,
              _endpointText(metadata.destinationIP, metadata.destinationPort),
            ),
            (
              appLocalizations.destinationGeoIP,
              metadata.destinationGeoIP.join(' '),
            ),
            (appLocalizations.destinationIPASN, metadata.destinationIPASN),
            (appLocalizations.remoteDestination, metadata.remoteDestination),
          ]),
        ),
        if (trackerInfo.chains.isNotEmpty)
          generateSection(
            title: appLocalizations.connectionRoute,
            items: [_buildChains(context)],
          ),
        if (linkedDns.isNotEmpty)
          generateSection(
            title: appLocalizations.dnsAssociation,
            items: _buildLinkedDns(context, linkedDns),
          ),
        generateSection(
          title: appLocalizations.timeline,
          items: _buildTimeline(context, timeline),
        ),
        generateSection(
          title: appLocalizations.proxies,
          items: _buildRows([
            (appLocalizations.specialProxy, metadata.specialProxy),
            (appLocalizations.specialRules, metadata.specialRules),
            (appLocalizations.dnsMode, metadata.dnsMode?.name ?? ''),
          ]),
        ),
        if (related.isNotEmpty)
          generateSection(
            title: appLocalizations.relatedConnections,
            items: _buildRelated(context, related),
          ),
      ],
    );
  }
}
