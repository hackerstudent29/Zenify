import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Apple Music SF Pro Typography Hierarchy.
/// Uses native San Francisco Pro Text and Display families bundled in the app,
/// with platform-aware resolution and comprehensive Indic/Asian/Arabic fallbacks.
class AppTypography {
  static const String fontPro = 'SF Pro';
  static const String fontDisplay = 'SF Pro Display';

  static final bool isApple = defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  static String get effectiveFontPro => isApple ? '.SF Pro Text' : fontPro;
  static String get effectiveFontDisplay => isApple ? '.SF Pro Display' : fontDisplay;

  /// Universal fallback fonts for Indic, Asian, Arabic, Hebrew and Emoji scripts
  /// to ensure consistent rendering across Android and iOS devices.
  static const List<String> fontFamilyFallback = [
    'Tamil Sangam MN',
    'Noto Sans Tamil',
    'Noto Sans Devanagari',
    'Noto Sans Telugu',
    'Noto Sans Malayalam',
    'Noto Sans Kannada',
    'Noto Sans Bengali',
    'Noto Sans Gurmukhi',
    'Noto Sans Gujarati',
    'Noto Sans Oriya',
    'Noto Sans Hebrew',
    'SF Arabic',
    'Noto Sans Arabic',
    'Noto Sans JP',
    'Noto Sans KR',
    'Nirmala UI',
    'Tamil Sangam MN',
    'Kohinoor Devanagari',
    'Kohinoor Telugu',
    'Kohinoor Bangla',
    'Apple Color Emoji',
    'Noto Color Emoji',
    'Roboto',
    'sans-serif',
  ];

  // ── Locked-Down 9-Role Canonical Typography Scale ─────────────────────────

  static const TextStyle displayHero = TextStyle(
    fontFamily: fontDisplay,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    height: 1.1,
    color: AppColors.textPrimary,
  );

  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontDisplay,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 1.15,
    color: AppColors.textPrimary,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: fontDisplay,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.45,
    height: 1.2,
    color: AppColors.textPrimary,
  );

  static const TextStyle rowTitle = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.25,
    height: 1.25,
    color: AppColors.textPrimary,
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.23,
    height: 1.25,
    color: AppColors.textPrimary,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.15,
    height: 1.35,
    color: AppColors.textPrimary,
  );

  static const TextStyle subtitle = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.23,
    height: 1.25,
    color: Color(0xFF8E8E93),
  );

  static const TextStyle micro = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.4,
    height: 1.2,
    color: AppColors.textTertiary,
  );

  static const TextStyle numericDisplay = TextStyle(
    fontFamily: fontDisplay,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.0,
    height: 1.0,
    fontFeatures: [FontFeature.tabularFigures()],
    color: AppColors.textPrimary,
  );

  // ── Semantic Aliases Mapped to the 9 Canonical Roles ──────────────────────

  static const TextStyle largeTitle = displayHero;
  static const TextStyle title1 = titleLarge;
  static const TextStyle title2 = sectionTitle;
  static const TextStyle title3 = sectionTitle;
  static const TextStyle headline = rowTitle;

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.15,
    height: 1.35,
    color: AppColors.textPrimary,
  );

  static const TextStyle subhead = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.1,
    height: 1.25,
    color: AppColors.textSecondary,
  );

  static const TextStyle footnote = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.1,
    height: 1.25,
    color: AppColors.textTertiary,
  );

  static const TextStyle caption = micro;

  static const TextStyle timer = TextStyle(
    fontFamily: fontPro,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    height: 1.2,
    fontFeatures: [FontFeature.tabularFigures()],
    color: AppColors.textSecondary,
  );

  static const TextStyle lyricsActive = TextStyle(
    fontFamily: fontDisplay,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: AppColors.textPrimary,
  );

  static const TextStyle lyricsInactive = TextStyle(
    fontFamily: fontDisplay,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: AppColors.textTertiary,
  );
}
