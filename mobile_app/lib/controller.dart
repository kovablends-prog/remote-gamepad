import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'input/hardware_gamepad.dart';
import 'input/tilt_sensor.dart';
import 'models.dart';
import 'net/gamepad_net.dart';
import 'profiles.dart';
import 'protocol.dart';

enum LinkStatus { searching, connecting, connected, reconnect, offline }

/// Central state: input channels, 60-120 Hz sender loop, layouts, settings.
class GamepadController extends ChangeNotifier {
  GamepadController(this.prefs);

  final SharedPreferences prefs;

  late AppSettings settings;
  final Map<ProfileId, ProfileLayout> layouts = {};

  ProfileId profile = ProfileId.gamepad;
  final GamepadNet net = GamepadNet();
  final TiltSensor tilt = TiltSensor();
  final HardwareState hw = HardwareState();

  bool editMode = false;
  String? selectedControlId;
  bool initialized = false;

  /// Touch steering value while a finger rotates the wheel.
  double steerTouch = 0.0;
  bool steerTouchActive = false;

  /// Tilt values after sensitivity, invert, deadzone (for live widgets).
  final ValueNotifier<double> tiltRollN = ValueNotifier<double>(0);
  final ValueNotifier<double> tiltPitchN = ValueNotifier<double>(0);

  static const Map<String, bool> _localDefaults = {
    'car_tilt_steer': true,
    'truck_tilt_steer': true,
    'flight_touch_stick': false,
    'fps_gyro_aim': false,
  };

  // Output channels (all values are normalised: sticks/rudder -1..1, triggers 0..1).
  final Set<int> _held = {};
  final Map<String, bool> _toggles = {};
  final Map<String, int> _toggleBitByControl = {};
  final Map<String, double> _trigger01 = {'lt': 0.0, 'rt': 0.0};
  final Map<String, double> _axes = {
    'lx': 0.0, 'ly': 0.0, 'rx': 0.0, 'ry': 0.0, 'lookX': 0.0, 'lookY': 0.0, 'rudder': 0.0,
  };
  bool _lookActive = false;
  double gyroAccumX = 0.0;
  double gyroAccumY = 0.0;

  Timer? _loopTimer;
  Timer? _statusTimer;
  DateTime? _lastTick;
  bool _packetSentOnce = false;

  // -- lifecycle -----------------------------------------------------------
  Future<void> init() async {
    settings = AppSettings();
    final rawSettings = prefs.getString('rg_settings');
    if (rawSettings != null) {
      try {
        settings = AppSettings.fromJson((jsonDecode(rawSettings) as Map).cast<String, dynamic>());
      } catch (_) {
        settings = AppSettings();
      }
    }
    final rawLayouts = prefs.getString('rg_layouts');
    if (rawLayouts != null) {
      try {
        final decoded = jsonDecode(rawLayouts);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            final id = ProfileId.values.where((p) => p.name == key.toString());
            if (id.isNotEmpty && value is Map) {
              layouts[id.first] = ProfileLayout.fromJson(value.cast<String, dynamic>());
            }
          });
        }
      } catch (_) {}
    }
    profile = ProfileId.values.firstWhere(
      (p) => p.name == settings.lastProfile,
      orElse: () => ProfileId.gamepad,
    );

    tilt.setZero(settings.tiltZeroRoll, settings.tiltZeroPitch);
    tilt.onSample = _onTiltSample;
    tilt.start();

    net.onChange = notifyListeners;
    net.onRumble = _onRumble;
    await net.start();
    if (!settings.autoConnect && settings.manualHost != null && settings.manualHost!.isNotEmpty) {
      try {
        net.connectManual(settings.manualHost!);
      } on FormatException {
        net.autoDiscover();
      }
    }

    startHardwareGamepad(hw);
    _applyWakelock();
    _startLoop();
    _statusTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!editMode) notifyListeners();
    });
    initialized = true;
    notifyListeners();
  }

  void _startLoop() {
    _loopTimer?.cancel();
    final periodMicros = (1000000 / settings.pollHz).round();
    _loopTimer = Timer.periodic(Duration(microseconds: periodMicros), (_) => _tick());
  }

  void _tick() {
    if (!net.hasTarget) return;
    final packet = _composePacket();
    net.send(packet.encode());
    _packetSentOnce = true;
  }

  @override
  void dispose() {
    _loopTimer?.cancel();
    _statusTimer?.cancel();
    tilt.onSample = null;
    tilt.stop();
    stopHardwareGamepad();
    net.stop();
    tiltRollN.dispose();
    tiltPitchN.dispose();
    try {
      WakelockPlus.disable().catchError((Object _) {});
    } catch (_) {}
    super.dispose();
  }

  Future<void> _applyWakelock() async {
    try {
      if (settings.keepAwake) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {}
  }

  // -- connection ----------------------------------------------------------
  LinkStatus get linkStatus {
    if (!net.hasTarget) return LinkStatus.searching;
    if (net.isRecent) return LinkStatus.connected;
    if (net.everConnected) return LinkStatus.reconnect;
    return LinkStatus.connecting;
  }

  bool get isConnected => linkStatus == LinkStatus.connected;

  String get statusText {
    switch (linkStatus) {
      case LinkStatus.connected:
        final ms = net.pingMs;
        return ms == null ? 'Connected' : 'Connected · $ms ms';
      case LinkStatus.reconnect:
        return 'Reconnect…';
      case LinkStatus.connecting:
        return 'Connecting…';
      case LinkStatus.searching:
        return 'Searching…';
      case LinkStatus.offline:
        return 'Offline';
    }
  }

  void connectManual(String host) {
    net.connectManual(host);
    settings.manualHost = host.trim();
    settings.autoConnect = false;
    _saveSettings();
    hapticTap();
    notifyListeners();
  }

  void autoDiscover() {
    net.autoDiscover();
    settings.autoConnect = true;
    _saveSettings();
    hapticTap();
    notifyListeners();
  }

  void _onRumble(RumbleEvent event) {
    if (!settings.gameRumble) return;
    final strength = math.max(event.weak, event.strong);
    if (strength <= 0) return;
    if (strength > 40000) {
      HapticFeedback.heavyImpact();
    } else if (strength > 15000) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.lightImpact();
    }
  }

  // -- profile / settings --------------------------------------------------
  void setProfile(ProfileId next) {
    if (profile == next) return;
    profile = next;
    resetInputs();
    editMode = false;
    selectedControlId = null;
    settings.lastProfile = next.name;
    _saveSettings();
    hapticTap();
    notifyListeners();
  }

  void updateSettings(VoidCallback change) {
    change();
    if (![60, 90, 120].contains(settings.pollHz)) settings.pollHz = 60;
    _saveSettings();
    _startLoop();
    _applyWakelock();
    notifyListeners();
  }

  void _saveSettings() {
    prefs.setString('rg_settings', jsonEncode(settings.toJson()));
  }

  void _saveLayouts() {
    prefs.setString(
      'rg_layouts',
      jsonEncode(layouts.map((key, value) => MapEntry(key.name, value.toJson()))),
    );
  }

  // -- layout --------------------------------------------------------------
  List<ControlDef> effectiveControls(ProfileId forProfile) {
    final layout = layouts[forProfile];
    final result = <ControlDef>[];
    for (final def in defaultControls(forProfile)) {
      final ov = layout?.overrides[def.id];
      if (ov != null && ov.removed) continue;
      result.add(def.copyWith(
        rect: ov?.rect ?? def.rect,
        opacity: ov?.opacity ?? def.opacity,
        colorValue: ov?.colorValue ?? def.colorValue,
      ));
    }
    if (layout != null) result.addAll(layout.extras);
    return result;
  }

  ProfileLayout _layoutFor(ProfileId p) => layouts.putIfAbsent(p, () => ProfileLayout());

  /// Updates one on-screen setting without restarting the send loop.
  void setTuning(String key, double value) {
    if (key == 'tiltSensitivity') {
      settings.tiltSensitivity = value.clamp(0.3, 2.0);
    } else if (key == 'tiltDeadzone') {
      settings.tiltDeadzone = value.clamp(0.0, 0.3);
    } else {
      return;
    }
    _saveSettings();
  }

  /// Persists the layout (call after a drag/resize gesture ends).
  void saveLayoutsNow() {
    _saveLayouts();
    notifyListeners();
  }

  void updateControlSlot(ProfileId p, String id, {Rect? rect, double? opacity, int? colorValue, bool save = true}) {
    final layout = _layoutFor(p);
    final def = effectiveControls(p).where((d) => d.id == id).firstOrNull;
    if (def == null) return;
    if (def.isExtra) {
      final index = layout.extras.indexWhere((d) => d.id == id);
      if (index >= 0) {
        layout.extras[index] = layout.extras[index].copyWith(
          rect: rect,
          opacity: opacity,
          colorValue: colorValue,
        );
      }
    } else {
      final ov = layout.overrides.putIfAbsent(id, () => ControlOverride());
      if (rect != null) ov.rect = rect;
      if (opacity != null) ov.opacity = opacity;
      if (colorValue != null) ov.colorValue = colorValue;
    }
    if (save) _saveLayouts();
  }

  void removeControl(ProfileId p, String id) {
    final layout = _layoutFor(p);
    layout.extras.removeWhere((d) => d.id == id);
    final isBase = defaultControls(p).any((d) => d.id == id);
    if (isBase) {
      layout.overrides.putIfAbsent(id, () => ControlOverride()).removed = true;
    }
    if (selectedControlId == id) selectedControlId = null;
    _saveLayouts();
    notifyListeners();
  }

  ControlDef addExtraControl(ProfileId p, {required bool toggle, required String label, required int bit}) {
    final layout = _layoutFor(p);
    final id = 'extra_${DateTime.now().microsecondsSinceEpoch}';
    final def = ControlDef(
      id: id,
      kind: toggle ? ControlKind.toggle : ControlKind.button,
      label: label,
      bit: bit,
      rect: Rect.fromLTWH(0.44, 0.42, 0.075, 0.16),
      colorValue: toggle ? cTeal : cViolet,
      isExtra: true,
      extra: toggle ? const {'toggle': true} : const {},
    );
    layout.extras.add(def);
    _saveLayouts();
    selectedControlId = id;
    notifyListeners();
    return def;
  }

  void resetLayout(ProfileId p) {
    layouts.remove(p);
    selectedControlId = null;
    _saveLayouts();
    notifyListeners();
  }

  void setEditMode(bool on) {
    editMode = on;
    if (!on) selectedControlId = null;
    notifyListeners();
  }

  void selectControl(String? id) {
    selectedControlId = id;
    notifyListeners();
  }

  // -- input channels ------------------------------------------------------
  bool isToggle(String id) => _toggles[id] ?? _localDefaults[id] ?? false;

  void hapticTap() {
    if (!settings.buttonHaptics) return;
    HapticFeedback.lightImpact();
  }

  void setButton(int bit, bool down) {
    if (bit < 0) return;
    if (down) {
      if (_held.add(bit)) hapticTap();
    } else {
      _held.remove(bit);
    }
  }

  void setTrigger(String name, double value01) {
    final v = value01.clamp(0.0, 1.0);
    final previous = _trigger01[name] ?? 0.0;
    _trigger01[name] = v;
    if (previous <= 0.04 && v > 0.04) hapticTap();
  }

  void setAxis(String name, double value) {
    if (!_axes.containsKey(name)) return;
    _axes[name] = value.clamp(-1.0, 1.0);
  }

  void setLook(double x, double y) {
    _axes['lookX'] = x.clamp(-1.0, 1.0);
    _axes['lookY'] = y.clamp(-1.0, 1.0);
    _lookActive = x.abs() > 0.001 || y.abs() > 0.001;
  }

  void setRudder(double value) {
    _axes['rudder'] = value.clamp(-1.0, 1.0);
  }

  void setSteerTouch(double value, bool active) {
    steerTouch = active ? value.clamp(-1.0, 1.0) : 0.0;
    steerTouchActive = active;
  }

  void toggleControl(ControlDef def) {
    final next = !isToggle(def.id);
    _toggles[def.id] = next;
    if (def.bit >= 0) {
      _toggleBitByControl[def.id] = def.bit;
    }
    if (next && def.id == 'fps_gyro_aim') {
      gyroAccumX = 0.0;
      gyroAccumY = 0.0;
    }
    hapticTap();
    notifyListeners();
  }

  void runAction(String action, {required bool down}) {
    switch (action) {
      case 'recenter':
        if (down) recenterTilt();
      case 'rudder_left':
        setRudder(down ? -1.0 : 0.0);
      case 'rudder_right':
        setRudder(down ? 1.0 : 0.0);
    }
  }

  void recenterTilt() {
    tilt.recenter();
    settings.tiltZeroRoll = tilt.zeroRoll;
    settings.tiltZeroPitch = tilt.zeroPitch;
    gyroAccumX = 0.0;
    gyroAccumY = 0.0;
    _saveSettings();
    hapticTap();
    notifyListeners();
  }

  void resetInputs() {
    _held.clear();
    _toggles.clear();
    _toggleBitByControl.clear();
    for (final key in _trigger01.keys.toList()) {
      _trigger01[key] = 0.0;
    }
    for (final key in _axes.keys.toList()) {
      _axes[key] = 0.0;
    }
    _lookActive = false;
    steerTouch = 0.0;
    steerTouchActive = false;
    gyroAccumX = 0.0;
    gyroAccumY = 0.0;
  }

  // -- tilt ----------------------------------------------------------------
  void _onTiltSample() {
    tiltRollN.value = tiltX;
    tiltPitchN.value = tiltY;
  }

  double _applyTilt(double raw, bool invert, double sensitivity, double deadzone) {
    var v = raw * sensitivity;
    if (invert) v = -v;
    final a = v.abs();
    if (a <= deadzone || a == 0) return 0.0;
    final scaled = ((a - deadzone) / (1.0 - deadzone)).clamp(0.0, 1.0);
    return v.isNegative ? -scaled : scaled;
  }

  /// Normalised tilt X (roll / steer), -1..1.
  double get tiltX => _applyTilt(tilt.roll, settings.invertTiltX, settings.tiltSensitivity, settings.tiltDeadzone);

  /// Normalised tilt Y (pitch), -1..1.
  double get tiltY => _applyTilt(tilt.pitch, settings.invertTiltY, settings.tiltSensitivity, settings.tiltDeadzone);

  bool get steerTiltEnabled {
    if (profile == ProfileId.car) return isToggle('car_tilt_steer');
    if (profile == ProfileId.truck) return isToggle('truck_tilt_steer');
    return true;
  }

  /// Raw steering value shown on the wheel (-1..1): touch wins over tilt.
  double get currentSteer {
    if (steerTouchActive) return steerTouch;
    return steerTiltEnabled ? tiltX.clamp(-1.0, 1.0) : 0.0;
  }

  // -- packet composition --------------------------------------------------
  static double _curve(double v, double gamma) {
    final a = v.abs().clamp(0.0, 1.0);
    final curved = math.pow(a, gamma).toDouble();
    return v.isNegative ? -curved : curved;
  }

  GamepadPacket _composePacket() {
    final now = DateTime.now();
    final dt = _lastTick == null
        ? 0.016
        : (now.difference(_lastTick!).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = now;

    final roll = tiltX;
    final pitch = tiltY;
    double lx = 0, ly = 0, rx = 0, ry = 0;

    switch (profile) {
      case ProfileId.gamepad:
        lx = _axes['lx']!;
        ly = _axes['ly']!;
        rx = _axes['rx']!;
        ry = _axes['ry']!;
      case ProfileId.car:
      case ProfileId.truck:
        final raw = steerTouchActive ? steerTouch : (steerTiltEnabled ? roll : 0.0);
        lx = _curve(raw, profile == ProfileId.truck ? 1.35 : 1.0);
      case ProfileId.flight:
        if (isToggle('flight_touch_stick')) {
          lx = _axes['lx']!;
          ly = _axes['ly']!;
        } else {
          lx = roll;
          ly = pitch;
        }
        rx = _lookActive ? _axes['lookX']! : _axes['rudder']!;
        ry = _lookActive ? _axes['lookY']! : 0.0;
      case ProfileId.fps:
        if (isToggle('fps_gyro_aim')) {
          gyroAccumX = (gyroAccumX + roll * 2.2 * dt).clamp(-1.0, 1.0);
          gyroAccumY = (gyroAccumY + pitch * 2.2 * dt).clamp(-1.0, 1.0);
        }
        rx = (_axes['lookX']! + gyroAccumX).clamp(-1.0, 1.0);
        ry = (_axes['lookY']! + gyroAccumY).clamp(-1.0, 1.0);
        lx = _axes['lx']!;
        ly = _axes['ly']!;
    }

    var buttons = 0;
    for (final bit in _held) {
      buttons |= 1 << bit;
    }
    for (final entry in _toggleBitByControl.entries) {
      if (isToggle(entry.key)) buttons |= 1 << entry.value;
    }

    var lt = _trigger01['lt']!;
    var rt = _trigger01['rt']!;
    if (lt > 0.04) buttons |= 1 << Bits.lt;
    if (rt > 0.04) buttons |= 1 << Bits.rt;

    // Bluetooth / USB controller passthrough: merge with the phone input.
    if (hw.isActive) {
      buttons |= hw.buttons;
      if (hw.lx.abs() > lx.abs()) lx = hw.lx;
      if (hw.ly.abs() > ly.abs()) ly = hw.ly;
      if (hw.rx.abs() > rx.abs()) rx = hw.rx;
      if (hw.ry.abs() > ry.abs()) ry = hw.ry;
      if (hw.lt > lt) lt = hw.lt;
      if (hw.rt > rt) rt = hw.rt;
    }

    int i16(double v) => (v.clamp(-1.0, 1.0) * 32767.0).round();
    int u8(double v) => (v.clamp(0.0, 1.0) * 255.0).round();

    return GamepadPacket(
      buttons: buttons,
      lx: i16(lx),
      ly: i16(ly),
      rx: i16(rx),
      ry: i16(ry),
      tiltX: i16(roll),
      tiltY: i16(pitch),
      lt: u8(lt),
      rt: u8(rt),
    );
  }

  /// For diagnostics and tests: the exact packet sent on the next tick.
  GamepadPacket debugCompose() => _composePacket();

  bool get hasSentPacket => _packetSentOnce;
}
