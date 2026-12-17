import 'package:flutter/material.dart';

/// 조명이 어두운 무대에서 박자와 경고를 빠르게 구분하는 색상 체계.
abstract final class StageTheme {
  static const background = Color(0xFF0F172A);
  static const card = Color(0xFF1E293B);
  static const skyBlue = Color(0xFF38BDF8);
  static const roseRed = Color(0xFFF43F5E);
  static const text = Color(0xFFF8FAFC);
  static const mutedText = Color(0xFFCBD5E1);
  static const strongBeat = skyBlue;
  static const warning = roseRed;

  static final ThemeData dark = _buildDark();

  static ThemeData _buildDark() {
    const colors = ColorScheme.dark(
      primary: skyBlue,
      onPrimary: background,
      secondary: roseRed,
      onSecondary: Colors.black,
      error: roseRed,
      onError: Colors.black,
      surface: background,
      surfaceContainer: card,
      surfaceContainerLow: card,
      onSurface: text,
      onSurfaceVariant: mutedText,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: colors);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      cardColor: card,
      cardTheme: const CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(56, 56),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: card,
        border: OutlineInputBorder(),
      ),
    );
  }
}
