import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/ui/color.dart';
import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

extension ConnectionOrderL10n on ConnectionOrder {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ConnectionOrder.time => appLocalizations.time,
      ConnectionOrder.total => appLocalizations.totalTraffic,
      ConnectionOrder.speed => appLocalizations.filterOrderSpeed,
    };
  }
}

extension ConnectionStatusL10n on ConnectionStatus {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ConnectionStatus.all => appLocalizations.filterStatusAll,
      ConnectionStatus.proxied => appLocalizations.filterStatusProxied,
      ConnectionStatus.direct => appLocalizations.filterStatusDirect,
    };
  }
}

extension DnsQueryStatusL10n on DnsQueryStatus {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DnsQueryStatus.all => appLocalizations.filterStatusAll,
      DnsQueryStatus.failed => appLocalizations.filterStatusFailed,
      DnsQueryStatus.cached => appLocalizations.filterStatusCached,
    };
  }
}

extension RecordFacetKindL10n on RecordFacetKind {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      RecordFacetKind.network => appLocalizations.protocol,
      RecordFacetKind.rule => appLocalizations.rule,
      RecordFacetKind.app => appLocalizations.app,
      RecordFacetKind.proxy => appLocalizations.outboundExit,
      RecordFacetKind.type => appLocalizations.recordType,
      RecordFacetKind.initiator => appLocalizations.initiator,
      RecordFacetKind.rcode => appLocalizations.responseCode,
    };
  }
}

extension PageLabelL10n on PageLabel {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      PageLabel.dashboard => appLocalizations.dashboard,
      PageLabel.proxies => appLocalizations.proxies,
      PageLabel.profiles => appLocalizations.profiles,
      PageLabel.tools => appLocalizations.tools,
      PageLabel.logs => appLocalizations.logs,
      PageLabel.requests => appLocalizations.recentRequests,
      PageLabel.resources => appLocalizations.resources,
      PageLabel.connections => appLocalizations.liveConnections,
      PageLabel.dns => appLocalizations.dnsQueries,
      PageLabel.usage => appLocalizations.trafficUsage,
    };
  }
}

extension DnsQueryInitiatorL10n on DnsQueryInitiator {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DnsQueryInitiator.app => appLocalizations.app,
      DnsQueryInitiator.rule => appLocalizations.rule,
      DnsQueryInitiator.direct => appLocalizations.direct,
      DnsQueryInitiator.proxy => appLocalizations.proxies,
      DnsQueryInitiator.other => appLocalizations.other,
    };
  }
}

extension UsagePeriodL10n on UsagePeriod {
  String get periodLabel {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      UsagePeriod.day => appLocalizations.usageDay,
      UsagePeriod.week => appLocalizations.usageWeek,
      UsagePeriod.month => appLocalizations.usageMonth,
    };
  }
}

extension UsageDimensionL10n on UsageDimension {
  String get dimensionLabel {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      UsageDimension.app => appLocalizations.app,
      UsageDimension.domain => appLocalizations.domain,
      UsageDimension.host => appLocalizations.host,
      UsageDimension.node => appLocalizations.usageNode,
    };
  }
}

extension ModeL10n on Mode {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      Mode.rule => appLocalizations.rule,
      Mode.global => appLocalizations.global,
      Mode.direct => appLocalizations.direct,
    };
  }
}

extension ProxiesTypeL10n on ProxiesType {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxiesType.tab => appLocalizations.tab,
      ProxiesType.list => appLocalizations.list,
    };
  }
}

extension ProxyCardTypeL10n on ProxyCardType {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxyCardType.loose => appLocalizations.loose,
      ProxyCardType.standard => appLocalizations.standard,
      ProxyCardType.compact => appLocalizations.compact,
    };
  }
}

extension HotActionL10n on HotAction {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      HotAction.start => appLocalizations.actionStart,
      HotAction.view => appLocalizations.actionView,
      HotAction.mode => appLocalizations.actionMode,
      HotAction.proxy => appLocalizations.actionProxy,
      HotAction.tun => appLocalizations.actionTun,
      HotAction.ruleMode => appLocalizations.actionRuleMode,
      HotAction.globalMode => appLocalizations.actionGlobalMode,
      HotAction.directMode => appLocalizations.actionDirectMode,
      HotAction.delayTest => appLocalizations.actionDelayTest,
      HotAction.updateProfiles => appLocalizations.actionUpdateProfiles,
      HotAction.copyEnv => appLocalizations.copyEnvVar,
      HotAction.exit => appLocalizations.exit,
    };
  }
}

extension RestoreStrategyL10n on RestoreStrategy {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      RestoreStrategy.compatible => appLocalizations.restoreStrategyCompatible,
      RestoreStrategy.override => appLocalizations.restoreStrategyOverride,
    };
  }
}

extension ColorStyleL10n on ColorStyle {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ColorStyle.vivid => appLocalizations.vividStyle,
      ColorStyle.tinted => appLocalizations.tintedStyle,
      ColorStyle.soft => appLocalizations.softStyle,
      ColorStyle.monochrome => appLocalizations.monochromeScheme,
    };
  }
}

extension LiquidGlassModeL10n on LiquidGlassMode {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      LiquidGlassMode.none => appLocalizations.liquidGlassModeNone,
      LiquidGlassMode.standard => appLocalizations.liquidGlassModeStandard,
      LiquidGlassMode.ultra => appLocalizations.liquidGlassModeUltra,
    };
  }
}

extension LocaleL10n on Locale {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (toString()) {
      'en' => appLocalizations.en,
      'es' => appLocalizations.es,
      'fr' => appLocalizations.fr,
      'ja' => appLocalizations.ja,
      'ko' => appLocalizations.ko,
      'ru' => appLocalizations.ru,
      'zh_CN' => appLocalizations.zhCN,
      final code => code,
    };
  }
}
