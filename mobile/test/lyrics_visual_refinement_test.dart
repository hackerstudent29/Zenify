import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/lyrics/lyrics_sheet.dart';

Finder lyric(String text) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == text,
);

void main() {
  const first = 'தமிழ் வானம்';
  const second = 'மெல்லிய ஒளி';
  const lines = [
    LyricLine(
      start: Duration.zero,
      end: Duration(seconds: 4),
      text: first,
      translation: 'A quiet sky',
      words: [
        LyricWord(text: 'தமிழ்', start: Duration.zero,
          end: Duration(seconds: 1)),
        LyricWord(text: 'வானம்', start: Duration(seconds: 1),
          end: Duration(seconds: 4), accent: 1.0),
      ],
    ),
    LyricLine(start: Duration(seconds: 4), end: Duration(seconds: 7),
      text: second, translation: 'A gentle light'),
    LyricLine(start: Duration(seconds: 12), end: Duration(seconds: 15),
      text: 'புதிய பாதை'),
  ];

  testWidgets('Tamil text, translations and seeks survive reduced motion',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final position = ValueNotifier(const Duration(seconds: 2));
    final immersive = ValueNotifier(false);
    Duration? seeked;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: const TextScaler.linear(1.2),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: LyricsView(
          lines: lines, position: position, isPlaying: false,
          immersiveListenable: immersive,
          onSeek: (value) {
            seeked = value;
            position.value = value;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(lyric(first), findsOneWidget);
    expect(find.text('A quiet sky'), findsOneWidget);
    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    ).controller!;
    final before = scroll.offset;
    await tester.tap(lyric(second));
    await tester.pumpAndSettle();
    expect(seeked, const Duration(seconds: 4));
    expect(scroll.offset, greaterThan(before));
    immersive.value = true;
    await tester.pumpAndSettle();
    expect(tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    ).controller, same(scroll));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    position.dispose();
    immersive.dispose();
  });

  testWidgets('instrumental intro stays dim through touch, drag and control changes',
      (tester) async {
    const firstLine = 'Gentle morning';
    const secondLine = 'Quiet horizon';
    final position = ValueNotifier(const Duration(seconds: 2));
    final immersive = ValueNotifier(false);
    final rootKey = GlobalKey();
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: RepaintBoundary(
        key: rootKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: LyricsView(
            position: position, isPlaying: false, immersiveListenable: immersive,
            lines: const [
              LyricLine(start: Duration(seconds: 10), end: Duration(seconds: 14),
                text: firstLine, words: [
                  LyricWord(text: 'Gentle', start: Duration(seconds: 10),
                    end: Duration(seconds: 11)),
                  LyricWord(text: 'morning', start: Duration(seconds: 11),
                    end: Duration(seconds: 14)),
                ]),
              LyricLine(start: Duration(seconds: 14), end: Duration(seconds: 18),
                text: secondLine),
              LyricLine(start: Duration(seconds: 18), end: Duration(seconds: 22),
                text: 'Silver clouds'),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    Future<int> peakInk(String text) async {
      final bounds = tester.getRect(lyric(text));
      final root = rootKey.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final local = bounds.shift(-root.localToGlobal(Offset.zero));
      final result = await tester.runAsync(() async {
        final image = await root.toImage(pixelRatio: 1.0);
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final x0 = local.left.ceil().clamp(0, image.width).toInt();
          final x1 = math.min(local.right.floor(), x0 + 150)
              .clamp(0, image.width).toInt();
          final y0 = local.top.ceil().clamp(0, image.height).toInt();
          final y1 = local.bottom.floor().clamp(0, image.height).toInt();
          var maxChannel = 0;
          for (var y = y0; y < y1; y++) {
            for (var x = x0; x < x1; x++) {
              final offset = (y * image.width + x) * 4;
              maxChannel = math.max(maxChannel, bytes.getUint8(offset + 2));
            }
          }
          return maxChannel;
        } finally {
          image.dispose();
        }
      });
      return result!;
    }

    expect(await peakInk(firstLine), inInclusiveRange(12, 120));
    await tester.tap(lyric(firstLine)); // no seek callback, a simple touch
    immersive.value = true;
    await tester.pumpAndSettle();
    expect(await peakInk(firstLine), lessThan(120));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -45));
    await tester.pumpAndSettle();
    // Genuine browsing must also not light all upcoming lines.
    expect(await peakInk(secondLine), lessThan(120));

    position.value = const Duration(milliseconds: 11500);
    await tester.pumpAndSettle();
    expect(await peakInk(firstLine), greaterThan(175));
    expect(await peakInk(secondLine), lessThan(120));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    position.dispose();
    immersive.dispose();
  });

  testWidgets('a measured phrase leads its neighbours during normal follow',
      (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final position = ValueNotifier(Duration.zero);
    final immersive = ValueNotifier(false);
    final rows = List.generate(8, (i) => LyricLine(
      text: 'Row $i',
      start: Duration(seconds: i),
      end: Duration(seconds: i + 1),
    ));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: LyricsView(lines: rows, position: position, isPlaying: false,
        immersiveListenable: immersive),
    )));
    await tester.pumpAndSettle();
    double y(int i) => tester.getCenter(lyric('Row $i')).dy;
    final y1 = y(1), y2 = y(2), y3 = y(3);
    // A small, continuous sample advances the focus without the seek path.
    position.value = const Duration(milliseconds: 1030);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 235));
    final d1 = y1 - y(1), d2 = y2 - y(2), d3 = y3 - y(3);
    expect(d1, greaterThan(d2 + 1));
    expect(d2, greaterThan(d3 + 1));
    await tester.pumpAndSettle();
    final distance = y2 - y(2);
    expect(y3 - y(3), closeTo(distance, .5));
    expect(distance, greaterThan(d2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    position.dispose();
    immersive.dispose();
  });

  testWidgets('seek and automatic follow share the entire phased glide',
      (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rows = List.generate(10, (i) => LyricLine(
      text: 'Phrase $i',
      start: Duration(seconds: i),
      end: Duration(seconds: i + 1),
    ));
    Future<List<List<double>>> capture(bool tap) async {
      final position = ValueNotifier(Duration.zero);
      final immersive = ValueNotifier(false);
      final seeks = <Duration>[];
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: LyricsView(
          lines: rows,
          position: position,
          isPlaying: false,
          immersiveListenable: immersive,
          onSeek: (value) {
            seeks.add(value);
            position.value = value;
          },
        ),
      )));
      await tester.pumpAndSettle();
      double y(int i) => tester.getCenter(lyric('Phrase $i')).dy;
      final start = [for (var i = 1; i <= 4; i++) y(i)];
      const time = Duration(seconds: 1);
      if (tap) {
        await tester.tap(lyric('Phrase 1'));
        expect(seeks, [time]);
      } else {
        position.value = time;
      }
      await tester.pump(); // post-layout destination
      await tester.pump(); // first driven scroll tick
      final samples = <List<double>>[];
      var previous = 0;
      for (final ms in [100, 217, 283, 450, 660, 772, 900]) {
        await tester.pump(Duration(milliseconds: ms - previous));
        samples.add([for (var i = 1; i <= 4; i++) start[i - 1] - y(i)]);
        previous = ms;
      }
      await tester.pumpWidget(const SizedBox());
      position.dispose();
      immersive.dispose();
      return samples;
    }

    final automatic = await capture(false);
    final tapped = await capture(true);
    for (var frame = 0; frame < automatic.length; frame++) {
      for (var row = 0; row < 4; row++) {
        expect(tapped[frame][row], closeTo(automatic[frame][row], .5),
            reason: 'sample $frame, phrase ${row + 1}');
      }
    }
    final middle = tapped[2];
    for (var row = 1; row < 4; row++) {
      expect(middle[row - 1], greaterThan(middle[row] + 1));
      expect(tapped.last[row], closeTo(tapped.last[0], .5));
    }
    expect(tapped.last[0], greaterThan(middle[0]));
    expect(tester.takeException(), isNull);
  });
}
