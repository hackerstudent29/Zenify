import 'dart:math' as math;

import '../../replay/core/artist_names.dart';
import 'playlist_models.dart';
import 'track_stats.dart';

/// Normalizes a title so "Song (Official Video)" and "Song [Lyrics]" match.
String normalizeTitle(String title) {
  var t = title.toLowerCase();
  t = t.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
  t = t.replaceAll(RegExp(r'official|video song|lyric video|lyrics|full video|audio|music video|hd|4k|remastered|remaster|ft\.?.*|feat\.?.*|\btopic\b'), ' ');
  t = t.replaceAll(RegExp(r'[^a-z0-9\u0900-\u0dff\u3040-\u9fff]+'), ' ').trim();
  return t.replaceAll(RegExp(r'\s+'), ' ');
}

String _primaryArtist(String artistRaw) {
  final l = ArtistNames.split(artistRaw);
  return l.isEmpty ? '' : l.first.toLowerCase();
}

/// Same-song key across different video ids / uploads.
String songKey(TrackStat s) => '${normalizeTitle(s.title)}|${_primaryArtist(s.artistRaw)}';

class ScoreContext {
  ScoreContext({required List<TrackStat> stats, required this.now, this.likedIds = const {}}) {
    for (final s in stats) {
      maxMs = math.max(maxMs, s.listenedMs);
      maxPlays = math.max(maxPlays, s.plays);
      maxDays = math.max(maxDays, s.activeDays);
    }
  }
  final DateTime now;
  final Set<String> likedIds;
  int maxMs = 1, maxPlays = 1, maxDays = 1;
}

abstract final class PlaylistScoring {
  static double _norm(num v, num max) => max <= 0 ? 0 : math.log(1 + v) / math.log(1 + max);

  /// Blended "how much does this user love this song" score in roughly 0..1.3.
  static double blended(TrackStat s, ScoreContext c) {
    final time = _norm(s.listenedMs, c.maxMs);
    final plays = _norm(s.plays, c.maxPlays);
    final days = _norm(s.activeDays, c.maxDays); // came back on many different days = real favorite
    final completion = s.completionRate.clamp(0.0, 1.0);
    final last = s.lastPlayedUtc;
    final ageDays = last == null ? 365.0 : math.max(0, c.now.difference(last).inHours / 24.0);
    final recency = math.pow(0.5, ageDays / 45).toDouble(); // 45-day half-life
    final loops = math.min(s.loops, 5) / 5.0;
    final liked = c.likedIds.contains(s.trackId) ? 1.0 : 0.0;
    return 0.34 * time + 0.20 * plays + 0.14 * days + 0.12 * completion + 0.10 * recency + 0.04 * loops + 0.14 * liked - 0.22 * s.skipRate;
  }

  /// Matches the order of "Top Songs" on screen: most listening time first.
  static int mostListened(TrackStat a, TrackStat b) {
    final byMs = b.listenedMs.compareTo(a.listenedMs);
    if (byMs != 0) return byMs;
    final byPlays = b.plays.compareTo(a.plays);
    return byPlays != 0 ? byPlays : a.title.compareTo(b.title);
  }
}

class PlaylistBuilder {
  const PlaylistBuilder({this.coverFor});

  /// Optional artwork lookup (trackId -> url), e.g. from the Replay aggregate.
  final String? Function(String trackId)? coverFor;

  PlaylistTrack _track(TrackStat s, double score) => PlaylistTrack(
        trackId: s.trackId,
        title: s.title,
        artist: s.artistRaw,
        album: s.albumTitle ?? '',
        coverUrl: coverFor?.call(s.trackId),
        durationSec: s.durationMs ~/ 1000,
        score: score,
      );

  /// Removes repeats of the same song (same id or same normalized title+artist),
  /// keeping the first in [ordered].
  List<TrackStat> dedupe(Iterable<TrackStat> ordered) {
    final ids = <String>{};
    final keys = <String>{};
    final out = <TrackStat>[];
    for (final s in ordered) {
      if (!ids.add(s.trackId)) continue;
      if (!keys.add(songKey(s))) continue;
      out.add(s);
    }
    return out;
  }

  // ------------------------------------------------------------- artist
  /// All songs the user played by [artistName], best first (cap [max]).
  PlaylistDraft forArtist(List<TrackStat> stats, String artistName, NamingHints hints, {int max = 50}) {
    final want = artistName.toLowerCase();
    final mine = [
      for (final s in stats)
        if (ArtistNames.split(s.artistRaw).any((a) => a.toLowerCase() == want)) s,
    ]..sort(PlaylistScoring.mostListened);
    final picked = dedupe(mine).take(max).toList();
    final tracks = [for (final s in picked) _track(s, s.listenedMs.toDouble())];
    return PlaylistDraft(
      kind: PlaylistKind.artist,
      name: PlaylistNamer.artist(artistName, picked.length, hints),
      description: PlaylistNamer.describe(tracks),
      tracks: tracks,
      artistName: artistName,
    );
  }

  // ------------------------------------------------------------- top songs
  PlaylistDraft topSongs(List<TrackStat> stats, NamingHints hints, {int count = 10}) {
    final sorted = [...stats]..sort(PlaylistScoring.mostListened);
    final picked = dedupe(sorted).take(count).toList();
    final tracks = [for (final s in picked) _track(s, s.listenedMs.toDouble())];
    return PlaylistDraft(
      kind: PlaylistKind.topSongs,
      name: PlaylistNamer.topSongs(picked.length, hints),
      description: PlaylistNamer.describe(tracks),
      tracks: tracks,
    );
  }

  // ------------------------------------------------------------- overall
  /// Target size scales with how much the user listens: 15 .. 50.
  static int targetSize(int distinctSongs) => (15 + distinctSongs ~/ 10).clamp(15, 50);

  /// The "everything you love" mix: songs from every category, ranked by a
  /// blended score, album- and artist-aware, de-duplicated, with an artist
  /// cap so one artist cannot take over, then ordered for good flow.
  PlaylistDraft overall(
    List<TrackStat> stats,
    NamingHints hints, {
    required DateTime now,
    Set<String> likedIds = const {},
    int? size,
  }) {
    final target = size ?? targetSize(stats.length);
    final ctx = ScoreContext(stats: stats, now: now, likedIds: likedIds);
    final score = {for (final s in stats) s.trackId: PlaylistScoring.blended(s, ctx)};
    int byScore(TrackStat a, TrackStat b) => score[b.trackId]!.compareTo(score[a.trackId]!);

    final ranked = [...stats]..sort(byScore);
    final perArtistCap = math.max(3, (target * 0.25).ceil());

    final chosen = <TrackStat>[];
    final ids = <String>{};
    final keys = <String>{};
    final artistCount = <String, int>{};

    bool tryAdd(TrackStat s, {bool relaxCap = false}) {
      if (chosen.length >= target) return false;
      if (ids.contains(s.trackId) || keys.contains(songKey(s))) return false;
      final a = _primaryArtist(s.artistRaw);
      if (!relaxCap && (artistCount[a] ?? 0) >= perArtistCap) return false;
      ids.add(s.trackId);
      keys.add(songKey(s));
      artistCount[a] = (artistCount[a] ?? 0) + 1;
      chosen.add(s);
      return true;
    }

    // 1) favorites that were actually played
    final liked = ranked.where((s) => likedIds.contains(s.trackId)).take((target * 0.2).ceil());
    for (final s in liked) {
      tryAdd(s);
    }

    // 2) albums: take the best songs from the user's top albums
    final albumMs = <String, int>{};
    for (final s in stats) {
      final k = s.albumKey;
      if (k != null) albumMs[k] = (albumMs[k] ?? 0) + s.listenedMs;
    }
    final topAlbums = (albumMs.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(5).map((e) => e.key);
    for (final a in topAlbums) {
      final inAlbum = ranked.where((s) => s.albumKey == a).take(2);
      for (final s in inAlbum) {
        tryAdd(s);
      }
    }

    // 3) artists: top artists by listening time contribute their best songs
    final artistMs = <String, int>{};
    for (final s in stats) {
      for (final a in ArtistNames.split(s.artistRaw)) {
        final k = a.toLowerCase();
        artistMs[k] = (artistMs[k] ?? 0) + s.listenedMs;
      }
    }
    final topArtists = (artistMs.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(6).map((e) => e.key);
    for (final a in topArtists) {
      final theirs = ranked.where((s) => ArtistNames.split(s.artistRaw).any((x) => x.toLowerCase() == a)).take(3);
      for (final s in theirs) {
        tryAdd(s);
      }
    }

    // 4) fill with the best remaining songs overall
    for (final s in ranked) {
      tryAdd(s);
    }
    // 5) if the artist cap left us short (tiny libraries), relax it
    if (chosen.length < target) {
      for (final s in ranked) {
        tryAdd(s, relaxCap: true);
      }
    }

    final ordered = _flow(chosen, score);
    final tracks = [for (final s in ordered) _track(s, score[s.trackId]!)];
    return PlaylistDraft(
      kind: PlaylistKind.overall,
      name: PlaylistNamer.overall(hints),
      description: PlaylistNamer.describe(tracks),
      tracks: tracks,
    );
  }

  /// Highest score first, but never the same artist back-to-back when avoidable.
  List<TrackStat> _flow(List<TrackStat> picked, Map<String, double> score) {
    final left = [...picked]..sort((a, b) => score[b.trackId]!.compareTo(score[a.trackId]!));
    final out = <TrackStat>[];
    String? last;
    while (left.isNotEmpty) {
      var idx = left.indexWhere((s) => _primaryArtist(s.artistRaw) != last);
      if (idx < 0) idx = 0;
      final s = left.removeAt(idx);
      out.add(s);
      last = _primaryArtist(s.artistRaw);
    }
    return out;
  }
}

/// Playlist names and descriptions from activity.
abstract final class PlaylistNamer {
  static String overall(NamingHints h) {
    if (h.isAllTime) return 'All-Time Favorites';
    if (h.isYear) return 'Replay ${h.periodLabel}';
    final tag = h.isMonth && h.monthName != null ? h.monthName! : h.periodLabel;
    if (h.topArtist != null && h.topArtistShare >= 0.3) return '${_title(h.topArtist!)} Season · $tag';
    if (h.nightShare >= 0.35) return 'After Dark · $tag';
    if (h.morningShare >= 0.3) return 'Sunrise Sessions · $tag';
    if (h.repeatHeavy) return 'On Repeat · $tag';
    if (h.topLanguage != null && h.topLanguage!.isNotEmpty) return '${h.topLanguage} Heat · $tag';
    return 'Heavy Rotation · $tag';
  }

  static String artist(String name, int count, NamingHints h) =>
      count >= 15 ? '${_title(name)}: Deep Cuts' : '${_title(name)}: Your Essentials';

  static String topSongs(int count, NamingHints h) => 'Top $count · ${h.periodLabel}';

  static String describe(List<PlaylistTrack> t) {
    final secs = t.fold<int>(0, (a, b) => a + b.durationSec);
    final h = secs ~/ 3600, m = (secs % 3600) ~/ 60;
    final dur = h > 0 ? '${h}h ${m}m' : '${m}m';
    return '${t.length} songs · $dur';
  }

  static String _title(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}
