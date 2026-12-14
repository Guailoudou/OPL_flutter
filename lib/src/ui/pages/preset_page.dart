import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/uid.dart';
import '../../core/preset_models.dart';
import '../../core/preset_service.dart';
import '../../state/app_controller.dart';

class PresetPage extends StatefulWidget {
  const PresetPage({super.key});

  @override
  State<PresetPage> createState() => _PresetPageState();
}

class _PresetPageState extends State<PresetPage> {
  final _service = PresetService();
  List<PresetTunnel>? _presets;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPresets();
  }

  Future<void> _loadPresets() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final response = await _service.fetchPresets();
    if (!mounted) return;
    if (response == null) {
      setState(() {
        _loading = false;
        _error = '无法获取预设列表';
      });
    } else {
      setState(() {
        _loading = false;
        _presets = response.presets;
      });
    }
  }

  Future<void> _addPresetAsTunnel(PresetTunnel preset) async {
    final controller = context.read<AppController>();
    final cfg = controller.config;
    if (cfg == null) return;

    final conflicts = cfg.apps.where(preset.conflictsWith).map((app) =>
        '${app.appName} (${app.protocol.toUpperCase()}:${app.srcPort})');
    final form = GlobalKey<FormState>();
    var peer = '';
    final uid = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('添加预设：${preset.name}'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (preset.note.isNotEmpty) ...[
                  Text(preset.note, style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: 12),
                ],
                if (conflicts.isNotEmpty)
                  Text('将停用占用相同端口的隧道：${conflicts.join('、')}'),
                const SizedBox(height: 12),
                TextFormField(
                  onChanged: (value) => peer = value.trim(),
                  validator: (value) =>
                      Uid.peerError(value?.trim() ?? '', cfg.network.node),
                  decoration: const InputDecoration(
                    labelText: '房主 UID',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, peer);
            },
            child: const Text('添加并启用'),
          ),
        ],
      ),
    );

    if (uid == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (controller.coreRunning || controller.config != cfg) {
      messenger.showSnackBar(const SnackBar(content: Text('配置已变更，请重新添加')));
      return;
    }
    setState(() => _loading = true);
    try {
      await controller.saveConfig(preset.applyTo(cfg, uid));
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      messenger.showSnackBar(const SnackBar(content: Text('预设保存失败，请重试')));
      return;
    }
    if (!mounted) return;
    final action = controller.coreRunning ? '重启' : '启动';
    messenger.showSnackBar(SnackBar(
        content: Text('已添加 ${preset.tunnel.length} 个隧道，$action核心后生效')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('从游戏预设添加'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _loadPresets,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.orange),
            const SizedBox(height: 12),
            Text(_error!),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadPresets, child: const Text('重试')),
          ],
        ),
      );
    }
    final presets = _presets ?? [];
    if (presets.isEmpty) {
      return const Center(child: Text('暂无预设'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: presets.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final preset = presets[i];
        final tunnelSummary = preset.tunnel
            .map((t) => '${t.type.toUpperCase()} 本地 ${t.cport} → 房主 ${t.sport}')
            .join('\n');
        return Card(
          child: ListTile(
            leading: const Icon(Icons.tune),
            title: Text(preset.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (preset.note.isNotEmpty)
                  Text(
                    preset.note,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 4),
                Text(
                  tunnelSummary,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                ),
              ],
            ),
            isThreeLine: preset.note.isNotEmpty,
            trailing: FilledButton.tonal(
              onPressed: () => _addPresetAsTunnel(preset),
              child: const Text('添加'),
            ),
          ),
        );
      },
    );
  }
}
