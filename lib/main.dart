import 'package:flutter/material.dart';

import 'screens/home_screen.dart';

void main() {
  runApp(const MantraJapCounterApp());
}

class MantraJapCounterApp extends StatelessWidget {
  const MantraJapCounterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mantra Jap Counter',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFFFF8F00),
      ),
      home: const HomeScreen(),
    );
  }
}
