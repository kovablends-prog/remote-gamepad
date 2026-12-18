import 'package:flutter/material.dart';

import '../controller.dart';
import '../models.dart';
import 'profile_view.dart';
import 'top_bar.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller});

  final GamepadController controller;

  Color get _glow => switch (controller.profile) {
        ProfileId.gamepad => Palette.violet,
        ProfileId.car => Palette.accent,
        ProfileId.truck => Palette.amber,
        ProfileId.flight => Palette.green,
        ProfileId.fps => Palette.red,
      };

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: Palette.bg,
          body: SafeArea(
            minimum: EdgeInsets.zero,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.65, 0.25),
                        radius: 1.6,
                        colors: [_glow.withValues(alpha: 0.10), Palette.bg],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 54, 0, 0),
                    child: ProfileView(controller: controller),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 2, 6, 2),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Palette.bg.withValues(alpha: 0.96),
                          Palette.bg.withValues(alpha: 0.70),
                        ],
                      ),
                    ),
                    child: TopBar(controller: controller),
                  ),
                ),
                if (controller.editMode)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: EditorToolbar(controller: controller),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
