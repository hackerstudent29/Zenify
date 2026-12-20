import 'package:flutter/material.dart';

const Color _inactiveIcon = Color(0xBFFFFFFF); // white, 75% opacity
const Color _activeBg = Color(0xFF8F9BC7);
const Color _activeBgHidden = Color(0x008F9BC7); // same hue, alpha 0
const Color _activeIcon = Color(0xFF1A2145);

/// Lyrics icon: speech bubble with bottom-left tail and two solid quote marks.
class LyricsIconPainter extends CustomPainter {
  final Color color;
  const LyricsIconPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const r = Radius.circular(4);
    final bubble = Path()
      ..moveTo(6.5, 3)
      ..lineTo(17.5, 3)
      ..arcToPoint(const Offset(21.5, 7), radius: r)
      ..lineTo(21.5, 13)
      ..arcToPoint(const Offset(17.5, 17), radius: r)
      ..lineTo(11, 17)
      ..lineTo(6.5, 20.5)
      ..lineTo(6.5, 17)
      ..arcToPoint(const Offset(2.5, 13), radius: r)
      ..lineTo(2.5, 7)
      ..arcToPoint(const Offset(6.5, 3), radius: r)
      ..close();
    canvas.drawPath(bubble, outline);

    final quoteFill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final quoteStroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (final dx in const [0.0, 5.6]) {
      final c = Offset(8.6 + dx, 9);
      canvas.drawCircle(c, 1.2, quoteFill);
      canvas.drawCircle(c, 1.2, quoteStroke);
      final tail = Path()
        ..moveTo(9.8 + dx, 9.2)
        ..cubicTo(9.8 + dx, 10.8, 9.0 + dx, 11.7, 7.6 + dx, 12.2);
      canvas.drawPath(tail, quoteStroke);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(LyricsIconPainter old) => old.color != color;
}

/// Queue icon: three bullets with three lines.
class QueueIconPainter extends CustomPainter {
  final Color color;
  const QueueIconPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    final dot = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    for (final y in const [6.0, 12.0, 18.0]) {
      canvas.drawCircle(Offset(4.5, y), 1.5, dot);
      canvas.drawLine(Offset(9, y), Offset(20, y), line);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(QueueIconPainter old) => old.color != color;
}

/// Generic animated toggle used by both buttons.
/// Inactive: bare icon (white 75%). Active: periwinkle rounded square, dark icon.
class PlayerToggleButton extends StatefulWidget {
  final bool isActive;
  final VoidCallback onTap;
  final CustomPainter Function(Color color) painterBuilder;
  final String semanticLabel;
  final double size;

  const PlayerToggleButton({
    super.key,
    required this.isActive,
    required this.onTap,
    required this.painterBuilder,
    required this.semanticLabel,
    this.size = 48,
  });

  @override
  State<PlayerToggleButton> createState() => _PlayerToggleButtonState();
}

class _PlayerToggleButtonState extends State<PlayerToggleButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    const duration = Duration(milliseconds: 180);

    return Semantics(
      button: true,
      selected: widget.isActive,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Center(
            child: AnimatedScale(
              scale: _pressed ? 0.92 : 1.0,
              duration: const Duration(milliseconds: 90),
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOut,
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.isActive ? _activeBg : _activeBgHidden,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(
                    end: widget.isActive ? _activeIcon : _inactiveIcon,
                  ),
                  duration: duration,
                  builder: (context, color, _) => CustomPaint(
                    size: const Size(24, 24),
                    painter: widget.painterBuilder(color ?? _inactiveIcon),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LyricsButton extends StatelessWidget {
  final bool isActive;
  final VoidCallback onTap;
  final double size;
  const LyricsButton({
    super.key,
    required this.isActive,
    required this.onTap,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context) => PlayerToggleButton(
        isActive: isActive,
        onTap: onTap,
        semanticLabel: 'Lyrics',
        size: size,
        painterBuilder: (c) => LyricsIconPainter(c),
      );
}

class QueueButton extends StatelessWidget {
  final bool isActive;
  final VoidCallback onTap;
  final double size;
  const QueueButton({
    super.key,
    required this.isActive,
    required this.onTap,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context) => PlayerToggleButton(
        isActive: isActive,
        onTap: onTap,
        semanticLabel: 'Queue',
        size: size,
        painterBuilder: (c) => QueueIconPainter(c),
      );
}
