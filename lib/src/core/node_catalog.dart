import 'dart:convert';

import 'config_models.dart';
import 'fastp2p_support.dart';

class OpenP2pNode {
  const OpenP2pNode._(
    this.id,
    this.name,
    this.host,
    this.token,
    this.core,
    this.isDefault,
  );

  factory OpenP2pNode.custom({
    required String id,
    required String name,
    required String host,
    required BigInt token,
    required String core,
    bool isDefault = false,
  }) {
    return OpenP2pNode._(id, name, host, token, core, isDefault);
  }

  final String id;
  final String name;
  final String host;
  final BigInt token;
  final String core;
  final bool isDefault;

  bool get usesFastP2pCore => core == 'fastp2p';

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
      final core = (node['core'] ?? '').toString();
      if (core != 'current' && !(core == 'fastp2p' && FastP2pSupport.isSupportedPlatform)) {
        continue;
      }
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
      result.add(OpenP2pNode._(
        node['id'] as String,
        name.trim(),
        host,
        token,
        core,
        node['id'] == defaultId,
      ));
    }
    if (ids.isEmpty ? (defaultId ?? '') != '' : !ids.contains(defaultId)) {
      throw const FormatException('默认节点无效');
    }
    if (FastP2pSupport.isSupportedPlatform &&
        !result.any((n) => n.usesFastP2pCore)) {
      result.add(FastP2pSupport.createExperimentalNode());
    }
    return result;
  }
}
