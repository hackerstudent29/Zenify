import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../services/settings_service.dart';
import 'apple_glass.dart';

/// Full-width Music Glass tabs with fluid spring-gliding lens, tap, and drag selection.
class ReferenceMusicDock extends StatefulWidget {
  const ReferenceMusicDock({
    super.key,
    required this.height,
    required this.index,
    required this.onSelect,
  });

  final double height;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<ReferenceMusicDock> createState() => _ReferenceMusicDockState();
}

class _ReferenceMusicDockState extends State<ReferenceMusicDock>
    with TickerProviderStateMixin {
  static const _spring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 30.0,
  );

  late final AnimationController _pillController;
  late final AnimationController _liftController;
  final ValueNotifier<int?> _dragHoverIndex = ValueNotifier<int?>(null);
  bool _dragging = false;
  int _lastHapticIndex = 0;

  @override
  void initState() {
    super.initState();
    _lastHapticIndex = widget.index;
    _pillController = AnimationController.unbounded(
      vsync: this,
      value: widget.index.toDouble(),
    );
    _liftController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    );
  }

  @override
  void didUpdateWidget(covariant ReferenceMusicDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && !_dragging) {
      _lastHapticIndex = widget.index;
      _animatePillTo(widget.index.toDouble());
    }
  }

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      MediaQuery.disableAnimationsOf(context);

  void _animatePillTo(double target, {double velocity = 0.0}) {
    if (_reduceMotion) {
      _pillController.value = target;
      return;
    }
    _pillController.animateWith(
      SpringSimulation(_spring, _pillController.value, target, velocity),
    );
  }

  double _posFromLocalX(double localX, double rowWidth) {
    final count = _DockDestination.values.length;
    if (rowWidth <= 0) return widget.index.toDouble();
    final slotWidth = rowWidth / count;
    return ((localX / slotWidth) - 0.5).clamp(0.0, count - 1.0);
  }

  void _onDragStart(DragStartDetails details, double rowWidth) {
    _dragging = true;
    if (!_reduceMotion && SettingsState.instance.dockSliderPill) {
      _liftController.forward();
    }
    final pos = _posFromLocalX(details.localPosition.dx, rowWidth);
    _pillController.value = pos;
    _lastHapticIndex = pos.round();
    _dragHoverIndex.value = _lastHapticIndex;
  }

  void _onDragUpdate(DragUpdateDetails details, double rowWidth) {
    if (!_dragging) return;
    final pos = _posFromLocalX(details.localPosition.dx, rowWidth);
    _pillController.value = pos;
    final nearest = pos.round();
    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      _dragHoverIndex.value = nearest;
      HapticFeedback.selectionClick();
    }
  }

  void _onDragEnd(double velocityPx, double rowWidth) {
    if (!_dragging) return;
    _dragging = false;
    _dragHoverIndex.value = null;
    _liftController.reverse();
    final count = _DockDestination.values.length;
    final slotWidth = rowWidth > 0 ? rowWidth / count : 1.0;
    final slotVelocity = (velocityPx / slotWidth).clamp(-12.0, 12.0);
    final projected = (_pillController.value + slotVelocity * 0.06)
        .round()
        .clamp(0, count - 1);
    if (projected != widget.index) {
      HapticFeedback.selectionClick();
      widget.onSelect(projected);
    }
    _lastHapticIndex = projected;
    _animatePillTo(projected.toDouble(), velocity: slotVelocity);
  }

  @override
  void dispose() {
    _pillController.dispose();
    _liftController.dispose();
    _dragHoverIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.height;
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(height / 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            offset: Offset(0, 14),
            blurRadius: 36,
          ),
        ],
      ),
      child: AppleGlass(
        interactive: false,
        shadow: false,
        borderRadius: BorderRadius.circular(height / 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(height / 2),
            color: const Color(0x28333333),
            border: Border.all(
              color: const Color(0x30D9D9D9),
              width: 0.65,
            ),
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              LiquidGlassController.instance,
              LiquidGlassController.instance.musicDockAccent,
              SettingsState.instance,
            ]),
            builder: (context, _) {
              final glass = LiquidGlassController.instance;
              final accent = glass.musicDockAccent.value.color;
              final isLight = glass.c.lightSurface;
              final selectedColour = isLight
                  ? Color.lerp(accent, Colors.black, .30)!
                  : accent;
              final reduce = _reduceMotion;
              final showSlider = SettingsState.instance.dockSliderPill;
              final count = _DockDestination.values.length;

              final tabsRow = ValueListenableBuilder<int?>(
                valueListenable: _dragHoverIndex,
                builder: (_, dragHover, _) {
                  final activeDisplayIndex = dragHover ?? widget.index;
                  return Row(
                    children: [
                      for (final destination in _DockDestination.values)
                        Expanded(
                          child: _MusicDockTab(
                            destination: destination,
                            dockHeight: height,
                            accent: selectedColour,
                            foreground: glass.dockForeground,
                            selected: destination.index == activeDisplayIndex,
                            duration: reduce
                                ? Duration.zero
                                : const Duration(milliseconds: 170),
                            onTap: () {
                              if (destination.index != widget.index) {
                                HapticFeedback.selectionClick();
                              }
                              widget.onSelect(destination.index);
                            },
                          ),
                        ),
                    ],
                  );
                },
              );

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final rowWidth = constraints.maxWidth;
                    final slotWidth = rowWidth / count;

                    return GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: (d) => _onDragStart(d, rowWidth),
                      onHorizontalDragUpdate: (d) => _onDragUpdate(d, rowWidth),
                      onHorizontalDragEnd: (d) =>
                          _onDragEnd(d.primaryVelocity ?? 0.0, rowWidth),
                      onHorizontalDragCancel: () => _onDragEnd(0.0, rowWidth),
                      child: !showSlider
                          ? tabsRow
                          : AnimatedBuilder(
                              animation: Listenable.merge([
                                _pillController,
                                _liftController,
                              ]),
                              child: tabsRow,
                              builder: (context, child) {
                                final rawPos = _pillController.value.clamp(
                                  0.0,
                                  (count - 1).toDouble(),
                                );
                                final velocityStretch = reduce
                                    ? 0.0
                                    : (_pillController.velocity.abs() / 16.0)
                                        .clamp(0.0, 0.14);
                                final lift =
                                    reduce ? 0.0 : _liftController.value;
                                final pillW = math.max(
                                  0.0,
                                  (slotWidth - 4) *
                                      (1.0 + velocityStretch + 0.04 * lift),
                                );
                                final pillH = math.max(
                                  0.0,
                                  (height - 8) *
                                      (1.0 -
                                          velocityStretch * 0.35 +
                                          0.06 * lift),
                                );
                                final centerX = (rawPos + 0.5) * slotWidth;
                                final maxLeft = math.max(
                                  2.0,
                                  rowWidth - pillW - 2.0,
                                );
                                final pillLeft = (centerX - pillW / 2).clamp(
                                  2.0,
                                  maxLeft,
                                );
                                final pillTop = (height - pillH) / 2;

                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    // Fluid 120fps gliding iOS Liquid Glass active tab pill.
                                    Positioned(
                                      left: pillLeft,
                                      top: pillTop,
                                      width: pillW,
                                      height: pillH,
                                      child: IgnorePointer(
                                        child: RepaintBoundary(
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    pillH / 2,
                                                  ),
                                              gradient: LinearGradient(
                                                begin: Alignment.topCenter,
                                                end: Alignment.bottomCenter,
                                                colors: isLight
                                                    ? [
                                                        Colors.white.withValues(
                                                          alpha:
                                                              0.42 +
                                                              0.14 * lift,
                                                        ),
                                                        Colors.white.withValues(
                                                          alpha:
                                                              0.22 +
                                                              0.08 * lift,
                                                        ),
                                                      ]
                                                    : [
                                                        Color.lerp(
                                                          const Color(
                                                            0x36B8B8BE,
                                                          ),
                                                          selectedColour,
                                                          0.12 * lift +
                                                              0.06 *
                                                                  velocityStretch *
                                                                  5,
                                                        )!,
                                                        const Color(0x22787880),
                                                      ],
                                              ),
                                              border: Border.all(
                                                color: Colors.white.withValues(
                                                  alpha: isLight
                                                      ? 0.48
                                                      : 0.20 + 0.14 * lift,
                                                ),
                                                width: 0.65,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    child!,
                                  ],
                                );
                              },
                            ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

enum _DockDestination {
  home('Home'),
  newReleases('New'),
  radio('Radio'),
  library('Library'),
  search('Search');

  const _DockDestination(this.label);
  final String label;
}

class _MusicDockTab extends StatefulWidget {
  const _MusicDockTab({
    required this.destination,
    required this.dockHeight,
    required this.accent,
    required this.foreground,
    required this.selected,
    required this.duration,
    required this.onTap,
  });

  final _DockDestination destination;
  final double dockHeight;
  final Color accent;
  final Color foreground;
  final bool selected;
  final Duration duration;
  final VoidCallback onTap;

  @override
  State<_MusicDockTab> createState() => _MusicDockTabState();
}

class _MusicDockTabState extends State<_MusicDockTab> {
  bool _pressed = false;
  Timer? _tapHold;

  void _highlight(bool pressed) {
    _tapHold?.cancel();
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  void _activate() {
    // Let a fast tap show the halo for at least a few frames.
    _highlight(true);
    _tapHold = Timer(const Duration(milliseconds: 90), () {
      if (mounted) _highlight(false);
    });
    widget.onTap();
  }

  @override
  void dispose() {
    _tapHold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.selected ? widget.accent : widget.foreground;
    final radius = BorderRadius.circular(22);
    final iconSize = (widget.dockHeight * .56).clamp(26.0, 32.0).toDouble();
    final primaryIconSize = (widget.dockHeight * .58).clamp(28.0, 34.0).toDouble();
    final labelGap = (widget.dockHeight * .045).clamp(2.0, 3.0).toDouble();
    final glowDuration = widget.duration == Duration.zero
        ? Duration.zero
        : Duration(milliseconds: _pressed ? 60 : 190);

    return Semantics(
      button: true,
      selected: widget.selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          focusColor: widget.accent.withValues(alpha: .15),
          onHighlightChanged: _highlight,
          onTap: _activate,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                left: 4,
                right: 4,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _pressed ? 1 : 0,
                    duration: glowDuration,
                    curve: Curves.easeOut,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        gradient: RadialGradient(
                          radius: .75,
                          colors: [
                            widget.accent.withValues(alpha: .26),
                            widget.accent.withValues(alpha: .10),
                            widget.accent.withValues(alpha: 0),
                          ],
                          stops: const [0, .58, 1],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedScale(
                scale: _pressed ? 0.90 : (widget.selected ? 1.04 : 1.0),
                duration: widget.duration == Duration.zero
                    ? Duration.zero
                    : Duration(milliseconds: _pressed ? 80 : 190),
                curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: target),
                  duration: widget.duration,
                  builder: (_, color, _) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox.square(
                        dimension: primaryIconSize,
                        child: Center(
                          child: _DockSymbol(
                            destination: widget.destination,
                            extent:
                                widget.destination == _DockDestination.library
                                    ? primaryIconSize
                                    : iconSize,
                            color: color ?? target,
                          ),
                        ),
                      ),
                      SizedBox(height: labelGap),
                      Flexible(
                        child: Text(
                          widget.destination.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 11,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            letterSpacing: 0.06,
                            height: 1.1,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The three primary destinations share a rounded, 24-unit symbol grid.
class _DockSymbol extends StatelessWidget {
  const _DockSymbol({
    required this.destination,
    required this.extent,
    required this.color,
  });

  final _DockDestination destination;
  final double extent;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: extent,
    child: switch (destination) {
      _DockDestination.home => HomeIcon(size: extent, color: color),
      _DockDestination.newReleases => NewIcon(size: extent, color: color),
      _DockDestination.radio => RadioIcon(size: extent, color: color),
      _DockDestination.library => _LibraryIcon(size: extent, color: color),
      _DockDestination.search => SearchIcon(size: extent, color: color),
    },
  );
}

abstract class _GridIcon extends StatelessWidget {
  const _GridIcon({required this.size, required this.color});
  final double size;
  final Color color;

  void paintIcon(Canvas canvas, Paint paint);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _GridPainter(paintIcon, color)),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.draw, this.color);
  final void Function(Canvas, Paint) draw;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    draw(canvas, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) =>
      old.color != color || old.draw != draw;
}

class _LibraryIcon extends _GridIcon {
  const _LibraryIcon({required super.size, required super.color});

  Path _head(double cx, double cy) {
    final oval = Path()
      ..addOval(
        Rect.fromCenter(center: Offset(cx, cy), width: 2.9, height: 2.2),
      );
    final m = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..rotateZ(-30 * math.pi / 180)
      ..translateByDouble(-cx, -cy, 0, 1);
    return oval.transform(m.storage);
  }

  Path _union(List<Path> parts) {
    var result = parts.first;
    for (final p in parts.skip(1)) {
      result = Path.combine(PathOperation.union, result, p);
    }
    return result;
  }

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    void page(double l, double t, double r, double b, double topR) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          l,
          t,
          r,
          b,
          topLeft: Radius.circular(topR),
          topRight: Radius.circular(topR),
          bottomLeft: const Radius.circular(0.18),
          bottomRight: const Radius.circular(0.18),
        ),
        paint,
      );
    }

    page(8.17, 2.0, 15.81, 3.08, 0.8);
    page(6.43, 4.24, 17.57, 5.63, 1.0);

    final card = Path()
      ..addRRect(
        RRect.fromLTRBR(4.54, 6.91, 19.46, 22, const Radius.circular(2.55)),
      );

    final beam = Path()
      ..moveTo(9.87, 11.35)
      ..lineTo(14.82, 9.85)
      ..lineTo(14.82, 12.2)
      ..lineTo(14.08, 12.46)
      ..lineTo(10.58, 13.62)
      ..close();

    final note = _union([
      beam,
      Path()..addRect(const Rect.fromLTRB(9.87, 11.35, 10.58, 17.79)),
      Path()..addRect(const Rect.fromLTRB(14.08, 10.2, 14.82, 16.39)),
      _head(9.21, 18.05),
      _head(13.45, 16.65),
    ]);

    canvas.drawPath(Path.combine(PathOperation.difference, card, note), paint);
  }
}
