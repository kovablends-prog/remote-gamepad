import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_gamepad/models.dart';
import 'package:remote_gamepad/profiles.dart';
import 'package:remote_gamepad/protocol.dart';

void main() {
  test('packet is 18 bytes little-endian <IhhhhhhBB', () {
    final packet = GamepadPacket(
      buttons: 0x80000005,
      lx: -32767,
      ly: 32767,
      rx: -1234,
      ry: 4321,
      tiltX: -32767,
      tiltY: 32767,
      lt: 200,
      rt: 255,
    );
    final bytes = packet.encode();
    expect(bytes.length, 18);
    expect(bytes.sublist(0, 4), [0x05, 0x00, 0x00, 0x80]);
    expect(bytes[16], 200);
    expect(bytes[17], 255);
    final decoded = GamepadPacket.decode(bytes);
    expect(decoded.buttons, packet.buttons);
    expect(decoded.lx, -32767);
    expect(decoded.ly, 32767);
    expect(decoded.rx, -1234);
    expect(decoded.ry, 4321);
    expect(decoded.tiltX, -32767);
    expect(decoded.tiltY, 32767);
    expect(decoded.lt, 200);
    expect(decoded.rt, 255);
  });

  test('encode clamps values into the wire ranges', () {
    final packet = GamepadPacket(lx: 99999, ly: -99999, rx: 40000, ry: -40000, tiltX: 50000, tiltY: -50000, lt: 999, rt: -10);
    final decoded = GamepadPacket.decode(packet.encode());
    expect(decoded.lx, 32767);
    expect(decoded.ly, -32768);
    expect(decoded.rx, 32767);
    expect(decoded.ry, -32768);
    expect(decoded.tiltX, 32767);
    expect(decoded.tiltY, -32768);
    expect(decoded.lt, 255);
    expect(decoded.rt, 0);
  });

  test('rumble packet decoding (6 bytes <HHH)', () {
    final bytes = Uint8List.fromList([12000 & 0xFF, 12000 >> 8, 45000 & 0xFF, 45000 >> 8, 350 & 0xFF, 350 >> 8]);
    final rumble = RumbleEvent.tryDecode(bytes)!;
    expect(rumble.weak, 12000);
    expect(rumble.strong, 45000);
    expect(rumble.durationMs, 350);
    expect(RumbleEvent.tryDecode(Uint8List(18)), isNull);
  });

  test('discovery reply parsing', () {
    final info = Protocol.decodeDiscovery('RGPONG {"port":5555,"name":"mint-pc","version":"1.0.0"}', '192.168.1.20');
    expect(info, isNotNull);
    expect(info!.ip, '192.168.1.20');
    expect(info.port, 5555);
    expect(info.name, 'mint-pc');
    final beacon = Protocol.decodeDiscovery('RGPBCN {"port":6000,"name":"pc"}', '10.0.0.5');
    expect(beacon!.port, 6000);
    expect(Protocol.decodeDiscovery('hello', '1.2.3.4'), isNull);
  });

  test('every profile has a full, non-overlapping control set', () {
    for (final profile in ProfileId.values) {
      final controls = defaultControls(profile);
      expect(controls.length, greaterThanOrEqualTo(8), reason: '${profile.name} controls');
      final ids = controls.map((c) => c.id).toSet();
      expect(ids.length, controls.length, reason: '${profile.name} ids must be unique');
      for (final c in controls) {
        expect(c.rect.left, inInclusiveRange(0.0, 1.0));
        expect(c.rect.top, inInclusiveRange(0.0, 1.0));
        expect(c.rect.right, inInclusiveRange(0.0, 1.0001));
        expect(c.rect.bottom, inInclusiveRange(0.0, 1.0001));
        expect(c.rect.width, greaterThan(0));
        expect(c.rect.height, greaterThan(0));
      }
    }
  });

  test('layout JSON round-trip keeps extra buttons and overrides', () {
    final layout = ProfileLayout();
    layout.overrides['a'] = ControlOverride(rect: Rect.fromLTWH(0.1, 0.2, 0.05, 0.1), opacity: 0.7, colorValue: 0xFF1D4ED8);
    layout.overrides['b'] = ControlOverride(removed: true);
    layout.extras.add(ControlDef(id: 'extra_1', kind: ControlKind.toggle, label: 'HORN', rect: Rect.fromLTWH(0.4, 0.4, 0.08, 0.15), bit: 17, isExtra: true));
    final restored = ProfileLayout.fromJson(layout.toJson());
    expect(restored.overrides['a']!.opacity, 0.7);
    expect(restored.overrides['b']!.removed, true);
    expect(restored.extras.single.label, 'HORN');
    expect(restored.extras.single.kind, ControlKind.toggle);
    expect(restored.extras.single.bit, 17);
  });
}
