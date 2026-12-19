part of '../lyrics_sheet.dart';

// One cached paragraph and one painter per visible lyric. No per-word widgets,
// no layout on audio ticks, no full-line blur. Original text shaping is retained.
class _PhraseWord {
  const _PhraseWord(this.start, this.end, this.accent, this.boxes, this.cells);
  final double start, end, accent;
  final List<TextBox> boxes;
  // Cached contiguous grapheme cells, in visual order.
  final List<Rect> cells;
}

class _PhraseLayout {
  _PhraseLayout({required this.text, required this.style, required this.width,
    required this.direction, required this.align, required this.scaler,
    required this.start, required this.end, required List<LyricWord>? timings,
    required this.backing}) {
    TextPainter make(Color c) => TextPainter(
      text: _buildMixedLyricSpan(
        text: text,
        baseStyle: style,
        color: c,
      ),
      textDirection: direction, textAlign: align, textScaler: scaler,
    )..layout(minWidth: width, maxWidth: width);
    final tone = backing ? _kBackingInk : _kLyricInk;
    idle = make(tone.withValues(alpha: backing ? _kBackingIdleAlpha : _kIdleAlpha));
    ready = make(tone.withValues(alpha: backing ? _kBackingReadyAlpha : _kReadyAlpha));
    ink = make(backing ? tone.withValues(alpha: .88) : Colors.white);
    plain = make(tone.withValues(alpha: backing ? .58 : .90));
    final metrics = ink.computeLineMetrics();
    var cursorY = 0.0;
    final rawRows = <(double top, double bottom)>[];
    for (final m in metrics) {
      rawRows.add((cursorY, cursorY + m.height));
      cursorY += m.height;
    }
    rowBounds = [
      for (var i = 0; i < rawRows.length; i++)
        (
          i == 0
              ? rawRows[i].$1 - 12.0
              : (rawRows[i - 1].$2 + rawRows[i].$1) * 0.5,
          i + 1 == rawRows.length
              ? rawRows[i].$2 + 12.0
              : (rawRows[i].$2 + rawRows[i + 1].$1) * 0.5,
        ),
    ];
    final mapped = <({int a, int b, LyricWord w})>[];
    var cursor = 0;
    final lower = text.toLowerCase();
    final separators = RegExp(r"^[\s.,!?;:…'’\x22“”()\[\]{}–—-]*$");
    for (final w in timings ?? const <LyricWord>[]) {
      final token = w.text.replaceAll(_tagRe, '').replaceAll(RegExp(r'[()\[\]{}]'), '').trim();
      if (token.isEmpty) continue;
      final a = lower.indexOf(token.toLowerCase(), cursor);
      if (a < 0 || !separators.hasMatch(text.substring(cursor, a))) {
        mapped.clear(); break;
      }
      final b = a + token.length;
      if (b > text.length) { mapped.clear(); break; }
      mapped.add((a: a, b: b, w: w));
      cursor = b;
    }
    // Do not invent syllable timings when a complete usable mapping exists.
    final valid = mapped.isNotEmpty &&
        (mapped.first.w.start.inMicroseconds / 1e6 - start).abs() <= 3 &&
        separators.hasMatch(text.substring(cursor)) &&
        separators.hasMatch(text.substring(0, mapped.first.a));
    if (valid) {
      for (var i = 0; i < mapped.length; i++) {
        final m = mapped[i];
        final a = m.w.start.inMicroseconds / 1e6;
        final rawEnd = m.w.end.inMicroseconds / 1e6;
        // Guarantee a minimum visible sweep (85ms) even on zero-duration or ultra-short tokens.
        final minSweep = rawEnd <= a ? 0.16 : 0.085;
        final b = math.max(a + minSweep, rawEnd);
        // Include punctuation omitted by the timing provider, but not spaces.
        final next = i + 1 < mapped.length ? mapped[i + 1].a : text.length;
        var endOffset = m.b;
        while (endOffset < next && !RegExp(r'\s').hasMatch(text[endOffset])) {
          endOffset++;
        }
        _add(i == 0 ? 0 : m.a, endOffset, a, b, m.w.resolveAccent(explicitWordTiming: true,
          wordCount: mapped.length, isLastWord: i == mapped.length - 1));
      }
    } else {
      final tokens = RegExp(r'\S+').allMatches(text).toList();
      // Line-only fallback: final held word gets a slightly larger share.
      // Exact karaoke still requires provider word/syllable timestamps.
      final weights = [for (var i = 0; i < tokens.length; i++)
        math.max(1.0, tokens[i].group(0)!.characters.length.toDouble()) *
          (i == tokens.length - 1 ? 1.32 : 1.0)];
      final total = weights.fold<double>(0, (a, b) => a + b);
      final span = math.max(.05, end - start);
      var elapsed = 0.0;
      for (var i = 0; i < tokens.length; i++) {
        final a = start + span * elapsed / total;
        elapsed += weights[i];
        final b = start + span * elapsed / total;
        // Estimated word timings should not trigger waves.
        const double accent = 0.0;
        _add(tokens[i].start, tokens[i].end, a, b, accent);
      }
    }
  }
  final String text;
  final TextStyle style;
  final double width, start, end;
  final TextDirection direction;
  final TextAlign align;
  final TextScaler scaler;
  final bool backing;
  late final TextPainter idle, ready, ink, plain;
  late final List<(double top, double bottom)> rowBounds;
  final _WaveCache waveCache = _WaveCache();
  final List<_PhraseWord> words = [];
  double get height => idle.height;

  void _add(int a, int b, double start, double end, double accent) {
    final boxes = ink.getBoxesForSelection(TextSelection(baseOffset: a, extentOffset: b));
    if (boxes.isEmpty) return;
    final cells = <Rect>[];
    // Reuse the paragraph's shaped glyphs rather than laying out letters
    // individually. Complex scripts and ligatures keep their whole-word shape.
    if (accent >= .18 && boxes.length == 1 &&
        RegExp(r"^[A-Za-z0-9’\x27-]+[,.!?]?$" ).hasMatch(text.substring(a, b))) {
      final rects = <Rect>[];
      var offset = a;
      for (final cluster in text.substring(a, b).characters) {
        final next = offset + cluster.length;
        final selected = ink.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: next));
        if (selected.length != 1 || selected.first.toRect().width <= 0) {
          rects.clear(); break;
        }
        final r = selected.first.toRect();
        if (rects.isNotEmpty && r.left < rects.last.right - .3) {
          rects.clear(); break;
        }
        rects.add(r);
        offset = next;
      }
      if (rects.length >= 2) {
        final whole = boxes.first.toRect().inflate(.35);
        for (var i = 0; i < rects.length; i++) {
          final left = i == 0 ? whole.left :
              (rects[i - 1].right + rects[i].left) / 2;
          final right = i == rects.length - 1 ? whole.right :
              (rects[i].right + rects[i + 1].left) / 2;
          cells.add(Rect.fromLTRB(left, whole.top, right, whole.bottom));
        }
      }
    }
    words.add(_PhraseWord(start, end, accent, boxes, cells));
  }
  void dispose() {
    waveCache.dispose();
    idle.dispose();
    ready.dispose();
    ink.dispose();
    plain.dispose();
  }
}

class _PhraseLine extends StatefulWidget {
  const _PhraseLine({required this.text, required this.words, required this.start,
    required this.end, required this.clock, required this.current,
    this.completed = false, this.warmWave = false,
    required this.plain, required this.backing, required this.right,
    required this.center});
  final String text;
  final List<LyricWord>? words;
  final double start, end;
  final ValueListenable<double> clock;
  final bool current, completed, warmWave, plain, backing, right, center;
  @override
  State<_PhraseLine> createState() => _PhraseLineState();
}

class _PhraseLineState extends State<_PhraseLine> {
  _PhraseLayout? _layout;
  double? _lastAvailable;

  static bool _hasOrphanedWordTail(TextPainter tp, String text) {
    final metrics = tp.computeLineMetrics();
    if (metrics.length < 2) return false;
    var y = 0.0;
    for (var li = 0; li < metrics.length; li++) {
      final lineH = metrics[li].height;
      if (li > 0) {
        final pos = tp.getPositionForOffset(Offset(0, y + lineH * 0.5));
        final off = pos.offset.clamp(0, text.length);
        if (off > 0 &&
            off < text.length &&
            !RegExp(r'\s').hasMatch(text[off - 1]) &&
            !RegExp(r'\s').hasMatch(text[off])) {
          var end = off;
          while (end < text.length && !RegExp(r'\s').hasMatch(text[end])) {
            end++;
          }
          if (text.substring(off, end).characters.length < 3) {
            return true;
          }
        }
      }
      y += lineH;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant _PhraseLine old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.start != widget.start || old.end != widget.end ||
        old.backing != widget.backing || old.center != widget.center || old.right != widget.right ||
        !_WordLineState._sameWords(old.words, widget.words)) {
      _layout?.dispose(); _layout = null;
      _lastAvailable = null;
    }
  }
  @override
  void dispose() { _layout?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final dir = _isRtl(widget.text) ? TextDirection.rtl : TextDirection.ltr;
    final align = widget.center ? TextAlign.center : widget.right ? TextAlign.right : TextAlign.left;
    return LayoutBuilder(builder: (context, constraints) {
      final available = constraints.maxWidth;
      // Let Indic/RTL lyrics occupy the reading column; reserve a small
      // trailing margin for Latin text without forcing unnecessary wrapping.
      final baseWidth = available * (widget.backing || _hasComplexScript(widget.text) || scaler.scale(1) > 1.25 ? 1.0 : .94);
      final cached = _layout;
      if (cached == null || _lastAvailable != available || cached.scaler != scaler) {
        cached?.dispose();
        _lastAvailable = available;
        final indic = _hasIndicScript(widget.text);
        final fs = widget.backing
            ? (indic ? _kIndicBackingFontSize : kBracketedLyricFontSize)
            : (indic ? _kIndicMainFontSize : _kPhraseMainFontSize);
        final complex = _hasComplexScript(widget.text);
        final lineH = complex ? (widget.backing ? 1.40 : 1.46) : (widget.backing ? 1.24 : 1.32);
        final baseLS = complex ? 0.0 : -.35;

        _PhraseLayout buildLay(double w, double fontSize, double ls) =>
            _PhraseLayout(
              text: widget.text,
              width: w,
              direction: dir,
              align: align,
              scaler: scaler,
              start: widget.start,
              end: widget.end,
              timings: widget.words,
              backing: widget.backing,
              style: _sfStyle(
                size: fontSize,
                color: Colors.white,
                weight: (widget.backing || indic) ? FontWeight.w700 : _kLyricWeight,
                height: lineH,
                letterSpacing: ls,
              ),
            );

        var candidate = buildLay(baseWidth, fs, baseLS);
        if (_hasOrphanedWordTail(candidate.idle, widget.text)) {
          if (baseWidth < available) {
            candidate.dispose();
            candidate = buildLay(available, fs, baseLS);
          }
          if (_hasOrphanedWordTail(candidate.idle, widget.text)) {
            candidate.dispose();
            candidate = buildLay(
              available,
              fs - 1.5,
              complex ? 0.0 : -.65,
            );
          }
        }
        _layout = candidate;
      }
      final lay = _layout!;
      if (!reduce &&
          !widget.plain &&
          !widget.backing &&
          (widget.current || widget.warmWave)) {
        lay.waveCache.prepare(
          lay.ink,
          lay.words,
          MediaQuery.devicePixelRatioOf(context),
        );
      } else {
        lay.waveCache.release();
      }
      return Align(alignment: widget.center ? Alignment.center : widget.right ? Alignment.centerRight : Alignment.centerLeft,
        child: Semantics(label: widget.text, child: RepaintBoundary(child: SizedBox(
          width: lay.width, height: lay.height + 12,
          child: CustomPaint(painter: _PhrasePainter(lay, widget.clock,
            active: widget.current, completed: widget.completed, plain: widget.plain, reduce: reduce)),
        ))));
    });
  }
}

class _PhrasePainter extends CustomPainter {
  _PhrasePainter(this.layout, this.clock, {required this.active, this.completed = false,
    required this.plain, required this.reduce})
      : super(
          repaint: active && !plain
              ? Listenable.merge([clock, layout.waveCache])
              : null,
        );
  final _PhraseLayout layout;
  final ValueListenable<double> clock;
  final bool active, completed, plain, reduce;

  Rect _wide(Rect r) {
    final cy = r.center.dy;
    var top = r.top - 4.0;
    var bottom = r.bottom + 4.0;
    for (final row in layout.rowBounds) {
      if (cy >= row.$1 && cy <= row.$2) {
        top = row.$1;
        bottom = row.$2;
        break;
      }
    }
    return Rect.fromLTRB(r.left - 1.5, top, r.right + 1.5, bottom);
  }
  // Ordinary words transition inside the shaped ink. Only a sustained
  // note whose mesh is unavailable (e.g. a wrapped word) needs a halo here.
  static final _haloFilter = ImageFilter.blur(
    sigmaX: _haloSigma, sigmaY: _haloSigma, tileMode: TileMode.decal,
  );

  void _heldLight(Canvas canvas, Rect rect, double front, bool rtl,
      double width, double feather, double gain) {
    final sign = rtl ? -1.0 : 1.0;
    final peak = front - sign * feather * .5;
    final start = peak - sign * _lightTrail(width);
    final end = peak + sign * feather * .75;
    final source = rect.intersect(Rect.fromLTRB(
      math.min(start, end), rect.top, math.max(start, end), rect.bottom,
    ));
    if (source.isEmpty) return;
    final bounds = source.inflate(_haloSigma * 3);
    canvas.save();
    canvas.clipRect(bounds);
    canvas.saveLayer(bounds, Paint()..imageFilter = _haloFilter);
    canvas.clipRect(source);
    layout.ink.paint(canvas, Offset.zero);
    canvas.drawRect(source, Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = ui.Gradient.linear(
        Offset(start, 0), Offset(end, 0),
        [Colors.transparent, Colors.white.withValues(alpha: gain), Colors.transparent],
        [0.0, (peak - start) / (end - start), 1.0],
      ),
    );
    canvas.restore();
    canvas.restore();
  }

  void _partial(Canvas canvas, _PhraseWord word, double p) {
    final total = word.boxes.fold<double>(0, (v, b) => v + b.toRect().width);
    var remaining = p * total;
    for (final box in word.boxes) {
      final r = box.toRect();
      final w = r.width;
      if (w <= 0) continue;
      final q = _unitClamp(remaining / w);
      remaining -= w;
      if (q <= 0) continue;
      final rect = _wide(r);
      if (q < 1.0) {
        final rtl = box.direction == TextDirection.rtl;
        final feather = _fillFeather(w);
        final travel = -feather * .5 + q * (w + feather);
        final front = rtl ? r.right - travel : r.left + travel;
        if (!reduce && !layout.backing && word.accent >= .18) {
          final gain = _lightGain(q, word.accent);
          if (gain > .001) {
            _heldLight(canvas, rect, front, rtl, w, feather, gain);
          }
        }
        canvas.save();
        canvas.clipRect(rect);
        canvas.saveLayer(rect, Paint());
        layout.ink.paint(canvas, Offset.zero);
        canvas.drawRect(rect, Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(front + (rtl ? feather : -feather) * .5, 0),
            Offset(front + (rtl ? -feather : feather) * .5, 0),
            const [Colors.white, Colors.transparent],
          ),
        );
        canvas.restore();
        canvas.restore();
      } else {
        canvas.save();
        canvas.clipRect(rect);
        layout.ink.paint(canvas, Offset.zero);
        canvas.restore();
      }
    }
  }

  // Restrained Zenify normal word elevation.
  static const double _normalLiftPx = 1.65;
  static const double _normalLead = .080;
  static const double _normalRise = .280;
  static const double _normalEdgeDelay = .055;

  ({double leading, double trailing}) _normalMotion(
    double age,
  ) {
    // Begins before karaoke illumination.
    final leading = _smoothUnit(
      (age + _normalLead) / _normalRise,
    );

    // The opposite edge follows slightly later,
    // creating a gentle bending effect.
    final trailing = _smoothUnit(
      (age + _normalLead - _normalEdgeDelay) /
          _normalRise,
    );

    return (
      leading: leading,
      trailing: trailing,
    );
  }

  void _paintLiftedNormal(
    Canvas canvas,
    _PhraseWord word,
    double progress,
    double age,
  ) {
    if (word.boxes.isEmpty) return;

    final motion = _normalMotion(age);

    final leadingLift =
        _normalLiftPx * motion.leading;

    final trailingLift =
        _normalLiftPx * motion.trailing;

    final averageLift =
        (leadingLift + trailingLift) / 2;

    final clip = Path();

    for (final box in word.boxes) {
      clip.addRect(_wide(box.toRect()));
    }

    canvas.save();

    // Persistent elevation. No downward return.
    canvas.translate(0, -averageLift);

    // Apply a small continuous deformation across
    // the word without separating individual letters.
    if (word.boxes.length == 1 &&
        !_hasComplexScript(layout.text)) {
      final box = word.boxes.first;
      final r = box.toRect();

      if (r.width > 0) {
        final rtl =
            box.direction == TextDirection.rtl;

        final leftLift =
            rtl ? trailingLift : leadingLift;

        final rightLift =
            rtl ? leadingLift : trailingLift;

        final shear =
            ((leftLift - rightLift) / r.width)
                .clamp(-.035, .035)
                .toDouble();

        canvas.translate(r.center.dx, 0);

        final matrix = Matrix4.identity()
          ..setEntry(1, 0, shear);

        canvas.transform(matrix.storage);

        canvas.translate(-r.center.dx, 0);
      }
    }

    canvas.save();
    canvas.clipPath(clip);
    if (progress >= 1.0) {
      layout.ink.paint(canvas, Offset.zero);
    } else {
      layout.ready.paint(canvas, Offset.zero);
    }
    canvas.restore();
    if (progress > 0.0 && progress < 1.0) {
      _partial(canvas, word, progress);
    }
    canvas.restore();
  }

  // A single broad travelling crest, synchronised to the held note.
  // Adjacent graphemes share the same continuous motion field; no independent
  // bounce controllers, repeated oscillation, or per-letter text layout.
  static const double _waveRelease = .42;

  void _wave(
    Canvas canvas,
    _PhraseWord word,
    double p,
    double age,
    double span,
  ) {
    final cache = layout.waveCache;
    final texture = cache.textures[word];

    // If preparation missed the start of the note, use a stable normal-word
    // fill for this entire visit. Never switch geometry halfway through a word.
    if (texture == null) cache.skipped.add(word);
    if (texture == null || cache.skipped.contains(word)) {
      _paintLiftedNormal(canvas, word, _unitClamp(p), age);
      return;
    }
    _drawWaveMesh(
      canvas,
      texture,
      word,
      p,
      age,
      span,
      _waveRelease,
      _normalLiftPx,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(0, 6);
    _paintContent(canvas, size);
    canvas.restore();
  }

  void _paintContent(Canvas canvas, Size size) {
    if (plain) {
      layout.plain.paint(canvas, Offset.zero);
      return;
    }

    // Future lyrics remain unfilled.
    // Completed lyrics retain their filled state.
    // Check the clock even if an old active/completed widget is still
    // mounted during a seek. Never paint bright ink before the line starts.
    if (clock.value < layout.start || (!active && !completed)) {
      layout.idle.paint(canvas, Offset.zero);
      return;
    }

    // Preserve the completed word geometry, including
    // the retained baseline elevation from our last update.
    final t = completed && !active
        ? layout.words.fold<double>(
            layout.end,
            (latest, word) => math.max(latest, word.end),
          ) + 1.0
        : clock.value;

    final completedPath = Path();
    final settledLifted = Path();

    var hasCompleted = false;
    var hasSettledLifted = false;
    var hasHoles = false;

    final animated = <
      ({
        _PhraseWord w,
        double p,
        double age,
        double span,
        bool wave,
        bool lift,
      })
    >[];

    final base = Path()
      ..fillType = PathFillType.evenOdd;

    base.addRect(
      Rect.fromLTWH(
        -2,
        -14,
        size.width + 4,
        size.height + 28,
      ),
    );

    for (final w in layout.words) {
      final span = math.max(.001, w.end - w.start);
      final age = t - w.start;
      if (age < 0) layout.waveCache.skipped.remove(w);

      final p = _unitClamp(age / span);

      // Preserve the existing sustained-word wave.
      final specialWave =
          !reduce &&
          !layout.backing &&
          w.accent >= .18 &&
          w.boxes.length == 1;

      final wave =
          specialWave &&
          age >= 0 &&
          age < span + _waveRelease;

      // Normal words begin lifting BEFORE filling, and sustained words hand
      // off to the same retained normal-word baseline after wave release.
      final normalLift =
          !reduce &&
          !layout.backing &&
          (!specialWave || age >= span + _waveRelease) &&
          age >= -_normalLead;

      if (wave) {
        hasHoles = true;

        for (final box in w.boxes) {
          base.addRect(_wide(box.toRect()));
        }

        animated.add((
          w: w,
          p: p,
          age: age,
          span: span,
          wave: true,
          lift: false,
        ));

        continue;
      }

      if (specialWave && age >= span + _waveRelease) {
        // Keep completed sustained words lifted at the same height without dropping down.
        hasHoles = true;
        hasSettledLifted = true;
        for (final box in w.boxes) {
          final rect = _wide(box.toRect());
          base.addRect(rect);
          settledLifted.addRect(rect);
        }
        continue;
      }

      if (normalLift) {
        hasHoles = true;

        for (final box in w.boxes) {
          base.addRect(_wide(box.toRect()));
        }

        final motion = _normalMotion(age);

        final settled =
            motion.leading >= .999 &&
            motion.trailing >= .999 &&
            p >= 1.0;

        if (settled) {
          // Batch completed elevated words together.
          // Avoid unnecessary individual rendering.
          hasSettledLifted = true;

          for (final box in w.boxes) {
            settledLifted.addRect(
              _wide(box.toRect()),
            );
          }
        } else {
          animated.add((
            w: w,
            p: p,
            age: age,
            span: span,
            wave: false,
            lift: true,
          ));
        }

        continue;
      }

      if (age <= 0) continue;

      if (p >= 1.0) {
        hasCompleted = true;

        for (final box in w.boxes) {
          completedPath.addRect(
            _wide(box.toRect()),
          );
        }
      } else {
        animated.add((
          w: w,
          p: p,
          age: age,
          span: span,
          wave: false,
          lift: false,
        ));
      }
    }

    // Draw the remaining unfilled text.
    if (hasHoles) {
      canvas.save();
      canvas.clipPath(base);
      layout.ready.paint(canvas, Offset.zero);
      canvas.restore();
    } else {
      layout.ready.paint(canvas, Offset.zero);
    }

    // Completed words without normal lift.
    if (hasCompleted) {
      canvas.save();
      canvas.clipPath(completedPath);
      layout.ink.paint(canvas, Offset.zero);
      canvas.restore();
    }

    // Completed normal words remain elevated.
    if (hasSettledLifted) {
      canvas.save();

      canvas.translate(0, -_normalLiftPx);

      canvas.clipPath(settledLifted);

      layout.ink.paint(canvas, Offset.zero);

      canvas.restore();
    }

    // Render only words that are currently animating.
    for (final x in animated) {
      if (x.wave) {
        _wave(
          canvas,
          x.w,
          x.p,
          x.age,
          x.span,
        );
      } else if (x.lift) {
        _paintLiftedNormal(
          canvas,
          x.w,
          x.p,
          x.age,
        );
      } else {
        _partial(canvas, x.w, x.p);
      }
    }
  }
  @override
  bool shouldRepaint(covariant _PhrasePainter old) => old.layout != layout ||
    old.clock != clock || old.active != active || old.completed != completed ||
    old.plain != plain || old.reduce != reduce;
}
