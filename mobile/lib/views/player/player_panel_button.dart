import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'package:flutter/material.dart';

import '../../design_system/widgets/pressable_scale.dart';

enum PlayerPanelIcon { lyrics, queue, studioFx }

/// The glyph changes inside a fixed touch target. The selected symbol is
/// transparent so the live artwork shows through it on every background.
class PlayerPanelButton extends StatelessWidget {
  const PlayerPanelButton({
    super.key,
    required this.icon,
    required this.active,
    required this.onTap,
    this.size = 44,
  });

  final PlayerPanelIcon icon;
  final bool active;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final value = active ? 1.0 : 0.0;
    return Semantics(
      button: true,
      selected: active,
      label: switch (icon) {
        PlayerPanelIcon.lyrics => 'Lyrics',
        PlayerPanelIcon.queue => 'Queue',
        PlayerPanelIcon.studioFx => 'ZenifyFX',
      },
      onTap: onTap,
      excludeSemantics: true,
      child: IconPressRipple(
        radius: 36,
        child: PressableScale(
          onTap: onTap,
          scale: reduce ? 1.0 : .96,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: value, end: value),
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                curve: const Cubic(.22, .68, .30, 1),
                builder: (_, mix, _) => CustomPaint(
                  key: const ValueKey('player.panel.glyph'),
                  size: const Size.square(24),
                  painter: _PanelGlyph(icon, mix),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelGlyph extends CustomPainter {
  const _PanelGlyph(this.icon, this.mix);

  final PlayerPanelIcon icon;
  final double mix;

  static Path _bubble(double inset) {
    final left = 3.5 + inset;
    final right = 20.5 - inset;
    final top = 4.5 + inset;
    final bottom = 17.5 - inset;
    final r = 3.1 - inset;
    return Path()
      ..moveTo(left + r, top)
      ..lineTo(right - r, top)
      ..quadraticBezierTo(right, top, right, top + r)
      ..lineTo(right, bottom - r)
      ..quadraticBezierTo(right, bottom, right - r, bottom)
      ..lineTo(12.6 - inset * .35, bottom)
      ..lineTo(8.7 + inset * .55, 20.45 - inset * 1.4)
      ..quadraticBezierTo(
        7.4 + inset,
        21.3 - inset * 1.4,
        7.4 + inset,
        19.7 - inset * 1.4,
      )
      ..lineTo(7.4 + inset, bottom)
      ..lineTo(left + r, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - r)
      ..lineTo(left, top + r)
      ..quadraticBezierTo(left, top, left + r, top)
      ..close();
  }

  static Path _make(PlayerPanelIcon icon, bool selected) {
    final path = Path()..fillType = PathFillType.evenOdd;
    if (selected) {
      path.addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 24, 24),
          const Radius.circular(5.2),
        ),
      );
    }
    if (icon == PlayerPanelIcon.queue) {
      for (final y in const [6.5, 11.75, 17.0]) {
        path.addOval(Rect.fromCircle(center: Offset(4.75, y), radius: 1.34));
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(7.6, y - 1.06, 12.9, 2.12),
            const Radius.circular(1),
          ),
        );
      }
    } else if (icon == PlayerPanelIcon.studioFx) {
      const sliders = [(6.5, 8.5), (12.0, 15.5), (17.5, 10.5)];
      for (final (y, kx) in sliders) {
        final leftEnd = kx - 2.7;
        if (leftEnd > 3.2) {
          path.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(3.2, y - 0.95, leftEnd, y + 0.95),
              const Radius.circular(0.95),
            ),
          );
        }
        path.addOval(Rect.fromCircle(center: Offset(kx, y), radius: 2.0));
        final rightStart = kx + 2.7;
        if (rightStart < 20.8) {
          path.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(rightStart, y - 0.95, 20.8, y + 0.95),
              const Radius.circular(0.95),
            ),
          );
        }
      }
    } else {
      path.addPath(_bubble(0), Offset.zero);
      if (!selected) path.addPath(_bubble(1.85), Offset.zero);
      for (final x in const [9.65, 14.0]) {
        path
          ..moveTo(x + 1.8, 10.45)
          ..cubicTo(x + 1.8, 12, x + .7, 13.35, x - .85, 13.7)
          ..quadraticBezierTo(x - 1.4, 13.65, x - 1.1, 13.15)
          ..quadraticBezierTo(x - .1, 12.55, x + .28, 11.88)
          ..cubicTo(x - 2.35, 12.25, x - 2.55, 8.55, x, 8.55)
          ..quadraticBezierTo(x + 1.8, 8.55, x + 1.8, 10.45)
          ..close();
      }
    }
    return path;
  }

  static final _plain = [
    for (final i in PlayerPanelIcon.values) _make(i, false),
  ];
  static final _selected = [
    for (final i in PlayerPanelIcon.values) _make(i, true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final scale = (size.width / 24) * (1.14 - .10 * mix);
    canvas.scale(scale);
    canvas.translate(-12, -12);
    final ink = Paint();
    if (mix < 1) {
      ink.color = Colors.white.withValues(alpha: .56 * (1 - mix));
      canvas.drawPath(_plain[icon.index], ink);
    }
    if (mix > 0) {
      ink.color = Colors.white.withValues(alpha: .57 * mix);
      canvas.drawPath(_selected[icon.index], ink);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PanelGlyph oldDelegate) =>
      oldDelegate.icon != icon || oldDelegate.mix != mix;
}
