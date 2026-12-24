import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/lyrics/lyrics_sheet.dart';

void main() {
  test('authoritative word end extends an early line end', () {
    final line = LyricsSheet.parseLines([
      {'startMs': 1000, 'endMs': 1600, 'text': '(Ad lib)', 'backing': true,
       'words': [
         {'text': 'Ad', 'startMs': 1000, 'endMs': 1300},
         {'text': 'lib', 'startMs': 1300, 'endMs': 2700, 'accent': 1.0},
       ]},
    ]).single;
    expect(line.end, const Duration(milliseconds: 2700));
    expect(line.words!.last.end, const Duration(milliseconds: 2700));
    expect(line.words!.last.accent, 1.0);
    expect(line.isBacking, true);
  });

  test('simultaneous timestamps and explicit alignment are preserved', () {
    final lines = LyricsSheet.parseLines([
      {'startMs': 1000, 'endMs': 4000, 'text': 'First voice', 'singer': 'v1', 'alignment': 'left'},
      {'startMs': 1000, 'endMs': 4500, 'text': 'Second voice', 'singer': 'v2', 'oppositeAligned': true},
      {'startMs': 5000, 'endMs': 6000, 'text': 'Both', 'singer': 'both', 'isCentered': true},
    ]);
    expect(lines[0].start, lines[1].start);
    expect(lines[1].alignment, 'right');
    expect(lines[2].alignment, 'center');
  });

  test('missing final word end uses valid line end', () {
    final line = LyricsSheet.parseLines([
      {'startMs': 1000, 'endMs': 3200, 'text': 'Held note',
       'words': [{'text': 'Held', 'startMs': 1000, 'endMs': 1400},
                 {'text': 'note', 'startMs': 1400}]},
    ]).single;
    expect(line.words!.last.end, const Duration(milliseconds: 3200));
    expect(line.words!.last.resolveAccent(explicitWordTiming: true,
        wordCount: 2, isLastWord: true), greaterThan(0));
  });

  testWidgets('overlapping ad-lib holds focus until its real end', (tester) async {
    final position = ValueNotifier(Duration.zero);
    final immersive = ValueNotifier(false);
    final lines = LyricsSheet.parseLines([
      {'startMs': 0, 'endMs': 1400, 'text': 'Lead voice', 'groupId': 'a'},
      {'startMs': 1200, 'endMs': 3500, 'text': '(Ad lib)', 'backing': true, 'groupId': 'a'},
      {'startMs': 2000, 'endMs': 6000, 'text': 'Next lead', 'groupId': 'b'},
      {'startMs': 6000, 'endMs': 9000, 'text': 'Another line', 'groupId': 'c'},
    ]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LyricsView(
      lines: lines, position: position, immersiveListenable: immersive, isPlaying: false,
    ))));
    await tester.pumpAndSettle();
    double pixels() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    final first = pixels();
    position.value = const Duration(milliseconds: 2300);
    await tester.pumpAndSettle();
    expect(pixels(), closeTo(first, 2));
    position.value = const Duration(milliseconds: 3900);
    await tester.pumpAndSettle();
    expect(pixels(), greaterThan(first + 5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    position.dispose(); immersive.dispose();
  });

  testWidgets('offset changes reclaim follow after manual scrolling while paused', (tester) async {
    final position = ValueNotifier(Duration.zero);
    final immersive = ValueNotifier(false);
    int offset = 0;
    final lines = List.generate(15, (i) => LyricLine(
      start: Duration(seconds: i * 2), end: Duration(seconds: i * 2 + 2), text: 'Test phrase $i'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LyricsView(
      lines: lines, position: position, immersiveListenable: immersive, isPlaying: false,
      onOffsetChanged: (v) => offset = v,
    ))));
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, -250));
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(before, greaterThan(0));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(offset, 500);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, lessThan(before));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    position.dispose(); immersive.dispose();
  });
}

