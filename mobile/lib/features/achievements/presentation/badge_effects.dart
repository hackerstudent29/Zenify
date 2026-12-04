import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// Reusable animated effects for badges and title plates. Every function takes
/// a looping time [t] in 0..1, so one controller drives everything.
abstract final class BadgeFx {
  /// Soft pulsing halo behind an object.
  static void glow(Canvas c, Offset center, double r, Color color, double t, {double strength = 1}) {
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2);
    final a = (0.16 + 0.16 * pulse) * strength;
    final paint = Paint()
      ..shader = RadialGradient(colors: [color.withValues(alpha: a), color.withValues(alpha: 0)])
          .createShader(Rect.fromCircle(center: center, radius: r * (1 + 0.04 * pulse)));
    c.drawCircle(center, r * 1.1, paint);
  }

  /// Slowly rotating light rays (legendary and above).
  static void rays(Canvas c, Offset center, double r, Color color, double t, {int count = 10}) {
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(t * math.pi * 2 * 0.25);
    final p = Paint()
      ..shader = RadialGradient(colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)])
          .createShader(Rect.fromCircle(center: Offset.zero, radius: r));
    for (var i = 0; i < count; i++) {
      c.save();
      c.rotate(2 * math.pi * i / count);
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(-r * 0.07, -r)
        ..lineTo(r * 0.07, -r)
        ..close();
      c.drawPath(path, p);
      c.restore();
    }
    c.restore();
  }

  /// A bright diagonal band sweeping across [clip]. Idle between sweeps.
  static void shimmer(Canvas c, Path clip, Rect bounds, double t, {Color color = const Color(0xFFFFFFFF), double strength = 0.55}) {
    final phase = (t * 2) % 1; // two sweeps per loop
    if (phase > 0.55) return;
    final k = phase / 0.55;
    final x = bounds.left - bounds.width * 0.4 + k * bounds.width * 1.8;
    c.save();
    c.clipPath(clip);
    c.translate(x, bounds.top);
    c.rotate(-0.45);
    final w = bounds.width * 0.22;
    final band = Rect.fromLTWH(-w / 2, -bounds.height * 0.4, w, bounds.height * 1.8);
    c.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: strength),
          color.withValues(alpha: 0),
        ]).createShader(band),
    );
    c.restore();
  }

  static Path _star4(double r) {
    final p = Path();
    const n = 4;
    for (var i = 0; i < n * 2; i++) {
      final rad = i.isEven ? r : r * 0.28;
      final a = math.pi * i / n - math.pi / 2;
      final o = Offset(rad * math.cos(a), rad * math.sin(a));
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  /// Twinkling four-point stars orbiting the object.
  static void sparkles(Canvas c, Rect bounds, Color color, double t, {int n = 5}) {
    final center = bounds.center;
    final radius = bounds.shortestSide * 0.48;
    for (var i = 0; i < n; i++) {
      final phase = (t * 1.2 + i / n) % 1;
      final alpha = math.pow(math.sin(math.pi * phase), 2).toDouble();
      final ang = 2 * math.pi * i / n + t * math.pi * 2 * 0.18 + i;
      final dist = radius * (0.78 + 0.22 * ((i * 37) % 10) / 10);
      final o = center + Offset(math.cos(ang), math.sin(ang)) * dist;
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(phase * math.pi);
      c.drawPath(_star4(2.2 + 3.2 * alpha), Paint()..color = color.withValues(alpha: 0.95 * alpha));
      c.restore();
    }
  }

  /// Rising ember particles (mythic).
  static void embers(Canvas c, Rect bounds, Color color, double t, {int n = 7}) {
    for (var i = 0; i < n; i++) {
      final phase = (t * 1.5 + i * 0.173) % 1;
      final fx = ((i * 0.37) % 1);
      final x = bounds.left + bounds.width * (0.18 + 0.64 * fx) + math.sin(phase * 6 + i) * 3;
      final y = bounds.bottom - phase * bounds.height * 0.95;
      c.drawCircle(Offset(x, y), 1.1 + (1 - phase), Paint()..color = color.withValues(alpha: (1 - phase) * 0.85));
    }
  }

  /// Rotating prismatic gradient for mythic rims and borders.
  static Shader prism(Rect r, double t) => SweepGradient(
        transform: GradientRotation(t * math.pi * 2),
        colors: const [
          Color(0xFFFFE27A),
          Color(0xFFFF8AD8),
          Color(0xFF8A7BFF),
          Color(0xFF6BE3FF),
          Color(0xFF7BFFB0),
          Color(0xFFFFE27A),
        ],
      ).createShader(r);
}
