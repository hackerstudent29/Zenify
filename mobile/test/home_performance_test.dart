import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/artwork_color_service.dart';
import 'package:mobile/views/home/home_catalog.dart';
import 'package:mobile/views/home/home_taste.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Home posters and New clips are available without dormant footage',
    () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      for (final id in homeMotion) {
        expect(assets, contains('assets/images/home_$id.webp'));
      }
      final clips = assets
          .where(
            (s) =>
                s.startsWith('assets/chart_motion/motion/') &&
                s.endsWith('.mp4'),
          )
          .toList();
      expect(clips, hasLength(20));
      for (var i = 1; i <= 20; i++) {
        expect(
          clips.where((s) => s.contains('/${i.toString().padLeft(2, '0')}_')),
          hasLength(1),
        );
      }
    },
  );

  test(
    'Stations put the lead first without repeats, skips or suppressed tracks',
    () {
      Track song(String id, String artist) => Track(
        id: id,
        title: 'Song $id',
        artist: artist,
        album: 'Test',
        coverUrl: '',
        source: 'local',
      );
      final tracks = [
        song('one', 'Guest'),
        song('two', 'Lead & Guest'),
        song('three', 'Lead'),
        song('four', 'Lead'),
        song('five', 'Guest'),
        song('six', 'Another'),
      ];
      final taste = HomeTaste(
        recent: tracks,
        liked: [tracks.first],
        candidates: [],
        releases: [],
        preferredArtists: [],
        topArtists: [],
        languages: [],
        genres: [],
        sessions: [
          {'isSkip': true, 'trackId': 'yt-four'},
        ],
        suppressed: (t) => t.id == 'five',
      );
      expect(taste.neighbours('Lead').first, 'Lead');
      expect(taste.forArtists(['LEAD', 'guest']).map((t) => t.id), [
        'two',
        'three',
        'one',
      ]);
      expect(taste.forArtists([]), isEmpty);
    },
  );

  test('Colour jobs share a read and release failed keys for retry', () async {
    final service = ArtworkColorService.instance;
    await service.clear();
    const path = '/nonexistent/zenify-test-cover';
    final first = service.resolveFromFile('miss', path);
    expect(identical(first, service.resolveFromFile('miss', path)), isTrue);
    expect(await first, isNull);
    final retry = service.resolveFromFile('miss', path);
    expect(identical(first, retry), isFalse);
    expect(await retry, isNull);
    await service.clear();
  });

  test('Live colour signals survive eviction and clear', () async {
    final service = ArtworkColorService.instance;
    await service.clear();
    final watch = service.listenableFor('cover');
    service.put('cover', const Color(0xff005522));
    for (var i = 0; i < ArtworkColorService.maxEntries; i++) {
      service.put('other-$i', const Color(0xff303030));
    }
    service.put('cover', const Color(0xff552200));
    expect(watch.value, const Color(0xff552200));
    await service.clear();
    expect(watch.value, isNull);
  });
}
