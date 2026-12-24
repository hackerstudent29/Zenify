import 'dart:async';
import 'dart:collection';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/crossfade_controller.dart';
import 'artmesh_background.dart';
import 'player_artwork_backdrop.dart';

/// Artwork service and player background facade.
/// Both small textures are cached from the same cover before the foreground bake.

const int _kBakePx = 320;

// smoothstep-ish alpha ramp used for every feather mask
const List<Color> _kRamp = [
  Color(0x00FFFFFF),
  Color(0x1AFFFFFF),
  Color(0x80FFFFFF),
  Color(0xE6FFFFFF),
  Color(0xFFFFFFFF),
];
const List<double> _kRampStops = [0.0, 0.2, 0.5, 0.8, 1.0];

/// Top / bottom feather. Kept tight to the rim so the artwork center stays sharp.
const double _kFeatherOuter = 0.11;
const double _kSharpFrom = 0.03;
const double _kSharpTo = 0.16;

/// Left / right feather (subtle narrow rim so sides stay crisp).
const double _kSideOuter = 0.05;
const double _kSideSharpFrom = 0.015;
const double _kSideSharpTo = 0.09;

/// Blur strength of the edge copy (in baked pixels).
const double _kEdgeSigma = 18;

double _smooth01(double x) {
  final v = x.clamp(0.0, 1.0).toDouble();
  return v * v * (3 - 2 * v);
}

@immutable
class BleedArtwork {
  const BleedArtwork({
    required this.key,
    required this.image,
    this.backdrop,
    this.playerBackdrop,
    required this.average,
    required this.scrim,
    this.colors = const [],
    this.colorWeights = const [],
  });

  /// Requested artwork identity; a same-cover fallback may supply the pixels.
  final String key;

  /// Square artwork, edges blurred + feathered to transparent.
  final ui.Image image;

  /// Opaque artwork-derived colour field, ready for mesh deformation.
  final ui.Image? backdrop;

  /// Small ungraded cover used by the full player backdrop.
  final ui.Image? playerBackdrop;

  /// Average colour of the cover (handy for tints).
  final Color average;

  /// Dimming already baked into the backdrop; do not apply a second scrim.
  final double scrim;

  /// Extracted palette colours ordered by artwork area weightage.
  final List<Color> colors;

  /// Normalized artwork area share (sum = 1.0) corresponding to [colors].
  final List<double> colorWeights;
}

typedef _ArtworkFields = ({ArtMeshField mesh, ui.Image playerBackdrop});

class BleedArtworkService {
  BleedArtworkService._();
  static final BleedArtworkService instance = BleedArtworkService._();

  static const int _maxEntries = 2;
  static const int _maxMeshEntries = 2;

  void clearCache() {
    _cache.clear();
    _meshCache.clear();
  }

  // Evicted images are NOT disposed on purpose: a widget may still be drawing
  // them. They are small and released by the GC.
  final LinkedHashMap<String, BleedArtwork> _cache =
      LinkedHashMap<String, BleedArtwork>();
  final Map<String, Future<BleedArtwork?>> _inflight = {};
  final LinkedHashMap<String, _ArtworkFields> _meshCache = LinkedHashMap();
  final Map<String, List<void Function(List<Color>)>> _colorWaiters = {};

  /// Early background access, even while the full-size foreground is baking.
  ArtMeshField? peekMesh(String key) => _peekFields(key)?.mesh;

  ui.Image? peekPlayerBackdrop(String key) => _peekFields(key)?.playerBackdrop;

  _ArtworkFields? _peekFields(String key) {
    final hit = _meshCache.remove(key);
    if (hit != null) {
      _meshCache[key] = hit;
      return hit;
    }
    final art = peek(key);
    final image = art?.backdrop;
    final playerBackdrop = art?.playerBackdrop;
    if (art == null || image == null || playerBackdrop == null) return null;
    return (
      mesh: ArtMeshField(
        image: image,
        colors: art.colors,
        weights: art.colorWeights,
        average: art.average,
        scrim: art.scrim,
      ),
      playerBackdrop: playerBackdrop,
    );
  }

  void _deliver(void Function(List<Color>) callback, List<Color> colors) {
    // Never invoke user callbacks synchronously from a widget's build method.
    scheduleMicrotask(() {
      try {
        callback(colors);
      } catch (e) {
        debugPrint('BleedArtwork palette callback: $e');
      }
    });
  }

  void _publishMesh(String key, _ArtworkFields fields) {
    _meshCache.remove(key);
    _meshCache[key] = fields;
    while (_meshCache.length > _maxMeshEntries) {
      _meshCache.remove(_meshCache.keys.first);
    }
    for (final callback
        in _colorWaiters.remove(key) ?? const <void Function(List<Color>)>[]) {
      _deliver(callback, fields.mesh.colors);
    }
  }

  /// Optional: call for the next queued track using its actual artwork URL.
  Future<void> prewarm(String key, {String? fallbackUrl}) async {
    final provider = providerForUrl(key);
    if (provider == null || key.trim().isEmpty) return;
    await load(key, provider, fallbackUrl: fallbackUrl);
  }

  BleedArtwork? peek(String key) {
    if (key.isEmpty) return null;
    final hit = _cache.remove(key);
    if (hit != null) _cache[key] = hit; // LRU touch
    return hit;
  }

  /// Builds the appropriate [ImageProvider] for network, `file://`, or local
  /// filesystem artwork paths.
  static ImageProvider? providerForUrl(String url) {
    final u = url.trim();
    if (u.isEmpty) return null;
    if (u.startsWith('http://') || u.startsWith('https://')) {
      return CachedNetworkImageProvider(u);
    }
    if (!kIsWeb) {
      if (u.startsWith('file://')) {
        try {
          return FileImage(File(Uri.parse(u).toFilePath()));
        } catch (_) {
          return null;
        }
      }
      if (u.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(u)) {
        return FileImage(File(u));
      }
    }
    return null;
  }

  /// Expands [primary] and [fallback] into ordered, deduplicated artwork URL
  /// candidates so 404s on `maxresdefault.jpg` or high-res CDN variants fall
  /// back cleanly instead of disabling edge bleed.
  @visibleForTesting
  static List<String> buildCandidateUrls(String primary, {String? fallback}) {
    final out = <String>[];
    final seen = <String>{};
    void add(String? u) {
      final t = u?.trim() ?? '';
      if (t.isNotEmpty && seen.add(t)) out.add(t);
    }

    add(primary);
    add(fallback);

    final base = List<String>.from(out);
    for (final u in base) {
      if (u.contains('ytimg.com') || u.contains('img.youtube.com')) {
        if (u.contains('maxresdefault.jpg')) {
          add(u.replaceAll('maxresdefault.jpg', 'sddefault.jpg'));
          add(u.replaceAll('maxresdefault.jpg', 'hqdefault.jpg'));
        } else if (u.contains('sddefault.jpg')) {
          add(u.replaceAll('sddefault.jpg', 'hqdefault.jpg'));
        }
      } else if (u.contains('googleusercontent.com') ||
          u.contains('ggpht.com')) {
        final degraded = u.replaceFirst(
          RegExp(r'=w\d+-h\d+[^?#]*'),
          '=w400-h400-l75-rj',
        );
        if (degraded != u) add(degraded);
      } else if (u.contains('saavncdn.com')) {
        if (u.contains('500x500')) {
          add(u.replaceAll('500x500', '250x250'));
          add(u.replaceAll('500x500', '150x150'));
        } else if (u.contains('250x250')) {
          add(u.replaceAll('250x250', '150x150'));
        }
      }
    }
    return out;
  }

  /// Cached and concurrent callers all receive their early colour notification.
  Future<BleedArtwork?> load(
    String key,
    ImageProvider provider, {
    String? fallbackUrl,
    void Function(List<Color> colors)? onColorsReady,
  }) {
    key = key.trim();
    if (key.isEmpty) return Future.value(null);
    final hit = peek(key);
    final early = peekMesh(key);
    if (onColorsReady != null) {
      if (early != null) {
        _deliver(onColorsReady, early.colors);
      } else if (hit != null) {
        _deliver(onColorsReady, hit.colors);
      } else {
        (_colorWaiters[key] ??= []).add(onColorsReady);
      }
    }
    if (hit != null) return Future.value(hit);
    return _inflight[key] ??= _bake(key, provider, fallbackUrl: fallbackUrl)
        .whenComplete(() {
          _inflight.remove(key);
          _colorWaiters.remove(key);
        });
  }

  Future<BleedArtwork?> _bake(
    String key,
    ImageProvider provider, {
    String? fallbackUrl,
  }) async {
    // Prefer the requested cover, not the first arbitrary image to finish.
    // Fallback URLs must describe the same artwork; never alias different keys.
    ui.Image? src = await _decodeWithFallback(provider);
    if (src == null) {
      for (final candidate in buildCandidateUrls(key, fallback: fallbackUrl)) {
        if (candidate == key) continue;
        final p = providerForUrl(candidate);
        if (p == null) continue;
        src = await _decodeWithFallback(p);
        if (src != null) break;
      }
    }
    if (src == null) return null;
    try {
      final art = await _render(key, src);
      _cache[key] = art;
      while (_cache.length > _maxEntries) {
        _cache.remove(_cache.keys.first);
      }
      return art;
    } catch (e) {
      debugPrint('BleedArtwork bake failed ($e)');
      return null;
    } finally {
      src.dispose();
    }
  }

  Future<ui.Image?> _decodeWithFallback(ImageProvider provider) async {
    try {
      return await _decode(ResizeImage(provider, width: _kBakePx));
    } on TimeoutException {
      return null;
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('404') ||
          msg.contains('StatusCode') ||
          msg.contains('SocketException') ||
          msg.contains('HttpException')) {
        return null;
      }
      try {
        return await _decode(ResizeImage(provider, width: 240));
      } catch (_) {
        return null;
      }
    }
  }

  Future<ui.Image> _decode(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        try {
          if (!completer.isCompleted) completer.complete(info.image.clone());
        } finally {
          info.dispose();
          stream.removeListener(listener);
        }
      },
      onError: (Object e, StackTrace? s) {
        if (!completer.isCompleted) completer.completeError(e, s);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future
        .timeout(const Duration(seconds: 5))
        .whenComplete(() => stream.removeListener(listener));
  }

  /// Computes a centered square crop for [src], trimming symmetric dark
  /// letterbox/pillarbox bars from non-square thumbnails (e.g. 4:3 YouTube
  /// `hqdefault.jpg` / `sddefault.jpg`) so the actual artwork bleeds to edges.
  @visibleForTesting
  static Future<Rect> computeContentSquare(
    ui.Image src, {
    Uint8List? rgbaBytes,
  }) async {
    final w = src.width;
    final h = src.height;
    var left = 0.0;
    var top = 0.0;
    var right = w.toDouble();
    var bottom = h.toDouble();

    if ((w - h).abs() > 4 && w >= 32 && h >= 32) {
      try {
        final raw =
            rgbaBytes ??
            (await src.toByteData(format: ui.ImageByteFormat.rawRgba))?.buffer
                .asUint8List();
        if (raw != null) {
          final bytes = raw;
          bool isDarkRow(int y) {
            final xStart = (w * 0.2).round();
            final xEnd = (w * 0.8).round();
            final step = math.max(1, (xEnd - xStart) ~/ 16);
            for (var x = xStart; x < xEnd; x += step) {
              final idx = (y * w + x) * 4;
              if (bytes[idx] > 18 ||
                  bytes[idx + 1] > 18 ||
                  bytes[idx + 2] > 18) {
                return false;
              }
            }
            return true;
          }

          bool isDarkCol(int x) {
            final yStart = (h * 0.2).round();
            final yEnd = (h * 0.8).round();
            final step = math.max(1, (yEnd - yStart) ~/ 16);
            for (var y = yStart; y < yEnd; y += step) {
              final idx = (y * w + x) * 4;
              if (bytes[idx] > 18 ||
                  bytes[idx + 1] > 18 ||
                  bytes[idx + 2] > 18) {
                return false;
              }
            }
            return true;
          }

          if (w > h) {
            final maxTrimY = (h * 0.18).floor();
            var trimY = 0;
            while (trimY < maxTrimY &&
                isDarkRow(trimY) &&
                isDarkRow(h - 1 - trimY)) {
              trimY++;
            }
            if (trimY >= 4 && h - trimY * 2 >= 32) {
              top = trimY.toDouble();
              bottom = (h - trimY).toDouble();
            }
          } else {
            final maxTrimX = (w * 0.18).floor();
            var trimX = 0;
            while (trimX < maxTrimX &&
                isDarkCol(trimX) &&
                isDarkCol(w - 1 - trimX)) {
              trimX++;
            }
            if (trimX >= 4 && w - trimX * 2 >= 32) {
              left = trimX.toDouble();
              right = (w - trimX).toDouble();
            }
          }
        }
      } catch (_) {}
    }

    final cw = right - left;
    final ch = bottom - top;
    final side = math.min(cw, ch);
    return Rect.fromLTWH(
      left + (cw - side) / 2,
      top + (ch - side) / 2,
      side,
      side,
    );
  }

  Future<BleedArtwork> _render(String key, ui.Image src) async {
    final srcRect = await computeContentSquare(src);
    // Reuse both textures if only the foreground was evicted.
    final fields =
        _peekFields(key) ??
        (
          mesh: await ArtMeshField.fromArtwork(src, srcRect),
          playerBackdrop: await preparePlayerBackdrop(src, srcRect),
        );
    _publishMesh(key, fields);
    // The backdrop can already start crossfading while this work finishes.
    final artwork = await _bakeArtwork(src, srcRect);
    final field = fields.mesh;
    return BleedArtwork(
      key: key,
      image: artwork,
      backdrop: field.image,
      playerBackdrop: fields.playerBackdrop,
      average: field.average,
      scrim: field.scrim,
      colors: field.colors,
      colorWeights: field.weights,
    );
  }

  static void _edgeMask(
    Canvas canvas,
    Rect rect,
    double from,
    double to, {
    bool horizontal = false,
  }) {
    if (to <= 0) return;
    final s = horizontal ? rect.width : rect.height;
    void band(Offset a, Offset b) {
      canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(a, b, _kRamp, _kRampStops),
      );
    }

    if (horizontal) {
      band(Offset(s * from, 0), Offset(s * to, 0)); // left
      band(Offset(s * (1 - from), 0), Offset(s * (1 - to), 0)); // right
    } else {
      band(Offset(0, s * from), Offset(0, s * to)); // top
      band(Offset(0, s * (1 - from)), Offset(0, s * (1 - to))); // bottom
    }
  }

  Future<ui.Image> _bakeArtwork(ui.Image src, Rect srcRect) async {
    const s = _kBakePx * 1.0;
    const rect = Rect.fromLTWH(0, 0, s, s);
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, rect);
    final imgPaint = Paint()..filterQuality = FilterQuality.high;

    canvas.saveLayer(rect, Paint());

    // 1. blurred copy: this is what the edges show
    canvas.saveLayer(
      rect,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: _kEdgeSigma,
          sigmaY: _kEdgeSigma,
          tileMode: TileMode.clamp,
        ),
    );
    canvas.drawImageRect(src, srcRect, rect, imgPaint);
    canvas.restore();

    // 2. sharp copy, faded out towards EVERY edge
    canvas.saveLayer(rect, Paint());
    canvas.drawImageRect(src, srcRect, rect, imgPaint);
    _edgeMask(canvas, rect, _kSharpFrom, _kSharpTo);
    _edgeMask(canvas, rect, _kSideSharpFrom, _kSideSharpTo, horizontal: true);
    canvas.restore();

    // 3. whole result melts into transparency at the very edge
    _edgeMask(canvas, rect, 0, _kFeatherOuter);
    _edgeMask(canvas, rect, 0, _kSideOuter, horizontal: true);
    canvas.restore();

    final pic = rec.endRecording();
    final img = await pic.toImage(_kBakePx, _kBakePx);
    pic.dispose();
    return img;
  }
}

/* ────────────────────────────────────────────────────────────────────── */
/*  Artwork widget                                                         */
/* ────────────────────────────────────────────────────────────────────── */

/// The cover inside the morphing overlay.
///
///  • while the bake is not ready (or for video) only [plain] is shown;
///  • while the cover FLIES (mini <-> big <-> header) only [plain] is drawn:
///    a single cheap image draw, no cross-fade, no second layer;
///  • when the cover has settled in the big position, the feathered square
///    cross-fades in over [plain] in the last few percent of the open, and
///    cross-fades out again in the first few percent of a dock / close.
///
/// The baked image is already feathered, so no ShaderMask is needed per frame.
/// The tree has a FIXED shape, so [plain] is never remounted (no flicker).
class BleedArtworkImage extends StatefulWidget {
  const BleedArtworkImage({
    super.key,
    required this.art,
    required this.plain,
    required this.dock,
    required this.sheet,
    this.preferPlain = false,
    this.bottomFadeOnly = false,
  });

  final BleedArtwork? art;
  final Widget plain;
  final Animation<double> dock;
  final Animation<double> sheet;
  final bool preferPlain;
  final bool bottomFadeOnly;

  @override
  State<BleedArtworkImage> createState() => _BleedArtworkImageState();
}

class _BleedArtworkImageState extends State<BleedArtworkImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  String? _key;

  @override
  void initState() {
    super.initState();
    _key = widget.art?.key;
    if (_key != null) _appear.value = 1.0;
  }

  @override
  void didUpdateWidget(BleedArtworkImage old) {
    super.didUpdateWidget(old);
    final k = widget.art?.key;
    if (k == _key) return;
    _key = k;
    if (k == null) {
      _appear.value = 0;
    } else {
      _appear.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _appear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final art = widget.art;
    return AnimatedBuilder(
      animation: Listenable.merge([_appear, widget.dock, widget.sheet]),
      child: widget.plain,
      builder: (_, plain) {
        final t = widget.sheet.value.clamp(0.0, 1.0);
        final d = widget.dock.value.clamp(0.0, 1.0);
        // Only blends in once settled (last 8% of the open) and out again
        // within the first 15% of the dock glide: never during the flight.
        final settled = _smooth01((t - 0.92) / 0.08);
        final undocked = 1 - _smooth01(d / 0.15);
        final appear = Curves.easeOut.transform(_appear.value);
        final bakedO = (art == null || widget.preferPlain)
            ? 0.0
            : appear * settled * undocked;
        final featherStrength = (settled * undocked).clamp(0.0, 1.0);
        final plainOpacity = (1 - bakedO).clamp(0.0, 1.0);

        Widget? plainChild = plain;
        // Before the baked bleed image finishes on first click, feather the
        // edges of `plain` so it never shows hard un-bled edges.
        if (plain != null && bakedO < 0.99 && featherStrength > 0.01) {
          if (widget.bottomFadeOnly) {
            plainChild = ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => ui.Gradient.linear(
                Offset(0, bounds.top),
                Offset(0, bounds.bottom),
                [
                  Colors.white,
                  Colors.white,
                  Color.lerp(
                    Colors.white,
                    Colors.transparent,
                    featherStrength,
                  )!,
                ],
                const [0.0, 0.72, 1.0],
              ),
              child: plain,
            );
          } else {
            plainChild = ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => ui.Gradient.linear(
                Offset(0, bounds.top),
                Offset(0, bounds.bottom),
                [
                  Color.lerp(
                    Colors.white,
                    Colors.transparent,
                    featherStrength,
                  )!,
                  Colors.white,
                  Colors.white,
                  Color.lerp(
                    Colors.white,
                    Colors.transparent,
                    featherStrength,
                  )!,
                ],
                const [0.0, _kFeatherOuter, 1.0 - _kFeatherOuter, 1.0],
              ),
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => ui.Gradient.linear(
                  Offset(bounds.left, 0),
                  Offset(bounds.right, 0),
                  [
                    Color.lerp(
                      Colors.white,
                      Colors.transparent,
                      featherStrength,
                    )!,
                    Colors.white,
                    Colors.white,
                    Color.lerp(
                      Colors.white,
                      Colors.transparent,
                      featherStrength,
                    )!,
                  ],
                  const [0.0, _kSideOuter, 1.0 - _kSideOuter, 1.0],
                ),
                child: plain,
              ),
            );
          }
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // Opacity(1.0) is free (no layer); it keeps the element tree stable.
            Opacity(opacity: plainOpacity, child: plainChild),
            if (art != null && bakedO > 0.001)
              Opacity(
                opacity: bakedO,
                child: RawImage(
                  image: art.image,
                  fit: BoxFit.fill,
                  // mipmapped: no shimmer while the cover scales
                  filterQuality: FilterQuality.medium,
                ),
              ),
          ],
        );
      },
    );
  }
}

/* ────────────────────────────────────────────────────────────────────── */
/*  Full-screen backdrop                                                   */
/* ────────────────────────────────────────────────────────────────────── */

/// Full-screen artwork-derived backdrop. Keep one instance behind the artwork,
/// lyrics and queue. The public arguments of the original backdrop are retained.
class BleedBackdrop extends StatefulWidget {
  const BleedBackdrop({
    super.key,
    this.coverUrl = '',
    this.trackId = '',
    required this.art,
    this.pending = false,
    this.fallbackColors = const [],
    this.positionNotifier,
    this.duration,
    this.segregatedOnly = false,
    this.flowEnabled = true,
    this.managedArtwork = false,
  });

  final String coverUrl;
  final String trackId;
  final BleedArtwork? art;
  final bool pending;
  final List<Color> fallbackColors;
  // Legacy inputs retained for source compatibility. Mesh time is independent
  // of audio progress, so seeking and lyrics/queue toggles do not reset it.
  final ValueListenable<Duration>? positionNotifier;
  final Duration? duration;
  final bool segregatedOnly;
  final bool flowEnabled;

  /// Parent owns the single load/retry lifecycle.
  final bool managedArtwork;

  @override
  State<BleedBackdrop> createState() => _BleedBackdropState();
}

class _BleedBackdropState extends State<BleedBackdrop>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _motion = ArtMeshMotion.nowPlaying();
  late final AnimationController _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
    value: 1,
  );
  late final Ticker _ticker = createTicker(_tick);
  Duration? _lastTick;
  bool _appActive = true, _tickerMode = true, _reduceMotion = false;
  int _generation = 0;
  String _requestedOwner = '';
  BleedArtwork? _rejectedArt;
  List<Color>? _rejectedPalette;
  bool _hasCurrentTexture = false;
  bool _crossfadeDriven = false;
  ArtMeshLayer _to = ArtMeshLayer.neutral;
  List<ArtMeshWeight> _from = const [];

  String get _url => widget.coverUrl.trim();
  String get _owner => '${widget.trackId}|$_url';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _transition.addStatusListener(_onTransitionStatus);
    CrossfadeController.instance.session.addListener(_onCrossfadeSession);
    CrossfadeController.instance.progress.addListener(_onCrossfadeProgress);
    _refresh(initial: true);
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerMode = TickerMode.valuesOf(context).enabled;
    _reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_reduceMotion && _transition.isAnimating) _transition.value = 1;
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  void _syncTicker() {
    final run =
        _appActive && _tickerMode && !_reduceMotion && widget.flowEnabled;
    if (run && !_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
  }

  void _tick(Duration elapsed) {
    final last = _lastTick;
    if (last == null) {
      _lastTick = elapsed;
      return;
    }
    if (elapsed - last < const Duration(milliseconds: 50)) return;
    _lastTick = elapsed;
    // Do not catch up an entire backgrounded interval in one frame.
    final dt = ((elapsed - last).inMicroseconds / 1e6)
        .clamp(0.0, .10)
        .toDouble();
    _motion.advance(dt);
  }

  void _onTransitionStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _from.isNotEmpty && mounted) {
      setState(() => _from = const []);
    }
  }

  ArtMeshLayer _texture(String key, ui.Image image) => ArtMeshLayer(
    'mesh:$key:${identityHashCode(image)}',
    image: image,
  );

  bool _matchesArtwork(BleedArtwork art) {
    if (identical(art, _rejectedArt)) return false;
    if (_url.isEmpty) return !widget.managedArtwork;
    if (widget.managedArtwork) return art.key == _url;
    // A URL supplied by PlayerShell is the authoritative artwork identity.
    // If an upgraded/fallback URL differs, self-resolve the requested URL.
    return art.key == _url ||
        BleedArtworkService.buildCandidateUrls(_url).contains(art.key);
  }

  double _crossfadeWeight(XfadeSession s) => CrossfadeCurves.visual(
    s.style,
    CrossfadeController.instance.progress.value,
  ).$2.clamp(0.0, 1.0).toDouble();

  void _onCrossfadeProgress() {
    if (!_crossfadeDriven || _reduceMotion) return;
    final s = CrossfadeController.instance.session.value;
    if (s == null) return;
    _transition.value = _crossfadeWeight(s);
  }

  void _onCrossfadeSession() {
    if (!_crossfadeDriven) return;
    final s = CrossfadeController.instance.session.value;
    if (s != null) {
      _transition.value = _crossfadeWeight(s);
      return;
    }
    _crossfadeDriven = false;
    if (_reduceMotion || _transition.value >= 0.999) {
      _transition.value = 1;
      if (_from.isNotEmpty && mounted) setState(() => _from = const []);
    } else {
      _transition.duration = const Duration(milliseconds: 520);
      _transition.forward();
    }
  }

  void _show(ArtMeshLayer next, {bool immediate = false}) {
    if (_to.id == next.id) return;
    if (immediate || _reduceMotion) {
      _crossfadeDriven = false;
      _transition.stop();
      _from = const [];
      _to = next;
      _transition.value = 1;
      return;
    }
    final p = Curves.easeInOutCubic.transform(_transition.value);
    // Preserve the currently visible composition on A -> B -> C skips.
    final current = artMeshBlend(_from, _to, p);
    current.sort((a, b) => b.weight.compareTo(a.weight));
    // Bound per-frame GPU work on repeated very rapid skips; negligible tails.
    final kept = current.where((e) => e.weight >= .004).take(6).toList();
    final selected = kept.isEmpty ? [ArtMeshWeight(_to, 1)] : kept;
    final sum = selected.fold<double>(0, (a, b) => a + b.weight);
    _transition.stop();
    _from = [for (final e in selected) ArtMeshWeight(e.layer, e.weight / sum)];
    _to = next;
    final xfSession = CrossfadeController.instance.session.value;
    if (xfSession != null) {
      _crossfadeDriven = true;
      _transition.value = _crossfadeWeight(xfSession);
    } else {
      _crossfadeDriven = false;
      _transition.duration = Duration(
        milliseconds: next.image == null ? 420 : 720,
      );
      _transition.forward(from: 0);
    }
  }

  void _refresh({bool initial = false}) {
    final service = BleedArtworkService.instance;
    final art = widget.art;
    final cached = _url.isEmpty ? null : service.peekPlayerBackdrop(_url);
    if (cached != null) {
      _hasCurrentTexture = true;
      _show(_texture(_url, cached), immediate: initial);
    } else if (art != null &&
        _matchesArtwork(art) &&
        art.playerBackdrop != null) {
      _hasCurrentTexture = true;
      _show(_texture(art.key, art.playerBackdrop!), immediate: initial);
    } else if (!_hasCurrentTexture) {
      final colors =
          art != null && _matchesArtwork(art) && art.colors.isNotEmpty
          ? art.colors
          : widget.fallbackColors;
      final allowed =
          colors.isNotEmpty &&
          (_rejectedPalette == null || !listEquals(colors, _rejectedPalette!));
      if (allowed) {
        _show(
          ArtMeshLayer(
            'palette:$_owner:${colors.map((c) => c.toARGB32()).join(',')}',
            colors: List<Color>.unmodifiable(colors),
            paletteIsToned:
                art != null &&
                _matchesArtwork(art) &&
                identical(colors, art.colors),
          ),
          immediate: initial,
        );
      } else if (!widget.pending && (_url.isEmpty || widget.managedArtwork)) {
        _show(ArtMeshLayer.neutral, immediate: initial);
      }
    }
    if (!widget.managedArtwork &&
        !_hasCurrentTexture &&
        _url.isNotEmpty &&
        _requestedOwner != _owner) {
      _requestedOwner = _owner;
      final generation = _generation;
      final key = _url;
      // Self-resolve if the parent only updates its foreground artwork later.
      // Defer so callbacks never mutate the tree during build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _generation) return;
        _load(key, generation);
      });
    }
  }

  Future<void> _load(String key, int generation) async {
    final service = BleedArtworkService.instance;
    final provider = BleedArtworkService.providerForUrl(key);
    bool valid() => mounted && generation == _generation && key == _url;
    void ready() {
      if (!valid()) return;
      final texture = service.peekPlayerBackdrop(key);
      if (texture == null) return;
      setState(() {
        _hasCurrentTexture = true;
        _show(_texture(key, texture));
      });
    }

    bool hasCurrentPalette() => _to.id.startsWith('palette:$_owner:');
    void failed() {
      if (valid() && !_hasCurrentTexture && !hasCurrentPalette()) {
        setState(() => _show(ArtMeshLayer.neutral));
      }
    }

    if (provider == null) {
      failed();
      return;
    }
    try {
      final art = await service.load(
        key,
        provider,
        onColorsReady: (_) => ready(),
      );
      if (!valid()) return;
      ready();
      if (!_hasCurrentTexture && art?.playerBackdrop != null) {
        setState(() {
          _hasCurrentTexture = true;
          _show(_texture(key, art!.playerBackdrop!));
        });
      } else if (!_hasCurrentTexture) {
        // A permanent load failure must not leave the previous song forever.
        failed();
      }
    } catch (e) {
      failed();
      debugPrint('BleedBackdrop: $e');
    }
  }

  @override
  void didUpdateWidget(covariant BleedBackdrop old) {
    super.didUpdateWidget(old);
    final oldUrl = old.coverUrl.trim();
    if (old.trackId != widget.trackId || oldUrl != _url) {
      _generation++;
      _requestedOwner = '';
      _hasCurrentTexture = false;
      final sameCover = _url.isNotEmpty && oldUrl == _url;
      _rejectedArt = sameCover ? null : old.art;
      _rejectedPalette = sameCover ? null : List<Color>.of(old.fallbackColors);
    }
    _refresh();
    _syncTicker();
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _motion.dispose();
    CrossfadeController.instance.session.removeListener(_onCrossfadeSession);
    CrossfadeController.instance.progress.removeListener(_onCrossfadeProgress);
    _transition.removeStatusListener(_onTransitionStatus);
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: IgnorePointer(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: PlayerArtworkBackdropPainter(
            motion: _motion,
            transition: _transition,
            from: _from,
            to: _to,
          ),
          willChange: widget.flowEnabled && !_reduceMotion,
        ),
      ),
    ),
  );
}
