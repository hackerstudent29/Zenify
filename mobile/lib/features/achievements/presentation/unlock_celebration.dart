import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../design/zen/zen_components.dart';
import '../../../design/zen/zen_haptics.dart';
import '../../../design/zen/zen_motion.dart';
import '../../../design/zen/zen_tokens.dart';
import 'zen_badge.dart';
import '../domain/achievement_models.dart';
import '../domain/rank_tier.dart';

/// What to celebrate. [visual] is the badge or title plate to reveal.
class UnlockItem {
  const UnlockItem({required this.name, required this.desc, required this.rarity, required this.visual, this.kindLabel = 'Unlocked'});
  final String name;
  final String desc;
  final Rarity rarity;
  final Widget visual;
  final String kindLabel;
}

/// Shows the celebration for each item in turn. Returns when all are dismissed.
Future<void> showUnlockCelebrations(BuildContext context, List<UnlockItem> items) async {
  for (final item in items) {
    if (!context.mounted) return;
    await Navigator.of(context, rootNavigator: true).push<void>(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => _Celebration(item: item),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }
}

class _Celebration extends StatefulWidget {
  const _Celebration({required this.item});
  final UnlockItem item;
  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration> with TickerProviderStateMixin {
  late final ZenSpring _pop = ZenSpring(vsync: this, initial: 0, spring: ZenSprings.bouncy);
  late final AnimationController _fx = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final r = widget.item.rarity;
      r.index >= Rarity.epic.index ? ZenHaptics.unlock() : ZenHaptics.success();
      _in.forward();
      if (ZenMotion.reduce(context)) {
        _pop.value = 1;
        _fx.value = 1;
      } else {
        _pop.animateTo(1);
        _fx.forward();
      }
    });
  }

  @override
  void dispose() {
    _pop.dispose();
    _fx.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final color = item.rarity.color;
    return DefaultTextStyle(
      style: ZenType.body.copyWith(decoration: TextDecoration.none),
      child: Stack(children: [
        Positioned.fill(
          child: FadeTransition(opacity: _in, child: const ColoredBox(color: Color(0xE6050507))),
        ),
        // burst: ring + confetti notes
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _BurstPainter(_fx, color, item.rarity.index)),
          ),
        ),
        SafeArea(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedBuilder(
                animation: _pop.animation,
                builder: (_, child) => Transform.rotate(
                  angle: (1 - _pop.value.clamp(0.0, 1.0)) * -0.35,
                  child: Transform.scale(scale: _pop.value.clamp(0.0, 1.35), child: child),
                ),
                child: item.visual,
              ),
              const SizedBox(height: 28),
              ZenEntrance(
                index: 3,
                child: Column(children: [
                  ZenPill(label: '${item.kindLabel} · ${item.rarity.label}', color: color, filled: true),
                  const SizedBox(height: 14),
                  Text(
                    item.name,
                    textAlign: TextAlign.center,
                    style: ZenType.display.copyWith(
                      fontSize: 32,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40),
                    child: Text(
                      item.desc,
                      textAlign: TextAlign.center,
                      style: ZenType.body.copyWith(decoration: TextDecoration.none),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 34),
              ZenEntrance(
                index: 5,
                child: ZenButton(
                  label: 'Continue',
                  style: item.rarity.index >= Rarity.legendary.index ? ZenButtonStyle.gold : ZenButtonStyle.glass,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Expanding shock ring + falling music-note confetti. Particle count scales
/// with rarity; everything is analytic so it is deterministic and cheap.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t, this.color, this.rarityIndex) : super(repaint: t);
  final Animation<double> t;
  final Color color;
  final int rarityIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    final c = Offset(size.width / 2, size.height * 0.36);
    // rings
    for (var i = 0; i < 2; i++) {
      final k = ((v * 1.6) - i * 0.18).clamp(0.0, 1.0);
      if (k <= 0 || k >= 1) continue;
      canvas.drawCircle(
        c,
        40 + k * size.width * 0.8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - k)
          ..color = color.withValues(alpha: 0.55 * (1 - k)),
      );
    }
    final n = 10 + rarityIndex * 7; // 10 .. 45
    final rnd = math.Random(7);
    for (var i = 0; i < n; i++) {
      final ang = rnd.nextDouble() * math.pi * 2;
      final speed = 180 + rnd.nextDouble() * 360;
      final spin = (rnd.nextDouble() - 0.5) * 10;
      final life = 0.55 + rnd.nextDouble() * 0.45;
      final k = v / life;
      if (k >= 1) continue;
      final tt = v * 2.6;
      final x = c.dx + math.cos(ang) * speed * tt * 0.55;
      final y = c.dy + math.sin(ang) * speed * tt * 0.55 + 420 * tt * tt * 0.5;
      final a = (1 - k).clamp(0.0, 1.0);
      final col = Color.lerp(color, const Color(0xFFFFFFFF), (i % 3) * 0.25)!.withValues(alpha: a);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(spin * tt);
      _note(canvas, col, 5 + (i % 3) * 1.5);
      canvas.restore();
    }
  }

  void _note(Canvas c, Color col, double s) {
    final p = Paint()..color = col;
    c.drawOval(Rect.fromCenter(center: Offset.zero, width: s * 1.5, height: s * 1.1), p);
    c.drawRect(Rect.fromLTWH(s * 0.55, -s * 2.6, s * 0.28, s * 2.6), p);
    c.drawPath(
      Path()
        ..moveTo(s * 0.83, -s * 2.6)
        ..quadraticBezierTo(s * 2.0, -s * 2.0, s * 1.6, -s * 1.0)
        ..quadraticBezierTo(s * 1.5, -s * 1.8, s * 0.83, -s * 1.9)
        ..close(),
      p,
    );
  }

  @override
  bool shouldRepaint(_BurstPainter o) => o.color != color || o.rarityIndex != rarityIndex;
}

/// Convenience for building an [UnlockItem] from a milestone.
Widget celebrationBadge(BadgeFamily family, RankTier tier, String glyph) =>
    ZenBadge(family: family, tier: tier, glyph: zenIconByName(glyph), size: 200);
