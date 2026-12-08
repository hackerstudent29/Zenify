import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/settings_service.dart';
import 'apple_glass.dart';

/// Full-width Music Glass tabs with shared tap and drag selection.
class ReferenceMusicDock extends StatelessWidget {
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
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: AppleGlass(
      interactive: false,
      shadow: false,
      borderRadius: BorderRadius.circular(height / 2),
      child: ListenableBuilder(
        listenable: Listenable.merge([
          LiquidGlassController.instance,
          LiquidGlassController.instance.musicDockAccent,
          SettingsState.instance,
        ]),
        builder: (context, _) {
          final glass = LiquidGlassController.instance;
          final accent = glass.musicDockAccent.value.color;
          final selectedColour = glass.c.lightSurface
              ? Color.lerp(accent, Colors.black, .30)!
              : accent;
          final reduce = SettingsState.instance.reduceMotion ||
              MediaQuery.disableAnimationsOf(context);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                for (final destination in _DockDestination.values)
                  Expanded(
                    child: _MusicDockTab(
                      destination: destination,
                      dockHeight: height,
                      accent: selectedColour,
                      foreground: glass.c.foreground,
                      selected: destination.index == index,
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 135),
                      onTap: () {
                        if (destination.index != index) {
                          HapticFeedback.selectionClick();
                        }
                        onSelect(destination.index);
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

enum _DockDestination {
  home('Home'),
  offline('Offline'),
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
    final iconSize = (widget.dockHeight * .418).clamp(20.0, 26.0).toDouble();
    final primaryIconSize = (widget.dockHeight * .46).clamp(22.0, 28.0).toDouble();
    final labelSize = (widget.dockHeight * .175).clamp(9.0, 10.5).toDouble();
    final labelGap = (widget.dockHeight * .075).clamp(3.5, 5.0).toDouble();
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
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: target),
                duration: widget.duration,
                builder: (_, color, _) => Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _DockSymbol(
                      destination: widget.destination,
                      extent: widget.destination == _DockDestination.search
                          ? iconSize
                          : primaryIconSize,
                      color: color ?? target,
                    ),
                    SizedBox(height: labelGap),
                    Flexible(
                      child: Text(
                        widget.destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: labelSize,
                          fontWeight: widget.selected
                              ? FontWeight.w500
                              : FontWeight.w400,
                          letterSpacing: -0.1,
                          height: 1.1,
                          color: color,
                        ),
                      ),
                    ),
                  ],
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
      _DockDestination.offline => Icon(
        CupertinoIcons.arrow_down_circle_fill,
        size: extent * .92,
        color: color,
      ),
      _DockDestination.library => _LibraryIcon(size: extent, color: color),
      _DockDestination.search => _SearchIcon(size: extent, color: color),
      _DockDestination.home => _HomeIcon(size: extent, color: color),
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

class _HomeIcon extends _GridIcon {
  const _HomeIcon({required super.size, required super.color});

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    final roof = Path()
      ..moveTo(2.6, 11.4)
      ..lineTo(12, 3.2)
      ..lineTo(21.4, 11.4)
      ..close();
    final body = Path()
      ..addRRect(
        RRect.fromLTRBAndCorners(
          5,
          10,
          19,
          20.6,
          bottomLeft: const Radius.circular(2.4),
          bottomRight: const Radius.circular(2.4),
        ),
      );
    final door = Path()
      ..addRRect(
        RRect.fromLTRBAndCorners(
          9.4,
          14.2,
          14.6,
          21,
          topLeft: const Radius.circular(1.4),
          topRight: const Radius.circular(1.4),
        ),
      );

    final shape = Path.combine(PathOperation.union, roof, body);
    final finalShape = Path.combine(PathOperation.difference, shape, door);

    canvas.drawPath(finalShape, paint);
    final stroke = Paint()
      ..color = paint.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(roof, stroke);
  }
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

class _SearchIcon extends _GridIcon {
  const _SearchIcon({required super.size, required super.color});

  @override
  void paintIcon(Canvas canvas, Paint paint) {
    final stroke = Paint()
      ..color = paint.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(10.4, 10.4), 6.6, stroke);
    canvas.drawLine(const Offset(15.4, 15.4), const Offset(21, 21), stroke);
  }
}
