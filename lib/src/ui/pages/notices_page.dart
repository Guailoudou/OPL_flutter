import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/notice_service.dart';
import '../../core/platform_support.dart';
import '../../state/app_controller.dart';
import '../../utils/logger.dart';

class NoticesPage extends StatefulWidget {
  const NoticesPage({super.key});

  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  bool _hasCheckedNewNotice = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 检查新公告（使用预加载的数据）
    if (!PlatformSupport.isAndroid && !_hasCheckedNewNotice) {
      final controller = Provider.of<AppController>(context, listen: false);
      if (controller.noticesLoaded) {
        _hasCheckedNewNotice = true;
        // 使用 addPostFrameCallback 确保在 build 完成后显示弹窗
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _checkAndShowLatestNotice(controller);
        });
      }
    }
  }

  Future<void> _checkAndShowLatestNotice(AppController controller) async {
    if (!controller.noticesLoaded || controller.cachedNotices.isEmpty) return;

    final settingsStore = controller.settingsStore;
    final settings = controller.settings;

    // 获取最新公告（已排序）
    final latestNotice = controller.cachedNotices.first;
    final lastTime = settings.lastNoticeTime;

    L.d('checking latest notice: ${latestNotice.time}', tag: 'notices');
    L.d('last stored time: $lastTime', tag: 'notices');

    // 比较最新公告时间和存储的时间
    bool hasNew = false;
    if (lastTime == null || lastTime.isEmpty) {
      hasNew = true;
    } else {
      try {
        final latestTime =
            DateTime.parse(latestNotice.time.replaceAll(' ', 'T'));
        final storedTime = DateTime.parse(lastTime.replaceAll(' ', 'T'));
        hasNew = latestTime.isAfter(storedTime);
      } catch (_) {
        // 如果解析失败，使用字符串比较兜底
        hasNew = latestNotice.time.compareTo(lastTime) > 0;
      }
    }

    if (hasNew) {
      L.i('showing new notice dialog', tag: 'notices');
      _showNoticeDialog(latestNotice);

      // 更新存储的时间为最新公告的时间
      final updatedSettings =
          settings.copyWith(lastNoticeTime: latestNotice.time);
      controller.settings = updatedSettings;
      await settingsStore.save(updatedSettings);
      L.d('saved lastNoticeTime: ${latestNotice.time}', tag: 'notices');
    } else {
      L.d('no new notices', tag: 'notices');
    }
  }

  void _showNoticeDialog(Notice notice) {
    showDialog<void>(
      context: context,
      barrierDismissible: false, // 防止点击外部关闭
      builder: (_) => AlertDialog(
        title: Text(notice.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(notice.content),
              const SizedBox(height: 16),
              Text(
                notice.time,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadNotices(AppController controller) async {
    // 从 AppController 刷新公告数据
    await controller.refreshNotices();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppController>(
      builder: (context, controller, _) {
        final notices = controller.cachedNotices;
        final isLoading = !controller.noticesLoaded;

        final scheme = Theme.of(context).colorScheme;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final wide = MediaQuery.sizeOf(context).width >= 680;

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Padding(
            padding: EdgeInsets.fromLTRB(
                wide ? 18 : 12, wide ? 6 : 12, wide ? 18 : 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('公告',
                              style: TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          Text(
                            '版本动态、节点维护与重要通知',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurface.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _loadNotices(controller),
                      icon: const Icon(Icons.refresh, size: 15),
                      label: const Text('刷新'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : notices.isEmpty
                          ? Center(
                              child: Text(
                                controller.noticeError
                                    ? '公告获取失败，请刷新重试'
                                    : '暂无公告',
                                style: TextStyle(
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.56),
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: notices.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, i) {
                                final notice = notices[i];
                                return Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                notice.title,
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                color: dark
                                                    ? Colors.white
                                                        .withValues(alpha: 0.06)
                                                    : Colors.black.withValues(
                                                        alpha: 0.045),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                notice.time,
                                                style: TextStyle(
                                                  fontFamily: 'monospace',
                                                  fontSize: 11.5,
                                                  color: scheme.onSurface
                                                      .withValues(alpha: 0.65),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                              vertical: 12),
                                          child: Divider(height: 1),
                                        ),
                                        SelectableText(
                                          notice.content,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            height: 1.6,
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.88),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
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
