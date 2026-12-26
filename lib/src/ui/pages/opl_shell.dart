import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/android_core_service.dart';
import '../../core/connection_code.dart';
import '../../core/platform_support.dart';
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
    ('公告', Icons.campaign_outlined, NoticesPage()),
    ('设置', Icons.settings_outlined, OplSettings()),
    ('关于', Icons.info_outline, OplSettings(about: true)),
  ];

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final style = controller.settings;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = style.wallpaper.isNotEmpty;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final accent = Color(style.accent).withAlpha(255);
    final borderColor = dark
        ? Colors.white.withValues(alpha: background ? 0.12 : 0.08)
        : Colors.black.withValues(alpha: background ? 0.10 : 0.07);

    Widget buildSidebarContent(bool drawer) {
      return Column(
        children: [
          // Brand Header (matching WPF top-left OPL icon + title + subtitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 12, 14),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: accent.withValues(alpha: 0.30)),
                  ),
                  child: Icon(Icons.hub_rounded, color: accent, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'OPL 联机工具',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'OpenP2P Launcher',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurface.withValues(alpha: 0.56),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Nav Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              children: [
                for (final (i, tab) in tabs.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      color: i == index
                          ? scheme.onSurface.withValues(alpha: dark ? 0.09 : 0.06)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          if (drawer) Navigator.pop(context);
                          setState(() => index = i);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 9),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                width: 3,
                                height: i == index ? 16 : 0,
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Icon(
                                tab.$2,
                                size: 19,
                                color: i == index
                                    ? scheme.onSurface
                                    : scheme.onSurface.withValues(alpha: 0.72),
                              ),
                              const SizedBox(width: 11),
                              Text(
                                tab.$1,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: i == index
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: i == index
                                      ? scheme.onSurface
                                      : scheme.onSurface
                                          .withValues(alpha: 0.80),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Sidebar Footer: 获取帮助 + 状态胶囊 (matching WPF bottom-left)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => openLink(context,
                      'https://blog.gldhn.top/2024/07/12/oplwin_help/'),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        Icon(Icons.lightbulb_outline,
                            size: 18,
                            color: scheme.onSurface.withValues(alpha: 0.75)),
                        const SizedBox(width: 10),
                        Text(
                          '获取帮助',
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurface.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (wide) ...[
                  const Divider(height: 12),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: _StatusVersionStrip(),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    final content = Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: Colors.transparent,
      ),
      child: tabs[index].$3,
    );

    final isDesktop = PlatformSupport.isWindows ||
        PlatformSupport.isLinux ||
        PlatformSupport.isMacOS;
    final sidebarAlpha = background
        ? (style.tabOpacity.clamp(15, 95) / 100.0)
        : (dark ? 0.55 : 0.88);
    final sidebarColor = (dark ? const Color(0xff1b1e25) : Colors.white)
        .withValues(alpha: sidebarAlpha);

    return Scaffold(
      backgroundColor: scheme.surface,
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: scheme.surface,
              child: SafeArea(child: buildSidebarContent(true)),
            ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (background) OplBackdrop(style),
          SafeArea(
            child: Column(
              children: [
                if (isDesktop) const _DesktopTitleBar(),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 10 : 0,
                      isDesktop ? 0 : (wide ? 10 : 0),
                      wide ? 10 : 0,
                      wide ? 10 : 0,
                    ),
                    child: Row(
                      children: [
                        // Floating Left Sidebar (WPF style)
                        if (wide) ...[
                          Container(
                            width: 212,
                            decoration: BoxDecoration(
                              color: sidebarColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: borderColor, width: 1),
                            ),
                            child: Material(
                              type: MaterialType.transparency,
                              child: buildSidebarContent(false),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],

                        // Main Content + Bottom Action Dock
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: background
                                  ? Colors.transparent
                                  : Colors.transparent,
                              borderRadius:
                                  BorderRadius.circular(wide ? 10 : 0),
                            ),
                            child: Column(
                              children: [
                                if (!wide)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: sidebarColor,
                                      border: Border(
                                          bottom:
                                              BorderSide(color: borderColor)),
                                    ),
                                    child: Row(
                                      children: [
                                        const DrawerButton(),
                                        Expanded(
                                          child: Text(
                                            'OPL 联机工具  ·  ${tabs[index].$1}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: '获取帮助',
                                          onPressed: () => openLink(context,
                                              'https://blog.gldhn.top/2024/07/12/oplwin_help/'),
                                          icon: const Icon(
                                              Icons.lightbulb_outline,
                                              size: 20),
                                        ),
                                      ],
                                    ),
                                  ),
                                Expanded(
                                  child: MediaQuery.removePadding(
                                    context: context,
                                    removeTop: true,
                                    removeBottom: true,
                                    child: content,
                                  ),
                                ),
                                _ServiceBar(showLeftStatus: !wide),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopTitleBar extends StatefulWidget {
  const _DesktopTitleBar();

  @override
  State<_DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<_DesktopTitleBar> {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    _syncMaximized();
  }

  Future<void> _syncMaximized() async {
    final max = await windowManager.isMaximized();
    if (mounted && max != _maximized) {
      setState(() => _maximized = max);
    }
  }

  Future<void> _toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
    await _syncMaximized();
  }

  @override
  Widget build(BuildContext context) {
    final iconColor =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.85);
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: _toggleMaximize,
              child: const DragToMoveArea(child: SizedBox.expand()),
            ),
          ),
          _WindowCaptionBtn(
            tooltip: '最小化',
            icon: Icons.remove,
            iconColor: iconColor,
            onPressed: () => windowManager.minimize(),
          ),
          _WindowCaptionBtn(
            tooltip: _maximized ? '还原' : '最大化',
            icon: _maximized ? Icons.filter_none : Icons.crop_square,
            iconSize: _maximized ? 13 : 14,
            iconColor: iconColor,
            onPressed: _toggleMaximize,
          ),
          _WindowCaptionBtn(
            tooltip: '关闭',
            icon: Icons.close,
            iconColor: iconColor,
            hoverBackground: const Color(0xFFE81123),
            hoverIconColor: Colors.white,
            onPressed: () => windowManager.close(),
          ),
        ],
      ),
    );
  }
}

class _WindowCaptionBtn extends StatefulWidget {
  const _WindowCaptionBtn({
    required this.tooltip,
    required this.icon,
    required this.iconColor,
    required this.onPressed,
    this.iconSize = 15,
    this.hoverBackground,
    this.hoverIconColor,
  });

  final String tooltip;
  final IconData icon;
  final double iconSize;
  final Color iconColor;
  final Color? hoverBackground;
  final Color? hoverIconColor;
  final VoidCallback onPressed;

  @override
  State<_WindowCaptionBtn> createState() => _WindowCaptionBtnState();
}

class _WindowCaptionBtnState extends State<_WindowCaptionBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final defaultHover = dark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            width: 44,
            height: 32,
            alignment: Alignment.center,
            color: _hovered
                ? (widget.hoverBackground ?? defaultHover)
                : Colors.transparent,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered
                  ? (widget.hoverIconColor ?? widget.iconColor)
                  : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusVersionStrip extends StatelessWidget {
  const _StatusVersionStrip();

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final runtime = c.coreRunner.status;
    final running = c.coreRunning;
    final busy = c.coreRunner.busy;
    final version =
        c.updateService.getInstalledVersion(UpdateComponent.app) ?? '0.1.0';
    final state = busy
        ? '处理中'
        : !running
            ? '服务未启动'
            : runtime.online
                ? '服务已连接'
                : '正在连接';
    final dotColor = !running
        ? const Color(0xff94a3b8)
        : runtime.online
            ? const Color(0xff10b981)
            : const Color(0xfff59e0b);
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration:
                    BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                state,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          'v$version',
          style: TextStyle(
            fontSize: 11.5,
            fontFamily: 'monospace',
            color: scheme.onSurface.withValues(alpha: 0.50),
          ),
        ),
      ],
    );
  }
}

class _ServiceBar extends StatelessWidget {
  const _ServiceBar({required this.showLeftStatus});
  final bool showLeftStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final cfg = c.config;
    if (cfg == null) return const SizedBox.shrink();
    final runtime = c.coreRunner.status;
    final running = c.coreRunning;
    final enabled = cfg.apps.where((t) => t.enabled == 1).toList();
    final busy = c.coreRunner.busy;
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

    final width = MediaQuery.sizeOf(context).width;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: width >= 760 ? 20 : 10,
        vertical: 10,
      ),
      child: Row(
        children: [
          if (showLeftStatus) ...[
            const _StatusVersionStrip(),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: error != null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.red.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        error,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xfff87171)),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (width >= 900)
            for (final item in actions)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OutlinedButton.icon(
                  onPressed: item.$3,
                  icon: Icon(item.$2, size: 15),
                  label: Text(item.$1),
                ),
              )
          else if (width >= 430)
            for (final item in actions)
              IconButton(
                tooltip: item.$1,
                onPressed: item.$3,
                icon: Icon(item.$2, size: 20),
              )
          else
            PopupMenuButton<int>(
              tooltip: '隧道操作',
              onSelected: (i) => actions[i].$3?.call(),
              itemBuilder: (_) => [
                for (final (i, item) in actions.indexed)
                  PopupMenuItem(
                    value: i,
                    enabled: item.$3 != null,
                    child: Text(item.$1),
                  )
              ],
            ),
          const SizedBox(width: 4),
          SizedBox(
            width: 96,
            height: 36,
            child: FilledButton(
              onPressed: busy
                  ? null
                  : () => perform(running ? c.stopCore : c.startCore),
              child: Text(
                running ? '关闭' : '启动',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(hint),
            const SizedBox(height: 14),
            TextField(
              controller: port,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '游戏端口（TCP）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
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
            child: const Text('生成并复制'),
          ),
        ],
      );
}
