import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../design/zen/zen_icons.dart';
import '../../../design/zen/zen_motion.dart';
import '../../../design/zen/zen_tokens.dart';
import '../domain/achievement_models.dart';
import '../domain/rank_tier.dart';
import 'badge_effects.dart';
import 'badge_painter.dart';

/// ZenIcon lookup by name (domain stores glyphs as strings).
ZenIcon zenIconByName(String name) =>
    ZenIcon.values.asNameMap()[name] ?? ZenIcon.note;

/// Rank badge. Common/uncommon badges are static and free; rare and up run a
/// single looping controller (shimmer, pulse, sparkles, prism by rarity).
class ZenBadge extends StatefulWidget {
  const ZenBadge({
    super.key,
    required this.family,
    required this.tier,
    required this.glyph,
    this.size = 96,
    this.locked = false,
    this.animate = true,
  });

  ZenBadge.milestone(
    Milestone m, {
    Key? key,
    double size = 96,
    bool locked = false,
    bool animate = true,
  }) : this(
         key: key,
         family: m.family,
         tier: m.tier,
         glyph: zenIconByName(m.glyph),
         size: size,
         locked: locked,
         animate: animate,
       );

  final BadgeFamily family;
  final RankTier tier;
  final ZenIcon glyph;
  final double size;
  final bool locked;
  final bool animate;

  @override
  State<ZenBadge> createState() => _ZenBadgeState();
}

class _ZenBadgeState extends State<ZenBadge> with TickerProviderStateMixin {
  AnimationController? _c;

  int get _level => widget.tier.rarity.effectLevel;
  bool _wants(BuildContext context) =>
      widget.animate &&
      !widget.locked &&
      _level > 0 &&
      !ZenMotion.reduce(context);

  void _sync() {
    if (_wants(context)) {
      _c ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 6),
      )..repeat();
    } else {
      final c = _c;
      _c = null;
      c?.dispose();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ZenBadge old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: '${widget.tier.label} badge',
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: BadgePainter(
            family: widget.family,
            tier: widget.tier,
            glyph: widget.glyph,
            locked: widget.locked,
            effectLevel: _level,
            anim: _c,
          ),
        ),
      ),
    );
  }
}

/// Premium title nameplate. Rarity drives the look: calm for common/uncommon,
/// shimmer (rare), pulsing halo (epic), sparkles (legendary), prismatic border
/// and embers (mythic).
class ZenTitlePlate extends StatefulWidget {
  const ZenTitlePlate({
    super.key,
    required this.name,
    required this.rarity,
    required this.glyph,
    this.desc,
    this.locked = false,
    this.compact = false,
    this.animate = true,
    this.progress,
  });

  ZenTitlePlate.title(
    TitleDef t, {
    Key? key,
    bool locked = false,
    bool compact = false,
    bool animate = true,
    double? progress,
  }) : this(
         key: key,
         name: t.name,
         rarity: t.rarity,
         glyph: zenIconByName(t.glyph),
         desc: t.desc,
         locked: locked,
         compact: compact,
         animate: animate,
         progress: progress,
       );

  final String name;
  final Rarity rarity;
  final ZenIcon glyph;
  final String? desc;
  final bool locked;
  final bool compact;
  final bool animate;
  final double? progress;

  @override
  State<ZenTitlePlate> createState() => _ZenTitlePlateState();
}

class _ZenTitlePlateState extends State<ZenTitlePlate>
    with TickerProviderStateMixin {
  AnimationController? _c;
  int get _level => widget.locked ? 0 : widget.rarity.effectLevel;

  void _sync() {
    if (widget.animate && _level > 0 && !ZenMotion.reduce(context)) {
      _c ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 6),
      )..repeat();
    } else {
      final c = _c;
      _c = null;
      c?.dispose();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ZenTitlePlate old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rarity;
    final locked = widget.locked;
    final h = widget.compact ? 42.0 : 70.0;
    final radius = widget.compact ? 21.0 : 24.0;
    final accent = locked ? ZenColors.textFaint : r.color;
    // every title gets its own tint (derived from its name) so no two plates look identical
    final tint = Color.lerp(
      r.color,
      ZenColors.palette(widget.name).first,
      0.34,
    )!;

    final body = Container(
      height: h,
      padding: EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: locked
              ? const [ZenColors.surface, ZenColors.surface]
              : [
                  Color.lerp(
                    ZenColors.surfaceHi,
                    Color.lerp(r.deep, tint, 0.35)!,
                    0.38,
                  )!,
                  Color.lerp(
                    ZenColors.surface,
                    Color.lerp(r.deep, tint, 0.45)!,
                    0.8,
                  )!,
                ],
        ),
        border: Border.all(
          color: accent.withValues(alpha: locked ? 0.18 : 0.55),
          width: 1.1,
        ),
      ),
      child: Row(
        children: [
          _Emblem(
            glyph: locked ? ZenIcon.lock : widget.glyph,
            color: locked ? accent : tint,
            size: widget.compact ? 28 : 46,
            locked: locked,
          ),
          SizedBox(width: widget.compact ? 8 : 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (widget.compact
                              ? ZenType.headline.copyWith(fontSize: 15)
                              : ZenType.headline.copyWith(fontSize: 18))
                          .copyWith(
                            color: locked
                                ? ZenColors.textFaint
                                : ZenColors.text,
                          ),
                ),
                if (!widget.compact && widget.desc != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    widget.desc!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ZenType.caption.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!widget.compact)
            Text(
              r.label.toUpperCase(),
              style: ZenType.eyebrow.copyWith(color: accent, fontSize: 10),
            ),
          if (widget.compact) const SizedBox(width: 6),
        ],
      ),
    );

    final stack = CustomPaint(
      foregroundPainter: _PlatePainter(
        level: _level,
        color: r.color,
        radius: radius,
        anim: _c,
      ),
      child: body,
    );

    final haloed = (_level >= 2 && _c != null)
        ? AnimatedBuilder(
            animation: _c!,
            builder: (_, child) {
              final pulse = 0.5 + 0.5 * math.sin(_c!.value * math.pi * 2);
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: [
                    BoxShadow(
                      color: r.color.withValues(alpha: 0.10 + 0.16 * pulse),
                      blurRadius: 22 + 8 * pulse,
                    ),
                  ],
                ),
                child: child,
              );
            },
            child: stack,
          )
        : stack;

    return RepaintBoundary(
      child: Semantics(
        label: '${widget.name}, ${r.label} title',
        child: haloed,
      ),
    );
  }
}

class _Emblem extends StatelessWidget {
  const _Emblem({
    required this.glyph,
    required this.color,
    required this.size,
    required this.locked,
  });
  final ZenIcon glyph;
  final Color color;
  final double size;
  final bool locked;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          color.withValues(alpha: locked ? 0.08 : 0.38),
          color.withValues(alpha: 0.06),
        ],
      ),
      border: Border.all(
        color: color.withValues(alpha: locked ? 0.2 : 0.7),
        width: 1,
      ),
    ),
    child: Center(
      child: ZenIconView(
        glyph,
        size: size * 0.5,
        color: locked ? ZenColors.textFaint : ZenColors.text,
        stroke: 2,
      ),
    ),
  );
}

class _PlatePainter extends CustomPainter {
  _PlatePainter({
    required this.level,
    required this.color,
    required this.radius,
    this.anim,
  }) : super(repaint: anim);
  final int level;
  final Color color;
  final double radius;
  final Animation<double>? anim;

  @override
  void paint(Canvas canvas, Size size) {
    if (level == 0) return;
    final t = anim?.value ?? 0.3;
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final clip = Path()..addRRect(rr);
    BadgeFx.shimmer(
      canvas,
      clip,
      rect,
      t,
      color: const Color(0xFFFFFFFF),
      strength: 0.28,
    );
    if (level >= 3)
      BadgeFx.sparkles(
        canvas,
        rect.inflate(2),
        color,
        t,
        n: level >= 4 ? 8 : 5,
      );
    if (level >= 4) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..shader = BadgeFx.prism(rect, t),
      );
      BadgeFx.embers(canvas, rect, color, t, n: 6);
    }
  }

  @override
  bool shouldRepaint(_PlatePainter o) =>
      o.level != level || o.color != color || o.anim != anim;
}
