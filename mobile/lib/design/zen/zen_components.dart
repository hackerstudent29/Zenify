import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'zen_glass.dart';
import 'zen_haptics.dart';
import 'zen_icons.dart';
import 'zen_motion.dart';
import 'zen_tokens.dart';

/// Press feedback used by every tappable surface: spring scale-down on touch,
/// spring release, haptic tap on commit. Honors Reduce Motion.
class ZenPressable extends StatefulWidget {
  const ZenPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.haptic = true,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool haptic;
  final String? semanticLabel;

  @override
  State<ZenPressable> createState() => _ZenPressableState();
}

class _ZenPressableState extends State<ZenPressable> with SingleTickerProviderStateMixin {
  late final ZenSpring _spring = ZenSpring(vsync: this, initial: 1, spring: ZenSprings.snappy);

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  void _to(double v) {
    if (ZenMotion.reduce(context)) return;
    _spring.animateTo(v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _to(widget.pressedScale) : null,
        onTapUp: enabled ? (_) => _to(1) : null,
        onTapCancel: enabled ? () => _to(1) : null,
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) ZenHaptics.tap();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                ZenHaptics.settle();
                widget.onLongPress!();
              },
        child: AnimatedBuilder(
          animation: _spring.animation,
          builder: (_, child) => Transform.scale(scale: _spring.value, child: child),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Staggered entrance: fade + rise + slight scale, driven by a spring-like
/// curve. Use [index] to cascade siblings.
class ZenEntrance extends StatefulWidget {
  const ZenEntrance({super.key, required this.child, this.index = 0, this.dy = 18});
  final Widget child;
  final int index;
  final double dy;

  @override
  State<ZenEntrance> createState() => _ZenEntranceState();
}

class _ZenEntranceState extends State<ZenEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: ZenDurations.slow);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ZenMotion.reduce(context)) {
      _c.value = 1;
      return;
    }
    Future<void>.delayed(ZenMotion.stagger(widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: curve,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: curve.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - curve.value) * widget.dy),
          child: Transform.scale(scale: 0.97 + 0.03 * curve.value, child: child),
        ),
      ),
    );
  }
}

enum ZenButtonStyle { accent, gold, glass, ghost }

enum ZenButtonPhase { idle, loading, done }

/// Premium pill button. [phase] morphs idle -> loading -> done with a bouncy
/// check, which is how "Create playlist" etc. communicate state without text.
class ZenButton extends StatelessWidget {
  const ZenButton({
    super.key,
    this.label,
    this.icon,
    this.onPressed,
    this.style = ZenButtonStyle.accent,
    this.phase = ZenButtonPhase.idle,
    this.expand = false,
    this.semanticLabel,
  });

  final String? label;
  final ZenIcon? icon;
  final VoidCallback? onPressed;
  final ZenButtonStyle style;
  final ZenButtonPhase phase;
  final bool expand;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final fg = switch (style) {
      ZenButtonStyle.gold => const Color(0xFF2A1B00),
      ZenButtonStyle.accent => const Color(0xFFFFFFFF),
      _ => ZenColors.text,
    };
    final Decoration deco = switch (style) {
      ZenButtonStyle.accent => const BoxDecoration(
          gradient: ZenColors.accentGradient,
          borderRadius: BorderRadius.all(Radius.circular(ZenRadius.pill)),
          boxShadow: [BoxShadow(color: Color(0x55FA2D55), blurRadius: 22, offset: Offset(0, 8))]),
      ZenButtonStyle.gold => const BoxDecoration(
          gradient: ZenColors.goldGradient,
          borderRadius: BorderRadius.all(Radius.circular(ZenRadius.pill)),
          boxShadow: [BoxShadow(color: Color(0x44E9C46A), blurRadius: 22, offset: Offset(0, 8))]),
      ZenButtonStyle.glass => BoxDecoration(
          color: ZenColors.surfaceHi.withValues(alpha: 0.7),
          borderRadius: const BorderRadius.all(Radius.circular(ZenRadius.pill)),
          border: Border.all(color: ZenColors.strokeStrong, width: 0.8)),
      ZenButtonStyle.ghost => const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(ZenRadius.pill))),
    };

    final Widget content = switch (phase) {
      ZenButtonPhase.loading => _Spinner(color: fg),
      ZenButtonPhase.done => _PopIn(child: ZenIconView(ZenIcon.check, color: fg, stroke: 2.4)),
      ZenButtonPhase.idle => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ZenIconView(icon!, color: fg, size: 20),
            if (icon != null && label != null) const SizedBox(width: 8),
            if (label != null)
              Text(label!,
                  style: ZenType.headline.copyWith(color: fg, fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
    };

    final button = AnimatedContainer(
      duration: ZenDurations.base,
      curve: Curves.easeOutCubic,
      height: 52,
      padding: EdgeInsets.symmetric(horizontal: phase == ZenButtonPhase.idle ? 22 : 18),
      decoration: deco,
      child: Center(
        widthFactor: expand ? null : 1,
        child: AnimatedSwitcher(
          duration: ZenDurations.fast,
          switchInCurve: Curves.easeOutBack,
          child: KeyedSubtree(key: ValueKey(phase), child: content),
        ),
      ),
    );

    return ZenPressable(
      semanticLabel: semanticLabel ?? label,
      onTap: phase == ZenButtonPhase.idle ? onPressed : null,
      child: expand ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}

class _PopIn extends StatefulWidget {
  const _PopIn({required this.child});
  final Widget child;
  @override
  State<_PopIn> createState() => _PopInState();
}

class _PopInState extends State<_PopIn> with SingleTickerProviderStateMixin {
  late final ZenSpring _s = ZenSpring(vsync: this, initial: 0, spring: ZenSprings.bouncy)..animateTo(1);
  @override
  void dispose() {
    _s.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _s.animation,
        builder: (_, c) => Transform.scale(scale: _s.value.clamp(0.0, 1.4), child: c),
        child: widget.child,
      );
}

class _Spinner extends StatefulWidget {
  const _Spinner({required this.color});
  final Color color;
  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
        turns: _c,
        child: CustomPaint(size: const Size.square(22), painter: _ArcPainter(widget.color)),
      );
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(Offset.zero & size, 0, math.pi * 1.5, false, p);
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.color != color;
}

/// Animated segmented control: a glass thumb slides on a real spring.
class ZenSegmented extends StatefulWidget {
  const ZenSegmented({super.key, required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<ZenSegmented> createState() => _ZenSegmentedState();
}

class _ZenSegmentedState extends State<ZenSegmented> with SingleTickerProviderStateMixin {
  late final ZenSpring _thumb = ZenSpring(vsync: this, initial: widget.index.toDouble(), spring: ZenSprings.smooth);

  @override
  void didUpdateWidget(ZenSegmented old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _thumb.animateTo(widget.index.toDouble());
  }

  @override
  void dispose() {
    _thumb.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.labels.length;
    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: ZenColors.surface,
        borderRadius: BorderRadius.circular(ZenRadius.pill),
        border: Border.all(color: ZenColors.stroke, width: 0.8),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / n;
        return Stack(children: [
          AnimatedBuilder(
            animation: _thumb.animation,
            builder: (_, _) => Positioned(
              left: _thumb.value * w,
              top: 0,
              bottom: 0,
              width: w,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [ZenColors.surfaceTop, ZenColors.surfaceHi],
                  ),
                  borderRadius: BorderRadius.circular(ZenRadius.pill),
                  border: Border.all(color: ZenColors.strokeStrong, width: 0.8),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 3))],
                ),
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < n; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (i != widget.index) {
                      ZenHaptics.tick();
                      widget.onChanged(i);
                    }
                  },
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: ZenDurations.fast,
                      style: ZenType.headline.copyWith(
                        fontSize: 14,
                        color: i == widget.index ? ZenColors.text : ZenColors.textFaint,
                      ),
                      child: Text(widget.labels[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// Number that counts up to [value] (and re-counts when it changes).
class ZenCountUp extends StatelessWidget {
  const ZenCountUp({
    super.key,
    required this.value,
    this.style = ZenType.number,
    this.format,
    this.duration = const Duration(milliseconds: 1100),
    this.suffix,
  });

  final num value;
  final TextStyle style;
  final String Function(double)? format;
  final Duration duration;
  final String? suffix;

  static String grouped(double v) {
    final s = v.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    if (ZenMotion.reduce(context)) {
      return Text('${(format ?? grouped)(value.toDouble())}${suffix ?? ''}', style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text('${(format ?? grouped)(v)}${suffix ?? ''}', style: style),
    );
  }
}

/// Skeleton block with a travelling highlight.
class ZenSkeleton extends StatefulWidget {
  const ZenSkeleton({super.key, this.width, this.height = 16, this.radius = ZenRadius.s, this.circle = false});
  final double? width;
  final double height;
  final double radius;
  final bool circle;
  @override
  State<ZenSkeleton> createState() => _ZenSkeletonState();
}

class _ZenSkeletonState extends State<ZenSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.circle ? null : BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1.5 + 3 * _c.value, 0),
              end: Alignment(-0.5 + 3 * _c.value, 0),
              colors: const [ZenColors.surface, ZenColors.surfaceTop, ZenColors.surface],
            ),
          ),
        ),
      );
}

/// Minimal section header: tiny eyebrow, bold title, optional trailing action.
class ZenSectionHeader extends StatelessWidget {
  const ZenSectionHeader({super.key, required this.title, this.eyebrow, this.trailing});
  final String title;
  final String? eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (eyebrow != null) Text(eyebrow!.toUpperCase(), style: ZenType.eyebrow),
              if (eyebrow != null) const SizedBox(height: 4),
              Text(title, style: ZenType.title),
            ]),
          ),
          ?trailing,
        ],
      );
}

/// Small pill label.
class ZenPill extends StatelessWidget {
  const ZenPill({super.key, required this.label, this.icon, this.color = ZenColors.textDim, this.filled = false});
  final String label;
  final ZenIcon? icon;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: filled ? color.withValues(alpha: 0.16) : null,
          borderRadius: BorderRadius.circular(ZenRadius.pill),
          border: Border.all(color: color.withValues(alpha: filled ? 0.35 : 0.28), width: 0.8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[ZenIconView(icon!, size: 14, color: color, stroke: 2), const SizedBox(width: 5)],
          Text(label, style: ZenType.caption.copyWith(color: color, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Ring progress (used for milestone progress and quiz timers).
class ZenRing extends StatelessWidget {
  const ZenRing({super.key, required this.progress, this.size = 56, this.stroke = 5, this.color = ZenColors.accent, this.child});
  final double progress;
  final double size;
  final double stroke;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: ZenMath.clamp01(progress)),
        duration: ZenDurations.slow,
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _RingPainter(v, stroke, color), child: Center(child: child)),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.stroke, this.color);
  final double v;
  final double stroke;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = ZenColors.stroke;
    canvas.drawArc(r, 0, math.pi * 2, false, track);
    if (v <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [color.withValues(alpha: 0.55), color],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(r);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color || o.stroke != stroke;
}

/// Glass card with the system padding; the default container for content.
class ZenCard extends StatelessWidget {
  const ZenCard({super.key, required this.child, this.padding = const EdgeInsets.all(ZenSpace.l), this.radius = ZenRadius.l, this.onTap});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: ZenColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: ZenColors.stroke, width: 0.8),
      ),
      child: Padding(padding: padding, child: child),
    );
    return onTap == null ? card : ZenPressable(onTap: onTap, pressedScale: 0.975, child: card);
  }
}

/// Floating toast with a spring slide-in.
abstract final class ZenToast {
  static void show(BuildContext context, String message, {ZenIcon icon = ZenIcon.check, Color color = ZenColors.success}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late OverlayEntry entry;
    entry = OverlayEntry(builder: (_) => _ToastView(message: message, icon: icon, color: color, onDone: () => entry.remove()));
    overlay.insert(entry);
  }
}

class _ToastView extends StatefulWidget {
  const _ToastView({required this.message, required this.icon, required this.color, required this.onDone});
  final String message;
  final ZenIcon icon;
  final Color color;
  final VoidCallback onDone;
  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> with SingleTickerProviderStateMixin {
  late final ZenSpring _s = ZenSpring(vsync: this, initial: 0, spring: ZenSprings.bouncy);

  @override
  void initState() {
    super.initState();
    ZenHaptics.success();
    _s.animateTo(1);
    Future<void>.delayed(const Duration(milliseconds: 2200), () async {
      if (!mounted) return;
      await _s.animateTo(0, using: ZenSprings.smooth);
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _s.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 12;
    return Positioned(
      top: top,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _s.animation,
          builder: (_, child) => Opacity(
            opacity: _s.value.clamp(0.0, 1.0),
            child: Transform.translate(offset: Offset(0, (1 - _s.value) * -40), child: child),
          ),
          child: Center(
            child: ZenGlass(
              radius: ZenRadius.pill,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ZenIconView(widget.icon, color: widget.color, size: 20, stroke: 2.4),
                const SizedBox(width: 10),
                Text(widget.message, style: ZenType.headline.copyWith(fontSize: 15, decoration: TextDecoration.none)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
