import 'achievement_models.dart';
import 'metrics.dart';
import 'rank_tier.dart';

String _n(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// Builds a ladder: thresholds + names -> tiers spread bronze..[max].
List<Milestone> _ladder({
  required String id,
  required Metric metric,
  required AchCategory cat,
  required BadgeFamily family,
  required String glyph,
  required List<num> at,
  required List<String> names,
  required String Function(String n) desc,
  RankTier max = RankTier.legend,
  bool hidden = false,
}) {
  assert(at.length == names.length, id);
  final n = at.length;
  return [
    for (var i = 0; i < n; i++)
      Milestone(
        id: '$id-${at[i]}',
        name: names[i],
        desc: desc(_n(at[i])),
        category: cat,
        metric: metric,
        threshold: at[i].toDouble(),
        tier: n == 1 ? max : RankTier.values[(i * max.index / (n - 1)).round()],
        family: family,
        glyph: glyph,
        hidden: hidden,
      ),
  ];
}

const _vol = AchCategory.volume;
const _tim = AchCategory.time;
const _str = AchCategory.streak;
const _dis = AchCategory.discovery;
const _tas = AchCategory.taste;
const _hab = AchCategory.habits;
const _soc = AchCategory.social;
const _spe = AchCategory.special;

/// 140 milestones across eight categories.
final List<Milestone> kMilestones = List.unmodifiable([
  // ---- Plays (volume)
  ..._ladder(id: 'plays', metric: Metric.plays, cat: _vol, family: BadgeFamily.shield, glyph: 'play',
      at: [1, 10, 50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000, 50000],
      names: ['First Spin', 'Warm-Up', 'Groove Starter', 'Centurion', 'Setlist Regular', 'Half-K Headliner', 'Thousand Club', 'Stadium Filler', 'Five-K Phenom', 'Ten-K Titan', 'Hall of Fame', 'Immortal Rotation'],
      desc: (n) => 'Play $n songs'),
  ..._ladder(id: 'completed', metric: Metric.completedPlays, cat: _vol, family: BadgeFamily.shield, glyph: 'check',
      at: [50, 250, 1000, 5000], names: ['Finisher', 'Full-Song Fan', 'Outro Lover', 'Completionist'],
      desc: (n) => 'Finish $n songs', max: RankTier.maestro),
  ..._ladder(id: 'loops', metric: Metric.loopPlays, cat: _vol, family: BadgeFamily.vinyl, glyph: 'repeat',
      at: [10, 50, 250], names: ['Looper', 'Loop Lord', 'Infinite Loop'],
      desc: (n) => 'Loop a song $n times', max: RankTier.crown),
  ..._ladder(id: 'repeat', metric: Metric.maxTrackPlays, cat: _vol, family: BadgeFamily.vinyl, glyph: 'vinyl',
      at: [5, 10, 25, 50, 100], names: ['On Repeat', "Can't Stop", 'Obsessed', 'Loop Legend', 'Eternal Return'],
      desc: (n) => 'Play one song $n times', max: RankTier.maestro),
  ..._ladder(id: 'offline', metric: Metric.offlinePlays, cat: _vol, family: BadgeFamily.hex, glyph: 'download',
      at: [25, 100, 500], names: ['Downloader', 'Offline Operator', 'Signal Not Needed'],
      desc: (n) => 'Play $n downloaded songs', max: RankTier.diamond),

  // ---- Time
  ..._ladder(id: 'hours', metric: Metric.hours, cat: _tim, family: BadgeFamily.medal, glyph: 'clock',
      at: [1, 5, 10, 24, 50, 100, 250, 500, 1000, 2500],
      names: ['Hour One', 'Five-Hour Drive', 'Ten-Hour Mix', 'Full Day Spin', 'Two-Day Mix', 'Century of Hours', 'Marathon Maker', 'Half-K Hours', 'Thousand-Hour Club', 'Eternal Listener'],
      desc: (n) => 'Listen for $n hours'),
  ..._ladder(id: 'session', metric: Metric.longestSessionMin, cat: _tim, family: BadgeFamily.wings, glyph: 'headphones',
      at: [60, 120, 240, 360, 480], names: ['Hour Session', 'Two-Hour Trance', 'Four-Hour Flow', 'Six-Hour Odyssey', 'Eight-Hour Epic'],
      desc: (n) => 'Listen $n minutes without a long break', max: RankTier.maestro),
  ..._ladder(id: 'daymax', metric: Metric.dayMaxMinutes, cat: _tim, family: BadgeFamily.medal, glyph: 'bars',
      at: [120, 300, 600], names: ['Big Listening Day', 'Day-Long Mix', 'Sound Bath'],
      desc: (n) => 'Listen $n minutes in a single day', max: RankTier.diamond),
  ..._ladder(id: 'night', metric: Metric.nightHours, cat: _tim, family: BadgeFamily.hex, glyph: 'moon',
      at: [5, 25, 100, 250], names: ['Night Shift', 'Moonlit Mixer', 'After-Hours Regular', 'Nocturne Nation'],
      desc: (n) => 'Listen $n hours after dark', max: RankTier.crown),
  ..._ladder(id: 'morning', metric: Metric.morningHours, cat: _tim, family: BadgeFamily.hex, glyph: 'sun',
      at: [5, 25, 100], names: ['Early Bird', 'Sunrise Selector', 'Dawn Chorus'],
      desc: (n) => 'Listen $n hours in the morning', max: RankTier.diamond),

  // ---- Streaks
  ..._ladder(id: 'streak', metric: Metric.streakBest, cat: _str, family: BadgeFamily.shield, glyph: 'flame',
      at: [3, 7, 14, 30, 60, 100, 180, 365],
      names: ['Three-Peat', 'Week One', 'Fortnight Flow', 'Month Strong', 'Sixty Spins', 'Hundred-Day Rhythm', 'Half-Year Hero', 'Year of Music'],
      desc: (n) => 'Listen $n days in a row'),
  ..._ladder(id: 'active', metric: Metric.activeDays, cat: _str, family: BadgeFamily.medal, glyph: 'calendar',
      at: [7, 30, 100, 365], names: ['Week Regular', 'Month Member', 'Hundred Days In', 'Year-Round'],
      desc: (n) => 'Listen on $n different days', max: RankTier.crown),

  // ---- Discovery
  ..._ladder(id: 'artists', metric: Metric.distinctArtists, cat: _dis, family: BadgeFamily.cup, glyph: 'mic',
      at: [5, 10, 25, 50, 100, 250, 500],
      names: ['Curious Ear', 'Ten Voices', 'Crate Digger', 'Fifty Faces', 'Century of Artists', 'Scene Scholar', 'Living Encyclopedia'],
      desc: (n) => 'Listen to $n different artists'),
  ..._ladder(id: 'tracks', metric: Metric.distinctTracks, cat: _dis, family: BadgeFamily.cup, glyph: 'note',
      at: [10, 50, 100, 250, 500, 1000, 2500],
      names: ['Mixtape', 'Fifty Songs', 'Song Hoarder', 'Deep Library', 'Crate Boss', 'Thousand Tracks', 'Infinite Jukebox'],
      desc: (n) => 'Play $n different songs'),
  ..._ladder(id: 'albums', metric: Metric.distinctAlbums, cat: _dis, family: BadgeFamily.cup, glyph: 'disc',
      at: [5, 10, 25, 50, 100], names: ['Sleeve Reader', 'Album Adopter', 'Liner-Notes Lover', 'Shelf Full', 'Record Store Royalty'],
      desc: (n) => 'Listen to $n different albums', max: RankTier.maestro),
  ..._ladder(id: 'newartists', metric: Metric.newArtistsBest, cat: _dis, family: BadgeFamily.star, glyph: 'sparkle',
      at: [5, 10, 25, 50], names: ['Fresh Ears', 'New Wave Hunter', 'Talent Scout', 'A&R Legend'],
      desc: (n) => 'Discover $n new artists in a month', max: RankTier.crown),

  // ---- Taste
  ..._ladder(id: 'languages', metric: Metric.languagesCount, cat: _tas, family: BadgeFamily.hex, glyph: 'globe',
      at: [2, 3, 5, 8], names: ['Bilingual Beats', 'Trilingual Groove', 'Polyglot Playlist', 'Babel Broadcast'],
      desc: (n) => 'Listen in $n languages', max: RankTier.crown),
  ..._ladder(id: 'countries', metric: Metric.countriesCount, cat: _tas, family: BadgeFamily.hex, glyph: 'globe',
      at: [2, 3, 5, 8], names: ['Border Hopper', 'Passport Playlist', 'Globe Trotter', 'World Tour'],
      desc: (n) => 'Hear music from $n countries', max: RankTier.crown),
  ..._ladder(id: 'decades', metric: Metric.decadesCount, cat: _tas, family: BadgeFamily.vinyl, glyph: 'vinyl',
      at: [2, 3, 4], names: ['Time Hopper', 'Era Explorer', 'Generation Bridge'],
      desc: (n) => 'Listen across $n decades', max: RankTier.diamond),

  // ---- Habits & library
  ..._ladder(id: 'likes', metric: Metric.likes, cat: _hab, family: BadgeFamily.star, glyph: 'heartFill',
      at: [10, 50, 250, 1000], names: ['Heart Starter', 'Fan Favorites', "Curator's Heart", 'Heart of Gold'],
      desc: (n) => 'Like $n songs', max: RankTier.crown),
  ..._ladder(id: 'playlists', metric: Metric.playlistsCreated, cat: _hab, family: BadgeFamily.star, glyph: 'playlist',
      at: [1, 5, 10, 25], names: ['First Mixtape', 'Playlist Pro', 'Mix Master', 'Curation Czar'],
      desc: (n) => 'Create $n playlists', max: RankTier.crown),
  ..._ladder(id: 'lowskip', metric: Metric.lowSkipPlays, cat: _hab, family: BadgeFamily.shield, glyph: 'heart',
      at: [200], names: ['Trust the Song'], desc: (n) => 'Play $n songs while skipping under 5%', max: RankTier.diamond),
  ..._ladder(id: 'weekend', metric: Metric.weekendWarriorPlays, cat: _hab, family: BadgeFamily.shield, glyph: 'bolt',
      at: [100], names: ['Weekend Warrior'], desc: (n) => 'Play $n songs, mostly on weekends', max: RankTier.gold),

  // ---- Social / app
  ..._ladder(id: 'quiz', metric: Metric.quizPlayed, cat: _soc, family: BadgeFamily.star, glyph: 'sparkle',
      at: [1, 10, 50], names: ['Quiz Rookie', 'Quiz Regular', 'Quiz Veteran'], desc: (n) => 'Play $n Replay quizzes', max: RankTier.diamond),
  ..._ladder(id: 'quizperfect', metric: Metric.quizPerfect, cat: _soc, family: BadgeFamily.crown, glyph: 'crown',
      at: [1, 5, 20], names: ['Flawless', 'Perfectionist', 'Untouchable'], desc: (n) => 'Score a perfect quiz $n times', max: RankTier.ace),
  ..._ladder(id: 'gifts', metric: Metric.giftsSent, cat: _soc, family: BadgeFamily.star, glyph: 'gift',
      at: [1, 5, 20], names: ['First Gift', 'Generous Ear', 'Gift Giver'], desc: (n) => 'Gift $n songs', max: RankTier.diamond),
  ..._ladder(id: 'matches', metric: Metric.matchesPlayed, cat: _soc, family: BadgeFamily.star, glyph: 'users',
      at: [1, 5, 20], names: ['First Match', 'Rivalry', 'Match Maker'], desc: (n) => 'Play $n taste matches', max: RankTier.diamond),
  ..._ladder(id: 'matchwins', metric: Metric.matchesWon, cat: _soc, family: BadgeFamily.crown, glyph: 'trophy',
      at: [1, 5, 20], names: ['First Win', 'Winning Streak', 'Undisputed'], desc: (n) => 'Win $n taste matches', max: RankTier.ace),
  ..._ladder(id: 'stories', metric: Metric.storiesShared, cat: _soc, family: BadgeFamily.star, glyph: 'share',
      at: [1, 5, 25], names: ['Story Teller', 'Sharing Is Caring', 'Influencer'], desc: (n) => 'Share $n Replay stories', max: RankTier.diamond),
  ..._ladder(id: 'opens', metric: Metric.replayOpened, cat: _soc, family: BadgeFamily.medal, glyph: 'eye',
      at: [1, 10, 50], names: ['Replay Rookie', 'Replay Regular', 'Replay Addict'], desc: (n) => 'Open Replay $n times', max: RankTier.diamond),
  ..._ladder(id: 'replaymix', metric: Metric.replayPlaylists, cat: _soc, family: BadgeFamily.cup, glyph: 'playlist',
      at: [1, 5, 15], names: ['Replay Mixer', 'Mix Maker', 'Mix Machine'], desc: (n) => 'Turn Replay into $n playlists', max: RankTier.diamond),
  ..._ladder(id: 'profile', metric: Metric.profileComplete, cat: _soc, family: BadgeFamily.shield, glyph: 'user',
      at: [1], names: ['ID Card'], desc: (_) => 'Complete your profile', max: RankTier.silver),

  // ---- Specials (surprises)
  ..._ladder(id: 'first', metric: Metric.firstPlay, cat: _spe, family: BadgeFamily.crown, glyph: 'play',
      at: [1], names: ['Day One'], desc: (_) => 'Play your first song', max: RankTier.bronze),
  ..._ladder(id: 'midnight', metric: Metric.midnightPlay, cat: _spe, family: BadgeFamily.hex, glyph: 'moon',
      at: [1], names: ['Midnight Mover'], desc: (_) => 'Press play right after midnight', max: RankTier.gold, hidden: true),
  ..._ladder(id: 'sunrise', metric: Metric.sunrisePlay, cat: _spe, family: BadgeFamily.hex, glyph: 'sun',
      at: [1], names: ['Sunrise Session'], desc: (_) => 'Press play at sunrise', max: RankTier.gold, hidden: true),
  ..._ladder(id: 'newyear', metric: Metric.jan1Play, cat: _spe, family: BadgeFamily.star, glyph: 'sparkle',
      at: [1], names: ['New Year Beat'], desc: (_) => 'Start the year with music', max: RankTier.platinum, hidden: true),
  ..._ladder(id: 'tenday', metric: Metric.sameTrackOneDay, cat: _spe, family: BadgeFamily.vinyl, glyph: 'repeat',
      at: [10], names: ['Ten in a Day'], desc: (n) => 'Play one song $n times in a day', max: RankTier.platinum, hidden: true),
  ..._ladder(id: 'allday', metric: Metric.daypartsOneDay, cat: _spe, family: BadgeFamily.crown, glyph: 'sun',
      at: [4], names: ['All-Day Soundtrack'], desc: (_) => 'Listen morning, noon, evening and night in one day', max: RankTier.diamond, hidden: true),
]);

/// Lookup by id.
final Map<String, Milestone> kMilestoneById = {for (final m in kMilestones) m.id: m};
