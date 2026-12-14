import 'dart:convert';

import 'config_models.dart';

class OpenP2pNode {
  const OpenP2pNode._(this.name, this.host, this.token, this.isDefault);

  final String name;
  final String host;
  final BigInt token;
  final bool isDefault;

  bool matches(NetworkConfig config) =>
      config.serverHost.toLowerCase() == host.toLowerCase() &&
      config.serverPort == NetworkConfig.defaultServerPort &&
      config.token == token;

  NetworkConfig applyTo(NetworkConfig config) => config.copyWith(
        serverHost: host,
        serverPort: NetworkConfig.defaultServerPort,
        token: token,
      );

  static List<OpenP2pNode> parseCatalog(String raw) {
    // Older publishers also emitted unquoted uint64 tokens.
    final json = jsonDecode(raw.replaceAllMapped(
      RegExp(r'("token"\s*:\s*)(\d+)(?=\s*[,}])'),
      (m) => '${m[1]}"${m[2]}"',
    ));
    if (json is! Map || json['schemaVersion'] != 1 || json['nodes'] is! List) {
      throw const FormatException('节点列表格式错误');
    }
    final ids = <String>{};
    final result = <OpenP2pNode>[];
    final defaultId = json['defaultNodeId'];
    final label = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
    for (final node in json['nodes'] as List) {
      if (node is! Map ||
          node['id'] is! String ||
          !RegExp(r'^[a-z0-9][a-z0-9_.-]{0,252}$').hasMatch(node['id']) ||
          !ids.add(node['id'])) {
        throw const FormatException('节点 ID 无效');
      }
      // Android bundles only the current OpenP2P core.
      if (node['core'] != 'current') continue;
      final name = node['name'];
      final host = node['host'];
      final digits = node['token'];
      if (name is! String ||
          name.trim().isEmpty ||
          host is! String ||
          host.length > 253 ||
          !host.split('.').every(label.hasMatch) ||
          digits is! String ||
          !RegExp(r'^\d{1,20}$').hasMatch(digits)) {
        throw const FormatException('节点信息无效');
      }
      final token = BigInt.parse(digits);
      if (token <= BigInt.zero || token >= (BigInt.one << 64)) {
        throw const FormatException('节点 Token 无效');
      }
      result.add(
          OpenP2pNode._(name.trim(), host, token, node['id'] == defaultId));
    }
    if (ids.isEmpty ? (defaultId ?? '') != '' : !ids.contains(defaultId)) {
      throw const FormatException('默认节点无效');
    }
    return result;
  }
}
