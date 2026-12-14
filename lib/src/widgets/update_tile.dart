import 'dart:convert';
import '../core/remote_json.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/platform_support.dart';
import '../services/update_service.dart';
import 'update_progress_dialog.dart';

class UpdateTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final UpdateComponent component;

  const UpdateTile({
    super.key,
    required this.icon,
    required this.title,
    required this.component,
  });

  @override
  Widget build(BuildContext context) {
    final updateService = context.watch<UpdateService>();
    final state = updateService.getState(component);
    final installedVersion = updateService.getInstalledVersion(component);
    final latestVersion = updateService.getLatestVersion(component);
    final progress = updateService.getProgress(component);

    final tile = ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(
        installedVersion != null && installedVersion.isNotEmpty
            ? '当前：$installedVersion'
            : '未安装',
      ),
      trailing: _buildTrailing(
          context, updateService, state, latestVersion, progress),
    );
    if (!PlatformSupport.isAndroid || component != UpdateComponent.app) {
      return tile;
    }
    return Column(children: [
      tile,
      ListTile(
          leading: const Icon(Icons.history),
          title: const Text('更新日志'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            final versions = fetchOplFile('json/releases-v1.json', (body) {
              final json = jsonDecode(body) as Map;
              if (json['schemaVersion'] != 1) throw const FormatException();
              return (json['versions'] as List)
                  .whereType<String>()
                  .where((v) => RegExp(r'^\d+\.\d+\.\d+$').hasMatch(v))
                  .toList();
            });
            showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                        title: const Text('更新日志'),
                        scrollable: true,
                        content: SizedBox(
                            width: 520,
                            child: FutureBuilder(
                                future: versions,
                                builder: (_, snapshot) => Column(children: [
                                      if (snapshot.connectionState ==
                                          ConnectionState.waiting)
                                        const LinearProgressIndicator(),
                                      if (snapshot.hasError)
                                        const Text('历史版本列表获取失败'),
                                      for (final version in {
                                        latestVersion,
                                        installedVersion,
                                        ...?snapshot.data
                                      }.whereType<String>())
                                        ExpansionTile(
                                            title: Text('v$version'),
                                            subtitle:
                                                version == installedVersion
                                                    ? const Text('当前版本')
                                                    : null,
                                            children: [
                                              _Notes(
                                                  version: version,
                                                  service: updateService)
                                            ]),
                                    ]))),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('关闭'))
                        ]));
          }),
    ]);
  }

  Widget _buildTrailing(
    BuildContext context,
    UpdateService service,
    UpdateState state,
    String? latestVersion,
    double progress,
  ) {
    switch (state) {
      case UpdateState.checking:
        return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        );

      case UpdateState.downloading:
      case UpdateState.extracting:
        return Text(
          '${(progress * 100).toStringAsFixed(0)}%',
          style: const TextStyle(fontSize: 12),
        );

      case UpdateState.updateAvailable:
        return FilledButton(
          onPressed: () => _startDownload(context, service),
          child: Text(latestVersion != null ? '更新到 $latestVersion' : '更新'),
        );

      case UpdateState.upToDate:
        return const Text(
          '已是最新',
          style: TextStyle(color: Colors.green, fontSize: 12),
        );

      case UpdateState.installReady:
        return TextButton(
          onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                    title: const Text('更新已准备'),
                    content: SelectableText(service.appInstallPath == null
                        ? '请在系统安装器中完成安装。'
                        : '请退出当前应用，从以下目录启动新版本：\n${service.appInstallPath}'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('关闭'))
                    ],
                  )),
          child: const Text('查看安装位置'),
        );

      case UpdateState.error:
        return TextButton(
          onPressed: () => _startDownload(context, service),
          child: const Text('重试'),
        );

      case UpdateState.idle:
        if (!service.supports(component)) return const Text('当前平台不支持在线安装');
        final installedVersion = service.getInstalledVersion(component);
        if (installedVersion == null || installedVersion.isEmpty) {
          return FilledButton(
            onPressed: () => _startDownload(context, service),
            child: const Text('安装'),
          );
        }
        return TextButton(
          onPressed: () => _checkUpdate(context, service),
          child: const Text('检查更新'),
        );
    }
  }

  Future<void> _startDownload(
      BuildContext context, UpdateService service) async {
    final title = component == UpdateComponent.app
        ? '下载应用更新'
        : component == UpdateComponent.core
            ? '下载核心'
            : '下载 EasyTier';

    await UpdateProgressDialog.show(
      context: context,
      title: title,
      downloadTask: (onProgress) =>
          service.downloadAndInstall(component, onProgress: onProgress),
    );
  }

  Future<void> _checkUpdate(BuildContext context, UpdateService service) async {
    await service.checkAllUpdates();
  }
}

class _Notes extends StatefulWidget {
  const _Notes({required this.version, required this.service});
  final String version;
  final UpdateService service;
  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  late final notes = widget.service.releaseNotes(widget.version);
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: notes,
      builder: (_, snapshot) => snapshot.hasError
          ? const Text('无法获取更新日志')
          : snapshot.hasData
              ? SelectableText(snapshot.data!)
              : const LinearProgressIndicator());
}
