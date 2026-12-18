import 'dart:ui';

import 'models.dart';
import 'protocol.dart';

/// Design canvas: 1600 x 720. Slots are stored normalised (0..1) so they
/// scale to any landscape screen.
Rect d(double x, double y, double w, double h) =>
    Rect.fromLTWH(x / 1600, y / 720, w / 1600, h / 720);

const int cSlate = 0xFF263449;
const int cCyan = 0xFF0E7490;
const int cBlue = 0xFF1D4ED8;
const int cViolet = 0xFF6D28D9;
const int cGreen = 0xFF047857;
const int cAmber = 0xFFB45309;
const int cRed = 0xFFB91C1C;
const int cPink = 0xFFBE185D;
const int cTeal = 0xFF0F766E;
const int cOrange = 0xFFC2410C;

ControlDef _btn(
  String id,
  String label,
  int bit,
  Rect rect, {
  int color = cSlate,
  Map<String, dynamic> extra = const {},
}) =>
    ControlDef(id: id, kind: ControlKind.button, label: label, bit: bit, rect: rect, colorValue: color, extra: extra);

ControlDef _tog(
  String id,
  String label,
  int bit,
  Rect rect, {
  int color = cSlate,
}) =>
    ControlDef(id: id, kind: ControlKind.toggle, label: label, bit: bit, rect: rect, colorValue: color);

ControlDef _stick(String id, String target, Rect rect, {bool floating = false, String label = ''}) => ControlDef(
      id: id,
      kind: ControlKind.stick,
      label: label,
      rect: rect,
      colorValue: cCyan,
      extra: {'target': target, 'floating': floating},
    );

ControlDef _trigger(String id, String trigger, String label, Rect rect, {bool hold = false}) => ControlDef(
      id: id,
      kind: hold ? ControlKind.lever : ControlKind.pedal,
      label: label,
      rect: rect,
      colorValue: trigger == 'rt' ? cGreen : cRed,
      extra: {'trigger': trigger, 'hold': hold},
    );

ControlDef _recenter(String id, Rect rect) => ControlDef(
      id: id,
      kind: ControlKind.button,
      label: 'RECENTER TILT',
      rect: rect,
      colorValue: cTeal,
      extra: {'action': 'recenter'},
    );

ControlDef _tiltSteerToggle(String id, Rect rect) => ControlDef(
      id: id,
      kind: ControlKind.toggle,
      label: 'TILT STEER',
      rect: rect,
      colorValue: cTeal,
      extra: {'local': true},
    );

ControlDef _sensitivitySlider(String id, Rect rect) => ControlDef(
      id: id,
      kind: ControlKind.hSlider,
      label: 'SENSITIVITY',
      rect: rect,
      colorValue: cCyan,
      extra: {'setting': 'tiltSensitivity', 'min': 0.3, 'max': 2.0},
    );

ControlDef _deadzoneSlider(String id, Rect rect) => ControlDef(
      id: id,
      kind: ControlKind.hSlider,
      label: 'DEADZONE',
      rect: rect,
      colorValue: cCyan,
      extra: {'setting': 'tiltDeadzone', 'min': 0.0, 'max': 0.3},
    );

/// Default controls for each preset profile (before user layout changes).
List<ControlDef> defaultControls(ProfileId profile) {
  switch (profile) {
    case ProfileId.gamepad:
      return _gamepadControls();
    case ProfileId.car:
      return _carControls();
    case ProfileId.truck:
      return _truckControls();
    case ProfileId.flight:
      return _flightControls();
    case ProfileId.fps:
      return _fpsControls();
  }
}

List<ControlDef> _gamepadControls() => [
      // D-pad + left stick
      const ControlDef(id: 'dpad', kind: ControlKind.dpad, label: 'D-PAD', rect: Rect.fromLTWH(60 / 1600, 300 / 720, 190 / 1600, 190 / 720), colorValue: cSlate),
      _stick('lstick', 'left', d(280, 318, 220, 220)),
      _btn('l3', 'L3', Bits.l3, d(280, 560, 100, 46), color: cSlate),
      // Triggers + bumpers
      _trigger('lt', 'lt', 'LT', d(52, 76, 84, 150)),
      _btn('lb', 'LB', Bits.lb, d(150, 86, 130, 70), color: cViolet),
      _btn('rb', 'RB', Bits.rb, d(1320, 86, 130, 70), color: cViolet),
      _trigger('rt', 'rt', 'RT', d(1464, 76, 84, 150)),
      // Center buttons
      _btn('back', 'BACK', Bits.back, d(630, 80, 104, 54)),
      _btn('guide', 'HOME', Bits.guide, d(748, 80, 104, 54), color: cTeal),
      _btn('start', 'START', Bits.start, d(866, 80, 104, 54)),
      // Face buttons (Xbox diamond: Y top, X left, B right, A bottom)
      _btn('y', 'Y', Bits.y, d(1382, 330, 96, 96), color: cAmber),
      _btn('x', 'X', Bits.x, d(1318, 398, 96, 96), color: cBlue),
      _btn('b', 'B', Bits.b, d(1446, 398, 96, 96), color: cRed),
      _btn('a', 'A', Bits.a, d(1382, 466, 96, 96), color: cGreen),
      // Right stick
      _stick('rstick', 'right', d(1010, 380, 220, 220)),
      _btn('r3', 'R3', Bits.r3, d(1070, 612, 100, 46), color: cSlate),
    ];

List<ControlDef> _carControls() => [
      ControlDef(
        id: 'wheel',
        kind: ControlKind.wheel,
        label: 'STEERING WHEEL',
        rect: d(380, 150, 400, 400),
        colorValue: cCyan,
        extra: const {'maxDeg': 180, 'curve': 1.0},
      ),
      _trigger('throttle', 'rt', 'THROTTLE', d(1390, 150, 112, 430)),
      _trigger('brake', 'lt', 'BRAKE', d(1250, 150, 112, 430)),
      _tiltSteerToggle('car_tilt_steer', d(208, 470, 132, 60)),
      _recenter('recenter', d(60, 470, 140, 60)),
      _sensitivitySlider('sens', d(52, 546, 294, 54)),
      _deadzoneSlider('dead', d(52, 608, 294, 54)),
      _btn('gear_up', 'GEAR +', Bits.gearUp, d(820, 74, 100, 56), color: cGreen),
      _btn('gear_down', 'GEAR -', Bits.gearDown, d(930, 74, 100, 56), color: cAmber),
      _tog('lights', 'LIGHTS', Bits.lights, d(1040, 74, 98, 56)),
      _tog('camera', 'CAMERA', Bits.camera, d(1146, 74, 98, 56)),
      _btn('nitro', 'NITRO', Bits.nitro, d(800, 590, 92, 100), color: cPink),
      _btn('handbrake', 'HANDBRAKE', Bits.handbrake, d(900, 592, 160, 98), color: cRed),
      _btn('horn', 'HORN', Bits.horn, d(1070, 592, 100, 98), color: cAmber),
    ];

List<ControlDef> _truckControls() => [
      ControlDef(
        id: 'wheel',
        kind: ControlKind.wheel,
        label: 'STEERING WHEEL',
        rect: d(450, 160, 420, 420),
        colorValue: cCyan,
        extra: const {'maxDeg': 450, 'curve': 1.35},
      ),
      _trigger('throttle', 'rt', 'THROTTLE', d(1450, 140, 100, 440)),
      _trigger('brake', 'lt', 'BRAKE', d(1330, 140, 100, 440)),
      // Indicator / switch bank (dashboard style).
      _tog('sig_left', 'SIG ◀', Bits.dpadLeft, d(34, 72, 114, 60), color: cAmber),
      _tog('sig_right', 'SIG ▶', Bits.dpadRight, d(156, 72, 114, 60), color: cAmber),
      _tog('hazard', 'HAZARD', Bits.reload, d(278, 72, 114, 60), color: cAmber),
      _tog('high_beam', 'HIGH BEAM', Bits.landingGear, d(34, 140, 114, 60), color: cBlue),
      _tog('wipers', 'WIPERS', Bits.wipers, d(156, 140, 114, 60), color: cBlue),
      _tog('engine', 'ENGINE', Bits.airbrake, d(278, 140, 114, 60), color: cRed),
      _tog('park_brake', 'PARK BRK', Bits.handbrake, d(34, 208, 114, 60), color: cRed),
      _tog('cruise', 'CRUISE', Bits.cruise, d(156, 208, 114, 60), color: cGreen),
      _tog('lights', 'LIGHTS', Bits.lights, d(278, 208, 114, 60), color: cSlate),
      _btn('range', 'RANGE', Bits.flapsUp, d(34, 276, 114, 60), color: cViolet),
      _btn('splitter', 'SPLITTER', Bits.flapsDown, d(156, 276, 114, 60), color: cViolet),
      _btn('horn', 'HORN', Bits.horn, d(278, 276, 114, 60), color: cAmber),
      _tog('camera', 'CAMERA', Bits.camera, d(34, 344, 114, 60), color: cSlate),
      _btn('nitro', 'NITRO', Bits.nitro, d(156, 344, 114, 60), color: cPink),
      // Steering helpers + tuning.
      _recenter('recenter', d(60, 470, 140, 60)),
      _tiltSteerToggle('truck_tilt_steer', d(208, 470, 132, 60)),
      _sensitivitySlider('sens', d(52, 546, 294, 54)),
      _deadzoneSlider('dead', d(52, 608, 294, 54)),
      _btn('gear_up', 'GEAR +', Bits.gearUp, d(1110, 592, 100, 92), color: cGreen),
      _btn('gear_down', 'GEAR -', Bits.gearDown, d(1220, 592, 100, 92), color: cAmber),
      _btn('handbrake_momentary', 'HANDBRAKE', Bits.handbrake, d(900, 600, 150, 84), color: cRed),
    ];

List<ControlDef> _flightControls() => [
      ControlDef(
        id: 'flight_touch_stick',
        kind: ControlKind.toggle,
        label: 'TILT / TOUCH',
        rect: d(60, 150, 200, 58),
        colorValue: cTeal,
        extra: const {'local': true},
      ),
      _recenter('recenter', d(60, 220, 200, 54)),
      _stick('stick_left', 'left', d(60, 300, 200, 200), label: 'STICK'),
      _trigger('throttle', 'rt', 'THROTTLE', d(1450, 130, 100, 470), hold: true),
      _btn('fire', 'FIRE', Bits.a, d(1130, 76, 140, 110), color: cRed),
      _tog('view', 'VIEW', Bits.camera, d(1300, 76, 110, 60)),
      _tog('gear', 'GEAR', Bits.landingGear, d(1300, 146, 110, 60)),
      _tog('airbrake', 'AIRBRAKE', Bits.airbrake, d(1300, 216, 110, 60), color: cRed),
      _btn('trim_up', 'TRIM +', Bits.gearUp, d(1040, 280, 100, 56), color: cGreen),
      _btn('trim_down', 'TRIM -', Bits.gearDown, d(1148, 280, 100, 56), color: cAmber),
      _btn('flaps_up', 'FLAPS +', Bits.flapsUp, d(1040, 344, 100, 54), color: cViolet),
      _btn('flaps_down', 'FLAPS -', Bits.flapsDown, d(1148, 344, 100, 54), color: cViolet),
      _stick('look', 'look', d(1050, 420, 190, 190), label: 'LOOK'),
      _btn('brakes', 'BRAKES', Bits.lt, d(1290, 596, 140, 86), color: cRed, extra: const {'analog': 'lt'}),
      _btn('rudder_left', 'RUD ◀', -1, d(420, 640, 90, 54), color: cCyan, extra: const {'action': 'rudder_left'}),
      ControlDef(
        id: 'rudder',
        kind: ControlKind.hSlider,
        label: 'RUDDER',
        rect: d(520, 640, 360, 54),
        colorValue: cCyan,
        extra: const {'rudder': true},
      ),
      _btn('rudder_right', 'RUD ▶', -1, d(890, 640, 90, 54), color: cCyan, extra: const {'action': 'rudder_right'}),
    ];

List<ControlDef> _fpsControls() => [
      _stick('move', 'left', d(60, 250, 280, 330), floating: true, label: 'MOVE'),
      ControlDef(
        id: 'look',
        kind: ControlKind.lookPad,
        label: 'AIM / LOOK',
        rect: d(830, 160, 540, 420),
        colorValue: cCyan,
      ),
      ControlDef(
        id: 'fps_gyro_aim',
        kind: ControlKind.toggle,
        label: 'GYRO AIM',
        rect: d(450, 84, 130, 56),
        colorValue: cTeal,
        extra: const {'local': true},
      ),
      _btn('swap', 'SWAP', Bits.y, d(590, 84, 110, 56), color: cAmber),
      _btn('grenade', 'GRENADE', Bits.rb, d(710, 84, 120, 56), color: cViolet),
      _recenter('recenter', d(840, 84, 130, 56)),
      _btn('prone', 'PRONE', Bits.dpadDown, d(980, 84, 110, 56)),
      _btn('reload', 'RELOAD', Bits.x, d(370, 600, 120, 80), color: cBlue),
      _btn('sprint', 'SPRINT', Bits.lb, d(500, 600, 110, 80), color: cViolet),
      _btn('jump', 'JUMP', Bits.a, d(620, 590, 100, 95), color: cGreen),
      _btn('crouch', 'CROUCH', Bits.b, d(730, 590, 100, 95), color: cRed),
      _btn('ads', 'ADS', Bits.lt, d(1390, 300, 130, 110), color: cTeal, extra: const {'analog': 'lt'}),
      _btn('fire', 'FIRE', Bits.rt, d(1390, 430, 150, 140), color: cRed, extra: const {'analog': 'rt'}),
      _btn('melee', 'MELEE', Bits.r3, d(1250, 600, 120, 80), color: cSlate),
    ];
