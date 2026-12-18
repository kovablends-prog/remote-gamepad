import 'dart:ui';

import 'package:flutter/material.dart' show IconData, Icons;

/// Dark, high-contrast colour palette.
class Palette {
  static const Color bg = Color(0xFF05070D);
  static const Color panel = Color(0xFF0F1624);
  static const Color panelHi = Color(0xFF1A2436);
  static const Color stroke = Color(0xFF2B3A52);
  static const Color text = Color(0xFFF8FAFC);
  static const Color muted = Color(0xFF93A4BC);
  static const Color accent = Color(0xFF22D3EE);
  static const Color green = Color(0xFF34D399);
  static const Color amber = Color(0xFFFBBF24);
  static const Color red = Color(0xFFF87171);
  static const Color violet = Color(0xFFA78BFA);

  static const List<int> swatches = [
    0xFF1E293B, 0xFF0E7490, 0xFF1D4ED8, 0xFF6D28D9,
    0xFFBE185D, 0xFFB91C1C, 0xFFC2410C, 0xFF047857,
    0xFF4D7C0F, 0xFF334155, 0xFF7C2D12, 0xFF0F766E,
  ];
}

enum ProfileId { gamepad, car, truck, flight, fps }

extension ProfileIdInfo on ProfileId {
  String get label => switch (this) {
        ProfileId.gamepad => 'GAMEPAD',
        ProfileId.car => 'CAR',
        ProfileId.truck => 'TRUCK',
        ProfileId.flight => 'FLIGHT',
        ProfileId.fps => 'FPS',
      };

  String get longLabel => switch (this) {
        ProfileId.gamepad => 'Normal Gamepad',
        ProfileId.car => 'Steering Wheel / Car',
        ProfileId.truck => 'Truck Simulator',
        ProfileId.flight => 'Flight Simulator',
        ProfileId.fps => 'FPS Shooter',
      };

  IconData get icon => switch (this) {
        ProfileId.gamepad => Icons.sports_esports,
        ProfileId.car => Icons.directions_car,
        ProfileId.truck => Icons.local_shipping,
        ProfileId.flight => Icons.flight,
        ProfileId.fps => Icons.gps_fixed,
      };
}

enum ControlKind { button, toggle, dpad, stick, wheel, pedal, lever, lookPad, hSlider }

/// One on-screen control. [rect] is normalised (0..1) to the screen size.
class ControlDef {
  const ControlDef({
    required this.id,
    required this.kind,
    required this.label,
    required this.rect,
    this.bit = -1,
    this.colorValue = 0xFF1E293B,
    this.opacity = 1.0,
    this.editable = true,
    this.isExtra = false,
    this.extra = const {},
  });

  final String id;
  final ControlKind kind;
  final String label;
  final Rect rect;
  final int bit;
  final int colorValue;
  final double opacity;
  final bool editable;
  final bool isExtra;
  final Map<String, dynamic> extra;

  String? get action => extra['action'] as String?;
  String? get trigger => extra['trigger'] as String?;
  String? get target => extra['target'] as String?;
  bool get hold => extra['hold'] == true;
  bool get floating => extra['floating'] == true;

  ControlDef copyWith({
    String? id,
    ControlKind? kind,
    String? label,
    Rect? rect,
    int? bit,
    int? colorValue,
    double? opacity,
    bool? editable,
    bool? isExtra,
    Map<String, dynamic>? extra,
  }) {
    return ControlDef(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      label: label ?? this.label,
      rect: rect ?? this.rect,
      bit: bit ?? this.bit,
      colorValue: colorValue ?? this.colorValue,
      opacity: opacity ?? this.opacity,
      editable: editable ?? this.editable,
      isExtra: isExtra ?? this.isExtra,
      extra: extra ?? this.extra,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'label': label,
        'rect': [rect.left, rect.top, rect.width, rect.height],
        'bit': bit,
        'colorValue': colorValue,
        'opacity': opacity,
        'extra': extra,
      };

  static ControlDef fromJson(Map<String, dynamic> json) {
    final r = (json['rect'] as List).cast<num>();
    final kindName = json['kind'] as String? ?? 'button';
    ControlKind kind = ControlKind.button;
    for (final k in ControlKind.values) {
      if (k.name == kindName) kind = k;
    }
    return ControlDef(
      id: json['id'] as String,
      kind: kind,
      label: json['label'] as String? ?? '',
      rect: Rect.fromLTWH(r[0].toDouble(), r[1].toDouble(), r[2].toDouble(), r[3].toDouble()),
      bit: (json['bit'] as num?)?.toInt() ?? -1,
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF1E293B,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 1.0,
      isExtra: true,
      extra: (json['extra'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }
}

/// Per-control changes made in the layout editor.
class ControlOverride {
  ControlOverride({this.rect, this.opacity, this.colorValue, this.removed = false});

  Rect? rect;
  double? opacity;
  int? colorValue;
  bool removed;

  Map<String, dynamic> toJson() => {
        if (rect != null) 'rect': [rect!.left, rect!.top, rect!.width, rect!.height],
        if (opacity != null) 'opacity': opacity,
        if (colorValue != null) 'colorValue': colorValue,
        'removed': removed,
      };

  static ControlOverride fromJson(Map<String, dynamic> json) {
    Rect? rect;
    final r = json['rect'] as List?;
    if (r != null && r.length == 4) {
      rect = Rect.fromLTWH(
          (r[0] as num).toDouble(), (r[1] as num).toDouble(),
          (r[2] as num).toDouble(), (r[3] as num).toDouble());
    }
    return ControlOverride(
      rect: rect,
      opacity: (json['opacity'] as num?)?.toDouble(),
      colorValue: (json['colorValue'] as num?)?.toInt(),
      removed: json['removed'] == true,
    );
  }
}

/// Saved custom layout for one profile: moved/resized controls plus extra buttons.
class ProfileLayout {
  ProfileLayout({Map<String, ControlOverride>? overrides, List<ControlDef>? extras})
      : overrides = overrides ?? {},
        extras = extras ?? [];

  final Map<String, ControlOverride> overrides;
  final List<ControlDef> extras;

  bool get isEmpty => overrides.isEmpty && extras.isEmpty;

  Map<String, dynamic> toJson() => {
        'overrides': overrides.map((k, v) => MapEntry(k, v.toJson())),
        'extras': extras.map((e) => e.toJson()).toList(),
      };

  static ProfileLayout fromJson(Map<String, dynamic> json) {
    final layout = ProfileLayout();
    final ov = json['overrides'];
    if (ov is Map) {
      ov.forEach((key, value) {
        if (value is Map) {
          layout.overrides[key.toString()] = ControlOverride.fromJson(value.cast<String, dynamic>());
        }
      });
    }
    final ex = json['extras'];
    if (ex is List) {
      for (final item in ex) {
        if (item is Map) {
          layout.extras.add(ControlDef.fromJson(item.cast<String, dynamic>()));
        }
      }
    }
    return layout;
  }
}

/// Everything the user can tune. Persisted as JSON in SharedPreferences.
class AppSettings {
  int pollHz = 60;
  bool keepAwake = true;
  bool buttonHaptics = true;
  bool gameRumble = true;
  double tiltDeadzone = 0.06;
  double tiltSensitivity = 1.0;
  bool invertTiltX = false;
  bool invertTiltY = false;
  double tiltZeroRoll = 0.0;
  double tiltZeroPitch = 0.0;
  String? manualHost;
  bool autoConnect = true;
  String lastProfile = ProfileId.gamepad.name;

  Map<String, dynamic> toJson() => {
        'pollHz': pollHz,
        'keepAwake': keepAwake,
        'buttonHaptics': buttonHaptics,
        'gameRumble': gameRumble,
        'tiltDeadzone': tiltDeadzone,
        'tiltSensitivity': tiltSensitivity,
        'invertTiltX': invertTiltX,
        'invertTiltY': invertTiltY,
        'tiltZeroRoll': tiltZeroRoll,
        'tiltZeroPitch': tiltZeroPitch,
        'manualHost': manualHost,
        'autoConnect': autoConnect,
        'lastProfile': lastProfile,
      };

  static AppSettings fromJson(Map<String, dynamic> json) {
    final s = AppSettings();
    s.pollHz = (json['pollHz'] as num?)?.toInt() ?? 60;
    s.keepAwake = json['keepAwake'] as bool? ?? true;
    s.buttonHaptics = json['buttonHaptics'] as bool? ?? true;
    s.gameRumble = json['gameRumble'] as bool? ?? true;
    s.tiltDeadzone = (json['tiltDeadzone'] as num?)?.toDouble() ?? 0.06;
    s.tiltSensitivity = (json['tiltSensitivity'] as num?)?.toDouble() ?? 1.0;
    s.invertTiltX = json['invertTiltX'] as bool? ?? false;
    s.invertTiltY = json['invertTiltY'] as bool? ?? false;
    s.tiltZeroRoll = (json['tiltZeroRoll'] as num?)?.toDouble() ?? 0.0;
    s.tiltZeroPitch = (json['tiltZeroPitch'] as num?)?.toDouble() ?? 0.0;
    s.manualHost = json['manualHost'] as String?;
    s.autoConnect = json['autoConnect'] as bool? ?? true;
    s.lastProfile = json['lastProfile'] as String? ?? ProfileId.gamepad.name;
    if (![60, 90, 120].contains(s.pollHz)) s.pollHz = 60;
    return s;
  }
}

/// Hardware controller events forwarded from the Android native layer.
class HardwareState {
  int buttons = 0;
  double lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0;

  bool get isActive =>
      buttons != 0 || lx != 0 || ly != 0 || rx != 0 || ry != 0 || lt > 0.02 || rt > 0.02;

  void reset() {
    buttons = 0;
    lx = ly = rx = ry = lt = rt = 0;
  }
}
