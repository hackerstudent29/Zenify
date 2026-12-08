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

class _Controls extends StatelessWidget {
  const _Controls({
    required this.lang,
    required this.showLang,
    required this.showOffset,
    required this.offsetLabel,
    required this.offsetIsZero,
    required this.onLang,
    required this.onMinus,
    required this.onPlus,
    required this.onReset,
    this.onShareLyrics,
  });

  final LyricsLang lang;
  final bool showLang;
  final bool showOffset;
  final String offsetLabel;
  final bool offsetIsZero;
  final ValueChanged<LyricsLang> onLang;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onReset;
  final VoidCallback? onShareLyrics;

  @override
  Widget build(BuildContext context) {
    final values = LyricsLang.values;
    final n = values.length;
    final idx = values.indexOf(lang);

    final mqSize = MediaQuery.sizeOf(context);
    final mqSafe = MediaQuery.paddingOf(context);
    final inset = mqSize.width <= mqSize.height
        ? math.max(
            math.max(mqSize.width * 0.076, (mqSize.width - 420.0) / 2),
            math.max(mqSafe.left, mqSafe.right) + 8.0,
          )
        : 24.0;

    final syncerPill = showOffset
        ? Container(
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: const Color(0x8A18181B),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StepButton(icon: Icons.remove_rounded, onStep: onMinus),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onReset,
                  child: SizedBox(
                    width: 42,
                    height: 32,
                    child: Center(
                      child: Text(
                        offsetLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: _kTextFont,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: offsetIsZero
                              ? Colors.white70
                              : AppColors.accent,
                        ),
                      ),
                    ),
                  ),
                ),
                _StepButton(icon: Icons.add_rounded, onStep: onPlus),
              ],
            ),
          )
        : null;

    if (!showLang) {
      if (syncerPill == null) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: EdgeInsets.only(right: math.max(16.0, mqSafe.right + 12.0)),
          child: syncerPill,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, 2),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 34,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: const Color(0x8A18181B),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.8,
                ),
              ),
              child: Stack(
                children: [
                  AnimatedAlign(
                    alignment: Alignment(-1 + 2 * idx / (n - 1), 0),
                    duration: const Duration(milliseconds: 520),
                    curve: _thumbSpring,
                    child: FractionallySizedBox(
                      widthFactor: 1 / n,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final l in values)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onLang(l),
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                                style: TextStyle(
                                  fontFamily: _kTextFont,
                                  fontFamilyFallback: _kFontFamilyFallback,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: l == lang
                                      ? Colors.white
                                      : Colors.white60,
                                ),
                                child: Text(l.label),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (syncerPill != null) ...[
            const SizedBox(width: 10),
            syncerPill,
          ],
        ],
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: Colors.black.withValues(alpha: 0.42),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.20),
              width: 0.8,
            ),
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
                    child: Text(
                      formatLyricsOffsetLabel(offsetMs),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: _kTextFont,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isZero ? Colors.white70 : AppColors.accent,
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
        ),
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
            : ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 720),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: Colors.black.withValues(alpha: 0.42),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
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
                          text: activeLine.text.trim(),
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
    );
  }
}
