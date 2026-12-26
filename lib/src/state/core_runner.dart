import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/android_core_service.dart';
import '../core/fastp2p_support.dart';
import '../core/ohos_core_service.dart';
import '../core/config_models.dart';
import '../core/config_store.dart';
import '../core/platform_paths.dart';
import '../core/platform_support.dart';
import '../services/mc_slp_service.dart';
import 'log_store.dart';
import 'openp2p_status.dart';

class CoreRunner {
  CoreRunner({
    required this.logs,
    required this.onCoreVersionChanged,
    this.onStateChanged,
    this.onTelemetryConnected,
    this.onTelemetryPeerOffline,
  });

  final LogStore logs;
  final void Function(String version) onCoreVersionChanged;
  final void Function()? onStateChanged;
  final void Function(String connectMode, bool isTunnelEvent)? onTelemetryConnected;
  final void Function()? onTelemetryPeerOffline;
  OpenP2pStatus status = OpenP2pStatus();
  bool _stopping = false;
  bool get busy => _androidStarting || _desktopStarting || _stopping;
  int _generation = 0;
  int? virtualId;
  bool _activeCoreIsFastP2p = false;
  bool get activeCoreIsFastP2p => _activeCoreIsFastP2p;
  List<AppTunnel> _activeTunnels = const [];
  final Set<int> _connectedTcpPorts = <int>{};
  final Map<int, McServerStatusResult> _mcStatuses = <int, McServerStatusResult>{};
  late final McLanBroadcaster _mcLan = McLanBroadcaster(
    onLog: logs.add,
    onStatusChanged: (port, info) {
      if (info == null) {
        _mcStatuses.remove(port);
      } else {
        _mcStatuses[port] = info;
      }
      if (!_disposed) onStateChanged?.call();
    },
  );

  McServerStatusResult? mcStatusFor(AppTunnel tunnel) {
    if (tunnel.enabled != 1 || tunnel.protocol.toLowerCase() != 'tcp') return null;
    if (!status.connected(tunnel)) return null;
    return _mcStatuses[tunnel.srcPort];
  }

  void _syncConnectedTcpTunnels() {
    for (final tunnel in _activeTunnels) {
      if (tunnel.enabled != 1 || tunnel.protocol.toLowerCase() != 'tcp') continue;
      final isConn = status.connected(tunnel);
      if (isConn && _connectedTcpPorts.add(tunnel.srcPort)) {
        final mode = status.connectMode(tunnel) ?? status.lastConnectMode ?? '';
        onTelemetryConnected?.call(mode, true);
        unawaited(_mcLan.registerTcpTunnel(
          tunnel.srcPort,
          tunnel.appName,
          tunnel.dstPort,
        ));
      } else if (!isConn && _connectedTcpPorts.remove(tunnel.srcPort)) {
        _mcLan.unregisterPort(tunnel.srcPort);
      }
    }
  }

  void _output(String line) {
    if (_disposed) return;
    logs.add(line);
    var changed = false;
    if (_activeCoreIsFastP2p) {
      final ev = FastP2pSupport.parseJsonLogLine(line, _activeTunnels);
      if (ev != null) {
        if (ev.onlineChanged == true) {
          changed = status.markOnline() || changed;
          onTelemetryConnected?.call('host', false);
        } else if (ev.onlineChanged == false) {
          changed = status.markOffline(ev.error) || changed;
        }
        if (ev.peerOffline != null) {
          changed = status.markPeerOffline(ev.peerOffline) || changed;
          onTelemetryPeerOffline?.call();
        }
        if (ev.tunnelConnectedKey != null) {
          changed = status.markTunnelConnected(
                ev.tunnelConnectedKey!,
                mode: ev.connectMode,
              ) ||
              changed;
          if (ev.connectMode != null) {
            onTelemetryConnected?.call(ev.connectMode!, true);
          }
        } else if (ev.connectMode != null) {
          status.lastConnectMode = ev.connectMode;
          onTelemetryConnected?.call(ev.connectMode!, true);
          changed = true;
        }
      }
    } else {
      final wasOnline = status.online;
      changed = status.update(line);
      if (!wasOnline && status.online) {
        onTelemetryConnected?.call('host', false);
      }
      final lower = line.toLowerCase();
      if (lower.contains('offline') &&
          !lower.contains('p2pnetwork') &&
          (lower.contains('peer offline') || lower.contains('checkdirecttunnel') || lower.contains('checkrelaytunnel'))) {
        onTelemetryPeerOffline?.call();
      }
      if (lower.contains('buildrelaytunnel') && _connectedTcpPorts.isNotEmpty) {
        onTelemetryConnected?.call('relay', true);
      }
    }
    if (!changed) return;
    _syncConnectedTcpTunnels();
    onStateChanged?.call();
  }

  Process? _process;
  Process? _companionProcess;
  StreamSubscription<String>? _outSub;
  StreamSubscription<String>? _errSub;
  StreamSubscription<String>? _companionOutSub;
  StreamSubscription<String>? _companionErrSub;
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
        _connectedTcpPorts.clear();
        _mcLan.stop();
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

  Future<void> start(
    ConfigRoot config, {
    String? wireguard,
    int? address,
    bool dualCoreHostCompat = false,
  }) async {
    if (_disposed || busy || isRunning) return;
    _generation++;
    status = OpenP2pStatus();
    _connectedTcpPorts.clear();
    _mcStatuses.clear();
    _mcLan.stop();
    _activeTunnels = List<AppTunnel>.from(config.apps);
    _activeCoreIsFastP2p =
        config.network.serverHost.toLowerCase() == FastP2pSupport.serverHost;

    if (PlatformSupport.isAndroidLike) {
      if (_activeCoreIsFastP2p && PlatformSupport.isOhos) {
        _activeCoreIsFastP2p = false;
        throw UnsupportedError('鸿蒙端暂不支持 FastP2P 实验核心，请切换回 OpenP2P 节点。');
      }
      virtualId = null;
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
      if (_activeCoreIsFastP2p) {
        await _startDesktopFastP2pCore(config);
      } else {
        await _startDesktopCore();
        final hasEnabledTunnels = config.apps.any((a) => a.enabled == 1);
        if (dualCoreHostCompat && !hasEnabledTunnels && wireguard == null) {
          unawaited(_startDesktopFastP2pCompanion(config));
        }
      }
    } finally {
      _desktopStarting = false;
      if (!_disposed) onStateChanged?.call();
    }
  }

  Future<void> _startDesktopFastP2pCore(ConfigRoot config) async {
    final exe = await FastP2pSupport.executableFile();
    if (!await exe.exists()) {
      throw StateError('缺少 FastP2P 核心文件：${exe.path}（请先下载放入核心目录）');
    }
    final cfgPath = await FastP2pSupport.convertAndWriteConfig(config);
    final workDir = (await PlatformPaths.configDir()).path;
    final args = FastP2pSupport.buildRunArguments(cfgPath);
    logs.add('[fastp2p] starting: ${exe.path} ${args.join(' ')}');

    final process = await Process.start(exe.path, args, workingDirectory: workDir);
    _process = process;
    _outSub = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      if (identical(_process, process)) _output(line);
    });
    _errSub = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      if (identical(_process, process)) _output(line);
    });
    unawaited(process.exitCode.then((code) {
      logs.add('[fastp2p] exited with code: $code');
      if (identical(_process, process)) _cleanup();
    }));
  }

  Future<void> _startDesktopFastP2pCompanion(ConfigRoot config) async {
    try {
      final exe = await FastP2pSupport.executableFile();
      if (!await exe.exists()) {
        logs.add('[双核兼容] 未检测到 FastP2P 核心（${exe.path}），跳过后台伴随监听');
        return;
      }
      final cfgPath = await FastP2pSupport.convertAndWriteConfig(config, hostOnly: true);
      final workDir = (await PlatformPaths.configDir()).path;
      final args = FastP2pSupport.buildRunArguments(cfgPath);
      final proc = await Process.start(exe.path, args, workingDirectory: workDir);
      _companionProcess = proc;
      logs.add('[双核兼容] 已在后台启动 FastP2P 房主伴随监听（共享本机 UID）');
      _companionOutSub = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        if (line.toLowerCase().contains('gateway authenticated')) {
          logs.add('[双核兼容] FastP2P 房主监听已上线，切换至 FastP2P 的好友可直接连入');
        }
      });
      _companionErrSub = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((_) {});
      unawaited(proc.exitCode.then((_) {
        if (identical(_companionProcess, proc)) {
          _companionProcess = null;
        }
      }));
    } catch (e) {
      logs.add('[双核兼容] 启动 FastP2P 伴随监听失败：$e');
    }
  }

  Future<void> _stopCompanionProcess() async {
    final comp = _companionProcess;
    _companionProcess = null;
    unawaited(_companionOutSub?.cancel());
    unawaited(_companionErrSub?.cancel());
    _companionOutSub = null;
    _companionErrSub = null;
    if (comp == null) return;
    try {
      if (PlatformSupport.isWindows) {
        await Process.run('taskkill', ['/F', '/T', '/PID', '${comp.pid}']);
      } else {
        comp.kill(ProcessSignal.sigterm);
      }
    } catch (_) {}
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

      String? fastP2pCfgPath;
      if (_activeCoreIsFastP2p && PlatformSupport.isAndroid) {
        fastP2pCfgPath = await FastP2pSupport.convertAndWriteConfig(config);
        logs.add('[fastp2p] starting android native core with: $fastP2pCfgPath');
        await _startAndroidLogReader(dirPath, logFileName: 'fastp2p.log');
      } else {
        logs.add('[core] starting $platformName core at: $dirPath');
        await _startAndroidLogReader(dirPath);
      }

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
              token: _activeCoreIsFastP2p
                  ? FastP2pSupport.defaultToken.toString()
                  : config.network.token.toString(),
              shareBandwidth: config.network.shareBandwidth,
              logLevel: config.logLevel,
              coreType: _activeCoreIsFastP2p ? 'fastp2p' : 'openp2p',
              configPath: fastP2pCfgPath,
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
        _connectedTcpPorts.clear();
        _mcLan.stop();
        _androidRunning = false;
        await _stopAndroidLogReader();
        status = OpenP2pStatus();
      } finally {
        _stopping = false;
        if (!_disposed) onStateChanged?.call();
      }
      return;
    }
    await _stopCompanionProcess();
    _mcLan.stop();
    _connectedTcpPorts.clear();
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
    unawaited(_stopCompanionProcess());
    _mcLan.stop();
    _connectedTcpPorts.clear();
    _mcStatuses.clear();
    _activeCoreIsFastP2p = false;
    status = OpenP2pStatus();
    _process = null;
    unawaited(_outSub?.cancel());
    unawaited(_errSub?.cancel());
    _outSub = null;
    _errSub = null;
    if (!_disposed) onStateChanged?.call();
  }

  Future<void> _startAndroidLogReader(String baseDir,
      {bool restore = false, String logFileName = 'openp2p.log'}) async {
    final generation = _generation;
    await _stopAndroidLogReader();
    final file = File(p.join(baseDir, 'log', logFileName));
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
        if (line.isNotEmpty) {
          _output(_activeCoreIsFastP2p ? line : '[core/native] $line');
        }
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
    _mcLan.stop();
    unawaited(_stopCompanionProcess());
    unawaited(_outSub?.cancel());
    unawaited(_errSub?.cancel());
  }
}
