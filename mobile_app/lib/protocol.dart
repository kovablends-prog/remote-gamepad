import 'dart:convert';
import 'dart:typed_data';

/// Shared wire protocol between the phone app and the Linux receiver.
///
/// Data packet (phone -> PC), 18 bytes, little-endian `<IhhhhhhBB`:
///   buttons (uint32), lx, ly, rx, ry, tilt_x, tilt_y (int16), lt, rt (uint8)
/// Rumble packet (PC -> phone), 6 bytes, little-endian `<HHH`:
///   weak, strong, duration_ms
class Protocol {
  static const int dataPort = 5555;
  static const int discoveryPort = 5556;
  static const int controlPort = 5557;
  static const int packetSize = 18;
  static const int rumbleSize = 6;
  static const String version = '1.0.0';
  static const String ping = 'RGPING';
  static const String pongPrefix = 'RGPONG ';
  static const String beaconPrefix = 'RGPBCN ';

  static Uint8List encodePing() => Uint8List.fromList(utf8.encode(ping));

  /// Parses a discovery reply (RGPONG/RGPBCN). Returns null for other text.
  static DiscoveryInfo? decodeDiscovery(String text, String senderIp) {
    String? jsonPart;
    if (text.startsWith(pongPrefix)) {
      jsonPart = text.substring(pongPrefix.length);
    } else if (text.startsWith(beaconPrefix)) {
      jsonPart = text.substring(beaconPrefix.length);
    }
    if (jsonPart == null) return null;
    try {
      final map = jsonDecode(jsonPart);
      if (map is! Map) return null;
      final port = map['port'];
      return DiscoveryInfo(
        ip: senderIp,
        port: port is int ? port : dataPort,
        name: (map['name'] ?? 'PC').toString(),
        version: (map['version'] ?? '?').toString(),
        device: (map['device'] ?? '').toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

class DiscoveryInfo {
  const DiscoveryInfo({
    required this.ip,
    required this.port,
    required this.name,
    required this.version,
    required this.device,
  });

  final String ip;
  final int port;
  final String name;
  final String version;
  final String device;
}

/// Button bit positions in the uint32 button mask.
class Bits {
  static const int a = 0;
  static const int b = 1;
  static const int x = 2;
  static const int y = 3;
  static const int lb = 4;
  static const int rb = 5;
  static const int lt = 6;
  static const int rt = 7;
  static const int back = 8;
  static const int start = 9;
  static const int guide = 10;
  static const int l3 = 11;
  static const int r3 = 12;
  static const int dpadUp = 13;
  static const int dpadDown = 14;
  static const int dpadLeft = 15;
  static const int dpadRight = 16;
  static const int horn = 17;
  static const int lights = 18;
  static const int wipers = 19;
  static const int gearUp = 20;
  static const int gearDown = 21;
  static const int flapsUp = 22;
  static const int flapsDown = 23;
  static const int landingGear = 24;
  static const int airbrake = 25;
  static const int cruise = 26;
  static const int handbrake = 27;
  static const int nitro = 28;
  static const int camera = 29;
  static const int reload = 30;
  static const int special = 31;

  static const List<String> labels = [
    'A', 'B', 'X', 'Y', 'LB', 'RB', 'LT', 'RT', 'BACK', 'START', 'GUIDE', 'L3', 'R3',
    'D-PAD UP', 'D-PAD DOWN', 'D-PAD LEFT', 'D-PAD RIGHT', 'HORN', 'LIGHTS', 'WIPERS',
    'GEAR UP', 'GEAR DOWN', 'FLAPS UP', 'FLAPS DOWN', 'LANDING GEAR', 'AIRBRAKE',
    'CRUISE', 'HANDBRAKE', 'NITRO', 'CAMERA', 'RELOAD', 'SPECIAL',
  ];

  static String label(int bit) =>
      bit >= 0 && bit < labels.length ? labels[bit] : 'SPECIAL';

  /// Logical names for the default Xbox 360 buttons (used by hardware passthrough).
  static const Map<String, int> byHardwareName = {
    'a': a, 'b': b, 'x': x, 'y': y,
    'lb': lb, 'rb': rb, 'lt': lt, 'rt': rt,
    'back': back, 'start': start, 'guide': guide, 'l3': l3, 'r3': r3,
    'dpad_up': dpadUp, 'dpad_down': dpadDown,
    'dpad_left': dpadLeft, 'dpad_right': dpadRight,
  };
}

class GamepadPacket {
  GamepadPacket({
    this.buttons = 0,
    this.lx = 0,
    this.ly = 0,
    this.rx = 0,
    this.ry = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.lt = 0,
    this.rt = 0,
  });

  int buttons;
  int lx;
  int ly;
  int rx;
  int ry;
  int tiltX;
  int tiltY;
  int lt;
  int rt;

  static int _i16(num v) => v.round().clamp(-32768, 32767);
  static int _u8(num v) => v.round().clamp(0, 255);

  /// 18-byte little-endian packet: `<IhhhhhhBB`.
  Uint8List encode() {
    final data = ByteData(Protocol.packetSize);
    data.setUint32(0, buttons & 0xFFFFFFFF, Endian.little);
    data.setInt16(4, _i16(lx), Endian.little);
    data.setInt16(6, _i16(ly), Endian.little);
    data.setInt16(8, _i16(rx), Endian.little);
    data.setInt16(10, _i16(ry), Endian.little);
    data.setInt16(12, _i16(tiltX), Endian.little);
    data.setInt16(14, _i16(tiltY), Endian.little);
    data.setUint8(16, _u8(lt));
    data.setUint8(17, _u8(rt));
    return data.buffer.asUint8List();
  }

  static GamepadPacket decode(Uint8List bytes) {
    if (bytes.length != Protocol.packetSize) {
      throw ArgumentError('Expected ${Protocol.packetSize} bytes, got ${bytes.length}');
    }
    final data = ByteData.sublistView(bytes);
    return GamepadPacket(
      buttons: data.getUint32(0, Endian.little),
      lx: data.getInt16(4, Endian.little),
      ly: data.getInt16(6, Endian.little),
      rx: data.getInt16(8, Endian.little),
      ry: data.getInt16(10, Endian.little),
      tiltX: data.getInt16(12, Endian.little),
      tiltY: data.getInt16(14, Endian.little),
      lt: data.getUint8(16),
      rt: data.getUint8(17),
    );
  }
}

class RumbleEvent {
  const RumbleEvent(this.weak, this.strong, this.durationMs);

  final int weak;
  final int strong;
  final int durationMs;

  /// Decodes the 6-byte PC -> phone packet. Returns null when it is not rumble.
  static RumbleEvent? tryDecode(Uint8List bytes) {
    if (bytes.length != Protocol.rumbleSize) return null;
    final data = ByteData.sublistView(bytes);
    return RumbleEvent(
      data.getUint16(0, Endian.little),
      data.getUint16(2, Endian.little),
      data.getUint16(4, Endian.little),
    );
  }
}
