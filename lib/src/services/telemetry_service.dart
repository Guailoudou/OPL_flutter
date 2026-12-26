import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../core/platform_support.dart';

/// 匿名在线心跳与按节点连接成功率遥测服务（对接 https://stats.gldhn.top）。
/// 所有上报均为后台静默异步执行，失败不影响主程序任何功能。
class TelemetryService {
  TelemetryService({
    this.baseUrl = defaultBaseUrl,
    this.ingestKey = '',
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const String defaultBaseUrl = 'https://stats.gldhn.top';
  static const int minValidRunSeconds = 10;
  static const int minValidFastP2pFailSeconds = 25;
  static const Duration heartbeatInterval = Duration(minutes: 2);

  final String baseUrl;
  final String ingestKey;
  final http.Client _client;

  String Function()? _uidProvider;
  String Function()? _nodeProvider;
  String Function()? _versionProvider;
  Timer? _heartbeatTimer;
  bool _presenceStarted = false;
  bool _disposed = false;

  // 当前运行会话状态
  String? _runId;
  String _runNodeId = '';
  String _runNodeName = '';
  String _runCore = 'openp2p';
  bool _runHasTunnels = false;
  final Stopwatch _runTimer = Stopwatch();
  Timer? _minDurationTimer;
  bool _runMinDurationReached = false;
  bool _runAttemptReported = false;
  bool _runSucceeded = false;
  bool _runSuccessReported = false;
  bool _runPeerOffline = false;
  bool _runPeerOfflineReported = false;
  String _runConnectMode = '';

  static String currentOsTag() {
    if (PlatformSupport.isOhos) return 'ohos';
    if (PlatformSupport.isAndroid) return 'android';
    if (PlatformSupport.isWindows) return 'windows';
    if (PlatformSupport.isMacOS) return 'macos';
    if (PlatformSupport.isLinux) return 'linux';
    return 'other';
  }

  String _resolveClientId() {
    final rawUid = (_uidProvider?.call() ?? '').trim();
    if (rawUid.isNotEmpty) {
      return sha256.convert(utf8.encode('opl:$rawUid')).toString().substring(0, 16);
    }
    return 'anon-${currentOsTag()}';
  }

  String _resolveAppVersion() {
    final v = (_versionProvider?.call() ?? '').trim();
    return v.isEmpty ? '0.1.0' : v;
  }

  void startPresence({
    required String Function() uidProvider,
    required String Function() nodeProvider,
    required String Function() versionProvider,
  }) {
    _uidProvider = uidProvider;
    _nodeProvider = nodeProvider;
    _versionProvider = versionProvider;
    if (_presenceStarted || _disposed) return;
    _presenceStarted = true;
    unawaited(sendHeartbeat());
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      unawaited(sendHeartbeat());
    });
  }

  Future<void> sendHeartbeat() async {
    if (_disposed) return;
    await _post('/api/v1/telemetry/heartbeat', {
      'clientId': _resolveClientId(),
      'appVersion': _resolveAppVersion(),
      'nodeId': (_nodeProvider?.call() ?? '').trim(),
      'os': currentOsTag(),
    });
  }

  Future<void> sendOffline() async {
    await _post('/api/v1/telemetry/offline', {
      'clientId': _resolveClientId(),
    });
  }

  void beginConnectionRun({
    required String nodeId,
    required String nodeName,
    required String core,
    required bool hasTunnels,
  }) {
    endConnectionRun();
    final rng = Random.secure();
    final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
    _runId = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    _runNodeId = nodeId.isEmpty ? 'main' : nodeId;
    _runNodeName = nodeName.isEmpty ? _runNodeId : nodeName;
    _runCore = core.isEmpty ? 'openp2p' : core;
    _runHasTunnels = hasTunnels;
    _runMinDurationReached = false;
    _runAttemptReported = false;
    _runSucceeded = false;
    _runSuccessReported = false;
    _runPeerOffline = false;
    _runPeerOfflineReported = false;
    _runConnectMode = hasTunnels ? '' : 'host';
    _runTimer
      ..reset()
      ..start();

    final currentRunId = _runId;
    _minDurationTimer?.cancel();
    _minDurationTimer = Timer(const Duration(seconds: minValidRunSeconds), () {
      if (_disposed || _runId != currentRunId) return;
      _runMinDurationReached = true;
      if (_runSucceeded) {
        _reportConnectSnapshot(succeeded: true);
      } else if (_runPeerOffline) {
        _reportConnectSnapshot(succeeded: false, peerOffline: true);
      } else if (_runCore != 'fastp2p') {
        _reportConnectSnapshot(succeeded: false);
      }
    });
  }

  void markRunSucceeded({String connectMode = '', bool isTunnelEvent = false}) {
    if (_runId == null) return;
    if (_runHasTunnels && !isTunnelEvent) return;
    final normalizedMode = connectMode.trim().toLowerCase();
    var modeRefined = false;
    if (normalizedMode.isNotEmpty) {
      if (_runConnectMode.isEmpty ||
          (_runConnectMode == 'direct' && normalizedMode == 'relay')) {
        _runConnectMode = normalizedMode;
        modeRefined = true;
      }
    }
    _runSucceeded = true;
    _runPeerOffline = false;
    if (_runMinDurationReached && (!_runSuccessReported || modeRefined)) {
      _reportConnectSnapshot(succeeded: true);
    }
  }

  void markRunPeerOffline() {
    if (_runId == null || _runSucceeded || !_runHasTunnels) return;
    _runPeerOffline = true;
    if (_runMinDurationReached && !_runPeerOfflineReported) {
      _reportConnectSnapshot(succeeded: false, peerOffline: true);
    }
  }

  void endConnectionRun({bool isManualStop = false}) {
    _minDurationTimer?.cancel();
    _minDurationTimer = null;
    if (_runId == null) return;
    final elapsedSec = _runTimer.elapsed.inSeconds;
    _runTimer.stop();

    if (elapsedSec >= minValidRunSeconds) {
      if (_runSucceeded && !_runSuccessReported) {
        _reportConnectSnapshot(succeeded: true);
      } else if (!_runSucceeded && _runPeerOffline && !_runPeerOfflineReported) {
        _reportConnectSnapshot(succeeded: false, peerOffline: true);
      } else if (!_runSucceeded && !_runPeerOffline && !_runAttemptReported) {
        final isFastP2p = _runCore == 'fastp2p';
        if (!isFastP2p || (isManualStop && elapsedSec >= minValidFastP2pFailSeconds)) {
          _reportConnectSnapshot(succeeded: false);
        }
      }
    }
    _runId = null;
  }

  void _reportConnectSnapshot({
    required bool succeeded,
    bool peerOffline = false,
  }) {
    final runId = _runId;
    if (runId == null) return;
    _runAttemptReported = true;
    if (succeeded) _runSuccessReported = true;
    if (peerOffline) _runPeerOfflineReported = true;

    unawaited(_post('/api/v1/telemetry/connect', {
      'clientId': _resolveClientId(),
      'runId': runId,
      'nodeId': _runNodeId,
      'nodeName': _runNodeName,
      'core': _runCore,
      'appVersion': _resolveAppVersion(),
      'runType': _runHasTunnels ? 'tunnel' : 'host',
      'succeeded': succeeded,
      'peerOffline': peerOffline,
      'connectMode': _runConnectMode,
      'durationSec': _runTimer.elapsed.inSeconds,
    }));
  }

  Future<void> _post(String path, Map<String, dynamic> body) async {
    try {
      final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path');
      final headers = <String, String>{'Content-Type': 'application/json'};
      if (ingestKey.isNotEmpty) {
        headers['X-OPL-Key'] = ingestKey;
      }
      await _client
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // 静默忽略遥测失败
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    endConnectionRun();
    unawaited(sendOffline());
    _client.close();
  }
}
