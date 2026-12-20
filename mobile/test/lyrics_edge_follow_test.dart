import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/lyrics/lyrics_sheet.dart';

Finder _row(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

Future<void> _mount(
  WidgetTester tester,
  ValueNotifier<Duration> position,
  List<LyricLine> lines, {
  double width = 390,
  int offset = 0,
  ValueChanged<Duration>? seek,
}) async {
  tester.view.physicalSize = Size(width, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final immersive = ValueNotifier(false);
  addTearDown(immersive.dispose);
  addTearDown(position.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: LyricsView(
          lines: lines,
          position: position,
          isPlaying: false,
          initialOffsetMs: offset,
          onSeek: seek,
          immersiveListenable: immersive,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// Read the actual paragraph layer, independent of depth, press tint and masks.
Future<List<List<int>>> _ink(WidgetTester tester, String text) async {
  final layer = tester.renderObject<RenderRepaintBoundary>(
    find
        .descendant(of: _row(text), matching: find.byType(RepaintBoundary))
        .first,
  );
  return (await tester.runAsync(() async {
    final image = await layer.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return List.generate(
        image.width,
        (x) => List.generate(
          image.height,
          (y) => data.getUint8(4 * (y * image.width + x) + 3),
        ),
      );
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('a normal sweep changes the ink without lighting empty pixels', (
    tester,
  ) async {
    final pos = ValueNotifier(const Duration(milliseconds: 300));
    await _mount(tester, pos, const [
      LyricLine(
        text: 'Voice',
        start: Duration.zero,
        end: Duration(seconds: 2),
        words: [
          LyricWord(
            text: 'Voice',
            start: Duration.zero,
            end: Duration(milliseconds: 800),
          ),
        ],
      ),
    ], width: 360);
    final early = await _ink(tester, 'Voice');
    pos.value = const Duration(milliseconds: 500);
    await tester.pump();
    final middle = await _ink(tester, 'Voice');
    pos.value = const Duration(milliseconds: 900);
    await tester.pump();
    final full = await _ink(tester, 'Voice');
    int bright(List<List<int>> frame) =>
        frame.where((column) => column.reduce(math.max) > 225).length;
    expect(bright(early), greaterThan(0));
    expect(bright(middle), greaterThan(bright(early)));
    expect(bright(full), greaterThan(bright(middle)));
    var stray = 0;
    for (var x = 0; x < full.length; x++) {
      for (var y = 2; y < full[x].length - 2; y++) {
        if (full[x][y] == 0 && full[x][y - 2] == 0 && full[x][y + 2] == 0) {
          stray = math.max(stray, middle[x][y]);
        }
      }
    }
    expect(stray, lessThan(5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a closing backing vocal never lifts the next line past its destination',
    (tester) async {
      final pos = ValueNotifier(const Duration(milliseconds: 3750));
      await _mount(tester, pos, const [
        LyricLine(
          text: 'Lead',
          start: Duration.zero,
          end: Duration(seconds: 2),
        ),
        LyricLine(
          text: '(Echo)',
          start: Duration(seconds: 2),
          end: Duration(seconds: 4),
          isBacking: true,
        ),
        LyricLine(
          text: 'Next',
          start: Duration(seconds: 4),
          end: Duration(seconds: 6),
        ),
        LyricLine(
          text: 'Last',
          start: Duration(seconds: 6),
          end: Duration(seconds: 9),
        ),
      ], width: 412);
      double y() => tester.getTopLeft(_row('Next')).dy;
      final before = y();
      pos.value = const Duration(seconds: 4);
      await tester.pump();
      await tester.pump();
      var previous = y();
      for (int i = 1; i <= 90; i++) {
        if (i == 7) pos.value = const Duration(milliseconds: 4140);
        await tester.pump(const Duration(milliseconds: 20));
        expect(y(), lessThanOrEqualTo(previous + .1), reason: 'frame $i');
        previous = y();
      }
      expect(before - y(), greaterThan(35));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'rapid taps honour the offset and ignore an old sample after the local echo',
    (tester) async {
      final pos = ValueNotifier(Duration.zero);
      final seeks = <Duration>[];
      final rows = List.generate(
        8,
        (i) => LyricLine(
          text: 'Line $i',
          start: Duration(seconds: 2 * i),
          end: Duration(seconds: 2 * i + 2),
        ),
      );
      await _mount(
        tester,
        pos,
        rows,
        offset: 250,
        seek: (value) {
          seeks.add(value);
          pos.value = value;
        },
      );
      await tester.tap(_row('Line 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(_row('Line 3'));
      await tester.pump();
      expect(seeks, const [
        Duration(milliseconds: 1750),
        Duration(milliseconds: 5750),
      ]);
      Future<int> peak() async =>
          (await _ink(tester, 'Line 3')).expand((c) => c).reduce(math.max);
      final atStart = await peak();
      // Overlapping Ahem glyph edges can composite two muted pixels.
      expect(atStart, lessThan(120));
      pos.value = const Duration(milliseconds: 1820);
      await tester.pump(const Duration(milliseconds: 50));
      final controller = tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!;
      final before = controller.offset;
      await tester.pump(const Duration(milliseconds: 220));
      expect(controller.offset, greaterThan(before + 20));
      expect(await peak(), atStart);
      pos.value = const Duration(milliseconds: 5980);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(_row('Line 3')).dy, lessThan(95));
      expect(await peak(), greaterThan(210));
      expect(seeks, hasLength(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'held light develops behind the edge and releases on completion',
    (tester) async {
      final pos = ValueNotifier(Duration.zero);
      await _mount(tester, pos, const [
        LyricLine(
          text: 'Voice',
          start: Duration.zero,
          end: Duration(seconds: 4),
          words: [
            LyricWord(
              text: 'Voice',
              start: Duration(milliseconds: 500),
              end: Duration(milliseconds: 2500),
              accent: 1,
            ),
          ],
        ),
      ]);
      // Allow the cached wave texture to complete before its timestamp.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      Future<List<List<int>>> sample(int ms) async {
        pos.value = Duration(milliseconds: ms);
        await tester.pump();
        return _ink(tester, 'Voice');
      }

      final onset = await sample(550);
      final halfway = await sample(1500);
      final released = await sample(3000);
      final last = released.lastIndexWhere((c) => c.reduce(math.max) > 180);
      expect(last, greaterThan(0));
      int outside(List<List<int>> frame, int from, int to) {
        var peak = 0;
        for (var x = from; x < to; x++) {
          final column = frame[x];
          final top = column.indexWhere((value) => value > 180);
          if (top > 4) peak = math.max(peak, column[top - 4]);
        }
        return peak;
      }

      expect(onset.expand((c) => c).reduce(math.max), lessThan(145));
      expect(outside(halfway, 0, last ~/ 2), greaterThan(8));
      expect(halfway[3 * last ~/ 4].reduce(math.max), lessThan(90));
      expect(outside(released, 0, last), lessThan(5));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('dragging during a glide takes over without a second seek', (
    tester,
  ) async {
    final pos = ValueNotifier(Duration.zero);
    final seeks = <Duration>[];
    final rows = List.generate(
      14,
      (i) => LyricLine(
        text: 'Line $i',
        start: Duration(seconds: i),
        end: Duration(seconds: i + 1),
      ),
    );
    await _mount(
      tester,
      pos,
      rows,
      seek: (value) {
        seeks.add(value);
        pos.value = value;
      },
    );
    await tester.tap(_row('Line 2'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 115));
    final controller = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!;
    final gesture = await tester.startGesture(tester.getCenter(_row('Line 4')));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    final before = controller.offset;
    await gesture.moveBy(const Offset(0, -100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.offset, greaterThan(before + 75));
    await gesture.up();
    await tester.pump();
    expect(seeks, const [Duration(seconds: 2)]);
    await tester.pumpWidget(const SizedBox());
  });
}
