import 'package:flutter/material.dart';

/// Professional dark camera UI palette.
class AppColors {
  static const bg = Color(0xFF090B0E);
  static const card = Color(0xFF12161D);
  static const cardAlt = Color(0xFF171C25);
  static const border = Color(0xFF1E242E);
  static const amber = Color(0xFFF59E0B);
  static const amberSoft = Color(0xFFFBBF24);
  static const cyan = Color(0xFF38BDF8);
  static const text = Color(0xFFF1F5F9);
  static const muted = Color(0xFF8A94A6);
  static const green = Color(0xFF34D399);
  static const red = Color(0xFFF87171);
  static const violet = Color(0xFFA78BFA);
  static const pink = Color(0xFFF472B6);
  static const blue = Color(0xFF60A5FA);
  static const orange = Color(0xFFFB923C);
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: 'Roboto',
  );
  final scheme = const ColorScheme.dark(
    primary: AppColors.amber,
    onPrimary: Color(0xFF1A1204),
    secondary: AppColors.cyan,
    onSecondary: Color(0xFF04141F),
    surface: AppColors.card,
    onSurface: AppColors.text,
    surfaceContainerHighest: AppColors.cardAlt,
    outline: AppColors.border,
    error: AppColors.red,
  );
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.bg,
    canvasColor: AppColors.bg,
    colorScheme: scheme,
    dividerColor: AppColors.border,
    cardColor: AppColors.card,
    splashColor: Colors.white10,
    highlightColor: Colors.white10,
    textTheme: base.textTheme.apply(bodyColor: AppColors.text, displayColor: AppColors.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: AppColors.text),
      titleTextStyle: TextStyle(
        color: AppColors.text,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: AppColors.amber,
      inactiveTrackColor: AppColors.border,
      thumbColor: AppColors.amber,
      overlayColor: const Color(0x22F59E0B),
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      valueIndicatorColor: AppColors.cardAlt,
      valueIndicatorTextStyle: const TextStyle(color: AppColors.text, fontSize: 11),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.cardAlt,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      hintStyle: const TextStyle(color: AppColors.muted, fontSize: 13),
      labelStyle: const TextStyle(color: AppColors.muted, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.amber, width: 1.4),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.cardAlt,
      contentTextStyle: TextStyle(color: AppColors.text, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: const Color(0xFF0C0F14),
      surfaceTintColor: Colors.transparent,
      indicatorColor: const Color(0x26F59E0B),
      height: 66,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? AppColors.amber : AppColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected) ? AppColors.amber : AppColors.muted,
        ),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.card,
      surfaceTintColor: Colors.transparent,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.amber,
      selectionColor: Color(0x55F59E0B),
      selectionHandleColor: AppColors.amber,
    ),
  );
}
