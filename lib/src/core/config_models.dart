class ConfigRoot {
  ConfigRoot({
    required this.network,
    required this.apps,
    required this.logLevel,
  });

  final NetworkConfig network;
  final List<AppTunnel> apps;
  final int logLevel;

  static ConfigRoot defaults() {
    return ConfigRoot(
      network: NetworkConfig.defaults(),
      apps: <AppTunnel>[],
      logLevel: 1,
    );
  }

  factory ConfigRoot.fromJson(Map<String, dynamic> json) {
    // OpenP2P writes the shared config using lower-case json tags
    // (network/apps), while Flutter writes the legacy upper-case keys
    // (Network/Apps). Read both forms so starting the Android core does not
    // reset the Flutter configuration on the next launch.
    final networkJson = (json['Network'] ?? json['network']) as Map?;
    final appsValue = json['Apps'] ?? json['apps'];
    final network = NetworkConfig.fromJson(
      networkJson?.cast<String, dynamic>() ?? const {},
    );
    final appsJson = (appsValue as List?) ?? const [];
    return ConfigRoot(
      network: network,
      apps: appsJson
          .whereType<Map>()
          .map((e) => AppTunnel.fromJson(e.cast<String, dynamic>()))
          .toList(),
      logLevel: ((json['LogLevel'] ?? json['logLevel']) as num?)?.toInt() ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'Network': network.toJson(),
        'Apps': apps.map((e) => e.toJson()).toList(),
        'LogLevel': logLevel,
      };

  ConfigRoot copyWith({
    NetworkConfig? network,
    List<AppTunnel>? apps,
    int? logLevel,
  }) {
    return ConfigRoot(
      network: network ?? this.network,
      apps: apps ?? this.apps,
      logLevel: logLevel ?? this.logLevel,
    );
  }
}

class NetworkConfig {
  NetworkConfig({
    required this.token,
    required this.node,
    required this.user,
    required this.shareBandwidth,
    required this.serverHost,
    required this.serverPort,
    required this.publicIPPort,
  });

  final BigInt token;
  final String node;
  final String user;
  final int shareBandwidth;
  final String serverHost;
  final int serverPort;
  final int publicIPPort;

  static const defaultServerPort = 27183;

  static NetworkConfig defaults() {
    return NetworkConfig(
      token: BigInt.parse('11602319472897248650'),
      node: '',
      user: 'gldoffice',
      shareBandwidth: 9999,
      serverHost: 'api.openp2p.cn',
      serverPort: defaultServerPort,
      publicIPPort: 0,
    );
  }

  factory NetworkConfig.fromJson(Map<String, dynamic> json) {
    final d = NetworkConfig.defaults();
    final tokenValue = json['Token'] ?? json['token'];
    BigInt tokenBigInt;
    if (tokenValue is int) {
      tokenBigInt = BigInt.from(tokenValue);
    } else if (tokenValue is num) {
      throw const FormatException('Token must be an unsigned 64-bit integer');
    } else if (tokenValue is String) {
      if (!RegExp(r'^\d+$').hasMatch(tokenValue)) {
        throw const FormatException('Token must contain decimal digits');
      }
      tokenBigInt = BigInt.parse(tokenValue);
    } else if (tokenValue != null) {
      throw const FormatException('Invalid token');
    } else {
      tokenBigInt = d.token;
    }
    if (tokenBigInt < BigInt.zero || tokenBigInt >= (BigInt.one << 64)) {
      throw const FormatException('Token is outside the unsigned 64-bit range');
    }

    return NetworkConfig(
      token: tokenBigInt,
      node: ((json['Node'] ?? json['node']) as String?) ?? d.node,
      user: ((json['User'] ?? json['user']) as String?) ?? d.user,
      shareBandwidth:
          ((json['ShareBandwidth'] ?? json['shareBandwidth']) as num?)
                  ?.toInt() ??
              d.shareBandwidth,
      serverHost: ((json['ServerHost'] ?? json['serverHost']) as String?) ??
          d.serverHost,
      serverPort:
          ((json['ServerPort'] ?? json['serverPort']) as num?)?.toInt() ??
              d.serverPort,
      publicIPPort:
          ((json['PublicIPPort'] ?? json['publicIPPort']) as num?)?.toInt() ??
              d.publicIPPort,
    );
  }

  Map<String, dynamic> toJson() {
    // Use custom JSON encoding to preserve large token value
    // Write token as raw number string that JSON encoder will handle
    return {
      'Token': token.toString(),
      'Node': node,
      'User': user,
      'ShareBandwidth': shareBandwidth,
      'ServerHost': serverHost,
      'ServerPort': serverPort,
      'PublicIPPort': publicIPPort,
    };
  }

  NetworkConfig copyWith({
    BigInt? token,
    String? node,
    String? user,
    int? shareBandwidth,
    String? serverHost,
    int? serverPort,
    int? publicIPPort,
  }) {
    return NetworkConfig(
      token: token ?? this.token,
      node: node ?? this.node,
      user: user ?? this.user,
      shareBandwidth: shareBandwidth ?? this.shareBandwidth,
      serverHost: serverHost ?? this.serverHost,
      serverPort: serverPort ?? this.serverPort,
      publicIPPort: publicIPPort ?? this.publicIPPort,
    );
  }
}

class AppTunnel {
  AppTunnel({
    required this.appName,
    required this.protocol,
    required this.underlayProtocol,
    required this.punchPriority,
    required this.whitelist,
    required this.srcPort,
    required this.peerNode,
    required this.dstPort,
    required this.dstHost,
    required this.peerUser,
    required this.relayNode,
    required this.forceRelay,
    required this.enabled,
  });

  final String appName;
  final String protocol;
  final String underlayProtocol;
  final int punchPriority;
  final String whitelist;
  final int srcPort;
  final String peerNode;
  final int dstPort;
  final String dstHost;
  final String peerUser;
  final String relayNode;
  final int forceRelay;
  final int enabled;

  factory AppTunnel.fromJson(Map<String, dynamic> json) {
    return AppTunnel(
      appName: ((json['AppName'] ?? json['appName']) as String?) ?? '',
      protocol: ((json['Protocol'] ?? json['protocol']) as String?) ?? 'tcp',
      underlayProtocol:
          ((json['UnderlayProtocol'] ?? json['underlayProtocol']) as String?) ??
              '',
      punchPriority:
          ((json['PunchPriority'] ?? json['punchPriority']) as num?)?.toInt() ??
              0,
      whitelist: ((json['Whitelist'] ?? json['whitelist']) as String?) ?? '',
      srcPort: ((json['SrcPort'] ?? json['srcPort']) as num?)?.toInt() ?? 0,
      peerNode: ((json['PeerNode'] ?? json['peerNode']) as String?) ?? '',
      dstPort: ((json['DstPort'] ?? json['dstPort']) as num?)?.toInt() ?? 0,
      dstHost: ((json['DstHost'] ?? json['dstHost']) as String?) ?? 'localhost',
      peerUser: ((json['PeerUser'] ?? json['peerUser']) as String?) ?? '',
      relayNode: ((json['RelayNode'] ?? json['relayNode']) as String?) ?? '',
      forceRelay:
          ((json['ForceRelay'] ?? json['forceRelay']) as num?)?.toInt() ?? 0,
      enabled: ((json['Enabled'] ?? json['enabled']) as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'AppName': appName,
        'Protocol': protocol,
        'UnderlayProtocol': underlayProtocol,
        'PunchPriority': punchPriority,
        'Whitelist': whitelist,
        'SrcPort': srcPort,
        'PeerNode': peerNode,
        'DstPort': dstPort,
        'DstHost': dstHost,
        'PeerUser': peerUser,
        'RelayNode': relayNode,
        'ForceRelay': forceRelay,
        'Enabled': enabled,
      };

  AppTunnel copyWith({
    String? appName,
    String? protocol,
    String? underlayProtocol,
    int? punchPriority,
    String? whitelist,
    int? srcPort,
    String? peerNode,
    int? dstPort,
    String? dstHost,
    String? peerUser,
    String? relayNode,
    int? forceRelay,
    int? enabled,
  }) {
    return AppTunnel(
      appName: appName ?? this.appName,
      protocol: protocol ?? this.protocol,
      underlayProtocol: underlayProtocol ?? this.underlayProtocol,
      punchPriority: punchPriority ?? this.punchPriority,
      whitelist: whitelist ?? this.whitelist,
      srcPort: srcPort ?? this.srcPort,
      peerNode: peerNode ?? this.peerNode,
      dstPort: dstPort ?? this.dstPort,
      dstHost: dstHost ?? this.dstHost,
      peerUser: peerUser ?? this.peerUser,
      relayNode: relayNode ?? this.relayNode,
      forceRelay: forceRelay ?? this.forceRelay,
      enabled: enabled ?? this.enabled,
    );
  }

  String get localLoopback => '127.0.0.1:$srcPort';
}
