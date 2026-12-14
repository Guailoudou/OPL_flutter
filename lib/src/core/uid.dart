import 'dart:math';

class Uid {
  Uid._();

  static final _rng = Random.secure();
  static final _hex = RegExp(r'^[0-9a-fA-F]{16}$');
  static final _invalid = RegExp(r'[\s:;：；,\x00-\x1f\x7f]');

  static String generate16() => List.generate(
      8, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  static bool isValid16Hex(String? v) => v != null && _hex.hasMatch(v);

  // WPF also accepts named peers; only locally generated IDs are always hex.
  static String? peerError(String peer, String localUid) {
    if (peer.isEmpty || _invalid.hasMatch(peer) || peer == 'auto') {
      return '请输入有效的远程 UID';
    }
    if (peer.toLowerCase() == localUid.trim().toLowerCase()) {
      return '不能连接自己的 UID';
    }
    return null;
  }
}
