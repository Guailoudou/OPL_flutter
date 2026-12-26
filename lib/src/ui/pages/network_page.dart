import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/easytier_service.dart';
import '../../core/node_catalog.dart';
import '../../core/remote_json.dart';
import '../../state/app_controller.dart';
import 'opl_shell.dart' show copyText, openLink;

class NetworkPage extends StatelessWidget {
  const NetworkPage({super.key});

  @override
  Widget build(BuildContext context) => const _NodePicker();
}

/// EasyTier 虚拟局域网页面（桌面端与 Android 通用）
class EasyTierPage extends StatelessWidget {
  const EasyTierPage({super.key});

  @override
  Widget build(BuildContext context) => const _DesktopNetworkPage();
}

class _NodePicker extends StatefulWidget {
  const _NodePicker();

  @override
  State<_NodePicker> createState() => _NodePickerState();
}

class _NodePickerState extends State<_NodePicker> {
  Future<List<OpenP2pNode>> _load() =>
      fetchOplFile('json/nodes-v1.json', OpenP2pNode.parseCatalog);

  late Future<List<OpenP2pNode>> _nodes = _load();
  bool _saving = false;

  Future<void> _select(OpenP2pNode node) async {
    final controller = context.read<AppController>();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('切换到${node.name}？'),
        content: Text('将使用 ${node.host} 并替换当前 Token。请和房主选择相同节点。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('切换')),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    setState(() => _saving = true);
    try {
      await controller.selectNode(node);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('节点已保存，下次启动核心时生效')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('节点保存失败，请确认核心已停止后重试')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final network = controller.config?.network;
    return Scaffold(
      appBar: AppBar(title: const Text('OpenP2P 节点')),
      body: SafeArea(
        child: FutureBuilder<List<OpenP2pNode>>(
          future: _nodes,
          builder: (context, snapshot) {
            final loading = snapshot.connectionState != ConnectionState.done;
            final nodes = snapshot.data ?? const <OpenP2pNode>[];
            return ListView(children: [
              ListTile(
                title: const Text('当前配置'),
                subtitle: Text(network == null
                    ? '未加载'
                    : '${network.serverHost}:${network.serverPort}'),
                trailing: IconButton(
                  tooltip: '刷新节点',
                  icon: const Icon(Icons.refresh),
                  onPressed: loading || _saving
                      ? null
                      : () => setState(() => _nodes = _load()),
                ),
              ),
              if (loading || _saving) const LinearProgressIndicator(),
              if (controller.coreRunning)
                const ListTile(title: Text('请先停止核心再切换节点')),
              if (!loading && nodes.isEmpty)
                ListTile(
                    title: Text(snapshot.hasError
                        ? '节点加载失败，请刷新重试'
                        : '暂无适用于 Android 的节点')),
              for (final node in nodes)
                if (network != null)
                  ListTile(
                    title:
                        Text(node.isDefault ? '${node.name}（默认）' : node.name),
                    subtitle: Text(node.host),
                    selected: node.matches(network),
                    trailing: node.matches(network)
                        ? const Icon(Icons.check, semanticLabel: '当前节点')
                        : null,
                    enabled: !loading && !_saving && !controller.coreRunning,
                    onTap: node.matches(network) ? null : () => _select(node),
                  ),
            ]);
          },
        ),
      ),
    );
  }
}

class _DesktopNetworkPage extends StatefulWidget {
  const _DesktopNetworkPage();

  @override
  State<_DesktopNetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<_DesktopNetworkPage> {
  late EasyTierService _easyTierService;
  final _peerController =
      TextEditingController(text: 'tcp://p.gldhn.top:11010');
  final _joinNetController = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final controller = context.read<AppController>();
    _easyTierService = controller.easyTierService;
  }

  @override
  void dispose() {
    _peerController.dispose();
    _joinNetController.dispose();
    super.dispose();
  }

  Future<void> _createNetwork(String uid) async {
    final peer = _peerController.text.trim();
    if (peer.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填写公共节点地址')));
      return;
    }
    setState(() => _busy = true);
    try {
      await _easyTierService.createNetwork(
        nodeServer: peer,
        networkName: uid,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('网络创建成功')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('创建失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinNetwork() async {
    final peer = _peerController.text.trim();
    final netName = _joinNetController.text.trim();
    if (peer.isEmpty || netName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写公共节点地址与房主网络 UID')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await _easyTierService.joinNetwork(
        nodeServer: peer,
        networkName: netName,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('成功加入网络')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('加入失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopNetwork() async {
    setState(() => _busy = true);
    try {
      await _easyTierService.stop();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已退出网络')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('退出失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final uid = controller.config?.network.node ?? '';
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final running = _easyTierService.isRunning;

    final devicesCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.computer_outlined,
                    size: 17, color: scheme.onSurface.withValues(alpha: 0.70)),
                const SizedBox(width: 8),
                const Text('网络设备',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const Spacer(),
                if (running && (_easyTierService.localIp?.isNotEmpty ?? false))
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => copyText(
                        context, _easyTierService.localIp!, '本机虚拟 IP'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '本机 ${_easyTierService.localIp}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<List<NetworkNode>>(
                stream: _easyTierService.nodesStream,
                initialData: _easyTierService.nodes,
                builder: (context, snapshot) {
                  final nodes = snapshot.data ?? const <NetworkNode>[];
                  if (nodes.isEmpty) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: dark
                                    ? Colors.white.withValues(alpha: 0.06)
                                    : Colors.black.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(Icons.public,
                                  size: 22,
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.45)),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '暂无在线设备',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface.withValues(alpha: 0.72),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '在右侧创建或加入网络后，约 5–8 秒内将显示已连接的局域网成员。',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: scheme.onSurface.withValues(alpha: 0.56),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    itemCount: nodes.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final node = nodes[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          node.isLocal
                              ? Icons.laptop_windows_outlined
                              : Icons.devices_outlined,
                          size: 18,
                          color: node.isLocal ? scheme.primary : null,
                        ),
                        title: Text(
                          node.hostname.isEmpty ? node.ip : node.hostname,
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          node.tunnelProto.isEmpty
                              ? node.ip
                              : '${node.ip} · ${node.tunnelProto}',
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 12),
                        ),
                        trailing: Text(
                          node.latency > 0 ? '${node.latency} ms' : '-',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: scheme.onSurface.withValues(alpha: 0.68),
                          ),
                        ),
                        onTap: () => copyText(context, node.ip, '设备 IP'),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

    final controlCard = Card(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.cable_outlined,
                    size: 17, color: scheme.onSurface.withValues(alpha: 0.70)),
                const SizedBox(width: 8),
                const Text('连接控制',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 14),
            Text('当前网络',
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: running && (_easyTierService.networkName?.isNotEmpty ?? false)
                  ? () => copyText(
                      context, _easyTierService.networkName!, '当前网络 UID')
                  : null,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: dark
                      ? Colors.black.withValues(alpha: 0.25)
                      : Colors.black.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.black.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        running
                            ? (_easyTierService.networkName ?? '已连接')
                            : '未连接',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 13),
                      ),
                    ),
                    if (running)
                      Icon(Icons.copy_outlined,
                          size: 14,
                          color: scheme.onSurface.withValues(alpha: 0.6)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text('公共节点地址',
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 6),
            TextField(
              controller: _peerController,
              enabled: !running && !_busy,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              decoration: const InputDecoration(
                hintText: 'tcp:// 或 udp:// 节点地址',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: running || _busy ? null : () => _createNetwork(uid),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('创建网络'),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1),
            ),
            Text('加入已有网络',
                style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.65))),
            const SizedBox(height: 6),
            TextField(
              controller: _joinNetController,
              enabled: !running && !_busy,
              decoration: const InputDecoration(hintText: '输入房主的网络 UID'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: running || _busy ? null : _joinNetwork,
                    child: const Text('加入网络'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: !running || _busy ? null : _stopNetwork,
                    child: const Text('退出网络'),
                  ),
                ),
              ],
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
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'EasyTier 组网',
                            style: TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '实验性',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '基于 EasyTier 的去中心化虚拟局域网，支持多节点直连与中继',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurface.withValues(alpha: 0.62),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => openLink(
                      context, 'https://blog.gldhn.top/2024/07/12/oplwin_help/'),
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: const Text('使用指南'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Expanded(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 3, child: devicesCard),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: controlCard),
                      ],
                    )
                  : ListView(
                      children: [
                        controlCard,
                        const SizedBox(height: 10),
                        SizedBox(height: 280, child: devicesCard),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
