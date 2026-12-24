part of '../lyrics_sheet.dart';

// ---------------------------------------------------------------------------
// Controls: language + sync offset
// ---------------------------------------------------------------------------

class _StepButton extends StatefulWidget {
  const _StepButton({required this.icon, required this.onStep});
  final IconData icon;
  final VoidCallback onStep;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  bool _down = false;
  Timer? _rep;

  void _start() {
    setState(() => _down = true);
    widget.onStep();
    _rep?.cancel();
    _rep = Timer(const Duration(milliseconds: 450), () {
      _rep = Timer.periodic(
        const Duration(milliseconds: 140),
        (_) => widget.onStep(),
      );
    });
  }

  void _stop() {
    _rep?.cancel();
    _rep = null;
    if (mounted && _down) setState(() => _down = false);
  }

  @override
  void dispose() {
    _rep?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _start(),
      onTapUp: (_) => _stop(),
      onTapCancel: _stop,
      child: AnimatedScale(
        scale: _down ? 0.84 : 1,
        duration: Duration(milliseconds: _down ? 120 : 380),
        curve: _down ? Curves.easeOut : _popSpring,
        child: SizedBox(
          width: 34,
          height: 32,
          child: Icon(widget.icon, size: 16, color: Colors.white),
        ),
      ),
    );
  }
}

class _LyricsLanguageFace extends StatelessWidget {
  const _LyricsLanguageFace({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: active ? Colors.white : const Color(0x29FFFFFF),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Center(
        child: SizedBox(
          width: 25,
          height: 20,
          child: CustomPaint(
            painter: _LyricsLanguageGlyph(
              active ? const Color(0xFF595959) : const Color(0xBFFFFFFF),
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricsLanguageGlyph extends CustomPainter {
  const _LyricsLanguageGlyph(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 25, size.height / 20);
    canvas.saveLayer(const Rect.fromLTWH(0, 0, 25, 20), Paint());

    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final rear = Path()
      ..moveTo(4, 2.5)
      ..lineTo(11.4, 2.5)
      ..quadraticBezierTo(14, 2.5, 14, 5)
      ..lineTo(14, 9.7)
      ..quadraticBezierTo(14, 12.2, 11.4, 12.2)
      ..lineTo(8.1, 12.2)
      ..lineTo(4.6, 15.1)
      ..lineTo(4.6, 12.2)
      ..lineTo(4, 12.2)
      ..quadraticBezierTo(1.4, 12.2, 1.4, 9.7)
      ..lineTo(1.4, 5)
      ..quadraticBezierTo(1.4, 2.5, 4, 2.5)
      ..close();
    canvas.drawPath(rear, outline);

    final latin = Path()
      ..moveTo(5.1, 9.6)
      ..lineTo(7.5, 4.9)
      ..lineTo(9.9, 9.6)
      ..moveTo(6, 8)
      ..lineTo(9, 8);
    canvas.drawPath(latin, outline);

    final front = Path()
      ..moveTo(12.9, 6.4)
      ..lineTo(20.9, 6.4)
      ..quadraticBezierTo(23.7, 6.4, 23.7, 9.2)
      ..lineTo(23.7, 13.6)
      ..quadraticBezierTo(23.7, 16.4, 20.9, 16.4)
      ..lineTo(20.5, 16.4)
      ..lineTo(20.5, 19)
      ..lineTo(17.1, 16.4)
      ..lineTo(12.9, 16.4)
      ..quadraticBezierTo(10.1, 16.4, 10.1, 13.6)
      ..lineTo(10.1, 9.2)
      ..quadraticBezierTo(10.1, 6.4, 12.9, 6.4)
      ..close();

    // Clear a gap between the two bubbles, then fill the front bubble.
    canvas.drawPath(
      front,
      Paint()
        ..blendMode = BlendMode.clear
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(front, Paint()..color = color);

    // Cut 文 out of the front bubble so the button shows through.
    final character = Path()
      ..moveTo(16.6, 8.2)
      ..lineTo(17.2, 9.3)
      ..moveTo(13.7, 10.2)
      ..lineTo(20.3, 10.2)
      ..moveTo(18.9, 10.3)
      ..quadraticBezierTo(18, 13.2, 13.9, 14.7)
      ..moveTo(15.1, 11.5)
      ..quadraticBezierTo(16.5, 13.5, 20.1, 14.7);
    canvas.drawPath(
      character,
      outline
        ..blendMode = BlendMode.clear
        ..strokeWidth = 1.1,
    );

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LyricsLanguageGlyph oldDelegate) =>
      oldDelegate.color != color;
}

class _LyricsTranslationButton extends StatefulWidget {
  const _LyricsTranslationButton({
    required this.lang,
    required this.onLang,
  });

  final LyricsLang lang;
  final ValueChanged<LyricsLang> onLang;

  @override
  State<_LyricsTranslationButton> createState() =>
      _LyricsTranslationButtonState();
}

class _LyricsTranslationButtonState extends State<_LyricsTranslationButton> {
  bool _pressed = false;
  bool _isOpen = false;

  Future<void> _toggleMenu() async {
    if (_isOpen) return;
    HapticFeedback.selectionClick();
    setState(() => _isOpen = true);
    try {
      final selected = await ZenDropdown.showCompact<LyricsLang>(
        context: context, anchor: ZenDropdown.anchorOf(context),
        selected: widget.lang,
        options: [for (final lang in LyricsLang.values) (value: lang, label: lang.label)],
      );
      if (mounted && selected != null) widget.onLang(selected);
    } finally {
      if (mounted) setState(() => _isOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => setState(() => _pressed = true),
    onTapUp: (_) => setState(() => _pressed = false),
    onTapCancel: () => setState(() => _pressed = false),
    onTap: _toggleMenu,
    child: AnimatedScale(scale: _pressed ? .88 : (_isOpen ? .94 : 1),
      duration: const Duration(milliseconds: 160), curve: Curves.easeOutCubic,
      child: _LyricsLanguageFace(active: widget.lang == LyricsLang.both)),
  );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.showOffset,
    required this.offsetLabel,
    required this.offsetIsZero,
    required this.onMinus,
    required this.onPlus,
    required this.onReset,
  });

  final bool showOffset;
  final String offsetLabel;
  final bool offsetIsZero;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    if (!showOffset) return const SizedBox.shrink();
    final mqSafe = MediaQuery.paddingOf(context);
    final syncerPill = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: 32,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.white.withValues(alpha: offsetIsZero ? 0.17 : 0.22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(icon: Icons.remove_rounded, onStep: onMinus),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onReset,
            child: SizedBox(
              width: 44,
              height: 32,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.86, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Text(
                    offsetLabel,
                    key: ValueKey(offsetLabel),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: _kTextFont,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: offsetIsZero ? Colors.white : AppColors.accent,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _StepButton(icon: Icons.add_rounded, onStep: onPlus),
        ],
      ),
    );

    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: EdgeInsets.only(right: math.max(16.0, mqSafe.right + 12.0)),
        child: syncerPill,
      ),
    );
  }
}

/// Default step size (ms) and clamp limit for lyrics timing sync adjustments.
const int kLyricsSyncStepMs = 500;
const int kLyricsSyncMaxOffsetMs = 60000;

/// Formats a millisecond lyrics timing offset cleanly (e.g. `+0.5s`, `-1.0s`, `0.0s`).
String formatLyricsOffsetLabel(int offsetMs) {
  final s = offsetMs / 1000.0;
  return '${s > 0 ? '+' : ''}${s.toStringAsFixed(1)}s';
}

/// Compact frosted-glass timing syncer pill used at the top of landscape video mode.
class VideoLyricsSyncBar extends StatelessWidget {
  const VideoLyricsSyncBar({
    super.key,
    required this.offsetMs,
    required this.onStep,
    required this.onReset,
    this.stepMs = kLyricsSyncStepMs,
  });

  final int offsetMs;
  final ValueChanged<int> onStep;
  final VoidCallback onReset;
  final int stepMs;

  @override
  Widget build(BuildContext context) {
    final isZero = offsetMs == 0;
    final label = formatLyricsOffsetLabel(offsetMs);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.white.withValues(alpha: isZero ? 0.17 : 0.22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(
            icon: Icons.remove_rounded,
            onStep: () => onStep(-stepMs),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onReset,
            child: SizedBox(
              width: 54,
              height: 44,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.86, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: _kTextFont,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isZero ? Colors.white : AppColors.accent,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add_rounded,
            onStep: () => onStep(stepMs),
          ),
        ],
      ),
    );
  }
}

/// Frosted-glass single-row caption for landscape fullscreen video using
/// Zenify's exact word-by-word shimmer/wave/glow animation (`_WordLine`) and
/// 60fps interpolated position clock.
class VideoLyricsGlassCaption extends StatefulWidget {
  const VideoLyricsGlassCaption({
    super.key,
    required this.rawLines,
    required this.isSynced,
    required this.position,
    required this.isPlaying,
    required this.visible,
    this.offsetMs = 0,
    this.fontSize = 18.5,
  });

  final List<Map<String, dynamic>> rawLines;
  final bool isSynced;
  final ValueListenable<Duration> position;
  final bool isPlaying;
  final bool visible;
  final int offsetMs;
  final double fontSize;

  @override
  State<VideoLyricsGlassCaption> createState() =>
      _VideoLyricsGlassCaptionState();
}

class _VideoLyricsGlassCaptionState extends State<VideoLyricsGlassCaption>
    with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onFrame);
  final ValueNotifier<double> _clock = ValueNotifier<double>(0.0);
  final Stopwatch _clockWatch = Stopwatch();
  double _clockSampleSec = 0.0;
  double _clockCorrectionSec = 0.0;

  List<Map<String, dynamic>>? _cachedRaw;
  List<LyricLine> _lines = const [];
  int _activeIdx = -1;

  static double _smoothUnit(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  double _posSeconds() => widget.position.value.inMicroseconds / 1e6;

  double _raw() {
    final elapsed = _clockWatch.elapsedMicroseconds / 1e6;
    final advancing = _ticker.isActive;
    return math.max(
      0.0,
      _clockSampleSec +
          (advancing ? elapsed : 0.0) +
          _clockCorrectionSec * (1.0 - _smoothUnit(elapsed / math.max(0.160, _clockCorrectionSec.abs() * 2.0))),
    );
  }

  void _syncClockSample(
    double actualSec, {
    required bool advancing,
    bool discontinuity = false,
  }) {
    final delta = _raw() - actualSec;
    _clockCorrectionSec =
        (!discontinuity && advancing && _ticker.isActive && delta.abs() < 0.35)
        ? delta
        : 0.0;
    _clockSampleSec = math.max(0.0, actualSec);
    _clockWatch.reset();
    if (advancing) {
      _clockWatch.start();
    } else {
      _clockWatch.stop();
    }
  }

  void _syncLines() {
    if (!identical(_cachedRaw, widget.rawLines)) {
      _cachedRaw = widget.rawLines;
      _lines = LyricsSheet.parseLines(widget.rawLines);
      _activeIdx = -1;
    }
  }

  void _syncTicker() {
    if (!widget.visible || !widget.isSynced || _lines.isEmpty) {
      if (_ticker.isActive) {
        _ticker.stop();
        _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
      }
      return;
    }
    if (widget.isPlaying && !_ticker.isActive) {
      _syncClockSample(_posSeconds(), advancing: true, discontinuity: true);
      _ticker.start();
    } else if (!widget.isPlaying && _ticker.isActive) {
      _ticker.stop();
      _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
      _publish(_posSeconds());
    }
  }

  void _onPosition() {
    final pos = _posSeconds();
    if (_ticker.isActive) {
      _syncClockSample(pos, advancing: true, discontinuity: false);
    } else {
      _syncClockSample(pos, advancing: false, discontinuity: true);
      _publish(pos);
    }
  }

  void _onFrame(Duration _) {
    _publish(_raw());
  }

  int _computeActive(double eff) {
    if (!widget.isSynced || _lines.isEmpty) return -1;
    var idx = -1;
    for (var i = 0; i < _lines.length; i++) {
      final start = _lines[i].start.inMicroseconds / 1e6;
      if (eff >= start) {
        idx = i;
      } else {
        break;
      }
    }
    if (idx < 0) return -1;
    final line = _lines[idx];
    final explicitEnd = line.end != null ? line.end!.inMicroseconds / 1e6 : null;
    if (explicitEnd != null && eff > explicitEnd + 0.9) {
      return -1;
    }
    final clean = line.text.trim();
    if (clean.isEmpty || clean == '♪' || clean == '•••' || clean == '• • •') {
      return -1;
    }
    return idx;
  }

  double get _offsetSec => widget.offsetMs / 1000.0;

  void _publish(double raw) {
    final eff = raw + _offsetSec;
    _clock.value = eff;
    final nextIdx = _computeActive(eff);
    if (nextIdx != _activeIdx && mounted) {
      setState(() => _activeIdx = nextIdx);
    }
  }

  @override
  void initState() {
    super.initState();
    _syncLines();
    widget.position.addListener(_onPosition);
    _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
    final eff = _posSeconds() + _offsetSec;
    _activeIdx = _computeActive(eff);
    _clock.value = eff;
    _syncTicker();
  }

  @override
  void didUpdateWidget(VideoLyricsGlassCaption old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
      _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
    }
    _syncLines();
    final eff = _raw() + _offsetSec;
    _clock.value = eff;
    _activeIdx = _computeActive(eff);
    _syncTicker();
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idx = _activeIdx;
    final show =
        widget.visible &&
        widget.isSynced &&
        idx >= 0 &&
        idx < _lines.length &&
        _lines[idx].text.trim().isNotEmpty;

    LyricLine? activeLine;
    double startSec = 0.0;
    double endSec = 0.0;
    if (show) {
      activeLine = _lines[idx];
      startSec = activeLine.start.inMicroseconds / 1e6;
      if (activeLine.end != null) {
        endSec = activeLine.end!.inMicroseconds / 1e6;
      } else if (idx + 1 < _lines.length) {
        endSec = _lines[idx + 1].start.inMicroseconds / 1e6;
      } else {
        endSec = startSec + 4.0;
      }
      if (endSec <= startSec) endSec = startSec + 2.0;
    }

    return AnimatedOpacity(
      opacity: show ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: show ? 1.0 : 0.94,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        child: !show || activeLine == null
            ? const SizedBox.shrink()
            : Container(
                constraints: const BoxConstraints(maxWidth: 680),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x52000000),
                      offset: Offset(0, 6),
                      blurRadius: 18,
                    ),
                  ],
                ),
                child: AppleGlass(
                  interactive: false,
                  shadow: false,
                  rimScale: 0.42,
                  borderRadius: BorderRadius.circular(999),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: const Color(0x28333333),
                      border: Border.all(
                        color: const Color(0x16D9D9D9),
                        width: 0.45,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 7,
                      ),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        switchInCurve: _revealSpring,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) => Stack(
                          alignment: Alignment.center,
                          children: [...previousChildren, ?currentChild],
                        ),
                        transitionBuilder: (child, anim) {
                          final slide = Tween<Offset>(
                            begin: const Offset(0, 0.24),
                            end: Offset.zero,
                          ).animate(anim);
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: slide,
                              child: child,
                            ),
                          );
                        },
                        child: KeyedSubtree(
                          key: ValueKey('cap-$idx-${activeLine.text}'),
                          child: _WordLine(
                            text: activeLine.text
                                .trim()
                                .replaceAll(RegExp(r'\s*\n\s*'), ' '),
                            words: activeLine.words,
                            start: startSec,
                            end: endSec,
                            clock: _clock,
                            current: true,
                            past: false,
                            plain: false,
                            maxLines: 1,
                            backing: false,
                            right: false,
                            center: true,
                            fontSizeOverride: widget.fontSize,
                            singleRow: true,
                          ),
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
