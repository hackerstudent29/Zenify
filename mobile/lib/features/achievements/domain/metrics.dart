/// Everything an achievement can be measured by.
enum Metric {
  // volume
  plays,
  hours,
  completedPlays,
  activeDays,
  // streaks
  streakBest,
  streakNow,
  // breadth
  distinctArtists,
  distinctTracks,
  distinctAlbums,
  languagesCount,
  countriesCount,
  decadesCount,
  newArtistsBest,
  // intensity
  maxTrackPlays,
  loopPlays,
  longestSessionMin,
  dayMaxMinutes,
  sameTrackOneDay,
  daypartsOneDay,
  // time-of-day
  nightHours,
  morningHours,
  nightShare,
  morningShare,
  afternoonShare,
  eveningShare,
  weekendShare,
  // behavior
  skipRate,
  completionRate,
  offlinePlays,
  topArtistShare,
  explorerRatio,
  // era shares
  classicsShare,
  thousandsShare,
  tensShare,
  twentiesShare,
  // library
  likes,
  playlistsCreated,
  // app activity (AppCounters)
  quizPlayed,
  quizPerfect,
  giftsSent,
  matchesPlayed,
  matchesWon,
  storiesShared,
  replayOpened,
  replayPlaylists,
  profileComplete,
  // specials (0/1 or counts)
  firstPlay,
  midnightPlay,
  sunrisePlay,
  jan1Play,
  lowSkipPlays,
  weekendWarriorPlays,
  weekdayGrinderPlays,
  // meta
  achievementsUnlocked,
}

/// Counters the app increments itself (not derivable from the journal).
class AppCounters {
  const AppCounters({
    this.quizPlayed = 0,
    this.quizPerfect = 0,
    this.giftsSent = 0,
    this.matchesPlayed = 0,
    this.matchesWon = 0,
    this.storiesShared = 0,
    this.replayOpened = 0,
    this.replayPlaylists = 0,
    this.profileComplete = false,
    this.likes = 0,
    this.playlistsCreated = 0,
  });

  final int quizPlayed;
  final int quizPerfect;
  final int giftsSent;
  final int matchesPlayed;
  final int matchesWon;
  final int storiesShared;
  final int replayOpened;
  final int replayPlaylists;
  final bool profileComplete;
  final int likes;
  final int playlistsCreated;

  AppCounters copyWith({
    int? quizPlayed,
    int? quizPerfect,
    int? giftsSent,
    int? matchesPlayed,
    int? matchesWon,
    int? storiesShared,
    int? replayOpened,
    int? replayPlaylists,
    bool? profileComplete,
    int? likes,
    int? playlistsCreated,
  }) =>
      AppCounters(
        quizPlayed: quizPlayed ?? this.quizPlayed,
        quizPerfect: quizPerfect ?? this.quizPerfect,
        giftsSent: giftsSent ?? this.giftsSent,
        matchesPlayed: matchesPlayed ?? this.matchesPlayed,
        matchesWon: matchesWon ?? this.matchesWon,
        storiesShared: storiesShared ?? this.storiesShared,
        replayOpened: replayOpened ?? this.replayOpened,
        replayPlaylists: replayPlaylists ?? this.replayPlaylists,
        profileComplete: profileComplete ?? this.profileComplete,
        likes: likes ?? this.likes,
        playlistsCreated: playlistsCreated ?? this.playlistsCreated,
      );

  Map<String, dynamic> toJson() => {
        'quizPlayed': quizPlayed,
        'quizPerfect': quizPerfect,
        'giftsSent': giftsSent,
        'matchesPlayed': matchesPlayed,
        'matchesWon': matchesWon,
        'storiesShared': storiesShared,
        'replayOpened': replayOpened,
        'replayPlaylists': replayPlaylists,
        'profileComplete': profileComplete,
        'likes': likes,
        'playlistsCreated': playlistsCreated,
      };

  factory AppCounters.fromJson(Map<String, dynamic> j) {
    int i(String k) => (j[k] as num?)?.toInt().clamp(0, 1 << 30) ?? 0;
    return AppCounters(
      quizPlayed: i('quizPlayed'),
      quizPerfect: i('quizPerfect'),
      giftsSent: i('giftsSent'),
      matchesPlayed: i('matchesPlayed'),
      matchesWon: i('matchesWon'),
      storiesShared: i('storiesShared'),
      replayOpened: i('replayOpened'),
      replayPlaylists: i('replayPlaylists'),
      profileComplete: j['profileComplete'] == true,
      likes: i('likes'),
      playlistsCreated: i('playlistsCreated'),
    );
  }
}

/// Immutable lifetime facts. [value] resolves any [Metric] to a number so the
/// catalog stays pure data.
class LifetimeStats {
  const LifetimeStats({
    this.plays = 0,
    this.totalMs = 0,
    this.completedPlays = 0,
    this.activeDays = 0,
    this.streakBest = 0,
    this.streakNow = 0,
    this.distinctArtists = 0,
    this.distinctTracks = 0,
    this.distinctAlbums = 0,
    this.languagesCount = 0,
    this.countriesCount = 0,
    this.decadesCount = 0,
    this.newArtistsBest = 0,
    this.maxTrackPlays = 0,
    this.loopPlays = 0,
    this.longestSessionMin = 0,
    this.dayMaxMinutes = 0,
    this.sameTrackOneDay = 0,
    this.daypartsOneDay = 0,
    this.nightMs = 0,
    this.morningMs = 0,
    this.afternoonMs = 0,
    this.eveningMs = 0,
    this.weekendMs = 0,
    this.starts = 0,
    this.skips = 0,
    this.offlinePlays = 0,
    this.topArtistMs = 0,
    this.topArtistName = '',
    this.classicsMs = 0,
    this.thousandsMs = 0,
    this.tensMs = 0,
    this.twentiesMs = 0,
    this.languageMs = const {},
    this.languagePlays = const {},
    this.midnightPlay = false,
    this.sunrisePlay = false,
    this.jan1Play = false,
    this.firstPlayUtc,
    this.counters = const AppCounters(),
    this.achievementsUnlocked = 0,
  });

  final int plays; // qualified
  final int totalMs;
  final int completedPlays;
  final int activeDays;
  final int streakBest;
  final int streakNow;
  final int distinctArtists;
  final int distinctTracks;
  final int distinctAlbums;
  final int languagesCount;
  final int countriesCount;
  final int decadesCount;
  final int newArtistsBest;
  final int maxTrackPlays;
  final int loopPlays;
  final int longestSessionMin;
  final int dayMaxMinutes;
  final int sameTrackOneDay;
  final int daypartsOneDay;
  final int nightMs;
  final int morningMs;
  final int afternoonMs;
  final int eveningMs;
  final int weekendMs;
  final int starts;
  final int skips;
  final int offlinePlays;
  final int topArtistMs;
  final String topArtistName;
  final int classicsMs;
  final int thousandsMs;
  final int tensMs;
  final int twentiesMs;
  final Map<String, int> languageMs;
  final Map<String, int> languagePlays;
  final bool midnightPlay;
  final bool sunrisePlay;
  final bool jan1Play;
  final DateTime? firstPlayUtc;
  final AppCounters counters;
  final int achievementsUnlocked;

  double get hours => totalMs / 3600000.0;

  double _share(int ms) => totalMs <= 0 ? 0 : (ms / totalMs).clamp(0.0, 1.0);
  double get skipRate => starts <= 0 ? 0 : skips / starts;

  LifetimeStats withCounters(AppCounters c) => _copy(counters: c);
  LifetimeStats withUnlocked(int n) => _copy(achievementsUnlocked: n);

  LifetimeStats _copy({AppCounters? counters, int? achievementsUnlocked}) => LifetimeStats(
        plays: plays,
        totalMs: totalMs,
        completedPlays: completedPlays,
        activeDays: activeDays,
        streakBest: streakBest,
        streakNow: streakNow,
        distinctArtists: distinctArtists,
        distinctTracks: distinctTracks,
        distinctAlbums: distinctAlbums,
        languagesCount: languagesCount,
        countriesCount: countriesCount,
        decadesCount: decadesCount,
        newArtistsBest: newArtistsBest,
        maxTrackPlays: maxTrackPlays,
        loopPlays: loopPlays,
        longestSessionMin: longestSessionMin,
        dayMaxMinutes: dayMaxMinutes,
        sameTrackOneDay: sameTrackOneDay,
        daypartsOneDay: daypartsOneDay,
        nightMs: nightMs,
        morningMs: morningMs,
        afternoonMs: afternoonMs,
        eveningMs: eveningMs,
        weekendMs: weekendMs,
        starts: starts,
        skips: skips,
        offlinePlays: offlinePlays,
        topArtistMs: topArtistMs,
        topArtistName: topArtistName,
        classicsMs: classicsMs,
        thousandsMs: thousandsMs,
        tensMs: tensMs,
        twentiesMs: twentiesMs,
        languageMs: languageMs,
        languagePlays: languagePlays,
        midnightPlay: midnightPlay,
        sunrisePlay: sunrisePlay,
        jan1Play: jan1Play,
        firstPlayUtc: firstPlayUtc,
        counters: counters ?? this.counters,
        achievementsUnlocked: achievementsUnlocked ?? this.achievementsUnlocked,
      );

  /// Share (0..1) of listening time in [language], and its play count.
  double languageShare(String language) {
    final total = languageMs.values.fold<int>(0, (a, b) => a + b);
    if (total <= 0) return 0;
    return (languageMs[language] ?? 0) / total;
  }

  double value(Metric m) {
    switch (m) {
      case Metric.plays:
        return plays.toDouble();
      case Metric.hours:
        return hours;
      case Metric.completedPlays:
        return completedPlays.toDouble();
      case Metric.activeDays:
        return activeDays.toDouble();
      case Metric.streakBest:
        return streakBest.toDouble();
      case Metric.streakNow:
        return streakNow.toDouble();
      case Metric.distinctArtists:
        return distinctArtists.toDouble();
      case Metric.distinctTracks:
        return distinctTracks.toDouble();
      case Metric.distinctAlbums:
        return distinctAlbums.toDouble();
      case Metric.languagesCount:
        return languagesCount.toDouble();
      case Metric.countriesCount:
        return countriesCount.toDouble();
      case Metric.decadesCount:
        return decadesCount.toDouble();
      case Metric.newArtistsBest:
        return newArtistsBest.toDouble();
      case Metric.maxTrackPlays:
        return maxTrackPlays.toDouble();
      case Metric.loopPlays:
        return loopPlays.toDouble();
      case Metric.longestSessionMin:
        return longestSessionMin.toDouble();
      case Metric.dayMaxMinutes:
        return dayMaxMinutes.toDouble();
      case Metric.sameTrackOneDay:
        return sameTrackOneDay.toDouble();
      case Metric.daypartsOneDay:
        return daypartsOneDay.toDouble();
      case Metric.nightHours:
        return nightMs / 3600000.0;
      case Metric.morningHours:
        return morningMs / 3600000.0;
      case Metric.nightShare:
        return _share(nightMs);
      case Metric.morningShare:
        return _share(morningMs);
      case Metric.afternoonShare:
        return _share(afternoonMs);
      case Metric.eveningShare:
        return _share(eveningMs);
      case Metric.weekendShare:
        return _share(weekendMs);
      case Metric.skipRate:
        return skipRate;
      case Metric.completionRate:
        return starts <= 0 ? 0 : (completedPlays / starts).clamp(0.0, 1.0);
      case Metric.offlinePlays:
        return offlinePlays.toDouble();
      case Metric.topArtistShare:
        return _share(topArtistMs);
      case Metric.explorerRatio:
        return plays <= 0 ? 0 : (distinctArtists / plays).clamp(0.0, 1.0);
      case Metric.classicsShare:
        return _share(classicsMs);
      case Metric.thousandsShare:
        return _share(thousandsMs);
      case Metric.tensShare:
        return _share(tensMs);
      case Metric.twentiesShare:
        return _share(twentiesMs);
      case Metric.likes:
        return counters.likes.toDouble();
      case Metric.playlistsCreated:
        return counters.playlistsCreated.toDouble();
      case Metric.quizPlayed:
        return counters.quizPlayed.toDouble();
      case Metric.quizPerfect:
        return counters.quizPerfect.toDouble();
      case Metric.giftsSent:
        return counters.giftsSent.toDouble();
      case Metric.matchesPlayed:
        return counters.matchesPlayed.toDouble();
      case Metric.matchesWon:
        return counters.matchesWon.toDouble();
      case Metric.storiesShared:
        return counters.storiesShared.toDouble();
      case Metric.replayOpened:
        return counters.replayOpened.toDouble();
      case Metric.replayPlaylists:
        return counters.replayPlaylists.toDouble();
      case Metric.profileComplete:
        return counters.profileComplete ? 1 : 0;
      case Metric.firstPlay:
        return plays > 0 ? 1 : 0;
      case Metric.midnightPlay:
        return midnightPlay ? 1 : 0;
      case Metric.sunrisePlay:
        return sunrisePlay ? 1 : 0;
      case Metric.jan1Play:
        return jan1Play ? 1 : 0;
      case Metric.lowSkipPlays:
        return (starts >= 200 && skipRate <= 0.05) ? plays.toDouble() : 0;
      case Metric.weekendWarriorPlays:
        return _share(weekendMs) >= 0.6 ? plays.toDouble() : 0;
      case Metric.weekdayGrinderPlays:
        return (totalMs > 0 && _share(weekendMs) <= 0.1) ? plays.toDouble() : 0;
      case Metric.achievementsUnlocked:
        return achievementsUnlocked.toDouble();
    }
  }
}
