part of '../lyrics_sheet.dart';

// ---------------------------------------------------------------------------
// Word-by-word highlight + held-syllable wave/pop/glow renderer
// ---------------------------------------------------------------------------

class _WordShape {
  _WordShape({
    required this.text,
    required this.em,
    required this.accent,
    required this.rtl,
    required this.ink,
    required this.idleActive,
    required this.idlePast,
    required this.sung,
  }) : width = ink.width,
       height = ink.height {
    // Keep the whole shaped word intact, including combining marks and ligatures.
  }

  final String text;
  final double em;
  final double accent;
  final bool rtl;
  final TextPainter ink;
  final TextPainter idleActive;
  final TextPainter idlePast;
  final TextPainter sung;
  final double width;
  final double height;

  void dispose() {
    ink.dispose();
    idleActive.dispose();
    idlePast.dispose();
    sung.dispose();
  }
}

class _Layout {
  _Layout(
    this.fs,
    this.tokens,
    this.s,
    this.e,
    this.accents,
    this.newLines,
    this.wordRtl,
    this.runs,
    this.shapes,
  );
  final double fs;
  final List<String> tokens;
  final List<double> s;
  final List<double> e;
  final List<double> accents;
  final List<bool> newLines;
  final List<bool> wordRtl;
  final List<({bool rtl, bool joined, List<int> indices})> runs;
  final List<_WordShape> shapes;

  void dispose() {
    for (final sh in shapes) {
      sh.dispose();
    }
  }
}

class _WordLine extends StatefulWidget {
  const _WordLine({
    required this.text,
    required this.words,
    required this.start,
    required this.end,
    required this.clock,
    required this.current,
    required this.past,
    required this.plain,
    required this.maxLines,
    required this.backing,
    required this.right,
    this.center = false,
    this.fontSizeOverride,
    this.singleRow = false,
  });

  final String text;
  final List<LyricWord>? words;
  final double start, end;
  final ValueListenable<double> clock;
  final bool current, past, plain, backing, right, center;
  final int maxLines;
  final double? fontSizeOverride;
  final bool singleRow;

  @override
  State<_WordLine> createState() => _WordLineState();
}

class _WordLineState extends State<_WordLine>
    with SingleTickerProviderStateMixin {
  _Layout? _lay;
  double _layW = -1;
  String _layText = '';
  int _layLines = 0;
  double? _layFs;
  bool _laySingleRow = false;
  TextScaler _layScaler = TextScaler.noScaling;

  late final AnimationController _settle;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      value: 0,
    );
  }

  /// Base style for the script-aware caption spans. Keep letter
  /// spacing (disabled for RTL cursive scripts so Arabic glyphs stay joined).
  TextStyle _style(double fs, Color c, List<Shadow>? shadows) {
    final complex = _hasComplexScript(widget.text);
    final indic = !_tamilScript.hasMatch(widget.text) && _hasIndicScript(widget.text);
    return _sfStyle(
      size: fs,
      color: c,
      weight: indic ? FontWeight.w700 : _kLyricWeight,
      height: complex ? 1.3 : _kLineHeight,
      letterSpacing: complex || _isRtl(widget.text) ? 0.0 : -0.55,
      shadows: shadows,
    );
  }

  _Layout _layout(double maxW, TextScaler scaler) {
    if (_lay != null &&
        _layW == maxW &&
        _layText == widget.text &&
        _layLines == widget.maxLines &&
        _layFs == widget.fontSizeOverride &&
        _laySingleRow == widget.singleRow &&
        _layScaler == scaler) {
      return _lay!;
    }
    _lay?.dispose();
    _lay = null;
    _layFs = widget.fontSizeOverride;
    _laySingleRow = widget.singleRow;

    final rawTokens =
        widget.text.split(' ').where((t) => t.isNotEmpty).toList();
    final rawN = rawTokens.length;

    // Strict uniform sizing: exactly ONE size for normal lyrics,
    // and exactly ONE size for () bracketed lyrics (unless caption override is set).
    final indic = !_tamilScript.hasMatch(widget.text) && _hasIndicScript(widget.text);
    final double fs =
        widget.fontSizeOverride ??
        (widget.backing
            ? (indic ? 17.0 : kBracketedLyricFontSize)
            : (indic ? 25.5 : kNormalLyricFontSize));

    // ---- word timings: ALWAYS ordered first word -> last word ----
    final rawS = List<double>.filled(rawN, 0);
    final rawE = List<double>.filled(rawN, 0);
    final rawAccents = List<double>.filled(rawN, 0);
    final rawNewLines = List<bool>.filled(rawN, false);
    final lineStart = widget.start;
    final lineEnd = widget.end;
    final rawChars = rawTokens.fold<int>(0, (a, t) => a + t.characters.length);

    void proportional(double a, double b) {
      var acc = 0;
      for (var i = 0; i < rawN; i++) {
        rawS[i] = a + (acc / math.max(1, rawChars)) * (b - a);
        acc += rawTokens[i].characters.length;
        rawE[i] = a + (acc / math.max(1, rawChars)) * (b - a);
      }
    }

    var done = false;
    var hasExactWordCount = false;
    final ws = widget.words;
    if (ws != null && ws.isNotEmpty && rawN > 0) {
      final w0 = ws.first.start.inMicroseconds / 1e6;
      final w1 = math.max(w0 + 0.5, ws.last.end.inMicroseconds / 1e6);
      // Word times must sit near the line (guards against relative / zero
      // timestamps that would make every word fill at the same moment).
      if ((w0 - lineStart).abs() <= 3.0) {
        if (ws.length == rawN) {
          var ok = true;
          for (var i = 0; i < rawN; i++) {
            rawS[i] = ws[i].start.inMicroseconds / 1e6;
            rawE[i] = math.max(
              rawS[i] + 0.05,
              ws[i].end.inMicroseconds / 1e6,
            );
            rawNewLines[i] = ws[i].newLine;
            if (i > 0 && rawS[i] < rawS[i - 1] - 0.001) ok = false;
          }
          // Degenerate timings (all words at ~the same time) are rejected.
          if (rawN > 1 && (rawS[rawN - 1] - rawS[0]) < 0.05 * (rawN - 1)) {
            ok = false;
          }
          done = ok;
          hasExactWordCount = ok;
        } else {
          proportional(w0, w1);
          done = true;
        }
      }
    }
    if (!done) {
      final b = (lineEnd - lineStart >= 0.5)
          ? lineEnd
          : lineStart + math.max(1.2, rawChars * 0.075);
      proportional(lineStart, b);
    }

    for (var i = 0; i < rawN; i++) {
      if (hasExactWordCount && ws != null) {
        rawAccents[i] = ws[i].resolveAccent(
          explicitWordTiming: true,
          wordCount: rawN,
          isLastWord: i == rawN - 1,
        );
      } else {
        rawAccents[i] = LyricWord(
          text: rawTokens[i],
          start: Duration(microseconds: (rawS[i] * 1e6).round()),
          end: Duration(microseconds: (rawE[i] * 1e6).round()),
        ).resolveAccent(
          explicitWordTiming: false,
          wordCount: rawN,
          isLastWord: i == rawN - 1,
        );
      }
    }

    // Wrap long hyphenated or unspaced tokens (e.g. "நி-சா-நி-சா-...") cleanly
    // so they never extend outside the viewport width when active.
    final lineRtl = _isRtl(widget.text);
    double measureWidth(String tok) {
      final wRtl = _strongTokenDirection(tok) ?? lineRtl;
      final tp = TextPainter(
        text: lyricScriptSpan(tok, _style(fs, Colors.white, null), backing: widget.backing),
        textDirection: wRtl ? TextDirection.rtl : TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final w = tp.width;
      tp.dispose();
      return w;
    }

    final tokens = <String>[];
    final s = <double>[];
    final e = <double>[];
    final accents = <double>[];
    final newLines = <bool>[];
    final joinPrev = <bool>[];

    final maxTokenW =
        (!widget.singleRow && maxW.isFinite && maxW > 24.0)
        ? maxW * 0.94
        : double.infinity;

    for (var idx = 0; idx < rawN; idx++) {
      final tok = rawTokens[idx];
      if (!maxTokenW.isFinite || measureWidth(tok) <= maxTokenW) {
        tokens.add(tok);
        s.add(rawS[idx]);
        e.add(rawE[idx]);
        accents.add(rawAccents[idx]);
        newLines.add(rawNewLines[idx]);
        joinPrev.add(false);
        continue;
      }

      // Split at hyphens/slashes first keeping separator attached to left piece.
      final sepMatches = RegExp(r'[^\-–—/|]+[\-–—/|]*').allMatches(tok);
      final rawPieces = <String>[
        for (final m in sepMatches)
          if (m.group(0)!.isNotEmpty) m.group(0)!,
      ];
      if (rawPieces.isEmpty) rawPieces.add(tok);

      final pieces = <String>[];
      for (final p in rawPieces) {
        if (measureWidth(p) <= maxTokenW) {
          pieces.add(p);
        } else {
          // Break single mega-long unhyphenated token at grapheme boundaries.
          final charsIt = p.characters.toList();
          var buf = '';
          for (final ch in charsIt) {
            final cand = '$buf$ch';
            if (buf.isNotEmpty && measureWidth(cand) > maxTokenW) {
              pieces.add(buf);
              buf = ch;
            } else {
              buf = cand;
            }
          }
          if (buf.isNotEmpty) pieces.add(buf);
        }
      }

      final totalLen = math.max(
        1,
        pieces.fold<int>(0, (sum, p) => sum + p.characters.length),
      );
      final t0 = rawS[idx];
      final span = math.max(0.05, rawE[idx] - t0);
      var accLen = 0;
      for (var pIdx = 0; pIdx < pieces.length; pIdx++) {
        final piece = pieces[pIdx];
        final pLen = piece.characters.length;
        final ps = t0 + (accLen / totalLen) * span;
        accLen += pLen;
        final pe = math.max(ps + 0.03, t0 + (accLen / totalLen) * span);
        tokens.add(piece);
        s.add(ps);
        e.add(pe);
        accents.add(pIdx == pieces.length - 1 ? rawAccents[idx] : 0.0);
        newLines.add(pIdx == 0 ? rawNewLines[idx] : false);
        joinPrev.add(pIdx > 0);
      }
    }

    final n = tokens.length;

    // Measure and cache shaped TextPainters per token + BiDi / joined runs.
    final wordRtl = <bool>[];
    final tokenWidths = <double>[];
    final shapes = <_WordShape>[];
    final gapW = fs * _kWordGap;
    final sungColor = widget.backing ? const Color(0xB3FFFFFF) : Colors.white;
    for (var i = 0; i < n; i++) {
      final token = tokens[i];
      final wRtl = _strongTokenDirection(token) ?? lineRtl;
      final dir = wRtl ? TextDirection.rtl : TextDirection.ltr;
      wordRtl.add(wRtl);

      TextPainter makeTp(Color c) => TextPainter(
        text: lyricScriptSpan(token, _style(fs, c, null), backing: widget.backing),
        textDirection: dir,
        textScaler: scaler,
      )..layout();

      final ink = makeTp(Colors.white);
      final idleActive = makeTp(_Word._dimActive);
      final idlePast = makeTp(_Word._dim);
      final sung = makeTp(sungColor);
      tokenWidths.add(ink.width);
      shapes.add(
        _WordShape(
          text: token,
          em: fs,
          accent: accents[i],
          rtl: wRtl,
          ink: ink,
          idleActive: idleActive,
          idlePast: idlePast,
          sung: sung,
        ),
      );
    }

    final runs = <({bool rtl, bool joined, List<int> indices})>[];
    var i = 0;
    while (i < n) {
      final wRtl = wordRtl[i];
      if (wRtl == lineRtl) {
        if (i + 1 < n && joinPrev[i + 1] && wordRtl[i + 1] == wRtl && !newLines[i + 1]) {
          final group = <int>[i];
          var widthAcc = tokenWidths[i];
          var j = i + 1;
          while (j < n && joinPrev[j] && wordRtl[j] == wRtl && !newLines[j]) {
            final nextWidth = widthAcc + tokenWidths[j];
            if (maxW.isFinite && maxW > 0 && nextWidth > maxW * 0.96) break;
            group.add(j);
            widthAcc = nextWidth;
            j++;
          }
          runs.add((rtl: wRtl, joined: true, indices: group));
          i = j;
        } else {
          runs.add((rtl: wRtl, joined: false, indices: [i]));
          i++;
        }
      } else {
        final group = <int>[i];
        var widthAcc = tokenWidths[i];
        var j = i + 1;
        while (j < n && wordRtl[j] == wRtl && !newLines[j]) {
          final spacing = joinPrev[j] ? 0.0 : gapW;
          final nextWidth = widthAcc + spacing + tokenWidths[j];
          if (maxW.isFinite && maxW > 0 && nextWidth > maxW * 0.92) break;
          group.add(j);
          widthAcc = nextWidth;
          j++;
        }
        runs.add((rtl: wRtl, joined: false, indices: group));
        i = j;
      }
    }

    _layW = maxW;
    _layText = widget.text;
    _layLines = widget.maxLines;
    _layScaler = scaler;
    return _lay = _Layout(
      fs,
      tokens,
      s,
      e,
      accents,
      newLines,
      wordRtl,
      runs,
      shapes,
    );
  }

  static bool _sameWords(List<LyricWord>? a, List<LyricWord>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].text != b[i].text || a[i].start != b[i].start ||
          a[i].end != b[i].end || a[i].accent != b[i].accent ||
          a[i].newLine != b[i].newLine) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant _WordLine old) {
    super.didUpdateWidget(old);
    if (old.start != widget.start ||
        old.end != widget.end ||
        !_sameWords(old.words, widget.words) ||
        old.backing != widget.backing ||
        old.text != widget.text) {
      _lay?.dispose();
      _lay = null;
    }
    if (old.current && !widget.current && widget.past && !widget.plain) {
      _settle.value = 1;
      _settle.reverse();
    } else if (widget.current) {
      _settle.value = 0;
    }
  }

  @override
  void dispose() {
    _lay?.dispose();
    _lay = null;
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final lineRtl = _isRtl(widget.text);
    return LayoutBuilder(
      builder: (context, cons) {
        final lay = _layout(cons.maxWidth, scaler);
        Widget wrap(double? t, double settle) {
          final children = <Widget>[];
          final maxChildW =
              (!widget.singleRow && cons.maxWidth.isFinite && cons.maxWidth > 0)
              ? cons.maxWidth
              : double.infinity;
          Widget clampWidth(Widget child) {
            if (!maxChildW.isFinite) return child;
            return ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxChildW),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: widget.center
                    ? Alignment.center
                    : ((widget.right != lineRtl)
                          ? Alignment.centerRight
                          : Alignment.centerLeft),
                child: child,
              ),
            );
          }

          for (final run in lay.runs) {
            final firstIdx = run.indices.first;
            if (!widget.singleRow && firstIdx > 0 && lay.newLines[firstIdx]) {
              children.add(const SizedBox(width: double.infinity, height: 0));
            }
            if (run.indices.length == 1) {
              children.add(
                clampWidth(_buildWord(lay, firstIdx, t, reduce, settle)),
              );
            } else {
              children.add(
                clampWidth(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    textDirection: run.rtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var r = 0; r < run.indices.length; r++) ...[
                        if (r > 0 && !run.joined)
                          SizedBox(width: lay.fs * _kWordGap),
                        _buildWord(lay, run.indices[r], t, reduce, settle),
                      ],
                    ],
                  ),
                ),
              );
            }
          }
          if (widget.singleRow) {
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: lineRtl ? TextDirection.rtl : TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var k = 0; k < children.length; k++) ...[
                    if (k > 0) SizedBox(width: lay.fs * _kWordGap),
                    children[k],
                  ],
                ],
              ),
            );
          }
          return Wrap(
            textDirection: lineRtl ? TextDirection.rtl : TextDirection.ltr,
            verticalDirection: VerticalDirection.down,
            alignment: widget.center
                ? WrapAlignment.center
                : ((widget.right != lineRtl)
                      ? WrapAlignment.end
                      : WrapAlignment.start),
            spacing: lay.fs * _kWordGap,
            runSpacing: lay.fs * 0.04,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: children,
          );
        }

        if (widget.current && !widget.plain) {
          // Layout only on structural changes. The audio clock is the repaint
          // listenable of each shaped word, not a widget rebuild trigger.
          return wrap(null, 1);
        }
        if (widget.past && !widget.plain) {
          if (_settle.isDismissed) return wrap(null, 0);
          return AnimatedBuilder(
            animation: _settle,
            builder: (context, _) => wrap(null, _settle.value),
          );
        }
        return wrap(null, 1);
      },
    );
  }

  Widget _buildWord(_Layout lay, int i, double? t, bool reduce, double settle) {
    final start = lay.s[i];
    final end = lay.e[i];
    final duration = math.max(0.05, end - start);
    final accent = lay.accents[i];
    if (widget.current && !widget.plain) {
      final shape = lay.shapes[i];
      return Semantics(
        label: lay.tokens[i],
        child: SizedBox(
          width: shape.width,
          height: shape.height,
          child: CustomPaint(
            painter: _LiveKaraokePainter(
              clock: widget.clock, shape: shape, start: start, end: end,
              accent: accent, backing: widget.backing, reduce: reduce,
            ),
          ),
        ),
      );
    }

    final double raw;
    final double age;
    if (widget.plain) {
      raw = 2.0;
      age = duration;
    } else if (t == null) {
      raw = -1.0;
      age = 0.0;
    } else if (t < start) {
      raw = (t - start) / duration; // < 0
      age = 0.0;
    } else if (t >= end) {
      raw = 1.0 + (t - end) * 2.2;
      age = t - start;
    } else {
      age = t - start;
      raw = age / duration;
    }

    final hold = (widget.past && !widget.plain)
        ? Curves.easeOut.transform(settle.clamp(0.0, 1.0))
        : 0.0;

    // Leading-head glow + smoothly decaying tail across filled words so tests
    // and static semantics reflect glow intensity while CustomPaint renders Blur.
    var glow = 0.0;
    var tailGlow = 0.0;
    if (!widget.plain && !reduce) {
      if (widget.current && t != null) {
        final cp = raw.clamp(0.0, 1.0).toDouble();
        if (raw >= -0.05 && raw <= 1.05) {
          final entry = ((raw + 0.05) / 0.20).clamp(0.0, 1.0).toDouble();
          final frontCurve = math.sin(
            math.pi * ((raw + 0.05) / 1.10).clamp(0.0, 1.0),
          );
          glow = math.max(0.78 * entry * (0.45 + 0.55 * frontCurve), 0.50 * cp);
          tailGlow = (glow * 0.38).clamp(0.0, 1.0).toDouble();
        } else if (raw > 1.05) {
          final tailDist = raw - 1.05;
          glow = (0.58 * math.exp(-tailDist * 0.70)).clamp(0.0, 1.0).toDouble();
          tailGlow = (glow * 0.72).clamp(0.0, 1.0).toDouble();
        }
      } else if (widget.past) {
        glow = 0.14 * hold;
        tailGlow = glow * 0.6;
      }
    }

    return _Word(
      text: lay.tokens[i],
      fs: lay.fs,
      style: _style,
      shape: lay.shapes[i],
      p: raw.clamp(0.0, 1.0).toDouble(),
      age: age,
      duration: duration,
      accent: accent,
      rtl: lay.wordRtl[i],
      hold: hold,
      bright: widget.current && !widget.plain,
      past: widget.past && !widget.plain,
      plain: widget.plain,
      backing: widget.backing,
      reduce: reduce,
      glow: glow.clamp(0.0, 1.0).toDouble(),
      tailGlow: tailGlow.clamp(0.0, 1.0).toDouble(),
    );
  }
}

/// One word: dim base, exact-timed soft-edged horizontal highlight (capable of
/// pausing mid-letter), subtle vertical rise, and per-character wave/pop/scale
/// with a blurred glow halo underneath sharp letters for held syllables.
class _Word extends StatelessWidget {
  const _Word({
    required this.text,
    required this.fs,
    required this.style,
    required this.shape,
    required this.p,
    required this.age,
    required this.duration,
    required this.accent,
    this.glow = 0,
    this.tailGlow = 0,
    this.hold = 0,
    this.bright = false,
    this.past = false,
    this.plain = false,
    this.backing = false,
    this.reduce = false,
    this.rtl = false,
  });

  final String text;
  final double fs, p, age, duration, accent, glow, tailGlow, hold;
  final bool rtl, bright, past, plain, backing, reduce;
  final _WordShape shape;
  final TextStyle Function(double, Color, List<Shadow>?) style;

  static const _dim = Color(0x48FFFFFF); // white 28%
  static const _dimActive = Color(
    0x5CFFFFFF,
  ); // white 36% (unsung, active line)

  @override
  Widget build(BuildContext context) {
    final dir = rtl ? TextDirection.rtl : TextDirection.ltr;
    final dim = bright ? _dimActive : _dim;
    Widget t(Color c, {List<Shadow>? shadows}) =>
        lyricLabel(text, textDirection: dir, style: style(fs, c, shadows), backing: backing);

    final List<Shadow>? glowShadows;
    if (glow > 0.03) {
      final g = glow.clamp(0.0, 1.0);
      glowShadows = [
        Shadow(
          color: Colors.white.withValues(alpha: 0.08 * g),
          blurRadius: 2.0 + 2.0 * g,
        ),
        Shadow(
          color: Colors.white.withValues(alpha: 0.035 * g),
          blurRadius: 5.0 + 2.0 * g,
        ),
      ];
    } else {
      glowShadows = null;
    }

    if (plain || (!bright && (!past || hold <= 0.001))) {
      return t(
        plain ? Colors.white.withValues(alpha: backing ? 0.36 : 0.80) : dim,
        shadows: glowShadows,
      );
    }

    final Color litColor = past
        ? Color.lerp(
            dim,
            backing ? const Color(0xB3FFFFFF) : Colors.white,
            hold,
          )!
        : (backing ? const Color(0xB3FFFFFF) : Colors.white);

    final Color labelColor;
    if (past) {
      labelColor = hold > 0.001 ? Color.lerp(dim, Colors.white, hold)! : dim;
    } else if (p <= 0.0) {
      labelColor = dim;
    } else {
      labelColor = Colors.white;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Opacity(
          opacity: 0.0,
          alwaysIncludeSemantics: true,
          child: t(labelColor),
        ),
        Positioned.fill(
          child: CustomPaint(
            painter: _WordWavePainter(
              shape: shape,
              dimColor: dim,
              litColor: litColor,
              p: p,
              age: age,
              duration: duration,
              accent: reduce ? 0.0 : accent,
              cooldown: past ? hold : 1.0,
              rtl: rtl,
              reduce: reduce,
              bright: bright,
              past: past,
              glow: glow,
            ),
          ),
        ),
      ],
    );
  }
}

/// A clock-driven paint path: no setState, TextPainter layout, Wrap rebuild,
/// or AnimationController restart for word progress on audio frames.
class _LiveKaraokePainter extends CustomPainter {
  _LiveKaraokePainter({required this.clock, required this.shape,
    required this.start, required this.end, required this.accent,
    required this.backing, required this.reduce}) : super(repaint: clock);
  final ValueListenable<double> clock;
  final _WordShape shape;
  final double start, end, accent;
  final bool backing, reduce;

  @override
  void paint(Canvas canvas, Size size) {
    final duration = math.max(0.001, end - start);
    final age = clock.value - start;
    final progress = _unitClamp(age / duration);
    // The common cases use cached text directly, no compositing layer.
    if (progress <= 0) {
      shape.idleActive.paint(canvas, Offset.zero);
      return;
    }
    if (progress >= 1 && (reduce || age >= duration + 0.22)) {
      shape.sung.paint(canvas, Offset.zero);
      return;
    }
    _WordWavePainter(
      shape: shape, dimColor: _Word._dimActive,
      litColor: backing ? const Color(0xB3FFFFFF) : Colors.white,
      p: progress, age: math.max(0.0, age), duration: duration,
      accent: accent, cooldown: 1, rtl: shape.rtl, reduce: reduce,
      bright: true, past: false, glow: 0,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _LiveKaraokePainter old) =>
      old.clock != clock || old.shape != shape || old.start != start ||
      old.end != end || old.accent != accent || old.backing != backing ||
      old.reduce != reduce;
}

class _WordWavePainter extends CustomPainter {
  const _WordWavePainter({
    required this.shape,
    required this.dimColor,
    required this.litColor,
    required this.p,
    required this.age,
    required this.duration,
    required this.accent,
    required this.cooldown,
    required this.rtl,
    required this.reduce,
    required this.bright,
    required this.past,
    required this.glow,
  });

  final _WordShape shape;
  final Color dimColor;
  final Color litColor;
  final double p;
  final double age;
  final double duration;
  final double accent;
  final double cooldown;
  final bool rtl;
  final bool reduce;
  final bool bright;
  final bool past;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final em = shape.em;
    final progress = _unitClamp(p);
    final pad = em * 0.45;
    final area = Rect.fromLTWH(-pad, -pad,
        shape.width + 2 * pad, shape.height + 2 * pad);
    if (past) {
      if (cooldown <= 0.001) {
        shape.idlePast.paint(canvas, Offset.zero);
      } else {
        canvas.saveLayer(area, Paint());
        shape.ink.paint(canvas, Offset.zero);
        canvas.drawRect(area, Paint()..blendMode = BlendMode.srcIn..color = litColor);
        canvas.restore();
      }
      return;
    }
    if (progress <= 0) {
      (bright ? shape.idleActive : shape.idlePast).paint(canvas, Offset.zero);
      return;
    }
    // Held-word emphasis is a small, continuous envelope, not a glyph pop.
    final held = reduce ? 0.0 : accent * math.sin(math.pi * progress);
    final attack = _smoothUnit(age / 0.13);
    final release = 1 - _smoothUnit((age - duration) / 0.22);
    final rise = reduce ? 0.0 : (em * 0.027 * attack * release + em * 0.032 * held);
    if (progress >= 1 && (reduce || age >= duration + 0.22)) {
      shape.sung.paint(canvas, Offset.zero);
      return;
    }
    final feather = (shape.width * 0.18).clamp(3.0, 16.0).toDouble();
    final front = rtl
        ? _mixDouble(shape.width + feather, -feather, progress)
        : _mixDouble(-feather, shape.width + feather, progress);
    final from = Offset(front + (rtl ? feather : -feather) / 2, 0);
    final to = Offset(front + (rtl ? -feather : feather) / 2, 0);
    final shader = reduce || past
        ? ui.Gradient.linear(from, to, [litColor, dimColor])
        : ui.Gradient.linear(from, to,
            [litColor, const Color(0xC8FFEBCB), dimColor], const [0.0, .45, 1.0]);
    void glyphs() {
      canvas.save();
      final pivot = shape.width / 2;
      canvas.translate(pivot, -rise);
      canvas.scale(1 + (kKaraokeGlyphScalePeak - 1) * held);
      canvas.translate(-pivot, 0);
      shape.ink.paint(canvas, Offset.zero);
      canvas.restore();
    }
    // Optional local halo is limited to sustained notes. Never blur the main text.
    if (!reduce && bright && held > 0.12) {
      final blur = 2.0 + 2.0 * held;
      canvas.saveLayer(area, Paint()
        ..color = Colors.white.withValues(alpha: 0.11 * held)
        ..imageFilter = ImageFilter.blur(sigmaX: blur, sigmaY: blur));
      glyphs();
      canvas.restore();
    }
    canvas.saveLayer(area, Paint());
    glyphs();
    canvas.drawRect(area, Paint()..blendMode = BlendMode.srcIn..shader = shader);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WordWavePainter old) =>
      old.shape != shape ||
      old.p != p ||
      old.age != age ||
      old.duration != duration ||
      old.accent != accent ||
      old.cooldown != cooldown ||
      old.dimColor != dimColor ||
      old.litColor != litColor ||
      old.rtl != rtl ||
      old.reduce != reduce ||
      old.bright != bright ||
      old.past != past ||
      old.glow != glow;
}

