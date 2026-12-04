import '../../../design/zen/rarity.dart';
import 'achievement_models.dart';
import 'metrics.dart';

const _vol = AchCategory.volume;
const _tim = AchCategory.time;
const _str = AchCategory.streak;
const _dis = AchCategory.discovery;
const _tas = AchCategory.taste;
const _hab = AchCategory.habits;
const _soc = AchCategory.social;
const _spe = AchCategory.special;

TitleDef _t(String id, String name, String desc, Rarity r, String glyph, AchCategory cat, List<TitleCond> c) =>
    TitleDef(id: id, name: name, desc: desc, rarity: r, glyph: glyph, category: cat, conds: c);

const _enough = TitleCond(Metric.plays, 100);
const _lots = TitleCond(Metric.plays, 200);

/// Rarity spread for ladder step i of n, capped at [max].
Rarity _r(int i, int n, Rarity max) => Rarity.values[n == 1 ? max.index : (i * max.index / (n - 1)).round()];

/// Ladder of titles on one metric.
List<TitleDef> _ladder(String id, String glyph, AchCategory cat, Metric m, List<double> at, List<String> names,
    List<String> descs, Rarity max,
    {List<TitleCond> extra = const []}) {
  assert(at.length == names.length && names.length == descs.length, id);
  return [
    for (var i = 0; i < at.length; i++)
      _t('$id-$i', names[i], descs[i], _r(i, at.length, max), glyph, cat, [TitleCond(m, at[i]), ...extra]),
  ];
}

/// 110+ titles. Each is earned from real listening behaviour.
final List<TitleDef> kTitles = List.unmodifiable([
  _t('new', 'Fresh Ears', 'Just getting started', Rarity.common, 'headphones', _vol, [const TitleCond(Metric.plays, 1)]),

  // Night / morning / day parts
  ..._ladder('night', 'moon', _tim, Metric.nightShare, [0.15, 0.25, 0.35, 0.5],
      ['Night Walker', 'Midnight Maestro', 'Moonlit Monarch', 'Nocturne Legend'],
      ['A good chunk of your music happens after dark', 'The late hours are your stage', 'You rule the quiet hours', 'Half your listening happens at night'],
      Rarity.legendary, extra: [_enough]),
  ..._ladder('morning', 'sun', _tim, Metric.morningShare, [0.15, 0.25, 0.35],
      ['Morning Maker', 'Dawn Director', 'Sunrise Sovereign'],
      ['You start the day with sound', 'Mornings belong to your playlists', 'You rise with the music'],
      Rarity.epic, extra: [_enough]),
  ..._ladder('midday', 'sun', _tim, Metric.afternoonShare, [0.4, 0.55],
      ['Midday Maverick', 'Afternoon Authority'], ['Peak listening at midday', 'Your afternoons never go quiet'], Rarity.rare, extra: [_enough]),
  ..._ladder('evening', 'moon', _tim, Metric.eveningShare, [0.4, 0.55],
      ['Golden Hour Guru', 'Evening Ensemble'], ['Sunset is your prime time', 'Evenings are your concert hall'], Rarity.rare, extra: [_enough]),
  ..._ladder('weekend', 'bolt', _tim, Metric.weekendShare, [0.45, 0.6],
      ['Weekend Warrior', 'Saturday Sovereign'], ['The weekend is when you listen most', 'You save your best listening for the weekend'], Rarity.epic, extra: [_enough]),
  _t('grinder', 'Weekday Grinder', 'Music powers your weekdays', Rarity.rare, 'clock', _tim, [const TitleCond(Metric.weekdayGrinderPlays, 200)]),
  _t('quietstorm', 'Quiet Storm', 'Night listener who rarely skips', Rarity.epic, 'moon', _tim,
      [const TitleCond(Metric.nightShare, 0.4), const TitleCond(Metric.skipRate, 0, max: 0.1), _enough]),
  _t('nightday', 'Night & Day', 'Equal parts sunrise and moonlight', Rarity.legendary, 'sun', _tim,
      [const TitleCond(Metric.nightShare, 0.25), const TitleCond(Metric.morningShare, 0.25), _enough]),

  // Loyalty
  ..._ladder('loyal', 'heartFill', _hab, Metric.topArtistShare, [0.2, 0.3, 0.45, 0.6],
      ['Loyal Listener', 'Devoted Fan', 'Superfan', 'Stan Supreme'],
      ['One artist keeps coming back', 'A favorite artist runs your rotation', 'Your top artist owns your history', 'One artist, nearly all the time'],
      Rarity.legendary, extra: [_enough]),
  _t('purelove', 'Pure Devotion', 'A huge share of your hours go to one artist', Rarity.mythic, 'crown', _hab,
      [const TitleCond(Metric.topArtistShare, 0.6), const TitleCond(Metric.hours, 100)]),

  // Explorer
  ..._ladder('explorer', 'globe', _dis, Metric.explorerRatio, [0.08, 0.15, 0.25, 0.35],
      ['Wanderer', 'Explorer', 'Pathfinder', 'Trailblazer'],
      ['You like to roam', 'New artists keep finding you', 'You chart unknown territory', 'A new voice almost every few plays'],
      Rarity.legendary, extra: [_lots]),
  _t('cartographer', 'Cartographer', 'Mapping the whole music world', Rarity.epic, 'globe', _dis,
      [const TitleCond(Metric.distinctArtists, 150), const TitleCond(Metric.explorerRatio, 0.1)]),
  ..._ladder('scout', 'sparkle', _dis, Metric.newArtistsBest, [10, 25, 50],
      ['Talent Spotter', 'Scene Breaker', 'Underground Oracle'],
      ['You find artists before others do', 'A month of nonstop discovery', 'You live on the bleeding edge'], Rarity.legendary),
  _t('digger', 'Deep Cut Digger', 'You go beyond the hits', Rarity.rare, 'vinyl', _dis,
      [const TitleCond(Metric.distinctTracks, 500), const TitleCond(Metric.explorerRatio, 0.08)]),
  _t('archivist', 'Album Archivist', 'A shelf full of full albums', Rarity.rare, 'disc', _dis, [const TitleCond(Metric.distinctAlbums, 50)]),
  _t('setlist', 'Setlist Sage', 'A thousand different songs played', Rarity.epic, 'note', _dis, [const TitleCond(Metric.distinctTracks, 1000)]),

  // Repeat / loops
  ..._ladder('repeater', 'repeat', _hab, Metric.maxTrackPlays, [10, 25, 100],
      ['Repeat Offender', 'Loop Master', 'One-Song Wonder'],
      ['One song got the repeat treatment', 'Some songs deserve a hundred plays', 'A single song, played again and again'], Rarity.legendary),
  _t('rotation', 'Heavy Rotation Hero', 'Loops and repeats are your thing', Rarity.epic, 'repeat', _hab,
      [const TitleCond(Metric.maxTrackPlays, 50), const TitleCond(Metric.loopPlays, 50)]),

  // Endurance
  ..._ladder('haul', 'headphones', _tim, Metric.longestSessionMin, [120, 240, 360],
      ['Long Hauler', 'Marathon Master', 'Endurance Emperor'],
      ['A long session without a break', 'Hours of nonstop music', 'You can listen all day'], Rarity.legendary),
  ..._ladder('daylong', 'bars', _tim, Metric.dayMaxMinutes, [300, 600],
      ['All-Day Listener', 'Sound Bath Soul'], ['A day filled with music', 'Ten hours of sound in one day'], Rarity.epic),
  _t('roundclock', 'Round-the-Clock', 'Music in every part of the day', Rarity.epic, 'clock', _tim,
      [const TitleCond(Metric.daypartsOneDay, 4), const TitleCond(Metric.plays, 300)]),

  // Completion / skipping
  ..._ladder('patient', 'check', _hab, Metric.completionRate, [0.8, 0.9, 0.95],
      ['Patient Ear', 'Outro Lover', 'Track Completionist'],
      ['You usually let songs finish', 'You rarely cut a song short', 'Almost every song, start to end'], Rarity.epic, extra: [_lots]),
  ..._ladder('skipper', 'next', _hab, Metric.skipRate, [0.3, 0.45, 0.6],
      ['Channel Surfer', 'Chaos DJ', 'Skip Sensei'],
      ['You hop around a lot', 'Nothing holds you for long', 'You know in seconds what you like'], Rarity.epic, extra: [_lots]),
  _t('trusting', 'Trusting Ear', 'You rarely skip', Rarity.uncommon, 'heart', _hab,
      [const TitleCond(Metric.skipRate, 0, max: 0.1), const TitleCond(Metric.plays, 300)]),
  _t('zerozen', 'Zero-Skip Zen', 'Almost nothing gets skipped', Rarity.epic, 'heartFill', _hab,
      [const TitleCond(Metric.skipRate, 0, max: 0.03), const TitleCond(Metric.plays, 500)]),

  // Languages & scenes
  ..._ladder('poly', 'globe', _tas, Metric.languagesCount, [3, 5, 8],
      ['Polyglot Pulse', 'Babel Beats', 'Linguist of Sound'],
      ['Music in several languages', 'Five tongues, one playlist', 'Eight languages and counting'], Rarity.legendary),
  _t('kolly', 'Kollywood Kingpin', 'Tamil music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Tamil', 0.6), _lots]),
  _t('bolly', 'Bollywood Baron', 'Hindi music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Hindi', 0.6), _lots]),
  _t('tolly', 'Tollywood Titan', 'Telugu music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Telugu', 0.6), _lots]),
  _t('molly', 'Mollywood Maestro', 'Malayalam music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Malayalam', 0.6), _lots]),
  _t('sandal', 'Sandalwood Star', 'Kannada music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Kannada', 0.6), _lots]),
  _t('punjabi', 'Punjabi Powerhouse', 'Punjabi music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Punjabi', 0.6), _lots]),
  _t('bangla', 'Bangla Beat Boss', 'Bengali music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Bengali', 0.6), _lots]),
  _t('marathi', 'Marathi Melody Maker', 'Marathi music runs your world', Rarity.epic, 'mic', _tas, [const TitleCond.lang('Marathi', 0.6), _lots]),
  _t('globalpop', 'Global Pop Pilot', 'English-language hits fill your day', Rarity.rare, 'globe', _tas, [const TitleCond.lang('English', 0.6), _lots]),
  _t('kwave', 'K-Wave Captain', 'Korean music runs your world', Rarity.epic, 'sparkle', _tas, [const TitleCond.lang('Korean', 0.5), _lots]),
  ..._ladder('globe', 'globe', _tas, Metric.countriesCount, [3, 5, 8],
      ['Globetrotter Ears', 'World Wide Wave', 'Planet Playlist'],
      ['Music from a few countries', 'Sounds from five countries', 'A whole planet of music'], Rarity.legendary),

  // Eras
  ..._ladder('retro', 'vinyl', _tas, Metric.classicsShare, [0.3, 0.5],
      ['Retro Royalty', 'Vintage Virtuoso'], ['Classic songs are your comfort', 'You live in the golden age'], Rarity.epic, extra: [_enough]),
  _t('y2k', 'Y2K Vibes', 'The 2000s are your sound', Rarity.rare, 'disc', _tas, [const TitleCond(Metric.thousandsShare, 0.4), _enough]),
  _t('decadedancer', 'Decade Dancer', 'The 2010s are your sound', Rarity.rare, 'disc', _tas, [const TitleCond(Metric.tensShare, 0.4), _enough]),
  _t('freshdrop', 'Fresh Drop Fiend', 'You stay on the newest releases', Rarity.rare, 'sparkle', _tas, [const TitleCond(Metric.twentiesShare, 0.5), _enough]),
  _t('renaissance', 'Renaissance Ear', 'Many languages, many eras, many artists', Rarity.mythic, 'sparkle', _tas,
      [const TitleCond(Metric.languagesCount, 5), const TitleCond(Metric.decadesCount, 3), const TitleCond(Metric.distinctArtists, 100)]),

  // Streaks
  ..._ladder('habit', 'flame', _str, Metric.streakBest, [7, 30, 100, 365],
      ['Daily Dose', 'Habit Hero', 'Hundred-Day Hero', 'Eternal Flame'],
      ['A week of daily listening', 'Thirty days without missing one', 'A hundred days in a row', 'A full year, every day'], Rarity.mythic),

  // Volume
  ..._ladder('hoursv', 'headphones', _vol, Metric.hours, [10, 50, 250, 1000, 2500],
      ['Rookie Listener', 'Seasoned Listener', 'Audio Veteran', 'Sound Sage', 'Music Immortal'],
      ['Ten hours in the books', 'Fifty hours of music', 'Hundreds of hours deep', 'A thousand hours of sound', 'Music is part of who you are'], Rarity.mythic),
  _t('sonicmonarch', 'Sonic Monarch', 'Vast hours, many artists, long streaks', Rarity.mythic, 'crown', _vol,
      [const TitleCond(Metric.hours, 1000), const TitleCond(Metric.distinctArtists, 250), const TitleCond(Metric.streakBest, 100)]),

  // Library
  ..._ladder('collector', 'heartFill', _hab, Metric.likes, [25, 100, 500],
      ['Heart Collector', 'Crate King', 'Curator Supreme'], ['A growing pile of favorites', 'Your likes are a library', 'A truly massive collection'], Rarity.legendary),
  ..._ladder('mixer', 'playlist', _hab, Metric.playlistsCreated, [3, 10, 25],
      ['Mixtape Maker', 'Playlist Architect', 'Curation Czar'], ['You build playlists', 'Playlists are your craft', 'A curator through and through'], Rarity.legendary),
  ..._ladder('offline', 'download', _hab, Metric.offlinePlays, [100, 500],
      ['Signal-Free Soul', 'Offline Overlord'], ['Downloads keep your music going', 'You are never without your music'], Rarity.epic),

  // Social
  ..._ladder('gifter', 'gift', _soc, Metric.giftsSent, [3, 10, 25],
      ['Song Sender', 'Gift Guru', 'Gift Giver Royale'], ['You share songs with friends', 'A generous ear', 'Always gifting great music'], Rarity.epic),
  ..._ladder('dueler', 'users', _soc, Metric.matchesWon, [3, 10],
      ['Duel Winner', 'Match Master'], ['Winning taste battles', 'Few can out-taste you'], Rarity.epic),
  ..._ladder('quizzer', 'sparkle', _soc, Metric.quizPerfect, [3, 10],
      ['Quiz Ace', 'Quiz Whiz'], ['Perfect scores add up', 'You know your own music'], Rarity.epic),
  ..._ladder('hunter', 'trophy', _spe, Metric.achievementsUnlocked, [25, 50, 100, 130],
      ['Badge Hunter', 'Trophy Hunter', 'Hall of Famer', 'Completionist Supreme'],
      ['A solid pile of badges', 'Half a hundred achievements', 'One hundred badges earned', 'You collected nearly everything'], Rarity.mythic),
]);

final Map<String, TitleDef> kTitleById = {for (final t in kTitles) t.id: t};
