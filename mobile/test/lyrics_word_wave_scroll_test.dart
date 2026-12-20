import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/lyrics/lyrics_sheet.dart';

Future<void> _pumpFor(WidgetTester tester, Duration total) async {
  const step = Duration(milliseconds: 25);
  var elapsed = Duration.zero;
  await tester.pump();
  while (elapsed < total) {
    final next = elapsed + step > total ? total - elapsed : step;
    await tester.pump(next);
    elapsed += next;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Velocity-continuous lyric scroll & accent auto-detection', () {
    test('forward curve is monotonic with soft departure and landing', () {
      for (final slope in [0.0, 0.5, 1.0, 2.1]) {
        double at(double t) => lyricsScrollTravelCurveAt(t, initialSlope: slope);
        expect(at(0.0), closeTo(0.0, 1e-8));
        expect(at(1.0), closeTo(1.0, 1e-8));
        expect(at(0.0001) / 0.0001, closeTo(slope, .003));
        expect((1 - at(.9999)) / .0001, lessThan(.003));
        var prev = 0.0;
        for (var i = 1; i <= 1000; i++) {
          final v = at(i / 1000.0);
          expect(v, greaterThanOrEqualTo(prev - 1e-9));
          expect(v, inInclusiveRange(0.0, 1.0));
          prev = v;
        }
      }
      expect(lyricsScrollTravelCurveAt(.2), closeTo(.13, .012));
      expect(lyricsScrollTravelCurveAt(.5), closeTo(.85, .012));
      expect(lyricsScrollTravelCurveAt(.8), greaterThan(.97));
    });

    test('following phrases have distinct starts and a common landing', () {
      double crossing(int rank, double progress) {
        for (var ms = 0; ms <= kLyricTravelMs; ms++) {
          if (lyricsScrollTravelCurveAt(ms / kLyricTravelMs, rank: rank) >= progress) {
            return ms.toDouble();
          }
        }
        throw StateError('Missing crossing');
      }
      for (var rank = 0; rank <= 8; rank++) {
        expect(lyricsScrollTravelCurveAt(0, rank: rank), 0);
        expect(lyricsScrollTravelCurveAt(1, rank: rank), 1);
        final travel = crossing(rank, .9) - crossing(rank, .1);
        expect(travel, inInclusiveRange(199, 211));
      }
      expect(crossing(1, .5) - crossing(0, .5), closeTo(22, 1));
      expect(crossing(2, .5) - crossing(1, .5), closeTo(15, 1));
      expect(crossing(3, .5) - crossing(2, .5), closeTo(12, 1));
    });

    test('LyricWord.resolveAccent honors explicit accent and derives held-word intensity from WBW duration', () {
      const explicitWord = LyricWord(
        text: 'deep',
        start: Duration(milliseconds: 30650),
        end: Duration(milliseconds: 33350),
        accent: 1.0,
      );
      expect(
        explicitWord.resolveAccent(
          explicitWordTiming: true,
          wordCount: 5,
          isLastWord: true,
        ),
        equals(1.0),
      );

      const autoShortWord = LyricWord(
        text: 'in',
        start: Duration(milliseconds: 29560),
        end: Duration(milliseconds: 29920),
      );
      expect(
        autoShortWord.resolveAccent(
          explicitWordTiming: true,
          wordCount: 5,
          isLastWord: false,
        ),
        equals(0.0),
      );

      const autoHeldWord = LyricWord(
        text: 'deep',
        start: Duration(milliseconds: 30650),
        end: Duration(milliseconds: 33350),
      );
      expect(
        autoHeldWord.resolveAccent(
          explicitWordTiming: true,
          wordCount: 5,
          isLastWord: true,
        ),
        equals(1.0),
      );

      const autoMediumWord = LyricWord(
        text: 'falling',
        start: Duration(milliseconds: 28430),
        end: Duration(milliseconds: 29500),
      );
      final medAccent = autoMediumWord.resolveAccent(
        explicitWordTiming: true,
        wordCount: 5,
        isLastWord: false,
      );
      expect(medAccent, inInclusiveRange(0.22, 0.45));
    });
  });

  group('LyricsView held-word wave, pause mid-letter, backing group anchor & dots', () {
    testWidgets(
      'keeps completed words lit white while holding wave mid-word and anchors backing vocals cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final pos = ValueNotifier<Duration>(const Duration(milliseconds: 2000));

        final lines = [
          const LyricLine(
            start: Duration(milliseconds: 13185),
            end: Duration(milliseconds: 17110),
            text: 'Thought I almost died in my dream again',
          ),
          const LyricLine(
            start: Duration(milliseconds: 28170),
            end: Duration(milliseconds: 33350),
            text: "I'm falling in too deep",
            words: [
              LyricWord(
                text: "I'm",
                start: Duration(milliseconds: 28170),
                end: Duration(milliseconds: 28410),
              ),
              LyricWord(
                text: 'falling',
                start: Duration(milliseconds: 28430),
                end: Duration(milliseconds: 29500),
                accent: 0.24,
              ),
              LyricWord(
                text: 'in',
                start: Duration(milliseconds: 29560),
                end: Duration(milliseconds: 29920),
              ),
              LyricWord(
                text: 'too',
                start: Duration(milliseconds: 29970),
                end: Duration(milliseconds: 30550),
              ),
              LyricWord(
                text: 'deep',
                start: Duration(milliseconds: 30650),
                end: Duration(milliseconds: 33350),
                accent: 1.0,
              ),
            ],
          ),
          const LyricLine(
            start: Duration(milliseconds: 34050),
            end: Duration(milliseconds: 35300),
            text: '(Oh, oh)',
            isBacking: true,
          ),
          const LyricLine(
            start: Duration(milliseconds: 37150),
            end: Duration(milliseconds: 41100),
            text: "Without you, I can't sleep",
          ),
          const LyricLine(
            start: Duration(milliseconds: 45010),
            end: Duration(milliseconds: 48840),
            text: "'Cause my heart belongs to you",
          ),
          const LyricLine(
            start: Duration(milliseconds: 49550),
            end: Duration(milliseconds: 53440),
            text: "I'll risk it all for you",
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: LyricsView(
                lines: lines,
                position: pos,
                isPlaying: false,
                isSynced: true,
                onSeek: (_) {},
              ),
            ),
          ),
        );

        await _pumpFor(tester, const Duration(milliseconds: 400));

        // 1. Intro interlude (> 4.0s before 13.185s): three dots CustomPaint renders level
        expect(find.byType(CustomPaint), findsWidgets);

        // Scrub right into the shrinking exit window (13.08s)
        pos.value = const Duration(milliseconds: 13080);
        await _pumpFor(tester, const Duration(milliseconds: 200));

        // 2. Scrub to midway through held word "deep" (32.0s out of 30.65..33.35s)
        pos.value = const Duration(milliseconds: 32000);
        await _pumpFor(tester, const Duration(milliseconds: 1100));

        // Live lyrics use a shaped CustomPainter, not individual Text
        // widgets. Check the actual painted phrase and its stable anchor.
        Finder phrase(String label) => find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label,
        );
        final lead = phrase("I'm falling in too deep");
        expect(lead, findsOneWidget);
        expect(find.descendant(of: lead, matching: find.byType(CustomPaint)),
          findsOneWidget);
        expect(tester.takeException(), isNull);

        final scrollable = tester.widget<SingleChildScrollView>(
          find.byType(SingleChildScrollView),
        );
        final scrollDuringLead = scrollable.controller!.position.pixels;
        final leadTopDuringLead = tester.getTopLeft(lead).dy;

        // 3. Advance to backing vocal "(Oh, oh)" (34.3s) in the SAME group -> scroll stays anchored!
        pos.value = const Duration(milliseconds: 34300);
        await _pumpFor(tester, const Duration(milliseconds: 1100));
        expect(
          scrollable.controller!.position.pixels,
          closeTo(scrollDuringLead, 1.5),
        );
        expect(
          tester.getTopLeft(lead).dy,
          closeTo(leadTopDuringLead, 2.5),
        );

        // 4. Advance to next lead group "Without you, I can't sleep" (37.5s) -> scroll advances!
        pos.value = const Duration(milliseconds: 37500);
        await _pumpFor(tester, const Duration(milliseconds: 1100));
        expect(
          scrollable.controller!.position.pixels,
          greaterThan(scrollDuringLead + 20.0),
        );

        // 5. Early backing spawn: closed before lead (20s), opens on lead "falling..." (28.3s), closes past end (36.0s)
        pos.value = const Duration(milliseconds: 20000);
        await _pumpFor(tester, const Duration(milliseconds: 1100));
        final backing = phrase('Oh, oh');
        bool backingHidden() => tester.widgetList<ExcludeSemantics>(
          find.ancestor(of: backing, matching: find.byType(ExcludeSemantics)),
        ).any((w) => w.excluding);
        expect(backingHidden(), isTrue);

        pos.value = const Duration(milliseconds: 28300);
        await _pumpFor(tester, const Duration(milliseconds: 1100));
        expect(backing, findsOneWidget);
        expect(backingHidden(), isFalse);

        pos.value = const Duration(milliseconds: 36000);
        await _pumpFor(tester, const Duration(milliseconds: 1100));
        expect(backingHidden(), isTrue);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        pos.dispose();
        await tester.pump(const Duration(seconds: 16));
      },
    );
  });
}
