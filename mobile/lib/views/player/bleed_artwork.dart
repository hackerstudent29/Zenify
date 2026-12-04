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

/// Apple Music style artwork + backdrop.
///
/// Every cover is decoded ONCE and baked into two small images:
///
///  1. [BleedArtwork.image]  (480 px square)
///     The artwork with its top / bottom edges blurred and feathered into
///     transparency. The centre stays perfectly sharp.
///
///  2. [BleedArtwork.backdrop]  (96 px square)
///     A heavily blurred, slightly more saturated copy. It drives the
///     full-screen fluid backdrop behind EVERYTHING (artwork view, lyrics,
///     queue), and cross-fades whenever the song changes.
///
/// Because all blurring is baked, flying / scaling / docking the cover and the
/// backdrop are plain image draws: no ImageFilter, no BackdropFilter and no
/// saveLayer per frame.

const int _kBakePx = 480;
const int _kBackdropPx = 96;

// smoothstep-ish alpha ramp used for every feather mask
const List<Color> _kRamp = [
  Color(0x00FFFFFF),
  Color(0x1AFFFFFF),
  Color(0x80FFFFFF),
  Color(0xE6FFFFFF),
  Color(0xFFFFFFFF),
];
const List<double> _kRampStops = [0.0, 0.2, 0.5, 0.8, 1.0];

/// Top / bottom feather. Outer: alpha 0 at the edge -> 1 at this fraction.
const double _kFeatherOuter = 0.22;
const double _kSharpFrom = 0.08;
const double _kSharpTo = 0.34;

/// Left / right feather (0 = keep the sides crisp).
const double _kSideOuter = 0.10;
const double _kSideSharpFrom = 0.03;
const double _kSideSharpTo = 0.18;

/// Blur strength of the edge copy (in baked pixels).
const double _kEdgeSigma = 28;

const Color _kFallbackEdge = Color(0xFF2A2A30);

double _smooth01(double x) {
  final v = x.clamp(0.0, 1.0).toDouble();
  return v * v * (3 - 2 * v);
}

// Apple-style saturation 1.32 (lively colours without washing neutrals pink)
const double _kSat = 1.32;
const List<double> _kSatMatrix = [
  (1 - _kSat) * 0.2126 + _kSat,
  (1 - _kSat) * 0.7152,
  (1 - _kSat) * 0.0722,
  0,
  0, //
  (1 - _kSat) * 0.2126,
  (1 - _kSat) * 0.7152 + _kSat,
  (1 - _kSat) * 0.0722,
  0,
  0, //
  (1 - _kSat) * 0.2126,
  (1 - _kSat) * 0.7152,
  (1 - _kSat) * 0.0722 + _kSat,
  0,
  0, //
  0, 0, 0, 1, 0,
];

/// A colour region extracted from the unblurred cover alongside its
/// normalized [0..1] spatial centroid `(dx, dy)` inside the cropped artwork.
@immutable
class BleedRegion {
  const BleedRegion(this.color, this.anchor);
  final Color color;
  final Offset anchor;
}

@immutable
class BleedArtwork {
  const BleedArtwork({
    required this.key,
    required this.image,
    required this.backdrop,
    required this.average,
    required this.scrim,
    this.meshColors = const [],
    this.regions = const [],
  });

  /// The (upgraded) cover url this was baked from.
  final String key;

  /// Square artwork, edges blurred + feathered to transparent.
  final ui.Image image;

  /// Lightly blurred cover copy used to reinforce organic texture in the shader.
  final ui.Image backdrop;

  /// Average colour of the cover (handy for tints).
  final Color average;

  /// Black overlay alpha applied on top of [backdrop]. Brighter covers get a
  /// stronger scrim so white text / controls always stay readable.
  final double scrim;

  /// Regional colours extracted from the cover.
  final List<Color> meshColors;

  /// Up to 4 spatially positioned regions (neutral greys preserved alongside vibrant tones).
  final List<BleedRegion> regions;
}

class _Stats {
  const _Stats(this.average, this.scrim, this.meshColors, this.regions);
  final Color average;
  final double scrim;
  final List<Color> meshColors;
  final List<BleedRegion> regions;
}

class BleedArtworkService {
  BleedArtworkService._();
  static final BleedArtworkService instance = BleedArtworkService._();

  static const int _maxEntries = 16;

  // Evicted images are NOT disposed on purpose: a widget may still be drawing
  // them. They are small and released by the GC.
  final LinkedHashMap<String, BleedArtwork> _cache =
      LinkedHashMap<String, BleedArtwork>();
  final Map<String, Future<BleedArtwork?>> _inflight = {};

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

  /// Bakes (or returns the cached bake of) [key]. Returns null on failure.
  Future<BleedArtwork?> load(
    String key,
    ImageProvider provider, {
    String? fallbackUrl,
  }) {
    final hit = peek(key);
    if (hit != null) return Future.value(hit);
    if (fallbackUrl != null && fallbackUrl.isNotEmpty) {
      final fbHit = peek(fallbackUrl);
      if (fbHit != null) {
        final aliased = BleedArtwork(
          key: key,
          image: fbHit.image,
          backdrop: fbHit.backdrop,
          average: fbHit.average,
          scrim: fbHit.scrim,
          meshColors: fbHit.meshColors,
          regions: fbHit.regions,
        );
        _cache[key] = aliased;
        while (_cache.length > _maxEntries) {
          _cache.remove(_cache.keys.first);
        }
        return Future.value(aliased);
      }
    }
    return _inflight[key] ??= _bake(
      key,
      provider,
      fallbackUrl: fallbackUrl,
    ).whenComplete(() => _inflight.remove(key));
  }

  Future<BleedArtwork?> _bake(
    String key,
    ImageProvider provider, {
    String? fallbackUrl,
  }) async {
    ui.Image? src;
    final fb = fallbackUrl?.trim() ?? '';
    final fbProv = (fb.isNotEmpty && fb != key) ? providerForUrl(fb) : null;

    if (fbProv == null) {
      src = await _decodeWithFallback(provider);
    } else {
      final done = Completer<ui.Image?>();
      var finished = false;
      var remaining = 2;
      Timer? fbTimer;

      void maybeDoneNull() {
        if (!finished && remaining <= 0) {
          finished = true;
          fbTimer?.cancel();
          done.complete(null);
        }
      }

      void resolveWith(ui.Image? img) {
        if (img != null) {
          if (!finished) {
            finished = true;
            fbTimer?.cancel();
            done.complete(img);
          } else {
            img.dispose();
          }
        } else {
          remaining--;
          maybeDoneNull();
        }
      }

      final fbStatus = PaintingBinding.instance.imageCache.statusForKey(fbProv);
      final fbHot = fbStatus.keepAlive || fbStatus.live;

      fbTimer = Timer(
        fbHot ? Duration.zero : const Duration(milliseconds: 120),
        () {
          if (finished) return;
          final Future<ui.Image?> fut = fbHot
              ? _decode(fbProv).then<ui.Image?>((v) => v, onError: (_) => null)
              : _decodeWithFallback(fbProv);
          fut.then(resolveWith, onError: (_) => resolveWith(null));
        },
      );

      _decodeWithFallback(
        provider,
      ).then(resolveWith, onError: (_) => resolveWith(null));
      src = await done.future;
    }

    if (src == null) {
      final candidates = buildCandidateUrls(key, fallback: fallbackUrl);
      for (final cand in candidates) {
        if (cand == key) continue;
        final p = providerForUrl(cand);
        if (p == null) continue;
        try {
          src = await _decodeWithFallback(p);
          if (src != null) break;
        } catch (_) {}
      }
    }
    if (src == null) return null;

    try {
      final art = await _render(key, src);
      _cache[key] = art;
      if (fallbackUrl != null && fallbackUrl.isNotEmpty) {
        _cache[fallbackUrl] = art;
      }
      while (_cache.length > _maxEntries) {
        _cache.remove(_cache.keys.first);
      }
      return art;
    } catch (e) {
      debugPrint('BleedArtwork: fast bake failed ($e)');
    } finally {
      src.dispose();
    }
    return null;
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
        return await _decode(provider);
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
        if (!completer.isCompleted) completer.complete(info.image.clone());
        stream.removeListener(listener);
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
        final raw = rgbaBytes ??
            (await src.toByteData(format: ui.ImageByteFormat.rawRgba))
                ?.buffer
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
    final byteData = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgbaBytes = byteData?.buffer.asUint8List();

    // centre-crop to a square ("cover"), trimming letterbox bars on 4:3/16:9 thumbs
    final srcRect = await computeContentSquare(src, rgbaBytes: rgbaBytes);

    // Bake backdrop and full-size artwork in parallel for 2x faster completion:
    final results = await Future.wait([
      _bakeBackdrop(src, srcRect),
      _bakeArtwork(src, srcRect),
    ]);
    final backdrop = results[0];
    final artwork = results[1];
    final stats = await _analyse(src, srcRect, rgbaBytes: rgbaBytes);

    if (kDebugMode) {
      final regLog = stats.regions
          .map(
            (r) =>
                '#${r.color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}@(${r.anchor.dx.toStringAsFixed(2)},${r.anchor.dy.toStringAsFixed(2)})',
          )
          .join(', ');
      debugPrint(
        '[BleedArtwork] baked key=$key src=${src.width}x${src.height} crop=${srcRect.left.round()},${srcRect.top.round()},${srcRect.width.round()}x${srcRect.height.round()} scrim=${stats.scrim.toStringAsFixed(2)} regions=[$regLog]',
      );
    }

    return BleedArtwork(
      key: key,
      image: artwork,
      backdrop: backdrop,
      average: stats.average,
      scrim: stats.scrim,
      meshColors: stats.meshColors,
      regions: stats.regions,
    );
  }

  @visibleForTesting
  Future<List<BleedRegion>> extractRegionsForTest(ui.Image src) async {
    final byteData = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgbaBytes = byteData?.buffer.asUint8List();
    final srcRect = await computeContentSquare(src, rgbaBytes: rgbaBytes);
    final stats = await _analyse(src, srcRect, rgbaBytes: rgbaBytes);
    return stats.regions;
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

  Future<ui.Image> _bakeBackdrop(ui.Image src, Rect srcRect) async {
    const s = _kBackdropPx * 1.0;
    const rect = Rect.fromLTWH(0, 0, s, s);
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, rect);

    canvas.saveLayer(
      rect,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 11,
          sigmaY: 11,
          tileMode: TileMode.clamp,
        ),
    );
    canvas.drawImageRect(
      src,
      srcRect,
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = const ColorFilter.matrix(_kSatMatrix),
    );
    canvas.restore();

    final pic = rec.endRecording();
    final img = await pic.toImage(_kBackdropPx, _kBackdropPx);
    pic.dispose();
    return img;
  }

  static Color _tuneRegionColor(Color raw) {
    final hsl = HSLColor.fromColor(raw);
    if (hsl.saturation < 0.18) {
      // Preserve neutral greys/charcoals while gently softening glaring whites
      return hsl.withLightness(hsl.lightness.clamp(0.18, 0.50)).toColor();
    }
    return hsl
        .withSaturation((hsl.saturation * 1.32).clamp(0.45, 0.96))
        .withLightness(hsl.lightness.clamp(0.20, 0.54))
        .toColor();
  }

  static double _rgbDist(Color a, Color b) {
    final dr = a.r - b.r;
    final dg = a.g - b.g;
    final db = a.b - b.b;
    return math.sqrt(dr * dr + dg * dg + db * db);
  }

  static bool _sameColorFamily(Color a, Color b) {
    final ha = HSLColor.fromColor(a);
    final hb = HSLColor.fromColor(b);
    final na = ha.saturation < 0.16;
    final nb = hb.saturation < 0.16;
    // Never merge neutral greys/charcoals into chromatic hues (e.g. red)
    if (na != nb) return false;
    if (na && nb) {
      return (ha.lightness - hb.lightness).abs() < 0.16;
    }
    var dh = (ha.hue - hb.hue).abs();
    dh = math.min(dh, 360.0 - dh);
    return dh < 26.0 && (ha.lightness - hb.lightness).abs() < 0.18;
  }

  /// Extracts average colour, scrim, and 4 spatially positioned regions BEFORE
  /// any heavy blur — preserving meaningful neutral clusters (warm grey jackets,
  /// skin/cream highlights) alongside dominant chromatic areas.
  Future<_Stats> _analyse(
    ui.Image src,
    Rect srcRect, {
    Uint8List? rgbaBytes,
  }) async {
    Uint8List? b = rgbaBytes;
    if (b == null) {
      final data = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
      b = data?.buffer.asUint8List();
    }
    if (b == null) {
      const fbRegions = [
        BleedRegion(_kFallbackEdge, Offset(0.25, 0.30)),
        BleedRegion(_kFallbackEdge, Offset(0.75, 0.45)),
        BleedRegion(_kFallbackEdge, Offset(0.30, 0.78)),
        BleedRegion(_kFallbackEdge, Offset(0.72, 0.78)),
      ];
      return const _Stats(_kFallbackEdge, 0.45, [_kFallbackEdge], fbRegions);
    }
    final iw = src.width;
    final ih = src.height;

    final startX = srcRect.left.round().clamp(0, iw - 1);
    final endX = srcRect.right.round().clamp(startX + 1, iw);
    final startY = srcRect.top.round().clamp(0, ih - 1);
    final endY = srcRect.bottom.round().clamp(startY + 1, ih);
    final spanX = math.max(1, endX - startX);
    final spanY = math.max(1, endY - startY);
    final step = math.max(2, (spanX / 36).round());

    var r = 0.0, g = 0.0, bl = 0.0;
    var n = 0;

    final buckets =
        <int, ({double r, double g, double b, double sx, double sy, int count})>{};

    for (var y = startY; y < endY; y += step) {
      final ny = ((y - startY) / spanY).clamp(0.0, 1.0);
      for (var x = startX; x < endX; x += step) {
        final idx = (y * iw + x) * 4;
        if (idx + 3 >= b.length) break;
        if (b[idx + 3] < 16) continue;
        final pr = b[idx].toDouble();
        final pg = b[idx + 1].toDouble();
        final pb = b[idx + 2].toDouble();
        final nx = ((x - startX) / spanX).clamp(0.0, 1.0);
        r += pr;
        g += pg;
        bl += pb;
        n++;

        final key =
            ((b[idx] >> 4) << 8) | ((b[idx + 1] >> 4) << 4) | (b[idx + 2] >> 4);
        final prev = buckets[key];
        if (prev == null) {
          buckets[key] = (r: pr, g: pg, b: pb, sx: nx, sy: ny, count: 1);
        } else {
          buckets[key] = (
            r: prev.r + pr,
            g: prev.g + pg,
            b: prev.b + pb,
            sx: prev.sx + nx,
            sy: prev.sy + ny,
            count: prev.count + 1,
          );
        }
      }
    }

    if (n == 0) {
      const fbRegions = [
        BleedRegion(_kFallbackEdge, Offset(0.25, 0.30)),
        BleedRegion(_kFallbackEdge, Offset(0.75, 0.45)),
        BleedRegion(_kFallbackEdge, Offset(0.30, 0.78)),
        BleedRegion(_kFallbackEdge, Offset(0.72, 0.78)),
      ];
      return const _Stats(_kFallbackEdge, 0.45, [_kFallbackEdge], fbRegions);
    }

    final avg = Color.fromARGB(
      255,
      (r / n).round().clamp(0, 255),
      (g / n).round().clamp(0, 255),
      (bl / n).round().clamp(0, 255),
    );
    final lum = (0.2126 * r + 0.7152 * g + 0.0722 * bl) / (n * 255.0);
    final k = (lum / 0.8).clamp(0.0, 1.0);
    final scrim = 0.30 + 0.34 * (k * k * (3 - 2 * k));

    final rawList = buckets.values.map((e) {
      final c = Color.fromARGB(
        255,
        (e.r / e.count).round().clamp(0, 255),
        (e.g / e.count).round().clamp(0, 255),
        (e.b / e.count).round().clamp(0, 255),
      );
      return (
        color: c,
        sx: e.sx,
        sy: e.sy,
        count: e.count,
      );
    }).toList()..sort((a, c) => c.count.compareTo(a.count));

    final clusters =
        <({Color color, double sx, double sy, int count})>[];
    for (final entry in rawList) {
      var merged = false;
      for (var i = 0; i < clusters.length; i++) {
        if (_sameColorFamily(clusters[i].color, entry.color)) {
          final existing = clusters[i];
          final total = existing.count + entry.count;
          final mixed = Color.lerp(
            existing.color,
            entry.color,
            entry.count / total,
          )!;
          clusters[i] = (
            color: mixed,
            sx: existing.sx + entry.sx,
            sy: existing.sy + entry.sy,
            count: total,
          );
          merged = true;
          break;
        }
      }
      if (!merged) {
        clusters.add(entry);
      }
    }

    final scored = clusters.map((c) {
      final hsl = HSLColor.fromColor(c.color);
      final lightWeight =
          0.45 + (1.0 - ((hsl.lightness - 0.45).abs() * 1.4).clamp(0.0, 0.8));
      final score = c.count * (0.45 + hsl.saturation * 1.4) * lightWeight;
      final anchor = Offset(
        (c.sx / c.count).clamp(0.12, 0.88),
        (c.sy / c.count).clamp(0.12, 0.88),
      );
      return (
        raw: c.color,
        tuned: _tuneRegionColor(c.color),
        hsl: hsl,
        anchor: anchor,
        count: c.count,
        score: score,
      );
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    final picked = <({Color tuned, Color raw, Offset anchor})>[];
    if (scored.isNotEmpty) {
      picked.add((
        tuned: scored.first.tuned,
        raw: scored.first.raw,
        anchor: scored.first.anchor,
      ));
    }

    // Explicitly preserve a meaningful neutral region (e.g. warm grey jacket)
    // alongside a chromatic primary so minor background shades don't crowd it out.
    final minNeutralCount = math.max(2, (n * 0.035).round());
    if (picked.isNotEmpty) {
      final neutralCandidate = scored.where((c) {
        if (c.count < minNeutralCount) return false;
        if (c.hsl.saturation >= 0.22) return false;
        return _rgbDist(c.raw, picked.first.raw) >= 0.14;
      }).toList()..sort((a, b) => b.count.compareTo(a.count));

      if (neutralCandidate.isNotEmpty) {
        final nc = neutralCandidate.first;
        picked.add((tuned: nc.tuned, raw: nc.raw, anchor: nc.anchor));
      }
    }

    // Fill remaining slots (up to 4) with distinct chromatic or contrasting regions.
    final minOtherCount = math.max(2, (n * 0.025).round());
    for (final c in scored) {
      if (picked.length >= 4) break;
      if (c.count < minOtherCount) continue;
      final alreadyClose = picked.any(
        (p) => _sameColorFamily(p.raw, c.raw) || _rgbDist(p.raw, c.raw) < 0.14,
      );
      if (alreadyClose) continue;
      picked.add((tuned: c.tuned, raw: c.raw, anchor: c.anchor));
    }

    // Ensure every picked region has a visually broad spatial anchor and we always have 4 regions.
    const defaultAnchors = [
      Offset(0.24, 0.28),
      Offset(0.78, 0.46),
      Offset(0.28, 0.78),
      Offset(0.74, 0.80),
    ];
    final regions = <BleedRegion>[];
    for (var i = 0; i < picked.length; i++) {
      var anchor = picked[i].anchor;
      for (var j = 0; j < regions.length; j++) {
        if ((anchor - regions[j].anchor).distance < 0.28) {
          // Push overlapping centroids slightly toward their natural screen quadrant
          anchor = Offset.lerp(anchor, defaultAnchors[i], 0.55)!;
        }
      }
      regions.add(BleedRegion(picked[i].tuned, anchor));
    }
    if (regions.isEmpty) {
      regions.add(BleedRegion(_tuneRegionColor(avg), defaultAnchors[0]));
    }
    while (regions.length < 4) {
      final idx = regions.length;
      final base = regions.first.color;
      final hsl = HSLColor.fromColor(base);
      final Color derived;
      if (idx == 1) {
        // Luminous highlight pool (capped so bright covers still stay readable)
        derived = hsl
            .withHue((hsl.hue + 14) % 360)
            .withLightness((hsl.lightness + 0.16).clamp(0.42, 0.56))
            .toColor();
      } else if (idx == 2) {
        // Deep rich velvet shadow pool
        derived = hsl
            .withHue((hsl.hue - 14 + 360) % 360)
            .withSaturation((hsl.saturation * 1.15).clamp(0.0, 0.95))
            .withLightness((hsl.lightness - 0.16).clamp(0.13, 0.26))
            .toColor();
      } else {
        // Analog accent pool
        derived = hsl
            .withHue((hsl.hue + 28) % 360)
            .withLightness((hsl.lightness + 0.05).clamp(0.26, 0.48))
            .toColor();
      }
      regions.add(BleedRegion(derived, defaultAnchors[idx]));
    }

    // Universal dynamic-range guarantee: ensure every song has both a
    // luminous highlight and a deep shadow pool so no cover looks flat.
    var minIdx = 0;
    var maxIdx = 0;
    var minL = HSLColor.fromColor(regions[0].color).lightness;
    var maxL = minL;
    for (var i = 1; i < regions.length; i++) {
      final l = HSLColor.fromColor(regions[i].color).lightness;
      if (l < minL) {
        minL = l;
        minIdx = i;
      }
      if (l > maxL) {
        maxL = l;
        maxIdx = i;
      }
    }
    if ((maxL - minL) < 0.20) {
      if (minIdx == maxIdx) minIdx = (maxIdx + 2) % regions.length;
      final hiHsl = HSLColor.fromColor(regions[maxIdx].color);
      regions[maxIdx] = BleedRegion(
        hiHsl
            .withLightness((hiHsl.lightness + 0.12).clamp(0.42, 0.56))
            .toColor(),
        regions[maxIdx].anchor,
      );
      final loHsl = HSLColor.fromColor(regions[minIdx].color);
      regions[minIdx] = BleedRegion(
        loHsl
            .withLightness((loHsl.lightness - 0.14).clamp(0.13, 0.26))
            .toColor(),
        regions[minIdx].anchor,
      );
    }

    final meshColors = regions.map((e) => e.color).toList();
    return _Stats(avg, scrim, meshColors, regions);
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
  });

  final BleedArtwork? art;
  final Widget plain;
  final Animation<double> dock;
  final Animation<double> sheet;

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
        final bakedO = art == null ? 0.0 : appear * settled * undocked;
        final featherStrength = (settled * undocked).clamp(0.0, 1.0);
        final plainOpacity = (1 - bakedO).clamp(0.0, 1.0);

        Widget? plainChild = plain;
        // Before the baked bleed image finishes on first click, feather the
        // edges of `plain` so it never shows hard un-bled edges.
        if (plain != null && bakedO < 0.99 && featherStrength > 0.01) {
          plainChild = ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => ui.Gradient.linear(
              Offset(0, bounds.top),
              Offset(0, bounds.bottom),
              [
                Color.lerp(Colors.white, Colors.transparent, featherStrength)!,
                Colors.white,
                Colors.white,
                Color.lerp(Colors.white, Colors.transparent, featherStrength)!,
              ],
              const [0.0, _kFeatherOuter, 1.0 - _kFeatherOuter, 1.0],
            ),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => ui.Gradient.linear(
                Offset(bounds.left, 0),
                Offset(bounds.right, 0),
                [
                  Color.lerp(Colors.white, Colors.transparent, featherStrength)!,
                  Colors.white,
                  Colors.white,
                  Color.lerp(Colors.white, Colors.transparent, featherStrength)!,
                ],
                const [0.0, _kSideOuter, 1.0 - _kSideOuter, 1.0],
              ),
              child: plain,
            ),
          );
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

class ArtMeshShader {
  static ui.FragmentProgram? _program;
  static bool get ready => _program != null;

  static Future<void> load() async {
    _program ??= await ui.FragmentProgram.fromAsset('shaders/artmesh.frag');
  }

  /// One FragmentShader per painter: two layers crossfade, each owns its image.
  static ui.FragmentShader? create() => _program?.fragmentShader();
}

class _FlowPainter extends CustomPainter {
  _FlowPainter(
    this.shader,
    this.image,
    this.phase,
    this.beat,
    this.scrim,
  ) : super(repaint: Listenable.merge([phase, beat]));

  final ui.FragmentShader shader;
  final ui.Image image;
  final ValueListenable<double> phase; // radians (unbounded is fine, we wrap here)
  final ValueListenable<double> beat;
  final double scrim;

  @override
  void paint(Canvas canvas, Size size) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, phase.value % (2 * math.pi)) // shader uses integer harmonics only
      ..setFloat(3, beat.value.clamp(0.0, 1.0))
      ..setFloat(4, (scrim * 0.46).clamp(0.08, 0.36))
      ..setImageSampler(0, image);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _FlowPainter o) =>
      o.image != image || o.scrim != scrim;
}

class _FallbackFlowPainter extends CustomPainter {
  _FallbackFlowPainter(this.image, this.regions, this.base, this.scrim);
  final ui.Image image;
  final List<BleedRegion> regions;
  final Color base;
  final double scrim;

  @override
  void paint(Canvas canvas, Size size) {
    final bg = regions.isNotEmpty ? regions.first.color : base;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final shortest = size.shortestSide;
    for (final reg in regions) {
      final center = Offset(
        size.width * reg.anchor.dx,
        size.height * reg.anchor.dy,
      );
      final r = shortest * 1.15;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            r,
            [
              reg.color.withValues(alpha: 0.92),
              reg.color.withValues(alpha: 0.55),
              reg.color.withValues(alpha: 0.0),
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: (scrim * 0.30).clamp(0.08, 0.24)),
    );
  }

  @override
  bool shouldRepaint(covariant _FallbackFlowPainter o) =>
      o.image != image ||
      o.base != base ||
      o.scrim != scrim ||
      !listEquals(o.regions, regions);
}

class _Layer {
  const _Layer(this.id, this.widget, {this.isArt = false});
  final String id;
  final Widget widget;
  final bool isArt; // built from a baked cover (can be held while a new bakes)

  static final ValueNotifier<double> _staticZero = ValueNotifier<double>(0.0);

  factory _Layer.of(
    BleedArtwork? art,
    List<Color> fallback,
    ValueListenable<double>? phase,
    ValueListenable<double> beat,
  ) {
    if (art != null) {
      final regions = art.regions.isNotEmpty
          ? art.regions
          : [
              BleedRegion(art.average, const Offset(0.24, 0.28)),
              BleedRegion(art.average, const Offset(0.78, 0.46)),
              BleedRegion(art.average, const Offset(0.28, 0.78)),
              BleedRegion(art.average, const Offset(0.74, 0.80)),
            ];
      if (kDebugMode) {
        debugPrint(
          '[BleedLayer] art!=null key=${art.key} shaderReady=${ArtMeshShader.ready} flow=${phase != null} regions=${regions.length}',
        );
      }
      if (ArtMeshShader.ready) {
        final tag = '${phase != null ? 'flow' : 'art'}:${art.key}';
        return _Layer(
          tag,
          KeyedSubtree(
            key: ValueKey(tag),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: _FlowPainter(
                  ArtMeshShader.create()!,
                  art.backdrop,
                  phase ?? _staticZero,
                  phase != null ? beat : _staticZero,
                  art.scrim,
                ),
              ),
            ),
          ),
          isArt: true,
        );
      }
      final tag = 'fb-art:${art.key}';
      return _Layer(
        tag,
        KeyedSubtree(
          key: ValueKey(tag),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _FallbackFlowPainter(
                art.backdrop,
                regions,
                art.average,
                art.scrim,
              ),
            ),
          ),
        ),
        isArt: true,
      );
    }
    if (kDebugMode) {
      debugPrint('[BleedLayer] art==null fallbackColors=${fallback.length}');
    }
    // constant id: palette colours arriving later morph in, no extra crossfade
    return _Layer(
      'fb',
      KeyedSubtree(
        key: const ValueKey('fb'),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 500),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: fallback,
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen blurred backdrop of the current cover. On a track change the
/// OLD backdrop stays until the new cover is baked, then crossfades ONCE.
class BleedBackdrop extends StatefulWidget {
  const BleedBackdrop({
    super.key,
    this.coverUrl = '',
    this.trackId = '',
    required this.art,
    required this.fallback,
    this.pending = false,
    this.flow = true,
    this.isPlaying = true,
    this.beatReactive = false,
    this.spectrumStream,
    this.positionNotifier,
    this.duration,
    this.paused,
  });

  final String coverUrl;
  final String trackId;
  final BleedArtwork? art;

  /// At least two colours, used only while nothing has been baked yet.
  final List<Color> fallback;

  /// true while [art] is still being baked: keeps the current backdrop.
  final bool pending;

  final bool flow;
  final bool isPlaying;
  final bool beatReactive;
  final Stream<List<double>>? spectrumStream;
  final ValueListenable<Duration>? positionNotifier;
  final Duration? duration;

  /// While this returns true the drift is frozen (sheet is moving).
  final bool Function()? paused;

  @override
  State<BleedBackdrop> createState() => _BleedBackdropState();
}

class _BleedBackdropState extends State<BleedBackdrop>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: 1,
  );
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _phaseNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _beatNotifier = ValueNotifier<double>(0.0);
  StreamSubscription<List<double>>? _spectrumSub;
  double _phase = 0.0; // radians, unbounded
  double _speed = 1.0;
  double _beat = 0.0;
  double _beatTarget = 0.0;
  double _beatAvg = 0.0;
  Duration? _lastTick;
  bool _xfSynced = false;
  bool _appActive = true;
  String _activeTrackId = '';
  String _activeCoverUrl = '';

  late _Layer _to = _makeLayer();
  _Layer? _from;

  _Layer _makeLayer() => _Layer.of(
    widget.art,
    widget.fallback,
    widget.flow ? _phaseNotifier : null,
    _beatNotifier,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeTrackId = widget.trackId;
    _activeCoverUrl = widget.coverUrl;
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _from = null;
    });
    CrossfadeController.instance.session.addListener(_onXfSession);
    _syncTicker();
    _syncSpectrum();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appActive == active) return;
    _appActive = active;
    _syncTicker();
    _syncSpectrum();
  }

  void _syncSpectrum() {
    final want =
        _appActive &&
        widget.beatReactive &&
        widget.flow &&
        widget.isPlaying &&
        widget.spectrumStream != null;
    if (!want) {
      _spectrumSub?.cancel();
      _spectrumSub = null;
      _beatTarget = 0.0;
      if (!widget.beatReactive) {
        _beat = 0;
        _beatAvg = 0;
        _beatNotifier.value = 0;
      }
      return;
    }
    if (_spectrumSub != null) return;
    _spectrumSub = widget.spectrumStream!.listen((bands) {
      if (!mounted || bands.isEmpty) return;
      double avg(int a, int b) {
        final e = math.min(b, bands.length), s = math.min(a, e);
        if (e <= s) return 0.0;
        var sum = 0.0;
        for (var i = s; i < e; i++) {
          sum += bands[i];
        }
        return (sum / (e - s)).clamp(0.0, 1.0);
      }

      final lvl = avg(0, 6) * 0.65 + avg(8, 24) * 0.35;
      _beatAvg = _beatAvg == 0 ? lvl : _beatAvg * 0.94 + lvl * 0.06;
      final onset = ((lvl - _beatAvg * 0.96) * 5.2).clamp(0.0, 1.0);
      final next = (onset * 0.72 + lvl * 0.28).clamp(0.0, 1.0);
      _beatTarget = math.max(_beatTarget, next);
    }, onError: (_) => _beatTarget = 0.0);
  }

  void _onXfSession() {
    if (_xfSynced &&
        CrossfadeController.instance.session.value == null &&
        mounted) {
      setState(() {
        _xfSynced = false;
        _from = null;
      });
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final last = _lastTick;
    _lastTick = elapsed;
    if (last == null) return;
    if (widget.paused?.call() ?? false) return;

    final dt = ((elapsed - last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    if (dt <= 0) return;

    // beat envelope: snappy attack, smooth musical release, frame-rate independent
    final reactive = widget.beatReactive && widget.isPlaying;
    final tgt = reactive ? _beatTarget : 0.0;
    final rate = tgt > _beat ? 24.0 : 5.5;
    _beat += (tgt - _beat) * (1 - math.exp(-rate * dt));
    _beatTarget *= math.exp(-8.0 * dt); // peaks decay, don't hang

    // speed: constant, only play/pause eases. NO beat, NO progress modulation.
    final speedTarget = widget.isPlaying ? 1.0 : 0.35;
    _speed += (speedTarget - _speed) * (1 - math.exp(-2.0 * dt));

    _phase += dt * 2 * math.pi / 22.0 * _speed; // 22 s seamless fluid sweep

    _phaseNotifier.value = _phase; // every vsync, no throttle
    _beatNotifier.value = _beat;

    if (!widget.isPlaying && _beat <= 0.002 && _beatTarget <= 0.002) {
      _beat = 0.0;
      _beatTarget = 0.0;
      _beatNotifier.value = 0.0;
      _syncTicker();
    }
  }

  void _syncTicker() {
    final shouldRun =
        _appActive &&
        widget.flow &&
        (widget.isPlaying || _beat > 0.002 || _beatTarget > 0.002);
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
    if (!_ticker.muted &&
        _from != null &&
        !_c.isAnimating &&
        !_xfSynced &&
        _c.value < 1) {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(BleedBackdrop old) {
    super.didUpdateWidget(old);
    _syncTicker();
    if (old.beatReactive != widget.beatReactive ||
        old.flow != widget.flow ||
        old.isPlaying != widget.isPlaying ||
        old.spectrumStream != widget.spectrumStream) {
      _syncSpectrum();
    }

    final bool songChanged =
        (widget.trackId.isNotEmpty && widget.trackId != _activeTrackId) ||
        (widget.coverUrl.isNotEmpty && widget.coverUrl != _activeCoverUrl);

    if (songChanged) {
      _activeTrackId = widget.trackId;
      _activeCoverUrl = widget.coverUrl;
    }

    if (songChanged && widget.art == null && !widget.pending) {
      final next = _Layer.of(
        null,
        widget.fallback,
        widget.flow ? _phaseNotifier : null,
        _beatNotifier,
      );
      if (_ticker.muted) {
        _from = null;
        _to = next;
        _c.value = 1;
      } else {
        _from = _to;
        _to = next;
        _c.forward(from: 0);
      }
      return;
    }

    // Next cover still baking: keep what is on screen
    if (widget.art == null && widget.pending && _to.isArt) {
      return;
    }

    final next = _makeLayer();
    if (next.id == _to.id) {
      if (!next.isArt) _to = next; // fallback: refresh colours smoothly
      return;
    }
    if (_ticker.muted) {
      // sheet is hidden: swap silently so no crossfade plays on next open
      _from = null;
      _to = next;
      _c.value = 1;
      return;
    }
    _from = _to;
    _to = next;
    _c.duration = Duration(milliseconds: !_from!.isArt && next.isArt ? 240 : 450);
    if (CrossfadeController.instance.session.value != null) {
      _xfSynced = true;
      _c.value = 1; // progress comes from the crossfade clock
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _spectrumSub?.cancel();
    _spectrumSub = null;
    CrossfadeController.instance.session.removeListener(_onXfSession);
    _ticker.dispose();
    _beatNotifier.dispose();
    _phaseNotifier.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _c,
          CrossfadeController.instance.progress,
        ]),
        builder: (_, _) {
          final xf = CrossfadeController.instance;
          final s = xf.session.value;
          final t = (_xfSynced && s != null)
              ? CrossfadeCurves.visual(s.style, xf.progress.value).$2
              : Curves.easeInOut.transform(_c.value);
          final from = _from;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (from != null && (_xfSynced || _c.value < 1)) from.widget,
              Opacity(opacity: t, child: _to.widget),
            ],
          );
        },
      ),
    );
  }
}
