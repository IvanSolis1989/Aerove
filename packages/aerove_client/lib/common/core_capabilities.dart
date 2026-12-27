import 'package:fl_clash/enum/enum.dart';

/// Outbound types the fixed Meow admission path accepts.
const meowSupportedProxyTypes = {
  'ss',
  'http',
  'socks5',
  'snell',
  'trusttunnel',
  'tuic',
  'hysteria2',
  'vless',
  'trojan',
  'anytls',
  'vmess',
  'direct',
};

/// Listener types the fixed Lite host accepts.
const meowListenerTypes = {
  'mixed',
  'http',
  'socks5',
  'tproxy',
  'shadowsocks',
  'ss',
};

/// Listener fields MeowSourceConfig admits.
const meowListenerFields = {
  'name',
  'type',
  'port',
  'listen',
  'tproxy-sni',
  'firewall',
  'udp-timeout',
  'max-connections',
  'cipher',
  'password',
  'udp',
  'simple-obfs',
};

class CoreCapabilities {
  const CoreCapabilities._({
    required this.coreId,
    required this.tunStacks,
    required this.defaultTunStack,
    required this.tunCongestionControllers,
    required this.defaultTunCongestionController,
    required this.androidHostTun,
    required this.globalTcpKeepAliveTuning,
    required this.geoDataLoaderSelection,
    required this.httpCapture,
    required this.usageLedger,
  });

  static const mihomo = CoreCapabilities._(
    coreId: 'mihomo',
    tunStacks: ['gvisor', 'system', 'mixed', 'mips'],
    defaultTunStack: 'mips',
    tunCongestionControllers: ['cubic', 'reno', 'bbr', 'bbr3'],
    defaultTunCongestionController: 'cubic',
    androidHostTun: false,
    globalTcpKeepAliveTuning: true,
    geoDataLoaderSelection: true,
    httpCapture: false,
    usageLedger: true,
  );
  static const meow = CoreCapabilities._(
    coreId: 'meow-rs',
    tunStacks: ['lwip'],
    defaultTunStack: 'lwip',
    tunCongestionControllers: ['builtin'],
    defaultTunCongestionController: 'builtin',
    androidHostTun: true,
    globalTcpKeepAliveTuning: false,
    geoDataLoaderSelection: false,
    httpCapture: false,
    usageLedger: true,
  );

  static CoreCapabilities forCore(String coreId) => switch (coreId) {
    'mihomo' => mihomo,
    'meow-rs' => meow,
    _ => throw ArgumentError.value(coreId, 'coreId', 'Unknown core'),
  };

  final String coreId;
  final List<String> tunStacks;
  final String defaultTunStack;
  final List<String> tunCongestionControllers;
  final String defaultTunCongestionController;
  final bool androidHostTun;
  final bool globalTcpKeepAliveTuning;
  final bool geoDataLoaderSelection;

  bool supportsProxyType(String type) =>
      !androidHostTun || meowSupportedProxyTypes.contains(type);

  bool get supportsLegacyVmess => !androidHostTun;

  List<String> supportedChoices(ProxyField field, List<String> choices) {
    if (!androidHostTun) return choices;
    return switch (field) {
      ProxyField.network =>
        choices
            .where(const {'tcp', 'ws', 'grpc', 'h2', 'xhttp'}.contains)
            .toList(),
      ProxyField.obfs => choices.where(const {'salamander'}.contains).toList(),
      _ => choices,
    };
  }

  bool get supportsLegacyInboundKeys => !androidHostTun;

  bool get supportsInboundListeners => true;

  /// Whether a parsed listener mapping can be handed to this core.
  bool acceptsInboundListener(
    Map<String, Object?> listener, {
    required Set<String> names,
  }) {
    if (!androidHostTun) return true;
    for (final key in listener.keys) {
      if (!meowListenerFields.contains(key)) return false;
    }
    final name = listener['name'];
    final type = listener['type'];
    final port = listener['port'];
    if (name is! String || name.trim().isEmpty || !names.add(name)) {
      return false;
    }
    if (type is! String || !meowListenerTypes.contains(type)) return false;
    if (port is! int || port < 1 || port > 65535) return false;
    if (listener.containsKey('listen') && listener['listen'] is! String) {
      return false;
    }
    if (type == 'tproxy' && listener['firewall'] != false) return false;
    if (type == 'ss' || type == 'shadowsocks') {
      final cipher = listener['cipher'];
      final password = listener['password'];
      if (cipher is! String ||
          cipher.isEmpty ||
          password is! String ||
          password.isEmpty) {
        return false;
      }
    }
    return true;
  }

  /// Whether the Core reports captured HTTP requests for a connection.
  /// Neither shipped Core exposes HTTP capture fields yet.
  final bool httpCapture;

  /// Whether this product has the local usage ledger page and collector.
  final bool usageLedger;
}
