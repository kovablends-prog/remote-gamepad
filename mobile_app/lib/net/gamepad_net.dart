import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../protocol.dart';

/// UDP transport: data packets (5555), discovery ping/pong (5556),
/// latency probes and rumble packets coming back from the PC.
class GamepadNet {
  RawDatagramSocket? _dataSock;
  RawDatagramSocket? _discSock;
  Timer? _discTimer;
  Timer? _pingTimer;

  InternetAddress? _target;
  int _targetPort = Protocol.dataPort;

  DateTime? _lastPong;
  DateTime? _pingSentAt;
  int? pingMs;
  String? serverName;
  String? discoveredIp;
  bool everConnected = false;
  bool manual = false;
  String? error;

  void Function()? onChange;
  void Function(RumbleEvent event)? onRumble;

  String? get targetIp => _target?.address;
  int get targetPort => _targetPort;
  bool get hasTarget => _target != null;

  bool get isRecent {
    final pong = _lastPong;
    if (pong == null) return false;
    return DateTime.now().difference(pong).inMilliseconds < 3000;
  }

  int get lastPongAgeMs {
    final pong = _lastPong;
    if (pong == null) return 1 << 30;
    return DateTime.now().difference(pong).inMilliseconds;
  }

  Future<void> start() async {
    try {
      final data = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      data.broadcastEnabled = true;
      _dataSock = data;
      data.listen(_onDataEvent);
    } catch (e) {
      error = 'Data socket failed: $e';
    }
    try {
      final disc = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        Protocol.discoveryPort,
        reuseAddress: true,
        reusePort: true,
      );
      disc.broadcastEnabled = true;
      _discSock = disc;
      disc.listen(_onDiscoveryEvent);
    } catch (_) {
      // Another app may own port 5556. Sending pings still works; server
      // beacons are missed, but the ping/pong reply is received instead.
      _discSock = null;
    }
    _discTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _discoverTick());
    _pingTimer = Timer.periodic(const Duration(milliseconds: 1000), (_) => _pingTick());
    _discoverTick();
    if (manual && _target != null) _pingTick();
  }

  // -- discovery -----------------------------------------------------------
  void _discoverTick() {
    final sock = _discSock;
    if (sock == null || manual) return;
    final ping = Protocol.encodePing();
    for (final addr in ['255.255.255.255', '127.0.0.1']) {
      try {
        sock.send(ping, InternetAddress(addr), Protocol.discoveryPort);
      } catch (_) {}
    }
  }

  void _onDiscoveryEvent(RawSocketEvent event) {
    final sock = _discSock;
    if (sock == null || event != RawSocketEvent.read) return;
    Datagram? dg;
    while ((dg = sock.receive()) != null) {
      final packet = dg!;
      String text;
      try {
        text = utf8.decode(packet.data, allowMalformed: true);
      } catch (_) {
        continue;
      }
      final info = Protocol.decodeDiscovery(text, packet.address.address);
      if (info == null) continue;
      // Ignore our own broadcast echo (should not happen, but be safe).
      if (packet.port == Protocol.discoveryPort && manual) continue;
      serverName = info.name;
      discoveredIp = info.ip;
      if (!manual) {
        if (_target?.address != info.ip || _targetPort != info.port) {
          _setTarget(InternetAddress(info.ip), info.port, manual: false);
        }
        onChange?.call();
      } else {
        onChange?.call();
      }
    }
  }

  // -- connection ----------------------------------------------------------
  void _setTarget(InternetAddress addr, int port, {required bool manual}) {
    _target = addr;
    _targetPort = port;
    this.manual = manual;
    _lastPong = null;
    _pingSentAt = null;
    pingMs = null;
    everConnected = false;
  }

  /// Manual IP fallback. Throws [FormatException] for an invalid address.
  bool connectManual(String host) {
    final cleaned = host.trim();
    final addr = InternetAddress.tryParse(cleaned);
    if (addr == null) throw const FormatException('Enter a valid IPv4 address, for example 192.168.1.20');
    _setTarget(addr, Protocol.dataPort, manual: true);
    _pingTick();
    onChange?.call();
    return true;
  }

  void autoDiscover() {
    _target = null;
    manual = false;
    _lastPong = null;
    _pingSentAt = null;
    pingMs = null;
    everConnected = false;
    _discoverTick();
    onChange?.call();
  }

  bool send(Uint8List bytes) {
    final sock = _dataSock;
    final target = _target;
    if (sock == null || target == null) return false;
    try {
      sock.send(bytes, target, _targetPort);
      return true;
    } catch (e) {
      error = 'Send failed: $e';
      return false;
    }
  }

  void _pingTick() {
    final sock = _dataSock;
    final target = _target;
    if (sock == null || target == null) return;
    _pingSentAt = DateTime.now();
    try {
      sock.send(Protocol.encodePing(), target, _targetPort);
    } catch (_) {}
  }

  void _onDataEvent(RawSocketEvent event) {
    final sock = _dataSock;
    if (sock == null || event != RawSocketEvent.read) return;
    Datagram? dg;
    while ((dg = sock.receive()) != null) {
      final packet = dg!;
      final data = packet.data;
      if (data.length == Protocol.rumbleSize) {
        final rumble = RumbleEvent.tryDecode(data);
        if (rumble != null) onRumble?.call(rumble);
        continue;
      }
      if (data.isEmpty || data.length > 1024) continue;
      if (packet.port != _targetPort) continue;
      if (!_matchesTarget(packet.address)) continue;
      String text;
      try {
        text = utf8.decode(data, allowMalformed: true);
      } catch (_) {
        continue;
      }
      if (!text.startsWith(Protocol.pongPrefix)) continue;
      // Latency probe reply from the data port (discovery replies come to
      // port 5556 and are handled separately).
      final now = DateTime.now();
      _lastPong = now;
      everConnected = true;
      if (_pingSentAt != null) {
        pingMs = now.difference(_pingSentAt!).inMilliseconds.clamp(0, 9999);
      }
      onChange?.call();
    }
  }

  bool _matchesTarget(InternetAddress addr) {
    final target = _target;
    if (target == null) return false;
    return target.address == addr.address;
  }

  void stop() {
    _discTimer?.cancel();
    _pingTimer?.cancel();
    try {
      _dataSock?.close();
    } catch (_) {}
    try {
      _discSock?.close();
    } catch (_) {}
    _dataSock = null;
    _discSock = null;
  }
}
