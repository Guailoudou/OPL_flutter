import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/android_core_service.dart';
import '../core/platform_paths.dart';
import '../core/platform_support.dart';

/// 跨平台壁纸图片选择与清理服务（Android 走原生通道，Windows/macOS/Linux 走系统文件选择器）。
class WallpaperPickerService {
  static Future<String?> pickWallpaper() async {
    if (PlatformSupport.isWeb) {
      throw UnsupportedError('Web 端暂不支持本地背景图片');
    }
    if (PlatformSupport.isAndroid) {
      return AndroidCoreService.chooseBackground();
    }

    String? selectedPath;
    if (PlatformSupport.isWindows) {
      selectedPath = await _pickOnWindows();
    } else if (PlatformSupport.isMacOS) {
      selectedPath = await _pickOnMacOS();
    } else if (PlatformSupport.isLinux) {
      selectedPath = await _pickOnLinux();
    } else {
      throw UnsupportedError('当前平台不支持选择本地图片');
    }

    if (selectedPath == null || selectedPath.isEmpty) {
      return null;
    }

    final src = File(selectedPath);
    if (!await src.exists()) {
      throw const FileSystemException('所选图片不存在');
    }

    final dir = await PlatformPaths.configDir();
    await _cleanupOldWallpapers(dir);

    final ext = p.extension(selectedPath).toLowerCase();
    final safeExt =
        const {'.png', '.jpg', '.jpeg', '.webp', '.bmp', '.gif'}.contains(ext)
            ? ext
            : '.png';
    final dest = File(p.join(
      dir.path,
      'wallpaper_${DateTime.now().millisecondsSinceEpoch}$safeExt',
    ));
    await src.copy(dest.path);
    return dest.path;
  }

  static Future<void> clearWallpaper() async {
    if (PlatformSupport.isWeb) return;
    if (PlatformSupport.isAndroid) {
      await AndroidCoreService.clearBackground();
      return;
    }
    final dir = await PlatformPaths.configDir();
    await _cleanupOldWallpapers(dir);
  }

  static Future<void> _cleanupOldWallpapers(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is File && p.basename(entity.path).startsWith('wallpaper_')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  static Future<String?> _pickOnWindows() async {
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.OpenFileDialog
$dlg.Title = '选择背景图片'
$dlg.Filter = '图片文件 (*.png;*.jpg;*.jpeg;*.webp;*.bmp)|*.png;*.jpg;*.jpeg;*.webp;*.bmp|所有文件 (*.*)|*.*'
$dlg.Multiselect = $false
if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write($dlg.FileName)
}
''';
    final res = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-Command', script],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) {
      throw StateError('打开文件选择器失败: ${res.stderr}');
    }
    final path = (res.stdout as String).trim();
    return path.isEmpty ? null : path;
  }

  static Future<String?> _pickOnMacOS() async {
    final res = await Process.run(
      'osascript',
      [
        '-e',
        'POSIX path of (choose file of type {"public.image"} with prompt "选择背景图片")'
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) return null;
    final path = (res.stdout as String).trim();
    return path.isEmpty ? null : path;
  }

  static Future<String?> _pickOnLinux() async {
    final res = await Process.run(
      'zenity',
      [
        '--file-selection',
        '--title=选择背景图片',
        '--file-filter=Images | *.png *.jpg *.jpeg *.webp *.bmp',
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) return null;
    final path = (res.stdout as String).trim();
    return path.isEmpty ? null : path;
  }
}
