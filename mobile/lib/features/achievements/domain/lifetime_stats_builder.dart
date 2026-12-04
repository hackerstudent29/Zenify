import 'dart:io';
import 'dart:isolate';

import '../../replay/core/artist_names.dart';
import '../../replay/core/exclusion_snapshot.dart';
import '../../replay/core/time_split.dart';
import '../../replay/core/track_meta_lookup.dart';
import '../../replay/data/replay_journal_reader.dart';
import '../../replay/domain/listen_event.dart';
import '../../replay/domain/track_meta.dart';
import 'metrics.dart';

int _dayIndex(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day).millisecondsSinceEpoch ~/ 86400000;

int _popCount(int v) {
  var c = 0;
  while (v != 0) {
    c += v & 1;
    v >>= 1;
  }
  return c;
}

/// One pass over the journal -> [LifetimeStats]. Pure Dart; runs in an isolate.
class LifetimeStatsBuilder {
  LifetimeStatsBuilder({required this.meta, required DateTime nowWall}) : _nowDay = _dayIndex(nowWall);

  final TrackMetaLookup meta;
  final int _nowDay;

  int _plays = 0, _starts = 0, _skips = 0, _completed = 0, _offline = 0, _loops = 0;
  int _totalMs = 0, _night = 0, _morning = 0, _afternoon = 0, _evening = 0, _weekend = 0;
  int _classics = 0, _thousands = 0, _tens = 0, _twenties = 0;
  bool _midnight = false, _sunrise = false, _jan1 = false;
  DateTime? _first;

  final Set<String> _tracks = {}, _albums = {}, _countries = {};
  final Set<String> _langs = {};
  final Set<int> _decades = {};
  final Map<String, int> _trackPlays = {};
  final Map<String, int> _artistMs = {};
  final Map<String, int> _artistFirstDay = {};
  final Set<int> _activeDays = {};
  final Map<int, int> _dayMs = {};
  final Map<int, int> _dayParts = {};
  final Map<String, int> _dayTrack = {};
  final Map<String, int> _langMs = {};
  final Map<String, int> _langPlays = {};
  // [startUtcMs, listenedMs] pairs for session detection
  final List<List<int>> _spans = [];

  void add(ListenEvent e) {
    _starts++;
    if (e.isSkip) _skips++;
    final wall = e.localWall;
    final qualified = e.isQualifiedPlay;

    if (e.listenedMs > 0) {
      _totalMs += e.listenedMs;
      _spans.add([e.startedAtUtc.millisecondsSinceEpoch, e.listenedMs]);
      for (final s in splitMsAcrossHours(wall, e.listenedMs)) {
        switch (daypartOfHour(s.hour)) {
          case DaypartKind.morning:
            _morning += s.ms;
          case DaypartKind.afternoon:
            _afternoon += s.ms;
          case DaypartKind.evening:
            _evening += s.ms;
          case DaypartKind.lateNight:
            _night += s.ms;
        }
        if (s.weekday >= DateTime.saturday) _weekend += s.ms;
        final di = _dayIndex(s.start);
        _dayMs[di] = (_dayMs[di] ?? 0) + s.ms;
        _dayParts[di] = (_dayParts[di] ?? 0) | (1 << daypartOfHour(s.hour).index);
      }
    }

    if (!qualified) return;
    _plays++;
    final fp = _first;
    if (fp == null || e.startedAtUtc.isBefore(fp)) _first = e.startedAtUtc;
    if (e.isCompleted) _completed++;
    if (e.loopOne) _loops++;
    if (e.source == PlaySource.offline) _offline++;

    final di = _dayIndex(wall);
    _activeDays.add(di);
    _tracks.add(e.trackId);
    _trackPlays[e.trackId] = (_trackPlays[e.trackId] ?? 0) + 1;
    final dk = '$di|${e.trackId}';
    _dayTrack[dk] = (_dayTrack[dk] ?? 0) + 1;

    final album = e.albumId ?? e.albumTitle;
    if (album != null && album.isNotEmpty) _albums.add(album);

    for (final a in ArtistNames.split(e.artistRaw)) {
      final k = a.toLowerCase();
      _artistMs[k] = (_artistMs[k] ?? 0) + e.listenedMs;
      final f = _artistFirstDay[k];
      if (f == null || di < f) _artistFirstDay[k] = di;
    }

    if (wall.hour == 0) _midnight = true;
    if (wall.hour == 5) _sunrise = true;
    if (wall.month == 1 && wall.day == 1) _jan1 = true;

    final TrackMeta? m = meta.get(e.trackId);
    if (m != null) {
      if (m.language.isNotEmpty && m.language.toLowerCase() != 'unknown') {
        _langs.add(m.language);
        _langMs[m.language] = (_langMs[m.language] ?? 0) + e.listenedMs;
        _langPlays[m.language] = (_langPlays[m.language] ?? 0) + 1;
      }
      if (m.country.isNotEmpty) _countries.add(m.country);
      final y = m.year;
      if (y != null && y > 1900) {
        _decades.add(y ~/ 10);
        if (y < 2000) {
          _classics += e.listenedMs;
        } else if (y < 2010) {
          _thousands += e.listenedMs;
        } else if (y < 2020) {
          _tens += e.listenedMs;
        } else {
          _twenties += e.listenedMs;
        }
      }
    }
  }

  LifetimeStats build() {
    // streaks
    final days = _activeDays.toList()..sort();
    var best = 0, run = 0, prev = -999999;
    for (final d in days) {
      run = (d == prev + 1) ? run + 1 : 1;
      if (run > best) best = run;
      prev = d;
    }
    var now = 0;
    if (days.isNotEmpty && (days.last == _nowDay || days.last == _nowDay - 1)) {
      now = 1;
      for (var i = days.length - 1; i > 0 && days[i] - 1 == days[i - 1]; i--) {
        now++;
      }
    }

    // new artists in the best calendar month
    final perMonth = <int, int>{};
    for (final d in _artistFirstDay.values) {
      final dt = DateTime.utc(1970).add(Duration(days: d));
      final key = dt.year * 12 + dt.month;
      perMonth[key] = (perMonth[key] ?? 0) + 1;
    }
    final newBest = perMonth.values.fold<int>(0, (a, b) => a > b ? a : b);

    // sessions: chain listens separated by <= 5 min of silence
    _spans.sort((a, b) => a[0].compareTo(b[0]));
    var bestSession = 0, chain = 0, chainEnd = -1;
    for (final s in _spans) {
      if (chainEnd >= 0 && s[0] - chainEnd <= 300000) {
        chain += s[1];
      } else {
        chain = s[1];
      }
      chainEnd = s[0] + s[1];
      if (chain > bestSession) bestSession = chain;
    }

    final dayMax = _dayMs.values.fold<int>(0, (a, b) => a > b ? a : b);
    final partsMax = _dayParts.values.fold<int>(0, (a, b) => _popCount(b) > a ? _popCount(b) : a);
    final sameDay = _dayTrack.values.fold<int>(0, (a, b) => a > b ? a : b);
    final maxTrack = _trackPlays.values.fold<int>(0, (a, b) => a > b ? a : b);

    var topName = '';
    var topMs = 0;
    _artistMs.forEach((k, v) {
      if (v > topMs) {
        topMs = v;
        topName = k;
      }
    });

    return LifetimeStats(
      plays: _plays,
      totalMs: _totalMs,
      completedPlays: _completed,
      activeDays: _activeDays.length,
      streakBest: best,
      streakNow: now,
      distinctArtists: _artistMs.length,
      distinctTracks: _tracks.length,
      distinctAlbums: _albums.length,
      languagesCount: _langs.length,
      countriesCount: _countries.length,
      decadesCount: _decades.length,
      newArtistsBest: newBest,
      maxTrackPlays: maxTrack,
      loopPlays: _loops,
      longestSessionMin: bestSession ~/ 60000,
      dayMaxMinutes: dayMax ~/ 60000,
      sameTrackOneDay: sameDay,
      daypartsOneDay: partsMax,
      nightMs: _night,
      morningMs: _morning,
      afternoonMs: _afternoon,
      eveningMs: _evening,
      weekendMs: _weekend,
      starts: _starts,
      skips: _skips,
      offlinePlays: _offline,
      topArtistMs: topMs,
      topArtistName: topName,
      classicsMs: _classics,
      thousandsMs: _thousands,
      tensMs: _tens,
      twentiesMs: _twenties,
      languageMs: Map.unmodifiable(_langMs),
      languagePlays: Map.unmodifiable(_langPlays),
      midnightPlay: _midnight,
      sunrisePlay: _sunrise,
      jan1Play: _jan1,
      firstPlayUtc: _first,
    );
  }
}

class LifetimeRequest {
  const LifetimeRequest({
    required this.journalPath,
    required this.nowWall,
    this.exclusions = ExclusionSnapshot.none,
    this.meta = const {},
  });
  final String journalPath;
  final DateTime nowWall;
  final ExclusionSnapshot exclusions;
  final Map<String, TrackMeta> meta;
}

/// Streams the whole journal once (bounded memory) and builds [LifetimeStats].
Future<LifetimeStats> computeLifetimeStats(LifetimeRequest r) async {
  final b = LifetimeStatsBuilder(meta: MapTrackMetaLookup(r.meta), nowWall: r.nowWall);
  final seen = <String>{};
  await for (final e in const ReplayJournalReader().readEvents(File(r.journalPath))) {
    if (r.exclusions.isExcluded(e)) continue;
    if (e.id.isNotEmpty && !seen.add(e.id)) continue;
    b.add(e);
  }
  return b.build();
}

Future<LifetimeStats> computeLifetimeStatsInBackground(LifetimeRequest r) =>
    Isolate.run(() => computeLifetimeStats(r));
