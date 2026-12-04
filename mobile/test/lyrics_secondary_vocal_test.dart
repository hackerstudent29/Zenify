import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/lyrics/lyrics_sheet.dart';

void main() {
  testWidgets(
    'single-line secondary vocal reveals at preceding line, hides after finishing, and aligns at 24px',
    (tester) async {
      final pos = ValueNotifier<Duration>(Duration.zero);
      addTearDown(pos.dispose);

      final lines = <LyricLine>[
        const LyricLine(
          start: Duration(seconds: 0),
          end: Duration(seconds: 4),
          text: 'Alpha',
        ),
        const LyricLine(
          start: Duration(seconds: 4),
          end: Duration(seconds: 8),
          text: 'Bravo',
        ),
        const LyricLine(
          start: Duration(seconds: 8),
          end: Duration(seconds: 12),
          text: '(echoing)',
          isBacking: true,
        ),
        const LyricLine(
          start: Duration(seconds: 12),
          end: Duration(seconds: 16),
          text: 'Charlie',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 800,
              child: LyricsView(
                lines: lines,
                position: pos,
                isPlaying: false,
                isSynced: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Left-aligned lyric text starts at 24px to match docked artwork.
      final lineOneLeft = tester.getTopLeft(find.text('Alpha')).dx;
      expect(lineOneLeft, moreOrLessEquals(24.0, epsilon: 1.5));

      // At t=0s (Alpha active): single-line backing vocal is hidden.
      expect(find.textContaining(RegExp('echoing', caseSensitive: false)), findsNothing);

      // At t=5s (Bravo, the line before backing, active): single-line backing vocal reveals.
      pos.value = const Duration(seconds: 5);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('echoing', caseSensitive: false)), findsOneWidget);

      // At t=9s (backing vocal active): stays revealed.
      pos.value = const Duration(seconds: 9);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('echoing', caseSensitive: false)), findsOneWidget);

      // At t=13s (Charlie active): single-line backing vocal hides.
      pos.value = const Duration(seconds: 13);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('echoing', caseSensitive: false)), findsNothing);
    },
  );

  testWidgets(
    'multi-line secondary vocals stay revealed throughout playback',
    (tester) async {
      final pos = ValueNotifier<Duration>(Duration.zero);
      addTearDown(pos.dispose);

      final lines = <LyricLine>[
        const LyricLine(
          start: Duration(seconds: 0),
          end: Duration(seconds: 4),
          text: 'Lead',
        ),
        const LyricLine(
          start: Duration(seconds: 4),
          end: Duration(seconds: 8),
          text: '(first)',
          isBacking: true,
        ),
        const LyricLine(
          start: Duration(seconds: 8),
          end: Duration(seconds: 12),
          text: '(second)',
          isBacking: true,
        ),
        const LyricLine(
          start: Duration(seconds: 12),
          end: Duration(seconds: 16),
          text: 'Next',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 800,
              child: LyricsView(
                lines: lines,
                position: pos,
                isPlaying: false,
                isSynced: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Both multi-line secondary vocal lines are revealed from the start.
      expect(find.textContaining(RegExp('first', caseSensitive: false)), findsOneWidget);
      expect(find.textContaining(RegExp('second', caseSensitive: false)), findsOneWidget);

      // Still revealed after passing them.
      pos.value = const Duration(seconds: 13);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('first', caseSensitive: false)), findsOneWidget);
      expect(find.textContaining(RegExp('second', caseSensitive: false)), findsOneWidget);
    },
  );

  testWidgets(
    'long hyphenated starting lyrics (Raga of Revenge) wrap cleanly inside viewport when active',
    (tester) async {
      final pos = ValueNotifier<Duration>(const Duration(milliseconds: 500));
      addTearDown(pos.dispose);

      final lines = <LyricLine>[
        const LyricLine(
          start: Duration(milliseconds: 190),
          end: Duration(milliseconds: 11630),
          text: 'ஆ-ஆ-ஆ-ஆ-ஆ-ஆ-ரே',
        ),
        const LyricLine(
          start: Duration(milliseconds: 11630),
          end: Duration(milliseconds: 27080),
          text: 'நி-சா-நி-சா-நி-சா-நி-சா-நி-பா-நி-பா-மா',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 760,
              child: LyricsView(
                lines: lines,
                position: pos,
                isPlaying: false,
                isSynced: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Advance so line 2 becomes active.
      pos.value = const Duration(seconds: 12);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final el in find.byType(RichText).evaluate()) {
        final box = el.renderObject as RenderBox?;
        if (box != null && box.hasSize) {
          final topLeft = box.localToGlobal(Offset.zero);
          final bottomRight = box.localToGlobal(box.size.bottomRight(Offset.zero));
          expect(topLeft.dx, greaterThanOrEqualTo(0.0));
          expect(bottomRight.dx, lessThanOrEqualTo(360.0));
          expect(topLeft.dy, greaterThanOrEqualTo(0.0));
        }
      }
    },
  );

  testWidgets(
    'VideoLyricsSyncBar steps offset and resets cleanly',
    (WidgetTester tester) async {
      var offsetMs = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              home: Scaffold(
                body: Center(
                  child: VideoLyricsSyncBar(
                    offsetMs: offsetMs,
                    onStep: (delta) {
                      setState(() {
                        offsetMs = (offsetMs + delta)
                            .clamp(-kLyricsSyncMaxOffsetMs, kLyricsSyncMaxOffsetMs)
                            .toInt();
                      });
                    },
                    onReset: () => setState(() => offsetMs = 0),
                  ),
                ),
              ),
            );
          },
        ),
      );

      expect(find.text('0.0s'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(offsetMs, 500);
      expect(find.text('+0.5s'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pumpAndSettle();
      expect(offsetMs, -500);
      expect(find.text('-0.5s'), findsOneWidget);

      await tester.tap(find.text('-0.5s'));
      await tester.pumpAndSettle();
      expect(offsetMs, 0);
      expect(find.text('0.0s'), findsOneWidget);
    },
  );

  testWidgets(
    'VideoLyricsGlassCaption shifts active caption line using offsetMs',
    (WidgetTester tester) async {
      final pos = ValueNotifier<Duration>(const Duration(seconds: 6));
      addTearDown(pos.dispose);

      final rawLines = [
        {'timeMs': 4000, 'endMs': 7500, 'text': 'First caption line'},
        {'timeMs': 8000, 'endMs': 12000, 'text': 'Second caption line'},
      ];

      Widget buildCaption(int offsetMs) => MaterialApp(
            home: Scaffold(
              body: Center(
                child: VideoLyricsGlassCaption(
                  rawLines: rawLines,
                  isSynced: true,
                  position: pos,
                  isPlaying: false,
                  visible: true,
                  offsetMs: offsetMs,
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildCaption(0));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cap-0-First caption line')),
        findsOneWidget,
      );

      // Advance lyrics by +3.0s -> 6s + 3s = 9s -> switches to line 1.
      await tester.pumpWidget(buildCaption(3000));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cap-1-Second caption line')),
        findsOneWidget,
      );

      // Delay lyrics by -3.0s -> 6s - 3s = 3s -> before first line, hides caption.
      await tester.pumpWidget(buildCaption(-3000));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cap-0-First caption line')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('cap-1-Second caption line')),
        findsNothing,
      );
    },
  );
}
