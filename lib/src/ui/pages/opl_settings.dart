import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/fastp2p_support.dart';
import '../../core/platform_support.dart';
import '../../core/remote_json.dart';
import '../../core/settings_models.dart';
import '../../services/log_export_service.dart';
import '../../services/mc_slp_service.dart';
import '../../services/update_service.dart';
import '../../services/wallpaper_picker_service.dart';
import '../../state/app_controller.dart';
import 'network_page.dart';
import 'opl_shell.dart' show openLink;

class OplSettings extends StatelessWidget {
  const OplSettings({super.key, this.about = false});
  final bool about;

  @override
  Widget build(BuildContext context) {
    return about ? const _AboutView() : const _SettingsView();
  }
}

class _SettingsView extends StatelessWidget {
  const _SettingsView();

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final s = c.settings;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 740;

    Future<void> save(AppSettings value) async {
      try {
        await c.updateSettings(value);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('设置保存失败：$e')));
        }
      }
    }

    Future<void> pickWallpaper() async {
      try {
        final path = await WallpaperPickerService.pickWallpaper();
        if (path != null) {
          await save(c.settings.copyWith(wallpaper: path));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('无法读取图片：$e')));
        }
      }
    }

    Widget sectionCard(IconData icon, String title, List<Widget> children) =>
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(icon,
                        size: 17,
                        color: scheme.onSurface.withValues(alpha: 0.72)),
                    const SizedBox(width: 8),
                    Text(title,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 12),
                ...children,
              ],
            ),
          ),
        );

    Widget switchRow(
      String title,
      String subtitle,
      bool value,
      ValueChanged<bool> onChanged, {
      bool divider = true,
    }) =>
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurface.withValues(alpha: 0.60),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Switch(value: value, onChanged: onChanged),
                ],
              ),
            ),
            if (divider)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Divider(height: 1),
              ),
          ],
        );

    Widget sliderRow(
      String title,
      int value,
      AppSettings Function(int) change, {
      int max = 100,
    }) =>
        StatefulBuilder(
          builder: (ctx, refresh) => Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurface.withValues(alpha: 0.78),
                        )),
                  ),
                  Text(
                    '$value${max == 100 ? '%' : ' px'}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: scheme.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(ctx).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 7),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 14),
                ),
                child: Slider(
                  value: value.clamp(0, max).toDouble(),
                  max: max.toDouble(),
                  divisions: max,
                  onChanged: (v) => refresh(() => value = v.round()),
                  onChangeEnd: (v) => save(change(v.round())),
                ),
              ),
            ],
          ),
        );

    const colors = {
      '天海蓝': 0xff0078d4,
      '翠叶绿': 0xff0e7a0d,
      '青碧色': 0xff0099bc,
      '紫罗兰': 0xff744da9,
      '洋红色': 0xffe3008c,
      '琥珀橙': 0xffca5010,
      '绯红色': 0xffd13438,
    };

    final startupCard = sectionCard(Icons.shield_outlined, '启动与维护', [
      switchRow(
        '自动更新主程序',
        '检测到新版本时自动下载并在退出后应用',
        s.autoUpdate,
        (v) => save(s.copyWith(autoUpdate: v)),
      ),
      switchRow(
        '启动程序后自动开启服务',
        '打开应用后立即启动已配置的 OpenP2P 隧道',
        s.autoStartCore,
        (v) => save(s.copyWith(autoStartCore: v)),
      ),
      switchRow(
        '显示运营商检测警告',
        '检测到受限 NAT 或特殊运营商网络时提醒',
        s.ispWarning,
        (v) => save(s.copyWith(ispWarning: v)),
      ),
      switchRow(
        '停止服务时清理日志缓存',
        '停止服务后自动清除本地临时日志缓存',
        s.clearLogs,
        (v) => save(s.copyWith(clearLogs: v)),
        divider: FastP2pSupport.isSupportedPlatform,
      ),
      if (FastP2pSupport.isSupportedPlatform)
        switchRow(
          '房主双核兼容模式',
          '纯房主（0 启用隧道）使用 OpenP2P 时同时挂载 FastP2P 监听',
          s.dualCoreHostCompat,
          (v) => save(s.copyWith(dualCoreHostCompat: v)),
          divider: false,
        ),
    ]);

    final nodeCard = sectionCard(Icons.cloud_outlined, '连接节点', [
      Text(
        '所有联机参与者必须使用相同节点；备用节点仅建议在主节点失效时临时切换。',
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: scheme.onSurface.withValues(alpha: 0.62),
        ),
      ),
      const SizedBox(height: 12),
      InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const NetworkPage()),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: dark
                ? Colors.black.withValues(alpha: 0.24)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.10),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  c.config?.network.serverHost ?? '未加载',
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      fontWeight: FontWeight.w500),
                ),
              ),
              Icon(Icons.chevron_right,
                  size: 18, color: scheme.onSurface.withValues(alpha: 0.60)),
            ],
          ),
        ),
      ),
    ]);

    final themeCard = sectionCard(Icons.palette_outlined, '主题与配色', [
      Text('应用主题',
          style: TextStyle(
              fontSize: 12, color: scheme.onSurface.withValues(alpha: 0.65))),
      const SizedBox(height: 6),
      DropdownButtonFormField<AppThemeMode>(
        initialValue: s.themeMode,
        items: const [
          DropdownMenuItem(value: AppThemeMode.system, child: Text('跟随系统')),
          DropdownMenuItem(value: AppThemeMode.light, child: Text('浅色')),
          DropdownMenuItem(value: AppThemeMode.dark, child: Text('深色')),
        ],
        onChanged: (v) {
          if (v != null) save(s.copyWith(themeMode: v));
        },
      ),
      const SizedBox(height: 14),
      Text('快速强调色',
          style: TextStyle(
              fontSize: 12, color: scheme.onSurface.withValues(alpha: 0.65))),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in colors.entries)
            Tooltip(
              message: entry.key,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => save(s.copyWith(accent: entry.value)),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Color(entry.value),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: s.accent == entry.value
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.28),
                      width: s.accent == entry.value ? 2.2 : 1.2,
                    ),
                  ),
                  child: s.accent == entry.value
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : null,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: FilledButton(
              onPressed: () async {
                var text = s.accent.toRadixString(16).substring(2);
                final form = GlobalKey<FormState>();
                final color = await showDialog<int>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('自定义强调色'),
                    content: Form(
                      key: form,
                      child: TextFormField(
                        initialValue: text,
                        decoration: const InputDecoration(prefixText: '#'),
                        onChanged: (v) =>
                            text = v.trim().replaceFirst('#', ''),
                        validator: (_) => RegExp(r'^[a-fA-F0-9]{6}$')
                                .hasMatch(text)
                            ? null
                            : '请填写 6 位十六进制颜色',
                      ),
                    ),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('取消')),
                      FilledButton(
                        onPressed: () {
                          if (form.currentState!.validate()) {
                            Navigator.pop(ctx, int.parse('ff$text', radix: 16));
                          }
                        },
                        child: const Text('应用颜色'),
                      ),
                    ],
                  ),
                );
                if (color != null) {
                  await save(c.settings.copyWith(accent: color));
                }
              },
              child: Text(
                  '自定义 #${s.accent.toRadixString(16).substring(2).toUpperCase()}'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () => save(s.copyWith(
                  accent: 0xff0078d4, themeMode: AppThemeMode.system)),
              child: const Text('恢复系统配色'),
            ),
          ),
        ],
      ),
    ]);

    final hasWallpaper = s.wallpaper.isNotEmpty && !PlatformSupport.isWeb;
    final backgroundCard = sectionCard(Icons.image_outlined, '自定义背景', [
      InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: PlatformSupport.isWeb ? null : pickWallpaper,
        child: Container(
          height: 82,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: dark
                ? Colors.black.withValues(alpha: 0.24)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.10),
            ),
          ),
          child: hasWallpaper
              ? Image.file(
                  File(s.wallpaper),
                  fit: BoxFit.cover,
                  width: double.infinity,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Text('图片加载失败，点击重新选择', style: TextStyle(fontSize: 12)),
                  ),
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_photo_alternate_outlined,
                        size: 22,
                        color: scheme.onSurface.withValues(alpha: 0.45)),
                    const SizedBox(height: 4),
                    Text(
                      '点击选择背景图片',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface.withValues(alpha: 0.50),
                      ),
                    ),
                  ],
                ),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: PlatformSupport.isWeb ? null : pickWallpaper,
              icon: const Icon(Icons.image_outlined, size: 15),
              label: const Text('选择图片'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: s.wallpaper.isEmpty
                  ? null
                  : () async {
                      await save(s.copyWith(wallpaper: ''));
                      if (c.settings.wallpaper.isEmpty) {
                        await WallpaperPickerService.clearWallpaper();
                      }
                    },
              icon: const Icon(Icons.delete_outline, size: 15),
              label: const Text('清除背景'),
            ),
          ),
        ],
      ),
      if (s.wallpaper.isNotEmpty) ...[
        const SizedBox(height: 12),
        sliderRow(
            '背景图片不透明度', s.imageOpacity, (v) => s.copyWith(imageOpacity: v)),
        sliderRow('Tab 栏不透明度', s.tabOpacity, (v) => s.copyWith(tabOpacity: v)),
        sliderRow(
            '信息区不透明度', s.contentOpacity, (v) => s.copyWith(contentOpacity: v)),
        sliderRow('背景模糊度', s.blur, (v) => s.copyWith(blur: v), max: 40),
        const SizedBox(height: 4),
        Text('填充模式',
            style: TextStyle(
                fontSize: 12, color: scheme.onSurface.withValues(alpha: 0.65))),
        const SizedBox(height: 6),
        DropdownButtonFormField<int>(
          initialValue: s.fit.clamp(0, 2),
          items: const [
            DropdownMenuItem(value: 0, child: Text('铺满（推荐）')),
            DropdownMenuItem(value: 1, child: Text('完整适应')),
            DropdownMenuItem(value: 2, child: Text('拉伸填充')),
          ],
          onChanged: (v) {
            if (v != null) save(s.copyWith(fit: v));
          },
        ),
      ],
    ]);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            wide ? 18 : 12, wide ? 6 : 12, wide ? 18 : 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('设置',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(
              '配置启动行为、自动更新、联机节点与界面外观',
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurface.withValues(alpha: 0.62),
              ),
            ),
            const SizedBox(height: 14),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        startupCard,
                        const SizedBox(height: 10),
                        nodeCard,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: [
                        themeCard,
                        const SizedBox(height: 10),
                        backgroundCard,
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              startupCard,
              const SizedBox(height: 10),
              nodeCard,
              const SizedBox(height: 10),
              themeCard,
              const SizedBox(height: 10),
              backgroundCard,
            ],
          ],
        ),
      ),
    );
  }
}

class _AboutView extends StatefulWidget {
  const _AboutView();

  @override
  State<_AboutView> createState() => _AboutViewState();
}

class _AboutViewState extends State<_AboutView> {
  int _tabIndex = 0; // 0 = 鸣谢与赞助, 1 = 工具箱

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final version =
        c.updateService.getInstalledVersion(UpdateComponent.app) ?? '0.1.0';

    final heroLinks = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final item in const [
          (Icons.chat_bubble_outline, '加入QQ群', 'https://qm.qq.com/q/3RkVoRjBx0'),
          (Icons.send_outlined, '加入TG群', 'https://t.me/+uEoNj3zpCGJhNjhl'),
          (Icons.person_outline, '作者主页', 'https://space.bilibili.com/496960407'),
          (Icons.code, 'GitHub', 'https://github.com/Guailoudou/OPL_flutter'),
        ])
          OutlinedButton.icon(
            onPressed: () => openLink(context, item.$3),
            icon: Icon(item.$1, size: 14),
            label: Text(item.$2),
          ),
      ],
    );

    Widget subTabBtn(int idx, IconData icon, Color iconColor, String label) {
      final selected = _tabIndex == idx;
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() => _tabIndex = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? (dark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.black.withValues(alpha: 0.08))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? scheme.onSurface
                      : scheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: EdgeInsets.fromLTRB(
            wide ? 18 : 12, wide ? 6 : 12, wide ? 18 : 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // About Hero Card (matches WPF About Hero Card)
            Card(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: wide
                    ? Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: scheme.primary.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Icon(Icons.hub_rounded,
                                size: 26, color: scheme.primary),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      'OpenP2P Launcher',
                                      style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: scheme.primary
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        'v$version',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '简洁易用的 P2P 游戏联机与虚拟组网启动器 · 基于 OpenP2P 与 EasyTier',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurface
                                        .withValues(alpha: 0.62),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          heroLinks,
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text('OpenP2P Launcher',
                                  style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(width: 8),
                              Text('v$version',
                                  style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      color: scheme.primary)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          heroLinks,
                        ],
                      ),
              ),
            ),

            const SizedBox(height: 10),

            // Maintenance Strip (matches WPF 版本与维护工具)
            Row(
              children: [
                const Text(
                  '版本与维护工具',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: PlatformSupport.isWeb
                      ? null
                      : () async {
                          try {
                            final service = LogExportService();
                            final path = await service.exportLogs();
                            if (path == null) throw StateError('暂无日志');
                            await service.shareLogs(path);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('导出失败：$e')));
                            }
                          }
                        },
                  icon: const Icon(Icons.description_outlined, size: 15),
                  label: const Text('导出日志'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: BorderSide(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.40),
                    ),
                  ),
                  onPressed: c.coreRunning || c.coreRunner.busy
                      ? null
                      : () async {
                          final reset = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('确认重置程序？'),
                              content:
                                  const Text('当前 UID、全部隧道和设置将被删除，无法撤销。'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('取消')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('确认重置')),
                              ],
                            ),
                          );
                          if (reset == true &&
                              context.mounted &&
                              !c.coreRunning) {
                            await c.resetApp(context);
                            await WallpaperPickerService.clearWallpaper();
                          }
                        },
                  icon: const Icon(Icons.restart_alt, size: 15),
                  label: const Text('重置程序'),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Tabbed Card: 鸣谢与赞助 / 工具箱 (matches WPF second screenshot!)
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          subTabBtn(0, Icons.favorite_border,
                              const Color(0xFFEF4444), '鸣谢与赞助'),
                          const SizedBox(width: 6),
                          subTabBtn(
                              1, Icons.build_outlined, scheme.primary, '工具箱'),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Divider(height: 1),
                      ),
                      Expanded(
                        child: _tabIndex == 0
                            ? const _SponsorsTab()
                            : const _ToolboxTab(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SponsorsTab extends StatefulWidget {
  const _SponsorsTab();

  @override
  State<_SponsorsTab> createState() => _SponsorsTabState();
}

class _SponsorsTabState extends State<_SponsorsTab> {
  Future<Map<String, double>> load() => fetchOplFile('json/thank.json', (body) {
        final root = jsonDecode(body) as Map;
        final amounts = <String, double>{};
        final names = <String, String>{};
        for (final row in (root['list'] ?? root['List']) as List) {
          if (row is! Map || row['name'] is! String) continue;
          final name = (row['name'] as String).trim();
          if (name.isEmpty) continue;
          final key = names.putIfAbsent(name.toLowerCase(), () => name);
          final amount =
              double.tryParse('${row['num']}'.replaceAll(',', '')) ?? 0;
          amounts[key] = (amounts[key] ?? 0) + (amount.isFinite ? amount : 0);
        }
        return amounts;
      });

  late Future<Map<String, double>> future = load();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FutureBuilder<Map<String, double>>(
      future: future,
      builder: (context, snapshot) {
        final amounts = snapshot.data ?? const <String, double>{};
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text('支持者名单',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                if (amounts.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '共 ${amounts.length} 位',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                TextButton.icon(
                  onPressed: () => setState(() => future = load()),
                  icon: const Icon(Icons.refresh, size: 15),
                  label: const Text('刷新'),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: () =>
                      openLink(context, 'https://afdian.com/@guailoudou'),
                  icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                  label: const Text('爱发电支持'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: snapshot.connectionState == ConnectionState.waiting
                  ? const Center(child: CircularProgressIndicator())
                  : snapshot.hasError
                      ? const Center(child: Text('名单加载失败，请点击刷新重试'))
                      : SingleChildScrollView(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final e in amounts.entries)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: dark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : Colors.black.withValues(alpha: 0.045),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: dark
                                          ? Colors.white.withValues(alpha: 0.09)
                                          : Colors.black
                                              .withValues(alpha: 0.08),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        e.key,
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500),
                                      ),
                                      if (e.value > 0) ...[
                                        const SizedBox(width: 7),
                                        Text(
                                          '¥${e.value % 1 == 0 ? e.value.toInt() : e.value.toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: e.value >= 20
                                                ? const Color(0xFFF59E0B)
                                                : const Color(0xFF10B981),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '开源致谢',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
                for (final project in const [
                  ('OpenP2P', 'https://github.com/openp2p-cn/openp2p'),
                  ('EasyTier', 'https://github.com/EasyTier/EasyTier'),
                  ('Flutter', 'https://flutter.dev/'),
                ])
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => openLink(context, project.$2),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      child: Text(
                        project.$1,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                Text(
                  '· 感谢每一位支持者 · 名单联网更新',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.50),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ToolboxTab extends StatefulWidget {
  const _ToolboxTab();

  @override
  State<_ToolboxTab> createState() => _ToolboxTabState();
}

class _ToolboxTabState extends State<_ToolboxTab> {
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '25565');
  bool _querying = false;
  McServerStatusResult? _result;
  Uint8List? _favicon;

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _query() async {
    if (_querying) return;
    var host = _hostCtrl.text.trim();
    var portStr = _portCtrl.text.trim();
    if (host.isEmpty) return;

    if (':'.allMatches(host).length == 1) {
      final idx = host.indexOf(':');
      final h = host.substring(0, idx).trim();
      final p = host.substring(idx + 1).trim();
      final parsed = int.tryParse(p);
      if (h.isNotEmpty && parsed != null && parsed >= 1 && parsed <= 65535) {
        host = h;
        portStr = p;
        _hostCtrl.text = h;
        _portCtrl.text = p;
      }
    }
    final port = int.tryParse(portStr.isEmpty ? '25565' : portStr) ?? 25565;

    setState(() {
      _querying = true;
      _favicon = null;
    });

    final res = await McSlpService.probeServerStatus(
      host,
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
      _favicon = icon;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final res = _result;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('服务器状态查询',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(
            '输入服务器 IP 或域名与端口，测试 TCP 连通性、延迟，并自动识别 Minecraft Java 服务端版本、在线人数与简介（支持直接粘贴 地址:端口）',
            style: TextStyle(
              fontSize: 12,
              color: scheme.onSurface.withValues(alpha: 0.62),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _hostCtrl,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: '例如 127.0.0.1 或 mc.hypixel.net',
                  ),
                  onSubmitted: (_) => _query(),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _portCtrl,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(hintText: '端口'),
                  onSubmitted: (_) => _query(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _querying ? null : _query,
                icon: _querying
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search, size: 15),
                label: Text(_querying ? '查询中' : '查询状态'),
              ),
            ],
          ),
          if (res != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_favicon != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _favicon!,
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: (res.tcpReachable
                                        ? Colors.green
                                        : Colors.red)
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                res.isMinecraft
                                    ? 'Minecraft 在线'
                                    : res.tcpReachable
                                        ? 'TCP 可达'
                                        : '无法连接',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: res.tcpReachable
                                      ? Colors.green
                                      : Colors.red,
                                ),
                              ),
                            ),
                            Text(
                              '${res.host}:${res.port}',
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w600),
                            ),
                            if (res.tcpReachable)
                              Text(
                                '${res.latencyMs} ms',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.65),
                                ),
                              ),
                          ],
                        ),
                        if (res.isMinecraft) ...[
                          const SizedBox(height: 6),
                          Text(
                            '版本：${res.versionName}   在线人数：${res.playersBadge ?? '${res.playersOnline ?? 0}/${res.playersMax ?? 0}'}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          if (res.motdText.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              res.motdText,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: scheme.onSurface.withValues(alpha: 0.70),
                              ),
                            ),
                          ],
                        ] else if (res.errorMessage.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            res.errorMessage,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
