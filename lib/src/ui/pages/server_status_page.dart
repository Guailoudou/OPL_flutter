import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/mc_slp_service.dart';

class ServerStatusPage extends StatefulWidget {
  const ServerStatusPage({super.key});

  @override
  State<ServerStatusPage> createState() => _ServerStatusPageState();
}

class _ServerStatusPageState extends State<ServerStatusPage> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController(text: '25565');
  bool _querying = false;
  McServerStatusResult? _result;
  Uint8List? _faviconBytes;

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _query() async {
    if (_querying) return;
    var rawHost = _hostController.text.trim();
    var rawPort = _portController.text.trim();

    if (rawHost.isEmpty) {
      setState(() {
        _result = const McServerStatusResult(
          host: '',
          port: 0,
          errorMessage: '请输入服务器 IP 或域名。',
        );
        _faviconBytes = null;
      });
      return;
    }

    // 支持直接粘贴 host:port 自动拆分
    if (':'.allMatches(rawHost).length == 1) {
      final idx = rawHost.indexOf(':');
      final h = rawHost.substring(0, idx).trim();
      final pStr = rawHost.substring(idx + 1).trim();
      final parsed = int.tryParse(pStr);
      if (h.isNotEmpty && parsed != null && parsed >= 1 && parsed <= 65535) {
        rawHost = h;
        rawPort = pStr;
        _hostController.text = h;
        _portController.text = pStr;
      }
    }

    if (rawPort.isEmpty) {
      rawPort = '25565';
      _portController.text = rawPort;
    }
    final port = int.tryParse(rawPort);
    if (port == null || port < 1 || port > 65535) {
      setState(() {
        _result = McServerStatusResult(
          host: rawHost,
          port: 0,
          errorMessage: '端口号必须是 1 ~ 65535 之间的整数。',
        );
        _faviconBytes = null;
      });
      return;
    }

    setState(() {
      _querying = true;
      _faviconBytes = null;
    });

    final res = await McSlpService.probeServerStatus(
      rawHost,
      port,
      timeout: const Duration(seconds: 5),
    );
    Uint8List? icon;
    if (res.faviconBase64.isNotEmpty) {
      try {
        icon = base64Decode(res.faviconBase64);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _querying = false;
      _result = res;
      _faviconBytes = icon;
    });
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('工具箱 · 服务器状态查询')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '服务器状态查询',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '输入服务器 IP/域名与端口，测试 TCP 连通性，并自动识别 Minecraft Java 服务端版本、真实 Ping 延迟、在线人数与简介（支持直接粘贴 地址:端口）。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _hostController,
                          decoration: const InputDecoration(
                            labelText: '服务器地址',
                            hintText: '如 127.0.0.1 或 mc.hypixel.net',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onSubmitted: (_) => _query(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 92,
                        child: TextField(
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '端口',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onSubmitted: (_) => _query(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _querying ? null : _query,
                    icon: _querying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search),
                    label: Text(_querying ? '正在探测…' : '查询状态'),
                  ),
                ],
              ),
            ),
          ),
          if (res != null) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_faviconBytes != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          _faviconBytes!,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.none,
                        ),
                      ),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _StatusChip(
                                label: !res.tcpReachable
                                    ? '无法连接'
                                    : res.isMinecraft
                                        ? 'MC 在线'
                                        : '端口开放',
                                color: !res.tcpReachable
                                    ? Colors.red
                                    : Colors.green,
                              ),
                              Text(
                                '${res.host}:${res.port}',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontFamily: 'monospace'),
                              ),
                              if (res.tcpReachable)
                                Text(
                                  '延迟 ${res.latencyMs} ms',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(fontFamily: 'monospace'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (!res.tcpReachable)
                            Text(res.errorMessage)
                          else if (res.isMinecraft) ...[
                            Wrap(
                              spacing: 14,
                              runSpacing: 4,
                              children: [
                                if (res.versionName.isNotEmpty)
                                  Text(
                                    res.protocolVersion != null
                                        ? '版本：${res.versionName}（协议 ${res.protocolVersion}）'
                                        : '版本：${res.versionName}',
                                  ),
                                if (res.playersBadge != null)
                                  Text('在线人数：${res.playersBadge}'),
                              ],
                            ),
                            if (res.motdText.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  res.motdText,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                            if (res.samplePlayers.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                '在线玩家样本：${res.samplePlayers.join('、')}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ] else
                            const Text(
                              'TCP 端口连通正常，但未返回 Minecraft Java SLP 信息（可能是其他游戏或普通 TCP 服务）。',
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
