// Optional Flutter tests. When moving this to test/, adjust the relative import.
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/player/artmesh_background.dart';
import 'package:mobile/views/player/player_artwork_backdrop.dart';

Future<ui.Image> _cover(
  Color base, {
  Color? accent,
  Rect accentRect = const Rect.fromLTWH(40, 40, 24, 24),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 64, 64), Paint()..color = base);
  if (accent != null) {
    canvas.drawRect(accentRect, Paint()..color = accent);
  }
  final picture = recorder.endRecording();
  try { return await picture.toImage(64, 64); } finally { picture.dispose(); }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('interrupted transition retains the visible weight mixture', () {
    const a = ArtMeshLayer('a');
    const b = ArtMeshLayer('b');
    const c = ArtMeshLayer('c');
    final ab = artMeshBlend(const [ArtMeshWeight(a, 1)], b, .25);
    final abc = artMeshBlend(ab, c, .4);
    final weights = {for (final e in abc) e.layer.id: e.weight};
    expect(weights['a'], closeTo(.45, 1e-9));
    expect(weights['b'], closeTo(.15, 1e-9));
    expect(weights['c'], closeTo(.4, 1e-9));
  });

  test('grey artwork produces no synthetic chromatic colours', () async {
    final image = await _cover(const Color(0xFF333333), accent: const Color(0xFFCCCCCC));
    final field = await ArtMeshField.fromArtwork(image, const Rect.fromLTWH(0,0,64,64));
    try {
      final bytes = (await field.image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      for (var i=0;i<bytes.lengthInBytes;i+=4) {
        expect(bytes.getUint8(i), bytes.getUint8(i+1));
        expect(bytes.getUint8(i+1), bytes.getUint8(i+2));
        expect(bytes.getUint8(i+3), 255);
      }
      expect(field.weights.fold<double>(0,(a,b)=>a+b), closeTo(1,1e-9));
    } finally { field.image.dispose(); image.dispose(); }
  });

  test('chromatic midtone retains a saturated hue without excessive brightness', () async {
    final image = await _cover(const Color(0xFF539574));
    final field = await ArtMeshField.fromArtwork(image, const Rect.fromLTWH(0,0,64,64));
    try {
      final bytes = (await field.image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final color = Color.fromARGB(255, bytes.getUint8(0), bytes.getUint8(1), bytes.getUint8(2));
      final hsv = HSVColor.fromColor(color);
      expect(hsv.saturation, greaterThan(.75));
      expect(hsv.value, inInclusiveRange(.25,.45));
      expect(hsv.hue, closeTo(HSVColor.fromColor(const Color(0xFF539574)).hue, 3));
    } finally { field.image.dispose(); image.dispose(); }
  });

  test('minority red accent remains distinct from a green majority', () async {
    final image = await _cover(const Color(0xFF125C32), accent: const Color(0xFFD71619));
    final field = await ArtMeshField.fromArtwork(image, const Rect.fromLTWH(0,0,64,64));
    try {
      final bytes = (await field.image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      var red = 0, green = 0;
      for (var i=0;i<bytes.lengthInBytes;i+=4) {
        final r=bytes.getUint8(i),g=bytes.getUint8(i+1);
        if(r>g*1.5)red++;
        if(g>r*1.5)green++;
      }
      expect(red, greaterThan(30));
      expect(green, greaterThan(30));
    } finally { field.image.dispose(); image.dispose(); }
  });

  test('Now Playing phase loops without a discontinuity at 54 seconds', () {
    final motion = ArtMeshMotion.nowPlaying();
    addTearDown(motion.dispose);
    motion.advance(12);
    final phase = motion.phase;
    motion.advance(54);
    expect(motion.phase, closeTo(phase, 1e-9));
  });

  test('mesh renderer blends opaque textures without a black flash', () async {
    final a = await _cover(const Color(0xFFFF0000));
    final b = await _cover(const Color(0xFF0000FF));
    final motion = ArtMeshMotion();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    ArtMeshPainter(motion: motion,
      transition: const AlwaysStoppedAnimation<double>(.5),
      from: [ArtMeshWeight(ArtMeshLayer('a', image:a),1)],
      to: ArtMeshLayer('b',image:b)).paint(canvas,const Size(64,64));
    final picture = recorder.endRecording();
    final result = await picture.toImage(64,64);
    try {
      final bytes=(await result.toByteData(format:ui.ImageByteFormat.rawRgba))!;
      final i=(32*64+32)*4;
      // Expected mid-crossfade RGB ~ (128, 0, 128), with opaque alpha.
      expect(bytes.getUint8(i),closeTo(128,12));
      expect(bytes.getUint8(i+1),lessThan(8));
      expect(bytes.getUint8(i+2),closeTo(128,12));
      expect(bytes.getUint8(i+3),255);
    } finally { result.dispose();picture.dispose();motion.dispose();a.dispose();b.dispose(); }
  });

  test(
    'player backdrop keeps cover colors across soft, opaque edges',
    () async {
      final cover = await _cover(
        const Color(0xFF43845D),
        accent: const Color(0xFFB94630),
        accentRect: const Rect.fromLTWH(0, 32, 64, 32),
      );
      final texture = await preparePlayerBackdrop(
        cover,
        const Rect.fromLTWH(0, 0, 64, 64),
      );
      final motion = ArtMeshMotion.nowPlaying()..advance(17);
      final recorder = ui.PictureRecorder();
      PlayerArtworkBackdropPainter(
        motion: motion,
        transition: const AlwaysStoppedAnimation(1.0),
        from: const [],
        to: ArtMeshLayer('cover', image: texture),
      ).paint(Canvas(recorder), const Size(412, 915));
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(412, 915);
      try {
        final bytes = (await rendered.toByteData())!;
        var green = 0;
        var red = 0;
        for (var y = 0; y < 915; y++) {
          for (final x in [0, 103, 206, 309, 411]) {
            final i = (y * 412 + x) * 4;
            final r = bytes.getUint8(i);
            final g = bytes.getUint8(i + 1);
            if (g > r + 20) green++;
            if (r > g + 20) red++;
            expect(bytes.getUint8(i + 3), 255);
            if (y == 0) continue;
            final above = i - 412 * 4;
            expect((r - bytes.getUint8(above)).abs(), lessThan(8));
            expect((g - bytes.getUint8(above + 1)).abs(), lessThan(8));
          }
        }
        expect(green, greaterThan(400));
        expect(red, greaterThan(400));
      } finally {
        rendered.dispose();
        picture.dispose();
        motion.dispose();
        texture.dispose();
        cover.dispose();
      }
    },
  );
}
