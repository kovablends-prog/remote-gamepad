import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controller.dart';
import '../models.dart';
import '../profiles.dart' show defaultControls;
import '../protocol.dart';
import 'controls.dart';

/// Renders the active profile: every control at its (possibly customised)
/// position, or an editor overlay when layout editing is enabled.
class ProfileView extends StatelessWidget {
  const ProfileView({super.key, required this.controller});

  final GamepadController controller;

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile;
    final controls = controller.effectiveControls(profile);
    final editing = controller.editMode;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final def in controls)
              if (editing)
                Positioned(
                  key: ValueKey('edit_${def.id}'),
                  left: def.rect.left * w,
                  top: def.rect.top * h,
                  width: math.max(30.0, def.rect.width * w),
                  height: math.max(30.0, def.rect.height * h),
                  child: EditorHandle(
                    key: ValueKey('handle_${def.id}'),
                    controller: controller,
                    def: def,
                    preview: Opacity(
                      opacity: def.opacity.clamp(0.2, 1.0),
                      child: IgnorePointer(child: _inputWidget(def)),
                    ),
                    screenWidth: w,
                    screenHeight: h,
                  ),
                )
              else
                Positioned(
                  key: ValueKey('run_${def.id}'),
                  left: def.rect.left * w,
                  top: def.rect.top * h,
                  width: math.max(24.0, def.rect.width * w),
                  height: math.max(24.0, def.rect.height * h),
                  child: Opacity(
                    opacity: def.opacity.clamp(0.15, 1.0),
                    child: _inputWidget(def),
                  ),
                ),
          ],
        );
      },
    );
  }

  Widget _inputWidget(ControlDef def) {
    final color = Color(def.colorValue);
    switch (def.kind) {
      case ControlKind.button:
        return PadButton(key: ValueKey(def.id), controller: controller, def: def, color: color, toggle: false);
      case ControlKind.toggle:
        return PadButton(key: ValueKey(def.id), controller: controller, def: def, color: color, toggle: true);
      case ControlKind.dpad:
        return DPad(key: ValueKey(def.id), controller: controller, def: def);
      case ControlKind.stick:
        return ThumbStick(key: ValueKey(def.id), controller: controller, def: def);
      case ControlKind.wheel:
        return SteeringWheel(key: ValueKey(def.id), controller: controller, def: def);
      case ControlKind.pedal:
      case ControlKind.lever:
        return PedalSlider(key: ValueKey(def.id), controller: controller, def: def);
      case ControlKind.lookPad:
        return LookPad(key: ValueKey(def.id), controller: controller, def: def);
      case ControlKind.hSlider:
        return HSliderControl(key: ValueKey(def.id), controller: controller, def: def);
    }
  }
}

/// Edit-mode wrapper: drag to move, tap to select, corner knob to resize.
class EditorHandle extends StatefulWidget {
  const EditorHandle({
    super.key,
    required this.controller,
    required this.def,
    required this.preview,
    required this.screenWidth,
    required this.screenHeight,
  });

  final GamepadController controller;
  final ControlDef def;
  final Widget preview;
  final double screenWidth;
  final double screenHeight;

  @override
  State<EditorHandle> createState() => _EditorHandleState();
}

class _EditorHandleState extends State<EditorHandle> {
  late Rect _rect;
  Rect _gestureStart = Rect.zero;
  Offset _dragTotal = Offset.zero;

  @override
  void initState() {
    super.initState();
    _rect = widget.def.rect;
  }

  @override
  void didUpdateWidget(covariant EditorHandle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.def.rect != widget.def.rect && _dragTotal == Offset.zero) {
      _rect = widget.def.rect;
    }
  }

  void _start() {
    widget.controller.selectControl(widget.def.id);
    _gestureStart = _rect;
    _dragTotal = Offset.zero;
  }

  void _move(Offset delta) {
    if (!widget.def.editable) return;
    _dragTotal += delta;
    const minSize = 0.035;
    final dx = _dragTotal.dx / widget.screenWidth;
    final dy = _dragTotal.dy / widget.screenHeight;
    final left = (_gestureStart.left + dx).clamp(0.0, math.max(0.0, 1.0 - _gestureStart.width)).toDouble();
    final top = (_gestureStart.top + dy).clamp(0.0, math.max(0.0, 1.0 - _gestureStart.height)).toDouble();
    final next = Rect.fromLTWH(
      left,
      top,
      _gestureStart.width.clamp(minSize, 1.0).toDouble(),
      _gestureStart.height.clamp(minSize, 1.0).toDouble(),
    );
    setState(() => _rect = next);
    widget.controller.updateControlSlot(widget.controller.profile, widget.def.id, rect: next, save: false);
  }

  void _resizeMove(Offset delta) {
    if (!widget.def.editable) return;
    _dragTotal += delta;
    final dx = _dragTotal.dx / widget.screenWidth;
    final dy = _dragTotal.dy / widget.screenHeight;
    final width = (_gestureStart.width + dx).clamp(0.035, math.max(0.035, 1.0 - _gestureStart.left)).toDouble();
    final height = (_gestureStart.height + dy).clamp(0.04, math.max(0.04, 1.0 - _gestureStart.top)).toDouble();
    final next = Rect.fromLTWH(_gestureStart.left, _gestureStart.top, width, height);
    setState(() => _rect = next);
    widget.controller.updateControlSlot(widget.controller.profile, widget.def.id, rect: next, save: false);
  }

  void _finish() {
    if (_dragTotal != Offset.zero) {
      widget.controller.saveLayoutsNow();
    }
    _dragTotal = Offset.zero;
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.controller.selectedControlId == widget.def.id;
    final borderColor = selected ? Palette.accent : Colors.white.withValues(alpha: 0.35);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: IgnorePointer(child: widget.preview)),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.controller.selectControl(widget.def.id),
            onPanStart: (_) => _start(),
            onPanUpdate: (d) => _move(d.delta),
            onPanEnd: (_) => _finish(),
            onPanCancel: _finish,
            child: Container(
              decoration: BoxDecoration(
                color: Palette.accent.withValues(alpha: selected ? 0.10 : 0.0),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor, width: selected ? 2.4 : 1.2),
              ),
            ),
          ),
        ),
        if (selected)
          Positioned(
            left: 6,
            top: -20,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Palette.accent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  widget.def.editable ? widget.def.label : '${widget.def.label} (fixed)',
                  style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
        if (selected && widget.def.editable)
          Positioned(
            right: -8,
            bottom: -8,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => _start(),
              onPanUpdate: (d) => _resizeMove(d.delta),
              onPanEnd: (_) => _finish(),
              onPanCancel: _finish,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: Palette.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [BoxShadow(color: Color(0x6622D3EE), blurRadius: 10)],
                ),
                child: const Icon(Icons.open_in_full, size: 16, color: Colors.black),
              ),
            ),
          ),
      ],
    );
  }
}

/// Bottom toolbar shown in layout edit mode.
class EditorToolbar extends StatelessWidget {
  const EditorToolbar({super.key, required this.controller});

  final GamepadController controller;

  ControlDef? _selected(ProfileId profile) {
    final id = controller.selectedControlId;
    if (id == null) return null;
    for (final def in controller.effectiveControls(profile)) {
      if (def.id == id) return def;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile;
    final selected = _selected(profile);
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: const Color(0xF50B1220),
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.14))),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, -4))],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          const Icon(Icons.edit, size: 16, color: Palette.accent),
          const SizedBox(width: 6),
          Text(
            'EDIT ${profile.label}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: Colors.white),
          ),
          const SizedBox(width: 12),
          if (selected == null)
            Expanded(
              child: Text(
                'Tap a control to select it · drag to move · drag the cyan knob to resize',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.65)),
              ),
            )
          else ...[
            SizedBox(
              width: 92,
              child: Text(
                selected.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Palette.accent),
              ),
            ),
            const Icon(Icons.opacity, size: 15, color: Palette.muted),
            SizedBox(
              width: 104,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  activeTrackColor: Palette.accent,
                  thumbColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                ),
                child: Slider(
                  value: selected.opacity.clamp(0.2, 1.0),
                  min: 0.2,
                  max: 1.0,
                  onChanged: (v) => controller.updateControlSlot(profile, selected.id, opacity: v),
                ),
              ),
            ),
            Expanded(
              child: SizedBox(
                height: 32,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: Palette.swatches.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 7),
                  itemBuilder: (context, i) {
                    final value = Palette.swatches[i];
                    final isCurrent = selected.colorValue == value;
                    return GestureDetector(
                      onTap: () => controller.updateControlSlot(profile, selected.id, colorValue: value),
                      child: Container(
                        width: 26,
                        height: 26,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        decoration: BoxDecoration(
                          color: Color(value),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isCurrent ? Palette.accent : Colors.white.withValues(alpha: 0.35),
                            width: isCurrent ? 3 : 1.2,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            _toolButton(Icons.delete_outline, 'Remove control', selected.isExtra || defaultControls(profile).any((d) => d.id == selected.id), () => controller.removeControl(profile, selected.id)),
            const SizedBox(width: 2),
          ],
          _toolButton(Icons.add_circle_outline, 'Add a button', true, () => _showAddDialog(context, profile)),
          _toolButton(Icons.restart_alt, 'Reset layout', true, () => controller.resetLayout(profile)),
          const SizedBox(width: 6),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Palette.accent,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              minimumSize: const Size(64, 36),
            ),
            onPressed: () => controller.setEditMode(false),
            child: const Text('DONE', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _toolButton(IconData icon, String tooltip, bool enabled, VoidCallback onTap) {
    return IconButton(
      icon: Icon(icon, size: 22),
      color: Palette.text,
      disabledColor: Colors.white24,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      onPressed: enabled ? onTap : null,
    );
  }

  Future<void> _showAddDialog(BuildContext context, ProfileId profile) async {
    int bit = Bits.a;
    bool toggle = false;
    String label = Bits.labels[bit];
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Palette.panel,
          title: const Text('Add a button', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Behaviour', style: TextStyle(color: Palette.muted, fontSize: 12)),
                    const SizedBox(width: 12),
                    ChoiceChip(
                      label: const Text('Hold'),
                      selected: !toggle,
                      onSelected: (_) => setLocal(() => toggle = false),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Toggle'),
                      selected: toggle,
                      onSelected: (_) => setLocal(() => toggle = true),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Gamepad button', style: TextStyle(color: Palette.muted, fontSize: 12)),
                DropdownButton<int>(
                  value: bit,
                  isExpanded: true,
                  dropdownColor: Palette.panelHi,
                  items: [
                    for (int i = 0; i < Bits.labels.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text('${Bits.labels[i]}  ·  bit $i', style: const TextStyle(fontSize: 13)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setLocal(() {
                      bit = v;
                      label = Bits.labels[v];
                    });
                  },
                ),
                const SizedBox(height: 6),
                Text(
                  'New buttons appear in the middle of the screen. Drag them into place and save.',
                  style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.5)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Palette.accent, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      controller.addExtraControl(profile, toggle: toggle, label: label, bit: bit);
    }
  }
}
