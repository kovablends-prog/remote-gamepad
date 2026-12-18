import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_gamepad/controller.dart';
import 'package:remote_gamepad/models.dart';
import 'package:remote_gamepad/protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

ControlDef _toggle(String id, {int bit = -1}) =>
    ControlDef(id: id, kind: ControlKind.toggle, label: id, rect: Rect.zero, bit: bit);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The sensors_plus plugin talks to native code over these channels. Mock them
  // so unit tests do not raise MissingPluginException in the background.
  setUpAll(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'dev.fluttercommunity.plus/sensors/method',
      'dev.fluttercommunity.plus/sensors/accelerometer',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  late GamepadController c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    c = GamepadController(prefs);
    await c.init();
  });

  tearDown(() {
    c.dispose();
  });

  test('defaults: 60 Hz, gamepad profile, awake, haptics on', () {
    expect(c.settings.pollHz, 60);
    expect(c.profile, ProfileId.gamepad);
    expect(c.settings.keepAwake, true);
    expect(c.settings.buttonHaptics, true);
    expect(c.settings.gameRumble, true);
    expect(c.linkStatus, LinkStatus.searching);
    expect(c.statusText, 'Searching…');
  });

  test('gamepad profile: buttons, triggers, sticks compose into one packet', () {
    c.setButton(Bits.a, true);
    c.setButton(Bits.start, true);
    c.setButton(Bits.a, false);
    c.setTrigger('rt', 0.5);
    c.setTrigger('lt', 0.0);
    c.setAxis('lx', -1.0);
    c.setAxis('ly', 0.5);
    c.setAxis('rx', 0.25);
    c.setAxis('ry', -0.75);

    final p = c.debugCompose();
    expect(p.buttons & (1 << Bits.a), 0);
    expect(p.buttons & (1 << Bits.start), isNonZero);
    expect(p.buttons & (1 << Bits.rt), isNonZero, reason: 'RT analog > 0 sets RT click bit');
    expect(p.buttons & (1 << Bits.lt), 0);
    expect(p.rt, 128);
    expect(p.lt, 0);
    expect(p.lx, -32767);
    expect(p.ly, 16384);
    expect(p.rx, 8192);
    expect(p.ry, -24575);

    final bytes = p.encode();
    expect(bytes.length, 18);
    final decoded = GamepadPacket.decode(bytes);
    expect(decoded.lx, p.lx);
    expect(decoded.rt, 128);
  });

  test('toggle controls latch their bit and extra toggles work', () {
    c.toggleControl(_toggle('horn', bit: Bits.horn));
    expect(c.isToggle('horn'), true);
    expect(c.debugCompose().buttons & (1 << Bits.horn), isNonZero);
    c.toggleControl(_toggle('horn', bit: Bits.horn));
    expect(c.debugCompose().buttons & (1 << Bits.horn), 0);

    // Extra toggle added in the editor also latches.
    c.toggleControl(_toggle('extra_1', bit: Bits.nitro));
    expect(c.debugCompose().buttons & (1 << Bits.nitro), isNonZero);

    // Switching profile releases everything.
    c.setProfile(ProfileId.fps);
    expect(c.isToggle('horn'), false);
    expect(c.debugCompose().buttons, 0);
  });

  test('tilt math: zero, full deflection at 45 degrees, recenter', () {
    // Flat phone: no tilt.
    for (var i = 0; i < 30; i++) {
      c.tilt.processSample(0, 0, 9.81);
    }
    expect(c.tiltX, closeTo(0.0, 1e-6));
    expect(c.tiltY, closeTo(0.0, 1e-6));

    // Roll 45 degrees: atan2(4.9, 4.9) = 45 degrees -> full scale after smoothing.
    for (var i = 0; i < 40; i++) {
      c.tilt.processSample(0, 4.9, 4.9);
    }
    expect(c.tilt.roll, closeTo(1.0, 0.02));
    expect(c.tiltX, closeTo(1.0, 0.03));

    // Recenter makes the current posture neutral.
    c.recenterTilt();
    expect(c.tiltX, closeTo(0.0, 0.05));
    expect(c.settings.tiltZeroRoll, closeTo(c.tilt.rawRollAngle, 1e-9));

    // Returning the phone to flat is now a -45 degree tilt -> full negative.
    for (var i = 0; i < 40; i++) {
      c.tilt.processSample(0, 0, 9.81);
    }
    expect(c.tiltX, closeTo(-1.0, 0.03));
    c.settings.invertTiltX = true;
    expect(c.tiltX, closeTo(1.0, 0.03));
    c.settings.invertTiltX = false;
  });

  test('car profile: tilt steering, touch steering, tilt steer toggle', () {
    c.setProfile(ProfileId.car);
    // 45 degree roll -> full left/right on LX.
    for (var i = 0; i < 60; i++) {
      c.tilt.processSample(0, 4.9, 4.9);
    }
    expect(c.debugCompose().lx, closeTo(32767, 900));

    // Touch steering wins while the finger is on the wheel.
    c.setSteerTouch(-0.5, true);
    expect(c.debugCompose().lx, closeTo(-16384, 2));
    c.setSteerTouch(0.0, false);
    expect(c.debugCompose().lx, greaterThan(30000));

    // Turning tilt steering off returns the wheel to center.
    c.toggleControl(_toggle('car_tilt_steer'));
    expect(c.debugCompose().lx, 0);
    c.toggleControl(_toggle('car_tilt_steer'));
    expect(c.debugCompose().lx, greaterThan(30000));
  });

  test('truck profile applies the wider-lock steering curve', () {
    c.setProfile(ProfileId.truck);
    c.setSteerTouch(0.5, true);
    final expected = (math.pow(0.5, 1.35) * 32767).round();
    expect(c.debugCompose().lx, closeTo(expected, 3));
    c.setSteerTouch(1.0, true);
    expect(c.debugCompose().lx, 32767);
  });

  test('flight profile: touch-stick mode, rudder, look priority', () {
    c.setProfile(ProfileId.flight);
    // Default is tilt-to-fly; no tilt -> no stick input.
    for (var i = 0; i < 20; i++) {
      c.tilt.processSample(0, 0, 9.81);
    }
    c.recenterTilt();
    expect((c.debugCompose().lx, c.debugCompose().ly), (0, 0));

    c.toggleControl(_toggle('flight_touch_stick'));
    c.setAxis('lx', 0.25);
    c.setAxis('ly', -0.5);
    var p = c.debugCompose();
    expect(p.lx, 8192);
    expect(p.ly, -16384);

    // Rudder drives RX when the look stick is idle.
    c.setAxis('rudder', -1.0);
    p = c.debugCompose();
    expect(p.rx, -32767);
    expect(p.ry, 0);

    // The look stick takes over RX/RY while deflected.
    c.setLook(0.5, -0.25);
    p = c.debugCompose();
    expect(p.rx, 16384);
    expect(p.ry, -8192);
    c.setLook(0, 0);
    expect(c.debugCompose().rx, -32767);
  });

  test('fps profile: gyro fine aim accumulates while a stick or pad aims', () async {
    c.setProfile(ProfileId.fps);
    for (var i = 0; i < 40; i++) {
      c.tilt.processSample(0, 4.9, 4.9);
    }
    // Gyro off: aim stays centered.
    c.debugCompose();
    expect(c.debugCompose().rx, 0);

    c.toggleControl(_toggle('fps_gyro_aim'));
    c.debugCompose();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final p = c.debugCompose();
    expect(p.rx, greaterThan(0), reason: 'gyro aim moved the camera right');
    expect(p.tiltX, greaterThan(0), reason: 'tilt fields stay populated');

    // Recenter clears the accumulated gyro aim.
    c.recenterTilt();
    expect(c.debugCompose().rx, closeTo(0, 2000));
  });

  test('hardware passthrough merges buttons and strongest axes', () {
    c.setAxis('lx', -0.2);
    c.setButton(Bits.x, true);
    c.hw.buttons = (1 << Bits.b) | (1 << Bits.dpadUp);
    c.hw.lx = 0.8;
    c.hw.ly = 0.1;
    c.hw.rt = 0.9;
    c.hw.lt = 0.1;

    final p = c.debugCompose();
    expect(p.buttons & (1 << Bits.x), isNonZero);
    expect(p.buttons & (1 << Bits.b), isNonZero);
    expect(p.buttons & (1 << Bits.dpadUp), isNonZero);
    expect(p.lx, closeTo(26214, 1), reason: 'hardware stick (0.8) beats the phone stick (-0.2)');
    expect(p.ly, 3277);
    expect(p.rt, 230);
    expect(p.lt, 26);
    c.hw.reset();
  });

  test('layout overrides and extra controls are applied to the effective list', () {
    const profile = ProfileId.gamepad;
    final before = c.effectiveControls(profile);
    final a = before.firstWhere((d) => d.id == 'a');
    c.updateControlSlot(profile, 'a', rect: const Rect.fromLTWH(0.5, 0.5, 0.1, 0.2), opacity: 0.6, colorValue: 0xFF047857);
    c.updateControlSlot(profile, 'b', rect: const Rect.fromLTWH(0.0, 0.0, 0.05, 0.1));
    c.removeControl(profile, 'b');
    final extra = c.addExtraControl(profile, toggle: true, label: 'HORN', bit: Bits.horn);

    final after = c.effectiveControls(profile);
    final a2 = after.firstWhere((d) => d.id == 'a');
    expect(a2.rect, isNot(a.rect));
    expect(a2.opacity, 0.6);
    expect(a2.colorValue, 0xFF047857);
    expect(after.any((d) => d.id == 'b'), false);
    expect(after.any((d) => d.id == extra.id), true);
    expect(after.firstWhere((d) => d.id == extra.id).label, 'HORN');

    c.resetLayout(profile);
    final reset = c.effectiveControls(profile);
    expect(reset.any((d) => d.id == 'b'), true);
    expect(reset.any((d) => d.isExtra), false);
    expect(reset.firstWhere((d) => d.id == 'a').rect, a.rect);
  });

  test('settings changes clamp values and update the poll loop rate', () {
    c.updateSettings(() {
      c.settings.pollHz = 999;
      c.settings.keepAwake = false;
      c.settings.buttonHaptics = false;
    });
    expect(c.settings.pollHz, 60);
    c.updateSettings(() => c.settings.pollHz = 120);
    expect(c.settings.pollHz, 120);
    c.setTuning('tiltSensitivity', 99);
    expect(c.settings.tiltSensitivity, 2.0);
    c.setTuning('tiltDeadzone', -5);
    expect(c.settings.tiltDeadzone, 0.0);
  });

  test('manual connect validates the address and changes link state', () {
    expect(() => c.connectManual('not-an-ip'), throwsFormatException);
    c.connectManual('192.168.1.50');
    expect(c.net.manual, true);
    expect(c.net.targetIp, '192.168.1.50');
    expect(c.settings.manualHost, '192.168.1.50');
    expect(c.settings.autoConnect, false);
    expect(c.linkStatus, LinkStatus.connecting);
    expect(c.statusText, 'Connecting…');
    c.autoDiscover();
    expect(c.net.manual, false);
    expect(c.net.targetIp, isNull);
    expect(c.linkStatus, LinkStatus.searching);
  });
}
