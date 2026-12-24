import 'dart:math' as math;
import 'package:flutter/painting.dart';

import 'rarity.dart';

export 'rarity.dart';

/// Zen design system, single source of truth for every Replay, profile and
/// achievement surface: dark "luxury ink" neutrals, a champagne-gold premium
/// accent, one signal accent and six rarity colors.
abstract final class ZenColors {
  static const ink = Color(0xFF050507);
  static const base = Color(0xFF0A0A0E);
  static const surface = Color(0xFF121217);
  static const surfaceHi = Color(0xFF1A1A21);
  static const surfaceTop = Color(0xFF23232C);
  static const stroke = Color(0x1AFFFFFF);
  static const strokeStrong = Color(0x33FFFFFF);

  static const text = Color(0xFFF6F6F8);
  static const textDim = Color(0xA3F6F6F8);
  static const textFaint = Color(0x5CF6F6F8);

  /// Signal accent (actions, progress, live states).
  static const accent = Color(0xFFFA2D55);
  static const accentSoft = Color(0xFFFF7A93);
  static const success = Color(0xFF38D996);
  static const warning = Color(0xFFFFB547);

  /// Champagne-gold used for premium / achievement surfaces.
  static const goldHi = Color(0xFFFFF1BF);
  static const gold = Color(0xFFE9C46A);
  static const goldLo = Color(0xFF9A6B1F);
  static const goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldHi, gold, goldLo],
  );
  static const accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF5C7C), accent, Color(0xFFC21245)],
  );

  /// Deterministic per-seed palette so every song/artist gets its own tint
  /// even before artwork loads (and when it fails to).
  static List<Color> palette(String seed) {
    var h = 0;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    final hue = (h % 360).toDouble();
    return [
      HSLColor.fromAHSL(1, hue, 0.62, 0.34).toColor(),
      HSLColor.fromAHSL(1, (hue + 38) % 360, 0.70, 0.16).toColor(),
    ];
  }
}

extension RarityColors on Rarity {
  Color get color => const [
        Color(0xFF9AA5B4),
        Color(0xFF4FD08A),
        Color(0xFF4DA3FF),
        Color(0xFFB36BFF),
        Color(0xFFFFC24D),
        Color(0xFFFF4D74),
      ][index];

  Color get deep => const [
        Color(0xFF3A4250),
        Color(0xFF14543A),
        Color(0xFF123F78),
        Color(0xFF4A1C80),
        Color(0xFF7A4F0B),
        Color(0xFF7A1030),
      ][index];

}

abstract final class ZenSpace {
  static const double xs = 4, s = 8, m = 12, l = 16, xl = 24, xxl = 32, huge = 48;
  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: 20);
}

abstract final class ZenRadius {
  static const double s = 10, m = 16, l = 22, xl = 30, pill = 999;
}

abstract final class ZenType {
  static const _f = [FontFeature.tabularFigures()];

  static const display = TextStyle(
      fontSize: 32, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -0.8, color: ZenColors.text);
  static const title = TextStyle(
      fontSize: 24, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: ZenColors.text);
  static const headline = TextStyle(
      fontSize: 15, height: 1.25, fontWeight: FontWeight.w600, letterSpacing: -0.25, color: ZenColors.text);
  static const body = TextStyle(
      fontSize: 14, height: 1.35, fontWeight: FontWeight.w400, letterSpacing: -0.15, color: ZenColors.textDim);
  static const caption = TextStyle(
      fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w500, letterSpacing: -0.1, color: ZenColors.textFaint);
  static const eyebrow = TextStyle(
      fontSize: 11, height: 1.2, fontWeight: FontWeight.w600, letterSpacing: 0.5, color: ZenColors.textFaint);
  static const number = TextStyle(
      fontSize: 40,
      height: 1.0,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.0,
      color: ZenColors.text,
      fontFeatures: _f);
  static const numberSmall = TextStyle(
      fontSize: 20,
      height: 1.0,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      color: ZenColors.text,
      fontFeatures: _f);
}

/// Small shared math helpers used by painters and motion code.
abstract final class ZenMath {
  static double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
  static double lerp(double a, double b, double t) => a + (b - a) * t;
  static double map(double v, double inMin, double inMax, double outMin, double outMax) =>
      outMin + (outMax - outMin) * clamp01((v - inMin) / (inMax - inMin));
  static double deg(double d) => d * math.pi / 180;
}
