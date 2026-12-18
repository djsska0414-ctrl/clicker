import 'package:flutter/material.dart';

/// 조명이 어두운 무대에서 박자와 경고를 빠르게 구분하는 색상 체계.
abstract final class StageTheme {
  static const background = Color(0xFF07080A);
  static const card = Color(0xFF111216);
  static const surfaceElevated = Color(0xFF17191F);
  static const border = Color(0xFF262932);
  static const signalRed = Color(0xFFFF6363);
  static const accentWhite = Color(0xFFFFFFFF);
  static const text = Color(0xFFF5F6F8);
  static const mutedText = Color(0xFF9CA3AF);
  static const disabled = Color(0xFF525866);
  static const fontFamily = 'Pretendard';

  static const skyBlue = Color(0xFFE5E7EB);
  static const roseRed = signalRed;
  static const strongBeat = signalRed;
  static const warning = signalRed;

  static final ThemeData dark = _buildDark();

  static ThemeData _buildDark() {
    const colors = ColorScheme.dark(
      primary: accentWhite,
      onPrimary: background,
      secondary: signalRed,
      onSecondary: background,
      error: signalRed,
      onError: background,
      surface: background,
      surfaceContainer: card,
      surfaceContainerLow: card,
      surfaceContainerHigh: surfaceElevated,
      surfaceContainerHighest: surfaceElevated,
      outline: border,
      outlineVariant: border,
      onSurface: text,
      onSurfaceVariant: mutedText,
    );
    const hairline = BorderSide(color: border, width: 1);
    const corners = BorderRadius.all(Radius.circular(12));
    const buttonShape = RoundedRectangleBorder(borderRadius: corners);
    const inputBorder = OutlineInputBorder(
      borderRadius: corners,
      borderSide: hairline,
    );
    const errorBorder = OutlineInputBorder(
      borderRadius: corners,
      borderSide: BorderSide(color: signalRed, width: 1),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamily: fontFamily,
      disabledColor: disabled,
    );
    return base.copyWith(
      scaffoldBackgroundColor: background,
      cardColor: card,
      cardTheme: const CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: hairline,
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
          shape: buttonShape,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          side: hairline,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: buttonShape,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: card,
        selectedColor: surfaceElevated,
        checkmarkColor: signalRed,
        side: hairline,
        labelStyle: const TextStyle(fontFamily: fontFamily, color: text),
        secondaryLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          color: accentWhite,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surfaceElevated,
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: corners,
          borderSide: BorderSide(color: accentWhite, width: 1),
        ),
        errorBorder: errorBorder,
        focusedErrorBorder: errorBorder,
      ),
    );
  }
}
