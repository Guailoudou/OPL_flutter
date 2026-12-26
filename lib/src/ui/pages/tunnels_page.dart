import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config_models.dart';
import '../../core/connection_code.dart';
import '../../core/fastp2p_support.dart';
import '../../core/platform_support.dart';
import '../../services/mc_slp_service.dart';
import '../../state/app_controller.dart';
import '../../core/uid.dart';
import '../widgets/status_dot.dart';
import 'diagnostic_page.dart';
import 'opl_shell.dart' show copyText;
import 'preset_page.dart';

class TunnelsPage extends StatelessWidget {
  const TunnelsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cfg = controller.config;
    final runtime = controller.coreRunner.status;

    if (cfg == null) {
      return const Center(child: CircularProgressIndicator());
    }
    Future<void> run(Future<void> Function() operation) async {
      if (!context.mounted) return;
      try {
        if (controller.coreRunning || controller.config != cfg) {
          throw StateError('运行状态或配置已变化，请重试');
        }
        await operation();
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('操作失败：$error')));
        }
      }
    }

    Future<void> add() async {
      if (controller.coreRunning) {
        await _showConfigLockedDialog(context);
        return;
      }
      final created = await showDialog<AppTunnel>(
        context: context,
        builder: (_) => TunnelEditorDialog(localUid: cfg.network.node),
      );
      if (created != null) {
        await run(() => controller.upsertTunnel(created));
      }
    }

    Widget tile(BuildContext context, int i) {
      final tunnel = cfg.apps[i];
      final active = controller.coreRunning &&
          controller.coreRunner.virtualId == null &&
          tunnel.enabled == 1;
      final status = !active
          ? _TunnelStatus.disabled
          : runtime.connected(tunnel)
              ? _TunnelStatus.connected
              : _TunnelStatus.starting;
      return _TunnelTile(
        index: i,
        tunnel: tunnel,
        status: status,
        problem: active ? runtime.problem(tunnel) : null,
        connectMode: active ? runtime.connectMode(tunnel) : null,
        mcStatus: active ? controller.coreRunner.mcStatusFor(tunnel) : null,
        canMoveUp: i > 0,
        canMoveDown: i + 1 < cfg.apps.length,
        onToggle: (v) async {
          if (controller.coreRunning) {
            await _showConfigLockedDialog(context);
            return;
          }
          await run(() => controller.toggleTunnelEnabled(i, v));
        },
        onAction: (action, tapPosition) async {
          switch (action) {
            case _TunnelAction.edit:
              if (controller.coreRunning) {
                await _showConfigLockedDialog(context);
                return;
              }
              final updated = await showDialog<AppTunnel>(
                context: context,
                builder: (_) => TunnelEditorDialog(
                    initial: tunnel, localUid: cfg.network.node),
              );
              if (updated != null) {
                await run(() => controller.upsertTunnel(updated, index: i));
              }
              return;
            case _TunnelAction.copyIp:
              await Clipboard.setData(
                ClipboardData(text: tunnel.localLoopback),
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已复制：${tunnel.localLoopback}')),
                );
              }
              return;
            case _TunnelAction.exportCode:
              final code = ConnectionCode.generate(tunnel);
              await Clipboard.setData(ClipboardData(text: code));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已复制连接码：$code')),
                );
              }
              return;
            case _TunnelAction.up:
            case _TunnelAction.down:
              await run(() async {
                final apps = [...cfg.apps]..removeAt(i);
                apps.insert(action == _TunnelAction.up ? i - 1 : i + 1, tunnel);
                await controller.saveConfig(cfg.copyWith(apps: apps));
              });
              return;
            case _TunnelAction.delete:
              if (controller.coreRunning) {
                await _showConfigLockedDialog(context);
                return;
              }
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('删除隧道'),
                  content: Text('确认删除「${tunnel.appName}」？'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('删除'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await run(() => controller.deleteTunnel(i));
              }
              return;
          }
        },
      );
    }

    final uid = runtime.node ?? cfg.network.node;
    final locked = controller.coreRunning || controller.coreRunner.busy;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 680;

    Future<void> editShareBandwidth() async {
      final form = GlobalKey<FormState>();
      var value = cfg.network.shareBandwidth;
      final changed = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('共享带宽'),
          content: Form(
            key: form,
            child: TextFormField(
              initialValue: '$value',
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(suffixText: 'Mbps'),
              validator: (text) {
                value = int.tryParse(text?.trim() ?? '') ?? -1;
                return value < 0 || value > 2147483647
                    ? '请输入有效的非负整数'
                    : null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(ctx, value);
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (changed != null) {
        await run(() => controller.updateShareBandwidth(changed));
      }
    }

    final headerActions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (!PlatformSupport.isWeb)
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DiagnosticPage()),
            ),
            icon: const Icon(Icons.network_check_outlined, size: 16),
            label: const Text('网络诊断'),
          ),
        OutlinedButton.icon(
          onPressed: locked
              ? null
              : () => run(() => _showQuickAddDialog(context, controller)),
          icon: const Icon(Icons.bolt_outlined, size: 17),
          label: const Text('快速添加'),
        ),
        FilledButton.icon(
          onPressed: locked ? null : add,
          icon: const Icon(Icons.add, size: 17),
          label: const Text('新建连接'),
        ),
      ],
    );

    final pillBg = dark
        ? Colors.black.withValues(alpha: 0.28)
        : Colors.black.withValues(alpha: 0.045);
    final pillBorder = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);

    final uidStrip = Card(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: wide ? 16 : 12,
          vertical: wide ? 10 : 10,
        ),
        child: wide
            ? Row(
                children: [
                  Icon(Icons.key_outlined,
                      size: 16,
                      color: scheme.onSurface.withValues(alpha: 0.72)),
                  const SizedBox(width: 8),
                  const Text('本机 UID',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 3,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 240),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: pillBorder),
                      ),
                      child: SelectableText(
                        uid.isEmpty ? '未获取' : uid,
                        maxLines: 1,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: uid.isEmpty
                        ? null
                        : () => copyText(context, uid, '本机 UID'),
                    icon: const Icon(Icons.copy_outlined, size: 14),
                    label: const Text('复制'),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    width: 1,
                    height: 22,
                    color: pillBorder,
                  ),
                  const SizedBox(width: 14),
                  Icon(Icons.ios_share_outlined,
                      size: 16,
                      color: scheme.onSurface.withValues(alpha: 0.72)),
                  const SizedBox(width: 6),
                  const Text('共享带宽',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: locked ? null : editShareBandwidth,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: pillBorder),
                      ),
                      child: Text(
                        '${cfg.network.shareBandwidth}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Mbps',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                  if (FastP2pSupport.isSupportedPlatform) ...[
                    const SizedBox(width: 14),
                    Container(width: 1, height: 22, color: pillBorder),
                    const SizedBox(width: 14),
                    Tooltip(
                      message: '0 条启用隧道时同时运行 OpenP2P 与 FastP2P 作为房主',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('双核兼容',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w500)),
                          const SizedBox(width: 4),
                          Switch(
                            value: controller.settings.dualCoreHostCompat,
                            onChanged: locked
                                ? null
                                : (v) => controller.updateSettings(
                                      controller.settings
                                          .copyWith(dualCoreHostCompat: v),
                                    ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.key_outlined,
                          size: 16,
                          color: scheme.onSurface.withValues(alpha: 0.72)),
                      const SizedBox(width: 6),
                      const Text('本机 UID',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w500)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: pillBg,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: pillBorder),
                          ),
                          child: SelectableText(
                            uid.isEmpty ? '未获取' : uid,
                            maxLines: 1,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '复制本机 UID',
                        visualDensity: VisualDensity.compact,
                        onPressed: uid.isEmpty
                            ? null
                            : () => copyText(context, uid, '本机 UID'),
                        icon: const Icon(Icons.copy_outlined, size: 17),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.ios_share_outlined,
                              size: 15,
                              color: scheme.onSurface.withValues(alpha: 0.72)),
                          const SizedBox(width: 6),
                          const Text('共享带宽', style: TextStyle(fontSize: 12.5)),
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: locked ? null : editShareBandwidth,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: pillBg,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: pillBorder),
                              ),
                              child: Text(
                                '${cfg.network.shareBandwidth} Mbps',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (FastP2pSupport.isSupportedPlatform)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('双核兼容',
                                style: TextStyle(fontSize: 12.5)),
                            const SizedBox(width: 4),
                            Switch(
                              value: controller.settings.dualCoreHostCompat,
                              onChanged: locked
                                  ? null
                                  : (v) => controller.updateSettings(
                                        controller.settings
                                            .copyWith(dualCoreHostCompat: v),
                                      ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ReorderableListView.builder(
        padding: EdgeInsets.fromLTRB(
            wide ? 18 : 12, wide ? 6 : 12, wide ? 18 : 12, 12),
        buildDefaultDragHandles: false,
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '隧道管理',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '管理点对点端口转发隧道，拖动左侧把手可调整排序',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  headerActions,
                ],
              )
            else ...[
              const Text(
                '隧道管理',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                '管理点对点端口转发隧道，拖动左侧把手可调整排序',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 10),
              headerActions,
            ],
            const SizedBox(height: 12),
            uidStrip,
            const SizedBox(height: 10),
            if (cfg.apps.isEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 42, horizontal: 18),
                child: Center(
                  child: Column(
                    children: [
                      Icon(Icons.link_outlined,
                          size: 40,
                          color: scheme.onSurface.withValues(alpha: 0.40)),
                      const SizedBox(height: 12),
                      const Text(
                        '还没有任何隧道',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '点击「新建连接」手动配置，或复制好友联机码后点击「快速添加」。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        itemCount: cfg.apps.length,
        itemBuilder: (ctx, i) => Padding(
          key: ObjectKey(cfg.apps[i]),
          padding: const EdgeInsets.only(bottom: 8),
          child: tile(ctx, i),
        ),
        onReorder: (from, to) {
          if (locked) return;
          if (to > from) to--;
          if (to == from) return;
          final apps = [...cfg.apps];
          final moved = apps.removeAt(from);
          apps.insert(to, moved);
          run(() => controller.saveConfig(cfg.copyWith(apps: apps)));
        },
      ),
    );
  }
}

Future<void> _showConfigLockedDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('不可编辑'),
      content: const Text('核心运行期间禁止修改 config.json，请先停止核心。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

enum _TunnelStatus { disabled, starting, connected }

Color _statusColor(BuildContext context, _TunnelStatus s) {
  switch (s) {
    case _TunnelStatus.disabled:
      return Colors.grey;
    case _TunnelStatus.starting:
      return Colors.orange;
    case _TunnelStatus.connected:
      return Colors.green;
  }
}

enum _TunnelAction { edit, copyIp, exportCode, delete, up, down }

class _TunnelTile extends StatelessWidget {
  const _TunnelTile({
    required this.index,
    required this.tunnel,
    required this.status,
    required this.problem,
    this.connectMode,
    this.mcStatus,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggle,
    required this.onAction,
  });

  final int index;
  final String? problem;
  final String? connectMode;
  final McServerStatusResult? mcStatus;
  final bool canMoveUp, canMoveDown;
  final AppTunnel tunnel;
  final _TunnelStatus status;
  final ValueChanged<bool> onToggle;
  final Future<void> Function(_TunnelAction action, Offset tapPosition)
      onAction;

  @override
  Widget build(BuildContext context) {
    final running = context.watch<AppController>().coreRunning;
    Offset lastTapPos = Offset.zero;

    Future<void> showActions(Offset globalPos) async {
      final overlay =
          Overlay.of(context).context.findRenderObject() as RenderBox?;
      final position = RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
        Offset.zero & (overlay?.size ?? const Size(1, 1)),
      );
      final selected = await showMenu<_TunnelAction>(
        context: context,
        position: position,
        items: [
          PopupMenuItem(
              enabled: !running,
              value: _TunnelAction.edit,
              child: const Text('编辑')),
          const PopupMenuItem(
              value: _TunnelAction.copyIp, child: Text('复制 IP')),
          const PopupMenuItem(
              value: _TunnelAction.exportCode, child: Text('导出连接码')),
          PopupMenuItem(
              enabled: !running && canMoveUp,
              value: _TunnelAction.up,
              child: const Text('上移')),
          PopupMenuItem(
              enabled: !running && canMoveDown,
              value: _TunnelAction.down,
              child: const Text('下移')),
          PopupMenuItem(
              enabled: !running,
              value: _TunnelAction.delete,
              child: const Text('删除')),
        ],
      );
      if (selected != null) {
        await onAction(selected, globalPos);
      }
    }

    void act(_TunnelAction action) => onAction(action, Offset.zero);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final error = scheme.error;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final statusText = problem != null
        ? problem!
        : status == _TunnelStatus.connected
            ? '已连接'
            : status == _TunnelStatus.starting
                ? '连接中'
                : tunnel.enabled == 1
                    ? '未启动'
                    : '未启用';
    final dotColor = problem == null ? _statusColor(context, status) : error;

    final protoColor = tunnel.protocol.toLowerCase() == 'udp'
        ? const Color(0xFF9C6ADE)
        : const Color(0xFF4BA3FF);

    final protocolPill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: protoColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        tunnel.protocol.toUpperCase(),
        style: TextStyle(
          color: protoColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );

    final mcPill = mcStatus?.playersBadge == null
        ? null
        : Tooltip(
            message:
                'Minecraft ${mcStatus!.versionName} · 在线 ${mcStatus!.playersBadge} · 延迟 ${mcStatus!.latencyMs} ms',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                mcStatus!.playersBadge!,
                style: const TextStyle(
                  color: Colors.green,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );

    final modePill = (connectMode == 'direct' || connectMode == 'relay')
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: (connectMode == 'direct' ? Colors.green : Colors.orange)
                  .withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              connectMode == 'direct' ? '直连' : '中继',
              style: TextStyle(
                color: connectMode == 'direct' ? Colors.green : Colors.orange,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        : null;

    final loopbackPill = InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => act(_TunnelAction.copyIp),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: dark
              ? Colors.black.withValues(alpha: 0.28)
              : Colors.black.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.black.withValues(alpha: 0.09),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tunnel.localLoopback,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.copy_outlined,
              size: 14,
              color: scheme.onSurface.withValues(alpha: 0.60),
            ),
          ],
        ),
      ),
    );

    if (wide) {
      return GestureDetector(
        onTapDown: (d) => lastTapPos = d.globalPosition,
        onSecondaryTapDown: (d) => showActions(d.globalPosition),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  enabled: !running,
                  child: SizedBox(
                    width: 28,
                    height: 36,
                    child: Icon(
                      Icons.drag_indicator,
                      size: 18,
                      color: scheme.onSurface.withValues(alpha: 0.42),
                      semanticLabel: '拖动排序',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Name + Peer UID
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tunnel.appName.isEmpty ? '自定义 隧道' : tunnel.appName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'UID · ${tunnel.peerNode}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: scheme.onSurface.withValues(alpha: 0.56),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Protocol + MC players + Port mapping
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          protocolPill,
                          if (mcPill != null) mcPill,
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${tunnel.dstPort} → ${tunnel.srcPort}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Local Connect Address
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '本地连接地址',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurface.withValues(alpha: 0.54),
                        ),
                      ),
                      const SizedBox(height: 4),
                      loopbackPill,
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Status Pill + Direct/Relay (matching WPF StatusBadge)
                SizedBox(
                  width: 108,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.045),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusDot(color: dotColor),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: problem != null
                                      ? error
                                      : scheme.onSurface
                                          .withValues(alpha: 0.85),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (modePill != null) ...[
                        const SizedBox(height: 4),
                        modePill,
                      ],
                    ],
                  ),
                ),
                // Switch + Edit + Delete
                Switch(
                  value: tunnel.enabled == 1,
                  onChanged: running ? null : onToggle,
                ),
                IconButton(
                  tooltip: '编辑隧道',
                  visualDensity: VisualDensity.compact,
                  onPressed: running ? null : () => act(_TunnelAction.edit),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  tooltip: '删除隧道',
                  visualDensity: VisualDensity.compact,
                  onPressed: running ? null : () => act(_TunnelAction.delete),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Compact / Mobile Card
    return GestureDetector(
      onTapDown: (d) => lastTapPos = d.globalPosition,
      onLongPress: () => showActions(lastTapPos),
      onSecondaryTapDown: (d) => showActions(d.globalPosition),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    enabled: !running,
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(
                        Icons.drag_indicator,
                        size: 18,
                        color: scheme.onSurface.withValues(alpha: 0.45),
                        semanticLabel: '拖动排序',
                      ),
                    ),
                  ),
                  StatusDot(color: dotColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tunnel.appName.isEmpty ? '自定义 隧道' : tunnel.appName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'UID · ${tunnel.peerNode}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                            color: scheme.onSurface.withValues(alpha: 0.56),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: tunnel.enabled == 1,
                    onChanged: running ? null : onToggle,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 14, top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        protocolPill,
                        Text(
                          '${tunnel.dstPort} → ${tunnel.srcPort}',
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 12),
                        ),
                        if (mcPill != null) mcPill,
                        if (modePill != null) modePill,
                        Text(
                          '· $statusText',
                          style: TextStyle(
                            fontSize: 12,
                            color: problem != null
                                ? error
                                : scheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: loopbackPill),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: '编辑隧道',
                          visualDensity: VisualDensity.compact,
                          onPressed:
                              running ? null : () => act(_TunnelAction.edit),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                        ),
                        IconButton(
                          tooltip: '删除隧道',
                          visualDensity: VisualDensity.compact,
                          onPressed:
                              running ? null : () => act(_TunnelAction.delete),
                          icon: const Icon(Icons.delete_outline, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TunnelEditorDialog extends StatefulWidget {
  const TunnelEditorDialog({super.key, this.initial, required this.localUid});
  final String localUid;

  final AppTunnel? initial;

  @override
  State<TunnelEditorDialog> createState() => _TunnelEditorDialogState();
}

class _TunnelEditorDialogState extends State<TunnelEditorDialog> {
  late final TextEditingController name;
  late String protocol;
  late final TextEditingController srcPort;
  late final TextEditingController peerNode;
  late final TextEditingController dstPort;
  bool enabled = false;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    final t = widget.initial;
    name = TextEditingController(text: t?.appName ?? '');
    protocol = t?.protocol.toLowerCase() ?? 'tcp';
    srcPort = TextEditingController(text: t?.srcPort.toString());
    peerNode = TextEditingController(text: t?.peerNode);
    dstPort = TextEditingController(text: t?.dstPort.toString());
    enabled = (t?.enabled ?? 1) == 1;
    var last = dstPort.text;
    dstPort.addListener(() {
      if (srcPort.text == last || srcPort.text.isEmpty) {
        srcPort.text = dstPort.text;
      }
      last = dstPort.text;
    });
  }

  @override
  void dispose() {
    name.dispose();
    srcPort.dispose();
    peerNode.dispose();
    dstPort.dispose();
    super.dispose();
  }

  int _toPort(String v) => int.tryParse(v.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initial != null;
    return AlertDialog(
      title: Text(isEdit ? '编辑隧道' : '添加隧道'),
      content: Form(
        key: _formKey,
        child: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Field(label: '名称', controller: name, hint: '例如：自定义隧道'),
                const SizedBox(height: 10),
                _Field(
                  label: '房主 UID *',
                  controller: peerNode,
                  hint: '输入房主的 UID',
                  validator: (value) =>
                      Uid.peerError(value?.trim() ?? '', widget.localUid),
                ),
                const SizedBox(height: 10),
                _Field(
                  label: '远程端口 *',
                  controller: dstPort,
                  inputType: TextInputType.number,
                  hint: '1–65535',
                ),
                const SizedBox(height: 10),
                _Field(
                  label: '本地端口',
                  controller: srcPort,
                  inputType: TextInputType.number,
                  hint: '默认与远程端口一致',
                  validator: (v) => (v ?? '').trim().isEmpty ||
                          ConnectionCode.port(v!) != null
                      ? null
                      : '端口应为 1–65535',
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  // Retain compatibility with the OHOS Flutter SDK.
                  // ignore: deprecated_member_use
                  value: protocol,
                  decoration: const InputDecoration(
                    labelText: '通讯协议 *',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'tcp', child: Text('TCP')),
                    DropdownMenuItem(value: 'udp', child: Text('UDP')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        protocol = value;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                if (!PlatformSupport.isAndroid)
                  SwitchListTile(
                    value: enabled,
                    onChanged: (v) => setState(() => enabled = v),
                    title: const Text('启用（Enabled）'),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (!isEdit && PlatformSupport.isAndroid)
          TextButton(
              onPressed: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.push(MaterialPageRoute<void>(
                    builder: (_) => const PresetPage()));
              },
              child: const Text('使用预设')),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;

            final base = widget.initial;
            final t = AppTunnel(
              appName: name.text.trim().isEmpty ? '自定义' : name.text.trim(),
              protocol: protocol,
              underlayProtocol: base?.underlayProtocol ?? '',
              punchPriority: base?.punchPriority ?? 0,
              whitelist: base?.whitelist ?? '',
              srcPort: _toPort(
                  srcPort.text.trim().isEmpty ? dstPort.text : srcPort.text),
              peerNode: peerNode.text.trim(),
              dstPort: _toPort(dstPort.text),
              dstHost: base?.dstHost ?? 'localhost',
              peerUser: base?.peerUser ?? '',
              relayNode: base?.relayNode ?? '',
              forceRelay: base?.forceRelay ?? 0,
              enabled: enabled ? 1 : 0,
            );
            Navigator.pop(context, t);
          },
          child: Text(isEdit ? '保存更改' : '添加隧道'),
        ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.validator,
    this.inputType,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final TextInputType? inputType;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      validator: validator ??
          (inputType == TextInputType.number
              ? (value) => ConnectionCode.port(value ?? '') == null
                  ? '端口应为 1–65535'
                  : null
              : null),
      controller: controller,
      keyboardType: inputType,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

Future<void> _showQuickAddDialog(
    BuildContext context, AppController controller) async {
  final current = controller.config;
  if (current == null) return;
  final form = GlobalKey<FormState>();
  String? initial;
  if (PlatformSupport.isAndroid) {
    try {
      final text =
          (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
      if (text != null &&
          text.length <= 8192 &&
          ConnectionCode.parse(text, current: current).isSuccess) {
        initial = text;
      }
    } on PlatformException {/* Manual input is still available. */}
    if (!context.mounted) return;
  }
  ConnectionCodeResult? result;
  final apps = await showDialog<List<AppTunnel>>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('同步连接码'),
      content: Form(
          key: form,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('同步将只启用码中的隧道，其他隧道保留但停用。相同 UID 和协议的隧道按顺序更新。'),
                const SizedBox(height: 12),
                const Text(
                    'TCP：UID:远程端口\n完整：协议:UID:远程端口[:本地端口]\n1 为 TCP，2 为 UDP。多条用分号分隔。省略本地端口时沿用原值，新建时与远程端口相同。'),
                const SizedBox(height: 16),
                TextFormField(
                    initialValue: initial,
                    autofocus: initial == null,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: '连接码',
                        hintText: '1:0123456789abcdef:25565:25565',
                        errorMaxLines: 3,
                        border: OutlineInputBorder()),
                    validator: (value) {
                      result =
                          ConnectionCode.parse(value ?? '', current: current);
                      return result!.error;
                    }),
              ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
        FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialog, result!.tunnels);
              }
            },
            child: const Text('同步'))
      ],
    ),
  );
  if (apps == null || !context.mounted) return;
  if (controller.coreRunning || controller.config != current) {
    throw StateError('运行状态或配置已变化，请重新同步');
  }
  await controller.saveConfig(current.copyWith(apps: apps));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text('已同步，启用 ${apps.where((t) => t.enabled == 1).length} 条隧道')));
  }
}
