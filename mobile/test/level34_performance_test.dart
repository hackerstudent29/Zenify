import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/services/listen_journal.dart';
import 'package:mobile/services/artwork_memory.dart';
import 'package:mobile/services/performance_probe.dart';
import 'package:mobile/services/listening_history_service.dart';
import 'package:mobile/services/cache_migration.dart';
import 'package:mobile/services/library_store.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/features/replay/data/all_time_index_store.dart';
import 'package:mobile/features/replay/domain/listen_event.dart';
import 'package:mobile/design_system/widgets/apple_glass.dart';

ListenRow row(int i) => {
  'eventId': 'event-$i',
  'trackId': 'track-$i',
  'listenedMs': 42000,
  'trackDurationMs': 63000,
  'trackTitle': 'தமிழ் 🎵 $i',
  'startedAt': '2026-01-01T08:00:00Z',
  'endedAt': '2026-01-01T08:00:42Z',
  'artists': [
    {'artistName': 'Artist'},
  ],
};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File file;
  late ListenJournal journal;
  late int ack;
  ListenJournal open() => ListenJournal(
    file,
    readOffset: () => ack,
    saveOffset: (n) async {
      ack = n;
      return true;
    },
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('zenify_journal_');
    file = await File('${dir.path}/listen_journal.jsonl').create();
    ack = 0;
    journal = open();
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  Future<void> seed(int n) => file.writeAsString(
    "${List.generate(n, (i) => jsonEncode(row(i))).join('\n')}\n",
  );
  test(
    'Restart resumes from last successful batch without skipping failed events',
    () async {
      await seed(127);
      var calls = 0;
      expect(await journal.drain((b) async => ++calls < 2), false);
      expect(ack, 50);
      final sent = <String>[];
      expect(
        await open().drain((b) async {
          sent.addAll(b.map((v) => v['eventId'] as String));
          return true;
        }),
        true,
      );
      expect(sent, List.generate(77, (i) => 'event-${i + 50}'));
      expect(ack, 127);
    },
  );
  test(
    'Parallel drains share a serial checkpoint. Appends survive compaction',
    () async {
      await seed(200);
      final waiting = Completer<void>(), release = Completer<void>();
      final ids = <String>[];
      Future<bool> upload(List<ListenRow> rows) async {
        if (!waiting.isCompleted) {
          waiting.complete();
          await release.future;
        }
        ids.addAll(rows.map((e) => e['eventId'] as String));
        return true;
      }

      final first = journal.drain(upload);
      await waiting.future;
      final second = journal.drain(upload);
      await Future.wait([journal.append(row(200)), journal.append(row(201))]);
      release.complete();
      expect(await first, false);
      expect(await second, true);
      expect(ids, List.generate(202, (i) => 'event-$i'));
      expect(ack, 100);
      final keep = await file.readAsLines();
      expect(keep.length, 100);
      expect(jsonDecode(keep.first)['eventId'], 'event-102');
      await journal.append(row(202));
      await journal.drain(upload);
      expect(ids.last, 'event-202');
      expect(ack, 101);
    },
  );
  test(
    'A malformed tail stays separate from a subsequent valid listen',
    () async {
      await file.writeAsString('${jsonEncode(row(0))}\r\n{"partial":');
      await journal.append(row(1));
      final ids = <String>[];
      await journal.drain((b) async {
        ids.addAll(b.map((e) => e['eventId'] as String));
        return true;
      });
      expect(ids, ['event-0', 'event-1']);
      expect(ack, 3);
    },
  );
  test(
    'Restoration retains pending events, checks duplicate IDs and the five-line gate',
    () async {
      await seed(3);
      ack = 1;
      expect((await journal.restore([row(1), row(3), row(4)])).length, 2);
      expect(await journal.hasFiveRows(), true);
      expect(await journal.restore([row(5)]), isEmpty);
      final sent = <String>[];
      await journal.drain((b) async {
        sent.addAll(b.map((e) => e['eventId'] as String));
        return true;
      });
      expect(sent, ['event-1', 'event-2']);
      expect(ack, 5);
    },
  );
  test(
    'Failed checkpoints leave a complete journal and release the writer',
    () async {
      await seed(201);
      ack = 201;
      final broken = ListenJournal(
        file,
        readOffset: () => ack,
        saveOffset: (n) async => false,
      );
      await expectLater(broken.drain((_) async => true), throwsStateError);
      expect((await file.readAsLines()).length, 201);
      await broken.append(row(201));
      expect((await file.readAsLines()).length, 202);
    },
  );
  test('A forced refresh preserves a long pending suffix', () async {
    await seed(420);
    ack = 200;
    await journal.restore([row(420), row(421)], force: true);
    expect(ack, 202);
    final sent = <String>[];
    await journal.drain((b) async {
      sent.addAll(b.map((e) => e['eventId'] as String));
      return true;
    });
    expect(sent, List.generate(220, (i) => 'event-${200 + i}'));
  });
  test(
    'Restoring 200 events issues one history notification and a single index update',
    () async {
      final history = ListeningHistoryService.instance;
      await history.init();
      final before = history.historyNotifier.value;
      final rows = List.generate(200, row);
      await history.restoreListens(rows);
      await history.restoreListens(rows);
      expect(history.historyNotifier.value, before + 1);
      final store = AllTimeIndexStore.forTest();
      final indexFile = File('${dir.path}/index.json');
      var changes = 0;
      store.addListener(() => changes++);
      await Future.wait([
        store.init(storageFile: indexFile),
        store.recordEvents(rows.map(ListenEvent.fromJson)),
      ]);
      expect(store.index.processedEventIds.length, 200);
      expect(changes, 1);
      await Future.wait([
        store.recordEvent(ListenEvent.fromJson(row(201))),
        store.recordEvent(ListenEvent.fromJson(row(202))),
      ]);
      final loaded = AllTimeIndexStore.forTest();
      await loaded.init(storageFile: indexFile);
      expect(loaded.index.processedEventIds.length, 202);
      await history.clearHistory();
      expect(history.hasHistory, isFalse);
    },
  );
  test(
    'Cache upgrade preserves library, downloads metadata, account and history',
    () async {
      final prefs = await SharedPreferences.getInstance();
      const keep = [
        'library_user_a',
        'library_user_a_backup',
        'zenify_listening_history_v1',
        'zenify_listen_journal_sync_offset_v1',
        'zenify_track_play_counts_v1',
        'download_index',
        'zenify_search_query_affinities',
        'stream_quality',
      ];
      for (final key in keep) {
        await prefs.setString(key, 'sentinel');
      }
      await prefs.setString('lyrics_cache_old', 'remove');
      await clearDerivedPreferences(prefs);
      for (final key in keep) {
        expect(prefs.getString(key), 'sentinel');
      }
      expect(prefs.containsKey('lyrics_cache_old'), isFalse);
    },
  );
  test(
    'Large library snapshots serialize in order, including backup and track metadata',
    () async {
      final dest = PrefsLibraryStorage(userId: 'qa');
      final tracks = {
        for (int i = 0; i < 300; i++)
          't$i': Track(
            id: 't$i',
            title: 'Song $i',
            album: 'Test',
            artist: 'Artist',
            source: 'youtube',
            coverUrl: '',
          ),
      };
      await Future.wait([
        dest.storeSnapshot({'tracks': tracks, 'revision': 1}, true),
        dest.storeSnapshot({'tracks': tracks, 'revision': 2}, true),
      ]);
      final prefs = await SharedPreferences.getInstance();
      final data = prefs.getString('library_user_qa')!;
      expect(prefs.getString('library_user_qa_backup'), data);
      expect(jsonDecode(data)['revision'], 2);
      expect(jsonDecode(data)['tracks']['t299']['title'], 'Song 299');
    },
  );
  test('Profiler counts slow stages once and resets every 240 frames', () {
    final probe = PerformanceProbe(16667);
    expect(PerformanceProbe.enabled, isFalse);
    for (var i = 1; i < 240; i++) {
      expect(probe.add(i, 4000, 8000), isNull);
    }
    final result = probe.add(20000, 20100, 41000)!;
    expect(result, contains('over_stage_budget=1 '));
    expect(result, contains('build=120/228/238'));
    for (var i = 1; i < 240; i++) {
      probe.add(10, 10, 20);
    }
    expect(probe.add(10, 10, 20), contains('over_stage_budget=0 '));
  });
  testWidgets(
    'Static glass keeps backdrop and interactive glass keeps its press animation',
    (tester) async {
      var taps = 0;
      for (final press in [false, true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: LiquidGlass(
                interactive: press,
                onTap: () => taps++,
                child: const SizedBox(
                  width: 120,
                  height: 55,
                  child: Text('Glass'),
                ),
              ),
            ),
          ),
        );
        final glass = find.byType(LiquidGlass);
        expect(
          find.descendant(of: glass, matching: find.byType(BackdropFilter)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: glass, matching: find.byType(Transform)),
          press ? findsWidgets : findsNothing,
        );
        if (press) {
          await tester.tap(find.text('Glass'));
          await tester.pumpAndSettle();
        }
      }
      expect(taps, 1);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Glass preserves taps and semantics with reduced motion at large text sizes',
    (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      int taps = 0;
      for (final size in const [Size(320, 640), Size(640, 320)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: Center(
                child: LiquidGlass(
                  interactive: true,
                  onTap: () => taps++,
                  child: Semantics(
                    button: true,
                    label: 'Play selection',
                    child: SizedBox(
                      width: 180,
                      height: 64,
                      child: Icon(Icons.play_arrow),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.bySemanticsLabel('Play selection'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsOneWidget);
        await tester.tap(find.byIcon(Icons.play_arrow));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      }
      expect(taps, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Low memory and resume preserve the artwork policy and library entries',
    (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      final maxCount = cache.maximumSize, bytes = cache.maximumSizeBytes;
      addTearDown(() {
        cache.maximumSize = maxCount;
        cache.maximumSizeBytes = bytes;
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('library_user_test', 'keep');
      final memory = ArtworkMemory.instance;
      memory.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(cache.maximumSizeBytes, 1024 * 1024);
      memory.didHaveMemoryPressure();
      memory.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(cache.maximumSizeBytes, ArtworkMemory.foregroundBytes);
      expect(prefs.getString('library_user_test'), 'keep');
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
