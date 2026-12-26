import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/android_core_service.dart';
import '../core/platform_support.dart';

class McServerStatusResult {
  const McServerStatusResult({
    required this.host,
    required this.port,
    this.tcpReachable = false,
    this.latencyMs = 0,
    this.isMinecraft = false,
    this.versionName = '',
    this.protocolVersion,
    this.playersOnline,
    this.playersMax,
    this.samplePlayers = const [],
    this.motdText = '',
    this.faviconBase64 = '',
    this.errorMessage = '',
  });

  final String host;
  final int port;
  final bool tcpReachable;
  final int latencyMs;
  final bool isMinecraft;
  final String versionName;
  final int? protocolVersion;
  final int? playersOnline;
  final int? playersMax;
  final List<String> samplePlayers;
  final String motdText;
  final String faviconBase64;
  final String errorMessage;

  String? get playersBadge {
    final online = playersOnline;
    if (online == null || online < 0) return null;
    final max = playersMax;
    if (max != null && max > 0) return '$online/$max';
    return '$online人';
  }
}

class McSlpService {
  static final RegExp _mcKeyword = RegExp(r'(?<![a-z])mc(?![a-z])', caseSensitive: false);
  static final RegExp _mcColorCodes = RegExp(r'§.');

  static bool isLikelyMinecraftFallback(String tunnelName, int dstPort) {
    if (dstPort == 25565) return true;
    final trimmed = tunnelName.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.contains('minecraft') || trimmed.contains('我的世界')) return true;
    return _mcKeyword.hasMatch(trimmed);
  }

  /// 探测指定主机与端口状态：先测 TCP 连通，再尝试标准 Minecraft Java SLP
  ///（Handshake + Status Request + Ping/Pong 测真实端到端 RTT）。
  static Future<McServerStatusResult> probeServerStatus(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 4500),
  }) async {
    final cleanHost = host.trim();
    if (PlatformSupport.isWeb) {
      return McServerStatusResult(
        host: cleanHost,
        port: port,
        errorMessage: 'Web 端不支持直接 TCP 端口探测，请在桌面端或移动端使用。',
      );
    }
    if (cleanHost.isEmpty || port < 1 || port > 65535) {
      return McServerStatusResult(
        host: cleanHost,
        port: port,
        errorMessage: '请输入有效的服务器地址和端口（1-65535）。',
      );
    }

    Socket? socket;
    try {
      final connectSw = Stopwatch()..start();
      socket = await Socket.connect(cleanHost, port, timeout: timeout);
      connectSw.stop();
      final tcpLatency = connectSw.elapsedMilliseconds < 1 ? 1 : connectSw.elapsedMilliseconds;

      final reader = _SocketByteReader(socket);
      try {
        final handshake = _buildSlpHandshake(cleanHost, port);
        final payload = Uint8List(handshake.length + 2)
          ..setRange(0, handshake.length, handshake)
          ..[handshake.length] = 0x01
          ..[handshake.length + 1] = 0x00;

        final statusSw = Stopwatch()..start();
        socket.add(payload);
        await socket.flush();

        final packetLen = await reader.readVarInt(timeout);
        if (packetLen <= 0 || packetLen > 1024 * 1024) {
          return McServerStatusResult(
            host: cleanHost,
            port: port,
            tcpReachable: true,
            latencyMs: tcpLatency,
          );
        }
        final packetId = await reader.readVarInt(timeout);
        if (packetId != 0x00) {
          return McServerStatusResult(
            host: cleanHost,
            port: port,
            tcpReachable: true,
            latencyMs: tcpLatency,
          );
        }
        final jsonLen = await reader.readVarInt(timeout);
        if (jsonLen <= 0 || jsonLen > 512 * 1024) {
          return McServerStatusResult(
            host: cleanHost,
            port: port,
            tcpReachable: true,
            latencyMs: tcpLatency,
          );
        }
        final jsonBytes = await reader.readExact(jsonLen, timeout);
        statusSw.stop();

        final decoded = jsonDecode(utf8.decode(jsonBytes, allowMalformed: true));
        if (decoded is! Map<String, dynamic>) {
          return McServerStatusResult(
            host: cleanHost,
            port: port,
            tcpReachable: true,
            latencyMs: tcpLatency,
          );
        }
        final looksLikeMc = decoded.containsKey('version') ||
            decoded.containsKey('players') ||
            decoded.containsKey('description');
        if (!looksLikeMc) {
          return McServerStatusResult(
            host: cleanHost,
            port: port,
            tcpReachable: true,
            latencyMs: tcpLatency,
          );
        }

        var latencyMs = statusSw.elapsedMilliseconds < 1 ? 1 : statusSw.elapsedMilliseconds;
        final versionObj = decoded['version'] as Map?;
        final playersObj = decoded['players'] as Map?;
        final versionName = _stripFormatting((versionObj?['name'] ?? '').toString());
        final protocolVersion = (versionObj?['protocol'] as num?)?.toInt();
        final playersOnline = (playersObj?['online'] as num?)?.toInt();
        final playersMax = (playersObj?['max'] as num?)?.toInt();
        final motdText = _stripFormatting(_extractDescription(decoded['description']));

        final samplePlayers = <String>[];
        final rawSample = playersObj?['sample'];
        if (rawSample is List) {
          for (final entry in rawSample) {
            if (entry is Map) {
              final n = _stripFormatting((entry['name'] ?? '').toString());
              if (n.isNotEmpty) samplePlayers.add(n);
            }
          }
        }

        var favicon = (decoded['favicon'] ?? '').toString().trim();
        final comma = favicon.indexOf(',');
        if (comma >= 0) favicon = favicon.substring(comma + 1);

        // 发送标准 SLP Ping (0x01) -> Pong (0x01) 测真实端到端 RTT
        try {
          final pingToken = DateTime.now().microsecondsSinceEpoch;
          final pingPkt = Uint8List(10)
            ..[0] = 0x09
            ..[1] = 0x01;
          final bd = ByteData.sublistView(pingPkt, 2, 10);
          bd.setInt64(0, pingToken, Endian.big);

          final pingSw = Stopwatch()..start();
          socket.add(pingPkt);
          await socket.flush();

          final pongLen = await reader.readVarInt(const Duration(milliseconds: 2000));
          final pongId = pongLen > 0
              ? await reader.readVarInt(const Duration(milliseconds: 2000))
              : -1;
          if (pongId == 0x01) {
            await reader.readExact(8, const Duration(milliseconds: 2000));
            pingSw.stop();
            latencyMs = pingSw.elapsedMilliseconds < 1 ? 1 : pingSw.elapsedMilliseconds;
          }
        } catch (_) {
          // 部分代理服不响应 Ping，保留上方 Status RTT
        }

        return McServerStatusResult(
          host: cleanHost,
          port: port,
          tcpReachable: true,
          latencyMs: latencyMs,
          isMinecraft: true,
          versionName: versionName,
          protocolVersion: protocolVersion,
          playersOnline: playersOnline,
          playersMax: playersMax,
          samplePlayers: samplePlayers,
          motdText: motdText,
          faviconBase64: favicon,
        );
      } catch (_) {
        return McServerStatusResult(
          host: cleanHost,
          port: port,
          tcpReachable: true,
          latencyMs: tcpLatency,
        );
      } finally {
        await reader.close();
      }
    } on SocketException catch (e) {
      return McServerStatusResult(
        host: cleanHost,
        port: port,
        errorMessage: '连接失败：${e.message}',
      );
    } on TimeoutException {
      return McServerStatusResult(
        host: cleanHost,
        port: port,
        errorMessage: '连接超时，服务器未响应或端口未开放。',
      );
    } catch (e) {
      return McServerStatusResult(
        host: cleanHost,
        port: port,
        errorMessage: '查询失败：$e',
      );
    } finally {
      socket?.destroy();
    }
  }

  static Uint8List _buildSlpHandshake(String host, int port) {
    final hostBytes = utf8.encode(host);
    final body = BytesBuilder(copy: false);
    _writeVarInt(body, 0x00); // Handshake
    _writeVarInt(body, 763); // Protocol version
    _writeVarInt(body, hostBytes.length);
    body.add(hostBytes);
    body.addByte((port >> 8) & 0xFF);
    body.addByte(port & 0xFF);
    _writeVarInt(body, 1); // Next state: Status

    final bodyBytes = body.takeBytes();
    final packet = BytesBuilder(copy: false);
    _writeVarInt(packet, bodyBytes.length);
    packet.add(bodyBytes);
    return packet.takeBytes();
  }

  static void _writeVarInt(BytesBuilder out, int value) {
    var v = value & 0xFFFFFFFF;
    while ((v & ~0x7F) != 0) {
      out.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    out.addByte(v);
  }

  static String _extractDescription(dynamic node) {
    if (node == null) return '';
    if (node is String) return node;
    if (node is List) {
      return node.map(_extractDescription).join();
    }
    if (node is Map) {
      final buf = StringBuffer();
      if (node['text'] is String) buf.write(node['text']);
      if (node['extra'] is List) {
        for (final child in node['extra'] as List) {
          buf.write(_extractDescription(child));
        }
      }
      return buf.toString();
    }
    return '';
  }

  static String _stripFormatting(String raw) {
    if (raw.trim().isEmpty) return '';
    final noColor = raw.replaceAll(_mcColorCodes, '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    return noColor
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .join('\n');
  }
}

class _SocketByteReader {
  _SocketByteReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        _buffer.addAll(chunk);
        _wake();
      },
      onError: (Object e) {
        _error = e;
        _done = true;
        _wake();
      },
      onDone: () {
        _done = true;
        _wake();
      },
      cancelOnError: true,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = <int>[];
  int _offset = 0;
  bool _done = false;
  Object? _error;
  Completer<void>? _waiter;

  void _wake() {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      _waiter = null;
      w.complete();
    }
  }

  int get _available => _buffer.length - _offset;

  Future<void> _ensure(int count, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (_available < count) {
      if (_error != null) throw _error!;
      if (_done) throw const SocketException('Unexpected EOF');
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('SLP read timeout');
      }
      _waiter ??= Completer<void>();
      await _waiter!.future.timeout(remaining);
    }
  }

  Future<int> readVarInt(Duration timeout) async {
    var numRead = 0;
    var result = 0;
    while (true) {
      await _ensure(1, timeout);
      final byte = _buffer[_offset++];
      result |= (byte & 0x7F) << (7 * numRead);
      numRead++;
      if (numRead > 5) throw const FormatException('VarInt too long');
      if ((byte & 0x80) == 0) return result;
    }
  }

  Future<Uint8List> readExact(int count, Duration timeout) async {
    await _ensure(count, timeout);
    final out = Uint8List.fromList(_buffer.sublist(_offset, _offset + count));
    _offset += count;
    if (_offset > 4096 && _offset * 2 >= _buffer.length) {
      _buffer.removeRange(0, _offset);
      _offset = 0;
    }
    return out;
  }

  Future<void> close() async {
    await _sub.cancel();
  }
}

class _BroadcastEntry {
  _BroadcastEntry({
    required this.port,
    required this.tunnelName,
    required this.motd,
    required this.slpVerified,
  }) : lastRefresh = DateTime.now();

  final int port;
  final String tunnelName;
  String motd;
  final bool slpVerified;
  DateTime lastRefresh;
  bool refreshInFlight = false;
}

/// 多隧道 Minecraft 伪局域网发现 + 定时 SLP 在线人数刷新器。
class McLanBroadcaster {
  McLanBroadcaster({
    required this.onLog,
    required this.onStatusChanged,
  });

  static const String multicastGroup = '224.0.2.60';
  static const int multicastPort = 4445;
  static const int maxSlpAttempts = 5;
  static const Duration slpInitialDelay = Duration(milliseconds: 300);
  static const Duration slpRetryInterval = Duration(seconds: 5);
  static const Duration refreshInterval = Duration(seconds: 15);
  static const Duration broadcastInterval = Duration(milliseconds: 1500);

  final void Function(String line) onLog;
  final void Function(int port, McServerStatusResult? info) onStatusChanged;

  final Map<int, _BroadcastEntry> _entries = <int, _BroadcastEntry>{};
  final Map<int, int> _probeGenerations = <int, int>{};
  int _sessionGeneration = 0;
  Timer? _broadcastTimer;
  RawDatagramSocket? _udpSocket;
  int _androidAnnouncedPort = 0;

  Future<void> registerTcpTunnel(int srcPort, String tunnelName, int dstPort) async {
    if (srcPort < 1 || srcPort > 65535) return;
    final sessionGen = _sessionGeneration;
    final probeGen = (_probeGenerations[srcPort] ?? 0) + 1;
    _probeGenerations[srcPort] = probeGen;

    bool isCanceled() =>
        _sessionGeneration != sessionGen || _probeGenerations[srcPort] != probeGen;

    var fallbackAdded = false;
    final isFallback = McSlpService.isLikelyMinecraftFallback(tunnelName, dstPort);

    await Future<void>.delayed(slpInitialDelay);
    for (var attempt = 1; attempt <= maxSlpAttempts; attempt++) {
      if (isCanceled()) return;
      final res = await McSlpService.probeServerStatus(
        '127.0.0.1',
        srcPort,
        timeout: const Duration(milliseconds: 2000),
      );
      if (isCanceled()) return;

      if (res.isMinecraft) {
        final motd = _buildMotd(tunnelName, res.versionName);
        _entries[srcPort] = _BroadcastEntry(
          port: srcPort,
          tunnelName: tunnelName,
          motd: motd,
          slpVerified: true,
        );
        final verPart = res.versionName.isEmpty ? '' : ' ${res.versionName}';
        final plyPart = res.playersBadge == null ? '' : '，在线 ${res.playersBadge}';
        onLog('[提示] 开启虚拟局域网发现 to:$srcPort（SLP 识别为 MC$verPart$plyPart，延迟 ${res.latencyMs} ms）');
        onStatusChanged(srcPort, res);
        await _ensureBroadcasting();
        return;
      }

      if (!fallbackAdded && isFallback) {
        fallbackAdded = true;
        _entries[srcPort] = _BroadcastEntry(
          port: srcPort,
          tunnelName: tunnelName,
          motd: _buildMotd(tunnelName, ''),
          slpVerified: false,
        );
        onLog('[提示] 开启虚拟局域网发现 to:$srcPort（按端口/名称兜底识别为 MC）');
        await _ensureBroadcasting();
      }

      if (attempt < maxSlpAttempts) {
        await Future<void>.delayed(slpRetryInterval);
      }
    }
  }

  void unregisterPort(int srcPort) {
    _probeGenerations[srcPort] = (_probeGenerations[srcPort] ?? 0) + 1;
    final removed = _entries.remove(srcPort) != null;
    if (removed) {
      onLog('[提示] 移除虚拟局域网发现 port:$srcPort');
    }
    onStatusChanged(srcPort, null);
    if (_entries.isEmpty) {
      _stopLoop();
    } else if (PlatformSupport.isAndroid && _androidAnnouncedPort == srcPort) {
      _syncAndroidAnnounce();
    }
  }

  void stop() {
    _sessionGeneration++;
    final had = _entries.isNotEmpty;
    final ports = _entries.keys.toList();
    _entries.clear();
    _probeGenerations.clear();
    _stopLoop();
    for (final p in ports) {
      onStatusChanged(p, null);
    }
    if (had) {
      onLog('[提示] 关闭虚拟局域网发现');
    }
  }

  Future<void> _ensureBroadcasting() async {
    if (PlatformSupport.isAndroid) {
      _syncAndroidAnnounce();
    } else if (_udpSocket == null) {
      try {
        final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        sock.multicastHops = 2;
        _udpSocket = sock;
      } catch (_) {}
    }

    _broadcastTimer ??= Timer.periodic(broadcastInterval, (_) {
      _tickBroadcast();
    });
  }

  void _syncAndroidAnnounce() {
    final targetPort = _entries.isEmpty ? 0 : _entries.keys.first;
    if (targetPort == _androidAnnouncedPort) return;
    _androidAnnouncedPort = targetPort;
    unawaited(AndroidCoreService.announce(targetPort).catchError((Object _) {}));
  }

  void _tickBroadcast() {
    if (_entries.isEmpty) {
      _stopLoop();
      return;
    }
    final now = DateTime.now();
    final sessionGen = _sessionGeneration;
    final group = InternetAddress(multicastGroup);

    for (final entry in _entries.values.toList()) {
      if (!PlatformSupport.isAndroid && _udpSocket != null) {
        final msg = '[MOTD]${entry.motd}[/MOTD][AD]${entry.port}[/AD]';
        try {
          _udpSocket!.send(utf8.encode(msg), group, multicastPort);
        } catch (_) {}
      }
      if (entry.slpVerified &&
          !entry.refreshInFlight &&
          now.difference(entry.lastRefresh) >= refreshInterval) {
        entry.refreshInFlight = true;
        unawaited(_refreshEntry(sessionGen, entry));
      }
    }
  }

  Future<void> _refreshEntry(int expectedGen, _BroadcastEntry entry) async {
    try {
      final res = await McSlpService.probeServerStatus(
        '127.0.0.1',
        entry.port,
        timeout: const Duration(milliseconds: 2000),
      );
      if (_sessionGeneration != expectedGen) return;
      entry.lastRefresh = DateTime.now();
      entry.refreshInFlight = false;
      if (res.isMinecraft) {
        entry.motd = _buildMotd(entry.tunnelName, res.versionName);
        onStatusChanged(entry.port, res);
      }
    } catch (_) {
      entry.lastRefresh = DateTime.now();
      entry.refreshInFlight = false;
    }
  }

  void _stopLoop() {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    if (PlatformSupport.isAndroid && _androidAnnouncedPort != 0) {
      _androidAnnouncedPort = 0;
      unawaited(AndroidCoreService.announce(0).catchError((Object _) {}));
    }
  }

  static String _buildMotd(String tunnelName, String mcVersion) {
    final safeName = _sanitize(tunnelName);
    final display = safeName.isEmpty ? '远程世界' : safeName;
    final safeVer = _sanitize(mcVersion);
    if (safeVer.isNotEmpty) {
      return '§2§l[OPL]§b$display §7($safeVer)';
    }
    return '§2§l[OPL]§b$display §7-by GLD';
  }

  static String _sanitize(String raw) {
    final cleaned = raw
        .replaceAll('[', '(')
        .replaceAll(']', ')')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .trim();
    return cleaned.length > 36 ? cleaned.substring(0, 36) : cleaned;
  }
}
