// Run: dart run test/phase6_quiz_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:mobile/features/replay/core/track_meta_lookup.dart';
import 'package:mobile/features/replay/domain/listen_event.dart';
import 'package:mobile/features/replay/domain/quiz_engine.dart';
import 'package:mobile/features/replay/domain/replay_engine.dart';
import 'package:mobile/features/replay/domain/replay_period.dart';

void check(String n, bool ok, [String d = '']) => expect(ok, isTrue, reason: '$n $d');

ListenEvent ev(int i, String track, String artist, DateTime wall, int ms) => ListenEvent(
      id: 'e$i', trackId: track, title: 'Song $track', artistRaw: artist,
      startedAtUtc: wall.subtract(const Duration(minutes: 330)), tzOffsetMin: 330,
      listenedMs: ms, durationMs: 240000, userAdvanced: false, endedNaturally: true,
    );

void main() {
  test('quiz engine', () async {
  final events = <ListenEvent>[];
  var i = 0;
  final plan = {'Alpha': 14, 'Beta': 9, 'Gamma': 6, 'Delta': 3, 'Eps': 1};
  var s = 0;
  plan.forEach((artist, n) {
    for (var k = 0; k < n; k++) {
      events.add(ev(i++, 'T${s + k % 3}', artist, DateTime.utc(2026, 11, 2 + (k * 2) % 25, 21 + (k % 2)), 200000));
    }
    s += 3;
  });
  final agg = await const ReplayEngine().compute(
    period: ReplayPeriod.month(DateTime.utc(2026, 11, 1)),
    events: Stream.fromIterable(events),
    metaStore: const MapTrackMetaLookup({}),
  );
  final qs = QuizEngine.build(agg, seed: 7);
  stdout.writeln('Questions generated: ${qs.map((q) => q.kind.name).join(', ')}');
  check('at least 3 questions from real data', qs.length >= 3, '${qs.length}');
  check('first question is your top artist, correct = Alpha', qs.first.options[qs.first.correctIndex].label == 'Alpha');
  check('every question has the answer among its options', qs.every((q) => q.correctIndex >= 0 && q.correctIndex < q.options.length));
  check('no duplicate option labels', qs.every((q) => q.options.map((o) => o.label).toSet().length == q.options.length));
  check('3-4 options each', qs.every((q) => q.options.length >= 3 && q.options.length <= 4));
  check('night listener: daypart answer is Late night or Evening as per data', () {
    final q = qs.firstWhere((q) => q.kind == QuizKind.daypart);
    final ans = q.options[q.correctIndex].label;
    return ans == 'Late night' || ans == 'Evening';
  }());
  check('no hardcoded decoy artists ever appear', qs.every((q) => q.options.every((o) => !o.label.contains('Rahman') && !o.label.contains('Anirudh'))));

  // position of the correct answer must vary across seeds
  final pos = <int>{};
  for (var seed = 0; seed < 40; seed++) {
    pos.add(QuizEngine.build(agg, seed: seed).first.correctIndex);
  }
  check('correct answer position varies across seeds (${pos.length} of 4)', pos.length >= 3);
  check('same seed = same quiz (deterministic)', QuizEngine.build(agg, seed: 5).first.options.map((o) => o.label).join() == QuizEngine.build(agg, seed: 5).first.options.map((o) => o.label).join());

  final sess = QuizSession(qs);
  for (final q in qs) {
    sess.answer(q.correctIndex);
  }
  check('all-correct run is perfect with best streak = n', sess.perfect && sess.bestStreak == qs.length && sess.correctCount == qs.length);
  final s2 = QuizSession(qs);
  s2.answer((qs.first.correctIndex + 1) % qs.first.options.length);
  s2.answer(null);
  check('wrong and timeout reset streak, not counted', s2.streak == 0 && s2.correctCount == 0 && !s2.done);

  final tiny = await const ReplayEngine().compute(
    period: ReplayPeriod.month(DateTime.utc(2026, 11, 1)),
    events: Stream.fromIterable([ev(1, 'x', 'Solo', DateTime.utc(2026, 11, 3, 9), 200000)]),
    metaStore: const MapTrackMetaLookup({}),
  );
  check('tiny library -> few/no questions, never crashes or invents decoys', QuizEngine.build(tiny).every((q) => q.options.length >= 3));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
