import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/android_core_service.dart';
import '../../core/config_models.dart';
import '../../core/connection_code.dart';
import '../../core/remote_json.dart';
import '../../state/app_controller.dart';
import 'opl_shell.dart' show copyText;

// Only accept keys, never configuration directives, routes or DNS from the catalog.
String _wireguard(String body, int id, int port) {
  final keys = jsonDecode(body) as List;
  if (keys.length < 2 || id < 1 || id > 20 || id > keys.length) {
    throw const FormatException('虚拟地址不可用');
  }
  String key(int n, String field) {
    final row = keys[n - 1] as Map;
    final value = (row[field] ??
        row['${field[0].toLowerCase()}${field.substring(1)}']) as String;
    if (!RegExp(r'^[A-Za-z0-9+/]{43}=$').hasMatch(value) ||
        base64Decode(value).length != 32) {
      throw const FormatException('组网密钥格式错误');
    }
    return value;
  }

  final config = StringBuffer(
      '[Interface]\nPrivateKey = ${key(id, 'PrivateKey')}\nAddress = 10.0.23.$id/24\n');
  if (id == 1) {
    config.writeln('ListenPort = $port');
    for (var n = 2; n <= keys.length && n <= 20; n++) {
      config.writeln(
          '[Peer]\nPublicKey = ${key(n, 'PublicKey')}\nAllowedIPs = 10.0.23.$n/32');
    }
  } else {
    config.writeln(
        '[Peer]\nPublicKey = ${key(1, 'PublicKey')}\nAllowedIPs = 10.0.23.0/24\nEndpoint = 127.0.0.1:$port\nPersistentKeepalive = 25');
  }
  return config.toString();
}

class VirtualNetwork extends StatefulWidget {
  const VirtualNetwork({super.key});
  @override
  State<VirtualNetwork> createState() => _VirtualNetworkState();
}

class _VirtualNetworkState extends State<VirtualNetwork> {
  final hostPort = TextEditingController(text: '25674');
  final member = TextEditingController(text: '2');
  final code = TextEditingController();
  bool loading = false;
  String? error, traffic;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (context.read<AppController>().coreRunner.virtualId == null) return;
      final sample = await AndroidCoreService.traffic();
      if (mounted && sample != traffic) setState(() => traffic = sample);
    });
  }

  @override
  void dispose() {
    timer.cancel();
    hostPort.dispose();
    member.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> connect(bool host) async {
    final c = context.read<AppController>();
    final cfg = c.config!;
    final id = host ? 1 : (int.tryParse(member.text.trim()) ?? 0);
    final apps = <AppTunnel>[];
    var port = ConnectionCode.port(hostPort.text);
    if (!host) {
      if (id < 2 || id > 20) {
        setState(() => error = 'IP 末位应为 2–20');
        return;
      }
      final result =
          ConnectionCode.parse(code.text, current: cfg.copyWith(apps: []));
      if (!result.isSuccess ||
          result.tunnels.length != 1 ||
          result.tunnels.first.protocol != 'udp') {
        setState(() => error = result.error ?? '请输入房主的 UDP 组网联机码');
        return;
      }
      apps.add(result.tunnels.single);
      port = apps.single.srcPort;
    }
    if (port == null) {
      setState(() => error = '通讯端口应为 1–65535');
      return;
    }
    final listenPort = port;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('加入共享密钥网络？'),
                scrollable: true,
                content: const Text(
                    '为兼容 WPF，此模式使用公开的共享密钥。其他人可能冒充成员。仅与可信好友联机，不要传输敏感数据。仅路由 10.0.23.0/24，系统会切换当前 VPN。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('继续'))
                ]));
    if (!mounted || confirm != true) return;
    setState(() {
      loading = true;
      error = null;
      traffic = null;
    });
    try {
      final text = await fetchOplFile('json/wireguard_keys.json',
          (body) => _wireguard(body, id, listenPort));
      if (!mounted) return;
      if (c.coreRunning || c.coreRunner.busy || cfg != c.config) {
        throw StateError('服务状态或配置已变化');
      }
      await c.coreRunner
          .start(cfg.copyWith(apps: apps), wireguard: text, address: id);
      if (host && mounted && c.coreRunner.virtualId == 1) {
        await copyText(
            context, '2:${cfg.network.node}:$listenPort:$listenPort', '组网联机码');
      }
    } catch (_) {
      if (mounted) setState(() => error = '组网失败，请检查密钥源、VPN 授权及服务状态');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final id = c.coreRunner.virtualId;
    final locked = c.coreRunning || c.coreRunner.busy || loading;
    final stats = traffic?.split(' ');
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 720;

    Widget cardHeader(IconData icon, String title, String subtitle) => Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 18, color: scheme.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface.withValues(alpha: 0.60),
                      )),
                ],
              ),
            ),
          ],
        );

    final hostCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cardHeader(Icons.dns_outlined, '作为房主创建网络', '本机将自动分配虚拟 IP：10.0.23.1'),
            const SizedBox(height: 16),
            Text('通讯端口',
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 6),
            TextField(
              controller: hostPort,
              enabled: !locked,
              keyboardType: TextInputType.number,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(hintText: '默认 25674'),
            ),
            const SizedBox(height: 12),
            Text(
              '开启后将自动复制组网联机码，发送给其他成员即可在右侧加入同一虚拟局域网。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: scheme.onSurface.withValues(alpha: 0.60),
              ),
            ),
            if (wide) const Spacer() else const SizedBox(height: 16),
            FilledButton(
              onPressed: locked ? null : () => connect(true),
              child: const Text('创建/开启网络'),
            ),
          ],
        ),
      ),
    );

    final memberCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cardHeader(
                Icons.cable_outlined, '作为成员加入网络', '输入房主分享的联机码并分配独立 IP'),
            const SizedBox(height: 16),
            Text('本机虚拟 IP（末位 2–20，不可与其他成员重复）',
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 6),
            TextField(
              controller: member,
              enabled: !locked,
              keyboardType: TextInputType.number,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(prefixText: '10.0.23.'),
            ),
            const SizedBox(height: 12),
            Text('组网联机码',
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 6),
            TextField(
              controller: code,
              enabled: !locked,
              decoration: const InputDecoration(hintText: '粘贴房主发来的联机码'),
            ),
            if (wide) const Spacer() else const SizedBox(height: 16),
            OutlinedButton(
              onPressed: locked ? null : () => connect(false),
              child: const Text('连接网络'),
            ),
          ],
        ),
      ),
    );

    final statusText = id == null
        ? (c.coreRunning ? '请先停止普通隧道服务' : '流量信息')
        : (stats != null && stats.length == 3
            ? '接收 ${stats[1]} B   发送 ${stats[2]} B'
            : '正在建立虚拟网卡…');
    final assignedIp = id == null ? '' : '10.0.23.$id';

    final statusCard = Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.045),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: id != null ? Colors.green : Colors.grey,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  const Text('组网状态',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
                ],
              ),
            ),
            Text(
              statusText,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                color: scheme.onSurface.withValues(alpha: 0.68),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.black.withValues(alpha: 0.24)
                    : Colors.black.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08),
                ),
              ),
              child: Text(
                assignedIp.isEmpty ? '尚未分配 IP' : assignedIp,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  color: assignedIp.isEmpty
                      ? scheme.onSurface.withValues(alpha: 0.45)
                      : scheme.onSurface,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: assignedIp.isEmpty
                  ? null
                  : () => copyText(context, assignedIp, '虚拟 IP'),
              icon: const Icon(Icons.copy_outlined, size: 14),
              label: const Text('复制 IP'),
            ),
            if (id != null)
              OutlinedButton(
                onPressed: c.coreRunner.busy ? null : c.stopCore,
                child: Text(id == 1 ? '关闭网络' : '断开连接'),
              ),
          ],
        ),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: EdgeInsets.fromLTRB(
            wide ? 18 : 12, wide ? 6 : 12, wide ? 18 : 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('OpenP2P 虚拟组网',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(
              '通过 WireGuard 虚拟网卡组建局域网，适用于局域网直连游戏',
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurface.withValues(alpha: 0.62),
              ),
            ),
            if (loading) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (error != null) ...[
              const SizedBox(height: 6),
              Text(error!, style: TextStyle(color: scheme.error, fontSize: 12.5)),
            ],
            const SizedBox(height: 14),
            if (wide) ...[
              SizedBox(
                height: 290,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: hostCard),
                    const SizedBox(width: 12),
                    Expanded(child: memberCard),
                  ],
                ),
              ),
              const Spacer(),
              statusCard,
            ] else
              Expanded(
                child: ListView(
                  children: [
                    hostCard,
                    const SizedBox(height: 10),
                    memberCard,
                    const SizedBox(height: 10),
                    statusCard,
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
