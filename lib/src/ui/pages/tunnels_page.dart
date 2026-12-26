import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config_models.dart';
import '../../core/connection_code.dart';
import '../../core/platform_paths.dart';
import '../../core/platform_support.dart';
import '../../services/mc_slp_service.dart';
import '../../state/app_controller.dart';
import '../../core/uid.dart';
import '../widgets/status_dot.dart';
import 'preset_page.dart';
import 'opl_shell.dart' show copyText;

class TunnelsPage extends StatelessWidget {
  const TunnelsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cfg = controller.config;
    final runtime = controller.coreRunner.status;

    if (cfg == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final enabled = cfg.apps.where((t) => t.enabled == 1).toList();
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

    if (PlatformSupport.isAndroid) {
      final uid = runtime.node ?? cfg.network.node;
      final locked = controller.coreRunning || controller.coreRunner.busy;
      return Scaffold(
        body: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          buildDefaultDragHandles: false,
          header:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 6, children: [
              OutlinedButton.icon(
                  onPressed: locked
                      ? null
                      : () =>
                          run(() => _showQuickAddDialog(context, controller)),
                  icon: const Icon(Icons.content_paste, size: 17),
                  label: const Text('快速添加')),
              FilledButton.icon(
                  onPressed: locked ? null : add,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新建连接')),
            ]),
            const SizedBox(height: 6),
            Card(
                child: Column(children: [
              ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('本机 UID'),
                  subtitle: SelectableText(uid,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 15)),
                  trailing: IconButton(
                      tooltip: '复制本机 UID',
                      onPressed: () => copyText(context, uid, '本机 UID'),
                      icon: const Icon(Icons.copy_outlined))),
              const Divider(height: 1),
              ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: const Text('共享带宽'),
                  trailing: TextButton(
                      onPressed: locked
                          ? null
                          : () async {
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
                                                  keyboardType:
                                                      TextInputType.number,
                                                  autofocus: true,
                                                  decoration:
                                                      const InputDecoration(
                                                          suffixText: 'Mbps'),
                                                  validator: (text) {
                                                    value = int.tryParse(
                                                            text?.trim() ??
                                                                '') ??
                                                        -1;
                                                    return value < 0 ||
                                                            value > 2147483647
                                                        ? '请输入有效的非负整数'
                                                        : null;
                                                  })),
                                          actions: [
                                            TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: const Text('取消')),
                                            FilledButton(
                                                onPressed: () {
                                                  if (form.currentState!
                                                      .validate()) {
                                                    Navigator.pop(ctx, value);
                                                  }
                                                },
                                                child: const Text('保存'))
                                          ]));
                              if (changed != null) {
                                await run(() =>
                                    controller.updateShareBandwidth(changed));
                              }
                            },
                      child: Text('${cfg.network.shareBandwidth} Mbps'))),
            ])),
            if (cfg.apps.isEmpty)
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 38, horizontal: 18),
                  child: Center(
                      child: Column(children: [
                    Icon(Icons.link_outlined, size: 38),
                    SizedBox(height: 12),
                    Text('还没有任何隧道',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 17)),
                    SizedBox(height: 8),
                    Text('点击“新建连接”手动配置，或复制好友联机码后点击“快速添加”。',
                        textAlign: TextAlign.center)
                  ])))
            else
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('拖动左侧把手可调整排序')),
          ]),
          itemCount: cfg.apps.length,
          itemBuilder: (ctx, i) =>
              KeyedSubtree(key: ObjectKey(cfg.apps[i]), child: tile(ctx, i)),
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('隧道'),
        actions: [
          IconButton(
            tooltip: '预设隧道',
            onPressed: controller.coreRunning
                ? null
                : () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const PresetPage()),
                    );
                  },
            icon: const Icon(Icons.list_alt),
          ),
          IconButton(
            tooltip: '刷新配置',
            onPressed: controller.coreRunning
                ? null
                : () => run(controller.reloadConfig),
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
              tooltip: '批量操作',
              onSelected: (action) async {
                if (action == 'export') {
                  await Clipboard.setData(ClipboardData(
                      text: ConnectionCode.generateMulti(enabled)));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text('已复制 ${enabled.length} 条启用隧道的连接码')));
                  }
                } else if (action == 'off') {
                  await run(() => controller.saveConfig(cfg.copyWith(apps: [
                        for (final t in cfg.apps) t.copyWith(enabled: 0)
                      ])));
                } else {
                  final reset = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                              title: const Text('重置 UID？'),
                              content: const Text('重置后，对方需要使用新 UID 连接你。'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(d),
                                    child: const Text('取消')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(d, true),
                                    child: const Text('重置'))
                              ]));
                  if (reset == true) await run(controller.resetUid);
                }
              },
              itemBuilder: (_) => [
                    PopupMenuItem(
                        enabled: enabled.isNotEmpty,
                        value: 'export',
                        child: const Text('导出已启用隧道的连接码')),
                    PopupMenuItem(
                        enabled: enabled.isNotEmpty && !controller.coreRunning,
                        value: 'off',
                        child: const Text('全部停用')),
                    PopupMenuItem(
                        enabled: !controller.coreRunning,
                        value: 'reset',
                        child: const Text('重置 UID')),
                  ]),
        ],
      ),
      body: Column(
        children: [
          _UidBanner(uid: runtime.node ?? cfg.network.node),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: cfg.apps.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                if (idx == 0) {
                  return _PathBanner();
                }
                final i = idx - 1;
                return tile(context, i);
              },
            ),
          ),
        ],
      ),
      floatingActionButton: _FabRow(
        onAdd: add,
        onQuickAdd: () async {
          if (controller.coreRunning) {
            await _showConfigLockedDialog(context);
            return;
          }
          await run(() => _showQuickAddDialog(context, controller));
        },
        onStart: () async {
          try {
            final wasRunning = controller.coreRunning;
            if (wasRunning) {
              await controller.stopCore();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已停止核心')),
                );
              }
            } else {
              await controller.startCore();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已启动核心')),
                );
              }
            }
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('操作失败：$e')),
              );
            }
          }
        },
        isRunning: controller.coreRunning,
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

class _UidBanner extends StatelessWidget {
  const _UidBanner({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final isRunning = controller.coreRunning;
    final runtime = controller.coreRunner.status;
    final isLoggedIn = runtime.online;

    Color statusColor;
    if (!isRunning) {
      statusColor = Colors.grey;
    } else if (!isLoggedIn) {
      statusColor = Colors.orange;
    } else {
      statusColor = Colors.green;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Icon(Icons.person),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '我的 UID',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          uid.isEmpty ? '未获取到 UID' : uid,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      StatusDot(color: statusColor),
                      const SizedBox(width: 6)
                    ],
                  ),
                  Text(!isRunning
                      ? '未启动'
                      : isLoggedIn
                          ? '服务已连接'
                          : '连接中'),
                  if (isRunning && runtime.error != null)
                    Text(runtime.error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  if (isRunning && runtime.natType == '2')
                    const Text('对称型 NAT，连接可能较慢'),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy),
              tooltip: '复制 UID',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: uid));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制 UID')),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PathBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (PlatformSupport.isWeb) {
      return const Card(
          child: Padding(
        padding: EdgeInsets.all(12),
        child: Text('配置保存在此浏览器中'),
      ));
    }
    return FutureBuilder(
      future: PlatformPaths.configFile(),
      builder: (context, snap) {
        final path = snap.data?.path ?? '...';
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.folder_open),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'config.json：$path',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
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

    if (PlatformSupport.isAndroid) {
      void act(_TunnelAction action) => onAction(action, Offset.zero);
      final error = Theme.of(context).colorScheme.error;
      return Card(
          child: Padding(
              padding: const EdgeInsets.only(right: 10, top: 6, bottom: 6),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      ReorderableDragStartListener(
                          index: index,
                          enabled: !running,
                          child: const SizedBox.square(
                              dimension: 44,
                              child: Icon(Icons.drag_indicator,
                                  semanticLabel: '拖动排序'))),
                      StatusDot(
                          color: problem == null
                              ? _statusColor(context, status)
                              : error),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(
                              tunnel.appName.isEmpty ? '自定义' : tunnel.appName,
                              style: Theme.of(context).textTheme.titleMedium)),
                      Switch(
                          value: tunnel.enabled == 1,
                          onChanged: running ? null : onToggle),
                    ]),
                    Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                      '${tunnel.protocol.toUpperCase()}  ·  ${tunnel.peerNode}:${tunnel.dstPort}'),
                                  if (mcStatus?.playersBadge != null)
                                    Tooltip(
                                      message:
                                          'Minecraft ${mcStatus!.versionName} · 在线 ${mcStatus!.playersBadge} · 延迟 ${mcStatus!.latencyMs} ms',
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: Colors.green
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          mcStatus!.playersBadge!,
                                          style: const TextStyle(
                                            color: Colors.green,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (connectMode == 'direct' ||
                                      connectMode == 'relay')
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: (connectMode == 'direct'
                                                ? Colors.green
                                                : Colors.orange)
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        connectMode == 'direct' ? '直连' : '中继',
                                        style: TextStyle(
                                          color: connectMode == 'direct'
                                              ? Colors.green
                                              : Colors.orange,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (problem != null)
                                Text(problem!, style: TextStyle(color: error))
                              else
                                Text(
                                    status == _TunnelStatus.connected
                                        ? '正在监听'
                                        : status == _TunnelStatus.starting
                                            ? '连接中'
                                            : tunnel.enabled == 1
                                                ? '未启动'
                                                : '未启用',
                                    style:
                                        Theme.of(context).textTheme.bodySmall),
                              const Divider(),
                              const Text('本地连接地址'),
                              Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    TextButton.icon(
                                        onPressed: () =>
                                            act(_TunnelAction.copyIp),
                                        icon: const Icon(Icons.copy_outlined,
                                            size: 16),
                                        label: Text(tunnel.localLoopback,
                                            style: const TextStyle(
                                                fontFamily: 'monospace'))),
                                    IconButton(
                                        tooltip: '编辑隧道',
                                        onPressed: running
                                            ? null
                                            : () => act(_TunnelAction.edit),
                                        icon: const Icon(Icons.edit_outlined)),
                                    IconButton(
                                        tooltip: '删除隧道',
                                        onPressed: running
                                            ? null
                                            : () => act(_TunnelAction.delete),
                                        icon: const Icon(Icons.delete_outline)),
                                  ])
                            ]))
                  ])));
    }
    return GestureDetector(
      onTapDown: (d) => lastTapPos = d.globalPosition,
      onLongPress: () => showActions(lastTapPos),
      onSecondaryTapDown: (d) => showActions(d.globalPosition),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: StatusDot(color: _statusColor(context, status)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tunnel.appName.isEmpty ? '(未命名隧道)' : tunnel.appName,
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${tunnel.protocol.toUpperCase()}  ${tunnel.peerNode}:${tunnel.dstPort}  →  ${tunnel.localLoopback}',
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(status == _TunnelStatus.disabled
                        ? '未启动'
                        : status == _TunnelStatus.connected
                            ? '已连接'
                            : '连接中'),
                    if (problem != null)
                      Text(problem!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: [
                  Switch(
                    value: tunnel.enabled == 1,
                    onChanged: running ? null : onToggle,
                  ),
                  if (PlatformPaths.isDesktop || PlatformSupport.isMobile)
                    IconButton(
                      tooltip: '隧道操作',
                      onPressed: () {
                        final box = context.findRenderObject() as RenderBox;
                        showActions(
                            box.localToGlobal(box.size.center(Offset.zero)));
                      },
                      icon: const Icon(Icons.more_vert),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FabRow extends StatelessWidget {
  const _FabRow({
    required this.onAdd,
    required this.onQuickAdd,
    required this.onStart,
    required this.isRunning,
  });

  final VoidCallback onAdd;
  final VoidCallback onQuickAdd;
  final VoidCallback onStart;
  final bool isRunning;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton(
          heroTag: 'quickAdd',
          onPressed: onQuickAdd,
          tooltip: '快速添加（连接码）',
          child: const Icon(Icons.qr_code_scanner),
        ),
        const SizedBox(width: 12),
        FloatingActionButton(
          heroTag: 'add',
          onPressed: onAdd,
          tooltip: '手动添加',
          child: const Icon(Icons.add),
        ),
        const SizedBox(width: 12),
        FloatingActionButton(
          heroTag: 'start',
          onPressed: PlatformSupport.canRunCore &&
                  !context.watch<AppController>().coreRunner.busy
              ? onStart
              : null,
          tooltip: !PlatformSupport.canRunCore
              ? '当前平台支持配置编辑，核心请在桌面、Android 或鸿蒙运行'
              : isRunning
                  ? '停止'
                  : '启动',
          child: Icon(isRunning ? Icons.pause : Icons.play_arrow),
        ),
      ],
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
