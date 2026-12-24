import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta "Berenjena".
class AppColors {
  AppColors._();

  /// Modo oscuro activo (lo fija la app al construir el tema).
  static bool dark = false;

  static const aubergine = Color(0xFF2A1533);
  static const peach = Color(0xFFFFB08A);
  static const mint = Color(0xFF6FD6B8);

  static Color get aubergineSoft => dark ? const Color(0xFFCDA8DE) : const Color(0xFF5B2A6E);
  static Color get peachSoft => dark ? const Color(0xFF3A2621) : const Color(0xFFFFF1EA);
  static Color get peachInk => dark ? const Color(0xFFFFC9AE) : const Color(0xFF7A4A33);
  static Color get mintSoft => dark ? const Color(0xFF15302A) : const Color(0xFFE4F8F1);
  static Color get mintInk => dark ? const Color(0xFF8EE6CC) : const Color(0xFF146150);
  static Color get lavender => dark ? const Color(0xFF2D1E36) : const Color(0xFFF1ECF5);
  static Color get lavenderInk => dark ? const Color(0xFFDCCBE6) : const Color(0xFF5B4766);
  static Color get background => dark ? const Color(0xFF130A17) : const Color(0xFFFBF8FC);
  static Color get surface => dark ? const Color(0xFF211528) : Colors.white;
  static Color get border => dark ? const Color(0xFF3B2B44) : const Color(0xFFEEE6F2);
  static Color get ink => dark ? const Color(0xFFF4ECF7) : const Color(0xFF24152B);
  static Color get muted => dark ? const Color(0xFFB9A9C2) : const Color(0xFF6E5E77);
}

ThemeData buildTheme({bool dark = false}) {
  AppColors.dark = dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.aubergine,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: dark ? const Color(0xFFCDA8DE) : AppColors.aubergine,
    onPrimary: dark ? AppColors.aubergine : Colors.white,
    primaryContainer: AppColors.lavender,
    onPrimaryContainer: dark ? AppColors.ink : AppColors.aubergine,
    secondary: AppColors.peach,
    onSecondary: AppColors.aubergine,
    secondaryContainer: AppColors.peachSoft,
    onSecondaryContainer: AppColors.peachInk,
    tertiary: AppColors.mintInk,
    onTertiary: Colors.white,
    tertiaryContainer: AppColors.mintSoft,
    onTertiaryContainer: AppColors.mintInk,
    surface: AppColors.background,
    surfaceContainerLow: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surface,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    outlineVariant: AppColors.border,
    outline: AppColors.muted,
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
      color: AppColors.surface,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: AppColors.border),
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
        foregroundColor: dark ? AppColors.ink : AppColors.aubergine,
        side: BorderSide(color: AppColors.border, width: 1.5),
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
      fillColor: AppColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.border, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.aubergineSoft, width: 2),
      ),
    ),
    // Marcado = relleno berenjena, texto blanco y ✓. Sin marcar = blanco con borde.
    chipTheme: ChipThemeData(
      showCheckmark: true,
      // En oscuro el fondo marcado es lila claro: texto oscuro para que se lea.
      checkmarkColor: dark ? AppColors.aubergine : Colors.white,
      selectedColor: AppColors.aubergineSoft,
      secondarySelectedColor: AppColors.aubergineSoft,
      secondaryLabelStyle: TextStyle(
        fontFamily: font,
        color: dark ? AppColors.aubergine : Colors.white,
        fontWeight: FontWeight.w700,
      ),
      shape: const StadiumBorder(),
      side: WidgetStateBorderSide.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.selected)
                ? AppColors.aubergineSoft
                : (dark ? const Color(0xFF4A3854) : const Color(0xFFD9CCE0)),
            width: 1.2,
          )),
      color: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return AppColors.lavender;
        if (states.contains(WidgetState.selected)) return AppColors.aubergineSoft;
        return AppColors.surface;
      }),
      // Color por estado dentro del TextStyle (así lo resuelven los chips de Material 3;
      // con WidgetStateTextStyle el texto de los no marcados salía casi invisible en oscuro).
      labelStyle: TextStyle(
        fontFamily: font,
        fontWeight: FontWeight.w600,
        color: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return dark ? AppColors.aubergine : Colors.white;
          if (states.contains(WidgetState.disabled)) return AppColors.muted;
          return AppColors.ink;
        }),
      ),
      iconTheme: IconThemeData(color: AppColors.aubergineSoft, size: 18),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(r18),
        side: WidgetStatePropertyAll(BorderSide(color: AppColors.border, width: 1.5)),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.aubergine,
      contentTextStyle: TextStyle(fontFamily: font, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dividerTheme: DividerThemeData(color: AppColors.border),
  );
}
