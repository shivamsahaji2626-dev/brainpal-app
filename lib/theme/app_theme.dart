import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // Official BrainPal Brand Colors
  static const Color background = Color(0xFF0A0907);
  static const Color surface = Color(0xFF14130F);
  static const Color surfaceBorder = Color(0xFF28251E);
  static const Color surfaceActive = Color(0xFF1C1A15);
  static const Color card = Color(0xFF1A1915);
  static const Color ringTrack = Color(0xFF2A2720);

  static const Color primaryPeach = Color(0xFFFFB367);
  static const Color primaryPeachDark = Color(0xFFE59C50);
  static const Color primaryPeachText = Color(0xFF2B1600);

  static const Color cream = Color(0xFFFFE9B4);
  static const Color brown = Color(0xFF713A00);
  static const Color lip = Color(0xFFB8732C);

  static const Color pillBrown = Color(0xFF5D3409);
  static const Color pillBorder = Color(0xFF7E480F);
  static const Color pillText = Color(0xFFFDF0DE);

  static const Color textWhite = Color(0xFFFCFFFA);
  static const Color textGrey = Color(0xFFA8A69E);
  static const Color textSubtle = Color(0xFF6E6C65);

  static const Color accentGreen = Color(0xFF79D056);
  static const Color accentRed = Color(0xFFFC4A52);
  static const Color accentOrange = Color(0xFFFFB367);

  static ThemeData darkTheme = ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: background,
    primaryColor: primaryPeach,
    colorScheme: const ColorScheme.dark(
      primary: primaryPeach,
      surface: surface,
      onPrimary: primaryPeachText,
      onSurface: textWhite,
    ),
    textTheme: GoogleFonts.interTextTheme(
      ThemeData.dark().textTheme,
    ).copyWith(
      displayLarge: GoogleFonts.outfit(
        fontSize: 32,
        fontWeight: FontWeight.bold,
        color: textWhite,
        letterSpacing: -0.5,
      ),
      displayMedium: GoogleFonts.outfit(
        fontSize: 26,
        fontWeight: FontWeight.bold,
        color: textWhite,
        letterSpacing: -0.5,
      ),
      titleLarge: GoogleFonts.outfit(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: textWhite,
      ),
      bodyLarge: GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: textWhite,
      ),
      bodyMedium: GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.normal,
        color: textGrey,
      ),
    ),
  );
}
