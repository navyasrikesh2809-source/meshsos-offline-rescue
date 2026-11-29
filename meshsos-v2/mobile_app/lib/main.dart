import 'package:flutter/material.dart';

import 'screens/sos_beacon_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MeshSOSApp());
}

class MeshSOSApp extends StatelessWidget {
  const MeshSOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MeshSOS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF000000),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF3B30),
          surface: Color(0xFF101214),
        ),
        useMaterial3: true,
      ),
      home: const SosBeaconScreen(),
    );
  }
}
