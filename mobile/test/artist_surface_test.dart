import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/details/artist_surface.dart';

Color _tint(int Function(int x, int y) rgba) {
  const size = 32;
  final pixels = ByteData(size * size * 4);
  for (var i = 0; i < size * size; i++) {
    pixels.setUint32(4 * i, rgba(i % size, i ~/ size));
  }
  return artistBackdropTint(pixels, size, size);
}

Future<ByteData> _capture(WidgetTester tester, GlobalKey key) async {
  final layer =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final result = await tester.runAsync(() async {
    final image = await layer.toImage();
    try {
      return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      image.dispose();
    }
  });
  return result!;
}

void main() {
  test('pale studio background stays cool beside a warm foreground', () {
    final color = _tint((x, y) {
      if (y > 24 && x >= 3 && x <= 27) return 0xb97646ff;
      if (x >= 10 && x < 22 && y >= 2) return 0x201b18ff;
      return 0xf3eff7ff;
    });
    expect(color, const Color(0xff6e6a72));
  });

  test('dark portraits, empty thumbnails and coloured backgrounds', () {
    expect(_tint((x, y) => 0xff000000), const Color(0xff3a3a3c));
    final dark = _tint((x, y) => 0x111111ff);
    expect(HSLColor.fromColor(dark).lightness, closeTo(.23, .01));
    for (final rgba in [0x167aaaff, 0xe24422ff]) {
      final source = Color(0xff000000 | (rgba >> 8));
      final tint = _tint((x, y) => rgba);
      expect(
        HSLColor.fromColor(tint).hue,
        closeTo(HSLColor.fromColor(source).hue, 1),
      );
    }
  });

  testWidgets(
    'portrait keeps the face square and softens only the lower layer',
    (tester) async {
      const marker = ValueKey('portrait');
      for (final width in [320.0, 430.0]) {
        final key = GlobalKey();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: width,
                  height: width * 1.3,
                  child: ArtistPortrait(
                    titleTop: width * .87,
                    art: const Row(
                      key: marker,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: ColoredBox(color: Colors.black)),
                        Expanded(child: ColoredBox(color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byKey(marker).last), Size.square(width));
        final pixels = await _capture(tester, key);

        final w = width.toInt();
        int red(int x, int y) => pixels.getUint8(4 * (w * y + x));
        expect(red(w ~/ 2 - 1, 16), 0);
        expect(red(w ~/ 2, 16), 255);
        expect(red(w ~/ 2, w + 4), inInclusiveRange(75, 185));
        expect(red(w - 5, w + 4), greaterThan(240));
      }
    },
  );

  testWidgets(
    'glass preserves taps and legibility on light and dark backgrounds',
    (tester) async {
      var taps = 0;
      final key = GlobalKey();
      for (final dark in [true, false]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: dark ? Colors.white : Colors.black,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                    child: ArtistGlass(
                      dark: dark,
                      card: !dark,
                      radius: 20,
                      child: const SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: ColoredBox(
                            color: Colors.white,
                            child: SizedBox.square(dimension: 8),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(ArtistGlass));
        final data = await _capture(tester, key);

        expect(data.getUint8(4 * (24 * 48 + 24)), 255);
        expect(
          data.getUint8(4 * (24 * 48 + 10)),
          dark ? inInclusiveRange(65, 115) : inInclusiveRange(7, 28),
        );
      }
      expect(taps, 2);
    },
  );
  testWidgets('moving photo reaches zero opacity before the lower image edge', (
    tester,
  ) async {
    final key = GlobalKey();
    for (final offset in [
      0.0,
      100.0,
      115.0,
      129.5,
      160.0,
      192.0,
      254.0,
      331.0,
    ]) {
      for (final mode in ['color', 'mesh', 'bio', 'reduce']) {
        final reduced = mode == 'reduce';
        await tester.pumpWidget(
          Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 160,
                height: 420,
                child: ColoredBox(
                  color: Colors.black,
                  child: ClipRect(
                    child: ArtistScrollPortrait(
                      offset: offset,
                      heroHeight: 400,
                      fadeToMesh: mode == 'mesh',
                      biography: mode == 'bio',
                      reduceMotion: reduced,
                      child: const ColoredBox(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final pixels = await _capture(tester, key);
        int value(int x, int y) => pixels.getUint8(4 * (160 * y + x));
        final end = 420 - (reduced ? 0 : offset * .24);
        final reason = 'offset $offset in $mode';
        expect(value(80, end.ceil() - 1), lessThanOrEqualTo(5), reason: reason);
        for (var y = 300; y < 420; y++) {
          expect(
            (value(80, y) - value(80, y - 1)).abs(),
            lessThanOrEqualTo(5),
            reason: '$reason at scanline $y',
          );
        }
        if (offset < 160) expect(value(80, 30), 255, reason: reason);
        if (offset > 328) expect(value(80, 30), 0, reason: reason);
      }
    }
  });
}
