import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/settings_service.dart';

/// Passive feedback. The original child still owns taps, haptics and semantics.
/// No permanent Stack, paint layers or animation controllers in scrolling rows.
class IconPressRipple extends StatefulWidget {
  const IconPressRipple({
    super.key,
    required this.child,
    this.radius = 32,
    this.color = const Color(0x60000000),
    this.enabled = true,
    this.clampToBox = true,
    this.clipKey,
    this.clipRadius = 0,
  }) : assert(radius > 0);

  final Widget child;
  final double radius;
  final Color color;
  final bool enabled;
  final bool clampToBox;
  final GlobalKey? clipKey;
  final double clipRadius;

  @override
  State<IconPressRipple> createState() => _IconPressRippleState();
}

class _IconPressRippleState extends State<IconPressRipple>
    with TickerProviderStateMixin {
  OverlayEntry? _entry;
  AnimationController? _motion;
  int? _pointer;
  Offset _start = Offset.zero;
  bool _reduce = false;

  void _down(PointerDownEvent e) {
    if (_pointer != null || e.buttons != kPrimaryButton) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject();
    final root = overlay?.context.findRenderObject();
    if (overlay == null || root is! RenderBox || box is! RenderBox ||
        !root.hasSize || !box.hasSize || box.size.isEmpty) return;

    final center = root.globalToLocal(
      box.localToGlobal(box.size.center(Offset.zero)),
    );
    if (!center.isFinite) return;
    // Respect the real screen edges as well as the requested maximum size.
    final edge = math.min(math.min(center.dx, root.size.width - center.dx),
        math.min(center.dy, root.size.height - center.dy));
    final maxBoxRadius = widget.clampToBox
        ? math.min(widget.radius, box.size.shortestSide * .5 + 6)
        : widget.radius;
    final radius = math.min(edge, maxBoxRadius);
    if (radius <= 0) return;

    _clear();
    _pointer = e.pointer;
    _start = e.position;
    _reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.maybeDisableAnimationsOf(context) == true;
    final motion = AnimationController(vsync: this);
    _motion = motion;
    final painter = _Disc(motion, widget.color);
    Rect? clipRect;
    final clipCtx = widget.clipKey?.currentContext;
    final clipBox = clipCtx?.findRenderObject();
    if (clipBox is RenderBox && clipBox.hasSize && clipBox.attached) {
      final tl = root.globalToLocal(clipBox.localToGlobal(Offset.zero));
      if (tl.dx.isFinite && tl.dy.isFinite) {
        clipRect = tl & clipBox.size;
      }
    }
    final discWidget = Positioned(
      left: center.dx - radius,
      top: center.dy - radius,
      width: radius * 2,
      height: radius * 2,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            key: const ValueKey('zenify.press.disc'),
            painter: painter,
          ),
        ),
      ),
    );
    final entry = OverlayEntry(
      builder: (_) {
        if (clipRect == null) return discWidget;
        return Positioned.fromRect(
          rect: clipRect,
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(widget.clipRadius),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    left: center.dx - clipRect.left - radius,
                    top: center.dy - clipRect.top - radius,
                    width: radius * 2,
                    height: radius * 2,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('zenify.press.disc'),
                        painter: painter,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    _entry = entry;
    overlay.insert(entry);
    if (_reduce) {
      motion.value = _Disc.full;
    } else {
      motion.animateTo(_Disc.full,
          duration: const Duration(milliseconds: 64));
    }
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_reduce) {
      _clear();
      return;
    }
    final motion = _motion!;
    // A quick tap completes the same expansion as a hold. The action never
    // waits for the animation. A long hold has no running ticker.
    final remaining = ((1 - motion.value) * 190).round();
    motion.animateTo(1, duration: Duration(milliseconds: remaining)).then((_) {
      if (identical(_motion, motion)) _clear();
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer == _pointer &&
        (e.position - _start).distanceSquared > kTouchSlop * kTouchSlop) {
      _clear();
    }
  }

  void _clear() {
    _pointer = null;
    final entry = _entry;
    final motion = _motion;
    _entry = null;
    _motion = null;
    motion?.dispose();
    if (entry == null) return;
    void remove() {
      entry.remove();
      entry.dispose();
    }
    // A page can remove the button while Flutter is building that page.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => remove());
    } else {
      remove();
    }
  }

  @override
  void didUpdateWidget(IconPressRipple oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _entry != null) _clear();
  }

  @override
  void deactivate() {
    _clear();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => !widget.enabled
      ? widget.child
      : Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _clear();
          },
          child: widget.child,
        );
}

class _Disc extends CustomPainter {
  _Disc(this.motion, Color color)
      : ink = color.withValues(alpha: color.a * .55),
        super(repaint: motion);

  static const double full = 64 / 190;
  final Animation<double> motion;
  final Color ink;
  final Paint brush = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final t = motion.value;
    if (t >= 1) return;
    final grow = math.min(1.0, t / full);
    final fade = math.max(0.0, (t - full) / (1 - full));
    final r = size.shortestSide * .5 * (.72 + .28 * Curves.easeOut.transform(grow));
    brush.color = ink.withValues(alpha: ink.a * (1 - Curves.easeInOut.transform(fade)));
    canvas.drawCircle(size.center(Offset.zero), r, brush);
  }

  @override
  bool shouldRepaint(_Disc old) => old.motion != motion || old.ink != ink;
}
