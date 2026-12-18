import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controller.dart';
import '../models.dart';
import '../protocol.dart';

Color _accentFor(Color base) {
  final hsl = HSLColor.fromColor(base);
  final sat = hsl.saturation < 0.25 ? 0.28 : hsl.saturation;
  final light = (hsl.lightness + 0.10).clamp(0.0, 0.70);
  return HSLColor.fromAHSL(1, hsl.hue, sat, light).toColor();
}

Color _darkFor(Color base) {
  final hsl = HSLColor.fromColor(base);
  final sat = hsl.saturation < 0.25 ? 0.28 : hsl.saturation;
  return HSLColor.fromAHSL(1, hsl.hue, sat, (hsl.lightness * 0.75).clamp(0.08, 0.55)).toColor();
}

/// Round/rectangular momentary button or latching toggle with glow feedback.
class PadButton extends StatefulWidget {
  const PadButton({
    super.key,
    required this.controller,
    required this.def,
    required this.color,
    required this.toggle,
  });

  final GamepadController controller;
  final ControlDef def;
  final Color color;
  final bool toggle;

  @override
  State<PadButton> createState() => _PadButtonState();
}

class _PadButtonState extends State<PadButton> {
  bool _pressed = false;

  void _down() {
    final c = widget.controller;
    final def = widget.def;
    if (widget.toggle) {
      c.toggleControl(def);
      return;
    }
    final analog = def.extra['analog'] as String?;
    if (def.action != null) {
      c.runAction(def.action!, down: true);
    } else if (analog != null) {
      c.setTrigger(analog, 1.0);
    } else {
      c.setButton(def.bit, true);
    }
    if (mounted) setState(() => _pressed = true);
  }

  void _up() {
    if (widget.toggle) return;
    final c = widget.controller;
    final def = widget.def;
    final analog = def.extra['analog'] as String?;
    if (def.action != null) {
      c.runAction(def.action!, down: false);
    } else if (analog != null) {
      c.setTrigger(analog, 0.0);
    } else {
      c.setButton(def.bit, false);
    }
    if (mounted && _pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final active = widget.toggle ? widget.controller.isToggle(widget.def.id) : _pressed;
        final top = _accentFor(widget.color);
        final bottom = _darkFor(widget.color);
        final border = active ? Color.lerp(top, Colors.white, 0.55)! : Colors.white.withValues(alpha: 0.16);
        return LayoutBuilder(
          builder: (context, constraints) {
            final radius = math.min(constraints.maxWidth, constraints.maxHeight) * 0.32;
            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => _down(),
              onPointerUp: (_) => _up(),
              onPointerCancel: (_) => _up(),
              child: AnimatedScale(
                scale: (active && !widget.toggle) ? 0.94 : 1.0,
                duration: const Duration(milliseconds: 60),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [top, bottom],
                    ),
                    border: Border.all(color: border, width: active ? 2.2 : 1.2),
                    boxShadow: active
                        ? [BoxShadow(color: top.withValues(alpha: 0.55), blurRadius: 18, spreadRadius: 1)]
                        : const [],
                  ),
                  padding: const EdgeInsets.all(4),
                  child: Stack(
                    children: [
                      if (widget.toggle)
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: active ? const Color(0xFFFFC857) : Colors.white.withValues(alpha: 0.18),
                              boxShadow: active
                                  ? [const BoxShadow(color: Color(0xAAFFC857), blurRadius: 8, spreadRadius: 1)]
                                  : const [],
                            ),
                          ),
                        ),
                      Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.def.label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              letterSpacing: 0.6,
                              height: 1.05,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 8-way D-pad that sets the four D-pad button bits.
class DPad extends StatefulWidget {
  const DPad({super.key, required this.controller, required this.def});

  final GamepadController controller;
  final ControlDef def;

  @override
  State<DPad> createState() => _DPadState();
}

class _DPadState extends State<DPad> {
  int? _pointer;
  int _mask = 0;

  void _apply(Offset local, Size size) {
    final nx = (local.dx - size.width / 2) / (size.width / 2);
    final ny = (local.dy - size.height / 2) / (size.height / 2);
    int mask = 0;
    if (nx.abs() > 0.34 || ny.abs() > 0.34) {
      if (nx > 0.34) mask |= 1;
      if (nx < -0.34) mask |= 2;
      if (ny > 0.34) mask |= 4;
      if (ny < -0.34) mask |= 8;
    }
    if (mask != _mask) {
      final c = widget.controller;
      c.setButton(Bits.dpadRight, mask & 1 != 0);
      c.setButton(Bits.dpadLeft, mask & 2 != 0);
      c.setButton(Bits.dpadDown, mask & 4 != 0);
      c.setButton(Bits.dpadUp, mask & 8 != 0);
      setState(() => _mask = mask);
    }
  }

  void _releaseAll() {
    final c = widget.controller;
    c.setButton(Bits.dpadRight, false);
    c.setButton(Bits.dpadLeft, false);
    c.setButton(Bits.dpadDown, false);
    c.setButton(Bits.dpadUp, false);
    _pointer = null;
    if (mounted) setState(() => _mask = 0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            _apply(e.localPosition, size);
          },
          onPointerMove: (e) {
            if (e.pointer != _pointer) return;
            _apply(e.localPosition, size);
          },
          onPointerUp: (e) {
            if (e.pointer == _pointer) _releaseAll();
          },
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _releaseAll();
          },
          child: CustomPaint(
            size: size,
            painter: _DPadPainter(_mask, Color(widget.def.colorValue)),
          ),
        );
      },
    );
  }
}

class _DPadPainter extends CustomPainter {
  _DPadPainter(this.mask, this.base);

  final int mask;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final arm = s * 0.31;
    final thick = s * 0.29;
    final radius = Radius.circular(s * 0.075);
    final idle = Color.lerp(base, Colors.black, 0.15)!;
    final idleEdge = Colors.white.withValues(alpha: 0.22);

    void bar(Rect rect, bool active) {
      final rrect = RRect.fromRectAndRadius(rect, radius);
      final paint = Paint()
        ..style = PaintingStyle.fill
        ..color = active ? const Color(0xFF22D3EE) : idle;
      if (active) {
        canvas.drawRRect(rrect.inflate(2), Paint()..color = const Color(0x3322D3EE)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      }
      canvas.drawRRect(rrect, paint);
      canvas.drawRRect(rrect, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = active ? Colors.white : idleEdge);
    }

    // Vertical bar (up + down) and horizontal bar (left + right).
    bar(Rect.fromCenter(center: center, width: thick, height: arm * 2), (mask & 12) != 0);
    bar(Rect.fromCenter(center: center, width: arm * 2, height: thick), (mask & 3) != 0);

    // Highlight active directions.
    bar(Rect.fromCenter(center: center.translate(0, -arm * 0.62), width: thick, height: arm * 0.76), (mask & 8) != 0);
    bar(Rect.fromCenter(center: center.translate(0, arm * 0.62), width: thick, height: arm * 0.76), (mask & 4) != 0);
    bar(Rect.fromCenter(center: center.translate(-arm * 0.62, 0), width: arm * 0.76, height: thick), (mask & 2) != 0);
    bar(Rect.fromCenter(center: center.translate(arm * 0.62, 0), width: arm * 0.76, height: thick), (mask & 1) != 0);

    // Center cap.
    canvas.drawCircle(center, s * 0.075, Paint()..color = const Color(0xFF0B1220));
    canvas.drawCircle(
      center,
      s * 0.075,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.25),
    );
  }

  @override
  bool shouldRepaint(covariant _DPadPainter oldDelegate) =>
      oldDelegate.mask != mask || oldDelegate.base != base;
}

/// Analog thumbstick. Fixed sticks use the widget center; floating sticks
/// (FPS movement) start wherever the thumb lands.
class ThumbStick extends StatefulWidget {
  const ThumbStick({super.key, required this.controller, required this.def});

  final GamepadController controller;
  final ControlDef def;

  @override
  State<ThumbStick> createState() => _ThumbStickState();
}

class _ThumbStickState extends State<ThumbStick> {
  int? _pointer;
  Offset _knob = Offset.zero;
  Offset _origin = Offset.zero;
  bool _active = false;

  String get _target => widget.def.target ?? 'left';

  void _push(Offset v) {
    final c = widget.controller;
    switch (_target) {
      case 'right':
        c.setAxis('rx', v.dx);
        c.setAxis('ry', v.dy);
      case 'look':
        c.setLook(v.dx, v.dy);
      default:
        c.setAxis('lx', v.dx);
        c.setAxis('ly', v.dy);
    }
  }

  Offset _baseCenter(Size size) {
    if (widget.def.floating) {
      return _active ? _origin : Offset(size.width / 2, size.height * 0.6);
    }
    return Offset(size.width / 2, size.height / 2);
  }

  double _travel(Size size) {
    final s = math.min(size.width, size.height);
    return widget.def.floating ? s * 0.33 : s * 0.37;
  }

  void _update(Offset pos, Size size) {
    final v = (pos - _baseCenter(size)) / _travel(size);
    final len = v.distance;
    final clamped = len > 1.0 ? v / len : v;
    setState(() => _knob = clamped);
    _push(clamped);
  }

  void _down(PointerDownEvent e, Size size) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    if (widget.def.floating) _origin = e.localPosition;
    _active = true;
    _update(e.localPosition, size);
  }

  void _move(PointerMoveEvent e, Size size) {
    if (e.pointer != _pointer) return;
    _update(e.localPosition, size);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    setState(() {
      _active = false;
      _knob = Offset.zero;
    });
    _push(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final base = Color(widget.def.colorValue);
    final accent = _accentFor(base);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final short = math.min(size.width, size.height);
        final center = _baseCenter(size);
        final travel = _travel(size);
        final baseR = widget.def.floating ? short * 0.42 : short * 0.47;
        final knobR = widget.def.floating ? short * 0.14 : short * 0.19;
        final knobCenter = center + _knob * travel;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e, size),
          onPointerMove: (e) => _move(e, size),
          onPointerUp: _up,
          onPointerCancel: _up,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _StickBasePainter(center, baseR, _active, accent, widget.def.floating),
                ),
              ),
              Positioned(
                left: knobCenter.dx - knobR,
                top: knobCenter.dy - knobR,
                width: knobR * 2,
                height: knobR * 2,
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 60),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(-0.35, -0.4),
                        colors: [
                          Color.lerp(accent, Colors.white, _active ? 0.45 : 0.2)!,
                          accent,
                        ],
                      ),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: _active ? 0.55 : 0.25),
                          blurRadius: _active ? 16 : 8,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.def.label.isNotEmpty)
                Positioned(
                  left: 4,
                  top: 4,
                  child: IgnorePointer(
                    child: Text(
                      widget.def.label,
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ),
              if (widget.def.floating && !_active)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 4,
                  child: IgnorePointer(
                    child: Text(
                      'TOUCH TO GRAB',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.35),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StickBasePainter extends CustomPainter {
  _StickBasePainter(this.center, this.radius, this.active, this.accent, this.floating);

  final Offset center;
  final double radius;
  final bool active;
  final Color accent;
  final bool floating;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(center, radius, Paint()..color = Colors.white.withValues(alpha: floating ? 0.035 : 0.055));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = active ? accent.withValues(alpha: 0.85) : Colors.white.withValues(alpha: 0.2),
    );
    canvas.drawCircle(
      center,
      radius * 0.62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.08),
    );
    // Direction ticks.
    final tick = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final dir in [const Offset(0, -1), const Offset(0, 1), const Offset(-1, 0), const Offset(1, 0)]) {
      canvas.drawLine(center + dir * (radius - 8), center + dir * (radius - 2), tick);
    }
  }

  @override
  bool shouldRepaint(covariant _StickBasePainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.radius != radius ||
      oldDelegate.active != active ||
      oldDelegate.accent != accent;
}

/// Relative look/aim trackpad. Dragging deflects RX/RY, release re-centers.
class LookPad extends StatefulWidget {
  const LookPad({super.key, required this.controller, required this.def});

  final GamepadController controller;
  final ControlDef def;

  @override
  State<LookPad> createState() => _LookPadState();
}

class _LookPadState extends State<LookPad> {
  int? _pointer;
  Offset _start = Offset.zero;
  Offset _value = Offset.zero;

  void _move(Offset local, Size size) {
    final v = Offset(
      (local.dx - _start.dx) / (size.width * 0.24),
      (local.dy - _start.dy) / (size.height * 0.26),
    );
    final len = v.distance;
    final clamped = len > 1.0 ? v / len : v;
    setState(() => _value = clamped);
    widget.controller.setLook(clamped.dx, clamped.dy);
  }

  void _up(PointerEvent e, {bool force = false}) {
    if (!force && e.pointer != _pointer) return;
    _pointer = null;
    widget.controller.setLook(0, 0);
    if (mounted) {
      setState(() {
        _value = Offset.zero;
        _start = Offset.zero;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(widget.def.colorValue);
    final accent = _accentFor(color);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final knob = Offset(
          size.width / 2 + _value.dx * size.width * 0.3,
          size.height / 2 + _value.dy * size.height * 0.3,
        );
        final active = _pointer != null;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            _start = e.localPosition;
            setState(() {});
          },
          onPointerMove: (e) {
            if (e.pointer != _pointer) return;
            _move(e.localPosition, size);
          },
          onPointerUp: _up,
          onPointerCancel: _up,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: RadialGradient(
                center: const Alignment(0.2, -0.2),
                radius: 1.1,
                colors: [
                  accent.withValues(alpha: active ? 0.24 : 0.14),
                  const Color(0xCC0B1220),
                ],
              ),
              border: Border.all(
                color: active ? accent.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.2),
                width: active ? 2 : 1.3,
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _LookPadPainter(active, accent)),
                ),
                Positioned(
                  left: 12,
                  top: 10,
                  child: Text(
                    widget.def.label.isEmpty ? 'AIM / LOOK' : widget.def.label,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                    ),
                  ),
                ),
                Positioned(
                  left: knob.dx - 22,
                  top: knob.dy - 22,
                  width: 44,
                  height: 44,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent.withValues(alpha: active ? 0.55 : 0.3),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.5),
                        boxShadow: [
                          BoxShadow(color: accent.withValues(alpha: active ? 0.5 : 0.15), blurRadius: 18),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 8,
                  child: Text(
                    active ? 'AIMING' : 'DRAG TO AIM · RELEASE TO CENTER',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: active ? 0.8 : 0.35),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LookPadPainter extends CustomPainter {
  _LookPadPainter(this.active, this.accent);

  final bool active;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: active ? 0.22 : 0.12)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(c.dx - 14, c.dy), Offset(c.dx + 14, c.dy), paint);
    canvas.drawLine(Offset(c.dx, c.dy - 14), Offset(c.dx, c.dy + 14), paint);
    canvas.drawCircle(c, 34, paint..style = PaintingStyle.stroke);
    canvas.drawCircle(c, 70, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.07));
  }

  @override
  bool shouldRepaint(covariant _LookPadPainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.accent != accent;
}

/// On-screen steering wheel. Rotate by dragging around the hub; when the
/// finger lifts, steering falls back to tilt (if "TILT STEER" is on).
class SteeringWheel extends StatefulWidget {
  const SteeringWheel({super.key, required this.controller, required this.def});

  final GamepadController controller;
  final ControlDef def;

  @override
  State<SteeringWheel> createState() => _SteeringWheelState();
}

class _SteeringWheelState extends State<SteeringWheel> {
  int? _pointer;
  bool _dragging = false;
  double _touchValue = 0.0;
  double _lastAngle = 0.0;

  double get _maxDeg => (widget.def.extra['maxDeg'] as num?)?.toDouble() ?? 180.0;

  void _external() {
    if (mounted && !_dragging) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_external);
    widget.controller.tiltRollN.addListener(_external);
  }

  @override
  void didUpdateWidget(covariant SteeringWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_external);
      oldWidget.controller.tiltRollN.removeListener(_external);
      widget.controller.addListener(_external);
      widget.controller.tiltRollN.addListener(_external);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_external);
    widget.controller.tiltRollN.removeListener(_external);
    super.dispose();
  }

  double _angle(Offset pos, Size size) =>
      math.atan2(pos.dy - size.height / 2, pos.dx - size.width / 2);

  void _down(PointerDownEvent e, Size size) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _dragging = true;
    _lastAngle = _angle(e.localPosition, size);
    _touchValue = widget.controller.currentSteer.clamp(-1.0, 1.0);
    widget.controller.setSteerTouch(_touchValue, true);
    widget.controller.hapticTap();
    setState(() {});
  }

  void _move(PointerMoveEvent e, Size size) {
    if (e.pointer != _pointer) return;
    final angle = _angle(e.localPosition, size);
    var delta = angle - _lastAngle;
    while (delta > math.pi) {
      delta -= 2 * math.pi;
    }
    while (delta < -math.pi) {
      delta += 2 * math.pi;
    }
    _lastAngle = angle;
    final radiansFull = _maxDeg * math.pi / 180.0;
    _touchValue = (_touchValue + delta / radiansFull).clamp(-1.0, 1.0);
    widget.controller.setSteerTouch(_touchValue, true);
    setState(() {});
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _dragging = false;
    widget.controller.setSteerTouch(0.0, false);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final display = widget.controller.currentSteer;
    final degrees = display * _maxDeg;
    final accent = _accentFor(Color(widget.def.colorValue));
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final side = math.min(size.width, size.height);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e, size),
          onPointerMove: (e) => _move(e, size),
          onPointerUp: _up,
          onPointerCancel: _up,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _WheelGlowPainter(_dragging, accent)),
              ),
              Center(
                child: SizedBox(
                  width: side * 0.86,
                  height: side * 0.86,
                  child: Transform.rotate(
                    angle: degrees * math.pi / 180.0,
                    child: CustomPaint(
                      painter: _WheelPainter(accent, _dragging),
                    ),
                  ),
                ),
              ),
              // Fixed hub readout (does not rotate).
              Container(
                width: side * 0.18,
                height: side * 0.18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF0B1220).withValues(alpha: 0.88),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 1.2),
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text(
                        '${degrees.round()}°',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: _dragging ? 1.0 : 0.85),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xCC0B1220),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Text(
                    _dragging ? 'WHEEL · ±${_maxDeg.round()}°' : 'ROTATE OR TILT',
                    style: const TextStyle(
                      color: Palette.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WheelGlowPainter extends CustomPainter {
  _WheelGlowPainter(this.active, this.accent);

  final bool active;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    canvas.drawCircle(
      c,
      radius * 0.94,
      Paint()
        ..color = accent.withValues(alpha: active ? 0.16 : 0.05)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );
  }

  @override
  bool shouldRepaint(covariant _WheelGlowPainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.accent != accent;
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.accent, this.dragging);

  final Color accent;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final c = Offset(size.width / 2, size.height / 2);
    final rimR = s * 0.44;
    final rimW = s * 0.11;

    // Rim.
    canvas.drawCircle(
      c,
      rimR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimW
        ..color = const Color(0xFF162033),
    );
    canvas.drawCircle(
      c,
      rimR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimW
        ..shader = SweepGradient(
          colors: [
            Color.lerp(accent, Colors.white, 0.35)!,
            accent,
            const Color(0xFF0B1220),
            accent,
            Color.lerp(accent, Colors.white, 0.35)!,
          ],
          stops: const [0.0, 0.22, 0.5, 0.78, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: rimR)),
    );
    canvas.drawCircle(
      c,
      rimR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: dragging ? 0.75 : 0.28),
    );

    // Grip marks on the rim.
    final grip = Paint()
      ..color = const Color(0xFF05070D).withValues(alpha: 0.55)
      ..strokeWidth = rimW * 0.62
      ..strokeCap = StrokeCap.round;
    for (final angle in [math.pi * 0.82, math.pi * 1.18]) {
      final dir = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(c + dir * (rimR - rimW * 0.25), c + dir * (rimR + rimW * 0.25), grip);
    }

    // Three spokes.
    final spoke = Paint()
      ..color = const Color(0xFF243248)
      ..strokeWidth = s * 0.07
      ..strokeCap = StrokeCap.round;
    final spokeEdge = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    void drawSpoke(double angle, double length) {
      final end = c + Offset(math.cos(angle), math.sin(angle)) * length;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(end.dx, end.dy);
      canvas.drawPath(path, spoke);
      canvas.drawPath(path, spokeEdge);
    }

    drawSpoke(math.pi * 0.5, rimR - rimW * 0.35);
    drawSpoke(math.pi * 0.16, rimR - rimW * 0.35);
    drawSpoke(math.pi * 0.84, rimR - rimW * 0.35);

    // Hub.
    canvas.drawCircle(c, s * 0.13, Paint()..color = const Color(0xFF243248));
    canvas.drawCircle(
      c,
      s * 0.13,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = accent.withValues(alpha: dragging ? 1.0 : 0.6),
    );
    // Top marker so rotation is easy to see.
    final markerA = -math.pi / 2;
    final marker = c + Offset(math.cos(markerA), math.sin(markerA)) * rimR;
    canvas.drawCircle(marker, s * 0.022, Paint()..color = const Color(0xFFFFC857));
  }

  @override
  bool shouldRepaint(covariant _WheelPainter oldDelegate) =>
      oldDelegate.dragging != dragging || oldDelegate.accent != accent;
}

/// Vertical analog pedal / throttle lever. [ControlKind.pedal] springs back
/// to zero on release; [ControlKind.lever] holds its position.
class PedalSlider extends StatefulWidget {
  const PedalSlider({super.key, required this.controller, required this.def});

  final GamepadController controller;
  final ControlDef def;

  @override
  State<PedalSlider> createState() => _PedalSliderState();
}

class _PedalSliderState extends State<PedalSlider> {
  int? _pointer;
  double _value = 0.0;

  String get _trigger => widget.def.trigger ?? 'rt';
  bool get _hold => widget.def.kind == ControlKind.lever || widget.def.hold;

  void _setFrom(Offset local, Size size) {
    final v = (1.0 - local.dy / size.height).clamp(0.0, 1.0);
    setState(() => _value = v);
    widget.controller.setTrigger(_trigger, v);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_hold) return;
    setState(() => _value = 0.0);
    widget.controller.setTrigger(_trigger, 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(widget.def.colorValue);
    final accent = _accentFor(color);
    final active = _value > 0.02;
    final percent = (_value * 100).round();
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            _setFrom(e.localPosition, size);
          },
          onPointerMove: (e) {
            if (e.pointer != _pointer) return;
            _setFrom(e.localPosition, size);
          },
          onPointerUp: _up,
          onPointerCancel: _up,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xCC0B1220),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: active ? Color.lerp(accent, Colors.white, 0.35)! : Colors.white.withValues(alpha: 0.2),
                      width: active ? 2 : 1.3,
                    ),
                  ),
                ),
                // Fill bar.
                Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: _value.clamp(0.0, 1.0),
                    widthFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [accent.withValues(alpha: 0.85), accent.withValues(alpha: 0.25)],
                        ),
                      ),
                    ),
                  ),
                ),
                // Grab line.
                if (active)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: ((1.0 - _value) * size.height - 1.5).clamp(0.0, size.height - 3),
                    child: Container(height: 3, color: Colors.white.withValues(alpha: 0.85)),
                  ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RotatedBox(
                        quarterTurns: 3,
                        child: Text(
                          widget.def.label,
                          maxLines: 1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$percent%',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Horizontal slider for tilt tuning (sensitivity / deadzone) or rudder.
class HSliderControl extends StatefulWidget {
  const HSliderControl({super.key, required this.controller, required this.def});

  final GamepadController controller;
  final ControlDef def;

  @override
  State<HSliderControl> createState() => _HSliderControlState();
}

class _HSliderControlState extends State<HSliderControl> {
  int? _pointer;
  double? _dragNorm;

  bool get _isRudder => widget.def.extra['rudder'] == true;
  double get _min => (widget.def.extra['min'] as num?)?.toDouble() ?? 0.0;
  double get _max => (widget.def.extra['max'] as num?)?.toDouble() ?? 1.0;
  String get _setting => widget.def.extra['setting'] as String? ?? '';

  double _actualValue() {
    if (_isRudder) return 0.0;
    switch (_setting) {
      case 'tiltSensitivity':
        return widget.controller.settings.tiltSensitivity;
      case 'tiltDeadzone':
        return widget.controller.settings.tiltDeadzone;
      default:
        return _min;
    }
  }

  double _norm() {
    if (_dragNorm != null) return _dragNorm!;
    if (_isRudder) return 0.5;
    final span = _max - _min;
    if (span <= 0) return 0.0;
    return ((_actualValue() - _min) / span).clamp(0.0, 1.0);
  }

  void _setFrom(Offset local, Size size) {
    const pad = 8.0;
    final width = math.max(1.0, size.width - pad * 2);
    final norm = ((local.dx - pad) / width).clamp(0.0, 1.0);
    setState(() => _dragNorm = norm);
    if (_isRudder) {
      widget.controller.setRudder(norm * 2.0 - 1.0);
    } else {
      widget.controller.setTuning(_setting, _min + norm * (_max - _min));
    }
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_isRudder) {
      widget.controller.setRudder(0.0);
      setState(() => _dragNorm = null);
    }
  }

  String _valueText() {
    if (_isRudder) {
      final r = _norm() * 2.0 - 1.0;
      return r >= 0 ? '+${(r * 100).round()}%' : '${(r * 100).round()}%';
    }
    final v = _dragNorm != null ? _min + _norm() * (_max - _min) : _actualValue();
    return v.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accentFor(Color(widget.def.colorValue));
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final norm = _norm();
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            _setFrom(e.localPosition, size);
          },
          onPointerMove: (e) {
            if (e.pointer != _pointer) return;
            _setFrom(e.localPosition, size);
          },
          onPointerUp: _up,
          onPointerCancel: _up,
          child: Stack(
            children: [
              Positioned(
                left: 8,
                right: 8,
                top: 4,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.def.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Palette.muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    Text(
                      _valueText(),
                      style: TextStyle(color: accent, fontSize: 10.5, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                height: 14,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: norm.clamp(0.0, 1.0),
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    Positioned(
                      left: (constraints.maxWidth - 16 - 16) * norm.clamp(0.0, 1.0),
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          border: Border.all(color: accent, width: 2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
