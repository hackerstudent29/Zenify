part of 'home_screen.dart';

class _CatalogueArt extends StatelessWidget {
  const _CatalogueArt(this.id);
  final String id;

  @override
  Widget build(BuildContext context) {
    final img = Image.asset(
      'assets/images/home_$id.webp',
      fit: BoxFit.cover,
      cacheWidth: 360,
      gaplessPlayback: true,
    );
    if (!homeMotion.contains(id)) return img;
    return _VisibleMotion(
      seconds: 12,
      reverse: true,
      builder: (phase) => ClipRect(
        child: AnimatedBuilder(
          animation: phase,
          child: img,
          builder: (_, child) => Transform.scale(
            scale: 1 + .055 * Curves.easeInOutSine.transform(phase.value),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _LivingArt extends StatelessWidget {
  const _LivingArt(this.style);
  final String style;
  @override
  Widget build(BuildContext context) => _VisibleMotion(
    seconds: style == 'station' ? 14 : 12,
    builder: (phase) => CustomPaint(painter: _LivingPainter(style, phase)),
  );
}

/// A horizontal list can cache its neighbours even when the tab is active.
/// Keep those posters still until their own bounds enter the viewport.
class _VisibleMotion extends StatefulWidget {
  const _VisibleMotion({
    required this.seconds,
    required this.builder,
    this.reverse = false,
  });
  final int seconds;
  final bool reverse;
  final Widget Function(Animation<double>) builder;
  @override
  State<_VisibleMotion> createState() => _VisibleMotionState();
}

class _VisibleMotionState extends State<_VisibleMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _key = UniqueKey();
  late final AnimationController _phase = AnimationController(vsync: this);
  bool _visible = false;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SettingsState.instance.addListener(_sync);
  }

  @override
  void didUpdateWidget(_VisibleMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.seconds != oldWidget.seconds ||
        widget.reverse != oldWidget.reverse) {
      _phase.stop();
      _sync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync();

  void _sync() {
    if (!mounted) return;
    final active =
        _visible &&
        _enabled &&
        !SettingsState.instance.reduceMotion &&
        (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
            AppLifecycleState.resumed;
    if (active && !_phase.isAnimating) {
      _phase.repeat(
        reverse: widget.reverse,
        period: Duration(seconds: widget.seconds),
      );
    } else if (!active && _phase.isAnimating) {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    SettingsState.instance.removeListener(_sync);
    WidgetsBinding.instance.removeObserver(this);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
    key: _key,
    onVisibilityChanged: (info) {
      final visible = info.visibleFraction > 0;
      if (!mounted || _visible == visible) return;
      _visible = visible;
      _sync();
    },
    child: RepaintBoundary(child: widget.builder(_phase)),
  );
}

class _LivingPainter extends CustomPainter {
  _LivingPainter(this.style, this.phase) : super(repaint: phase);
  final Animation<double> phase;
  final String style;

  @override
  void paint(Canvas c, Size s) {
    final t = 2 * math.pi * phase.value;
    final w = s.width, h = s.height;
    final rect = Offset.zero & s;
    final p = Paint();
    if (style == 'station') {
      c.drawRect(
        rect,
        p
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(w * .82, h),
            [
              Color.lerp(
                const Color(0xffff3060),
                const Color(0xffffa339),
                .5 + .5 * math.cos(t),
              )!,
              const Color(0xfff5043d),
              const Color(0xffff5942),
            ],
            const [0, .52, 1],
          ),
      );
      final progress = (phase.value * 2) % 1;
      for (int i = 4; i >= 0; i--) {
        final a = (progress + i) / 5;
        final apex = w * (a * 1.42 - .14);
        if (apex <= 0) continue;
        final q = Path()
          ..moveTo(0, 0)
          ..lineTo(apex, h * .5)
          ..lineTo(0, h)
          ..close();
        final alpha = (math.sin(math.pi * a) * 1.45).clamp(0.0, 1.0);
        p.shader = ui.Gradient.linear(Offset.zero, Offset(w * .94, h * .68), [
          Color.lerp(
            const Color(0xffffb000),
            const Color(0xfff1286e),
            a,
          )!.withValues(alpha: alpha),
          Color.lerp(
            const Color(0xffff4023),
            const Color(0xffffa9cf),
            a,
          )!.withValues(alpha: alpha),
        ]);
        c.drawPath(q, p);
      }
      return;
    }
    if (style == 'relax') {
      c.drawColor(const Color(0xff24b0fe), BlendMode.srcOver);
      p
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .010
        ..color = const Color(0x9cffffff);
      for (int i = 0; i < 3; i++) {
        final a = t + i * .52;
        c.save();
        c.translate(
          w * (.5 + .027 * math.sin(a)),
          w * ([.216, .442, .742][i] + .007 * math.sin(a * 2)),
        );
        c.rotate(.10 * math.cos(a) / (i + 1));
        c.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: w * [.42, .65, .79][i],
            height: w * [.18, .27, .33][i],
          ),
          p,
        );
        c.restore();
      }
      return;
    }
    // Soft gradient ribbons with zero per-frame MaskFilter.blur cost.
    c.drawRect(
      rect,
      p
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(w * .28, h),
          const [
            Color(0xffff0029),
            Color(0xffff4973),
            Color(0xffffb5cc),
            Color(0xffff586b),
          ],
          const [0, .34, .68, 1],
        ),
    );
    p
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 5; i++) {
      final a = t + i * 1.45, y = h * (.08 + i * .176);
      final base = const [
        Color(0xffff98b2),
        Color(0xffff0026),
        Color(0xffff8da2),
        Color(0xffff4e79),
        Color(0xfffea3ac),
      ][i];
      final q = Path()
        ..moveTo(-w * .3, y + w * .18 * math.sin(a))
        ..cubicTo(
          w * .22,
          y - w * .65 * math.cos(a),
          w * .56,
          y + w * .62 * math.cos(a),
          w * 1.3,
          y - w * .3 * math.sin(a),
        );
      // Soft halo pass + crisp core pass instead of expensive GPU Gaussian blur.
      p
        ..strokeWidth = w * (.26 + .04 * math.sin(a))
        ..color = base.withValues(alpha: 0.32);
      c.drawPath(q, p);
      p
        ..strokeWidth = w * (.16 + .03 * math.sin(a))
        ..color = base.withValues(alpha: 0.78);
      c.drawPath(q, p);
    }
  }

  @override
  bool shouldRepaint(_LivingPainter old) =>
      old.style != style || old.phase != phase;
}

typedef _Portrait = ({String name, String image});

class _ArtistDiscs extends StatefulWidget {
  const _ArtistDiscs(this.people);
  final List<_Portrait> people;
  @override
  State<_ArtistDiscs> createState() => _ArtistDiscsState();
}

class _ArtistDiscsState extends State<_ArtistDiscs> {
  String _resolved = '';
  @override
  void didUpdateWidget(_ArtistDiscs old) {
    super.didUpdateWidget(old);
    if (old.people.first != widget.people.first) _resolved = '';
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.people;
    final lead = people.first;
    final key = ArtworkColorService.stableKey(
      lead.image.isEmpty
          ? (ArtistService.getCachedAvatar(lead.name) ?? _resolved)
          : lead.image,
    );
    final discs = LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final (i, a) in people.take(3).indexed)
              Positioned(
                left: w * [.071, .594, .313][i],
                top: w * [.049, .476, .663][i],
                width: w * [.598, .335, .295][i],
                height: w * [.598, .335, .295][i],
                child: _ArtistAvatarDynamic(
                  key: ValueKey(a.name),
                  artistName: a.name,
                  initialUrl: a.image,
                  onResolved: i != 0
                      ? null
                      : (url) {
                          if (mounted) setState(() => _resolved = url);
                        },
                ),
              ),
          ],
        );
      },
    );
    return ValueListenableBuilder<Color?>(
      valueListenable: ArtworkColorService.instance.listenableFor(
        key.isEmpty ? 'artist/${lead.name}' : key,
      ),
      child: discs,
      builder: (_, value, child) {
        final base =
            value ??
            HSVColor.fromAHSV(
              1,
              (lead.name.hashCode % 360).toDouble(),
              .49,
              .67,
            ).toColor();
        final tone = HSLColor.fromColor(base);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                tone.withLightness(.19).toColor(),
                tone.withLightness(.49).toColor(),
              ],
            ),
          ),
          child: child,
        );
      },
    );
  }
}

/// Lightweight frosted glass release artwork card: uses a tiny 96px
/// blurred reflection layer cached inside RepaintBoundary (34x fewer pixels
/// than 560px) so scrolling stays 60/120 FPS with authentic Apple Music glass.
class _ReleaseGlass extends StatelessWidget {
  const _ReleaseGlass(this.url);
  final String url;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (_, b) {
        final w = b.maxWidth;
        final art = _Img(url, radius: 0, cacheWidth: 360);
        final blurArt = _Img(url, radius: 0, cacheWidth: 96);
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              top: w * .65,
              child: ClipRect(
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: 14,
                    sigmaY: 14,
                    tileMode: ui.TileMode.clamp,
                  ),
                  child: blurArt,
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: w,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.white, Colors.transparent],
                  stops: [0, .84, 1],
                ).createShader(r),
                child: art,
              ),
            ),
            ValueListenableBuilder<Color?>(
              valueListenable: ArtworkColorService.instance.listenableFor(
                ArtworkColorService.stableKey(url),
              ),
              builder: (_, color, _) {
                final opacity = .34 + .40 * (color?.computeLuminance() ?? .28);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, .61, .81, 1],
                      colors: [
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: opacity * .83),
                        Colors.black.withValues(alpha: opacity),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    ),
  );
}
