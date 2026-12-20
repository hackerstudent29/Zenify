import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/zen_artwork.dart';
import 'package:mobile/services/artwork_color_service.dart';

Future<Uint8List> _solidPng(Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 16, 16), Paint()..color = color);
  final picture = recorder.endRecording();
  final image = await picture.toImage(16, 16);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return byteData!.buffer.asUint8List();
}

void main() {
  test('parseMetadata handles valid and invalid hex strings', () {
    final s = ArtworkColorService.instance;
    expect(s.parseMetadata('D4D8C5'), const Color(0xFFD4D8C5));
    expect(s.parseMetadata('#1e293b'), const Color(0xFF1E293B));
    expect(s.parseMetadata('invalid'), isNull);
    expect(s.parseMetadata(null), isNull);
  });

  test('stableKey strips auth tokens while keeping content params', () {
    final k1 = ArtworkColorService.stableKey(
      'https://cdn.example.com/art.jpg?size=500&token=abc&Expires=999',
    );
    final k2 = ArtworkColorService.stableKey(
      'https://cdn.example.com/art.jpg?size=500&token=xyz&Expires=111',
    );
    expect(k1, k2);
    expect(k1, contains('size=500'));
    expect(k1, isNot(contains('token=')));
  });

  test('resolve extracts dominant colour and caches in LRU', () async {
    final s = ArtworkColorService.instance;
    await s.clear();
    final bytes = await _solidPng(const Color(0xFFE11D48));
    final key = 'test_crimson_art';
    final color = await s.resolve(key, bytes);
    expect(color, isNotNull);
    expect(color!.r, greaterThan(0.75));
    expect(s.get(key), color);
  });

  test('memory LRU evicts oldest entries beyond maxEntries', () async {
    final s = ArtworkColorService.instance;
    await s.clear();
    for (var i = 0; i < ArtworkColorService.maxEntries + 10; i++) {
      s.put('k_$i', const Color(0xFF112233), persist: false);
    }
    expect(s.get('k_0'), isNull);
    expect(s.get('k_${ArtworkColorService.maxEntries + 5}'), isNotNull);
  });

  testWidgets('ZenArtwork renders flat placeholder colour without shimmer', (
    tester,
  ) async {
    final bytes = await tester.runAsync(
      () => _solidPng(const Color(0xFF3B82F6)),
    );
    const placeholder = Color(0xFF224466);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ZenArtwork(
              imageProvider: MemoryImage(bytes!),
              width: 64,
              height: 64,
              placeholderColor: placeholder,
            ),
          ),
        ),
      ),
    );
    final colored = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(ZenArtwork),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(colored.color, placeholder);
  });
}
