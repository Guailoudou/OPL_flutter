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
    Widget panel(String name, List<Widget> children) => Card(
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(name, style: Theme.of(context).textTheme.titleMedium),
                  for (final item in children) ...[
                    const SizedBox(height: 12),
                    item
                  ]
                ])));
    return ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Text(error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          panel('组网状态', [
            if (id == null)
              Text(c.coreRunning ? '请先停止普通隧道服务' : '尚未分配 IP')
            else ...[
              TextButton.icon(
                  onPressed: () => copyText(context, '10.0.23.$id', 'IP'),
                  icon: const Icon(Icons.copy_outlined),
                  label: Text('10.0.23.$id  ·  复制 IP')),
              Text(stats != null && stats.length == 2
                  ? '接收 ${stats[0]} B   发送 ${stats[1]} B'
                  : '正在建立虚拟网卡…'),
              OutlinedButton(
                  onPressed: c.coreRunner.busy ? null : c.stopCore,
                  child: Text(id == 1 ? '关闭网络' : '断开连接')),
            ]
          ]),
          panel('作为房主创建网络', [
            const Text('本机 IP 为 10.0.23.1，开启后自动复制组网联机码。'),
            TextField(
                controller: hostPort,
                enabled: !locked,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '通讯端口')),
            FilledButton(
                onPressed: locked ? null : () => connect(true),
                child: const Text('创建/开启网络'))
          ]),
          panel('作为成员加入网络', [
            TextField(
                controller: member,
                enabled: !locked,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: '本机虚拟 IP（末位 2–20，不能重复）',
                    prefixText: '10.0.23.')),
            TextField(
                controller: code,
                enabled: !locked,
                decoration: const InputDecoration(labelText: '组网联机码')),
            FilledButton(
                onPressed: locked ? null : () => connect(false),
                child: const Text('连接网络'))
          ]),
        ]);
  }
}
