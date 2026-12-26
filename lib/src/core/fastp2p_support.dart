import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'config_models.dart';
import 'node_catalog.dart';
import 'platform_paths.dart';
import 'platform_support.dart';

class FastP2pLogEvent {
  const FastP2pLogEvent({
    this.onlineChanged,
    this.tunnelConnectedKey,
    this.tunnelDisconnectedKey,
    this.connectMode,
    this.peerOffline,
    this.error,
  });

  final bool? onlineChanged;
  final String? tunnelConnectedKey;
  final String? tunnelDisconnectedKey;
  final String? connectMode; // 'direct' or 'relay'
  final String? peerOffline;
  final String? error;
}

class FastP2pSupport {
  static const String nodeId = 'fastp2p';
  static const String nodeName = 'FastP2P 实验节点 (测试)';
  static const String serverHost = 'fastp2p.top';
  static const int serverPort = 27183;
  static final BigInt defaultToken = BigInt.parse('2115392132806551');

  /// 桌面端（可执行文件）与 Android 端（内置 arm64-v8a libfastp2p_jni.so）均已支持。
  static bool get isSupportedPlatform =>
      PlatformPaths.isDesktop || PlatformSupport.isAndroid;

  static String get executableName =>
      PlatformSupport.isWindows ? 'fastp2p.exe' : 'fastp2p';

  static Future<File> executableFile() async {
    final dir = await PlatformPaths.configDir();
    return File(p.join(dir.path, executableName));
  }

  static Future<String> configPath() async {
    final dir = await PlatformPaths.configDir();
    return p.join(dir.path, 'fastp2p.config.json');
  }

  static Future<String> hostCompanionConfigPath() async {
    final dir = await PlatformPaths.configDir();
    return p.join(dir.path, 'fastp2p.host-companion.config.json');
  }

  static OpenP2pNode createExperimentalNode() {
    return OpenP2pNode.custom(
      id: nodeId,
      name: nodeName,
      host: serverHost,
      token: defaultToken,
      core: 'fastp2p',
      isDefault: false,
    );
  }

  static List<String> buildRunArguments(String cfgPath) =>
      <String>['--config', cfgPath, '--json-log'];

  /// 将 OPL 配置自动转化为 FastP2P JSON 配置（无 BOM UTF-8）。
  static Future<String> convertAndWriteConfig(
    ConfigRoot config, {
    bool hostOnly = false,
  }) async {
    final nodeUid = config.network.node.trim();
    if (nodeUid.length < 8) {
      throw StateError('本机 UID 长度不足 8 位，无法启动 FastP2P。');
    }

    final apps = <Map<String, dynamic>>[];
    if (!hostOnly) {
      for (final app in config.apps) {
        if (app.enabled != 1) continue;
        final peer = app.peerNode.trim();
        if (peer.isEmpty || app.srcPort < 1 || app.srcPort > 65535) continue;
        final proto = app.protocol.toLowerCase() == 'udp' ? 'udp' : 'tcp';
        final dstHost = app.dstHost.trim().isEmpty ? 'localhost' : app.dstHost.trim();
        final dstPort = app.dstPort > 0 ? app.dstPort : app.srcPort;
        final underlay = _normalizeUnderlay(app.underlayProtocol);
        final item = <String, dynamic>{
          'AppName': app.appName.trim().isEmpty ? '$proto-$dstPort' : app.appName.trim(),
          'Protocol': proto,
          'BindIP': '127.0.0.1',
          'SrcPort': app.srcPort,
          'PeerNode': peer,
          'DstHost': dstHost,
          'DstPort': dstPort,
          'UnderlayProtocol': underlay,
          'Enabled': 1,
        };
        if (app.relayNode.trim().isNotEmpty) {
          item['RelayNode'] = app.relayNode.trim();
        }
        apps.add(item);
      }
    }

    final network = <String, dynamic>{
      'Node': nodeUid,
      'AutoNode': false,
      'Token': '__FASTP2P_TOKEN__',
      'ServerHost': serverHost,
      'ServerPort': serverPort,
      'AutoPortMapping': true,
    };
    if (!hostOnly && config.network.publicIPPort > 0 && config.network.publicIPPort <= 65535) {
      network['PublicIPPort'] = config.network.publicIPPort;
    }

    final rawJson = const JsonEncoder.withIndent('  ').convert({
      'network': network,
      'apps': apps,
    });
    // 用无引号 uint64 替换 Token 占位符，兼容 json-c 严格解析
    final finalJson = rawJson.replaceFirst('"__FASTP2P_TOKEN__"', defaultToken.toString());

    final outPath = hostOnly ? await hostCompanionConfigPath() : await configPath();
    final file = File(outPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(utf8.encode(finalJson), flush: true);
    return outPath;
  }

  static String _normalizeUnderlay(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'tcp':
      case 'tcp-v4':
      case 'tcp-v6':
      case 'quic':
      case 'quic-v4':
      case 'quic-v6':
        return raw.trim().toLowerCase();
      default:
        return 'quic';
    }
  }

  /// 解析 FastP2P `--json-log` 输出行，提取登录在线、直连/中继、隧道连接状态与离线提示。
  static FastP2pLogEvent? parseJsonLogLine(String line, List<AppTunnel> activeApps) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('{') || !trimmed.endsWith('}')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) return null;
      final event = (decoded['event'] ?? '').toString().toLowerCase();
      final state = (decoded['state'] as num?)?.toInt() ?? -1;
      final msg = (decoded['message'] ?? '').toString();
      final lower = msg.toLowerCase();

      if (event == 'state') {
        if (state == 2 || lower.contains('gateway authenticated')) {
          return const FastP2pLogEvent(onlineChanged: true);
        }
        if (state == 0 && (lower.contains('disconnected') || lower.contains('closed'))) {
          return const FastP2pLogEvent(onlineChanged: false, error: '与 FastP2P 网关的连接已中断');
        }
      }

      if (lower.contains('peer') && lower.contains('offline')) {
        return const FastP2pLogEvent(peerOffline: 'peer');
      }

      // 识别直连或中继模式
      String? mode;
      if (lower.contains('relay') &&
          (lower.contains('established') || lower.contains('connected') || lower.contains('fallback') || lower.contains('via relay'))) {
        mode = 'relay';
      } else if ((lower.contains('direct') || lower.contains('p2p')) &&
          (lower.contains('established') || lower.contains('connected') || lower.contains('punch ok') || lower.contains('succeeded'))) {
        mode = 'direct';
      }

      // 识别本地监听端口或隧道就绪
      final portMatch = RegExp(r'(?:tcp|udp):(\d+)').firstMatch(lower) ??
          RegExp(r'listen(?:ing)?\s+(?:on\s+)?(?:127\.0\.0\.1:)?(\d+)').firstMatch(lower);
      if (portMatch != null && (lower.contains('listen') || lower.contains('ready') || lower.contains('established') || lower.contains('connected'))) {
        final port = int.tryParse(portMatch.group(1)!);
        if (port != null) {
          final matched = activeApps.where((a) => a.enabled == 1 && a.srcPort == port).toList();
          if (matched.isNotEmpty) {
            final app = matched.first;
            return FastP2pLogEvent(
              tunnelConnectedKey: '${app.protocol.toLowerCase()}:${app.srcPort}',
              connectMode: mode ?? 'direct',
            );
          }
        }
      }

      if (mode != null && activeApps.isNotEmpty) {
        final enabled = activeApps.where((a) => a.enabled == 1).toList();
        if (enabled.length == 1) {
          return FastP2pLogEvent(
            tunnelConnectedKey: '${enabled.first.protocol.toLowerCase()}:${enabled.first.srcPort}',
            connectMode: mode,
          );
        }
        return FastP2pLogEvent(connectMode: mode);
      }

      return null;
    } catch (_) {
      return null;
    }
  }
}
