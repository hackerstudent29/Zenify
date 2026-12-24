part of '../lyrics_sheet.dart';

// Bind motion directly to a paint transform. Scroll updates can reposition
// a phrase without rebuilding it, laying out its text or restarting a wave.
// RenderTransform also keeps hit testing and semantics in visual coordinates.
class _LyricDrift extends SingleChildRenderObjectWidget {
  const _LyricDrift({
    required this.motion, required this.offset, required super.child,
  });
  final Listenable? motion;
  final double Function() offset;

  @override
  _RenderLyricDrift createRenderObject(BuildContext context) =>
      _RenderLyricDrift(motion, offset);

  @override
  void updateRenderObject(BuildContext context, _RenderLyricDrift renderObject) {
    renderObject.bind(motion, offset);
  }
}

class _RenderLyricDrift extends RenderTransform {
  _RenderLyricDrift(this._motion, this._offset)
      : super(transform: Matrix4.identity());

  Listenable? _motion;
  double Function() _offset;
  double _last = 0.0;

  void bind(Listenable? motion, double Function() offset) {
    if (attached && !identical(_motion, motion)) {
      _motion?.removeListener(_sync);
      motion?.addListener(_sync);
    }
    _motion = motion;
    _offset = offset;
    if (attached) _sync();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion?.addListener(_sync);
    _sync();
  }

  @override
  void detach() {
    _motion?.removeListener(_sync);
    super.detach();
  }

  void _sync() {
    final dy = _motion == null ? 0.0 : _offset();
    if (dy == _last) return;
    _last = dy;
    transform = Matrix4.translationValues(0, dy, 0);
  }
}

class _LineTile extends StatefulWidget {
  const _LineTile({required this.item, required this.index,
    required this.lang, required this.clock, required this.reveal,
    required this.followedByBacking, required this.synced,
    required this.current, required this.revealed, required this.past,
    required this.dist, required this.manual, required this.onTap,
    required this.onResize, this.seeking = false, this.collapsedBackingSpace = 0.0});
  final _Item item;
  final int index;
  final LyricsLang lang;
  final ValueListenable<double> clock;
  final Animation<double> reveal;
  final bool followedByBacking;
  final bool synced, current, revealed, past, manual, seeking;
  final int dist;
  final double collapsedBackingSpace;
  final VoidCallback onTap;
  final void Function(int index, double delta, RenderBox box) onResize;

  @override
  State<_LineTile> createState() => _LineTileState();
}

class _LineTileState extends State<_LineTile> {
  bool _pressed = false;
  Timer? _pressTimer;
  Widget? _cachedBuild;
  _Item? _cItem;
  LyricsLang? _cLang;
  bool? _cSynced, _cCurrent, _cRevealed, _cPast, _cManual, _cFollowed, _cPressed, _cReduce;
  int? _cDist;
  TextScaler? _cScaler;
  bool? _cNarrow;

  void _press(bool value) {
    _pressTimer?.cancel();
    if (mounted && _pressed != value) setState(() => _pressed = value);
  }

  void _release() {
    _pressTimer?.cancel();
    _pressTimer = Timer(const Duration(milliseconds: 100), () {
      if (mounted) _press(false);
    });
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final narrow = MediaQuery.sizeOf(context).width < 360;
    if (_cachedBuild != null &&
        identical(_cItem, widget.item) &&
        _cLang == widget.lang &&
        _cSynced == widget.synced &&
        _cCurrent == widget.current &&
        _cRevealed == widget.revealed &&
        _cPast == widget.past &&
        _cDist == widget.dist &&
        _cManual == widget.manual &&
        _cFollowed == widget.followedByBacking &&
        _cPressed == _pressed &&
        _cReduce == reduce &&
        _cScaler == scaler &&
        _cNarrow == narrow) {
      return _cachedBuild!;
    }
    // A seek can mark several muted rows completed in one frame. Their
    // new white ink must start at its dimmed opacity to avoid a white flash.
    final skipped = widget.seeking && widget.past && !widget.current &&
        _cPast == false;
    _cItem = widget.item;
    _cLang = widget.lang;
    _cSynced = widget.synced;
    _cCurrent = widget.current;
    _cRevealed = widget.revealed;
    _cPast = widget.past;
    _cDist = widget.dist;
    _cManual = widget.manual;
    _cFollowed = widget.followedByBacking;
    _cPressed = _pressed;
    _cReduce = reduce;
    _cScaler = scaler;
    _cNarrow = narrow;

    final item = widget.item;
    final index = widget.index;
    final lang = widget.lang;
    final clock = widget.clock;
    final synced = widget.synced;
    final current = widget.current;
    final revealed = widget.revealed;
    final past = widget.past;
    final followedByBacking = widget.followedByBacking;
    final onResize = widget.onResize;
    if (item.interlude) {
      // Same dot renderer, dimensions, open/close curves and timing.
      return _cachedBuild = _SizeProbe(onChange: (box, delta) => onResize(index, delta, box),
        child: _InterludeTile(clock: clock, item: item, shown: revealed, reduce: reduce));
    }
    final line = item.line!;
    final tr = (line.translation ?? '').trim();
    var main = line.text;
    var words = line.words;
    String? sub;
    if (lang == LyricsLang.english && tr.isNotEmpty) { main = tr; words = null; }
    if (lang == LyricsLang.both && tr.isNotEmpty) sub = _formatLyricCasing(tr);
    main = _formatLyricCasing(main);
    if (words != null && words.any((w) => w.newLine)) {
      final tokens = main.split(' ');
      if (tokens.length == words.length) {
        final buffer = StringBuffer();
        for (var i = 0; i < tokens.length; i++) {
          if (i > 0) buffer.write(words[i].newLine ? '\n' : ' ');
          buffer.write(tokens[i]);
        }
        main = buffer.toString();
      }
    }
    final center = item.center;
    final right = item.right && !center;
    final alignment = center ? Alignment.center : right ? Alignment.centerRight : Alignment.centerLeft;
    final textAlign = center ? TextAlign.center : right ? TextAlign.right : TextAlign.left;
    final dynamicBacking = synced && item.backing && item.collapsible;
    final visible = !dynamicBacking || revealed || current;
    // Apply depth only to row visibility. Browsing and control touches
    // never override the timing-driven ink of future or completed lyrics.
    final depth = _rowDepth(widget.dist, past);
    final double opacity;
    if (!synced || current) {
      opacity = 1.0;
    } else if (past) {
      // Even while browsing, sung lines do not become active-white again.
      opacity = .36 * depth;
    } else {
      opacity = visible ? depth : 0.0;
    }
    final blurSigma = (reduce || widget.manual || current || widget.dist.abs() <= 1)
        ? 0.0
        : ((widget.dist.abs() - 1) * 0.60).clamp(0.0, 1.85).toDouble();

    final rawContent = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _PhraseLine(text: main, words: words, start: item.start, end: item.end,
        clock: clock, current: current, completed: past,
        warmWave: synced && !item.backing && widget.dist >= 0 && widget.dist <= 2,
        plain: !synced, backing: item.backing,
        right: right, center: center),
      if (sub != null) Padding(padding: const EdgeInsets.only(top: 6), child: Align(
        alignment: alignment, child: lyricLabel(sub, textAlign: textAlign,
          textDirection: _isRtl(sub) ? TextDirection.rtl : TextDirection.ltr,
          style: _sfStyle(
            size: 15.5,
            weight: FontWeight.w500,
            height: _hasComplexScript(sub) ? 1.42 : 1.32,
            letterSpacing: _hasComplexScript(sub) ? 0 : .05,
            color: _kLyricInk.withValues(
              alpha: current ? .74 : (!synced ? .68 : (past ? .72 : .33)),
            ),
          )))),
    ]);

    // Visual focus can precede the vocal without advancing its fill.
    final focused = synced && !item.backing && !widget.manual &&
        (current || (widget.dist == 0 && !past));
    final focusScale = focused && !reduce ? 1.023 : 1.0;

    final content = AnimatedScale(
      scale: focusScale,
      alignment: alignment,
      duration: Duration(
        milliseconds: reduce ? 0 : (focused ? 470 : 300),
      ),
      curve: const Cubic(.50, .02, .32, 1.0),
      child: rawContent,
    );

    final interactive = synced && visible;
    // Fade the press tint during take-off. Keep the text on the same
    // transform as playback so it never rebounds against the glide.
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: interactive ? (_) => _press(true) : null,
      onTapUp: interactive ? (_) => _release() : null,
      onTapCancel: interactive ? () => _press(false) : null,
      onTap: interactive ? widget.onTap : null,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 16),
        child: AnimatedContainer(
          duration: Duration(milliseconds: reduce ? 0 : (_pressed ? 65 : 130)),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.fromLTRB(16, item.backing ? 0 : 4, 16,
            item.backing ? 10 : (followedByBacking ? 10 : 32)),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: _pressed && interactive ? .075 : 0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: AnimatedOpacity(
            opacity: visible ? opacity : 0.0,
            duration: Duration(milliseconds: reduce || skipped ? 0 : (current ? 130 : 280)),
            curve: Curves.easeOutCubic,
            child: blurSigma > 0.01
                ? ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                      tileMode: TileMode.decal,
                    ),
                    child: ExcludeSemantics(
                      excluding: !visible,
                      child: content,
                    ),
                  )
                : ExcludeSemantics(
                    excluding: !visible,
                    child: content,
                  ),
          ),
        ),
      ),
    );
    return _cachedBuild = dynamicBacking
        ? _SizeProbe(
            onChange: (box, delta) => onResize(index, delta, box),
            child: _SecondaryFluidRow(
              shown: visible,
              reduce: reduce,
              collapsedSpace: widget.collapsedBackingSpace,
              alignment: alignment,
              child: row,
            ),
          )
        : row;
  }
}

class _SecondaryFluidRow extends StatelessWidget {
  const _SecondaryFluidRow({
    required this.shown,
    required this.reduce,
    required this.collapsedSpace,
    required this.alignment,
    required this.child,
  });

  final bool shown, reduce;
  final double collapsedSpace;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: shown ? 1.0 : 0.0,
        end: shown ? 1.0 : 0.0,
      ),
      duration: Duration(milliseconds: reduce ? 0 : (shown ? 350 : 320)),
      curve: const Cubic(.25, .10, .25, 1.0),
      child: child,
      builder: (context, value, content) {
        final p = _unitClamp(value);
        return IgnorePointer(
          ignoring: !shown,
          child: ExcludeSemantics(
            excluding: !shown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: p,
                    child: Opacity(
                      opacity: _smoothUnit(p),
                      child: Transform.translate(
                        offset: Offset(0, reduce ? 0.0 : -5.0 * (1 - p)),
                        child: Transform.scale(
                          alignment: alignment,
                          scale: reduce ? 1.0 : .975 + .025 * p,
                          child: content,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: collapsedSpace * (1 - p)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InterludeTile extends StatefulWidget {
  const _InterludeTile({required this.clock, required this.item, required this.shown, required this.reduce});
  final ValueListenable<double> clock;
  final _Item item;
  final bool shown, reduce;
  @override
  State<_InterludeTile> createState() => _InterludeTileState();
}
class _InterludeTileState extends State<_InterludeTile> with SingleTickerProviderStateMixin {
  late final AnimationController _ctl = AnimationController(vsync: this,
    value: widget.shown ? 1 : 0, duration: const Duration(milliseconds: 620),
    reverseDuration: const Duration(milliseconds: 590));
  late final CurvedAnimation _curve = CurvedAnimation(parent: _ctl,
    curve: _openSpring, reverseCurve: const _TravelCurve().flipped);
  @override
  void didUpdateWidget(covariant _InterludeTile old) {
    super.didUpdateWidget(old);
    if (old.shown != widget.shown || old.reduce != widget.reduce) {
      if (widget.reduce) { _ctl.value = widget.shown ? 1 : 0; }
      else if (widget.shown) { _ctl.forward(); } else { _ctl.reverse(); }
    }
  }
  @override
  void dispose() { _curve.dispose(); _ctl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 360;
    return AnimatedBuilder(animation: _curve,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: narrow ? 28 : 32, vertical: 11),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: _Dots(clock: widget.clock, start: widget.item.start, end: widget.item.end),
      ),
    ),
    builder: (context, child) {
      final f = _unitClamp(_curve.value);
      if (f <= .001 && !widget.shown) return const SizedBox(height: 0);
      return ClipRect(child: Align(alignment: Alignment.topCenter, heightFactor: f,
        child: Opacity(opacity: f, child: child)));
    });
  }
}

class _SizeProbe extends SingleChildRenderObjectWidget {
  const _SizeProbe({required this.onChange, super.child});
  final void Function(RenderBox box, double delta) onChange;
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeProbe(onChange);
  @override
  void updateRenderObject(BuildContext context, covariant _RenderSizeProbe renderObject) { renderObject.onChange = onChange; }
}
class _RenderSizeProbe extends RenderProxyBox {
  _RenderSizeProbe(this.onChange);
  void Function(RenderBox box, double delta) onChange;
  double? _old;
  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    final o = _old;
    _old = h;
    if (o != null && (h - o).abs() > .01) onChange(this, h-o);
  }
}
