import '../core/config_models.dart';
import '../core/uid.dart';

/// One instance per core session. Clearing the log view does not reset it.
class OpenP2pStatus {
  bool online = false;
  String? node, natType, publicIp, error;
  final _listening = <String>{};
  final _offline = <String>{};
  final _errors = <String, String>{};
  final _connectModes = <String, String>{};
  String? lastConnectMode;
  static final _listen = RegExp(r'listen\s+on\s+port\s+(tcp|udp):(\d+)\b');
  static final _change = RegExp(r'\b(start|end)\b');
  static final _conflict =
      RegExp(r'\b(tcp|udp)\d*[:\s]+(?:(?:\[[^\]]+\]|[^:\s]+):)?(\d+)\b');
  static final _peerOff = RegExp(
      r'(?:checkdirecttunnel|checkrelaytunnel|info)\s+([^\s,]+)\s+offline\b');
  static final _peerOn = RegExp(
      r'(?:^|\s)([^\s,]+)\s+online,\s*retryapp\b|builddirecttunnel\s+ok\.\s+([^\s,]+)\s+use\s+tid\b|buildrelaytunnel\s+([^\s,]+)\s+use\s+tunnel\b');
  static final _node = RegExp(r'\bnode=([^\s,]+)', caseSensitive: false);
  static final _nat = RegExp(r'nat type\s*:\s*(\w+)');
  static final _ip = RegExp(r'publicip\s*:\s*(\d{1,3}(?:\.\d{1,3}){3})');
  static final _socketFailure =
      RegExp('bad handshake|i/o timeout|connectex|connection refused');
  static const _unknownPeer = '对方不在线，等待自动重连';

  String _key(AppTunnel t) => '${t.protocol.toLowerCase()}:${t.srcPort}';
  bool connected(AppTunnel t) =>
      t.enabled == 1 && _listening.contains(_key(t)) && problem(t) == null;
  String? connectMode(AppTunnel t) =>
      connected(t) ? _connectModes[_key(t)] : null;
  String? problem(AppTunnel t) =>
      _errors[_key(t)] ??
      (_offline.contains(t.peerNode.toLowerCase()) ? _unknownPeer : null);

  bool markOnline() {
    if (online && error == null) return false;
    online = true;
    error = null;
    return true;
  }

  bool markOffline(String? reason) {
    online = false;
    _listening.clear();
    _errors.clear();
    _offline.clear();
    _connectModes.clear();
    error = reason;
    return true;
  }

  bool markTunnelConnected(String key, {String? mode}) {
    final added = _listening.add(key);
    _errors.remove(key);
    if (error == _unknownPeer) error = null;
    var modeChanged = false;
    if (mode != null && mode.isNotEmpty) {
      if (_connectModes[key] != mode) {
        _connectModes[key] = mode;
        modeChanged = true;
      }
      lastConnectMode = mode;
    }
    return added || modeChanged;
  }

  bool markTunnelDisconnected(String key) {
    final removed = _listening.remove(key);
    _connectModes.remove(key);
    _errors[key] = '连接已断开，等待自动重连';
    return removed || true;
  }

  bool markPeerOffline(String? peer) {
    if (peer != null && peer.isNotEmpty && peer != 'peer') {
      return _offline.add(peer.toLowerCase());
    }
    if (error != _unknownPeer) {
      error = _unknownPeer;
      return true;
    }
    return false;
  }

  static String? _portKey(RegExpMatch? match) {
    if (match == null) return null;
    final port = int.tryParse(match[2]!);
    if (port == null || port < 1 || port > 65535) return null;
    return '${match[1]}:$port';
  }

  bool update(String line) {
    final text = line.toLowerCase();
    var changed = false;
    if (text.contains('autorunapp start') || text.contains('login ok')) {
      online = true;
      error = null;
      if (text.contains('login ok')) {
        final id = _node.firstMatch(line)?[1];
        if (id != null &&
            id != '0000000000000000' &&
            Uid.peerError(id, '') == null) {
          node = id;
        }
      }
      changed = true;
    }
    if (text.contains('autorunapp end') ||
        text.contains('p2pnetwork login error')) {
      online = false;
      _listening.clear();
      _errors.clear();
      _offline.clear();
      error = text.contains('login error') ? '登录失败，请检查网络与节点设置' : '服务连接已中断';
      changed = true;
    } else if (!online &&
        text.contains('error') &&
        (text.contains('p2pnetwork') ||
            (text.contains('websocket') && _socketFailure.hasMatch(text)))) {
      error = '连接节点失败，请检查网络或切换节点';
      changed = true;
    }
    if (text.contains('no such host')) {
      error = 'DNS 解析失败，请检查网络或切换节点';
      changed = true;
    }
    if (text.contains('nat type')) {
      natType = _nat.firstMatch(text)?[1];
      publicIp = _ip.firstMatch(text)?[1];
      changed = true;
    }
    final listen = _listen.firstMatch(text);
    final key = _portKey(listen);
    if (listen != null && key != null) {
      final event = (_change.firstMatch(text.substring(listen.end)) ??
          _change.firstMatch(text))?[1];
      if (event == 'start') {
        _listening.add(key);
        _errors.remove(key);
        if (lastConnectMode != null && lastConnectMode!.isNotEmpty) {
          _connectModes[key] = lastConnectMode!;
        }
        if (error == _unknownPeer) error = null;
        changed = true;
      } else if (event == 'end') {
        _listening.remove(key);
        _connectModes.remove(key);
        _errors[key] = '连接已断开，等待自动重连';
        changed = true;
      }
    }
    if (text.contains('address already in use') ||
        text.contains('only one usage of each socket address') ||
        text.contains('eaddrinuse')) {
      final conflict = _portKey(_conflict.firstMatch(text));
      if (conflict == null) {
        error = '本地监听端口已被占用';
      } else {
        _listening.remove(conflict);
        _errors[conflict] = '本地端口已被占用，请换一个端口';
      }
      changed = true;
    }
    if (text.contains('offline')) {
      final peer = _peerOff.firstMatch(text)?[1];
      if (peer != null && peer != 'peer' && peer != 'p2pnetwork') {
        _offline.add(peer);
        changed = true;
      } else if (text.contains('peer offline')) {
        error = _unknownPeer;
        changed = true;
      }
    }
    if (text.contains('retryapp') ||
        text.contains('builddirecttunnel') ||
        text.contains('buildrelaytunnel')) {
      if (text.contains('builddirecttunnel')) {
        lastConnectMode = 'direct';
        changed = true;
      } else if (text.contains('buildrelaytunnel')) {
        lastConnectMode = 'relay';
        changed = true;
      }
      final m = _peerOn.firstMatch(text);
      if (m != null) {
        _offline.remove(m[1] ?? m[2] ?? m[3]);
        if (error == _unknownPeer) error = null;
        changed = true;
      }
    }
    return changed;
  }
}
