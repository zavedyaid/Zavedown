import 'package:flutter/material.dart';

/// Design tokens lifted from api.zavedya.id — a neo-brutalist system:
/// sharp corners (radius 0), 2px hard borders, hard offset shadows, a single
/// red accent on warm off-white / near-black.
class ZavColors {
  // Light
  static const paper = Color(0xFFF7F5F1); // background  (hsl 40 24% 96%)
  static const card = Color(0xFFFFFFFF);
  static const muted = Color(0xFFEEEAE4); // hsl 40 14% 92%
  static const ink = Color(0xFF171717); // hsl 0 0% 9%
  static const mutedFg = Color(0xFF616161);
  static const line = Color(0xFF171717);

  // Dark
  static const darkBg = Color(0xFF131316); // hsl 240 6% 8%
  static const darkCard = Color(0xFF1D1D20); // hsl 240 5% 12%
  static const darkMuted = Color(0xFF2A2A2E);
  static const darkInk = Color(0xFFF5F5F5);

  // Brand — hsl(4 88% 52%) light, hsl(4 92% 60%) dark
  static const accent = Color(0xFFF02719);
  static const accentDark = Color(0xFFF4483A);
  static const accentFg = Color(0xFFFFFFFF);

  static const ok = Color(0xFF128A4B);
  static const warn = Color(0xFFB26A00);

  // Logo mark — the interlocking "ZD" monogram (see tool/gen_icon.py).
  static const brandLight = Color(0xFF54C5F8);
  static const brandDark = Color(0xFF01579B);
  static const brandMid = Color(0xFF29B6F6);
}

class ZavTheme {
  static const shadowBtn = Offset(4, 4);
  static const shadowCard = Offset(6, 6);
  static const shadowFloat = Offset(9, 9);

  static ThemeData light() => _base(
        bg: ZavColors.paper,
        card: ZavColors.card,
        ink: ZavColors.ink,
        muted: ZavColors.muted,
        mutedFg: ZavColors.mutedFg,
        accent: ZavColors.accent,
        brightness: Brightness.light,
      );

  static ThemeData dark() => _base(
        bg: ZavColors.darkBg,
        card: ZavColors.darkCard,
        ink: ZavColors.darkInk,
        muted: ZavColors.darkMuted,
        mutedFg: const Color(0xFFB4B4B8),
        accent: ZavColors.accentDark,
        brightness: Brightness.dark,
      );

  static ThemeData _base({
    required Color bg,
    required Color card,
    required Color ink,
    required Color muted,
    required Color mutedFg,
    required Color accent,
    required Brightness brightness,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
      ).copyWith(
        surface: bg,
        primary: accent,
        onPrimary: ZavColors.accentFg,
      ),
      fontFamily: 'Nunito',
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
        fontFamily: 'Nunito',
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: card,
        foregroundColor: ink,
        elevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        hintStyle: TextStyle(color: mutedFg, fontFamily: 'DMMono', fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: _border(ink),
        enabledBorder: _border(ink),
        focusedBorder: _border(accent),
        errorBorder: _border(ZavColors.accent),
        focusedErrorBorder: _border(ZavColors.accent),
      ),
      dividerTheme: DividerThemeData(color: ink.withValues(alpha: 0.15), thickness: 2),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(
          color: brightness == Brightness.dark ? ZavColors.ink : ZavColors.card,
          fontFamily: 'DMMono',
          fontSize: 12.5,
        ),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      splashFactory: NoSplash.splashFactory,
    );
  }

  static OutlineInputBorder _border(Color c) => OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: c, width: 2),
      );
}
