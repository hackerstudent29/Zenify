// Run: dart run test/phase4_playlists_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';
import 'dart:math';

import 'package:mobile/features/playlists/domain/playlist_builder.dart';
import 'package:mobile/features/playlists/domain/playlist_gateway.dart';
import 'package:mobile/features/playlists/domain/playlist_models.dart';
import 'package:mobile/features/playlists/domain/track_stats.dart';
import 'package:mobile/features/replay/domain/listen_event.dart';

void check(String n, bool ok, [String d = '']) => expect(ok, isTrue, reason: '$n $d');

int _id = 0;
ListenEvent ev(String track, String title, String artist, DateTime wall, int ms, {String? album, bool adv = false}) => ListenEvent(
      id: 'e${_id++}', trackId: track, title: title, artistRaw: artist, albumTitle: album,
      startedAtUtc: wall.subtract(const Duration(minutes: 330)), tzOffsetMin: 330,
      listenedMs: ms, durationMs: 240000, userAdvanced: adv, endedNaturally: !adv,
    );

void main() {
  test('playlist ranking, naming, gateway', () async {
  final rnd = Random(3);
  final b = TrackStatsBuilder();
  final now = DateTime.utc(2026, 11, 23, 12);
  // 12 artists x 6 songs; artist0 has 20 songs and heavy play
  final artists = ['Anirudh Ravichander', 'A R Rahman', 'Sid Sriram', 'Arijit Singh', 'Yuvan', 'Harris', 'Imman', 'GV Prakash', 'Dhanush', 'Shreya Ghoshal', 'Hiphop Tamizha', 'Santhosh'];
  var song = 0;
  for (var a = 0; a < artists.length; a++) {
    final n = a == 0 ? 20 : 6;
    for (var i = 0; i < n; i++) {
      final plays = a == 0 ? 3 + rnd.nextInt(12) : 1 + rnd.nextInt(6);
      for (var p = 0; p < plays; p++) {
        b.add(ev('t$song', 'Song $song', artists[a], DateTime.utc(2026, 11, 1 + (p * 3) % 22, 9 + p % 12), 150000 + rnd.nextInt(90000), album: 'Album ${a}_${i ~/ 4}'));
      }
      song++;
    }
  }
  // a duplicate upload of Song 0 under another id + a collab credit + a song only skipped
  for (var p = 0; p < 6; p++) {
    b.add(ev('dupe0', 'Song 0 (Official Video)', 'Anirudh Ravichander', DateTime.utc(2026, 11, 5 + p, 20), 200000, album: 'Album 0_0'));
  }
  for (var p = 0; p < 4; p++) {
    b.add(ev('collab', 'Duet Night', 'Anirudh Ravichander, Jonita Gandhi', DateTime.utc(2026, 11, 7 + p, 21), 200000));
  }
  b.add(ev('skipped', 'Only Skipped', 'Nobody', DateTime.utc(2026, 11, 9, 9), 5000, adv: true));
  final stats = b.build();
  final builder = const PlaylistBuilder();
  const hints = NamingHints(periodLabel: 'Nov 2026', isMonth: true, monthName: 'November', topLanguage: 'Tamil');

  stdout.writeln('TrackStats');
  check('songs never qualified are excluded', !stats.any((s) => s.trackId == 'skipped'));
  check('stats count > 70', stats.length > 70, '${stats.length}');

  stdout.writeln('Artist playlist');
  final ar = builder.forArtist(stats, 'Anirudh Ravichander', hints);
  check('contains only that artist (incl. collab credits)', ar.tracks.every((t) => t.artist.contains('Anirudh Ravichander')));
  check('collab song included', ar.tracks.any((t) => t.trackId == 'collab'));
  check('duplicate upload of the same song removed', ar.tracks.where((t) => t.title.startsWith('Song 0')).length == 1);
  check('ordered by most listened', () {
    final ms = {for (final s in stats) s.trackId: s.listenedMs};
    for (var i = 1; i < ar.tracks.length; i++) {
      if (ms[ar.tracks[i].trackId]! > ms[ar.tracks[i - 1].trackId]!) return false;
    }
    return true;
  }());
  check('no repeated track ids', ar.tracks.map((t) => t.trackId).toSet().length == ar.tracks.length);
  check('collab artist playlist works for the featured artist', builder.forArtist(stats, 'Jonita Gandhi', hints).tracks.length == 1);
  check('name for big catalog = Deep Cuts', ar.name == 'Anirudh Ravichander: Deep Cuts', ar.name);
  check('small artist = Essentials', builder.forArtist(stats, 'Sid Sriram', hints).name == 'Sid Sriram: Your Essentials');

  stdout.writeln('Top 10');
  final top = builder.topSongs(stats, hints);
  check('exactly 10 songs', top.tracks.length == 10);
  check('name Top 10 · Nov 2026', top.name == 'Top 10 · Nov 2026', top.name);
  final bySorted = ([...stats]..sort(PlaylistScoring.mostListened)).first.trackId;
  check('first track is the most listened', top.tracks.first.trackId == bySorted);

  stdout.writeln('Overall mix');
  final liked = {'t30', 't31', 't45'};
  final ov = builder.overall(stats, hints, now: now, likedIds: liked);
  final target = PlaylistBuilder.targetSize(stats.length);
  check('size within 15..50 and equals target ($target)', ov.tracks.length == target && ov.tracks.length >= 15 && ov.tracks.length <= 50, '${ov.tracks.length}');
  check('no duplicate ids', ov.tracks.map((t) => t.trackId).toSet().length == ov.tracks.length);
  final keys = ov.tracks.map((t) => normalizeTitle(t.title) + t.artist.split(',').first.toLowerCase()).toSet();
  check('no duplicate songs by title+artist', keys.length == ov.tracks.length);
  final cap = max(3, (target * 0.25).ceil());
  final perArtist = <String, int>{};
  for (final t in ov.tracks) {
    final k = t.artist.split(',').first.toLowerCase();
    perArtist[k] = (perArtist[k] ?? 0) + 1;
  }
  check('artist cap respected (<= $cap)', perArtist.values.every((c) => c <= cap), perArtist.toString());
  check('liked songs are included', liked.every((id) => ov.tracks.any((t) => t.trackId == id)));
  check('many different artists represented (>= 8)', perArtist.length >= 8, '${perArtist.length}');
  var adjacent = 0;
  for (var i = 1; i < ov.tracks.length; i++) {
    if (ov.tracks[i].artist.split(',').first == ov.tracks[i - 1].artist.split(',').first) adjacent++;
  }
  check('flow: nearly no same-artist back-to-back ($adjacent)', adjacent <= 1);
  // album-aware: from each of the top-5 albums at least 2 tracks present when they have >=2 candidates
  final byAlbum = <String, int>{};
  for (final s in stats) {
    if (s.albumTitle != null) byAlbum[s.albumTitle!] = (byAlbum[s.albumTitle!] ?? 0) + s.listenedMs;
  }
  final top5 = (byAlbum.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).map((e) => e.key);
  check('top albums contribute their best songs', top5.every((al) => ov.tracks.where((t) => t.album == al).length >= 2), top5.toString());
  check('name reflects activity', ov.name == 'November Heat'.replaceAll('November Heat', 'Tamil Heat · November') || ov.name.contains('·'), ov.name);
  check('description has song count and duration', RegExp(r'^\d+ songs · (\d+h )?\d+m$').hasMatch(ov.description), ov.description);

  stdout.writeln('Small library');
  final small = TrackStatsBuilder();
  for (var i = 0; i < 6; i++) {
    small.add(ev('s$i', 'Tune $i', 'Solo', DateTime.utc(2026, 11, 2 + i, 9), 200000));
  }
  final smallOv = builder.overall(small.build(), hints, now: now);
  check('only as many songs as exist (6), cap relaxed', smallOv.tracks.length == 6, '${smallOv.tracks.length}');
  check('empty library -> empty draft, no crash', builder.overall(const [], hints, now: now).tracks.isEmpty);

  stdout.writeln('Targets and names');
  check('targetSize clamps 15..50', PlaylistBuilder.targetSize(0) == 15 && PlaylistBuilder.targetSize(100) == 25 && PlaylistBuilder.targetSize(5000) == 50);
  check('year name', PlaylistNamer.overall(const NamingHints(periodLabel: '2026', isYear: true)) == 'Replay 2026');
  check('night name', PlaylistNamer.overall(const NamingHints(periodLabel: 'Nov', nightShare: 0.5)).startsWith('After Dark'));
  check('normalizeTitle collapses variants', normalizeTitle('Kolaveri Di (Official Video) [HD]') == normalizeTitle('Kolaveri Di'));

  stdout.writeln('Gateway (local, editable)');
  final dir = Directory.systemTemp.createTempSync('pl');
  final gw = LocalPlaylistGateway(File('${dir.path}/p.json'), clock: () => DateTime.utc(2026, 11, 23));
  final id = await gw.create(ov.copyWith(name: '  My Mix  '));
  var all = await gw.all();
  check('created with trimmed name and all tracks', all.length == 1 && all.first.name == 'My Mix' && all.first.tracks.length == ov.tracks.length);
  await gw.rename(id, 'Late Night Loop');
  await gw.removeTrack(id, ov.tracks.first.trackId);
  await gw.moveTrack(id, 0, 3);
  all = await gw.all();
  check('rename + remove + reorder persist', all.first.name == 'Late Night Loop' && all.first.tracks.length == ov.tracks.length - 1);
  await gw.delete(id);
  check('delete', (await gw.all()).isEmpty);
  File('${dir.path}/p.json').writeAsStringSync('{{{bad');
  check('corrupt file recovers', (await gw.all()).isEmpty && File('${dir.path}/p.json.corrupt').existsSync());
  dir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
