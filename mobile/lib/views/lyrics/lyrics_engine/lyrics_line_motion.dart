part of '../lyrics_sheet.dart';

// The native ScrollPosition owns motion. Rows no longer animate compensating
// transforms or change height during a gesture. Backing rows retain compact
// geometry, fading with their phrase rather than being clipped prematurely.
class _LineTile extends StatefulWidget {
  const _LineTile({super.key, required this.item, required this.index,
    required this.lang, required this.clock, required this.reveal,
    required this.followedByBacking, required this.synced,
    required this.current, required this.revealed, required this.past,
    required this.dist, required this.manual, required this.onTap,
    required this.onResize, this.collapsedBackingSpace = 0.0});
  final _Item item;
  final int index;
  final LyricsLang lang;
  final ValueListenable<double> clock;
  final Animation<double> reveal;
  final bool followedByBacking;
  final bool synced, current, revealed, past, manual;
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

  void _press(bool value) {
    _pressTimer?.cancel();
    if (mounted && _pressed != value) setState(() => _pressed = value);
  }

  void _release() {
    _pressTimer?.cancel();
    _pressTimer = Timer(const Duration(milliseconds: 160), () {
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
        _cScaler == scaler) {
      return _cachedBuild!;
    }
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

    final item = widget.item;
    final index = widget.index;
    final lang = widget.lang;
    final clock = widget.clock;
    final synced = widget.synced;
    final current = widget.current;
    final revealed = widget.revealed;
    final past = widget.past;
    final manual = widget.manual;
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
    // Apply depth to the actual row, not the colour-fill progress. Keep active
    // and simultaneous voices fully readable; manual browsing removes depth.
    final depth = _depthFor(widget.dist, current, manual, !synced, reduce).o;
    final double opacity;
    if (!synced || current) {
      opacity = 1.0;
    } else if (manual) {
      opacity = past ? .62 : .90;
    } else if (past) {
      // Finished non-active lines settle to the same 20% base opacity.
      opacity = .20;
    } else if (item.backing) {
      opacity = visible ? .85 * depth : 0.0;
    } else {
      opacity = 1.0;
    }

    final rawContent = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _PhraseLine(text: main, words: words, start: item.start, end: item.end,
        clock: clock, current: current, completed: past,
        warmWave: synced && !item.backing && widget.dist >= 0 && widget.dist <= 2,
        plain: !synced, backing: item.backing,
        right: right, center: center),
      if (sub != null) Padding(padding: const EdgeInsets.only(top: 4), child: Align(
        alignment: alignment, child: Text(sub, textAlign: textAlign,
          textDirection: _isRtl(sub) ? TextDirection.rtl : TextDirection.ltr,
          style: _sfStyle(
            size: 15,
            weight: FontWeight.w500,
            height: 1.24,
            letterSpacing: 0.15,
            color: Colors.white.withValues(alpha: current ? .76 : .48),
          )))),
    ]);

    final focusScale = synced && current && !item.backing && !reduce ? 1.025 : 1.0;

    final content = AnimatedScale(
      scale: focusScale,
      alignment: alignment,
      duration: Duration(
        milliseconds: reduce ? 0 : (current ? 340 : 420),
      ),
      curve: const Cubic(.20, .75, .25, 1.0),
      child: rawContent,
    );

    final interactive = synced && visible;
    // Restore the original soft rounded rectangle and press scale. Padding
    // totals remain unchanged so feedback never alters scroll geometry.
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: interactive ? (_) => _press(true) : null,
      onTapUp: interactive ? (_) => _release() : null,
      onTapCancel: interactive ? () => _press(false) : null,
      onTap: interactive ? widget.onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: AnimatedScale(
          scale: _pressed && !reduce ? .975 : 1.0,
          alignment: alignment,
          duration: Duration(milliseconds: reduce ? 0 : (_pressed ? 120 : 360)),
          curve: _pressed ? Curves.easeOutCubic : _popSpring,
          child: AnimatedContainer(
            duration: Duration(milliseconds: reduce ? 0 : (_pressed ? 90 : 320)),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.fromLTRB(16, item.backing ? 0 : 5, 16,
              item.backing ? 12 : (followedByBacking ? 8 : (sub != null ? 28 : 24))),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _pressed && interactive ? .14 : 0),
              borderRadius: BorderRadius.circular(18),
            ),
            child: AnimatedOpacity(
              opacity: dynamicBacking
                  ? (current ? 1.0 : .85)
                  : (visible ? opacity : 0.0),
              duration: Duration(milliseconds: reduce ? 0 : 280),
              curve: Curves.easeOutCubic,
              child: ExcludeSemantics(
                excluding: !visible,
                child: content,
              ),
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
    reverseDuration: const Duration(milliseconds: 520));
  late final CurvedAnimation _curve = CurvedAnimation(parent: _ctl,
    curve: _openSpring, reverseCurve: _closeSpring.flipped);
  @override
  void didUpdateWidget(covariant _InterludeTile old) {
    super.didUpdateWidget(old);
    if (old.shown != widget.shown) {
      if (widget.reduce) { _ctl.value = widget.shown ? 1 : 0; }
      else if (widget.shown) { _ctl.forward(); } else { _ctl.reverse(); }
    }
  }
  @override
  void dispose() { _curve.dispose(); _ctl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _curve,
    child: Padding(padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(child: _Dots(clock: widget.clock, start: widget.item.start, end: widget.item.end))),
    builder: (context, child) {
      final f = _unitClamp(_curve.value);
      if (f <= .001 && !widget.shown) return const SizedBox(height: 0);
      return ClipRect(child: Align(alignment: Alignment.topCenter, heightFactor: f,
        child: Opacity(opacity: f, child: child)));
    });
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
