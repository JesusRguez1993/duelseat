import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta "Berenjena".
class AppColors {
  AppColors._();

  static const aubergine = Color(0xFF2A1533);
  static const aubergineSoft = Color(0xFF5B2A6E);
  static const peach = Color(0xFFFFB08A);
  static const peachSoft = Color(0xFFFFF1EA);
  static const peachInk = Color(0xFF7A4A33);
  static const mint = Color(0xFF6FD6B8);
  static const mintSoft = Color(0xFFE4F8F1);
  static const mintInk = Color(0xFF146150);
  static const lavender = Color(0xFFF1ECF5);
  static const lavenderInk = Color(0xFF5B4766);
  static const background = Color(0xFFFBF8FC);
  static const border = Color(0xFFEEE6F2);
  static const ink = Color(0xFF24152B);
  static const muted = Color(0xFF6E5E77);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.aubergine,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.aubergine,
    onPrimary: Colors.white,
    primaryContainer: AppColors.lavender,
    onPrimaryContainer: AppColors.aubergine,
    secondary: AppColors.peach,
    onSecondary: AppColors.aubergine,
    secondaryContainer: AppColors.peachSoft,
    onSecondaryContainer: AppColors.peachInk,
    tertiary: AppColors.mintInk,
    onTertiary: Colors.white,
    tertiaryContainer: AppColors.mintSoft,
    onTertiaryContainer: AppColors.mintInk,
    surface: AppColors.background,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    outlineVariant: AppColors.border,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = GoogleFonts.outfitTextTheme(base.textTheme).apply(
    bodyColor: AppColors.ink,
    displayColor: AppColors.ink,
  );
  final font = GoogleFonts.outfit().fontFamily;
  final r18 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.aubergine,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      titleTextStyle: TextStyle(
        fontFamily: font,
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Colors.white70,
      indicatorColor: AppColors.peach,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: Colors.transparent,
      labelStyle: TextStyle(fontFamily: font, fontWeight: FontWeight.w600, fontSize: 15),
      unselectedLabelStyle: TextStyle(fontFamily: font, fontSize: 15),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: r18,
        minimumSize: const Size(48, 50),
        textStyle: TextStyle(fontFamily: font, fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: r18,
        minimumSize: const Size(48, 50),
        foregroundColor: AppColors.aubergine,
        side: const BorderSide(color: AppColors.border, width: 1.5),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.peach,
      foregroundColor: AppColors.aubergine,
      elevation: 2,
      shape: r18,
      extendedTextStyle:
          TextStyle(fontFamily: font, fontWeight: FontWeight.w700, fontSize: 15),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.border, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.aubergineSoft, width: 2),
      ),
    ),
    // Marcado = relleno berenjena, texto blanco y ✓. Sin marcar = blanco con borde.
    chipTheme: ChipThemeData(
      showCheckmark: true,
      checkmarkColor: Colors.white,
      shape: const StadiumBorder(),
      side: WidgetStateBorderSide.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.selected)
                ? AppColors.aubergineSoft
                : const Color(0xFFD9CCE0),
            width: 1.2,
          )),
      color: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return AppColors.lavender;
        if (states.contains(WidgetState.selected)) return AppColors.aubergineSoft;
        return Colors.white;
      }),
      labelStyle: WidgetStateTextStyle.resolveWith((states) => TextStyle(
            fontFamily: font,
            color: states.contains(WidgetState.selected) ? Colors.white : AppColors.ink,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          )),
      iconTheme: const IconThemeData(color: AppColors.aubergineSoft, size: 18),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(r18),
        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.border, width: 1.5)),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.aubergine,
      contentTextStyle: TextStyle(fontFamily: font, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border),
  );
}
