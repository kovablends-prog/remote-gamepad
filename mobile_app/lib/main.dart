import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'controller.dart';
import 'models.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Controller mode: landscape only, edge to edge (immersive).
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final prefs = await SharedPreferences.getInstance();
  final controller = GamepadController(prefs);
  await controller.init();

  runApp(RemoteGamepadApp(controller: controller));
}

class RemoteGamepadApp extends StatelessWidget {
  const RemoteGamepadApp({super.key, required this.controller});

  final GamepadController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Palette.accent,
      brightness: Brightness.dark,
    ).copyWith(surface: Palette.panel);
    return MaterialApp(
      title: 'Remote Gamepad',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: Palette.bg,
        textTheme: Typography.material2021(platform: TargetPlatform.android).white.apply(
              bodyColor: Palette.text,
              displayColor: Palette.text,
            ),
        dialogTheme: DialogThemeData(backgroundColor: Palette.panel),
        sliderTheme: const SliderThemeData(activeTrackColor: Palette.accent),
      ),
      home: HomePage(controller: controller),
    );
  }
}
