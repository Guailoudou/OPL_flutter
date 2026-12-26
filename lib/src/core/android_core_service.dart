import 'platform_support.dart';
import 'package:flutter/services.dart';

import '../utils/logger.dart';

class AndroidCoreService {
  static const MethodChannel _channel =
      MethodChannel('com.example.opl_config_manager/core');

  static Future<String?> chooseBackground() =>
      _channel.invokeMethod<String>('chooseBackground');
  static Future<void> clearBackground() =>
      _channel.invokeMethod<void>('clearBackground');
  static Future<int?> detectPort() => _channel.invokeMethod<int>('detectPort');
  static Future<String?> traffic() => _channel.invokeMethod<String>('traffic');
  static Future<void> announce(int port) =>
      _channel.invokeMethod<void>('lanPort', {'port': port});

  static Future<bool> startCore({
    String? wireguard,
    required String baseDir,
    required String token,
    required int shareBandwidth,
    required int logLevel,
    String coreType = 'openp2p',
    String? configPath,
  }) async {
    if (!PlatformSupport.isAndroid) {
      return false;
    }

    try {
      final result = await _channel.invokeMethod<bool>('startCore', {
        if (wireguard != null) 'wireguard': wireguard,
        'baseDir': baseDir,
        'token': token,
        'shareBandwidth': shareBandwidth,
        'logLevel': logLevel,
        'coreType': coreType,
        if (configPath != null) 'configPath': configPath,
      });
      return result ?? false;
    } catch (e) {
      L.e('Failed to start core on Android', tag: 'android', error: e);
      return false;
    }
  }

  static Future<bool> stopCore() async {
    if (!PlatformSupport.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('stopCore');
      return result ?? false;
    } catch (e) {
      L.e('Failed to stop core on Android', tag: 'android', error: e);
      return false;
    }
  }

  static Future<bool> isCoreRunning() async =>
      await _channel.invokeMethod<bool>('isCoreRunning') ?? false;

  static Future<bool> installApk(String apkPath) async {
    if (!PlatformSupport.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'installApk',
        {'apkPath': apkPath},
      );
      return result ?? false;
    } catch (e) {
      L.e('Failed to open Android package installer', tag: 'android', error: e);
      rethrow;
    }
  }
}
