part of '../lyrics_sheet.dart';

// ---------------------------------------------------------------------------
// Interlude dots (level left-to-right fill, inward shrink & shared exit)
// ---------------------------------------------------------------------------

class _Dots extends StatelessWidget {
  const _Dots({required this.clock, required this.start, required this.end});

  final ValueListenable<double> clock;
  final double start, end;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: ValueListenableBuilder<double>(
        valueListenable: clock,
        builder: (_, t, _) => CustomPaint(
          size: const Size(52, 22),
          painter: _DotsPainter(t: t, start: start, end: end, reduced: reduce),
        ),
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter({
    required this.t,
    required this.start,
    required this.end,
    required this.reduced,
  });

  final double t;
  final double start;
  final double end;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    if (t < start - 0.05 || t > end + 0.05) return;
    final span = math.max(0.6, end - start);
    final closeDur = math.min(kDotClosingDuration, span * 0.34);
    final fillSpan = math.max(0.3, span - closeDur);
    final firstFull = start + fillSpan * 0.33;
    final secondFull = start + fillSpan * 0.66;
    final thirdFull = end - closeDur;

    final age = math.max(0.0, t - start);
    final enter = reduced ? 1.0 : _smoothUnit(age / 0.55);
    final exit = reduced
        ? 1.0
        : 1.0 - _smoothUnit((t - (end - closeDur)) / closeDur);
    final exitP = 1.0 - exit;

    final breath = reduced
        ? 1.0
        : 0.97 + 0.045 * math.cos((age - 1.65) * 2.0 * math.pi / 4.67);
    final lastBloom = reduced
        ? 0.0
        : _smoothUnit((t - thirdFull + 0.48) / 0.62);

    // swell a little, then collapse inward
    final anticipation =
        reduced ? 0.0 : math.sin(math.pi * _unitClamp(exitP * 1.6)) * 0.10;
    final converge = 1.0 - 0.70 * exitP * exitP * exitP;

    final groupScale =
        _mixDouble(breath, 1.025, lastBloom) *
        _mixDouble(0.66, 1.0, enter) *
        _mixDouble(0.30, 1.0, exit) *
        (1.0 + anticipation);

    final centre = Offset(size.width * 0.5, size.height * 0.5);
    const em = kNormalLyricFontSize;
    final starts = [start, firstFull, secondFull];
    final ends = [firstFull, secondFull, thirdFull];
    const stagger = kDotStaggerMs / 1000.0;

    for (var i = 0; i < 3; i++) {
      final dotSpan = math.max(0.05, ends[i] - starts[i]);
      final q = _unitClamp((t - starts[i]) / dotSpan);

      final local = age - i * stagger;
      final enterI = reduced ? 1.0 : _smoothUnit(local / 0.35);
      final pop =
          reduced ? 1.0 : _dotBackOut(local / 0.50, kDotPopInOvershoot);

      final alpha =
          (enterI * exit * _mixDouble(0.21, 1.0, q)).clamp(0.0, 1.0);
      if (alpha <= 0.005) continue;

      final wave = reduced
          ? 0.0
          : math.sin(age * 2.0 * math.pi / 1.6 - i * 0.9) *
              em * 0.025 * exit * enter;

      final pos = centre.translate(
        (i - 1) * em * 0.51 * groupScale * converge,
        wave,
      );
      final radius = em * 0.15 * groupScale * pop.clamp(0.0, 1.3);

      if (q > 0.15 && !reduced) {
        canvas.drawCircle(
          pos,
          radius * 1.45,
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, alpha * 0.20 * q)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, em * 0.12),
        );
      }

      canvas.drawCircle(
        pos,
        radius,
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DotsPainter old) =>
      old.t != t ||
      old.start != start ||
      old.end != end ||
      old.reduced != reduced;
}

