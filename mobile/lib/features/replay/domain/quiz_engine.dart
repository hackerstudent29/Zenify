import 'dart:math';

import 'replay_aggregate.dart';

enum QuizKind { topArtist, topSong, daypart, weekday, language, hours }

class QuizOption {
  const QuizOption(this.label, {this.imageUrl, this.seed});
  final String label;
  final String? imageUrl;

  /// Seed for generated artwork when there is no image.
  final String? seed;
}

class QuizQuestion {
  const QuizQuestion({
    required this.kind,
    required this.prompt,
    required this.options,
    required this.correctIndex,
    required this.reveal,
  });

  final QuizKind kind;
  final String prompt;
  final List<QuizOption> options;
  final int correctIndex;

  /// Short fact shown after answering.
  final String reveal;

  bool get hasArtwork => kind == QuizKind.topArtist || kind == QuizKind.topSong;
}

/// Builds a short quiz about the user's own listening. Everything comes from
/// their data (no hardcoded decoy artists), options are shuffled with a seeded
/// Fisher-Yates so the right answer is not predictable.
abstract final class QuizEngine {
  static const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  static List<T> _shuffled<T>(List<T> l, Random r) {
    final a = [...l];
    for (var i = a.length - 1; i > 0; i--) {
      final j = r.nextInt(i + 1);
      final t = a[i];
      a[i] = a[j];
      a[j] = t;
    }
    return a;
  }

  /// [correct] must be present in [options]; returns the question with shuffled
  /// options and the new correct index.
  static QuizQuestion _make(QuizKind k, String prompt, List<QuizOption> options, int correct, String reveal, Random r) {
    final order = _shuffled(List<int>.generate(options.length, (i) => i), r);
    return QuizQuestion(
      kind: k,
      prompt: prompt,
      options: [for (final i in order) options[i]],
      correctIndex: order.indexOf(correct),
      reveal: reveal,
    );
  }

  static List<QuizQuestion> build(ReplayAggregate a, {int seed = 1, int max = 5}) {
    final r = Random(seed);
    final out = <QuizQuestion>[];

    if (a.topArtists.length >= 3) {
      final c = a.topArtists.take(4).toList();
      out.add(_make(
        QuizKind.topArtist,
        'Your #1 artist',
        [for (final x in c) QuizOption(x.artistName, imageUrl: x.imageUrl, seed: x.artistName)],
        0,
        '${c.first.artistName} · ${formatDuration(c.first.listenedMs)}',
        r,
      ));
    }

    if (a.topSongs.length >= 3) {
      final c = a.topSongs.take(4).toList();
      out.add(_make(
        QuizKind.topSong,
        'Your most played song',
        [for (final x in c) QuizOption(x.title, imageUrl: x.coverUrl, seed: x.trackId)],
        0,
        '${c.first.title} · ${c.first.qualifiedPlays} plays',
        r,
      ));
    }

    final d = a.daypart;
    final parts = [d.morningMs, d.afternoonMs, d.eveningMs, d.nightMs];
    final best = parts.fold<int>(0, max2);
    if (best > 0) {
      const names = ['Morning', 'Afternoon', 'Evening', 'Late night'];
      out.add(_make(
        QuizKind.daypart,
        'When do you listen most',
        [for (final n in names) QuizOption(n)],
        parts.indexOf(best),
        '${names[parts.indexOf(best)]} wins',
        r,
      ));
    }

    final dow = a.dayOfWeekMinutes;
    if (dow.length >= 4) {
      var topDay = dow.keys.first;
      dow.forEach((k, v) {
        if (v > (dow[topDay] ?? 0)) topDay = k;
      });
      final others = _shuffled([for (final k in dow.keys) if (k != topDay) k], r).take(3).toList();
      final days = [topDay, ...others];
      out.add(_make(
        QuizKind.weekday,
        'Your biggest listening day',
        [for (final k in days) QuizOption(_days[(k - 1).clamp(0, 6)])],
        0,
        '${_days[(topDay - 1).clamp(0, 6)]} · ${dow[topDay]} min',
        r,
      ));
    }

    if (a.languages.length >= 2) {
      final c = a.languages.take(4).toList();
      out.add(_make(
        QuizKind.language,
        'Your top language',
        [for (final x in c) QuizOption(x.language)],
        0,
        '${c.first.language} · ${c.first.percentage.round()}%',
        r,
      ));
    }

    if (out.length < max && a.totalListenedMs >= 600000) {
      final mins = a.totalListenedMs / 60000.0;
      final useHours = mins >= 120;
      final real = useHours ? (mins / 60).round() : mins.round();
      final unit = useHours ? 'h' : 'min';
      final cand = <int>{real};
      for (final f in const [0.5, 0.75, 1.4, 2.0, 0.3, 3.0]) {
        final v = (real * f).round();
        if (v > 0 && v != real) cand.add(v);
        if (cand.length == 4) break;
      }
      if (cand.length >= 3) {
        final opts = cand.toList()..sort();
        out.add(_make(
          QuizKind.hours,
          'How long did you listen',
          [for (final v in opts) QuizOption('$v $unit')],
          opts.indexOf(real),
          '$real $unit in total',
          r,
        ));
      }
    }
    return out.take(max).toList();
  }

  static int max2(int a, int b) => a > b ? a : b;
}

/// Tracks answers; pure so it is trivially testable.
class QuizSession {
  QuizSession(this.questions);
  final List<QuizQuestion> questions;
  final List<int?> answers = [];
  int streak = 0, bestStreak = 0;

  int get index => answers.length;
  bool get done => index >= questions.length;
  QuizQuestion get current => questions[index];
  int get correctCount {
    var c = 0;
    for (var i = 0; i < answers.length; i++) {
      if (answers[i] == questions[i].correctIndex) c++;
    }
    return c;
  }

  /// Returns whether the answer was right. [choice] null = time ran out.
  bool answer(int? choice) {
    final ok = choice != null && choice == current.correctIndex;
    answers.add(choice);
    streak = ok ? streak + 1 : 0;
    if (streak > bestStreak) bestStreak = streak;
    return ok;
  }

  bool get perfect => done && questions.length >= 3 && correctCount == questions.length;
}
