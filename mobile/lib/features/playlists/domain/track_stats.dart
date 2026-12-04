import 'dart:io';
import 'dart:isolate';

import '../../replay/core/exclusion_snapshot.dart';
import '../../replay/data/replay_journal_reader.dart';
import '../../replay/domain/listen_event.dart';
import '../../replay/domain/replay_period.dart';

/// Everything the playlist ranker knows about one song.
class TrackStat {
  TrackStat({
    required this.trackId,
    required this.title,
    required this.artistRaw,
    this.albumId,
    this.albumTitle,
    this.durationMs = 0,
  });

  final String trackId;
  final String title;
  final String artistRaw;
  final String? albumId;
  final String? albumTitle;
  int durationMs;

  int listenedMs = 0;
  int plays = 0; // qualified plays
  int starts = 0;
  int skips = 0;
  int completions = 0;
  int loops = 0;
  final Set<int> _days = {};
  int get activeDays => _days.length;
  DateTime? lastPlayedUtc;

  double get completionRate => starts == 0 ? 0 : completions / starts;
  double get skipRate => starts == 0 ? 0 : skips / starts;

  String? get albumKey {
    final a = albumId ?? albumTitle;
    return (a == null || a.isEmpty) ? null : a;
  }
}

class TrackStatsBuilder {
  final Map<String, TrackStat> _m = {};

  void add(ListenEvent e) {
    final s = _m.putIfAbsent(
      e.trackId,
      () => TrackStat(
        trackId: e.trackId,
        title: e.title,
        artistRaw: e.artistRaw,
        albumId: e.albumId,
        albumTitle: e.albumTitle,
        durationMs: e.durationMs,
      ),
    );
    s.starts++;
    if (e.durationMs > s.durationMs) s.durationMs = e.durationMs;
    if (e.isSkip) s.skips++;
    if (!e.isQualifiedPlay) return;
    s.plays++;
    s.listenedMs += e.listenedMs;
    if (e.isCompleted) s.completions++;
    if (e.loopOne) s.loops++;
    final w = e.localWall;
    s._days.add(DateTime.utc(w.year, w.month, w.day).millisecondsSinceEpoch ~/ 86400000);
    final lp = s.lastPlayedUtc;
    if (lp == null || e.startedAtUtc.isAfter(lp)) s.lastPlayedUtc = e.startedAtUtc;
  }

  /// Only songs with at least one qualified play.
  List<TrackStat> build() => [for (final s in _m.values) if (s.plays > 0) s];
}

class TrackStatsRequest {
  const TrackStatsRequest({
    required this.journalPath,
    this.period,
    this.exclusions = ExclusionSnapshot.none,
  });
  final String journalPath;

  /// null = lifetime.
  final ReplayPeriod? period;
  final ExclusionSnapshot exclusions;
}

Future<List<TrackStat>> computeTrackStats(TrackStatsRequest r) async {
  final b = TrackStatsBuilder();
  final seen = <String>{};
  await for (final e in const ReplayJournalReader().readEvents(File(r.journalPath))) {
    if (r.exclusions.isExcluded(e)) continue;
    if (r.period != null && !r.period!.contains(e)) continue;
    if (e.id.isNotEmpty && !seen.add(e.id)) continue;
    b.add(e);
  }
  return b.build();
}

Future<List<TrackStat>> computeTrackStatsInBackground(TrackStatsRequest r) => Isolate.run(() => computeTrackStats(r));
