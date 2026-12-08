import 'package:flutter/material.dart';

/// ألوان وستايل كاشير السباكة (كحلي + دهبي) على نظام Khalifa Tech.
class Brand {
  Brand._();
  static const navy50 = Color(0xFFEEF3FB);
  static const navy100 = Color(0xFFDAE4F6);
  static const navy200 = Color(0xFFB5C9ED);
  static const navy300 = Color(0xFF80A3DF);
  static const navy500 = Color(0xFF1B469E);
  static const navy600 = Color(0xFF12347C);
  static const navy700 = Color(0xFF0B245C);
  static const navy800 = Color(0xFF081B47);
  static const navy900 = Color(0xFF051233);

  static const gold50 = Color(0xFFFEF9EC);
  static const gold200 = Color(0xFFF3D991);
  static const gold300 = Color(0xFFE8BE55);
  static const gold400 = Color(0xFFDDA425);
  static const gold500 = Color(0xFFC88A0E);
  static const gold700 = Color(0xFF8C5A04);

  static const slate50 = Color(0xFFF8FAFC);
  static const slate100 = Color(0xFFF1F5F9);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate300 = Color(0xFFCBD5E1);
  static const slate500 = Color(0xFF64748B);
  static const slate900 = Color(0xFF0F172A);

  static const darkBg = Color(0xFF0A1226);
  static const darkSurface = Color(0xFF101A33);
  static const darkBorder = Color(0xFF22325A);
}

bool isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

/// لون حدود الكروت (slate-200 في الفاتح).
Color cardBorder(BuildContext context) => isDark(context) ? Brand.darkBorder : Brand.slate200;

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final border = dark ? Brand.darkBorder : Brand.slate200;
  final scheme = ColorScheme.fromSeed(seedColor: Brand.navy700, brightness: b).copyWith(
    primary: dark ? Brand.navy300 : Brand.navy700,
    onPrimary: dark ? Brand.navy900 : Colors.white,
    primaryContainer: dark ? Brand.navy800 : Brand.navy50,
    onPrimaryContainer: dark ? Brand.navy100 : Brand.navy800,
    secondary: Brand.gold500,
    surface: dark ? Brand.darkSurface : Colors.white,
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: border),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Cairo',
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? Brand.darkBg : Brand.slate50,
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.navy700,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: dark ? Brand.darkBg : Brand.slate50,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: Colors.red.shade600),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: Colors.red.shade600, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        side: BorderSide(color: border),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: WidgetStatePropertyAll(dark ? Brand.navy800 : Brand.navy50),
      headingTextStyle: TextStyle(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w700,
        color: dark ? Brand.navy100 : Brand.navy800,
      ),
    ),
    dividerTheme: DividerThemeData(color: border, space: 1),
  );
}
