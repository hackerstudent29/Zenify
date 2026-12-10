part of '../lyrics_sheet.dart';

// Prepared only for the current / next two lyric rows. The foreground texture
// keeps the shaped word intact; the glow is blurred once, not each frame.
class _WaveTexture {
  _WaveTexture(this.rect, this.ink, this.halo)
      : inkShader = ui.ImageShader(
          ink,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.medium,
        ),
        haloShader = halo == null
            ? null
            : ui.ImageShader(
                halo,
                TileMode.clamp,
                TileMode.clamp,
                Matrix4.identity().storage,
                filterQuality: FilterQuality.medium,
              );

  final Rect rect;
  final ui.Image ink;
  final ui.Image? halo;
  final ui.ImageShader inkShader;
  final ui.ImageShader? haloShader;

  void dispose() {
    inkShader.dispose();
    haloShader?.dispose();
    ink.dispose();
    halo?.dispose();
  }
}

class _WaveCache extends ChangeNotifier {
  final Map<_PhraseWord, _WaveTexture> textures = {};
  final Set<_PhraseWord> skipped = {};
  bool _started = false;
  bool _disposed = false;
  int _generation = 0;

  void prepare(TextPainter painter, List<_PhraseWord> words, double dpr) {
    if (_started || _disposed) return;
    _started = true;
    final generation = ++_generation;
    unawaited(
      _prepare(painter, words, dpr.clamp(1.5, 3.0).toDouble(), generation),
    );
  }

  Future<void> _prepare(
    TextPainter painter,
    List<_PhraseWord> words,
    double dpr,
    int generation,
  ) async {
    for (final word in words) {
      if (_disposed || generation != _generation) return;
      if (word.accent < .18 || word.boxes.length != 1) continue;
      final r = word.boxes.first.toRect();
      if (r.isEmpty) continue;
      // Transparent padding accommodates the blurred halo and edge sampling.
      final rect = r.inflate(7.0);
      final w = (rect.width * dpr).ceil();
      final h = (rect.height * dpr).ceil();
      if (w <= 0 || h <= 0 || w > 2048 || h > 512) continue;
      ui.Image? ink;
      ui.Image? halo;
      try {
        final recorder = ui.PictureRecorder();
        final c = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        );
        c.scale(w / rect.width, h / rect.height);
        c.translate(-rect.left, -rect.top);
        c.clipRect(
          Rect.fromLTRB(r.left - 1.5, rect.top, r.right + 1.5, rect.bottom),
        );
        painter.paint(c, Offset.zero);
        final picture = recorder.endRecording();
        try {
          ink = await picture.toImage(w, h);
        } finally {
          picture.dispose();
        }
        if (_disposed || generation != _generation) return;
        final recorder2 = ui.PictureRecorder();
        final c2 = Canvas(recorder2);
        c2.drawImage(
          ink,
          Offset.zero,
          Paint()
            ..imageFilter = ImageFilter.blur(
              sigmaX: 1.8 * dpr,
              sigmaY: 1.8 * dpr,
            ),
        );
        final picture2 = recorder2.endRecording();
        try {
          halo = await picture2.toImage(w, h);
        } finally {
          picture2.dispose();
        }
        if (_disposed || generation != _generation) return;
        textures[word] = _WaveTexture(rect, ink, halo);
        ink = null;
        halo = null; // ownership transferred
        notifyListeners();
      } catch (_) {
        // A failed bake must not prevent normal karaoke rendering.
      } finally {
        ink?.dispose();
        halo?.dispose();
      }
    }
  }

  // Keep only the current and nearby lines prepared, not the entire song.
  void release() {
    ++_generation;
    _started = false;
    for (final texture in textures.values) {
      texture.dispose();
    }
    textures.clear();
    skipped.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    release();
    super.dispose();
  }
}

// Continuous strip mesh: no isolated letter clips or paragraph redraws.
// All strips share edge vertices, so the word cannot tear between glyphs.
void _drawWaveMesh(
  Canvas canvas,
  _WaveTexture texture,
  _PhraseWord word,
  double progress,
  double age,
  double span,
  double releaseSeconds,
  double retainedLift,
) {
  final box = word.boxes.first;
  final r = box.toRect();
  final bounds = texture.rect;
  final rtl = box.direction == TextDirection.rtl;
  final p = _unitClamp(progress);
  final longNote = _smoothUnit((span - 1.5) / 2.5);
  final attack = _smoothUnit(age / math.min(.20, span * .32));
  final release = 1.0 - _smoothUnit((age - span) / releaseSeconds);
  final gain = word.accent * (1.0 - .32 * longNote);
  final feather = (r.width * .28).clamp(5.0, 28.0).toDouble();
  final front = -feather / 2 + p * (r.width + feather);
  final glowEnvelope =
      _smoothUnit(p / .10) * (1.0 - _smoothUnit((p - .84) / .16));
  final glowStrength = .085 * gain * glowEnvelope;
  final strips = (bounds.width / 2.8).ceil().clamp(18, 48).toInt();
  final positions = <Offset>[];
  final uv = <Offset>[];
  final inkColors = <Color>[];
  final glowColors = <Color>[];
  final indices = <int>[];
  for (var i = 0; i <= strips; i++) {
    final q = i / strips;
    final x = bounds.left + bounds.width * q;
    final ux = _unitClamp((x - r.left) / r.width);
    final u = rtl ? 1.0 - ux : ux;
    final readingX = u * r.width;
    // Retained, monotonic elevation. It reaches the normal completed baseline
    // at p=1 and never falls back to zero at the end of the word.
    final rise = attack * _smoothUnit((p - u + .45) / .45);
    final lift = -retainedLift * rise;
    final d = (u - p) / (.31 + .07 * longNote);
    final crest = math.exp(-.5 * d * d);
    // Only the elastic stretch is temporary; it releases to scale=1.
    final scaleY = 1.0 + .070 * gain * attack * release * crest;
    final dist = readingX - front;
    final lit = 1.0 - _smoothUnit((dist + feather / 2) / feather);
    final alpha = .20 + .80 * lit;
    final gd = (dist + feather * .18) / (feather * .62);
    final glow = glowStrength * math.exp(-.5 * gd * gd);
    final inkColor = Colors.white.withValues(alpha: _unitClamp(alpha));
    final glowColor = Colors.white.withValues(alpha: _unitClamp(glow));
    for (final y in [bounds.top, bounds.bottom]) {
      positions.add(Offset(x, r.bottom + (y - r.bottom) * scaleY + lift));
      uv.add(
        Offset(
          q * texture.ink.width,
          y == bounds.top ? 0.0 : texture.ink.height.toDouble(),
        ),
      );
      inkColors.add(inkColor);
      glowColors.add(glowColor);
    }
    if (i < strips) {
      final a = i * 2;
      indices.addAll([a, a + 1, a + 2, a + 1, a + 3, a + 2]);
    }
  }
  void draw(ui.ImageShader shader, List<Color> colors) {
    final vertices = ui.Vertices(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: uv,
      colors: colors,
      indices: indices,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      Paint()
        ..shader = shader
        ..color = Colors.white
        ..filterQuality = FilterQuality.medium,
    );
  }

  // Both draws use exactly the same geometry, so the halo cannot detach.
  if (texture.haloShader != null && glowStrength > .002) {
    draw(texture.haloShader!, glowColors);
  }
  draw(texture.inkShader, inkColors);
}
