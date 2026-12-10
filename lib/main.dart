import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'src/viewmodels/study_controller.dart';
import 'src/screens/study_shell.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(seedColor: const Color(0xFF5630CC));
    return ChangeNotifierProvider(
      create: (_) => StudyController()..initialise(),
      child: MaterialApp(
        title: 'Learn Web Development',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: colors,
          scaffoldBackgroundColor: const Color(0xFFF8F7FD),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        home: const StudyShell(),
      ),
    );
  }
}
