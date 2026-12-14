import 'config_models.dart';
import 'uid.dart';

class ConnectionCodeResult {
  ConnectionCodeResult({required this.tunnels, this.error});
  final List<AppTunnel> tunnels;
  final String? error;
  bool get isSuccess => error == null;

  factory ConnectionCodeResult.fail(String error) =>
      ConnectionCodeResult(tunnels: [], error: error);
}

class ConnectionCode {
  ConnectionCode._();

  static int? port(String value) {
    final number = int.tryParse(value.trim(), radix: 10);
    return number != null && number > 0 && number <= 65535 ? number : null;
  }

  // Passing the current configuration enables WPF-style synchronization.
  static ConnectionCodeResult parse(String input, {ConfigRoot? current}) {
    final parts = input
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('：', ':')
        .replaceAll('；', ';')
        .split(';');
    final apps = [
      for (final app in current?.apps ?? const <AppTunnel>[])
        app.copyWith(enabled: 0)
    ];
    // Consume each saved mapping at most once, in its original order.
    final available = <(String, String), List<int>>{};
    for (var i = apps.length - 1; i >= 0; i--) {
      final key = (apps[i].peerNode, apps[i].protocol.toLowerCase());
      (available[key] ??= []).add(i);
    }
    final ports = <String>{};
    for (var i = 0; i < parts.length; i++) {
      final fields = parts[i].split(':');
      ConnectionCodeResult fail(String message) =>
          ConnectionCodeResult.fail('第 ${i + 1} 个连接：$message');
      if (fields.length == 2) fields.insert(0, '1');
      if (fields.length != 3 && fields.length != 4) return fail('格式错误');
      if (fields.first != '1' && fields.first != '2') {
        return fail('协议必须为 1 或 2');
      }
      final protocol = fields.first == '1' ? 'tcp' : 'udp';
      final peer = fields[1];
      final error = Uid.peerError(peer, current?.network.node ?? '');
      if (error != null) return fail(error);
      // Standalone validation retains the original strict UID contract.
      if (current == null && !Uid.isValid16Hex(peer)) {
        return fail('UID 必须为 16 位十六进制');
      }
      final dst = port(fields[2]);
      if (dst == null) return fail('远程端口应为 1–65535');
      final matches = available[(peer, protocol)];
      final index =
          matches == null || matches.isEmpty ? null : matches.removeLast();
      final original = index == null ? null : apps[index];
      final src =
          fields.length == 4 ? port(fields[3]) : original?.srcPort ?? dst;
      if (src == null || src < 1 || src > 65535) return fail('本地端口应为 1–65535');
      if (!ports.add('$protocol:$src')) return fail('本地端口 $protocol:$src 重复');
      final tunnel =
          (original ?? AppTunnel.fromJson({'AppName': '自定义'})).copyWith(
        protocol: protocol,
        peerNode: peer,
        srcPort: src,
        dstPort: dst,
        enabled: 1,
      );
      if (index == null) {
        apps.add(tunnel);
      } else {
        apps[index] = tunnel;
      }
    }
    return ConnectionCodeResult(tunnels: apps);
  }

  static List<AppTunnel> upsert(List<AppTunnel> current, AppTunnel tunnel,
      {int? index, required String localUid}) {
    final apps = [...current];
    if (tunnel.enabled == 1) {
      final error = Uid.peerError(tunnel.peerNode, localUid);
      if (error != null) throw FormatException(error);
      if (port('${tunnel.srcPort}') == null ||
          port('${tunnel.dstPort}') == null) {
        throw const FormatException('端口应为 1–65535');
      }
      for (var i = 0; i < apps.length; i++) {
        final app = apps[i];
        if (app.enabled == 1 &&
            app.srcPort == tunnel.srcPort &&
            app.protocol.toLowerCase() == tunnel.protocol.toLowerCase()) {
          apps[i] = app.copyWith(enabled: 0);
        }
      }
    }
    if (index == null) {
      apps.add(tunnel);
    } else {
      apps[index] = tunnel;
    }
    return apps;
  }

  static String generate(AppTunnel tunnel) {
    final protocolNum = tunnel.protocol.toLowerCase() == 'udp' ? '2' : '1';
    return '$protocolNum:${tunnel.peerNode}:${tunnel.dstPort}:${tunnel.srcPort}';
  }

  static String generateMulti(List<AppTunnel> tunnels) =>
      tunnels.map(generate).join(';');
}
