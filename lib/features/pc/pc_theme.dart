import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Neutral, print-shop dark palette for the Zora Studio workspace.
/// Chrome stays quiet so the photograph and the histogram carry the colour.
class PcColors {
  PcColors._();

  static const Color bg = Color(0xFF111214);
  static const Color bar = Color(0xFF191B1E);
  static const Color panel = Color(0xFF1D2024);
  static const Color panelAlt = Color(0xFF23262B);
  static const Color section = Color(0xFF1A1C20);
  static const Color inset = Color(0xFF141619);
  static const Color canvas = Color(0xFF0C0D0F);
  static const Color border = Color(0xFF2D3137);
  static const Color borderSoft = Color(0xFF25292E);
  static const Color track = Color(0xFF383D45);
  static const Color text = Color(0xFFE4E7EA);
  static const Color textDim = Color(0xFFB4BAC1);
  static const Color muted = Color(0xFF858C95);
  static const Color faint = Color(0xFF5C636C);
  static const Color accent = Color(0xFFD6A05A);
  static const Color accentHi = Color(0xFFEFC994);
  static const Color accentInk = Color(0xFF1B1409);
  static const Color blue = Color(0xFF6FA8DC);
  static const Color green = Color(0xFF7FB58A);
  static const Color red = Color(0xFFD46E65);
}

/// HSL mixer channel swatches (same order as ToneAdjustments.hsl channels).
const List<Color> pcChannelColors = [
  Color(0xFFE0615A), // Red
  Color(0xFFE8913F), // Orange
  Color(0xFFE3C655), // Yellow
  Color(0xFF62B36B), // Green
  Color(0xFF4FC0C4), // Aqua
  Color(0xFF5B8FE3), // Blue
  Color(0xFF9A72DB), // Purple
  Color(0xFFD762B4), // Magenta
];

ThemeData buildPcTheme() {
  const scheme = ColorScheme.dark(
    primary: PcColors.accent,
    onPrimary: PcColors.accentInk,
    secondary: PcColors.blue,
    onSecondary: Color(0xFF08131E),
    surface: PcColors.panel,
    onSurface: PcColors.text,
    error: PcColors.red,
    onError: Colors.white,
    outline: PcColors.border,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: PcColors.bg,
    canvasColor: PcColors.panel,
    dividerColor: PcColors.borderSoft,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.white.withValues(alpha: 0.045),
    fontFamily: 'PcSans',
    visualDensity: VisualDensity.standard,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: PcColors.text, displayColor: PcColors.text),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: PcColors.accent,
      selectionColor: Color(0x55D6A05A),
      selectionHandleColor: PcColors.accent,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(
        color: const Color(0xFF2B2F35),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: PcColors.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      textStyle: const TextStyle(fontSize: 11.5, color: PcColors.text, fontWeight: FontWeight.w500),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.hovered) || states.contains(WidgetState.dragged)) return const Color(0xFF5A616B);
        return const Color(0xFF3D424A);
      }),
      crossAxisMargin: 2,
      mainAxisMargin: 2,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: PcColors.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: PcColors.border)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: PcColors.inset,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      hintStyle: const TextStyle(fontSize: 12, color: PcColors.faint),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: PcColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: PcColors.accent, width: 1.2)),
    ),
  );
}

/// Dense, letter-spaced section label used across the desktop chrome.
const TextStyle pcOverline = TextStyle(
  fontSize: 9.8,
  fontWeight: FontWeight.w800,
  letterSpacing: 1.5,
  color: PcColors.muted,
  height: 1.1,
);

const TextStyle pcLabel = TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: PcColors.textDim, height: 1.1);
const TextStyle pcValue = TextStyle(
  fontSize: 11.5,
  fontWeight: FontWeight.w600,
  color: PcColors.text,
  height: 1.1,
  fontFeatures: [FontFeature.tabularFigures()],
);

SystemMouseCursor pcCursor(SystemMouseCursor c) => c;
