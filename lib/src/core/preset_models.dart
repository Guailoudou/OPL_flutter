import 'dart:convert';

import 'config_models.dart';
import 'connection_code.dart';

class TunnelConfig {
  const TunnelConfig._(this.sport, this.cport, this.type);

  final int sport;
  final int cport;
  final String type;

  factory TunnelConfig.fromJson(Map<String, dynamic> json) {
    final remote = json['sPort'];
    final local = json['cPort'] ?? 0;
    final protocol = (json['type'] as String).toLowerCase();
    if (remote is! int ||
        remote < 1 ||
        remote > 65535 ||
        local is! int ||
        local < 0 ||
        local > 65535 ||
        (protocol != 'tcp' && protocol != 'udp')) {
      throw const FormatException('预设端口或协议无效');
    }
    return TunnelConfig._(remote, local == 0 ? remote : local, protocol);
  }
}

class PresetTunnel {
  const PresetTunnel._(this.name, this.note, this.tunnel);

  final String name;
  final String note;
  final List<TunnelConfig> tunnel;

  factory PresetTunnel.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String).trim();
    final tunnels = [
      for (final item in json['tunnel'] as List) TunnelConfig.fromJson(item)
    ];
    final ports = {for (final t in tunnels) (t.type, t.cport)};
    if (name.isEmpty || tunnels.isEmpty || ports.length != tunnels.length) {
      throw const FormatException('预设为空或本地端口冲突');
    }
    return PresetTunnel._(name, json['note'] as String? ?? '', tunnels);
  }

  bool conflictsWith(AppTunnel app) =>
      app.enabled == 1 &&
      tunnel.any((t) =>
          t.cport == app.srcPort && t.type == app.protocol.toLowerCase());

  ConfigRoot applyTo(ConfigRoot config, String uid) {
    var apps = config.apps;
    for (final t in tunnel) {
      apps = ConnectionCode.upsert(
        apps,
        AppTunnel(
          appName: name,
          protocol: t.type,
          underlayProtocol: '',
          punchPriority: 0,
          whitelist: '',
          srcPort: t.cport,
          peerNode: uid,
          dstPort: t.sport,
          dstHost: 'localhost',
          peerUser: '',
          relayNode: '',
          forceRelay: 0,
          enabled: 1,
        ),
        localUid: config.network.node,
      );
    }
    return config.copyWith(apps: apps);
  }
}

class PresetResponse {
  const PresetResponse._(this.presets);

  final List<PresetTunnel> presets;

  static PresetResponse parse(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map ||
        json['schemaVersion'] != 1 ||
        json['presets'] is! List) {
      throw const FormatException('预设列表格式错误');
    }
    final presets = [
      for (final item in json['presets'] as List) PresetTunnel.fromJson(item)
    ];
    if (presets.map((p) => p.name).toSet().length != presets.length) {
      throw const FormatException('预设名称重复');
    }
    return PresetResponse._(presets);
  }
}
