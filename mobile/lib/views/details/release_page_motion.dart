import 'dart:ui' as ui;
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../design_system/widgets/apple_glass.dart';
import 'package:flutter/material.dart';
import '../../design_system/widgets/zen_cached_artwork.dart';
import '../player/artmesh_background.dart';
import '../player/bleed_artwork.dart';

/// Shared artist/release geometry, normalized to the 360-unit reference.
double releaseUnit(BuildContext context, double value) =>
    value *
    (MediaQuery.sizeOf(context).width / 360).clamp(.85, 1.25).toDouble();

double releaseTextRoom(BuildContext context, double size, int lines) =>
    MediaQuery.textScalerOf(context).scale(releaseUnit(context, size)) *
    1.25 *
    lines;

double releaseShelfHeight(
  BuildContext context,
  double imageHeight, {
  bool people = false,
}) =>
    imageHeight +
    (people
        ? releaseTextRoom(context, 12, 2)
        : releaseTextRoom(context, 12.5, 1) +
              releaseTextRoom(context, 11.5, 1)) +
    releaseUnit(context, 18);

class ReleaseSnapPhysics extends ScrollPhysics {
  const ReleaseSnapPhysics({super.parent, required this.itemExtent});
  final double itemExtent;

  @override
  ReleaseSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      ReleaseSnapPhysics(parent: buildParent(ancestor), itemExtent: itemExtent);

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 120,
    ratio: 1.05,
  );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final page = position.pixels / itemExtent;
    final tol = toleranceFor(position).velocity;
    final t = velocity < -tol
        ? page.floorToDouble()
        : velocity > tol
        ? page.ceilToDouble()
        : page.roundToDouble();
    final target = (t * itemExtent)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((target - position.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Artwork palette uses actual decoded pixels, not category names or mixed RGB.
/// Cache successful results and share in-flight work across pages.
class ReleaseArtworkPalette {
  static final _cache = <String, Color>{};
  static final _pending = <String, Future<Color?>>{};

  static Future<Color?> load(String url, {String? videoId, bool wide = false}) {
    final key = '$url|$videoId|$wide';
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    return _pending.putIfAbsent(
      key,
      () => Future<Color?>(() async {
        try {
          final candidates = ZenCachedArtwork.buildCandidates(
            url,
            fallbackVideoId: videoId,
            targetSize: 128,
            isBanner: wide,
          );
          for (final candidate in candidates.take(4)) {
            Color? color;
            try {
              color = await _sample(candidate);
            } catch (_) {}
            if (color != null) {
              if (_cache.length >= 96) _cache.remove(_cache.keys.first);
              _cache[key] = color;
              return color;
            }
          }
          return null;
        } finally {
          _pending.remove(key);
        }
      }),
    );
  }

  static Future<Color?> _sample(String url) async {
    final ImageProvider provider =
        url.startsWith('/') || url.startsWith('file://')
        ? FileImage(File(url.replaceFirst('file://', '')))
        : CachedNetworkImageProvider(url);
    final stream = ResizeImage(
      provider,
      width: 32,
      height: 32,
    ).resolve(ImageConfiguration.empty);
    final done = Completer<ui.Image?>();
    final listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(info.image.clone());
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete(null);
      },
    );
    ui.Image? image;
    try {
      stream.addListener(listener);
      image = await done.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => null,
      );
      if (image == null) return null;
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) return null;
      final weight = List<double>.filled(24, 0);
      final sat = List<double>.filled(24, 0);
      final light = List<double>.filled(24, 0);
      final sinHue = List<double>.filled(24, 0);
      final cosHue = List<double>.filled(24, 0);
      double neutral = 0, neutralWeight = 0, chromaWeight = 0;
      for (int i = 0; i < bytes.lengthInBytes; i += 4) {
        if (bytes.getUint8(i + 3) < 160) continue;
        final h = HSLColor.fromColor(
          Color.fromARGB(
            255,
            bytes.getUint8(i),
            bytes.getUint8(i + 1),
            bytes.getUint8(i + 2),
          ),
        );
        final l = h.lightness;
        if (l < .035 || l > .96) continue;
        neutral += l;
        neutralWeight++;
        if (h.saturation < .14) continue;
        // Keep deep reds and other dark chromatic backgrounds. Ignore
        // white titles and neutral clothing instead of averaging into mud.
        final w =
            math.pow(h.saturation, 1.6).toDouble() *
            (l < .12 || l > .83 ? .40 : 1.0);
        final k = (h.hue / 15).floor() % 24;
        final rad = h.hue * math.pi / 180;
        weight[k] += w;
        sat[k] += h.saturation * w;
        light[k] += l * w;
        sinHue[k] += math.sin(rad) * w;
        cosHue[k] += math.cos(rad) * w;
        chromaWeight += w;
      }
      if (neutralWeight == 0) return const Color(0xFF171719);
      if (chromaWeight / neutralWeight < .055) {
        final l = (neutral / neutralWeight * .52).clamp(.09, .23).toDouble();
        return HSLColor.fromAHSL(1, 0, 0, l).toColor();
      }
      int best = 0;
      double bestScore = -1;
      for (int k = 0; k < 24; k++) {
        final score =
            weight[(k + 23) % 24] + weight[k] * 2 + weight[(k + 1) % 24];
        if (score > bestScore) {
          best = k;
          bestScore = score;
        }
      }
      final bins = [(best + 23) % 24, best, (best + 1) % 24];
      double total = 0, ss = 0, ll = 0, x = 0, y = 0;
      for (final k in bins) {
        total += weight[k];
        ss += sat[k];
        ll += light[k];
        x += cosHue[k];
        y += sinHue[k];
      }
      if (total == 0) return null;
      final hue = (math.atan2(y, x) * 180 / math.pi + 360) % 360;
      return HSLColor.fromAHSL(
        1,
        hue,
        (ss / total * 1.12).clamp(0.0, .97).toDouble(),
        (ll / total * .54).clamp(.115, .28).toDouble(),
      ).toColor();
    } catch (_) {
      return null;
    } finally {
      stream.removeListener(listener);
      image?.dispose();
    }
  }

  static Color categoryBody(Color color) {
    final h = HSLColor.fromColor(color);
    return h
        .withLightness((h.lightness * .72).clamp(.09, .18).toDouble())
        .toColor();
  }

  /// Editorial hero and its body share one hue; no disconnected black gradient.
  static Color hero(Color base) {
    final h = HSLColor.fromColor(base);
    return h
        .withLightness(.72)
        .withSaturation((h.saturation * .72).clamp(0.0, .72).toDouble())
        .toColor();
  }
}

/// Standalone frosted-glass circular button matching the artist hero controls,
/// independent of global LiquidGlassController settings.
class ReleaseHeroGlassCircle extends StatelessWidget {
  const ReleaseHeroGlassCircle({
    super.key,
    required this.diameter,
    required this.child,
    this.active = false,
  });

  final double diameter;
  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: RepaintBoundary(
        child: ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: active ? 0.10 : 0.18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: active ? 0.22 : 0.13),
                    Colors.white.withValues(alpha: active ? 0.08 : 0.04),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.17),
                  width: 0.65,
                ),
              ),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Same continuous surface and late darkening used by the artist page.
class ReleasePageBackdrop extends StatelessWidget {
  const ReleasePageBackdrop({
    super.key,
    required this.scroll,
    required this.color,
    required this.distance,
    this.maxDarken = .24,
  });
  final ScrollController scroll;
  final Color color;
  final double distance;
  final double maxDarken;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: color),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 360),
    builder: (_, tint, _) => AnimatedBuilder(
      animation: scroll,
      builder: (_, _) {
        final o = scroll.hasClients ? scroll.offset : 0.0;
        final p = ((o - distance * .82) / (distance * .65))
            .clamp(0.0, 1.0)
            .toDouble();
        return ColoredBox(
          color: Color.lerp(
            tint ?? color,
            Colors.black,
            Curves.easeInOut.transform(p) * maxDarken,
          )!,
        );
      },
    ),
  );
}

/// Fixed, slow-moving ArtMesh backdrop derived from the main release artwork,
/// preserving the same late scroll-down darkening used by [ReleasePageBackdrop].
class ReleaseArtMeshBackdrop extends StatefulWidget {
  const ReleaseArtMeshBackdrop({
    super.key,
    required this.scroll,
    required this.color,
    required this.coverUrl,
    required this.distance,
    this.animate = true,
    this.maxDarken = .24,
  });

  final ScrollController scroll;
  final Color color;
  final String coverUrl;
  final double distance;
  final bool animate;
  final double maxDarken;

  @override
  State<ReleaseArtMeshBackdrop> createState() => _ReleaseArtMeshBackdropState();
}

class _ReleaseArtMeshBackdropState extends State<ReleaseArtMeshBackdrop>
    with TickerProviderStateMixin {
  final ArtMeshMotion _motion = ArtMeshMotion();
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: 1,
  );
  late final Ticker _ticker;
  Duration? _lastTick;
  double _accumDt = 0;

  late List<ArtMeshWeight> _from;
  late ArtMeshLayer _to;
  String _loadedUrl = '';
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    _to = _tintLayer(widget.color);
    _from = [ArtMeshWeight(_to, 1.0)];
    _ticker = createTicker(_onTick);
    _initMesh();
  }

  ArtMeshLayer _tintLayer(Color c) =>
      ArtMeshLayer('tint:${c.toARGB32()}', colors: [c], paletteIsToned: true);

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = (elapsed - prev).inMicroseconds / 1e6;
    if (dt <= 0 || dt >= 0.25) return;
    // Throttle repaints to ~30fps for low battery impact at slow drift speed.
    _accumDt += dt;
    if (_accumDt >= (1.0 / 30.0)) {
      _motion.advance(_accumDt * 0.45);
      _accumDt = 0;
    }
  }

  void _syncTicker() {
    final disable = MediaQuery.disableAnimationsOf(context);
    final shouldRun = widget.animate && !disable;
    if (shouldRun && !_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(ReleaseArtMeshBackdrop old) {
    super.didUpdateWidget(old);
    if (old.animate != widget.animate) {
      _syncTicker();
    }
    if (old.coverUrl.trim() != widget.coverUrl.trim()) {
      _initMesh();
    } else if (_to.image == null && old.color != widget.color) {
      _from = artMeshBlend(_from, _to, _fade.value);
      _to = _tintLayer(widget.color);
      _fade.forward(from: 0);
    }
  }

  void _initMesh() {
    final url = widget.coverUrl.trim();
    if (url.isEmpty) {
      _loadedUrl = '';
      return;
    }
    if (url == _loadedUrl && _to.image != null) return;

    final early = BleedArtworkService.instance.peekMesh(url);
    if (early != null) {
      _loadedUrl = url;
      final next = ArtMeshLayer(
        url,
        image: early.image,
        colors: early.colors,
        paletteIsToned: true,
      );
      if (_to.image == null) {
        _to = next;
        _from = [ArtMeshWeight(next, 1.0)];
        _fade.value = 1;
      } else {
        _from = artMeshBlend(_from, _to, _fade.value);
        _to = next;
        _fade.forward(from: 0);
      }
      return;
    }

    final provider = BleedArtworkService.providerForUrl(url);
    if (provider == null) return;
    final gen = ++_loadGen;
    BleedArtworkService.instance.load(url, provider).then((art) {
      if (!mounted || gen != _loadGen) return;
      if (widget.coverUrl.trim() != url) return;
      final img = art?.backdrop;
      if (img == null) return;
      setState(() {
        _loadedUrl = url;
        _from = artMeshBlend(_from, _to, _fade.value);
        _to = ArtMeshLayer(
          url,
          image: img,
          colors: art!.colors,
          paletteIsToned: true,
        );
        _fade.forward(from: 0);
      });
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _fade.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: ArtMeshPainter(
              motion: _motion,
              transition: _fade,
              from: _from,
              to: _to,
            ),
          ),
        ),
        AnimatedBuilder(
          animation: widget.scroll,
          builder: (_, _) {
            final o = widget.scroll.hasClients ? widget.scroll.offset : 0.0;
            final p = ((o - widget.distance * .82) / (widget.distance * .65))
                .clamp(0.0, 1.0)
                .toDouble();
            final alpha = Curves.easeInOut.transform(p) * widget.maxDarken;
            if (alpha <= 0.001) return const SizedBox.shrink();
            return ColoredBox(color: Colors.black.withValues(alpha: alpha));
          },
        ),
      ],
    );
  }
}

/// Switches between ArtMesh (`art_mesh`), Ambient Color (`color`), and Pure
/// Black (`black`) backdrops based on user settings.
class ReleaseConfiguredBackdrop extends StatelessWidget {
  const ReleaseConfiguredBackdrop({
    super.key,
    required this.mode,
    required this.scroll,
    required this.color,
    required this.coverUrl,
    required this.distance,
    this.animate = true,
    this.maxDarken = .24,
  });

  final String mode;
  final ScrollController scroll;
  final Color color;
  final String coverUrl;
  final double distance;
  final bool animate;
  final double maxDarken;

  @override
  Widget build(BuildContext context) {
    if (mode == 'black') {
      return const ColoredBox(color: Colors.black);
    }
    if (mode == 'color') {
      return ReleasePageBackdrop(
        scroll: scroll,
        color: color,
        distance: distance,
        maxDarken: maxDarken,
      );
    }
    return ReleaseArtMeshBackdrop(
      scroll: scroll,
      color: color,
      coverUrl: coverUrl,
      distance: distance,
      animate: animate,
      maxDarken: maxDarken,
    );
  }
}

/// A localized artwork-coloured bloom behind the square cover, not a
/// viewport-wide gradient. It disappears with the cover and never darkens text.
class ReleaseArtworkHalo extends StatelessWidget {
  const ReleaseArtworkHalo({
    super.key,
    required this.color,
    required this.child,
  });
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      boxShadow: [
        BoxShadow(
          color: Color.lerp(color, Colors.white, .16)!.withValues(alpha: .40),
          blurRadius: releaseUnit(context, 42),
          spreadRadius: releaseUnit(context, 12),
        ),
      ],
      borderRadius: BorderRadius.circular(releaseUnit(context, 11)),
    ),
    child: child,
  );
}

/// Same delayed blur and drift as the artist hero. Keep the child mounted
/// across scroll reversals and stop ticking/painting when it is offscreen.
class ReleaseScrollArt extends StatelessWidget {
  const ReleaseScrollArt({
    super.key,
    required this.scroll,
    required this.distance,
    required this.child,
    this.parallax = .24,
  });
  final ScrollController scroll;
  final double distance, parallax;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: scroll,
      child: RepaintBoundary(child: child),
      builder: (_, art) {
        final o = scroll.hasClients ? scroll.offset : 0.0;
        final p = (o / distance).clamp(0.0, 1.0).toDouble();
        final b = (p / .74).clamp(0.0, 1.0).toDouble();
        final f = ((p - .45) / .37).clamp(0.0, 1.0).toDouble();
        final rawBlur = reduce ? 0.0 : 28 * Curves.easeOutCubic.transform(b);
        final blur = (rawBlur * 2).roundToDouble() / 2;
        final stretch = reduce
            ? 1.0
            : 1 + ((-o / (distance * 2)).clamp(0.0, .18).toDouble());
        final drift = reduce ? 0.0 : math.max(0.0, o) * parallax;
        return Offstage(
          offstage: p >= .82,
          child: TickerMode(
            enabled: p < .82,
            child: Opacity(
              opacity: 1 - Curves.easeInOut.transform(f),
              child: Transform.translate(
                offset: Offset(0, -drift),
                child: Transform.scale(
                  scale: stretch,
                  alignment: Alignment.topCenter,
                  child: ImageFiltered(
                    enabled: blur >= 1.0,
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: blur,
                      sigmaY: blur,
                      tileMode: TileMode.clamp,
                    ),
                    child: art!,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A stable-size typographic hero. Uses an actual available track image as a
/// short introductory artwork panel, never invents an artist portrait.
class EssentialsArtwork extends StatefulWidget {
  const EssentialsArtwork({
    super.key,
    required this.artworkUrl,
    required this.color,
    this.title = 'Essentials',
    this.artworkUrls = const [],
    this.scrollController,
  });

  final String artworkUrl;
  final Color color;
  final String title;
  final List<String> artworkUrls;
  final ScrollController? scrollController;

  @override
  State<EssentialsArtwork> createState() => _EssentialsArtworkState();
}

class _EssentialsArtworkState extends State<EssentialsArtwork>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const double _loopSeconds = 6.2;

  late final AnimationController _loop;
  int _cycle = 0;
  bool _scrolledDown = false;
  bool _appResumed = true;
  List<String> _cachedUrls = const [];
  List<Widget> _cachedArtworkWidgets = const [];

  List<String> _computeEffectiveArtworks() {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in widget.artworkUrls) {
      final u = raw.trim();
      if (u.isNotEmpty && seen.add(u)) {
        out.add(u);
        if (out.length >= 10) break;
      }
    }
    final primary = widget.artworkUrl.trim();
    if (out.isEmpty && primary.isNotEmpty) {
      out.add(primary);
    }
    return out;
  }

  void _rebuildArtworkWidgetsIfNeeded() {
    final next = _computeEffectiveArtworks();
    if (next.length == _cachedUrls.length &&
        Iterable<int>.generate(
          next.length,
        ).every((i) => next[i] == _cachedUrls[i])) {
      return;
    }
    _cachedUrls = next;
    _cachedArtworkWidgets = [
      for (final url in next)
        RepaintBoundary(
          child: ZenCachedArtwork(
            url: url,
            targetSize: 500,
            fit: BoxFit.cover,
            fadeInDuration: Duration.zero,
            placeholder: const SizedBox.expand(),
            errorWidget: const SizedBox.expand(),
          ),
        ),
    ];
  }

  void _onScroll() {
    final sc = widget.scrollController;
    if (sc == null || !sc.hasClients) return;
    final nextScrolled = sc.offset > 12.0;
    if (nextScrolled != _scrolledDown) {
      setState(() => _scrolledDown = nextScrolled);
      _syncPlayback();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _rebuildArtworkWidgetsIfNeeded();
    _loop =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 6200),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed &&
              mounted &&
              !_scrolledDown) {
            setState(() => _cycle++);
            _loop.forward(from: 0.0);
          }
        });
    widget.scrollController?.addListener(_onScroll);
    _onScroll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant EssentialsArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController?.removeListener(_onScroll);
      widget.scrollController?.addListener(_onScroll);
      _onScroll();
    }

    _rebuildArtworkWidgetsIfNeeded();

    if (oldWidget.title != widget.title) {
      _cycle = 0;
      _loop.stop();
      _loop.value = 0;
    }

    _syncPlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed != resumed) {
      _appResumed = resumed;
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);

    if (reducedMotion || !visible || _scrolledDown || !_appResumed) {
      if (_loop.isAnimating) {
        _loop.stop();
      }
      return;
    }

    if (!_loop.isAnimating) {
      _loop.forward();
    }
  }

  double _segment(double time, double start, double end) {
    return ((time - start) / (end - start)).clamp(0.0, 1.0).toDouble();
  }

  double _ease(double value) {
    return value * value * (3.0 - 2.0 * value);
  }

  // Smooth attack and release for each typography pulse.
  double _pulse(double time, double start, double end) {
    if (time <= start || time >= end) {
      return 0.0;
    }

    final p = _segment(time, start, end);

    return math.sin(math.pi * p);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scrollController?.removeListener(_onScroll);
    _loop.dispose();
    super.dispose();
  }

  /// Picks a 3–4 image bunch for the current cycle, rotating through all 5–10 artworks.
  List<Widget> _batchForCycle(int cycle) {
    final total = _cachedArtworkWidgets.length;
    if (total == 0) return const [];
    if (total <= 4) return _cachedArtworkWidgets;
    final batchSize = math.min(4, total);
    final start = (cycle * batchSize) % total;
    return [
      for (int i = 0; i < batchSize; i++)
        _cachedArtworkWidgets[(start + i) % total],
    ];
  }

  List<Widget> _buildAnimatedBatch({
    required List<Widget> batch,
    required int styleIndex,
    required double time,
    required double boxW,
    required double boxH,
  }) {
    final n = batch.length;
    if (n == 0) return const [];

    const streamEnd = 3.25;
    if (time > streamEnd + 0.15 && time < 5.85) return const [];

    // Seamless return of next cycle's lead artwork at the very end [5.85 .. 6.20]
    if (time >= 5.85) {
      final ret = _ease(_segment(time, 5.85, 6.20));
      final nextBatch = _batchForCycle(_cycle + 1);
      final lead = nextBatch.isNotEmpty ? nextBatch[0] : batch[0];
      return [
        Opacity(
          opacity: ret,
          child: Transform.translate(
            offset: Offset(0, (1.0 - ret) * boxH * 0.18),
            child: lead,
          ),
        ),
      ];
    }

    final globalP = (time / streamEnd).clamp(0.0, 1.0);
    final exitFade = 1.0 - _ease(_segment(time, 2.95, 3.28));
    final layers = <Widget>[];

    // Style 2: Split Mosaic Collage (shows up to 4 songs together in animated tiles)
    if (styleIndex == 2 && n >= 2) {
      final cols = n >= 4 ? 2 : n;
      final rows = n >= 4 ? 2 : 1;
      final tileW = boxW / cols;
      final tileH = boxH / rows;
      for (int i = 0; i < n; i++) {
        final col = i % cols;
        final row = i ~/ cols;
        final stagger = i * 0.10;
        final enter = _ease(((globalP - stagger) / 0.30).clamp(0.0, 1.0));
        final driftSign = i.isEven ? -1.0 : 1.0;
        final dx = driftSign * (1.0 - enter) * 16.0;
        final dy =
            (row == 0 ? -1.0 : 1.0) * (1.0 - enter) * 14.0 -
            _ease(_segment(time, 2.85, 3.28)) * 18.0;
        final alpha = (enter * exitFade).clamp(0.0, 1.0);
        if (alpha <= 0.01) continue;
        layers.add(
          Positioned(
            left: col * tileW,
            top: row * tileH,
            width: tileW,
            height: tileH,
            child: Opacity(
              opacity: alpha,
              child: Transform.translate(
                offset: Offset(dx, dy),
                child: batch[i],
              ),
            ),
          ),
        );
      }
      return layers;
    }

    // Styles 0 (Rising), 1 (Diagonal Fan), 3 (Depth Zoom)
    final slotSpan = 1.0 / n;
    for (int i = 0; i < n; i++) {
      final enterStart = math.max(0.0, i * slotSpan - slotSpan * 0.42);
      final exitEnd = math.min(1.0, (i + 1) * slotSpan + slotSpan * 0.35);
      if (globalP < enterStart || globalP > exitEnd) continue;

      final localP = ((globalP - enterStart) / (exitEnd - enterStart)).clamp(
        0.0,
        1.0,
      );
      final fadeIn = i == 0 ? 1.0 : _ease((localP / 0.28).clamp(0.0, 1.0));
      final fadeOut = i == n - 1
          ? exitFade
          : (1.0 - _ease(((localP - 0.72) / 0.28).clamp(0.0, 1.0)));
      final alpha = (fadeIn * fadeOut).clamp(0.0, 1.0);
      if (alpha <= 0.01) continue;

      final curved = Curves.easeInOut.transform(localP);
      double dx = 0;
      double dy = 0;
      double scale = 1.0;
      double angle = 0;

      if (styleIndex == 1) {
        final side = i.isEven ? 1.0 : -1.0;
        dx = side * (0.14 - 0.28 * curved) * boxW;
        dy = (0.16 - 0.32 * curved) * boxH;
        angle = side * (0.045 * (1.0 - math.sin(localP * math.pi)));
        scale = 0.94 + 0.06 * math.sin(localP * math.pi);
      } else if (styleIndex == 3) {
        scale = 0.88 + 0.16 * curved;
        dx = (i.isEven ? -1.0 : 1.0) * (curved - 0.5) * 18.0;
        dy = -8.0 * _ease(_segment(time, 2.90, 3.28));
      } else {
        dy = (0.24 - 0.54 * curved) * boxH;
        scale = 0.94 + 0.06 * math.sin(localP * math.pi);
      }

      Widget layer = Transform.translate(
        offset: Offset(dx, dy),
        child: Transform.scale(scale: scale, child: batch[i]),
      );
      if (angle.abs() > 0.001) {
        layer = Transform.rotate(angle: angle, child: layer);
      }
      layers.add(Opacity(opacity: alpha, child: layer));
    }
    return layers;
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final hasArtwork = _cachedArtworkWidgets.isNotEmpty;
    final displayTitle = widget.title.trim().isNotEmpty
        ? widget.title.trim()
        : 'Essentials';

    final foreground = widget.color.computeLuminance() > 0.33
        ? const Color(0xFF090807)
        : Colors.white;

    final fontSize = releaseUnit(context, 32);
    final textScaler = MediaQuery.textScalerOf(context);

    final textStyle = DefaultTextStyle.of(context).style.copyWith(
      color: foreground,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      letterSpacing: releaseUnit(context, -1.1),
      height: 1.05,
      decoration: TextDecoration.none,
      shadows: const [],
    );

    if (_scrolledDown || reduce || !hasArtwork) {
      return Semantics(
        label: displayTitle,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _EssentialsSlicePainter(
              text: displayTitle,
              style: textStyle,
              textScaler: textScaler,
              strength: 0.0,
              phase: 0.0,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      );
    }

    final batch = _batchForCycle(_cycle);
    final styleIndex = _cycle % 4;

    return Semantics(
      label: displayTitle,
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final boxW = constraints.maxWidth > 0
                ? constraints.maxWidth
                : releaseUnit(context, 298);
            final boxH = constraints.maxHeight > 0
                ? constraints.maxHeight
                : releaseUnit(context, 219);
            return AnimatedBuilder(
              animation: _loop,
              builder: (_, _) {
                final time = _loop.value * _loopSeconds;

                final titleEnter = _ease(_segment(time, 2.98, 3.30));
                final titleExit = _ease(_segment(time, 5.85, 6.20));
                final titleOpacity = (titleEnter - titleExit)
                    .clamp(0.0, 1.0)
                    .toDouble();

                final titleOffset =
                    releaseUnit(context, 10) *
                    (1.0 -
                        Curves.easeOutCubic.transform(
                          _segment(time, 2.98, 3.45),
                        ));

                final firstPulse = _pulse(time, 3.95, 4.16);
                final secondPulse = _pulse(time, 4.24, 4.72);
                final distortion = math.max(firstPulse * 0.64, secondPulse);
                final slicePhase = distortion <= 0.001
                    ? 0.0
                    : _segment(time, 3.95, 4.72);

                final layers = _buildAnimatedBatch(
                  batch: batch,
                  styleIndex: styleIndex,
                  time: time,
                  boxW: boxW,
                  boxH: boxH,
                );

                return ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ...layers,
                      if (titleOpacity > 0.005)
                        Opacity(
                          opacity: titleOpacity,
                          child: Transform.translate(
                            offset: Offset(0, titleOffset),
                            child: CustomPaint(
                              painter: _EssentialsSlicePainter(
                                text: displayTitle,
                                style: textStyle,
                                textScaler: textScaler,
                                strength: distortion,
                                phase: slicePhase,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// Essentials kinetic typography renderer
// ─────────────────────────────────────────────

class _EssentialsSlicePainter extends CustomPainter {
  const _EssentialsSlicePainter({
    required this.text,
    required this.style,
    required this.textScaler,
    required this.strength,
    required this.phase,
  });

  final String text;
  final TextStyle style;
  final TextScaler textScaler;
  final double strength;
  final double phase;

  // Irregular slice widths keep the effect typographic,
  // rather than looking like a uniform barcode.
  static const List<double> _cuts = [
    0.000,
    0.026,
    0.071,
    0.126,
    0.181,
    0.247,
    0.314,
    0.373,
    0.431,
    0.497,
    0.552,
    0.621,
    0.687,
    0.754,
    0.816,
    0.879,
    0.944,
    1.000,
  ];

  static const List<double> _directions = [
    -0.80,
    0.95,
    -0.45,
    0.65,
    -1.00,
    0.35,
    0.85,
    -0.70,
    0.50,
    -0.95,
    0.75,
    -0.35,
    0.90,
    -0.65,
    0.40,
    -0.85,
    0.55,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      textAlign: TextAlign.center,
      maxLines: 2,
    )..layout(maxWidth: math.max(1.0, size.width - 16));

    try {
      if (tp.width <= 0) return;

      final maxW = math.max(1.0, size.width - 16);
      final scale = math.min(1.0, maxW / tp.width);
      final drawnW = tp.width * scale;
      final drawnH = tp.height * scale;

      final originX = (size.width - drawnW) / 2;
      final originY = (size.height - drawnH) / 2;

      canvas.save();

      canvas.translate(originX, originY);
      canvas.scale(scale, scale);

      // Normal state: draw one clean wordmark.
      // No clipping, scattering or duplicate text.
      if (strength <= 0.001) {
        tp.paint(canvas, Offset.zero);
        canvas.restore();
        return;
      }

      // Limit displacement to a small portion of the
      // typography's height, preserving recognisability.
      final amplitude = tp.height * 0.19 * strength;

      for (int i = 0; i < _cuts.length - 1; i++) {
        final left = tp.width * _cuts[i];
        final right = tp.width * _cuts[i + 1];

        final center = (_cuts[i] + _cuts[i + 1]) * 0.5;

        // Continuous spatial variation.
        // No random offsets or frame-to-frame flickering.
        final wave = math.sin(phase * math.pi * 2.0 - center * math.pi * 1.6);

        final displacement = amplitude * _directions[i] * (0.80 + wave * 0.20);

        // Tiny separations between fragmented portions.
        final seam = math.min((right - left) * 0.10, strength * 0.55);

        canvas.save();

        canvas.clipRect(
          Rect.fromLTRB(left + seam, -2, right - seam, tp.height + 2),
          doAntiAlias: false,
        );

        // Sample a horizontally displaced portion
        // of the same complete word.
        tp.paint(canvas, Offset(displacement, 0));

        canvas.restore();
      }

      canvas.restore();
    } finally {
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _EssentialsSlicePainter oldDelegate) {
    return oldDelegate.text != text ||
        oldDelegate.style != style ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.strength != strength ||
        oldDelegate.phase != phase;
  }
}

/// Separate share circle, shown only while the main island is unmerged.
/// It uses the shared V4 optical material, not a separate glass implementation.
class ReleaseShareButton extends StatelessWidget {
  const ReleaseShareButton({
    super.key,
    required this.scroll,
    required this.onTap,
  });
  final ScrollController scroll;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Positioned(
    right: 54,
    top: math.max(54.0, MediaQuery.paddingOf(context).top + 4),
    width: 36,
    height: 36,
    child: Semantics(
      button: true,
      label: 'Share',
      child: AppleGlass(
        borderRadius: BorderRadius.circular(18),
        interactive: true,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: const Center(
          child: Icon(Icons.share_rounded, color: Colors.white, size: 18),
        ),
      ),
    ),
  );
}
