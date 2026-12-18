import 'package:flutter/material.dart';

import '../controller.dart';
import '../models.dart';
import '../protocol.dart';

/// Top edge: one-tap profile switcher, connection pill, edit and settings.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.controller});

  final GamepadController controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final p in ProfileId.values) _profileChip(p),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _statusPill(context),
          const SizedBox(width: 4),
          _iconButton(
            icon: controller.editMode ? Icons.check_circle : Icons.edit_outlined,
            tooltip: controller.editMode ? 'Finish layout editing' : 'Edit layout',
            active: controller.editMode,
            onTap: () => controller.setEditMode(!controller.editMode),
          ),
          _iconButton(
            icon: Icons.tune,
            tooltip: 'Settings',
            active: false,
            onTap: () => showSettingsDialog(context, controller),
          ),
        ],
      ),
    );
  }

  Widget _profileChip(ProfileId p) {
    final selected = controller.profile == p;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.setProfile(p),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? Palette.accent.withValues(alpha: 0.20) : Palette.panel.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? Palette.accent : Colors.white.withValues(alpha: 0.14),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(p.icon, size: 15, color: selected ? Palette.accent : Palette.muted),
              const SizedBox(width: 5),
              Text(
                p.label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: selected ? Colors.white : Palette.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusPill(BuildContext context) {
    final status = controller.linkStatus;
    final color = switch (status) {
      LinkStatus.connected => Palette.green,
      LinkStatus.reconnect => Palette.red,
      LinkStatus.connecting || LinkStatus.searching => Palette.amber,
      LinkStatus.offline => Palette.muted,
    };
    final target = controller.net.targetIp;
    return GestureDetector(
      onTap: () => showConnectDialog(context, controller),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: Palette.panel.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: color.withValues(alpha: 0.65), width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.75), blurRadius: 8)],
              ),
            ),
            const SizedBox(width: 7),
            Text(
              controller.statusText,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white),
            ),
            if (target != null) ...[
              const SizedBox(width: 6),
              Text(target, style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ],
            if (controller.hw.isActive)
              const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.videogame_asset, size: 14, color: Palette.accent),
              ),
          ],
        ),
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onTap,
  }) {
    return IconButton(
      icon: Icon(icon, size: 22),
      color: active ? Palette.accent : Palette.text,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      onPressed: onTap,
    );
  }
}

/// Connection dialog: auto-discovery state + manual IP entry fallback.
Future<void> showConnectDialog(BuildContext context, GamepadController controller) async {
  final ipController = TextEditingController(text: controller.settings.manualHost ?? controller.net.discoveredIp ?? '');
  String? error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final discovered = controller.net.discoveredIp;
        return AlertDialog(
          backgroundColor: Palette.panel,
          title: Row(
            children: [
              const Icon(Icons.wifi_tethering, color: Palette.accent, size: 20),
              const SizedBox(width: 8),
              const Expanded(child: Text('Connection', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
              Text(
                controller.statusText,
                style: const TextStyle(fontSize: 12, color: Palette.muted, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          content: SizedBox(
            width: 430,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mode: ${controller.net.manual ? 'manual IP' : 'auto-discovery (UDP ${Protocol.discoveryPort})'}',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                  if (controller.net.serverName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        'Server: ${controller.net.serverName}${discovered != null ? ' · $discovered' : ''}',
                        style: const TextStyle(fontSize: 12, color: Palette.green, fontWeight: FontWeight.w700),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ipController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: Palette.text, fontSize: 14),
                    onSubmitted: (_) => setLocal(() {}),
                    decoration: InputDecoration(
                      labelText: 'PC IP address (manual fallback)',
                      hintText: '192.168.1.20',
                      errorText: error,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Same Wi-Fi: use Auto-discover. Otherwise start remotegamepad-server on the PC and enter the address it prints. UDP ports ${Protocol.dataPort} and ${Protocol.discoveryPort}.',
                    style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.55), height: 1.35),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                controller.autoDiscover();
                Navigator.pop(ctx);
              },
              child: const Text('Auto-discover'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Palette.accent, foregroundColor: Colors.black),
              onPressed: () {
                try {
                  controller.connectManual(ipController.text);
                  Navigator.pop(ctx);
                } on FormatException catch (e) {
                  setLocal(() => error = e.message);
                }
              },
              child: const Text('Connect', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        );
      },
    ),
  );
  ipController.dispose();
}

/// Settings dialog: network, polling rate, calibration, haptics, layout.
Future<void> showSettingsDialog(BuildContext context, GamepadController controller) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final s = controller.settings;
        void change(VoidCallback fn) {
          controller.updateSettings(fn);
          setLocal(() {});
        }

        return Dialog(
          backgroundColor: Palette.panel,
          insetPadding: const EdgeInsets.all(14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780, maxHeight: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.tune, size: 18, color: Palette.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'SETTINGS · ${controller.profile.longLabel.toUpperCase()}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.1),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.1)),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _section('CONNECTION'),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${controller.statusText}${controller.net.targetIp != null ? ' · ${controller.net.targetIp}' : ''}'
                                '${controller.net.manual ? ' · manual IP' : ' · auto-discovery'}',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => controller.autoDiscover(),
                              child: const Text('Auto'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                showConnectDialog(context, controller);
                              },
                              child: const Text('Manual IP…'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Text('Polling rate', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            const SizedBox(width: 12),
                            for (final hz in [60, 90, 120])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text('$hz Hz'),
                                  selected: s.pollHz == hz,
                                  onSelected: (_) => change(() => s.pollHz = hz),
                                ),
                              ),
                            const Spacer(),
                            Text(
                              '${(1000 / s.pollHz).toStringAsFixed(1)} ms per packet',
                              style: const TextStyle(fontSize: 11.5, color: Palette.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _section('SENSOR CALIBRATION (TILT / GYRO)'),
                        Row(
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: Palette.accent, foregroundColor: Colors.black),
                              onPressed: () {
                                controller.recenterTilt();
                                setLocal(() {});
                              },
                              icon: const Icon(Icons.explore, size: 17),
                              label: const Text('Recenter tilt now', style: TextStyle(fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                controller.tilt.hasData
                                    ? 'Live tilt  X ${controller.tiltX.toStringAsFixed(2)}   Y ${controller.tiltY.toStringAsFixed(2)}'
                                    : 'Waiting for accelerometer data…',
                                style: const TextStyle(fontSize: 12, color: Palette.muted),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _sliderRow(
                          'Sensitivity',
                          s.tiltSensitivity,
                          0.3,
                          2.0,
                          '${s.tiltSensitivity.toStringAsFixed(2)}×',
                          (v) {
                            controller.setTuning('tiltSensitivity', v);
                            setLocal(() {});
                          },
                        ),
                        _sliderRow(
                          'Deadzone',
                          s.tiltDeadzone.clamp(0.0, 0.3),
                          0.0,
                          0.3,
                          s.tiltDeadzone.toStringAsFixed(2),
                          (v) {
                            controller.setTuning('tiltDeadzone', v);
                            setLocal(() {});
                          },
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _switchRow('Invert X (steer / roll)', 'Flip the roll / steering direction', s.invertTiltX, (v) => change(() => s.invertTiltX = v)),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _switchRow('Invert Y (pitch)', 'Flip the pitch / forward-back direction', s.invertTiltY, (v) => change(() => s.invertTiltY = v)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _section('FEEDBACK & POWER'),
                        _switchRow('Keep screen awake', 'Screen stays on while the app is open', s.keepAwake, (v) => change(() => s.keepAwake = v)),
                        _switchRow('Button press haptics', 'Vibrate when a button is pressed', s.buttonHaptics, (v) => change(() => s.buttonHaptics = v)),
                        _switchRow('Game rumble', 'Vibrate when the PC sends a rumble packet', s.gameRumble, (v) => change(() => s.gameRumble = v)),
                        const SizedBox(height: 8),
                        _section('LAYOUT'),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Customise positions, size, opacity, colour and extra buttons for ${controller.profile.label}.',
                                style: const TextStyle(fontSize: 12.5, color: Palette.muted),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () {
                                controller.resetLayout(controller.profile);
                                setLocal(() {});
                              },
                              child: const Text('Reset layout'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: Palette.accent, foregroundColor: Colors.black),
                              onPressed: () {
                                Navigator.pop(ctx);
                                controller.setEditMode(true);
                              },
                              child: const Text('Edit layout', style: TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Remote Gamepad ${Protocol.version} · APK built from github.com/kovablends-prog/remote-gamepad',
                          style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.4)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget _section(String title) => Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Text(
        title,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Palette.accent),
      ),
    );

Widget _switchRow(String title, String subtitle, bool value, ValueChanged<bool> onChanged) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                Text(subtitle, style: const TextStyle(fontSize: 11, color: Palette.muted)),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.82,
            child: Switch(value: value, onChanged: onChanged),
          ),
        ],
      ),
    );

Widget _sliderRow(String title, double value, double min, double max, String valueText, ValueChanged<double> onChanged) => Row(
      children: [
        SizedBox(width: 96, child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              activeTrackColor: Palette.accent,
              thumbColor: Colors.white,
              inactiveTrackColor: Colors.white24,
            ),
            child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(valueText, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Palette.accent)),
        ),
      ],
    );
