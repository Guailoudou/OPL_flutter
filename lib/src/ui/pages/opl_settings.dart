import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/android_core_service.dart';
import '../../core/fastp2p_support.dart';
import '../../core/remote_json.dart';
import '../../core/settings_models.dart';
import '../../services/log_export_service.dart';
import '../../services/update_service.dart';
import '../../services/wallpaper_picker_service.dart';
import '../../state/app_controller.dart';
import '../../widgets/update_tile.dart';
import 'network_page.dart';
import 'server_status_page.dart';
import 'opl_shell.dart' show openLink;

class OplSettings extends StatelessWidget {
  const OplSettings({super.key, this.about = false});
  final bool about;
  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppController>();
    final s = c.settings;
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

    Widget section(String title, List<Widget> items) => Card(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleMedium)),
              const Divider(height: 1),
              ...items
            ]));
    Widget slider(String title, int value, AppSettings Function(int) change,
            {int max = 100}) =>
        StatefulBuilder(
            builder: (ctx, refresh) => Column(children: [
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(children: [
                        Expanded(child: Text(title)),
                        Text('$value${max == 100 ? '%' : ' px'}')
                      ])),
                  Slider(
                      value: value.clamp(0, max).toDouble(),
                      max: max.toDouble(),
                      divisions: max,
                      onChanged: (v) => refresh(() => value = v.round()),
                      onChangeEnd: (v) => save(change(v.round()))),
                ]));
    const colors = {
      '天海蓝': 0xff0078d4,
      '翠叶绿': 0xff0e7a0d,
      '青碧色': 0xff0099bc,
      '紫罗兰': 0xff744da9,
      '洋红色': 0xffe3008c,
      '琥珀橙': 0xffca5010,
      '绯红色': 0xffd13438
    };
    return Scaffold(
        appBar: AppBar(title: Text(about ? '关于' : '设置')),
        body: ListView(
            key: PageStorageKey(about),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
            children: [
              if (!about) ...[
                section('启动与维护', [
                  SwitchListTile(
                      title: const Text('自动更新主程序'),
                      subtitle: const Text('有新版时自动下载，安装需系统确认'),
                      value: s.autoUpdate,
                      onChanged: (v) => save(s.copyWith(autoUpdate: v))),
                  SwitchListTile(
                      title: const Text('启动程序后自动开启服务'),
                      value: s.autoStartCore,
                      onChanged: (v) => save(s.copyWith(autoStartCore: v))),
                  SwitchListTile(
                      title: const Text('显示运营商检测警告'),
                      subtitle: const Text('检测到受限 NAT 时提醒'),
                      value: s.ispWarning,
                      onChanged: (v) => save(s.copyWith(ispWarning: v))),
                  SwitchListTile(
                      title: const Text('停止服务时清理日志缓存'),
                      value: s.clearLogs,
                      onChanged: (v) => save(s.copyWith(clearLogs: v))),
                  if (FastP2pSupport.isSupportedPlatform)
                    SwitchListTile(
                        title: const Text('房主双核兼容模式'),
                        subtitle: const Text(
                            '纯房主（0 启用隧道）使用 OpenP2P 时，后台同时挂载 FastP2P 监听，允许切换至 FastP2P 的好友直连本机'),
                        value: s.dualCoreHostCompat,
                        onChanged: (v) =>
                            save(s.copyWith(dualCoreHostCompat: v))),
                ]),
                section('连接节点', [
                  ListTile(
                      title: Text(c.config!.network.serverHost),
                      subtitle: const Text('所有联机参与者必须使用相同节点'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => const NetworkPage()))),
                ]),
                section('主题与配色', [
                  ListTile(
                      title: const Text('应用主题'),
                      trailing: DropdownButton<AppThemeMode>(
                          value: s.themeMode,
                          items: const [
                            DropdownMenuItem(
                                value: AppThemeMode.system,
                                child: Text('跟随系统')),
                            DropdownMenuItem(
                                value: AppThemeMode.light, child: Text('浅色')),
                            DropdownMenuItem(
                                value: AppThemeMode.dark, child: Text('深色'))
                          ],
                          onChanged: (v) => save(s.copyWith(themeMode: v)))),
                  const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      child: Text('快速强调色')),
                  Wrap(alignment: WrapAlignment.center, children: [
                    for (final entry in colors.entries)
                      IconButton(
                          tooltip: entry.key,
                          onPressed: () =>
                              save(s.copyWith(accent: entry.value)),
                          icon: Icon(
                              s.accent == entry.value
                                  ? Icons.check_circle
                                  : Icons.circle,
                              color: Color(entry.value),
                              size: 27))
                  ]),
                  ListTile(
                      title: const Text('自定义强调色'),
                      subtitle: Text(
                          '#${s.accent.toRadixString(16).substring(2).toUpperCase()}'),
                      trailing: const Icon(Icons.colorize),
                      onTap: () async {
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
                                            decoration: const InputDecoration(
                                                prefixText: '#'),
                                            onChanged: (v) => text =
                                                v.trim().replaceFirst('#', ''),
                                            validator: (_) =>
                                                RegExp(r'^[a-fA-F0-9]{6}$')
                                                        .hasMatch(text)
                                                    ? null
                                                    : '请填写 6 位十六进制颜色')),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('取消')),
                                      FilledButton(
                                          onPressed: () {
                                            if (form.currentState!.validate()) {
                                              Navigator.pop(
                                                  ctx,
                                                  int.parse('ff$text',
                                                      radix: 16));
                                            }
                                          },
                                          child: const Text('应用颜色'))
                                    ]));
                        if (color != null) {
                          await save(c.settings.copyWith(accent: color));
                        }
                      }),
                  TextButton(
                      onPressed: () => save(s.copyWith(
                          accent: 0xff0078d4, themeMode: AppThemeMode.system)),
                      child: const Text('恢复系统配色')),
                ]),
                section('自定义背景', [
                  Wrap(alignment: WrapAlignment.center, children: [
                    TextButton.icon(
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('选择图片'),
                        onPressed: () async {
                          try {
                            final path =
                                await WallpaperPickerService.pickWallpaper();
                            if (path != null) {
                              await save(c.settings.copyWith(wallpaper: path));
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('无法读取图片：$e')));
                            }
                          }
                        }),
                    TextButton(
                        onPressed: s.wallpaper.isEmpty
                            ? null
                            : () async {
                                await save(s.copyWith(wallpaper: ''));
                                if (c.settings.wallpaper.isEmpty) {
                                  await WallpaperPickerService.clearWallpaper();
                                }
                              },
                        child: const Text('清除背景'))
                  ]),
                  if (s.wallpaper.isNotEmpty) ...[
                    slider('背景图片不透明度', s.imageOpacity,
                        (v) => s.copyWith(imageOpacity: v)),
                    slider('Tab 栏不透明度', s.tabOpacity,
                        (v) => s.copyWith(tabOpacity: v)),
                    slider('信息区不透明度', s.contentOpacity,
                        (v) => s.copyWith(contentOpacity: v)),
                    slider('背景模糊度', s.blur, (v) => s.copyWith(blur: v),
                        max: 40),
                    ListTile(
                        title: const Text('填充模式'),
                        trailing: DropdownButton<int>(
                            value: s.fit,
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('铺满（推荐）')),
                              DropdownMenuItem(value: 1, child: Text('完整适应')),
                              DropdownMenuItem(value: 2, child: Text('拉伸填充'))
                            ],
                            onChanged: (v) => save(s.copyWith(fit: v))))
                  ]
                ]),
              ] else ...[
                section('OpenP2P Launcher', [
                  const ListTile(
                      leading: Icon(Icons.link),
                      title: Text('P2P 游戏联机与虚拟组网启动器')),
                  Wrap(alignment: WrapAlignment.center, children: [
                    for (final item in const [
                      ('加入QQ群', 'https://qm.qq.com/q/3RkVoRjBx0'),
                      ('作者主页', 'https://space.bilibili.com/496960407'),
                      ('GitHub', 'https://github.com/Guailoudou/OPL_flutter')
                    ])
                      TextButton(
                          onPressed: () => openLink(context, item.$2),
                          child: Text(item.$1))
                  ]),
                ]),
                section('版本与维护工具', [
                  const UpdateTile(
                      icon: Icons.phone_android,
                      title: '应用版本',
                      component: UpdateComponent.app),
                  ListTile(
                      leading: const Icon(Icons.archive_outlined),
                      title: const Text('导出日志'),
                      onTap: () async {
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
                      }),
                  ListTile(
                      leading: const Icon(Icons.restart_alt),
                      title: const Text('重置程序'),
                      subtitle: const Text('重置 UID 并删除全部隧道配置和偏好设置'),
                      enabled: !c.coreRunning && !c.coreRunner.busy,
                      onTap: () async {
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
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: const Text('确认重置'))
                                    ]));
                        if (reset == true &&
                            context.mounted &&
                            !c.coreRunning) {
                          await c.resetApp(context);
                          await AndroidCoreService.clearBackground();
                        }
                      }),
                ]),
                section('工具箱', [
                  ListTile(
                      leading: const Icon(Icons.dns_outlined),
                      title: const Text('服务器状态查询'),
                      subtitle: const Text('输入 IP 和端口，检测延迟与 Minecraft 在线人数'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => const ServerStatusPage()))),
                ]),
                section('鸣谢与赞助', [
                  const _Sponsors(),
                  TextButton(
                      onPressed: () =>
                          openLink(context, 'https://afdian.com/@guailoudou'),
                      child: const Text('爱发电支持')),
                ]),
                section('开源致谢', [
                  for (final project in const [
                    ('OpenP2P', 'https://github.com/openp2p-cn/openp2p'),
                    ('WireGuard', 'https://www.wireguard.com/'),
                    ('Flutter', 'https://flutter.dev/')
                  ])
                    ListTile(
                        title: Text(project.$1),
                        trailing: const Icon(Icons.open_in_new, size: 18),
                        onTap: () => openLink(context, project.$2))
                ]),
              ]
            ]));
  }
}

class _Sponsors extends StatefulWidget {
  const _Sponsors();
  @override
  State<_Sponsors> createState() => _SponsorsState();
}

class _SponsorsState extends State<_Sponsors> {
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
  Widget build(BuildContext context) => FutureBuilder(
      future: future,
      builder: (context, snapshot) {
        final amounts = snapshot.data ?? {};
        return Column(children: [
          ListTile(
              title:
                  Text(snapshot.hasError ? '名单加载失败' : '共 ${amounts.length} 位'),
              trailing: IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: '刷新赞助名单',
                  onPressed: () => setState(() => future = load()))),
          if (snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator(),
          if (amounts.isNotEmpty)
            SizedBox(
                height: 180,
                child: ListView(children: [
                  for (final e in amounts.entries)
                    ListTile(
                        dense: true,
                        title: Text(e.key),
                        trailing: e.value > 0
                            ? Text('¥${e.value.toStringAsFixed(2)}')
                            : null)
                ])),
        ]);
      });
}
