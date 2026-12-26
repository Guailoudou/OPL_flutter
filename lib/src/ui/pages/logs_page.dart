import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as p;

import '../../core/platform_support.dart';
import '../../state/log_store.dart';
import '../../services/log_export_service.dart';

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  final ScrollController _scrollController = ScrollController();
  bool _autoScroll = true;
  LogStore? _logs;

  @override
  void initState() {
    super.initState();
    // 监听日志更新
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final logs = _logs = Provider.of<LogStore>(context, listen: false);
      logs.addListener(_onLogsChanged);
    });
  }

  @override
  void dispose() {
    _logs?.removeListener(_onLogsChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onLogsChanged() {
    if (_autoScroll && _scrollController.hasClients) {
      // 延迟一点确保 UI 已经更新
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Future<void> _exportLogs() async {
    try {
      final service = LogExportService();
      final path = await service.exportLogs();
      if (!mounted) return;
      if (path == null) throw StateError('No logs available');
      if (PlatformSupport.isMobile) {
        await service.shareLogs(path);
      } else {
        await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
                  title: const Text('日志已导出'),
                  content: SelectableText(path),
                  actions: [
                    TextButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _openFileManager(path);
                        },
                        child: const Text('打开文件夹'))
                  ],
                ));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导出失败： $error')));
    }
  }

  Future<void> _openFileManager(String path) async {
    try {
      if (PlatformSupport.isWindows) {
        // 对于Windows，使用/select参数选择文件
        await Process.run('explorer.exe', ['/select,', path]);
      } else if (PlatformSupport.isMacOS) {
        // 对于MacOS，打开包含文件的文件夹
        final dirPath = p.dirname(path);
        await Process.run('open', [dirPath]);
      } else if (PlatformSupport.isLinux) {
        // 对于Linux，打开包含文件的文件夹
        final dirPath = p.dirname(path);
        await Process.run('xdg-open', [dirPath]);
      }
    } catch (e) {
      debugPrint('打开文件管理器失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final logs = context.watch<LogStore>();
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 680;

    final controls = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('自动滚动', style: TextStyle(fontSize: 13)),
            const SizedBox(width: 4),
            Switch(
              value: _autoScroll,
              onChanged: (v) {
                setState(() => _autoScroll = v);
                if (_autoScroll && _scrollController.hasClients) {
                  _scrollController.animateTo(
                    _scrollController.position.maxScrollExtent,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                  );
                }
              },
            ),
          ],
        ),
        OutlinedButton.icon(
          onPressed: logs.lines.isEmpty
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(
                      text: LogExportService.redact(logs.lines.join('\n'))));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制日志')));
                  }
                },
          icon: const Icon(Icons.copy_outlined, size: 15),
          label: const Text('复制日志'),
        ),
        if (!PlatformSupport.isWeb)
          OutlinedButton.icon(
            onPressed: _exportLogs,
            icon: const Icon(Icons.ios_share, size: 15),
            label: const Text('导出日志'),
          ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: EdgeInsets.fromLTRB(
            wide ? 18 : 12, wide ? 6 : 12, wide ? 18 : 12, 12),
        child: Column(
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
                        const Text('运行日志',
                            style: TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          '实时显示主程序、OpenP2P 与 EasyTier 的运行输出',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  controls,
                ],
              )
            else ...[
              const Text('运行日志',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                '实时显示主程序、OpenP2P 与 EasyTier 的运行输出',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 8),
              controls,
            ],
            const SizedBox(height: 12),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: logs.lines.isEmpty
                      ? Center(
                          child: Text(
                            '暂无日志',
                            style: TextStyle(
                              color: scheme.onSurface.withValues(alpha: 0.50),
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          itemCount: logs.lines.length,
                          itemBuilder: (_, i) => SelectableText(
                            logs.lines[i],
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              height: 1.45,
                              color: scheme.onSurface.withValues(alpha: 0.88),
                            ),
                          ),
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
