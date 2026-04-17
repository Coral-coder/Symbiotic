import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'services/database_service.dart';
import 'screens/home_screen.dart';
import 'models/creature.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DatabaseService.init();
  
  // Seed first creature if box is empty
  final box = DatabaseService.getCreatureBox();
  if (box.isEmpty) {
    await box.add(Creature.initial('Bubbles'));
  }

  runApp(
    const ProviderScope(
      child: SymbioticApp(),
    ),
  );
}

class SymbioticApp extends StatelessWidget {
  const SymbioticApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Symbiotic',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFB7B2), // Pastel Pink
          brightness: Brightness.light,
          primary: const Color(0xFFFFB7B2),
          secondary: const Color(0xFFFFDAC1),
          tertiary: const Color(0xFFE2F0CB),
          background: const Color(0xFFFCFCFC),
        ),
        textTheme: GoogleFonts.outfitTextTheme(),
        cardTheme: CardTheme(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          color: Colors.white.withOpacity(0.8),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
