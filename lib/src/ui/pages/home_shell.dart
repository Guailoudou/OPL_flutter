import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/platform_support.dart';
import '../../state/app_controller.dart';
import 'opl_shell.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.booting, required this.bootError});

  final bool booting;
  final String? bootError;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  bool _hasCheckedNotices = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!PlatformSupport.isAndroid &&
        !_hasCheckedNotices &&
        !widget.booting &&
        widget.bootError == null) {
      _hasCheckedNotices = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkNotices();
      });
    }
  }

  Future<void> _checkNotices() async {
    final controller = Provider.of<AppController>(context, listen: false);
    await controller.checkNotices();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.booting) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (widget.bootError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('启动失败')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SelectableText(widget.bootError!),
        ),
      );
    }

    return const OplShell();
  }
}
