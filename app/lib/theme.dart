import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Calm civic operations desk: deep water blue, sand support, vermilion accent.
class C {
  static const sea = Color(0xFF0B5A7A);
  static const sea2 = Color(0xFFD6EBF3);
  static const acc = Color(0xFFE2552F);
  static const amb = Color(0xFFD98A12);
  static const done = Color(0xFF5B7083);
  static const ink = Color(0xFF10232E);
  static const mut = Color(0xFF566A76);
  static const line = Color(0xFFD9DFE3);
  static const card = Color(0xFFF6F8F9);
  static const hot = Color(0xFFFFD9CC);
}

Color statusColor(String s) => switch (s) {
      'new' => C.acc,
      'progress' => C.amb,
      _ => C.done,
    };

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.sea,
      primary: C.sea,
      secondary: C.acc,
      surface: Colors.white,
      onSurface: C.ink,
    ),
    scaffoldBackgroundColor: Colors.white,
  );
  return base.copyWith(
    textTheme: GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
      bodyColor: C.ink,
      displayColor: C.ink,
    ),
    appBarTheme: const AppBarTheme(backgroundColor: C.sea, foregroundColor: Colors.white),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.acc,
        foregroundColor: Colors.white,
        minimumSize: const Size(44, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.ink,
        minimumSize: const Size(44, 48),
        side: const BorderSide(color: C.line),
        backgroundColor: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: C.line)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: C.line)),
    ),
  );
}

const mutStyle = TextStyle(color: C.mut, fontSize: 13);
