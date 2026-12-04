import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../design/zen/zen_icons.dart';
import '../../../design/zen/zen_tokens.dart';
import '../domain/achievement_models.dart';
import '../domain/rank_tier.dart';
import 'badge_effects.dart';
import 'badge_geometry.dart';

/// Metal palette per rank tier.
class TierPalette {
  const TierPalette(this.light, this.mid, this.dark, this.glow);
  final Color light, mid, dark, glow;

  static const locked = TierPalette(Color(0xFF5E5E6A), Color(0xFF3C3C46), Color(0xFF1F1F26), Color(0x00000000));

  static const _all = [
    TierPalette(Color(0xFFF6C99B), Color(0xFFC9803F), Color(0xFF6B3A14), Color(0xFFFF9A4D)), // bronze
    TierPalette(Color(0xFFF8FAFC), Color(0xFFBAC4D1), Color(0xFF667180), Color(0xFFD6E4F5)), // silver
    TierPalette(Color(0xFFFFF3C6), Color(0xFFE9C46A), Color(0xFF9A6B1F), Color(0xFFFFD25E)), // gold
    TierPalette(Color(0xFFF0FAFF), Color(0xFFA5D8F2), Color(0xFF4A86B2), Color(0xFF7FD0FF)), // platinum
    TierPalette(Color(0xFFE6FDFF), Color(0xFF5CE1FF), Color(0xFF1B7DA8), Color(0xFF3DE0FF)), // diamond
    TierPalette(Color(0xFFFFE3E8), Color(0xFFFF4D74), Color(0xFF8F1236), Color(0xFFFF4D74)), // crown
    TierPalette(Color(0xFFF0E0FF), Color(0xFFB36BFF), Color(0xFF4A1C80), Color(0xFFB36BFF)), // ace
    TierPalette(Color(0xFFDDFFF0), Color(0xFF3EE0A0), Color(0xFF0E6B47), Color(0xFF3EE0A0)), // maestro
    TierPalette(Color(0xFFFFF7D6), Color(0xFFFF9ED2), Color(0xFF6A4DFF), Color(0xFFFFE27A)), // legend
  ];

  static TierPalette of(RankTier t) => _all[t.index];
}

class _G {
  static Path p(String dsl) => parseZenDsl(dsl).first.path;
  static final shieldO = p(BadgeGeometry.shieldOuter), shieldI = p(BadgeGeometry.shieldInner);
  static final medalRL = p(BadgeGeometry.medalRibbonL), medalRR = p(BadgeGeometry.medalRibbonR);
  static final medalO = p(BadgeGeometry.medalOuter), medalI = p(BadgeGeometry.medalInner);
  static final cupBowl = p(BadgeGeometry.cupBowl), cupBowlI = p(BadgeGeometry.cupBowlInner);
  static final cupStem = p(BadgeGeometry.cupStem), cupBase = p(BadgeGeometry.cupBase), cupPlinth = p(BadgeGeometry.cupPlinth);
  static final cupHL = p(BadgeGeometry.cupHandleL), cupHR = p(BadgeGeometry.cupHandleR);
  static final hexO = p(BadgeGeometry.hexOuter), hexI = p(BadgeGeometry.hexInner);
  static final hexA = p(BadgeGeometry.hexFacetA), hexB = p(BadgeGeometry.hexFacetB);
  static final crownPO = p(BadgeGeometry.crownPlateOuter), crownPI = p(BadgeGeometry.crownPlateInner), crownTop = p(BadgeGeometry.crownTopper);
  static final wingPO = p(BadgeGeometry.wingPlateOuter), wingPI = p(BadgeGeometry.wingPlateInner);
  static final starO = p(BadgeGeometry.starOuter), starI = p(BadgeGeometry.starInner);
  static final wingL = p(BadgeGeometry.wingLeft);
  static final miniCrown = p(BadgeGeometry.smallCrown), gem = p(BadgeGeometry.gem);
}

/// Draws one rank badge. [t] (0..1, looping) drives effects when [effectLevel]
/// is > 0; basic rarities (level 0) are completely static and cost nothing.
class BadgePainter extends CustomPainter {
  BadgePainter({
    required this.family,
    required this.tier,
    required this.glyph,
    this.locked = false,
    this.effectLevel = 0,
    this.anim,
  }) : super(repaint: anim);

  final BadgeFamily family;
  final RankTier tier;
  final ZenIcon glyph;
  final bool locked;
  final int effectLevel;
  final Animation<double>? anim;

  static const _bounds = Rect.fromLTWH(0, 0, 100, 100);

  bool get _wings => !locked && (family == BadgeFamily.wings || tier.index >= RankTier.platinum.index) && family != BadgeFamily.vinyl && family != BadgeFamily.cup;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim?.value ?? 0.3;
    final pal = locked ? TierPalette.locked : TierPalette.of(tier);
    final fx = locked ? 0 : effectLevel;

    canvas.save();
    canvas.scale(size.width / 100);
    if (_wings) {
      canvas.translate(50, 50);
      canvas.scale(0.72);
      canvas.translate(-50, -50);
    }

    if (fx >= 2) BadgeFx.glow(canvas, const Offset(50, 52), 70, pal.glow, t);
    if (fx >= 3) BadgeFx.rays(canvas, const Offset(50, 52), 78, pal.light, t);

    if (_wings) _paintWings(canvas, pal, t, fx);

    final outer = _paintPlate(canvas, pal, t, fx);
    _paintOrnaments(canvas, pal);
    _paintEmblem(canvas, pal);

    if (!locked && fx >= 1) BadgeFx.shimmer(canvas, outer, _bounds, t);
    if (!locked && fx >= 3) BadgeFx.sparkles(canvas, _bounds, pal.light, t, n: fx >= 4 ? 7 : 5);
    if (!locked && fx >= 4) BadgeFx.embers(canvas, _bounds, pal.glow, t);

    canvas.restore();
  }

  // ---------- paints
  Paint _metal(TierPalette p, {double t = 0, bool prism = false}) {
    final paint = Paint()..isAntiAlias = true;
    if (prism) {
      paint.shader = BadgeFx.prism(_bounds, t);
    } else {
      paint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [p.light, p.mid, p.dark, p.mid],
        stops: const [0, 0.38, 0.78, 1],
      ).createShader(_bounds);
    }
    return paint;
  }

  Paint _face(TierPalette p) => Paint()
    ..isAntiAlias = true
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.lerp(p.dark, ZenColors.ink, 0.35)!,
        Color.lerp(p.dark, ZenColors.ink, 0.82)!,
      ],
    ).createShader(_bounds);

  void _shadow(Canvas c, Path path) {
    c.save();
    c.translate(0, 3);
    c.drawPath(path, Paint()..color = const Color(0x88000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    c.restore();
  }

  void _gloss(Canvas c, Path clip) {
    c.save();
    c.clipPath(clip);
    c.drawRect(
      const Rect.fromLTWH(0, 0, 100, 55),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x38FFFFFF), Color(0x00FFFFFF)],
        ).createShader(const Rect.fromLTWH(0, 0, 100, 55)),
    );
    c.restore();
  }

  void _rim(Canvas c, Path outer, Path inner, TierPalette pal, double t, int fx) {
    _shadow(c, outer);
    final prism = !locked && tier == RankTier.legend && fx >= 4;
    c.drawPath(outer, _metal(pal, t: t, prism: prism));
    // bevel: dark hairline on the inner edge + light hairline on the outer
    c.drawPath(inner, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = pal.dark.withValues(alpha: 0.9));
    c.drawPath(outer, Paint()..style = PaintingStyle.stroke..strokeWidth = 0.9..color = pal.light.withValues(alpha: 0.65));
  }

  /// Returns the outer silhouette (used as the shimmer clip).
  Path _paintPlate(Canvas c, TierPalette pal, double t, int fx) {
    switch (family) {
      case BadgeFamily.shield:
        _rim(c, _G.shieldO, _G.shieldI, pal, t, fx);
        c.drawPath(_G.shieldI, _face(pal));
        _gloss(c, _G.shieldI);
        return _G.shieldO;
      case BadgeFamily.medal:
        final ribbon = Paint()
          ..shader = LinearGradient(colors: [Color.lerp(pal.mid, ZenColors.accent, locked ? 0 : 0.55)!, pal.dark]).createShader(_bounds);
        c.drawPath(_G.medalRL, ribbon);
        c.drawPath(_G.medalRR, ribbon);
        _rim(c, _G.medalO, _G.medalI, pal, t, fx);
        c.drawPath(_G.medalI, _face(pal));
        // rim studs
        for (var i = 0; i < 12; i++) {
          final a = 2 * math.pi * i / 12;
          c.drawCircle(Offset(50 + 31 * math.cos(a), 62 + 31 * math.sin(a)), 1.1, Paint()..color = pal.light.withValues(alpha: 0.8));
        }
        _gloss(c, _G.medalI);
        return _G.medalO;
      case BadgeFamily.cup:
        final handle = Paint()..style = PaintingStyle.stroke..strokeWidth = 5.5..strokeCap = StrokeCap.round..shader = _metal(pal).shader;
        c.drawPath(_G.cupHL, handle);
        c.drawPath(_G.cupHR, handle);
        _shadow(c, _G.cupBowl);
        final m = _metal(pal);
        c.drawPath(_G.cupStem, m);
        c.drawPath(_G.cupBase, m);
        c.drawPath(_G.cupPlinth, Paint()..shader = _metal(pal).shader..color = pal.dark);
        c.drawPath(_G.cupBowl, m);
        c.drawPath(_G.cupBowlI, _face(pal));
        c.drawPath(_G.cupBowlI, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = pal.dark.withValues(alpha: 0.9));
        _gloss(c, _G.cupBowlI);
        return _G.cupBowl;
      case BadgeFamily.hex:
        _rim(c, _G.hexO, _G.hexI, pal, t, fx);
        c.drawPath(_G.hexI, _face(pal));
        c.drawPath(_G.hexA, Paint()..color = pal.mid.withValues(alpha: 0.22));
        c.drawPath(_G.hexB, Paint()..color = pal.light.withValues(alpha: 0.10));
        _gloss(c, _G.hexI);
        return _G.hexO;
      case BadgeFamily.vinyl:
        return _paintVinyl(c, pal, t, fx);
      case BadgeFamily.crown:
        _rim(c, _G.crownPO, _G.crownPI, pal, t, fx);
        c.drawPath(_G.crownPI, _face(pal));
        _gloss(c, _G.crownPI);
        _shadow(c, _G.crownTop);
        c.drawPath(_G.crownTop, _metal(pal, t: t, prism: !locked && tier == RankTier.legend && fx >= 4));
        c.drawPath(_G.crownTop, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = pal.dark);
        return Path.combine(PathOperation.union, _G.crownPO, _G.crownTop);
      case BadgeFamily.wings:
        _rim(c, _G.wingPO, _G.wingPI, pal, t, fx);
        c.drawPath(_G.wingPI, _face(pal));
        _gloss(c, _G.wingPI);
        return _G.wingPO;
      case BadgeFamily.star:
        _rim(c, _G.starO, _G.starI, pal, t, fx);
        c.drawPath(_G.starI, _face(pal));
        _gloss(c, _G.starI);
        return _G.starO;
    }
  }

  Path _paintVinyl(Canvas c, TierPalette pal, double t, int fx) {
    final disc = Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 46));
    _shadow(c, disc);
    c.drawPath(disc, Paint()..color = const Color(0xFF0C0C10));
    for (final r in const [41.0, 36.0, 31.0, 26.0]) {
      c.drawCircle(const Offset(50, 50), r, Paint()..style = PaintingStyle.stroke..strokeWidth = 0.7..color = const Color(0x22FFFFFF));
    }
    // sheen wedges that slowly rotate when animated
    c.save();
    c.translate(50, 50);
    c.rotate(t * math.pi * 2 * 0.5);
    for (var i = 0; i < 2; i++) {
      c.rotate(math.pi * i);
      c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 44), -0.35, 0.7, true,
          Paint()..shader = RadialGradient(colors: [const Color(0x00FFFFFF), const Color(0x2EFFFFFF)]).createShader(Rect.fromCircle(center: Offset.zero, radius: 44)));
    }
    c.restore();
    c.drawPath(disc, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.6..shader = _metal(pal, t: t, prism: !locked && tier == RankTier.legend && fx >= 4).shader);
    // label
    final label = Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 19));
    c.drawPath(label, _metal(pal, t: t));
    c.drawPath(Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 14.5)), _face(pal));
    c.drawCircle(const Offset(50, 50), 1.6, Paint()..color = ZenColors.ink);
    return disc;
  }

  void _paintWings(Canvas c, TierPalette pal, double t, int fx) {
    final wing = Paint()
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [pal.light, pal.mid, pal.dark],
      ).createShader(const Rect.fromLTWH(-18, 8, 50, 62));
    final edge = Paint()..style = PaintingStyle.stroke..strokeWidth = 0.9..color = pal.dark.withValues(alpha: 0.8);
    final lift = locked ? 0.0 : math.sin(t * math.pi * 2) * (fx >= 1 ? 1.6 : 0); // gentle flap for rare+
    for (final mirror in const [false, true]) {
      c.save();
      if (mirror) {
        c.translate(100, 0);
        c.scale(-1, 1);
      }
      c.translate(0, -lift);
      c.drawPath(_G.wingL, wing);
      c.drawPath(_G.wingL, edge);
      c.restore();
    }
  }

  void _paintOrnaments(Canvas c, TierPalette pal) {
    if (locked) return;
    final a = _anchor;
    // crown mark on the plate for Crown tier and above (not on crown/vinyl plates)
    if (tier.index >= RankTier.crown.index && family != BadgeFamily.crown && family != BadgeFamily.vinyl && a != null) {
      c.save();
      c.translate(a.dx - 50 * 0.5, a.dy - 8 * 0.5);
      c.scale(0.5);
      c.drawPath(_G.miniCrown, Paint()..shader = LinearGradient(colors: [pal.light, pal.mid]).createShader(const Rect.fromLTWH(36, 0, 28, 14)));
      c.restore();
    }
    // diamond-cut gems on the rim for Diamond and above
    if (tier.index >= RankTier.diamond.index && family != BadgeFamily.vinyl) {
      for (final o in _gemSpots) {
        c.save();
        c.translate(o.dx - 3, o.dy - 3);
        c.scale(0.34);
        c.drawPath(_G.gem, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFFFFFFFF), pal.mid]).createShader(const Rect.fromLTWH(42, 0, 16, 18)));
        c.restore();
      }
    }
    // rank pips (chevrons) near the bottom of the plate
    final base = _pipBase;
    if (base != null) {
      final n = tier.pips;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.2
        ..color = pal.light;
      for (var i = 0; i < n; i++) {
        final y = base.dy - i * 4.6;
        c.drawPath(Path()..moveTo(base.dx - 5.5, y)..lineTo(base.dx, y - 3.6)..lineTo(base.dx + 5.5, y), paint);
      }
    }
  }

  Offset? get _anchor => switch (family) {
        BadgeFamily.shield => const Offset(50, 24),
        BadgeFamily.hex => const Offset(50, 22),
        BadgeFamily.medal => const Offset(50, 44),
        BadgeFamily.cup => const Offset(50, 21),
        BadgeFamily.wings => const Offset(50, 36),
        BadgeFamily.star => const Offset(50, 24),
        _ => null,
      };

  Offset? get _pipBase => switch (family) {
        BadgeFamily.shield => const Offset(50, 82),
        BadgeFamily.hex => const Offset(50, 80),
        BadgeFamily.medal => const Offset(50, 82),
        BadgeFamily.cup => const Offset(50, 60),
        BadgeFamily.crown => const Offset(50, 80),
        BadgeFamily.wings => const Offset(50, 76),
        BadgeFamily.star => const Offset(50, 72),
        BadgeFamily.vinyl => null,
      };

  List<Offset> get _gemSpots => switch (family) {
        BadgeFamily.shield => const [Offset(18, 24), Offset(82, 24)],
        BadgeFamily.hex => const [Offset(14, 50), Offset(86, 50)],
        BadgeFamily.medal => const [Offset(20, 62), Offset(80, 62)],
        BadgeFamily.cup => const [Offset(26, 38), Offset(74, 38)],
        BadgeFamily.crown => const [Offset(24, 62), Offset(76, 62)],
        BadgeFamily.wings => const [Offset(21, 54), Offset(79, 54)],
        BadgeFamily.star => const [Offset(30, 50), Offset(70, 50)],
        BadgeFamily.vinyl => const [],
      };

  Offset get _emblemCenter => switch (family) {
        BadgeFamily.shield => const Offset(50, 50),
        BadgeFamily.hex => const Offset(50, 48),
        BadgeFamily.medal => const Offset(50, 62),
        BadgeFamily.cup => const Offset(50, 38),
        BadgeFamily.crown => const Offset(50, 58),
        BadgeFamily.wings => const Offset(50, 54),
        BadgeFamily.star => const Offset(50, 54),
        BadgeFamily.vinyl => const Offset(50, 50),
      };

  double get _emblemSize => switch (family) {
        BadgeFamily.vinyl => 15,
        BadgeFamily.wings => 28,
        BadgeFamily.cup => 26,
        BadgeFamily.crown => 26,
        BadgeFamily.medal => 30,
        _ => 32,
      };

  void _paintEmblem(Canvas c, TierPalette pal) {
    final s = _emblemSize;
    final center = _emblemCenter;
    final rect = Rect.fromCenter(center: center, width: s, height: s);
    final icon = locked ? ZenIcon.lock : glyph;
    if (locked) {
      paintZenIcon(c, icon, rect, color: const Color(0x66FFFFFF), stroke: 2);
      return;
    }
    paintZenIcon(c, icon, rect.shift(const Offset(0, 1.4)), color: const Color(0x99000000), stroke: 2.4);
    paintZenIcon(c, icon, rect,
        stroke: 2.2,
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xFFFFFFFF), pal.light, pal.mid]));
  }

  @override
  bool shouldRepaint(BadgePainter o) =>
      o.family != family || o.tier != tier || o.glyph != glyph || o.locked != locked || o.effectLevel != effectLevel || o.anim != anim;
}
