import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/player_state.dart';
import 'package:mobile/services/queue_state.dart';

class _FastFailHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _ImmediateErrorHttpClient();
  }
}

class _ImmediateErrorHttpClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      Future.error(SocketException('Blocked in unit test: $url'));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Future.error(SocketException('Blocked in unit test: $url'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const eventsChannel = EventChannel('zenify/audio/events');
  const methodChannel = MethodChannel('zenify/audio');
  const innerTubeChannel = MethodChannel('zenify/innertube');

  MockStreamHandlerEventSink? eventSink;
  late List<({String method, dynamic arguments})> recordedCalls;
  HttpOverrides? previousHttpOverrides;

  setUp(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = _FastFailHttpOverrides();
    eventSink = null;
    recordedCalls = [];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          eventsChannel,
          MockStreamHandler.inline(
            onListen: (arguments, events) {
              eventSink = events;
            },
            onCancel: (arguments) {
              eventSink = null;
            },
          ),
        );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
          recordedCalls.add((method: call.method, arguments: call.arguments));
          if (call.method == 'getSystemVolume') return 0.7;
          if (call.method == 'isWifiConnected') return true;
          if (call.method == 'pause') {
            eventSink?.success({
              'type': 'state',
              'value': 'paused',
              'buffering': false,
            });
          } else if (call.method == 'resume') {
            eventSink?.success({
              'type': 'state',
              'value': 'playing',
              'buffering': false,
            });
          } else if (call.method == 'play') {
            eventSink?.success({
              'type': 'state',
              'value': 'playing',
              'buffering': true,
            });
          } else if (call.method == 'stop') {
            eventSink?.success({
              'type': 'state',
              'value': 'stopped',
              'buffering': false,
            });
          }
          return null;
        });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(innerTubeChannel, (call) async => null);
  });

  tearDown(() {
    HttpOverrides.global = previousHttpOverrides;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(eventsChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(innerTubeChannel, null);
  });

  testWidgets(
    'pause and resume fade via setFadeVolume without zeroing user setVolume',
    (tester) async {
      final player = PlayerState();
      final queue = QueueState();
      addTearDown(() async {
        await tester.pump(const Duration(seconds: 20));
        player.dispose();
        queue.dispose();
      });

      final track = Track(
        id: 'yt-dQw4w9WgXcQ',
        title: 'Test Song',
        artist: 'Test Artist',
        album: 'Test Album',
        coverUrl: '',
        durationSeconds: 180,
      );

      await tester.runAsync(() async {
        await player.setVolume(0.85);
        await player.setQueue([track], startIndex: 0);
        await Future<void>.delayed(const Duration(milliseconds: 260));
      });

      eventSink!.success({'type': 'duration', 'ms': 180000});
      eventSink!.success({'type': 'state', 'value': 'playing', 'buffering': false});
      await tester.pump();

      recordedCalls.clear();

      await tester.runAsync(() async {
        await player.pause(fade: const Duration(milliseconds: 20));
      });
      await tester.pump();

      final pauseSetVolumes = recordedCalls
          .where((c) => c.method == 'setVolume')
          .map((c) => (c.arguments as Map)['v'] as num)
          .toList();
      final pauseFadeVolumes = recordedCalls
          .where((c) => c.method == 'setFadeVolume')
          .map((c) => (c.arguments as Map)['v'] as num)
          .toList();

      expect(pauseSetVolumes.where((v) => v == 0.0), isEmpty);
      expect(pauseFadeVolumes, isNotEmpty);
      expect(pauseFadeVolumes.last, closeTo(0.0, 0.01));
      expect(player.volumeNotifier.value, closeTo(0.85, 0.001));
      expect(
        recordedCalls.any((c) => c.method == 'pause'),
        isTrue,
      );

      recordedCalls.clear();
      await tester.runAsync(() async {
        await player.resume();
      });
      await tester.pump();

      final resumeFadeVolumes = recordedCalls
          .where((c) => c.method == 'setFadeVolume')
          .map((c) => (c.arguments as Map)['v'] as num)
          .toList();
      expect(recordedCalls.any((c) => c.method == 'resume'), isTrue);
      expect(resumeFadeVolumes, isNotEmpty);
      expect(resumeFadeVolumes.last, closeTo(1.0, 0.01));
      expect(player.volumeNotifier.value, closeTo(0.85, 0.001));
    },
  );

  testWidgets(
    'interrupted pause followed by switching track restores fade volume and allows error recovery via proxy without preview URLs',
    (tester) async {
      final player = PlayerState();
      final queue = QueueState();
      addTearDown(() async {
        await tester.pump(const Duration(seconds: 20));
        player.dispose();
        queue.dispose();
      });

      final track1 = Track(
        id: 'yt-aaaaaaaaaaa',
        title: 'First Track',
        artist: 'Artist One',
        album: 'Album One',
        coverUrl: '',
        durationSeconds: 180,
      );
      final track2 = Track(
        id: 'yt-bbbbbbbbbbb',
        title: 'Second Track',
        artist: 'Artist Two',
        album: 'Album Two',
        coverUrl: '',
        durationSeconds: 200,
      );

      await tester.runAsync(() async {
        await player.setQueue([track1, track2], startIndex: 0);
        await Future<void>.delayed(const Duration(milliseconds: 260));
      });
      eventSink!.success({'type': 'duration', 'ms': 180000});
      eventSink!.success({'type': 'state', 'value': 'playing', 'buffering': false});
      await tester.pump();

      await tester.runAsync(() async {
        // Start pause fade without awaiting completion, then immediately switch track
        unawaited(player.pause(fade: const Duration(milliseconds: 140)));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await player.setQueue([track1, track2], startIndex: 1);
        await Future<void>.delayed(const Duration(milliseconds: 280));
      });
      await tester.pump();

      final fadeAfterSwitch = recordedCalls
          .where((c) => c.method == 'setFadeVolume')
          .map((c) => (c.arguments as Map)['v'] as num)
          .toList();
      expect(fadeAfterSwitch.last, closeTo(1.0, 0.01));
      expect(player.isPlaying, isTrue);

      recordedCalls.clear();
      // Emit native engine playback error: _pausing must be false so recovery runs!
      eventSink!.success({
        'type': 'error',
        'message': 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
      });
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        for (var i = 0; i < 60; i++) {
          if (recordedCalls.any(
            (c) =>
                c.method == 'play' &&
                ((c.arguments as Map?)?['url']?.toString() ?? '')
                    .contains('/api/utils/stream-youtube'),
          )) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await tester.pump();

      final playCalls = recordedCalls.where((c) => c.method == 'play').toList();
      expect(playCalls, isNotEmpty);
      final recoveredArgs = playCalls.last.arguments as Map;
      final recoveredUrl = (recoveredArgs['url'] ?? '') as String;
      expect(recoveredUrl, contains('/api/utils/stream-youtube'));
      expect(recoveredUrl.contains('mzstatic'), isFalse);
      expect(recoveredUrl.contains('audio-ssl'), isFalse);
      expect(recoveredArgs['mediaId'], equals('bbbbbbbbbbb'));
    },
  );
}
