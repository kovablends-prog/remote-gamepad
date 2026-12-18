import 'dart:async';

import 'package:flutter/services.dart';

import '../models.dart';
import '../protocol.dart';

const EventChannel _hardwareChannel = EventChannel('com.remotegamepad/hardware_gamepad');

StreamSubscription? _hwSubscription;

/// Listens for Bluetooth/USB controller events forwarded by MainActivity.kt.
///
/// The events update [state] in place. The controller merges [state] into
/// every outgoing packet (buttons are OR-ed, sticks and triggers take the
/// strongest value from phone or hardware pad).
void startHardwareGamepad(HardwareState state) {
  _hwSubscription?.cancel();
  try {
    _hwSubscription = _hardwareChannel.receiveBroadcastStream().listen((event) {
      if (event is! Map) return;
      final type = event['type'];
      if (type == 'button') {
        final name = event['button']?.toString();
        final bit = Bits.byHardwareName[name];
        if (bit == null) return;
        if (event['pressed'] == true) {
          state.buttons |= (1 << bit);
        } else {
          state.buttons &= ~(1 << bit);
        }
      } else if (type == 'axes') {
        state.lx = _axis(event['lx']);
        state.ly = _axis(event['ly']);
        state.rx = _axis(event['rx']);
        state.ry = _axis(event['ry']);
        state.lt = _trigger(event['lt']);
        state.rt = _trigger(event['rt']);
        state.buttons = _setBit(state.buttons, Bits.dpadUp, event['dpad_up'] == true);
        state.buttons = _setBit(state.buttons, Bits.dpadDown, event['dpad_down'] == true);
        state.buttons = _setBit(state.buttons, Bits.dpadLeft, event['dpad_left'] == true);
        state.buttons = _setBit(state.buttons, Bits.dpadRight, event['dpad_right'] == true);
      }
    }, onError: (_) {});
  } catch (_) {
    // Platform channel not available (for example on iOS): passthrough is off.
    _hwSubscription = null;
  }
}

void stopHardwareGamepad() {
  _hwSubscription?.cancel();
  _hwSubscription = null;
}

double _axis(dynamic value) => ((value as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0);

double _trigger(dynamic value) => ((value as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);

int _setBit(int mask, int bit, bool on) => on ? (mask | (1 << bit)) : (mask & ~(1 << bit));
