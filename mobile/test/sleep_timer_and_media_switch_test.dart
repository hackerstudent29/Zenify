import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:mobile/design_system/widgets/dynamic_island_header.dart';
import 'package:mobile/design_system/widgets/sleep_timer_sheet.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/innertube_service.dart';
import 'package:mobile/services/player_state.dart';
import 'package:mobile/services/queue_state.dart';
import 'package:mobile/services/settings_service.dart';
import 'package:mobile/views/player/player_shell.dart';

class _TestPlayerState extends PlayerState {
  _TestPlayerState()
    : _track = Track(
        id: 'yt-test1234567',
        title: 'Test Song',
        artist: 'Test Artist',
        album: 'Test Album',
        coverUrl: '',
        durationSeconds: 200,
      );

  final Track _track;

  @override
  Track? get currentTrack => _track;

  @override
  Duration get duration => const Duration(seconds: 200);

  @override
  bool get isPlaying => false;

  @override
  bool get isCurrentVideo => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sleep Timer & Song/Video Switching', () {
    testWidgets(
      'SleepTimer enforces 10m min to 6h max, extends, and pauses playback on expiry',
      (tester) async {
        final player = PlayerState();
        addTearDown(player.dispose);

        // Minimum bound: 3 mins clamps to 10 mins
        player.setSleepTimer(const Duration(minutes: 3));
        expect(player.sleepTimerActive, isTrue);
        expect(player.sleepRemaining!.inMinutes, greaterThanOrEqualTo(9));
        expect(player.sleepRemaining!.inMinutes, lessThanOrEqualTo(10));

        // Maximum bound: 8 hours clamps to 6 hours (360 mins)
        player.setSleepTimer(const Duration(hours: 8));
        expect(player.sleepRemaining!.inMinutes, greaterThanOrEqualTo(359));
        expect(player.sleepRemaining!.inMinutes, lessThanOrEqualTo(360));

        // Extend +10m stays clamped at 6 hours
        player.extendSleepTimer(const Duration(minutes: 10));
        expect(player.sleepRemaining!.inMinutes, lessThanOrEqualTo(360));

        // Set 10m timer and advance clock past 10m -> pauses playback & clears timer
        player.setSleepTimer(const Duration(minutes: 10));
        expect(player.sleepTimerActive, isTrue);
        await tester.pump(const Duration(minutes: 10, seconds: 5));
        expect(player.sleepTimerActive, isFalse);
        expect(player.isPlaying, isFalse);

        // End of current song mode
        player.sleepAtEndOfCurrentTrack();
        expect(player.sleepTimerActive, isTrue);
        expect(player.sleepAtEndOfTrack, isTrue);

        // Cancel clears active state
        player.cancelSleepTimer();
        expect(player.sleepTimerActive, isFalse);
        expect(player.sleepAtEndOfTrack, isFalse);

        IslandNotifier.instance.dismiss();
        await tester.pump(const Duration(seconds: 4));
      },
    );

    testWidgets(
      'SleepTimerSheet renders 10m–6h slider, presets, end-of-song, and fade-out toggle',
      (tester) async {
        final player = PlayerState();
        addTearDown(player.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerState>.value(value: player),
              ChangeNotifierProvider<SettingsState>.value(
                value: SettingsState.instance,
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: SleepTimerSheet())),
          ),
        );

        expect(find.text('Sleep Timer'), findsOneWidget);
        expect(find.text('10 min'), findsWidgets);
        expect(find.text('6 hrs'), findsWidgets);
        expect(find.text('End of current song'), findsOneWidget);
        expect(find.text('Fade out audio'), findsOneWidget);

        await tester.tap(find.text('1 hr'));
        await tester.pump();
        expect(player.sleepTimerActive, isTrue);

        player.cancelSleepTimer();
        IslandNotifier.instance.dismiss();
        await tester.pump(const Duration(seconds: 4));
      },
    );

    testWidgets(
      'PlayerShell hides top Song/Video icon when counterpart is null and shows it when available',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final player = _TestPlayerState();
        final queue = QueueState();
        addTearDown(() {
          player.dispose();
          queue.dispose();
        });

        final shellKey = GlobalKey<PlayerShellState>();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerState>.value(value: player),
              ChangeNotifierProvider<QueueState>.value(value: queue),
              ChangeNotifierProvider<SettingsState>.value(
                value: SettingsState.instance,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Stack(
                  children: [
                    Positioned.fill(child: PlayerShell(key: shellKey)),
                  ],
                ),
              ),
            ),
          ),
        );

        shellKey.currentState?.openSheet();
        for (var i = 0; i < 36; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }

        // Counterpart null -> top Video/Song pill is NOT shown
        player.counterpartTrackNotifier.value = null;
        await tester.pump();
        expect(find.byIcon(CupertinoIcons.videocam_fill), findsNothing);

        // Counterpart available -> top Video pill IS shown
        player.counterpartTrackNotifier.value = Track(
          id: 'yt-dQw4w9WgXcQ',
          title: 'Test Video',
          artist: 'Test Artist',
          album: 'Music Video',
          coverUrl: '',
          isVideo: true,
        );
        await tester.pump();
        expect(find.byIcon(CupertinoIcons.videocam_fill), findsOneWidget);
        expect(find.text('Video'), findsOneWidget);

        // Flush extractPalette 6s timer before teardown.
        await tester.pump(const Duration(seconds: 7));
      },
    );

    test(
      'InnerTube counterpart scorer rejects fan edits, lyric videos, and wrong artists while preferring OMV',
      () {
        final song = Track(
          id: 'yt-4NRXx6U8ABQ',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          album: 'After Hours',
          coverUrl: '',
          durationSeconds: 200,
        );

        final fanEdit = Track(
          id: 'yt-fan12345678',
          title: 'Blinding Lights (Fan Edit)',
          artist: 'Random Channel',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 180,
          isVideo: true,
        );
        final lyricVideo = Track(
          id: 'yt-lyr12345678',
          title: 'Blinding Lights (Lyrics)',
          artist: 'The Weeknd',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 200,
          isVideo: true,
        );
        final wrongArtist = Track(
          id: 'yt-wrg12345678',
          title: 'Blinding Lights',
          artist: 'Completely Different Artist',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 200,
          isVideo: true,
        );
        final officialOmv = Track(
          id: 'yt-4NRXx6U8ABR',
          title: 'Blinding Lights (Official Video)',
          artist: 'The Weeknd',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 202,
          isVideo: true,
        );

        final lowViewOrWrongDuration = Track(
          id: 'yt-bad12345678',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 320,
          isVideo: true,
        );

        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: fanEdit,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
          ),
          lessThan(0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: lyricVideo,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
            rawCandidateTitle: 'Blinding Lights (Lyrics)',
          ),
          lessThan(0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: wrongArtist,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
          ),
          lessThan(0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: lowViewOrWrongDuration,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
            views: 1500,
          ),
          lessThan(0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: officialOmv,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
            views: 850000000,
            likes: 9500000,
            description:
                'Official music video by The Weeknd performing Blinding Lights from After Hours.',
          ),
          greaterThanOrEqualTo(55.0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: officialOmv,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
            description: 'This is a fan edit unofficial video.',
          ),
          lessThan(0),
        );
      },
    );

    test(
      'prioritizes verified artist channel and >=50K subscriber publishers over fake reuploads',
      () {
        final song = Track(
          id: 'yt-starboy-atv',
          title: 'Starboy',
          artist: 'The Weeknd',
          album: 'Starboy',
          coverUrl: '',
          durationSeconds: 230,
        );

        final fakeReupload = Track(
          id: 'yt-fake1234567',
          title: 'The Weeknd - Starboy',
          artist: 'The Weeknd',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 230,
          isVideo: true,
        );

        final smallVerified60k = Track(
          id: 'yt-pub60k12345',
          title: 'Starboy',
          artist: 'The Weeknd',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 230,
          isVideo: true,
        );

        final weekndOfficial = Track(
          id: 'yt-34Na4j8AVgA',
          title: 'Starboy (Official Video)',
          artist: 'The Weeknd',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 273,
          isVideo: true,
        );

        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: song,
            candidate: fakeReupload,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
            rawCandidateTitle: 'The Weeknd - Starboy',
            channelAuthor: 'FakeClipsYT',
            channelSubscribers: 1200,
            isVerifiedChannel: false,
            views: 15000,
          ),
          lessThan(0),
        );

      final midScore = InnerTubeService.scoreCounterpartCandidate(
        source: song,
        candidate: smallVerified60k,
        wantVideo: true,
        musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
        channelAuthor: 'MusicVault',
        channelSubscribers: 60000,
        isVerifiedChannel: true,
        views: 250000,
      );
      final officialScore = InnerTubeService.scoreCounterpartCandidate(
        source: song,
        candidate: weekndOfficial,
        wantVideo: true,
        musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
        channelAuthor: 'The Weeknd',
        channelSubscribers: 37200000,
        isVerifiedChannel: true,
        fromArtistChannel: true,
        views: 2400000000,
        likes: 14000000,
      );

      expect(midScore, greaterThan(20.0));
      expect(officialScore, greaterThan(midScore + 30.0));

      // Video -> Audio: TheWeekndVEVO (273s) -> The Weeknd, Daft Punk ATV (230s)
      final starboyVideoSource = Track(
        id: 'yt-34Na4j8AVgA',
        title: 'Starboy',
        artist: 'TheWeekndVEVO',
        album: 'Music Video',
        coverUrl: '',
        durationSeconds: 273,
        isVideo: true,
      );
      final starboyAudioCandidate = Track(
        id: 'yt-pl-starboy',
        title: 'Starboy',
        artist: 'The Weeknd, Daft Punk',
        album: 'Starboy',
        coverUrl: '',
        durationSeconds: 230,
      );
      final v2aScore = InnerTubeService.scoreCounterpartCandidate(
        source: starboyVideoSource,
        candidate: starboyAudioCandidate,
        wantVideo: false,
        musicVideoType: 'MUSIC_VIDEO_TYPE_ATV',
      );
      expect(v2aScore, greaterThanOrEqualTo(25.0));

      // Audio -> Cinematic Official Video (>75s diff allowed for verified/OMV)
      final cinematicAudio = Track(
        id: 'yt-qFLhGq0060w-a',
        title: 'I Feel It Coming',
        artist: 'The Weeknd',
        album: 'Starboy',
        coverUrl: '',
        durationSeconds: 269,
      );
      final cinematicVideo = Track(
        id: 'yt-qFLhGq0060w',
        title: 'I Feel It Coming (Official Video)',
        artist: 'The Weeknd',
        album: 'Music Video',
        coverUrl: '',
        durationSeconds: 356,
        isVideo: true,
      );
      final cinematicScore = InnerTubeService.scoreCounterpartCandidate(
        source: cinematicAudio,
        candidate: cinematicVideo,
        wantVideo: true,
        musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
        channelAuthor: 'The Weeknd',
        channelSubscribers: 37200000,
        isVerifiedChannel: true,
        views: 1200000000,
      );
      expect(cinematicScore, greaterThanOrEqualTo(50.0));
    });

    test(
      'matches Indian/Tamil official videos with extra movie/cast metadata and label channels while rejecting jukeboxes',
      () {
        final takkaruAudio = Track(
          id: 'js-takkaru123',
          title: 'Takkaru Takkaru',
          artist: 'Hiphop Tamizha',
          album: 'Takkaru Takkaru',
          coverUrl: '',
          durationSeconds: 245,
        );
        final takkaruVideo = Track(
          id: 'yt-takkaruvid1',
          title:
              'Takkaru Takkaru - Official Music Video | Save Jallikattu | Kaushik Krish | Tamil',
          artist: 'Think Music India',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 260,
          isVideo: true,
        );
        final takkaruJukebox = Track(
          id: 'yt-takkarujbk1',
          title: 'Takkaru Takkaru Hit Songs Jukebox | Hiphop Tamizha',
          artist: 'Think Music India',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 250,
          isVideo: true,
        );

        final takkaruScore = InnerTubeService.scoreCounterpartCandidate(
          source: takkaruAudio,
          candidate: takkaruVideo,
          wantVideo: true,
          musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
          rawCandidateTitle: takkaruVideo.title,
          channelAuthor: 'Think Music India',
          channelSubscribers: 18000000,
          isVerifiedChannel: true,
          views: 45000000,
          description: 'Takkaru Takkaru Official Music Video by Hiphop Tamizha.',
        );
        expect(takkaruScore, greaterThanOrEqualTo(25.0));

        final jukeboxScore = InnerTubeService.scoreCounterpartCandidate(
          source: takkaruAudio,
          candidate: takkaruJukebox,
          wantVideo: true,
          musicVideoType: 'MUSIC_VIDEO_TYPE_UGC',
          rawCandidateTitle: takkaruJukebox.title,
          channelAuthor: 'Think Music India',
          channelSubscribers: 18000000,
          isVerifiedChannel: true,
        );
        expect(jukeboxScore, lessThan(0));

        // Major verified label upload omitting composer in video title (movie/album match)
        final kodiAudio = Track(
          id: 'js-sirukki123',
          title: 'Sirukki Vaasam',
          artist: 'Santhosh Narayanan',
          album: 'Kodi',
          coverUrl: '',
          durationSeconds: 270,
        );
        final kodiLabelVideo = Track(
          id: 'yt-sirukkivid1',
          title: 'Sirukki Vaasam Video Song | Kodi | Dhanush | Trisha',
          artist: 'Sony Music South',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 265,
          isVideo: true,
        );
        final kodiScore = InnerTubeService.scoreCounterpartCandidate(
          source: kodiAudio,
          candidate: kodiLabelVideo,
          wantVideo: true,
          rawCandidateTitle: kodiLabelVideo.title,
          channelAuthor: 'Sony Music South',
          channelSubscribers: 20000000,
          isVerifiedChannel: true,
          views: 15000000,
        );
        expect(kodiScore, greaterThanOrEqualTo(25.0));
      },
    );

    test(
      'rejects dubbed wrong-language video counterparts (e.g. Telugu video for Tamil Hangova audio)',
      () {
        final hangovaTamil = Track(
          id: 'js-hangova-ta',
          title: 'Hangova',
          artist: 'Anirudh Ravichander',
          album: 'Coolie',
          language: 'ta',
          coverUrl: '',
          durationSeconds: 215,
        );
        final hangovaTeluguVideo = Track(
          id: 'yt-hangova-te-vid',
          title: 'Hangova (Telugu) - Official Video Song | Anirudh Ravichander',
          artist: 'Sony Music South Telugu',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 218,
          isVideo: true,
        );
        final hangovaTamilVideo = Track(
          id: 'yt-hangova-ta-vid',
          title: 'Hangova - Official Video Song | Tamil | Anirudh Ravichander',
          artist: 'Sony Music South',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 216,
          isVideo: true,
        );
        final hangovaTeluguDescOnly = Track(
          id: 'yt-hangova-te-desc',
          title: 'Hangova - Official Video Song | Anirudh Ravichander',
          artist: 'Aditya Music',
          album: 'Music Video',
          coverUrl: '',
          durationSeconds: 218,
          isVideo: true,
        );

        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: hangovaTamil,
            candidate: hangovaTeluguVideo,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
            rawCandidateTitle: hangovaTeluguVideo.title,
            channelAuthor: 'Sony Music South Telugu',
            channelSubscribers: 20000000,
            isVerifiedChannel: true,
            views: 90000000,
          ),
          lessThan(0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: hangovaTamil,
            candidate: hangovaTeluguDescOnly,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
            rawCandidateTitle: hangovaTeluguDescOnly.title,
            channelAuthor: 'Aditya Music',
            channelSubscribers: 30000000,
            isVerifiedChannel: true,
            views: 50000000,
            description: 'Watch Hangova Telugu Video Song starring...',
          ),
          lessThan(0),
        );
        expect(
          InnerTubeService.scoreCounterpartCandidate(
            source: hangovaTamil,
            candidate: hangovaTamilVideo,
            wantVideo: true,
            musicVideoType: 'MUSIC_VIDEO_TYPE_OMV',
            rawCandidateTitle: hangovaTamilVideo.title,
            channelAuthor: 'Sony Music South',
            channelSubscribers: 20000000,
            isVerifiedChannel: true,
            views: 25000000,
          ),
          greaterThanOrEqualTo(40.0),
        );
      },
    );
  });
}
