import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/artwork_memory.dart';
import 'package:mobile/services/player_state.dart';

void main() {
  testWidgets(
    'background limits image retention and resume restores the budget',
    (tester) async {
      final memory = ArtworkMemory.instance;
      final cache = PaintingBinding.instance.imageCache;
      final count = cache.maximumSize;
      final bytes = cache.maximumSizeBytes;
      addTearDown(() {
        cache.maximumSize = count;
        cache.maximumSizeBytes = bytes;
      });
      memory.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(cache.maximumSizeBytes, 1 * 1024 * 1024);
      memory.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(cache.maximumSizeBytes, 1 * 1024 * 1024);
      memory.didHaveMemoryPressure();
      memory.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(cache.maximumSizeBytes, ArtworkMemory.foregroundBytes);
    },
  );

  testWidgets(
    'lock and unlock send only one lifecycle transition each and never stop audio',
    (tester) async {
      const audio = MethodChannel('zenify/audio');
      const events = EventChannel('zenify/audio/events');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (_, sink) {}),
      );
      messenger.setMockMethodCallHandler(audio, (call) async {
        calls.add(call);
        return call.method == 'getSystemVolume' ? .5 : null;
      });
      final player = PlayerState();
      await tester.pump();
      calls.clear();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        player.didChangeAppLifecycleState(state);
        await tester.pump();
      }
      expect(
        calls
            .where((c) => c.method == 'setLifecycle')
            .map((c) => c.arguments['isForeground']),
        [false, true],
      );
      expect(
        calls.where(
          (c) =>
              ['stop', 'pause', 'dispose', 'seek', 'play'].contains(c.method),
        ),
        isEmpty,
      );
      player.dispose();
      await tester.pump();
      messenger.setMockMethodCallHandler(audio, null);
      messenger.setMockStreamHandler(events, null);
    },
  );
}
