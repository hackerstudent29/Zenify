import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/playback_context.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/crossfade_controller.dart';
import 'package:mobile/services/player_state.dart';
import 'package:mobile/services/queue_state.dart';
import 'package:mobile/services/settings_service.dart';
import 'package:mobile/services/smart_queue_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track({
  required String id,
  required String title,
  required String artist,
  String album = 'Test Album',
  String coverUrl = 'https://example.com/cover.jpg',
  int durationSeconds = 230,
  String language = '',
  bool isVideo = false,
  String? year,
}) {
  return Track(
    id: id,
    title: title,
    artist: artist,
    album: album,
    coverUrl: coverUrl,
    durationSeconds: durationSeconds,
    language: language,
    isVideo: isVideo,
    year: year,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<MethodCall> zenAudioCalls = <MethodCall>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsState.instance.initialize();
  });

  setUp(() {
    zenAudioCalls.clear();
    CrossfadeController.instance.end();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('zenify/audio'), (
      MethodCall call,
    ) async {
      zenAudioCalls.add(call);
      return null;
    });
  });

  tearDown(() {
    CrossfadeController.instance.end();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('zenify/audio'), null);
  });

  group('SmartQueueEngine strict language, vibe & audio/video separation', () {
    test(
      'Audio romantic love song rejects videos, multi-language tracks, undetermined foreign tracks, and party bangers',
      () {
        final seed = _track(
          id: 'yt-love-seed',
          title: 'Kadhalae Kadhalae (Love Melody)',
          artist: 'Govind Vasantha',
          album: '96',
          language: 'tamil',
        );

        final candidates = <Track>[
          // Multi-language tracks (explicit & inferred)
          _track(
            id: 'yt-hindi-love',
            title: 'Tum Hi Ho (Romantic)',
            artist: 'Arijit Singh',
            album: 'Aashiqui 2',
            language: 'hindi',
          ),
          _track(
            id: 'yt-telugu-love',
            title: 'Prema Vennela (Telugu)',
            artist: 'Devi Sri Prasad',
            album: 'Prema',
          ),
          _track(
            id: 'yt-english-love',
            title: 'Perfect (Love Song)',
            artist: 'Ed Sheeran',
            album: 'Divide',
            language: 'english',
          ),
          // Unverified foreign / unknown language track without artist or language match
          _track(
            id: 'yt-unknown-other',
            title: 'Random Unknown Song',
            artist: 'Mystery Singer',
            album: 'World Hits',
          ),
          // Music Video of same language & vibe -> MUST be excluded for audio seed!
          _track(
            id: 'yt-tamil-vid-1',
            title: 'Munbe Vaa (Official Video Song)',
            artist: 'A.R. Rahman',
            album: 'Music Video',
            coverUrl: 'https://i.ytimg.com/vi/abc12345678/maxresdefault.jpg',
            language: 'tamil',
            isVideo: true,
          ),
          // Wrong vibe (party/kuthu) in same language -> MUST be excluded!
          _track(
            id: 'yt-tamil-party',
            title: 'Arabic Kuthu Dance Party Blast',
            artist: 'Anirudh Ravichander',
            album: 'Beast',
            language: 'tamil',
          ),
          // True matches: Tamil romantic/melody audio tracks
          _track(
            id: 'yt-tamil-rom-1',
            title: 'Ennavale Adi Ennavale (Love Melody)',
            artist: 'A.R. Rahman',
            album: 'Kadhalan',
            language: 'tamil',
          ),
          _track(
            id: 'yt-tamil-rom-2',
            title: 'Vaseegara (Romantic Acoustic)',
            artist: 'Harris Jayaraj',
            album: 'Minnale',
            language: 'tamil',
          ),
          _track(
            id: 'yt-tamil-rom-3',
            title: 'Venmegam Pennaga (Melody Love)',
            artist: 'Yuvan Shankar Raja',
            album: 'Yaaradi Nee Mohini',
            language: 'tamil',
          ),
          _track(
            id: 'yt-tamil-rom-4',
            title: 'Unakkenna Venum Sollu (Calm Love)',
            artist: 'Harris Jayaraj',
            album: 'Yennai Arindhaal',
            language: 'tamil',
          ),
        ];

        final ranked = SmartQueueEngine.filterAndRank(
          candidates: candidates,
          seed: seed,
          existingIds: const {'yt-love-seed'},
          existingSignatures: const {},
          count: 10,
        );

        expect(
          ranked.map((t) => t.id).toSet(),
          equals({
            'yt-tamil-rom-1',
            'yt-tamil-rom-2',
            'yt-tamil-rom-3',
            'yt-tamil-rom-4',
          }),
        );
        for (final t in ranked) {
          expect(SmartQueueEngine.isVideoTrack(t), isFalse);
          expect(SmartQueueEngine.detectLanguage(t), 'tamil');
          expect(
            SmartQueueEngine.areVibesCompatible(
              SmartVibe.romantic,
              SmartQueueEngine.detectVibe(t),
            ),
            isTrue,
          );
        }
      },
    );

    test('Video song seed strictly returns ONLY matching video songs (never plain audio)', () {
      final videoSeed = _track(
        id: 'yt-vid-seed',
        title: 'Rowdy Baby (Official Video)',
        artist: 'Dhanush',
        album: 'Music Video',
        isVideo: true,
        language: 'tamil',
      );

      final candidates = <Track>[
        _track(
          id: 'yt-audio-tamil',
          title: 'Vaathi Coming (Dance Hit)',
          artist: 'Anirudh Ravichander',
          album: 'Master',
          language: 'tamil',
          isVideo: false,
        ),
        _track(
          id: 'yt-vid-hindi',
          title: 'Zinda Banda Official Music Video',
          artist: 'Anirudh Ravichander',
          album: 'Jawan (Hindi)',
          language: 'hindi',
          isVideo: true,
        ),
        _track(
          id: 'yt-vid-tamil-1',
          title: 'Arabic Kuthu Official Video Song',
          artist: 'Anirudh Ravichander',
          album: 'Music Video',
          language: 'tamil',
          isVideo: true,
        ),
        _track(
          id: 'yt-vid-tamil-2',
          title: 'Aluma Doluma Full Video',
          artist: 'Anirudh Ravichander',
          album: 'Music Video',
          language: 'tamil',
          isVideo: true,
        ),
      ];

      final ranked = SmartQueueEngine.filterAndRank(
        candidates: candidates,
        seed: videoSeed,
        existingIds: const {'yt-vid-seed'},
        existingSignatures: const {},
        count: 10,
      );

      expect(
        ranked.map((t) => t.id).toSet(),
        equals({'yt-vid-tamil-1', 'yt-vid-tamil-2'}),
      );
      expect(ranked.every(SmartQueueEngine.isVideoTrack), isTrue);
    });

    test('Randomize option varies ordering across Radio Mix runs while respecting language & vibe', () {
      final seed = _track(
        id: 'yt-s',
        title: 'Uyire Uyire (Love)',
        artist: 'A.R. Rahman',
        language: 'tamil',
      );
      final pool = [
        for (var i = 0; i < 8; i++)
          _track(
            id: 'yt-m$i',
            title: 'Kadhal Song $i (Romantic)',
            artist: 'Artist ${i % 4}',
            language: 'tamil',
          ),
      ];

      final runA = SmartQueueEngine.filterAndRank(
        candidates: pool,
        seed: seed,
        existingIds: const {'yt-s'},
        existingSignatures: const {},
        count: 8,
        randomize: true,
        random: math.Random(1),
      );
      final runB = SmartQueueEngine.filterAndRank(
        candidates: pool,
        seed: seed,
        existingIds: const {'yt-s'},
        existingSignatures: const {},
        count: 8,
        randomize: true,
        random: math.Random(99),
      );

      expect(runA.length, 8);
      expect(runB.length, 8);
      expect(
        runA.map((e) => e.id).toList(),
        isNot(equals(runB.map((e) => e.id).toList())),
      );
    });
  });

  group('Strict section/collection/single playback scope vs Start Radio Mix', () {
    test(
      'Album, artist, playlist, section, and single-song setQueue lock queue and never inject unrequested autoplay songs',
      () async {
        final player = PlayerState();
        final queue = QueueState();
        queue.autoplayProvider = (_, _, _) async => [
          _track(
            id: 'yt-unwanted-radio',
            title: 'Unexpected Radio Song',
            artist: 'Other Artist',
            language: 'english',
          ),
        ];
        player.attachQueue(queue);

        final albumTracks = [
          _track(
            id: 'yt-alb-1',
            title: 'Track 1',
            artist: 'Anirudh Ravichander',
            album: 'Vikram',
            language: 'tamil',
          ),
          _track(
            id: 'yt-alb-2',
            title: 'Track 2',
            artist: 'Anirudh Ravichander',
            album: 'Vikram',
            language: 'tamil',
          ),
        ];

        await player.setQueue(
          albumTracks,
          startIndex: 0,
          context: PlaybackContext(
            type: PlaybackContextType.album,
            id: 'Vikram',
            tracks: albumTracks,
            startTrack: albumTracks.first,
            title: 'Vikram',
          ),
        );

        expect(player.isCollectionLocked, isTrue);
        expect(queue.autoplay, isFalse);
        expect(queue.upNext.map((e) => e.id).toList(), ['yt-alb-2']);

        // Advance to the last song and then finish it: MUST stop without autoplay
        await player.advance(reason: AdvanceReason.trackCompleted);
        expect(player.currentTrack?.id, 'yt-alb-2');
        expect(queue.upNext, isEmpty);

        await player.advance(reason: AdvanceReason.trackCompleted);
        expect(player.isPlaying, isFalse);
        expect(queue.upNext, isEmpty);

        // Single song tap (e.g. search / credits) plays ONLY that single song
        final single = _track(
          id: 'yt-single-1',
          title: 'Solitary Song',
          artist: 'Arijit Singh',
          language: 'hindi',
        );
        await player.setQueue(
          [single],
          startIndex: 0,
          context: PlaybackContext(
            type: PlaybackContextType.search,
            id: 'search',
            tracks: [single],
            startTrack: single,
          ),
        );
        expect(player.isCollectionLocked, isTrue);
        expect(queue.upNext, isEmpty);
        expect(player.upNext, isEmpty);
      },
    );

    test(
      'startMix replaces old upcoming songs synchronously, cancels stale crossfade, and follows ONLY new mix songs',
      () async {
        final player = PlayerState();
        final queue = QueueState();
        player.attachQueue(queue);

        final oldNextTrack = _track(
          id: 'yt-old-removed-next',
          title: 'Old Album Track',
          artist: 'Govind Vasantha',
          language: 'tamil',
        );
        final seedSong = _track(
          id: 'yt-seed-love',
          title: 'Kadhalae Kadhalae (Love)',
          artist: 'Govind Vasantha',
          language: 'tamil',
        );
        final newMix1 = _track(
          id: 'yt-mix-new-1',
          title: 'Unakkul Naane (Romantic Melody)',
          artist: 'Pradeep Kumar',
          language: 'tamil',
        );
        final newMix2 = _track(
          id: 'yt-mix-new-2',
          title: 'Ennavale (Love Song)',
          artist: 'A.R. Rahman',
          language: 'tamil',
        );

        await player.setQueue([seedSong, oldNextTrack], startIndex: 0);
        // Simulate an armed crossfade away from seedSong toward oldNextTrack
        CrossfadeController.instance.arm(
          from: seedSong,
          pos: const Duration(seconds: 195),
          duration: const Duration(seconds: 210),
          style: CrossfadeStyle.smooth,
          ms: 5000,
        );
        expect(CrossfadeController.instance.session.value, isNotNull);

        player.mixProvider = (seed, exIds, exSigs) async => [
          // Includes oldNextTrack in raw candidates, must be replaced/excluded
          oldNextTrack,
          newMix1,
          newMix2,
        ];

        zenAudioCalls.clear();
        await player.startMix(seedSong);

        // Stale crossfade & native next must have been disarmed and reset
        expect(CrossfadeController.instance.session.value, isNull);
        expect(
          zenAudioCalls.any((c) => c.method == 'setNext' && (c.arguments as Map)['mediaId'] == null),
          isTrue,
        );
        expect(
          zenAudioCalls.any((c) => c.method == 'resetCrossfadeDue'),
          isTrue,
        );
        expect(
          zenAudioCalls.any((c) => c.method == 'cancelCrossfade'),
          isTrue,
        );

        // Old song is gone; queue now contains ONLY matching mix tracks
        final upNextIds = queue.upNext.map((e) => e.id).toList();
        expect(upNextIds, isNot(contains('yt-old-removed-next')));
        expect(upNextIds.toSet(), equals({'yt-mix-new-1', 'yt-mix-new-2'}));
        expect(player.upNext.map((t) => t.id).toSet(), equals({'yt-mix-new-1', 'yt-mix-new-2'}));
        expect(queue.autoplay, isTrue);
        expect(player.isCollectionLocked, isFalse);

        // Refreshing via Automix (toggleAutoplay refreshIfOn) excludes current mix songs and invalidates next/crossfade
        final freshMix3 = _track(
          id: 'yt-mix-new-3',
          title: 'Vaseegara (Romantic Love)',
          artist: 'Harris Jayaraj',
          language: 'tamil',
        );
        queue.autoplayProvider = (seed, exIds, exSigs) async => [
          newMix1,
          freshMix3,
        ];
        zenAudioCalls.clear();
        queue.toggleAutoplay(refreshIfOn: true);
        await Future<void>.delayed(Duration.zero);

        expect(
          queue.upNext.map((e) => e.id).toList(),
          equals(['yt-mix-new-3']),
        );
        expect(
          zenAudioCalls.any((c) => c.method == 'resetCrossfadeDue'),
          isTrue,
        );
      },
    );

    test(
      'Switching back from Radio Mix into a Playlist or Artist re-locks queue, and removing/clearing upcoming tracks invalidates crossfade',
      () async {
        SettingsState.instance.setCrossfadeSeconds(5);
        final player = PlayerState();
        final queue = QueueState();
        player.attachQueue(queue);

        final song1 = _track(
          id: 'yt-pl-1',
          title: 'Kesariya (Romantic)',
          artist: 'Arijit Singh',
        );
        final song2 = _track(
          id: 'yt-pl-2',
          title: 'Shayad (Love)',
          artist: 'Arijit Singh',
        );
        final song3 = _track(
          id: 'yt-pl-3',
          title: 'Tum Hi Ho (Romantic)',
          artist: 'Arijit Singh',
        );

        // Start a mix first
        player.mixProvider = (seed, exIds, exSigs) async => [song2, song3];
        await player.startMix(song1);
        expect(player.isCollectionLocked, isFalse);
        expect(queue.autoplay, isTrue);

        // Now user taps a Playlist -> must re-lock & turn Radio Mix off
        await player.setQueue(
          [song1, song2],
          startIndex: 0,
          context: PlaybackContext(
            type: PlaybackContextType.playlist,
            id: 'pl_hindi',
            tracks: [song1, song2],
            startTrack: song1,
            title: 'Hindi Playlist',
          ),
        );
        expect(player.isCollectionLocked, isTrue);
        expect(queue.autoplay, isFalse);
        expect(queue.upNext.map((e) => e.id).toList(), ['yt-pl-2']);

        // Arm stale crossfade on song1 -> song2, then clear Up Next via QueueState
        CrossfadeController.instance.arm(
          from: song1,
          pos: const Duration(seconds: 205),
          duration: const Duration(seconds: 210),
          style: CrossfadeStyle.smooth,
          ms: 5000,
        );
        zenAudioCalls.clear();
        queue.remove(queue.upNext.first);
        expect(queue.upNext, isEmpty);
        expect(CrossfadeController.instance.session.value, isNull);
        expect(
          zenAudioCalls.any(
            (c) =>
                c.method == 'setNext' &&
                (c.arguments as Map)['mediaId'] == null,
          ),
          isTrue,
        );
        expect(
          zenAudioCalls.any((c) => c.method == 'resetCrossfadeDue'),
          isTrue,
        );

        SettingsState.instance.setCrossfadeSeconds(0);
      },
    );
  });
}
