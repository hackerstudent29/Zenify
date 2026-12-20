import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import 'zen_tokens.dart';

/// iOS 27 lets people dial Liquid Glass up or down; we mirror that. It also
/// doubles as the performance valve: [GlassStrength.off] swaps every blur for
/// a flat tint so low-end Android devices stay at full frame rate.
enum GlassStrength { off, low, medium, high }

extension GlassStrengthX on GlassStrength {
  double get sigma => const [0.0, 8.0, 16.0, 26.0][index];
  double get tintAlpha => const [0.92, 0.72, 0.58, 0.44][index];
}

class ZenGlassScope extends InheritedWidget {
  const ZenGlassScope({super.key, required this.strength, required super.child});
  final GlassStrength strength;

  static GlassStrength of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ZenGlassScope>()?.strength ?? GlassStrength.medium;

  @override
  bool updateShouldNotify(ZenGlassScope old) => old.strength != strength;
}

/// A frosted surface. Keep the number of live glass layers on one screen small
/// (2-3): every [BackdropFilter] is a full-screen readback on the GPU.
class ZenGlass extends StatelessWidget {
  const ZenGlass({
    super.key,
    required this.child,
    this.radius = ZenRadius.l,
    this.padding,
    this.tint = ZenColors.surface,
    this.borderColor = ZenColors.stroke,
    this.strength,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color tint;
  final Color borderColor;
  final GlassStrength? strength;

  @override
  Widget build(BuildContext context) {
    final s = strength ?? ZenGlassScope.of(context);
    final shape = BorderRadius.circular(radius);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        color: tint.withValues(alpha: s.tintAlpha),
        border: Border.all(color: borderColor, width: 0.8),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0x14FFFFFF),
            const Color(0x00FFFFFF),
            tint.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
    if (s == GlassStrength.off) {
      return ClipRRect(borderRadius: shape, child: surface);
    }
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: s.sigma, sigmaY: s.sigma),
          child: surface,
        ),
      ),
    );
  }
}
