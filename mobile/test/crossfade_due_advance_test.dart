import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/auto_crossfade.dart';
import 'package:mobile/services/crossfade_controller.dart';
import 'package:mobile/services/player_state.dart';
import 'package:mobile/services/queue_state.dart';
import 'package:mobile/services/settings_service.dart';
import 'package:mobile/views/settings/crossfade_style_section.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FastFailHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FastFailHttpClient();
}

class _FastFailHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  Future<HttpClientRequest> _blocked() =>
      Future<HttpClientRequest>.error(const SocketException('Blocked in unit test'));

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _blocked();
  @override
  Future<HttpClientRequest> get(String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _blocked();
  @override
  Future<HttpClientRequest> post(String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _blocked();
  @override
  Future<HttpClientRequest> put(String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _blocked();
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _blocked();
  @override
  Future<HttpClientRequest> head(String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _blocked();
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) => _blocked();
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _blocked();

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) {}
  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)? f,
  ) {}
  @override
  set badCertificateCallback(bool Function(X509Certificate cert, String host, int port)? callback) {}
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f,
  ) {}
  @override
  set findProxy(String Function(Uri url)? f) {}
  @override
  set keyLog(Function(String line)? callback) {}
  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) {}
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) {}
  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const audioChannel = MethodChannel('zenify/audio');
  const audioEvents = EventChannel('zenify/audio/events');
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const innertubeChannel = MethodChannel('zenify/innertube');

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> audioCalls;
  MockStreamHandlerEventSink? eventSink;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = _FastFailHttpOverrides();
    audioCalls = [];
    eventSink = null;

    messenger.setMockMethodCallHandler(audioChannel, (call) async {
      audioCalls.add(call);
      switch (call.method) {
        case 'isWifiConnected':
          return false;
        case 'getVideoTextureId':
          return null;
        case 'getSystemVolume':
          return 1.0;
        default:
          return null;
      }
    });

    messenger.setMockStreamHandler(
      audioEvents,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          eventSink = events;
        },
        onCancel: (arguments) {
          eventSink = null;
        },
      ),
    );

    messenger.setMockMethodCallHandler(pathChannel, (call) async {
      return Directory.systemTemp.path;
    });

    messenger.setMockMethodCallHandler(innertubeChannel, (call) async {
      return null;
    });

    await SettingsState.instance.initialize();
    SettingsState.instance.setCrossfadeSeconds(6);
    await SettingsState.instance.setCrossfadeStyle('smooth');
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(audioChannel, null);
    messenger.setMockStreamHandler(audioEvents, null);
    messenger.setMockMethodCallHandler(pathChannel, null);
    messenger.setMockMethodCallHandler(innertubeChannel, null);
    CrossfadeController.instance.end();
    SettingsState.instance.setCrossfadeSeconds(0);
    HttpOverrides.global = null;
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'crossfadeDue keeps crossfade armed across queue.advance() and clears on manual skip',
    () async {
      final queue = QueueState();
      final player = PlayerState();
      player.attachQueue(queue);
      addTearDown(() async {
        player.dispose();
        queue.dispose();
        await Future<void>.delayed(Duration.zero);
      });

      final tracks = [
        Track(
          id: 'yt-aaaaaaaaaaa',
          title: 'Song One',
          artist: 'Artist One',
          album: 'Test Album',
          coverUrl: 'https://example.com/1.jpg',
          durationSeconds: 210,
          source: 'youtube',
        ),
        Track(
          id: 'yt-bbbbbbbbbbb',
          title: 'Song Two',
          artist: 'Artist Two',
          album: 'Test Album',
          coverUrl: 'https://example.com/2.jpg',
          durationSeconds: 210,
          source: 'youtube',
        ),
        Track(
          id: 'yt-ccccccccccc',
          title: 'Song Three',
          artist: 'Artist Three',
          album: 'Test Album',
          coverUrl: 'https://example.com/3.jpg',
          durationSeconds: 210,
          source: 'youtube',
        ),
      ];

      await player.setQueue(tracks);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      eventSink?.success({'type': 'state', 'value': 'playing'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.currentTrack?.id, equals('yt-aaaaaaaaaaa'));
      expect(queue.upNext.length, equals(2));

      audioCalls.clear();
      eventSink?.success({
        'type': 'crossfadeDue',
        'mediaId': 'aaaaaaaaaaa',
        'remainingMs': 8000,
      });
      await Future<void>.delayed(const Duration(milliseconds: 150));

      // Regression guard: queue.advance() notifyListeners() must NOT cancel crossfade
      expect(player.currentTrack?.id, equals('yt-bbbbbbbbbbb'));
      expect(CrossfadeController.instance.session.value, isNotNull);
      expect(
        CrossfadeController.instance.session.value!.from.id,
        equals('yt-aaaaaaaaaaa'),
      );
      expect(
        audioCalls.where((c) => c.method == 'cancelCrossfade'),
        isEmpty,
      );

      final xfadeConfigCalls = audioCalls
          .where((c) => c.method == 'setCrossfade')
          .toList();
      expect(xfadeConfigCalls, isNotEmpty);
      expect((xfadeConfigCalls.last.arguments as Map)['ms'], equals(6000));

      final playCalls = audioCalls
          .where((c) => c.method == 'play')
          .toList();
      expect(playCalls, isNotEmpty);
      final nextArgs = Map<String, dynamic>.from(
        playCalls.last.arguments as Map,
      );
      expect(nextArgs['crossfadeMs'], equals(6000));
      expect((nextArgs['crossfadeStyle'] as String?)?.isNotEmpty, isTrue);

      // Manual skip clears crossfade state and plays next track immediately with crossfadeMs = 0
      audioCalls.clear();
      await player.next();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(player.currentTrack?.id, equals('yt-ccccccccccc'));
      expect(CrossfadeController.instance.session.value, isNull);
      final skipPlayCalls = audioCalls
          .where((c) => c.method == 'play')
          .toList();
      expect(skipPlayCalls, isNotEmpty);
      final skipArgs = Map<String, dynamic>.from(
        skipPlayCalls.last.arguments as Map,
      );
      expect(skipArgs['crossfadeMs'], equals(0));
    },
  );

  test(
    'explicit crossfade style propagates end-to-end and Auto mode varies styles across pairs',
    () async {
      final queue = QueueState();
      final player = PlayerState();
      player.attachQueue(queue);
      addTearDown(() async {
        player.dispose();
        queue.dispose();
        await Future<void>.delayed(Duration.zero);
      });

      final t1 = Track(
        id: 'yt-aaaaaaaaaaa',
        title: 'Track Alpha',
        artist: 'Artist Alpha',
        album: 'Album Alpha',
        coverUrl: 'https://example.com/1.jpg',
        durationSeconds: 200,
        source: 'youtube',
      );
      final t2 = Track(
        id: 'yt-bbbbbbbbbbb',
        title: 'Track Beta',
        artist: 'Artist Beta',
        album: 'Album Beta',
        coverUrl: 'https://example.com/2.jpg',
        durationSeconds: 200,
        source: 'youtube',
      );

      for (final style in [
        CrossfadeStyle.reverbWash,
        CrossfadeStyle.tapeStop,
        CrossfadeStyle.filterSweep,
        CrossfadeStyle.bassSwap,
        CrossfadeStyle.lofiDive,
      ]) {
        await SettingsState.instance.setCrossfadeStyle(style.id);
        await player.setQueue([t1, t2]);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        eventSink?.success({'type': 'state', 'value': 'playing'});
        await Future<void>.delayed(const Duration(milliseconds: 15));

        audioCalls.clear();
        eventSink?.success({
          'type': 'crossfadeDue',
          'mediaId': 'aaaaaaaaaaa',
          'remainingMs': 8000,
        });
        await Future<void>.delayed(const Duration(milliseconds: 80));

        expect(CrossfadeController.instance.session.value?.style, equals(style));
        final playArgs = Map<String, dynamic>.from(
          audioCalls.lastWhere((c) => c.method == 'play').arguments as Map,
        );
        expect(playArgs['crossfadeMs'], equals(6000));
        expect(
          (playArgs['crossfadeStyle'] as String?)?.split('@').first,
          equals(style.id),
        );
        CrossfadeController.instance.end();
      }

      // Verify AutoCrossfade resolves varied styles across distinct pairs rather than one fallback
      final lofiA = Track(
        id: 'yt-lofi1111111',
        title: 'Midnight Rain Lo-Fi',
        artist: 'Chill Artist',
        album: 'Lo-Fi Beats',
        coverUrl: '',
        durationSeconds: 180,
      );
      final retroB = Track(
        id: 'yt-retr1111111',
        title: 'Golden 90s Classic',
        artist: 'Retro Artist',
        album: 'Retro Gold',
        coverUrl: '',
        durationSeconds: 210,
      );
      final bangerA = Track(
        id: 'yt-edm11111111',
        title: 'Club EDM Remix VIP',
        artist: 'DJ One',
        album: 'Club Night',
        coverUrl: '',
        durationSeconds: 210,
      );
      final acousticB = Track(
        id: 'yt-acou1111111',
        title: 'Quiet Acoustic Unplugged',
        artist: 'Folk Singer',
        album: 'Strings',
        coverUrl: '',
        durationSeconds: 210,
      );
      final genericA = Track(
        id: 'yt-genA1111111',
        title: 'Morning Walk',
        artist: 'Singer One',
        album: 'Sunbeams',
        coverUrl: '',
        durationSeconds: 210,
      );
      final genericB = Track(
        id: 'yt-genB2222222',
        title: 'City Lights',
        artist: 'Singer Two',
        album: 'Nightfall',
        coverUrl: '',
        durationSeconds: 210,
      );
      final genericC = Track(
        id: 'yt-genC3333333',
        title: 'Ocean Breeze',
        artist: 'Singer Three',
        album: 'Tides',
        coverUrl: '',
        durationSeconds: 210,
      );

      final sadTrack = Track(
        id: 'yt-sad11111111',
        title: 'Heartbreak Sad Ballad',
        artist: 'Melancholy Singer',
        album: 'Tears',
        coverUrl: '',
        durationSeconds: 220,
      );
      final weekndTrack = Track(
        id: 'yt-wknd1111111',
        title: 'Starboy',
        artist: 'The Weeknd',
        album: 'Single',
        coverUrl: '',
        durationSeconds: 0, // unknown duration must NOT collapse to linear interlude
      );
      final tamilSingle = Track(
        id: 'yt-taml1111111',
        title: 'Oorum Blood',
        artist: 'Sai Abhyankkar',
        album: 'Single',
        coverUrl: '',
        durationSeconds: 210,
      );

      final picks = <CrossfadeStyle>{
        AutoCrossfade.resolve(from: lofiA, to: genericA, setting: 'auto', seconds: 6, allowFx: true).style,
        AutoCrossfade.resolve(from: retroB, to: genericA, setting: 'auto', seconds: 6, allowFx: true).style,
        AutoCrossfade.resolve(from: bangerA, to: acousticB, setting: 'auto', seconds: 6, allowFx: true).style,
        AutoCrossfade.resolve(from: acousticB, to: bangerA, setting: 'auto', seconds: 6, allowFx: true).style,
        AutoCrossfade.resolve(from: genericA, to: sadTrack, setting: 'auto', seconds: 6, allowFx: true).style,
        AutoCrossfade.resolve(from: genericA, to: genericB, setting: 'auto', seconds: 6, allowFx: true).style,
        AutoCrossfade.resolve(from: genericB, to: genericC, setting: 'auto', seconds: 6, allowFx: true).style,
      };
      expect(picks.length, greaterThanOrEqualTo(5));
      expect(
        AutoCrossfade.resolve(from: bangerA, to: acousticB, setting: 'auto', seconds: 6, allowFx: true).style,
        isNot(equals(CrossfadeStyle.reverbWash)),
      );
      expect(
        AutoCrossfade.resolve(from: tamilSingle, to: weekndTrack, setting: 'auto', seconds: 6, allowFx: true).style,
        isNot(anyOf(equals(CrossfadeStyle.linear), equals(CrossfadeStyle.smooth), equals(CrossfadeStyle.reverbWash))),
      );
      expect(
        AutoCrossfade.resolve(from: genericA, to: sadTrack, setting: 'auto', seconds: 6, allowFx: true).style,
        equals(CrossfadeStyle.reverbWash),
      );

      // Short duration or disabled FX falls back to classic fade curves
      final noFxPick = AutoCrossfade.resolve(
        from: bangerA,
        to: acousticB,
        setting: 'auto',
        seconds: 6,
        allowFx: false,
      );
      expect(noFxPick.style.group, equals(XfGroup.classic));
    },
  );

  test(
    'startCrossfadePreview sends setCrossfade and realigns when native reports true duration',
    () async {
      final queue = QueueState();
      final player = PlayerState();
      player.attachQueue(queue);
      addTearDown(() async {
        await player.stopCrossfadePreview();
        player.dispose();
        queue.dispose();
        await Future<void>.delayed(Duration.zero);
      });

      final from = Track(
        id: 'yt-aaaaaaaaaaa',
        title: 'Preview Song A',
        artist: 'Artist One',
        album: 'Album One',
        coverUrl: '',
        durationSeconds: 210, // stale fallback duration
        source: 'youtube',
      );
      final to = Track(
        id: 'yt-bbbbbbbbbbb',
        title: 'Preview Song B',
        artist: 'Artist Two',
        album: 'Album Two',
        coverUrl: '',
        durationSeconds: 200,
        source: 'youtube',
      );

      await SettingsState.instance.setCrossfadeStyle(CrossfadeStyle.smooth.id);
      await player.setQueue([to, from]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      audioCalls.clear();
      await player.startCrossfadePreview(from, to);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      eventSink?.success({'type': 'state', 'value': 'playing'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.previewNotifier.value?.style, equals(CrossfadeStyle.smooth));
      final xfArgs =
          audioCalls.where((c) => c.method == 'setCrossfade').last.arguments
              as Map;
      expect(xfArgs['ms'], equals(6000));
      expect(xfArgs['style'], matches(RegExp(r'^smooth(@\d+)?$')));

      // Native reports real 185s duration -> seeks to real (185 - 11 = 174s)
      audioCalls.clear();
      eventSink?.success({'type': 'duration', 'ms': 185000});
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(player.duration.inSeconds, equals(185));
      expect(player.previewNotifier.value?.startSec, equals(174));
      final seeks = audioCalls.where((c) => c.method == 'seek').toList();
      expect(seeks, isNotEmpty);
      expect((seeks.last.arguments as Map)['ms'], equals(174000));
    },
  );

  testWidgets(
    'CrossfadeStyleSection switches active preview immediately when tapping effect cards',
    (tester) async {
      final queue = QueueState();
      final player = PlayerState();
      player.attachQueue(queue);

      final from = Track(
        id: 'yt-aaaaaaaaaaa',
        title: 'Preview Song A',
        artist: 'Artist One',
        album: 'Album One',
        coverUrl: '',
        durationSeconds: 210,
        source: 'youtube',
      );
      final to = Track(
        id: 'yt-bbbbbbbbbbb',
        title: 'Preview Song B',
        artist: 'Artist Two',
        album: 'Album Two',
        coverUrl: '',
        durationSeconds: 200,
        source: 'youtube',
      );

      try {
        await SettingsState.instance.setCrossfadeStyle(CrossfadeStyle.smooth.id);
        await tester.pump();
        await player.setQueue([to, from]);
        await tester.pump(const Duration(milliseconds: 50));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MultiProvider(
                providers: [
                  ChangeNotifierProvider<SettingsState>.value(
                    value: SettingsState.instance,
                  ),
                  ChangeNotifierProvider<PlayerState>.value(value: player),
                ],
                child: const SingleChildScrollView(
                  child: CrossfadeStyleSection(),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await player.startCrossfadePreview(from, to);
        await tester.pump(const Duration(milliseconds: 50));
        expect(player.previewNotifier.value?.style, equals(CrossfadeStyle.smooth));

        // Tapping another crossfade card during active preview switches preview immediately
        await tester.tap(find.text('Cinematic'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(SettingsState.instance.crossfadeStyle, equals('s_curve'));
        expect(player.previewNotifier.value?.style, equals(CrossfadeStyle.sCurve));

        await tester.tap(find.text('Fade Through'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(SettingsState.instance.crossfadeStyle, equals('dip'));
        expect(player.previewNotifier.value?.style, equals(CrossfadeStyle.dip));
      } finally {
        await player.stopCrossfadePreview();
        player.dispose();
        queue.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 12));
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  test(
    'lyrics remain on outgoing song until crossfade ends and then switch cleanly to incoming song',
    () async {
      final queue = QueueState();
      final player = PlayerState();
      player.attachQueue(queue);
      addTearDown(() async {
        player.dispose();
        queue.dispose();
        await Future<void>.delayed(Duration.zero);
      });

      final songA = Track(
        id: 'yt-lyricA11111',
        title: 'Outgoing Lyric Song',
        artist: 'Artist A',
        album: 'Album A',
        coverUrl: '',
        durationSeconds: 210,
        source: 'youtube',
      );
      final songB = Track(
        id: 'yt-lyricB22222',
        title: 'Incoming Lyric Song',
        artist: 'Artist B',
        album: 'Album B',
        coverUrl: '',
        durationSeconds: 210,
        source: 'youtube',
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'lyrics_cache_v14_${songA.id}',
        jsonEncode({
          'artist': songA.artist,
          'synced': true,
          'lines': [
            {'timeMs': 1000, 'text': 'Old song opening'},
            {'timeMs': 195000, 'text': 'Old song near end'},
            {'timeMs': 205000, 'text': 'Old song final line'},
          ],
        }),
      );
      await prefs.setString(
        'lyrics_cache_v14_${songB.id}',
        jsonEncode({
          'artist': songB.artist,
          'synced': true,
          'lines': [
            {'timeMs': 500, 'text': 'New song opening'},
            {'timeMs': 5000, 'text': 'New song verse'},
          ],
        }),
      );

      await SettingsState.instance.setCrossfadeStyle(CrossfadeStyle.smooth.id);
      await player.setQueue([songA, songB]);
      await Future<void>.delayed(const Duration(milliseconds: 80));

      eventSink?.success({'type': 'state', 'value': 'playing'});
      eventSink?.success({'type': 'position', 'ms': 196000});
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(player.lyricsTrackId, equals(songA.id));
      expect(player.lyricsLines.first['text'], equals('Old song opening'));
      expect(player.lyricIndexNotifier.value, equals(1));

      // Native triggers crossfadeDue -> queue advances to songB while songA finishes crossfading out
      eventSink?.success({
        'type': 'crossfadeDue',
        'mediaId': 'lyricA11111',
        'remainingMs': 8000,
      });
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(player.currentTrack?.id, equals(songB.id));
      expect(CrossfadeController.instance.session.value, isNotNull);
      expect(player.lyricsTrackId, equals(songA.id));
      expect(player.lyricsLines.first['text'], equals('Old song opening'));

      // Incoming player reports 1.5s position while songA is still singing out -> must NOT reset lyrics to songB
      eventSink?.success({
        'type': 'crossfade',
        'phase': 'start',
        'ms': 6000,
        'style': 'smooth',
      });
      eventSink?.success({'type': 'position', 'ms': 1500});
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(player.lyricsTrackId, equals(songA.id));
      expect(player.lyricsLines.first['text'], equals('Old song opening'));
      expect(player.lyricIndexNotifier.value, greaterThanOrEqualTo(1));

      // Crossfade finishes -> outgoing song ended -> lyrics commit cleanly to songB
      eventSink?.success({'type': 'crossfade', 'phase': 'end'});
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(CrossfadeController.instance.session.value, isNull);
      expect(player.lyricsTrackId, equals(songB.id));
      expect(player.lyricsLines.first['text'], equals('New song opening'));
    },
  );
}
