import 'package:flutter/material.dart';

/// Shared background-adaptive foreground & divider resolver.
/// Derives secondary text, track numbers, metadata, chevrons, overflow icons,
/// and hairlines from the page's resolved dominant background colour so they
/// naturally share its hue instead of rendering cold static grey.
class AdaptivePalette {
  const AdaptivePalette({
    required this.background,
    required this.primary,
    required this.secondary,
    required this.muted,
    required this.divider,
    required this.menuIcon,
    required this.lowerBackground,
  });

  final Color background;
  final Color primary;
  final Color secondary;
  final Color muted;
  final Color divider;
  final Color menuIcon;
  final Color lowerBackground;

  /// Resolves a cohesive, high-readability palette for [bg].
  /// Neutral/black backgrounds stay neutral grey; coloured backgrounds (olive,
  /// rose/red, blue, teal, amber, etc.) shift secondary text into a lighter,
  /// desaturated tint of the same hue.
  factory AdaptivePalette.fromBackground(Color bg) {
    final hsl = HSLColor.fromColor(bg);
    final isNeutral = hsl.saturation < 0.08 || hsl.lightness < 0.05;

    final Color secondary;
    final Color muted;
    final Color menuIcon;
    final Color divider;

    if (isNeutral) {
      secondary = const Color(0xFFA8A8AE);
      muted = const Color(0xFF8E8E93);
      menuIcon = const Color(0xFFC4C4CA);
      divider = Colors.white.withValues(alpha: 0.14);
    } else {
      // Shift luminance up cleanly while preserving a muted fraction of the hue.
      final tintSat = (hsl.saturation * 0.42).clamp(0.08, 0.30);
      secondary = HSLColor.fromAHSL(1.0, hsl.hue, tintSat, 0.78).toColor();
      muted = HSLColor.fromAHSL(1.0, hsl.hue, tintSat * 0.9, 0.68).toColor();
      menuIcon = HSLColor.fromAHSL(1.0, hsl.hue, tintSat * 0.75, 0.80).toColor();
      divider = HSLColor.fromAHSL(0.24, hsl.hue, tintSat, 0.78).toColor();
    }

    // Gradually darken lower recommendation sections without abrupt banding.
    final lowerBackground = Color.lerp(bg, Colors.black, 0.28)!;

    return AdaptivePalette(
      background: bg,
      primary: Colors.white,
      secondary: secondary,
      muted: muted,
      divider: divider,
      menuIcon: menuIcon,
      lowerBackground: lowerBackground,
    );
  }
}

/// Compact, substantial vertical 3-dot overflow icon with a guaranteed 44×44
/// interaction area and zero circular background.
class AdaptiveMoreDots extends StatelessWidget {
  const AdaptiveMoreDots({
    super.key,
    required this.color,
    required this.onTap,
    this.dotSize = 3.5,
    this.dotSpacing = 2.6,
    this.semanticLabel = 'More options',
  });

  final Color color;
  final VoidCallback onTap;
  final double dotSize;
  final double dotSpacing;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) SizedBox(height: dotSpacing),
                  Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
