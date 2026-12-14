import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/android_core_service.dart';
import '../core/ohos_core_service.dart';
import '../core/config_models.dart';
import '../core/config_store.dart';
import '../core/platform_paths.dart';
import '../core/platform_support.dart';
import 'log_store.dart';
import 'openp2p_status.dart';

class CoreRunner {
  CoreRunner({
    required this.logs,
    required this.onCoreVersionChanged,
    this.onStateChanged,
  });

  final LogStore logs;
  final void Function(String version) onCoreVersionChanged;
  final void Function()? onStateChanged;
  OpenP2pStatus status = OpenP2pStatus();
  bool _stopping = false;
  bool get busy => _androidStarting || _desktopStarting || _stopping;
  int _generation = 0;
  int? virtualId;
  AppTunnel? _lanTunnel;
  int _lastPort = 0;

  void _output(String line) {
    if (_disposed) return;
    logs.add(line);
    if (!status.update(line)) return;
    final tunnel = _lanTunnel;
    if (tunnel != null) {
      final port = status.connected(tunnel) ? tunnel.srcPort : 0;
      if (port != _lastPort) {
        _lastPort = port;
        unawaited(AndroidCoreService.announce(port).catchError((Object _) {
          logs.add('局域网发现不可用');
        }));
      }
    }
    onStateChanged?.call();
  }

  Process? _process;
  StreamSubscription<String>? _outSub;
  StreamSubscription<String>? _errSub;
  bool _desktopStarting = false;
  bool _androidRunning = false;
  bool _androidStarting = false;
  Timer? _androidLogTimer;
  File? _androidLogFile;
  int _androidLogOffset = 0;
  bool _readingAndroidLog = false;
  Timer? _statusTimer;
  bool _checkingStatus = false;
  bool _disposed = false;
  final List<int> _partialLine = [];

  Future<void> initialize() async {
    if (!PlatformSupport.isAndroidLike) return;
    await _refreshMobileStatus();
    _statusTimer = Timer.periodic(
        const Duration(seconds: 3), (_) => unawaited(_refreshMobileStatus()));
  }

  Future<void> _refreshMobileStatus() async {
    if (_disposed || busy || _checkingStatus) return;
    final generation = _generation;
    _checkingStatus = true;
    try {
      bool running;
      if (PlatformSupport.isOhos) {
        final raw = await OhosCoreService.getCoreStatus();
        final status = raw == null
            ? <String, dynamic>{}
            : jsonDecode(raw) as Map<String, dynamic>;
        final timestamp = (status['timestamp'] as num?)?.toInt() ?? 0;
        running = status['coreAlive'] == true &&
            DateTime.now().millisecondsSinceEpoch - timestamp < 40000;
      } else {
        running = await AndroidCoreService.isCoreRunning();
      }
      if (_disposed ||
          busy ||
          generation != _generation ||
          running == _androidRunning) {
        return;
      }
      if (running && PlatformSupport.isAndroid) {
        final sample = await AndroidCoreService.traffic();
        if (_disposed || generation != _generation) return;
        final id = int.tryParse(sample?.split(' ').first ?? '');
        virtualId = id != null && id >= 1 && id <= 20 ? id : null;
      }
      _androidRunning = running;
      if (!running) {
        virtualId = null;
        _lanTunnel = null;
      }
      if (running) {
        final dir = await PlatformPaths.configDir();
        if (_disposed || generation != _generation) return;
        await _startAndroidLogReader(
            virtualId == null ? dir.path : p.join(dir.path, 'virtual'),
            restore: true);
      } else {
        await _stopAndroidLogReader();
        status = OpenP2pStatus();
      }
      if (!_disposed) onStateChanged?.call();
    } catch (error) {
      logs.add('[core] Failed to refresh native status: $error');
    } finally {
      _checkingStatus = false;
    }
  }

  bool get isRunning =>
      _desktopStarting ||
      _androidRunning ||
      _androidStarting ||
      _process != null;

  Future<void> start(ConfigRoot config,
      {String? wireguard, int? address}) async {
    if (_disposed || busy || isRunning) return;
    _generation++;
    status = OpenP2pStatus();
    if (PlatformSupport.isAndroidLike) {
      virtualId = null;
      final tcp = config.apps
          .where((t) => t.enabled == 1 && t.protocol.toLowerCase() == 'tcp');
      _lanTunnel =
          PlatformSupport.isAndroid && tcp.length == 1 ? tcp.first : null;
      _lastPort = 0;
      await _startMobileCore(config, wireguard, address);
      return;
    }
    if (!PlatformPaths.isDesktop) {
      throw UnsupportedError('当前平台仅支持界面与配置');
    }
    if (_process != null) return;

    _desktopStarting = true;
    onStateChanged?.call();
    try {
      await _startDesktopCore();
    } finally {
      _desktopStarting = false;
      if (!_disposed) onStateChanged?.call();
    }
  }

  Future<void> _startDesktopCore() async {
    final core = await PlatformPaths.coreFile();
    if (!await core.exists()) {
      throw StateError('核心文件不存在：${core.path}');
    }

    final workDir = (await PlatformPaths.configDir()).path;
    logs.add('[core] starting: ${core.path}');

    final process =
        await Process.start(core.path, const [], workingDirectory: workDir);
    _process = process;
    _outSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (identical(_process, process)) _output(line);
    });
    _errSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (identical(_process, process)) _output('[stderr] $line');
    });
    unawaited(process.exitCode.then((code) {
      logs.add('[core] exited with code: $code');
      if (identical(_process, process)) _cleanup();
    }));
  }

  Future<void> _startMobileCore(
      ConfigRoot config, String? wireguard, int? address) async {
    if (!PlatformSupport.isAndroidLike) return;
    if (_androidStarting || _androidRunning) return;

    _androidStarting = true;
    onStateChanged?.call();
    final platformName = PlatformSupport.isOhos ? 'ohos' : 'android';
    try {
      final dir = await PlatformPaths.configDir();
      final dirPath =
          wireguard == null ? dir.path : p.join(dir.path, 'virtual');
      if (wireguard != null) {
        await ConfigStore(
                fileProvider: () async => File(p.join(dirPath, 'config.json')))
            .save(config);
      }
      // The OHOS VPN extension and the Flutter UI share this app sandbox. The
      // native core writes its log to the same directory that the reader polls.
      await Directory(p.join(dirPath, 'log')).create(recursive: true);
      logs.add('[core] starting $platformName core at: $dirPath');
      await _startAndroidLogReader(dirPath);

      final success = PlatformSupport.isOhos
          ? await OhosCoreService.startCore(
              baseDir: dirPath,
              token: config.network.token.toString(),
              shareBandwidth: config.network.shareBandwidth,
              logLevel: config.logLevel,
            )
          : await AndroidCoreService.startCore(
              wireguard: wireguard,
              baseDir: dirPath,
              token: config.network.token.toString(),
              shareBandwidth: config.network.shareBandwidth,
              logLevel: config.logLevel,
            );
      if (success) {
        virtualId = address;
        _androidRunning = true;
        logs.add('[core] $platformName core started via MethodChannel');
      } else {
        _androidRunning = false;
        logs.add('[core] failed to start $platformName core');
        throw StateError('系统未能启动 OpenP2P 核心');
      }
    } catch (e) {
      logs.add('[core] $platformName start error: $e');
      await _stopAndroidLogReader();
      rethrow;
    } finally {
      _androidStarting = false;
      if (!_androidRunning) status = OpenP2pStatus();
      if (!_disposed) onStateChanged?.call();
    }
  }

  Future<void> stop() async {
    if (_androidStarting || _desktopStarting) {
      throw StateError('Core is still starting');
    }
    if (PlatformSupport.isAndroidLike) {
      if (_stopping) return;
      _generation++;
      _stopping = true;
      onStateChanged?.call();
      try {
        final success = PlatformSupport.isOhos
            ? await OhosCoreService.stopCore()
            : await AndroidCoreService.stopCore();
        if (!success) throw StateError('Failed to stop native core');
        if (PlatformSupport.isAndroid) {
          for (var i = 0;
              i < 30 && await AndroidCoreService.isCoreRunning();
              i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          if (await AndroidCoreService.isCoreRunning()) {
            throw StateError('服务正在退出，请稍后重试');
          }
        }
        virtualId = null;
        _lanTunnel = null;
        _androidRunning = false;
        await _stopAndroidLogReader();
        status = OpenP2pStatus();
      } finally {
        _stopping = false;
        if (!_disposed) onStateChanged?.call();
      }
      return;
    }
    final process = _process;
    if (process == null) return;
    if (PlatformSupport.isWindows) {
      final result =
          await Process.run('taskkill', ['/F', '/T', '/PID', '${process.pid}']);
      if (result.exitCode != 0 && identical(_process, process)) {
        throw StateError('Failed to stop core: ${result.stderr}');
      }
    } else {
      process.kill(ProcessSignal.sigterm);
    }
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode.timeout(const Duration(seconds: 5));
    }
    if (identical(_process, process)) _cleanup();
  }

  void _cleanup() {
    status = OpenP2pStatus();
    _process = null;
    unawaited(_outSub?.cancel());
    unawaited(_errSub?.cancel());
    _outSub = null;
    _errSub = null;
    if (!_disposed) onStateChanged?.call();
  }

  Future<void> _startAndroidLogReader(String baseDir,
      {bool restore = false}) async {
    final generation = _generation;
    await _stopAndroidLogReader();
    final file = File(p.join(baseDir, 'log', 'openp2p.log'));
    var offset = 0;
    try {
      if (await file.exists()) offset = await file.length();
      if (restore && offset > 0) {
        // Restore a live service without publishing its old log lines again.
        final start = offset > 262144 ? offset - 262144 : 0;
        final lines = await file
            .openRead(start, offset)
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .toList();
        if (_disposed || generation != _generation) return;
        final marker = lines.lastIndexWhere(
            (line) => line.toLowerCase().contains('autorunapp start'));
        if (marker >= 0) {
          for (final line in lines.skip(marker)) {
            status.update(line);
          }
        }
      }
    } on FileSystemException {
      // Rotation can race with attachment; the next tick retries.
    }
    if (_disposed || generation != _generation) return;
    _androidLogFile = file;
    _androidLogOffset = offset;
    _androidLogTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_readAndroidLog()),
    );
  }

  Future<void> _readAndroidLog() async {
    if (_readingAndroidLog || _androidLogFile == null) return;
    _readingAndroidLog = true;
    try {
      final file = _androidLogFile!;
      if (!await file.exists()) return;
      final length = await file.length();
      if (!identical(file, _androidLogFile) || _disposed) return;
      if (length < _androidLogOffset) {
        _androidLogOffset = 0;
        _partialLine.clear();
      }
      if (length == _androidLogOffset) return;
      final reader = await file.open();
      late List<int> newBytes;
      try {
        await reader.setPosition(_androidLogOffset);
        final count = length - _androidLogOffset;
        newBytes = await reader.read(count > 256 * 1024 ? 256 * 1024 : count);
      } finally {
        await reader.close();
      }
      if (!identical(file, _androidLogFile) || _disposed) return;
      _androidLogOffset += newBytes.length;
      _partialLine.addAll(newBytes);
      var start = 0;
      for (var i = 0; i < _partialLine.length; i++) {
        if (_partialLine[i] != 10) continue;
        final line = utf8
            .decode(_partialLine.sublist(start, i), allowMalformed: true)
            .trimRight();
        if (line.isNotEmpty) _output('[core/native] $line');
        start = i + 1;
      }
      _partialLine.removeRange(0, start);
      if (_partialLine.length > 256 * 1024) _partialLine.clear();
    } catch (_) {
      // Core log may be rotated while it is being read; retry on next tick.
    } finally {
      _readingAndroidLog = false;
    }
  }

  Future<void> _stopAndroidLogReader() async {
    _androidLogTimer?.cancel();
    _androidLogTimer = null;
    await _readAndroidLog();
    _androidLogFile = null;
    _androidLogOffset = 0;
    _partialLine.clear();
  }

  void dispose() {
    _disposed = true;
    _statusTimer?.cancel();
    _androidLogTimer?.cancel();
    _androidLogTimer = null;
    _androidLogFile = null;
    unawaited(_outSub?.cancel());
    unawaited(_errSub?.cancel());
  }
}
