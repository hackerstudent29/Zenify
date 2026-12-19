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

  // Texture coordinates are static. Reuse the arrays across every frame
  // of the note, including its release. Only offsets and alpha change.
  late final _WordStrip strip = _WordStrip(rect, ink);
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

class _WordStrip {
  _WordStrip(Rect bounds, ui.Image image)
      : count = (bounds.width / 1.65).ceil().clamp(24, 144).toInt() {
    positions = Float32List((count + 1) * 4);
    uv = Float32List(positions.length);
    ink = Int32List((count + 1) * 2);
    glow = Int32List(ink.length);
    for (var i = 0; i <= count; i++) {
      final u = i / count;
      final j = i * 4;
      positions[j] = positions[j + 2] = bounds.left + bounds.width * u;
      uv[j] = uv[j + 2] = u * image.width;
      uv[j + 3] = image.height.toDouble();
    }
  }

  final int count;
  late final Float32List positions, uv;
  late final Int32List ink, glow;
  final Paint paint = Paint()..filterQuality = FilterQuality.medium;

  void draw(Canvas canvas, ui.ImageShader shader, Int32List colors) {
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangleStrip, positions,
      textureCoordinates: uv, colors: colors,
    );
    try {
      canvas.drawVertices(vertices, BlendMode.modulate, paint..shader = shader);
    } finally {
      vertices.dispose();
    }
  }
}

// A nearly linear change in ink brightness, independent of word length
// once the ramp is about one character wide. Short syllables still finish.
double _fillFeather(double width) => (width * .65).clamp(6.0, 24.0).toDouble();

// Sustained notes light the sung side of the edge. The peak trails the
// sweep so the first muted glyph never lights up before its ink arrives.
const double _haloSigma = 3.6;
double _lightGain(double progress, double strength) =>
    (.53 + .30 * strength) *
    _smoothUnit(progress / .24) *
    (1 - _smoothUnit((progress - .80) / .20));

double _lightTrail(double width) => (width * .68).clamp(24.0, 52.0).toDouble();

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
      final rect = r.inflate(16.0);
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
          Rect.fromLTRB(r.left - 1.5, r.top - 3, r.right + 1.5, r.bottom + 3),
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
              sigmaX: _haloSigma * dpr,
              sigmaY: _haloSigma * dpr,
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
  final strip = texture.strip;
  final feather = _fillFeather(r.width);
  final trail = _lightTrail(r.width);
  final front = p * (r.width + feather) - feather / 2;
  final attack = _smoothUnit(age / math.min(.18, span * .25));
  // Finish returning to the retained baseline before a lead can dim.
  final releaseWindow = math.min(releaseSeconds, span * .19 + .14);
  final release = 1 - _smoothUnit((age - span - .14 + releaseWindow) / releaseWindow);
  final strength = _unitClamp(word.accent);
  final glowGain = _lightGain(p, strength);
  final liftGain = strength * attack * release;
  final width = math.max(1.0, r.width);
  final crestWidth = (width * .28).clamp(14.0, 42.0).toDouble();

  for (var i = 0; i <= strip.count; i++) {
    final j = i * 4;
    final x = strip.positions[j];
    final reading = rtl ? r.right - x : x - r.left;
    final dist = reading - front;
    final u = _unitClamp(reading / width);
    final rise = attack * _smoothUnit((p - u + .38) / .38);
    final z = (reading - p * width) / crestWidth;
    final crest = math.exp(-.5 * z * z) * liftGain;
    final lift = -retainedLift * rise - 1.15 * crest;
    final scale = 1.0 + .043 * crest;
    strip.positions[j + 1] = r.bottom + (bounds.top - r.bottom) * scale + lift;
    strip.positions[j + 3] = r.bottom + (bounds.bottom - r.bottom) * scale + lift;

    // Only the in-glyph coordinate is clamped. The bloom must fade into
    // transparent texture padding instead of forming a hard vertical edge.
    final inkDist = u * width - front;
    final fill = _unitClamp(.5 - inkDist / feather);
    final behind = -dist - feather * .5;
    final light = glowGain * (behind >= 0
        ? 1 - _smoothUnit(behind / trail)
        : _smoothUnit(1 + behind / (feather * .75)));
    final alpha = _kReadyAlpha + (1.0 - _kReadyAlpha) * fill;
    final k = i * 2;
    strip.ink[k] = strip.ink[k + 1] = ((255 * alpha).round() << 24) | 0x00ffffff;
    strip.glow[k] = strip.glow[k + 1] = ((255 * light).round() << 24) | 0x00ffffff;
  }
  if (texture.haloShader != null && glowGain > .002) {
    strip.draw(canvas, texture.haloShader!, strip.glow);
  }
  strip.draw(canvas, texture.inkShader, strip.ink);
}
