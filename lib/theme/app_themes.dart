import 'package:flutter/material.dart';

enum AppThemeMode { light, dark, sepia, night }

@immutable
class Imp2SemanticColors extends ThemeExtension<Imp2SemanticColors> {
  final Color correctBg;
  final Color correctBorder;
  final Color correctInk;
  final Color correctBadgeBg;
  final Color correctBadgeInk;
  final Color wrongBg;
  final Color wrongBorder;
  final Color wrongInk;
  final Color warningBg;
  final Color warningBorder;
  final Color warningInk;
  final Color clueBg;
  final Color clueUnderline;
  final Color cardBg;
  final Color cardBorder;

  const Imp2SemanticColors({
    required this.correctBg,
    required this.correctBorder,
    required this.correctInk,
    required this.correctBadgeBg,
    required this.correctBadgeInk,
    required this.wrongBg,
    required this.wrongBorder,
    required this.wrongInk,
    required this.warningBg,
    required this.warningBorder,
    required this.warningInk,
    required this.clueBg,
    required this.clueUnderline,
    required this.cardBg,
    required this.cardBorder,
  });

  static Imp2SemanticColors of(BuildContext context) {
    return Theme.of(context).extension<Imp2SemanticColors>() ?? light;
  }

  static const light = Imp2SemanticColors(
    correctBg: Color(0xFFECFDF3),
    correctBorder: Color(0xFF15803D),
    correctInk: Color(0xFF15803D),
    correctBadgeBg: Color(0xFF15803D),
    correctBadgeInk: Color(0xFFFFFFFF),
    wrongBg: Color(0xFFFEF2F2),
    wrongBorder: Color(0xFFB91C1C),
    wrongInk: Color(0xFFB91C1C),
    warningBg: Color(0xFFFEF3C7),
    warningBorder: Color(0xFFD97706),
    warningInk: Color(0xFF92400E),
    clueBg: Color(0x26DC2626),
    clueUnderline: Color(0xFFDC2626),
    cardBg: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE2E0EC),
  );

  static const sepia = Imp2SemanticColors(
    correctBg: Color(0xFFE3F5E8),
    correctBorder: Color(0xFF15803D),
    correctInk: Color(0xFF14532D),
    correctBadgeBg: Color(0xFF15803D),
    correctBadgeInk: Color(0xFFFFFFFF),
    wrongBg: Color(0xFFFCE4E4),
    wrongBorder: Color(0xFFB91C1C),
    wrongInk: Color(0xFF991B1B),
    warningBg: Color(0xFFFDECC8),
    warningBorder: Color(0xFFB45309),
    warningInk: Color(0xFF78350F),
    clueBg: Color(0x24B91C1C),
    clueUnderline: Color(0xFFB91C1C),
    cardBg: Color(0xFFFFFDF9),
    cardBorder: Color(0xFFD9CBB5),
  );

  static const dark = Imp2SemanticColors(
    correctBg: Color(0x2E16A34A),
    correctBorder: Color(0xFF4ADE80),
    correctInk: Color(0xFF86EFAC),
    correctBadgeBg: Color(0xFF4ADE80),
    correctBadgeInk: Color(0xFF052E16),
    wrongBg: Color(0x2EEF4444),
    wrongBorder: Color(0xFFF87171),
    wrongInk: Color(0xFFFCA5A5),
    warningBg: Color(0x2EF59E0B),
    warningBorder: Color(0xFFFBBF24),
    warningInk: Color(0xFFFCD34D),
    clueBg: Color(0x33F87171),
    clueUnderline: Color(0xFFF87171),
    cardBg: Color(0xFF1A1924),
    cardBorder: Color(0xFF2E2C3E),
  );

  static const night = Imp2SemanticColors(
    correctBg: Color(0x2B22C55E),
    correctBorder: Color(0xFF4ADE80),
    correctInk: Color(0xFF86EFAC),
    correctBadgeBg: Color(0xFF4ADE80),
    correctBadgeInk: Color(0xFF052E16),
    wrongBg: Color(0x2BEF4444),
    wrongBorder: Color(0xFFF87171),
    wrongInk: Color(0xFFFCA5A5),
    warningBg: Color(0x2BF59E0B),
    warningBorder: Color(0xFFFBBF24),
    warningInk: Color(0xFFFCD34D),
    clueBg: Color(0x33FB923C),
    clueUnderline: Color(0xFFFB923C),
    cardBg: Color(0xFF1C1611),
    cardBorder: Color(0xFF33281E),
  );

  @override
  Imp2SemanticColors copyWith({
    Color? correctBg,
    Color? correctBorder,
    Color? correctInk,
    Color? correctBadgeBg,
    Color? correctBadgeInk,
    Color? wrongBg,
    Color? wrongBorder,
    Color? wrongInk,
    Color? warningBg,
    Color? warningBorder,
    Color? warningInk,
    Color? clueBg,
    Color? clueUnderline,
    Color? cardBg,
    Color? cardBorder,
  }) {
    return Imp2SemanticColors(
      correctBg: correctBg ?? this.correctBg,
      correctBorder: correctBorder ?? this.correctBorder,
      correctInk: correctInk ?? this.correctInk,
      correctBadgeBg: correctBadgeBg ?? this.correctBadgeBg,
      correctBadgeInk: correctBadgeInk ?? this.correctBadgeInk,
      wrongBg: wrongBg ?? this.wrongBg,
      wrongBorder: wrongBorder ?? this.wrongBorder,
      wrongInk: wrongInk ?? this.wrongInk,
      warningBg: warningBg ?? this.warningBg,
      warningBorder: warningBorder ?? this.warningBorder,
      warningInk: warningInk ?? this.warningInk,
      clueBg: clueBg ?? this.clueBg,
      clueUnderline: clueUnderline ?? this.clueUnderline,
      cardBg: cardBg ?? this.cardBg,
      cardBorder: cardBorder ?? this.cardBorder,
    );
  }

  @override
  Imp2SemanticColors lerp(ThemeExtension<Imp2SemanticColors>? other, double t) {
    if (other is! Imp2SemanticColors) return this;
    return Imp2SemanticColors(
      correctBg: Color.lerp(correctBg, other.correctBg, t)!,
      correctBorder: Color.lerp(correctBorder, other.correctBorder, t)!,
      correctInk: Color.lerp(correctInk, other.correctInk, t)!,
      correctBadgeBg: Color.lerp(correctBadgeBg, other.correctBadgeBg, t)!,
      correctBadgeInk: Color.lerp(correctBadgeInk, other.correctBadgeInk, t)!,
      wrongBg: Color.lerp(wrongBg, other.wrongBg, t)!,
      wrongBorder: Color.lerp(wrongBorder, other.wrongBorder, t)!,
      wrongInk: Color.lerp(wrongInk, other.wrongInk, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      warningBorder: Color.lerp(warningBorder, other.warningBorder, t)!,
      warningInk: Color.lerp(warningInk, other.warningInk, t)!,
      clueBg: Color.lerp(clueBg, other.clueBg, t)!,
      clueUnderline: Color.lerp(clueUnderline, other.clueUnderline, t)!,
      cardBg: Color.lerp(cardBg, other.cardBg, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
    );
  }
}

class AppThemes {
  static ThemeData getTheme(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.dark:
        final cs = ColorScheme.fromSeed(
          seedColor: const Color(0xFF8B6CF6),
          brightness: Brightness.dark,
          surface: const Color(0xFF14131C),
        ).copyWith(
          primary: const Color(0xFFA78BFA),
          onSurface: const Color(0xFFECEAF5),
          onSurfaceVariant: const Color(0xFFB5B0C9),
          outlineVariant: const Color(0xFF2E2C3E),
          surfaceContainerLowest: const Color(0xFF1A1924),
        );
        return _buildTheme(cs, const Color(0xFF0E0D14), Imp2SemanticColors.dark);

      case AppThemeMode.sepia:
        final cs = ColorScheme.fromSeed(
          seedColor: const Color(0xFF9A4106),
          brightness: Brightness.light,
          surface: const Color(0xFFFBF5E9),
        ).copyWith(
          primary: const Color(0xFF9A4106),
          onSurface: const Color(0xFF2C2117),
          onSurfaceVariant: const Color(0xFF5C4B3B),
          outlineVariant: const Color(0xFFD9CBB5),
          surfaceContainerLowest: const Color(0xFFFFFDF9),
          surfaceContainerLow: const Color(0xFFFBF5E9),
          surfaceContainerHighest: const Color(0xFFE8DEC9),
        );
        return _buildTheme(cs, const Color(0xFFF3EBDC), Imp2SemanticColors.sepia);

      case AppThemeMode.night:
        final cs = ColorScheme.fromSeed(
          seedColor: const Color(0xFFD97706),
          brightness: Brightness.dark,
          surface: const Color(0xFF16120D),
        ).copyWith(
          primary: const Color(0xFFF59E0B),
          onSurface: const Color(0xFFF2E8DC),
          onSurfaceVariant: const Color(0xFFC2B2A1),
          outlineVariant: const Color(0xFF33281E),
          surfaceContainerLowest: const Color(0xFF1C1611),
        );
        return _buildTheme(cs, const Color(0xFF120E0A), Imp2SemanticColors.night);

      case AppThemeMode.light:
        final cs = ColorScheme.fromSeed(
          seedColor: const Color(0xFF5234C7),
          brightness: Brightness.light,
          surface: const Color(0xFFFFFFFF),
        ).copyWith(
          primary: const Color(0xFF5234C7),
          onSurface: const Color(0xFF181622),
          onSurfaceVariant: const Color(0xFF534F66),
          outlineVariant: const Color(0xFFE2E0EC),
          surfaceContainerLowest: const Color(0xFFFFFFFF),
        );
        return _buildTheme(cs, const Color(0xFFF5F4FA), Imp2SemanticColors.light);
    }
  }

  static ThemeData _buildTheme(ColorScheme cs, Color scaffoldBg, Imp2SemanticColors sem) {
    return ThemeData(
      useMaterial3: true,
      brightness: cs.brightness,
      colorScheme: cs,
      scaffoldBackgroundColor: scaffoldBg,
      cardColor: sem.cardBg,
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      extensions: [sem],
    );
  }

  static String label(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return '☀️ Light';
      case AppThemeMode.dark:
        return '🌙 Dark';
      case AppThemeMode.sepia:
        return '📖 Sepia';
      case AppThemeMode.night:
        return '🕯️ Night';
    }
  }
}
