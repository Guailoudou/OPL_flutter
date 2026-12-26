import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/connection_code.dart';
import '../../core/android_core_service.dart';
import '../../services/external_link_service.dart';
import '../../services/update_service.dart';
import '../../state/app_controller.dart';
import '../opl_theme.dart';
import 'logs_page.dart';
import 'network_page.dart';
import 'notices_page.dart';
import 'opl_settings.dart';
import 'tunnels_page.dart';
import 'virtual_network.dart';

Future<void> copyText(BuildContext context, String text, String label) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(SnackBar(content: Text('已复制$label')));
  } on PlatformException {
    messenger.showSnackBar(const SnackBar(content: Text('复制失败，请重试')));
  }
}

Future<void> openLink(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (await openExternalLink(Uri.parse(url))) return;
  } catch (_) {/* Keep the address available for manual copying. */}
  messenger.showSnackBar(SnackBar(content: SelectableText(url)));
}

class OplShell extends StatefulWidget {
  const OplShell({super.key});
  @override
  State<OplShell> createState() => _OplShellState();
}

class _OplShellState extends State<OplShell> {
  int index = 0;
  static const tabs = [
    ('隧道', Icons.link, TunnelsPage()),
    ('EasyTier', Icons.public, EasyTierPage()),
    ('OpenP2P', Icons.hub_outlined, VirtualNetwork()),
    ('日志', Icons.terminal, LogsPage()),
    ('公告', Icons.notifications_none, NoticesPage()),
    ('设置', Icons.settings_outlined, OplSettings()),
    ('关于', Icons.info_outline, OplSettings(about: true)),
  ];
  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final style = controller.settings;
    final scheme = Theme.of(context).colorScheme;
    final background = style.wallpaper.isNotEmpty;
    final wide = MediaQuery.sizeOf(context).width >= 730;
    final accent = Color(style.accent);
    Widget navigation(bool drawer) =>
        ListView(padding: const EdgeInsets.all(6), children: [
          const Padding(
              padding: EdgeInsets.fromLTRB(12, 14, 4, 18),
              child: Text('OPL 联机工具',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          for (final (i, tab) in tabs.indexed)
            ListTile(
                selected: i == index,
                selectedColor: scheme.onSurface,
                selectedTileColor: scheme.onSurface.withValues(alpha: .07),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6)),
                leading: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                      width: 4,
                      height: 20,
                      decoration: BoxDecoration(
                          color: i == index ? accent : Colors.transparent,
                          borderRadius: BorderRadius.circular(4))),
                  const SizedBox(width: 10),
                  Icon(tab.$2, size: 21)
                ]),
                contentPadding: const EdgeInsets.only(left: 2),
                title: Text(tab.$1),
                onTap: () {
                  if (drawer) Navigator.pop(context);
                  setState(() => index = i);
                }),
          const Divider(),
          ListTile(
              leading: const Icon(Icons.lightbulb_outline),
              title: const Text('获取帮助'),
              onTap: () => openLink(
                  context, 'https://blog.gldhn.top/2024/07/12/oplwin_help/')),
        ]);
    final content = Theme(
        data: Theme.of(context)
            .copyWith(scaffoldBackgroundColor: Colors.transparent),
        child: Column(children: [
          if (index == 0 || index == 1)
            AppBar(
                title: Text(index == 0 ? '隧道管理' : 'OpenP2P 虚拟组网'),
                automaticallyImplyLeading: false),
          Expanded(child: tabs[index].$3),
        ]));
    return Scaffold(
        drawer: wide ? null : Drawer(child: SafeArea(child: navigation(true))),
        body: Stack(fit: StackFit.expand, children: [
          if (background) OplBackdrop(style),
          SafeArea(
              child: Padding(
                  padding: EdgeInsets.all(wide ? 10 : 0),
                  child: Row(children: [
                    if (wide)
                      SizedBox(
                          width: 200,
                          child: Card(
                              color: scheme.surface.withValues(
                                  alpha:
                                      background ? style.tabOpacity / 100 : 1),
                              child: Material(
                                  type: MaterialType.transparency,
                                  child: navigation(false)))),
                    Expanded(
                        child: ColoredBox(
                            color: scheme.surface.withValues(
                                alpha: background
                                    ? style.contentOpacity / 100
                                    : 1),
                            child: Column(children: [
                              if (!wide)
                                ColoredBox(
                                    color: scheme.surface.withValues(
                                        alpha: background
                                            ? style.tabOpacity / 100
                                            : 1),
                                    child: Row(children: [
                                      const DrawerButton(),
                                      Expanded(
                                          child: Text(
                                              'OPL 联机工具   /   ${tabs[index].$1}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis)),
                                      IconButton(
                                          tooltip: '获取帮助',
                                          onPressed: () => openLink(context,
                                              'https://blog.gldhn.top/2024/07/12/oplwin_help/'),
                                          icon: const Icon(
                                              Icons.lightbulb_outline))
                                    ])),
                              Expanded(
                                  child: MediaQuery.removePadding(
                                      context: context,
                                      removeTop: true,
                                      removeBottom: true,
                                      child: content)),
                              const Divider(height: 1),
                              const _ServiceBar(),
                            ])))
                  ])))
        ]));
  }
}

class _ServiceBar extends StatelessWidget {
  const _ServiceBar();
  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final cfg = c.config!;
    final runtime = c.coreRunner.status;
    final running = c.coreRunning;
    final enabled = cfg.apps.where((t) => t.enabled == 1).toList();
    final busy = c.coreRunner.busy;
    final version = c.updateService.getInstalledVersion(UpdateComponent.app);
    final state = busy
        ? '处理中'
        : !running
            ? '服务未启动'
            : runtime.online
                ? '服务已连接'
                : '正在连接';
    final error = running
        ? runtime.error ??
            (c.settings.ispWarning && runtime.natType == '2'
                ? '对称型 NAT，连接可能较慢'
                : null)
        : null;
    Future<void> perform(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('操作失败：$e')));
        }
      }
    }

    final actions = <(String, IconData, VoidCallback?)>[
      (
        '导出连接码',
        Icons.ios_share,
        enabled.isEmpty
            ? null
            : () =>
                copyText(context, ConnectionCode.generateMulti(enabled), '连接码')
      ),
      (
        '生成联机码',
        Icons.auto_awesome_outlined,
        () => showDialog<void>(
            context: context,
            builder: (_) => _Invite(uid: runtime.node ?? cfg.network.node))
      ),
      (
        '关闭所有隧道',
        Icons.power_off_outlined,
        busy || running || enabled.isEmpty
            ? null
            : () => perform(() => c.saveConfig(cfg.copyWith(
                apps: [for (final t in cfg.apps) t.copyWith(enabled: 0)])))
      ),
    ];
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (error != null)
            Text(error,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Row(children: [
            Icon(Icons.circle,
                size: 10,
                color: !running
                    ? const Color(0xff94a3b8)
                    : runtime.online
                        ? Colors.green
                        : Colors.orange),
            const SizedBox(width: 6),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(state, style: const TextStyle(fontSize: 13)),
                  if (version != null)
                    Text('v$version',
                        style: Theme.of(context).textTheme.bodySmall)
                ])),
            if (MediaQuery.sizeOf(context).width >= 1000 &&
                MediaQuery.textScalerOf(context).scale(14) <= 16)
              for (final item in actions)
                Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton.icon(
                        onPressed: item.$3,
                        icon: Icon(item.$2, size: 16),
                        label: Text(item.$1)))
            else if (MediaQuery.sizeOf(context).width >= 430)
              for (final item in actions)
                IconButton(
                    tooltip: item.$1,
                    onPressed: item.$3,
                    icon: Icon(item.$2, size: 20))
            else
              PopupMenuButton<int>(
                  tooltip: '隧道操作',
                  onSelected: (i) => actions[i].$3?.call(),
                  itemBuilder: (_) => [
                        for (final (i, item) in actions.indexed)
                          PopupMenuItem(
                              value: i,
                              enabled: item.$3 != null,
                              child: Text(item.$1))
                      ]),
            FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => perform(running ? c.stopCore : c.startCore),
                icon: Icon(running ? Icons.stop : Icons.play_arrow),
                label: Text(running ? '停止' : '启动')),
          ])
        ]));
  }
}

class _Invite extends StatefulWidget {
  const _Invite({required this.uid});
  final String uid;
  @override
  State<_Invite> createState() => _InviteState();
}

class _InviteState extends State<_Invite> {
  final port = TextEditingController();
  String hint = '正在检测 Minecraft 局域网端口，也可手动输入';
  @override
  void initState() {
    super.initState();
    _detect();
  }

  Future<void> _detect() async {
    try {
      final value = await AndroidCoreService.detectPort();
      if (!mounted) return;
      if (value != null && port.text.isEmpty) port.text = '$value';
      setState(() =>
          hint = value == null ? '未检测到端口，请手动输入' : '检测到端口 $value，请确认是本机游戏');
    } on PlatformException {
      if (mounted) setState(() => hint = '检测不可用，请手动输入端口');
    }
  }

  @override
  void dispose() {
    port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: const Text('生成联机码'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(hint),
            const SizedBox(height: 14),
            TextField(
                controller: port,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '游戏端口（TCP）'))
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            FilledButton(
                onPressed: () {
                  final value = ConnectionCode.port(port.text);
                  if (value == null) {
                    setState(() => hint = '端口应为 1–65535');
                    return;
                  }
                  copyText(context, '${widget.uid}:$value', '联机码');
                  Navigator.pop(context);
                },
                child: const Text('生成并复制'))
          ]);
}
