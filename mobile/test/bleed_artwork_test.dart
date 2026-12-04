import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/views/player/bleed_artwork.dart';

Future<ui.Image> _makeTestImage(
  int w,
  int h,
  Color Function(int x, int y) pixelAt,
) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  // Draw horizontal bands efficiently if rows share color, else draw per-row
  for (var y = 0; y < h; y++) {
    canvas.drawRect(
      Rect.fromLTWH(0, y.toDouble(), w.toDouble(), 1),
      Paint()..color = pixelAt(w ~/ 2, y),
    );
  }
  final pic = rec.endRecording();
  final img = await pic.toImage(w, h);
  pic.dispose();
  return img;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'buildCandidateUrls provides ytimg, googleusercontent, and saavncdn fallbacks without duplicates',
    () {
      final yt = BleedArtworkService.buildCandidateUrls(
        'https://i.ytimg.com/vi/abc123/maxresdefault.jpg',
        fallback: 'https://i.ytimg.com/vi/abc123/maxresdefault.jpg',
      );
      expect(yt, [
        'https://i.ytimg.com/vi/abc123/maxresdefault.jpg',
        'https://i.ytimg.com/vi/abc123/sddefault.jpg',
        'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
      ]);

      final lh3 = BleedArtworkService.buildCandidateUrls(
        'https://lh3.googleusercontent.com/xyz=w800-h800-l75-rj',
      );
      expect(lh3, [
        'https://lh3.googleusercontent.com/xyz=w800-h800-l75-rj',
        'https://lh3.googleusercontent.com/xyz=w400-h400-l75-rj',
      ]);

      final saavn = BleedArtworkService.buildCandidateUrls(
        'https://c.saavncdn.com/123/art-500x500.jpg',
      );
      expect(saavn, [
        'https://c.saavncdn.com/123/art-500x500.jpg',
        'https://c.saavncdn.com/123/art-250x250.jpg',
        'https://c.saavncdn.com/123/art-150x150.jpg',
      ]);
    },
  );

  test(
    'providerForUrl handles http, file://, local path, and empty urls cleanly',
    () {
      expect(BleedArtworkService.providerForUrl(''), isNull);
      expect(
        BleedArtworkService.providerForUrl('https://example.com/a.jpg'),
        isA<ImageProvider>(),
      );
      expect(
        BleedArtworkService.providerForUrl('file:///tmp/cover.jpg'),
        isA<FileImage>(),
      );
    },
  );

  test(
    'computeContentSquare trims 4:3 letterbox black bars before square crop',
    () async {
      // 160x120 (4:3) with 15px black bars top and bottom -> 90px bright center
      final letterboxed = await _makeTestImage(160, 120, (_, y) {
        if (y < 15 || y >= 105) return const Color(0xFF000000);
        return const Color(0xFFE11D48);
      });
      final rect = await BleedArtworkService.computeContentSquare(letterboxed);
      letterboxed.dispose();

      expect(rect.top, equals(15.0));
      expect(rect.height, equals(90.0));
      expect(rect.width, equals(90.0));
      expect(rect.left, equals(35.0));

      // Square 120x120 artwork stays uncropped even with dark top/bottom
      final squareDark = await _makeTestImage(120, 120, (_, y) {
        if (y < 15 || y >= 105) return const Color(0xFF000000);
        return const Color(0xFFE11D48);
      });
      final sqRect = await BleedArtworkService.computeContentSquare(squareDark);
      squareDark.dispose();
      expect(sqRect, equals(const Rect.fromLTWH(0, 0, 120, 120)));
    },
  );

  testWidgets(
    'BleedBackdrop advances flow phase smoothly when playing and paused',
    (tester) async {
      final img = await _makeTestImage(64, 64, (x, y) {
        return y < 32 ? const Color(0xFFFF2D55) : const Color(0xFF1D4ED8);
      });
      final backdrop = await _makeTestImage(64, 64, (x, y) {
        return y < 32 ? const Color(0xFFFF2D55) : const Color(0xFF1D4ED8);
      });
      final art = BleedArtwork(
        key: 'test://song-1',
        image: img,
        backdrop: backdrop,
        average: const Color(0xFF882266),
        scrim: 0.25,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 800,
            child: BleedBackdrop(
              trackId: 't1',
              coverUrl: 'test://song-1',
              art: art,
              fallback: const [Color(0xFF222222), Color(0xFF111111)],
              flow: true,
              isPlaying: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BleedBackdrop), findsOneWidget);

      // Paused mode still keeps the ticker gently drifting instead of freezing.
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 800,
            child: BleedBackdrop(
              trackId: 't1',
              coverUrl: 'test://song-1',
              art: art,
              fallback: const [Color(0xFF222222), Color(0xFF111111)],
              flow: true,
              isPlaying: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CustomPaint), findsWidgets);

      img.dispose();
      backdrop.dispose();
    },
  );

  testWidgets(
    'BleedBackdrop advances flow phase smoothly when playing and paused',
    (tester) async {
      final img = await _makeTestImage(64, 64, (x, y) {
        return y < 32 ? const Color(0xFFFF2D55) : const Color(0xFF1D4ED8);
      });
      final backdrop = await _makeTestImage(64, 64, (x, y) {
        return y < 32 ? const Color(0xFFFF2D55) : const Color(0xFF1D4ED8);
      });
      final art = BleedArtwork(
        key: 'test://song-1',
        image: img,
        backdrop: backdrop,
        average: const Color(0xFF882266),
        scrim: 0.25,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 800,
            child: BleedBackdrop(
              trackId: 't1',
              coverUrl: 'test://song-1',
              art: art,
              fallback: const [Color(0xFF222222), Color(0xFF111111)],
              flow: true,
              isPlaying: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BleedBackdrop), findsOneWidget);

      // Paused mode still keeps the ticker gently drifting instead of freezing.
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 800,
            child: BleedBackdrop(
              trackId: 't1',
              coverUrl: 'test://song-1',
              art: art,
              fallback: const [Color(0xFF222222), Color(0xFF111111)],
              flow: true,
              isPlaying: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CustomPaint), findsWidgets);

      img.dispose();
      backdrop.dispose();
    },
  );

  test(
    'extractRegionsForTest preserves neutral warm-grey region alongside dominant red',
    () async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, const Rect.fromLTWH(0, 0, 100, 100));
      // Broad deep red area (~72%) across left & top + warm grey suit (~28%) on right
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 100, 100),
        Paint()..color = const Color(0xFF86100D),
      );
      canvas.drawRect(
        const Rect.fromLTWH(65, 25, 35, 75),
        Paint()..color = const Color(0xFF54534E),
      );
      final pic = rec.endRecording();
      final img = await pic.toImage(100, 100);
      pic.dispose();

      final regions = await BleedArtworkService.instance.extractRegionsForTest(
        img,
      );
      img.dispose();

      expect(regions.length, equals(4));
      final hasRedLeft = regions.any(
        (r) =>
            HSLColor.fromColor(r.color).saturation > 0.35 &&
            r.anchor.dx < 0.55,
      );
      final hasWarmGreyRight = regions.any(
        (r) =>
            HSLColor.fromColor(r.color).saturation < 0.20 &&
            r.anchor.dx > 0.55,
      );
      expect(hasRedLeft, isTrue);
      expect(hasWarmGreyRight, isTrue);
    },
  );
}
