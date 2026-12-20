// Phase 0: trustworthy data core (period filter, hour split, percent rounding,
// streaming reader, isolate compute, cache, dedupe, 100k scale).
// Run: flutter test test/replay/phase0_core_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mobile/features/replay/core/artist_names.dart';
import 'package:mobile/features/replay/core/exclusion_snapshot.dart';
import 'package:mobile/features/replay/core/percent.dart';
import 'package:mobile/features/replay/core/replay_compute.dart';
import 'package:mobile/features/replay/core/time_split.dart';
import 'package:mobile/features/replay/core/track_meta_lookup.dart';
import 'package:mobile/features/replay/data/replay_journal_reader.dart';
import 'package:mobile/features/replay/domain/listen_event.dart';
import 'package:mobile/features/replay/domain/replay_engine.dart';
import 'package:mobile/features/replay/domain/replay_period.dart';

void check(String name, bool ok, [String detail = '']) =>
    expect(ok, isTrue, reason: '$name $detail');

ListenEvent ev(String id, String track, DateTime wallStart, int listenedMs,
    {String artist = 'Anirudh Ravichander', int dur = 240000, int tz = 330, bool adv = false}) {
  // wallStart is local wall clock expressed as UTC-flagged; convert to real UTC.
  final utc = wallStart.subtract(Duration(minutes: tz));
  return ListenEvent(
    id: id, trackId: track, title: 'T-$track', artistRaw: artist,
    startedAtUtc: utc, tzOffsetMin: tz, listenedMs: listenedMs, durationMs: dur,
    userAdvanced: adv, endedNaturally: !adv,
  );
}

void main() {
  test('phase 0 core verification', () async {
  stdout.writeln('ArtistNames');
  check('keeps "Tyler, The Creator"', ArtistNames.split('Tyler, The Creator').join('|') == 'Tyler, The Creator');
  check('keeps AC/DC', ArtistNames.split('AC/DC').join('|') == 'AC/DC');
  check('splits comma + & + feat', ArtistNames.split('A, B & C feat. D').join('|') == 'A|B|C|D');
  check('(feat. X)', ArtistNames.split('Hero (feat. Zed)').join('|') == 'Hero|Zed');
  check('indivisible inside longer credit',
      ArtistNames.split('Simon & Garfunkel, Paul').join('|') == 'Simon & Garfunkel|Paul',
      ArtistNames.split('Simon & Garfunkel, Paul').join('|'));
  check('Sachin-Jigar intact', ArtistNames.split('Sachin-Jigar').length == 1);
  check('dedupe case-insens', ArtistNames.split('Sid Sriram, sid sriram').length == 1);
  check('empty', ArtistNames.split('  ').isEmpty);

  stdout.writeln('roundPercentsTo100');
  check('README example', roundPercentsTo100([52.4, 27.6, 12.3, 7.7]).join(',') == '52,28,12,8');
  check('zeros', roundPercentsTo100([0, 0]).join(',') == '0,0');
  final rnd = Random(7);
  var allSum100 = true;
  for (var t = 0; t < 2000; t++) {
    final n = 1 + rnd.nextInt(9);
    final v = [for (var i = 0; i < n; i++) rnd.nextInt(1000)];
    if (v.every((x) => x == 0)) continue;
    if (roundPercentsTo100(v).fold<int>(0, (a, b) => a + b) != 100) allSum100 = false;
  }
  check('fuzz: always sums to 100 (2000 cases)', allSum100);

  stdout.writeln('splitMsAcrossHours');
  final s = splitMsAcrossHours(DateTime.utc(2026, 11, 30, 22, 55), 20 * 60000);
  check('22:55 + 20min -> 5m@22, 15m@23', s.length == 2 && s[0].hour == 22 && s[0].ms == 300000 && s[1].hour == 23 && s[1].ms == 900000);
  final m = splitMsAcrossHours(DateTime.utc(2026, 11, 30, 23, 50), 30 * 60000);
  check('crosses midnight: day + weekday change',
      m.length == 2 && m[0].dayKey == '2026-11-30' && m[1].dayKey == '2026-12-01' && m[1].hour == 0 && m[1].weekday == DateTime.tuesday,
      m.map((x) => '${x.dayKey}@${x.hour}:${x.ms}').join(' '));
  check('slices sum == input', splitMsAcrossHours(DateTime.utc(2026, 1, 1, 3, 17, 42), 7777777).fold<int>(0, (a, b) => a + b.ms) == 7777777);
  check('clamps absurd input', splitMsAcrossHours(DateTime.utc(2026, 1, 1), 999999999).fold<int>(0, (a, b) => a + b.ms) == 43200000);

  stdout.writeln('ReplayEngine');
  final nov = ReplayPeriod.month(DateTime.utc(2026, 11, 1));
  final events = <ListenEvent>[
    ev('o1', 'a', DateTime.utc(2026, 10, 10, 10), 200000),
    ev('o2', 'a', DateTime.utc(2026, 10, 11, 10), 200000),
    ev('o3', 'b', DateTime.utc(2026, 10, 12, 10), 200000),
    ev('n1', 'a', DateTime.utc(2026, 11, 3, 9), 240000),
    ev('n2', 'c', DateTime.utc(2026, 11, 4, 22, 55), 20 * 60000, dur: 20 * 60000, artist: 'Tyler, The Creator'),
    ev('d1', 'a', DateTime.utc(2025, 3, 3, 9), 240000), // far outside both
  ];
  const engine = ReplayEngine();
  // feed ALL events (the old screen did exactly this) -> engine must self-filter
  final agg = await engine.compute(period: nov, events: Stream.fromIterable(events), metaStore: const MapTrackMetaLookup({}));
  check('period guard: only November counted (2 plays)', agg.totalStarts == 2, 'starts=${agg.totalStarts}');
  check('total ms is November only', agg.totalListenedMs == 240000 + 20 * 60000, '${agg.totalListenedMs}');
  check('hour split in aggregate (22h=5m, 23h=15m)', agg.daypart.hourlyMs[22] == 300000 && agg.daypart.hourlyMs[23] == 900000,
      '${agg.daypart.hourlyMs[22]}/${agg.daypart.hourlyMs[23]}');
  check('night daypart gets 20m', agg.daypart.nightMs == 20 * 60000, '${agg.daypart.nightMs}');
  check('"Tyler, The Creator" is one artist', agg.topArtists.any((a) => a.artistName == 'Tyler, The Creator') && !agg.topArtists.any((a) => a.artistName == 'The Creator'));
  check('unknown meta => no phantom India', agg.geography.isEmpty, '${agg.geography.length}');
  check('heatmap has Nov days only', agg.heatmapDays.keys.every((k) => k.startsWith('2026-11')), agg.heatmapDays.keys.join(','));

  stdout.writeln('Journal reader + compute (real files, real Isolate)');
  final dir = await Directory.systemTemp.createTemp('replay_t');
  final jf = File('${dir.path}/listen_journal.jsonl');
  final lines = StringBuffer();
  for (final e in events) {
    lines.writeln(jsonEncode(e.toJson()));
  }
  lines.writeln(jsonEncode(events[3].toJson())); // duplicate event id (retried write)
  lines.writeln('{"id":"bad","trackId":"x","startedAt":"not-a-date","listenedMs":5}'); // garbage ts
  lines.writeln('{"truncated": '); // app killed mid-write
  lines.writeln('');
  await jf.writeAsString(lines.toString());

  var corruptSeen = 0;
  final readBack = await const ReplayJournalReader().readEvents(jf, onCorruptLine: (c) => corruptSeen = c).toList();
  check('bad timestamp + truncated line counted corrupt (2)', corruptSeen == 2, 'corrupt=$corruptSeen');
  check('good lines all read', readBack.length == events.length + 1, '${readBack.length}');

  final req = ReplayComputeRequest(journalPath: jf.path, period: nov);
  final inline = await computeReplay(req);
  final bg = await computeReplayInBackground(req);
  check('dedupe: retried event counted once', inline.current.totalStarts == 2, '${inline.current.totalStarts}');
  check('previous period = October (3 plays)', inline.previous!.totalStarts == 3, '${inline.previous?.totalStarts}');
  check('isolate result == inline result', bg.current.totalListenedMs == inline.current.totalListenedMs && bg.previous!.totalStarts == 3 && bg.corruptLines == 2);

  final excl = ExclusionSnapshot(trackIds: {'c'});
  final ex = await computeReplay(ReplayComputeRequest(journalPath: jf.path, period: nov, exclusions: excl));
  check('exclusions applied at read time', ex.current.totalStarts == 1, '${ex.current.totalStarts}');

  final k1 = await ReplayResultCache.keyFor(req, 'sig1');
  await jf.writeAsString('${jsonEncode(ev('n9', 'a', DateTime.utc(2026, 11, 9, 9), 100000).toJson())}\n', mode: FileMode.append);
  final k2 = await ReplayResultCache.keyFor(req, 'sig1');
  check('cache key changes when journal grows', k1 != k2);

  stdout.writeln('Scale: 100k events');
  final big = File('${dir.path}/big.jsonl');
  final sink = big.openWrite();
  final r = Random(1);
  final base = DateTime.utc(2025, 1, 1);
  for (var i = 0; i < 100000; i++) {
    final t = base.add(Duration(minutes: i * 9 + r.nextInt(5)));
    sink.writeln(jsonEncode(ev('e$i', 't${r.nextInt(900)}', t, 30000 + r.nextInt(200000), artist: 'Artist ${r.nextInt(150)}').toJson()));
  }
  await sink.close();
  final sw = Stopwatch()..start();
  final res = await computeReplayInBackground(ReplayComputeRequest(journalPath: big.path, period: ReplayPeriod.year(DateTime.utc(2025, 6, 1))));
  sw.stop();
  stdout.writeln('       100k-event journal -> year aggregate in ${sw.elapsedMilliseconds} ms (read=${res.eventsRead}, in-period=${res.current.totalStarts})');
  check('100k events handled', res.eventsRead == 100000 && res.current.totalStarts > 0);
  check('under 5s even on this sandbox', sw.elapsedMilliseconds < 5000);

  await dir.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
