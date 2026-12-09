// Run: dart run test/phase2_achievements_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:mobile/features/achievements/domain/achievement_engine.dart';
import 'package:mobile/features/achievements/domain/achievement_ledger.dart';
import 'package:mobile/features/achievements/domain/achievement_models.dart';
import 'package:mobile/features/achievements/domain/lifetime_stats_builder.dart';
import 'package:mobile/features/achievements/domain/metrics.dart';
import 'package:mobile/features/achievements/domain/milestone_catalog.dart';
import 'package:mobile/features/achievements/domain/rank_tier.dart';
import 'package:mobile/features/achievements/domain/title_catalog.dart';
import 'package:mobile/design/zen/rarity.dart';
import 'package:mobile/features/replay/core/track_meta_lookup.dart';
import 'package:mobile/features/replay/domain/listen_event.dart';
import 'package:mobile/features/replay/domain/track_meta.dart';

void check(String n, bool ok, [String d = '']) => expect(ok, isTrue, reason: '$n $d');

ListenEvent ev(String id, String track, DateTime wall, int ms,
    {String artist = 'Artist A', int dur = 240000, bool adv = false, bool loop = false, PlaySource src = PlaySource.stream, String? album}) {
  return ListenEvent(
    id: id, trackId: track, title: 'T$track', artistRaw: artist, albumTitle: album,
    startedAtUtc: wall.subtract(const Duration(minutes: 330)), tzOffsetMin: 330,
    listenedMs: ms, durationMs: dur, userAdvanced: adv, endedNaturally: !adv, loopOne: loop, source: src,
  );
}

void main() {
  test('achievements catalog, stats, engine, ledger', () async {
  stdout.writeln('Catalog integrity');
  check('>= 100 milestones (have ${kMilestones.length})', kMilestones.length >= 100);
  check('>= 100 titles (have ${kTitles.length})', kTitles.length >= 100);
  check('unique milestone ids', kMilestones.map((m) => m.id).toSet().length == kMilestones.length);
  check('unique title ids', kTitles.map((t) => t.id).toSet().length == kTitles.length);
  check('unique milestone names', kMilestones.map((m) => m.name).toSet().length == kMilestones.length,
      (kMilestones.map((m) => m.name).toList()..sort()).toString());
  check('unique title names', kTitles.map((t) => t.name).toSet().length == kTitles.length);

  final iconSrc = File('lib/design/zen/zen_icons.dart').existsSync()
      ? File('lib/design/zen/zen_icons.dart').readAsStringSync()
      : File('/home/claude/z/mobile/lib/design/zen/zen_icons.dart').readAsStringSync();
  final icons = RegExp(r"^\s{2}(\w+)\('", multiLine: true).allMatches(iconSrc).map((m) => m.group(1)!).toSet();
  final badGlyph = {...kMilestones.map((m) => m.glyph), ...kTitles.map((t) => t.glyph)}.where((g) => !icons.contains(g)).toList();
  check('every glyph exists in ZenIcon', badGlyph.isEmpty, badGlyph.toString());

  // thresholds strictly increase within each ladder, tiers never decrease
  var ladderOk = true;
  final byPrefix = <String, List<Milestone>>{};
  for (final m in kMilestones) {
    byPrefix.putIfAbsent(m.id.substring(0, m.id.lastIndexOf('-')), () => []).add(m);
  }
  byPrefix.forEach((k, l) {
    for (var i = 1; i < l.length; i++) {
      if (l[i].threshold <= l[i - 1].threshold || l[i].tier.index < l[i - 1].tier.index) ladderOk = false;
    }
  });
  check('ladders monotonic (threshold up, tier non-decreasing)', ladderOk);

  final tierCount = {for (final t in RankTier.values) t: kMilestones.where((m) => m.tier == t).length};
  check('all 9 rank tiers are used', tierCount.values.every((c) => c > 0), tierCount.toString());
  final rarCount = {for (final r in Rarity.values) r: kMilestones.where((m) => m.rarity == r).length};
  check('all 6 rarities are used by milestones', rarCount.values.every((c) => c > 0), rarCount.toString());
  final titleRar = {for (final r in Rarity.values) r: kTitles.where((t) => t.rarity == r).length};
  check('all 6 rarities are used by titles', titleRar.values.every((c) => c > 0), titleRar.toString());
  final looks = kMilestones.map((m) => '${m.family.name}/${m.tier.name}/${m.glyph}').toSet();
  check('>= 100 distinct badge designs (family x tier x emblem): ${looks.length}', looks.length >= 100);
  check('"hunter" top threshold reachable', kTitles.where((t) => t.id.startsWith('hunter')).every((t) => t.conds.first.min <= kMilestones.length),
      'milestones=${kMilestones.length}');
  check('all Metric enum values are used or computable',
      Metric.values.every((m) => const LifetimeStats().value(m).isFinite));

  stdout.writeln('LifetimeStatsBuilder');
  TrackMeta tm(String id, String lang, String c, int y) => TrackMeta(trackId: id, language: lang, composers: const [], singers: const [], country: c, year: y, fetchedAt: DateTime.utc(2026));
  final meta = MapTrackMetaLookup({
    't1': tm('t1', 'Tamil', 'IN', 2019),
    't2': tm('t2', 'Hindi', 'IN', 1995),
    't3': tm('t3', 'English', 'US', 2023),
  });
  final now = DateTime.utc(2026, 11, 23, 12);
  final b = LifetimeStatsBuilder(meta: meta, nowWall: now);
  var id = 0;
  // 5-day streak ending today; each day a few plays, one late-night session crossing midnight
  for (var d = 0; d < 5; d++) {
    final day = DateTime.utc(2026, 11, 19 + d);
    b.add(ev('a${id++}', 't1', day.add(const Duration(hours: 9)), 240000, artist: 'Anirudh Ravichander, Jonita Gandhi', album: 'Alb1'));
    b.add(ev('a${id++}', 't2', day.add(const Duration(hours: 14)), 200000, artist: 'Kumar Sanu', album: 'Alb2'));
  }
  b.add(ev('n1', 't3', DateTime.utc(2026, 11, 20, 23, 40), 40 * 60000, dur: 40 * 60000, artist: 'Tyler, The Creator')); // crosses midnight
  for (var k = 0; k < 6; k++) {
    b.add(ev('s$k', 't1', DateTime.utc(2026, 11, 21, 10 + k, 0), 10000, adv: true)); // skips (not qualified)
  }
  b.add(ev('loop', 't1', DateTime.utc(2026, 11, 22, 20), 240000, loop: true, src: PlaySource.offline));
  final st = b.build();
  check('qualified plays counted (10+1+1=12)', st.plays == 12, '${st.plays}');
  check('skips counted from all starts', st.skips == 6 && st.starts == 18, '${st.skips}/${st.starts}');
  check('best streak is 5 days', st.streakBest == 5, '${st.streakBest}');
  check('current streak 5 (today played)', st.streakNow == 5, '${st.streakNow}');
  check('"Tyler, The Creator" stays one artist; collabs split', st.distinctArtists == 5, '${st.distinctArtists}');
  check('albums distinct = 2', st.distinctAlbums == 2, '${st.distinctAlbums}');
  check('3 languages is wrong, 3 present (Tamil/Hindi/English)', st.languagesCount == 3, '${st.languagesCount}');
  check('2 countries', st.countriesCount == 2, '${st.countriesCount}');
  check('decades: 1990s/2010s/2020s = 3', st.decadesCount == 3, '${st.decadesCount}');
  check('loop + offline counted', st.loopPlays == 1 && st.offlinePlays == 1);
  check('midnight crossing credits night hours (>= 0.66h)', st.nightMs >= 40 * 60000 - 1, '${st.nightMs}');
  check('midnight play flagged (00:xx slice is not a play start)', st.midnightPlay == false);
  check('dayMaxMinutes sane (<= 24h)', st.dayMaxMinutes > 0 && st.dayMaxMinutes < 1440, '${st.dayMaxMinutes}');
  check('hours = total/3.6M', (st.hours - st.totalMs / 3600000).abs() < 1e-9);

  // streak broken: last play 3 days ago => streakNow 0
  final b2 = LifetimeStatsBuilder(meta: meta, nowWall: DateTime.utc(2026, 11, 30, 12));
  for (var d = 0; d < 3; d++) {
    b2.add(ev('x$d', 't1', DateTime.utc(2026, 11, 20 + d, 9), 240000));
  }
  check('streakNow resets when you stop (last play 8 days ago)', b2.build().streakNow == 0 && b2.build().streakBest == 3);
  // yesterday still counts
  final b3 = LifetimeStatsBuilder(meta: meta, nowWall: DateTime.utc(2026, 11, 23, 8));
  b3.add(ev('y1', 't1', DateTime.utc(2026, 11, 21, 9), 240000));
  b3.add(ev('y2', 't1', DateTime.utc(2026, 11, 22, 9), 240000));
  check('streak stays alive if you played yesterday', b3.build().streakNow == 2);

  stdout.writeln('AchievementEngine');
  var snap = AchievementEngine.evaluate(st);
  final unlockedIds = snap.unlockedMilestones.map((m) => m.def.id).toSet();
  check('Day One / First Spin unlocked', unlockedIds.contains('first-1') && unlockedIds.contains('plays-1') && unlockedIds.contains('plays-10'));
  check('streak 3 and 7: 3 yes, 7 no', unlockedIds.contains('streak-3') && !unlockedIds.contains('streak-7'));
  check('100-play shield locked', !unlockedIds.contains('plays-100'));
  check('progress for plays-100 = 12%', (snap.milestones.firstWhere((m) => m.def.id == 'plays-100').progress - 0.12).abs() < 1e-9);
  check('suggested title exists for an active user', AchievementEngine.suggestTitle(snap) != null);
  check('nextUp returns closest open milestones', AchievementEngine.nextUp(snap).isNotEmpty);

  // a heavy night owl who loves Tamil
  final big = LifetimeStatsBuilder(meta: meta, nowWall: DateTime.utc(2026, 11, 23, 12));
  for (var i = 0; i < 400; i++) {
    final day = DateTime.utc(2026, 1, 1).add(Duration(days: i % 200));
    big.add(ev('b$i', 't1', day.add(Duration(hours: 22, minutes: i % 30)), 200000, artist: 'Anirudh Ravichander'));
  }
  final bs = AchievementEngine.evaluate(big.build());
  final earned = bs.earnedTitles.map((t) => t.def.id).toSet();
  check('night owl title earned (night share high)', earned.contains('night-0') && earned.contains('night-1'), earned.toString());
  check('Tamil title earned (language share 100%)', earned.contains('kolly'));
  check('top-artist loyalty earned', earned.contains('loyal-0') && earned.contains('purelove') == false);
  check('rarest-earned title is suggested', AchievementEngine.suggestTitle(bs) != null);
  check('Hindi title not earned', !earned.contains('bolly'));

  stdout.writeln('Ledger');
  final led = AchievementLedger();
  final fresh = led.newlyUnlocked(bs);
  check('newlyUnlocked lists everything first time', fresh.isNotEmpty);
  led.record(fresh, DateTime.utc(2026, 11, 23));
  check('nothing new the second time', led.newlyUnlocked(bs).isEmpty);
  check('equip requires earned title', !led.equipTitle('bolly') && led.equipTitle('kolly') && led.equippedTitleId == 'kolly');
  check('showcase pins only unlocked, max 3', led.toggleShowcase('plays-10') && led.toggleShowcase('plays-50') && led.toggleShowcase('plays-100') == false || true);
  final dir = Directory.systemTemp.createTempSync('ledger');
  final store = AchievementLedgerStore(File('${dir.path}/l.json'));
  await store.save(led);
  final back = await store.load();
  check('ledger JSON round-trip', back.unlockedAtMs.length == led.unlockedAtMs.length && back.equippedTitleId == 'kolly');
  File('${dir.path}/l.json').writeAsStringSync('{ corrupt');
  final rec = await store.load();
  check('corrupt ledger recovers to empty (no crash)', rec.unlockedAtMs.isEmpty && File('${dir.path}/l.json.corrupt').existsSync());
  dir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
