import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/match_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  // Hide status bar (clock, icons) and nav bar; swipe edge briefly reveals them.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Doodle Forge',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8B7355),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF1E2430),
        useMaterial3: true,
      ),
      home: const MatchScreen(),
    );
  }
}
