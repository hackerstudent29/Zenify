import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/auth_state.dart';
import 'package:mobile/services/innertube_service.dart';
import 'package:mobile/services/library_store.dart';
import 'package:mobile/services/player_state.dart';
import 'package:mobile/views/details/album_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _videoTrack({
  required String id,
  required String title,
  String artist = 'Anirudh Ravichander',
  String album = 'Music Video',
  String language = '',
}) =>
    Track(
      id: id,
      title: title,
      artist: artist,
      album: album,
      coverUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      language: language,
      isVideo: true,
    );

AlbumReleaseRef _release({
  required String title,
  required String artist,
  required String browseId,
  int? year,
  String? albumType,
  bool isSingle = false,
}) =>
    AlbumReleaseRef(
      title: title,
      artist: artist,
      coverUrl: 'https://lh3.googleusercontent.com/$browseId=w544-h544',
      browseId: browseId,
      year: year,
      albumType: albumType,
      isSingle: isSingle,
    );

void main() {
  group('InnerTubeService.partitionAlbumAndArtistVideos', () {
    test('matches album song videos in track order and separates other artist videos', () {
      final candidates = [
        _videoTrack(
          id: 'yt-vid-other1',
          title: 'Hukum - Thalaivar Alappara (Official Video)',
          artist: 'Anirudh Ravichander',
        ),
        _videoTrack(
          id: 'yt-vid-song2',
          title: 'Vikram Title Track (Official Video)',
          artist: 'Anirudh Ravichander, Kamal Haasan',
        ),
        _videoTrack(
          id: 'yt-vid-song1',
          title: 'Pathala Pathala (Official Music Video)',
          artist: 'Anirudh Ravichander, Kamal Haasan',
        ),
        // Duplicate of song1 by normalized title with a different ID
        _videoTrack(
          id: 'yt-vid-song1-dup',
          title: 'Pathala Pathala (Lyric Video)',
          artist: 'Anirudh Ravichander',
        ),
        // Duplicate of other1 by same ID
        _videoTrack(
          id: 'yt-vid-other1',
          title: 'Hukum - Thalaivar Alappara (Official Video)',
          artist: 'Anirudh Ravichander',
        ),
        _videoTrack(
          id: 'yt-vid-other2',
          title: 'Arabic Kuthu (Official Video)',
          artist: 'Anirudh Ravichander, Jonita Gandhi',
        ),
      ];

      final res = InnerTubeService.partitionAlbumAndArtistVideos(
        candidates: candidates,
        trackTitles: const ['Pathala Pathala', 'Vikram Title Track', 'Porkanda Singam'],
        albumTitle: 'Vikram',
        artistName: 'Anirudh Ravichander',
      );

      expect(res.albumVideos.map((t) => t.id).toList(), [
        'yt-vid-song1',
        'yt-vid-song2',
      ]);
      expect(res.albumVideos.every((t) => t.isVideo && t.album == 'Music Video'), isTrue);

      // Deduplicated against matched album videos (both same ID and normalized title)
      expect(res.moreArtistVideos.map((t) => t.id).toList(), [
        'yt-vid-other1',
        'yt-vid-other2',
      ]);
    });

    test('filters reaction/tutorial/shorts uploads, variant conflicts, and unrelated artists', () {
      final candidates = [
        _videoTrack(
          id: 'yt-noise-reaction',
          title: 'Pathala Pathala Foreigners Reaction!',
        ),
        _videoTrack(
          id: 'yt-noise-shorts',
          title: 'Hukum Shorts Edit',
        ),
        _videoTrack(
          id: 'yt-noise-cover',
          title: 'Vikram Piano Cover',
        ),
        _videoTrack(
          id: 'yt-variant-slowed',
          title: 'Pathala Pathala (Slowed + Reverb)',
        ),
        _videoTrack(
          id: 'yt-variant-unplugged',
          title: 'Vikram Title Track Unplugged',
        ),
        _videoTrack(
          id: 'yt-unrelated',
          title: 'Pathala Pathala',
          artist: 'Totally Unrelated Singer',
        ),
        _videoTrack(
          id: 'yt-valid-other',
          title: 'Chuttamalle (Official Music Video)',
          artist: 'Anirudh Ravichander, Shilpa Rao',
        ),
      ];

      final res = InnerTubeService.partitionAlbumAndArtistVideos(
        candidates: candidates,
        trackTitles: const ['Pathala Pathala', 'Vikram Title Track'],
        albumTitle: 'Vikram',
        artistName: 'Anirudh Ravichander',
        rawTitlesById: const {
          'yt-variant-slowed': 'Pathala Pathala (Slowed + Reverb)',
        },
      );

      expect(res.albumVideos, isEmpty);
      expect(res.moreArtistVideos.map((t) => t.id).toList(), ['yt-valid-other']);
    });

    test('returns empty albumVideos when album tracks have no official videos while keeping artist videos', () {
      final candidates = [
        _videoTrack(
          id: 'yt-other-mv',
          title: 'Badass (Official Video)',
          artist: 'Anirudh Ravichander',
        ),
      ];

      final res = InnerTubeService.partitionAlbumAndArtistVideos(
        candidates: candidates,
        trackTitles: const ['Deep Cut One', 'Deep Cut Two'],
        albumTitle: 'Deep Cuts',
        artistName: 'Anirudh Ravichander',
      );

      expect(res.albumVideos, isEmpty);
      expect(res.moreArtistVideos.map((t) => t.id).toList(), ['yt-other-mv']);
    });
  });

  group('InnerTubeService.detectAlbumLanguage & rankRelatedReleasesByLanguage', () {
    test('detectAlbumLanguage reads title cues, native script, and falls back to track.language', () {
      expect(
        InnerTubeService.detectAlbumLanguage(
          albumTitle: 'Boys (Telugu)',
          artistName: 'A. R. Rahman',
        ),
        'telugu',
      );

      expect(
        InnerTubeService.detectAlbumLanguage(
          albumTitle: 'பாய்ஸ்',
          artistName: 'A. R. Rahman',
        ),
        'tamil',
      );

      expect(
        InnerTubeService.detectAlbumLanguage(
          albumTitle: 'Starlight',
          artistName: 'Indie Artist',
          tracks: [
            Track(
              id: 'yt-t1',
              title: 'track one',
              artist: 'Indie Artist',
              album: 'Starlight',
              coverUrl: '',
              language: 'Korean',
            ),
          ],
        ),
        'korean',
      );
    });

    test('ranks matching album language and user preferred languages first and excludes current/moreBy', () {
      final ranked = InnerTubeService.rankRelatedReleasesByLanguage(
        nativeRelated: [
          _release(
            title: 'Current Album',
            artist: 'Harris Jayaraj',
            browseId: 'MPREb_current',
            year: 2022,
          ),
          _release(
            title: 'Current Album (Deluxe)',
            artist: 'Harris Jayaraj',
            browseId: 'MPREb_deluxe',
            year: 2022,
          ),
          _release(
            title: 'Already In MoreBy',
            artist: 'Harris Jayaraj',
            browseId: 'MPREb_moreby',
            year: 2021,
          ),
          _release(
            title: 'Pop Hits English',
            artist: 'Taylor Swift',
            browseId: 'MPREb_english',
            year: 2022,
          ),
          _release(
            title: 'Boys (Telugu)',
            artist: 'Thaman S',
            browseId: 'MPREb_telugu_other',
            year: 2022,
          ),
          _release(
            title: 'Vaaranam Aayiram (Tamil)',
            artist: 'A. R. Rahman',
            browseId: 'MPREb_tamil_match',
            year: 2021,
          ),
        ],
        supplementary: [
          _release(
            title: 'Single',
            artist: 'Noise',
            browseId: 'MPREb_noise',
          ),
          _release(
            title: 'Aashiqui 2 (Hindi)',
            artist: 'Arijit Singh, Mithoon',
            browseId: 'MPREb_hindi_pref',
            year: 2022,
          ),
          // Same browseId as nativeRelated should deduplicate cleanly
          _release(
            title: 'Vaaranam Aayiram (Tamil)',
            artist: 'A. R. Rahman',
            browseId: 'MPREb_tamil_match',
            year: 2021,
          ),
        ],
        currentAlbumTitle: 'Current Album',
        currentArtistName: 'Harris Jayaraj',
        currentBrowseId: 'MPREb_current',
        albumLanguage: 'tamil',
        preferredLanguages: const ['Hindi'],
        releaseYear: 2022,
        excludeBrowseIds: const {'MPREb_moreby'},
      );

      final ids = ranked.map((r) => r.browseId).toList();

      // Current album, variant-conflicting deluxe edition, noise titles, and excluded moreBy are omitted
      expect(ids, isNot(contains('MPREb_current')));
      expect(ids, isNot(contains('MPREb_deluxe')));
      expect(ids, isNot(contains('MPREb_moreby')));
      expect(ids, isNot(contains('MPREb_noise')));

      // Exact deduplication
      expect(ids.where((id) => id == 'MPREb_tamil_match').length, 1);

      // Tamil match (65 native + 55 lang + 12 era = 132) ranks #1 ahead of
      // Hindi user-preferred supplementary (25 supp + 25 pref + 12 era - 45? = 17? wait pref exempts -45 -> 62)
      // which both outrank English (65 - 20 + 12 = 57) and unrelated Telugu (65 - 45 + 12 = 32)
      expect(ids.first, 'MPREb_tamil_match');
      expect(
        ids.indexOf('MPREb_hindi_pref'),
        lessThan(ids.indexOf('MPREb_telugu_other')),
      );
      expect(
        ids.indexOf('MPREb_english'),
        lessThan(ids.indexOf('MPREb_telugu_other')),
      );
    });
  });

  group('AlbumScreen smoke render', () {
    testWidgets('renders album header and initial tracks without errors', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      LibraryStore.storage = MemoryLibraryStorage();
      await LibraryStore.instance.ensureLoaded();

      final playerState = PlayerState();
      final authState = AuthState();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerState>.value(value: playerState),
            ChangeNotifierProvider<AuthState>.value(value: authState),
          ],
          child: MaterialApp(
            home: AlbumScreen(
              albumTitle: 'Vikram',
              artistName: 'Anirudh Ravichander',
              coverUrl: '',
              browseId: 'MPREb_vikram_smoke',
              isSingle: false,
              initialTracks: [
                Track(
                  id: 'yt-song-a',
                  title: 'Pathala Pathala',
                  artist: 'Anirudh Ravichander, Kamal Haasan',
                  album: 'Vikram',
                  coverUrl: '',
                  isVideo: false,
                ),
                Track(
                  id: 'yt-song-b',
                  title: 'Vikram Title Track',
                  artist: 'Anirudh Ravichander',
                  album: 'Vikram',
                  coverUrl: '',
                  isVideo: false,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(AlbumScreen), findsOneWidget);
      expect(find.text('Vikram'), findsAtLeastNWidgets(1));
      expect(
        find.textContaining('Anirudh Ravichander', findRichText: true),
        findsAtLeastNWidgets(1),
      );

      // Scroll down into the tracklist below the full-width hero
      final trackFinder = find.textContaining(
        'Pathala Pathala',
        findRichText: true,
      );
      await tester.scrollUntilVisible(
        trackFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      expect(trackFinder, findsAtLeastNWidgets(1));

      // Dispose cleanly and flush in-flight InnerTubeService timeout timers
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 25));
    });
  });
}
