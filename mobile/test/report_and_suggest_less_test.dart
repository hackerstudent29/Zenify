import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/design_system/widgets/zen_dropdown.dart';
import 'package:mobile/models/playback_context.dart';
import 'package:mobile/models/track.dart';
import 'package:mobile/services/library_store.dart';
import 'package:mobile/services/player_state.dart';
import 'package:mobile/services/queue_state.dart';
import 'package:mobile/services/recommendation_engine.dart';
import 'package:mobile/services/smart_queue_engine.dart';
import 'package:mobile/services/suggest_less_service.dart';
import 'package:mobile/views/support/report_issue_sheet.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _track({
  required String id,
  required String title,
  String artist = 'Anirudh Ravichander',
  String album = 'Vikram',
  String language = 'Tamil',
}) =>
    Track(
      id: id,
      title: title,
      artist: artist,
      album: album,
      coverUrl: '',
      language: language,
      durationSeconds: 210,
    );

final Uint8List _samplePngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
  0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
  0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
  0x42, 0x60, 0x82,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Zenify',
      packageName: 'com.zenify.mobile',
      version: '1.11.23',
      buildNumber: '2037',
      buildSignature: '',
    );
    LibraryStore.storage = MemoryLibraryStorage();
    await LibraryStore.instance.ensureLoaded();
    SuggestLessService.instance.resetForTest(
      testStorage: MemorySuggestLessStorage(),
    );
    SuggestLessService.instance.httpClientFactory = () => MockClient(
          (_) async => http.Response(jsonEncode({'items': []}), 200),
        );
  });

  tearDown(() {
    SuggestLessService.instance.httpClientFactory = http.Client.new;
  });

  group('SuggestLessService persistence, toggle, revoke & reinstall sync', () {
    test('toggles, matches duplicate IDs/signatures, revokes on second tap, and notifies queue hook', () async {
      final svc = SuggestLessService.instance;
      await svc.init(syncRemote: false);

      final t = _track(id: 'yt-song_1', title: 'Badass', artist: 'Anirudh Ravichander');
      final dupUpload = _track(id: 'yt-song_dup', title: 'Badass (Lyric Video)', artist: 'Anirudh Ravichander');

      final hooked = <String>[];
      svc.registerOnSuppressedHook((tr) => hooked.add(tr.id));

      final added = await svc.toggleSuggestLess(t);
      expect(added, isTrue);
      expect(svc.isSuppressed(t), isTrue);
      expect(svc.isSuppressed(dupUpload), isTrue);
      expect(hooked, ['yt-song_1']);

      // Re-init from same persistent storage simulates app update restart
      svc.resetForTest();
      await svc.init(syncRemote: false);
      expect(svc.isSuppressed(t), isTrue);
      expect(svc.isSuppressed(dupUpload), isTrue);

      // Clicking Suggest Less again revokes the suppression cleanly
      final afterSecondTap = await svc.toggleSuggestLess(t);
      expect(afterSecondTap, isFalse);
      expect(svc.isSuppressed(t), isFalse);
      expect(svc.isSuppressed(dupUpload), isFalse);
    });

    test('migrates guest choices into account on login and restores across fresh reinstall via backend sync', () async {
      final serverDb = <Map<String, dynamic>>[];

      SuggestLessService.instance.httpClientFactory = () => MockClient((req) async {
            if (req.url.path.endsWith('/api/me/suggestions/less') && req.method == 'POST') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              serverDb.removeWhere((x) => x['trackKey'] == body['trackKey']);
              serverDb.add(body);
              return http.Response(jsonEncode({'status': 'suppressed', 'item': body}), 200);
            }
            if (req.url.path.endsWith('/api/me/suggestions/less/sync') && req.method == 'POST') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final incoming = (body['items'] as List? ?? const []).whereType<Map>();
              for (final item in incoming) {
                serverDb.removeWhere((x) => x['trackKey'] == item['trackKey']);
                serverDb.add(Map<String, dynamic>.from(item));
              }
              return http.Response(jsonEncode({'status': 'synced', 'items': serverDb}), 200);
            }
            return http.Response(jsonEncode({'items': serverDb}), 200);
          });

      final svc = SuggestLessService.instance;
      await svc.init(syncRemote: false);
      final song = _track(id: 'yt-reinstall_1', title: 'Hukum', artist: 'Anirudh Ravichander');
      await svc.toggleSuggestLess(song);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Guest signs in -> migrates choice into user scope and syncs
      await svc.switchUser('user_real_123', isGuest: false, syncRemote: true);
      expect(svc.isSuppressed(song), isTrue);
      expect(serverDb.length, 1);

      // Simulate complete app uninstall + reinstall: brand new empty local storage!
      svc.resetForTest(testStorage: MemorySuggestLessStorage());
      await svc.init(userId: 'user_real_123', syncRemote: false);
      expect(svc.isSuppressed(song), isFalse);

      final synced = await svc.syncWithBackend();
      expect(synced, isTrue);
      expect(svc.isSuppressed(song), isTrue);
    });
  });

  group('RecommendationEngine, SmartQueueEngine & QueueState suppression', () {
    test('strictly excludes suppressed tracks across recommendations, smart queue, and autoplay', () async {
      final svc = SuggestLessService.instance;
      await svc.init(syncRemote: false);

      final blocked = _track(id: 'yt-blocked', title: 'Hidden Hit', artist: 'Anirudh Ravichander');
      final allowed = _track(id: 'yt-good', title: 'Vikram Title Track', artist: 'Anirudh Ravichander');
      await svc.markSuggestLess(blocked);

      final profile = RecommendationEngine.instance.buildTasteProfile();
      expect(RecommendationEngine.instance.isEligible(blocked, profile), isFalse);
      expect(RecommendationEngine.instance.isEligible(allowed, profile), isTrue);

      final ranked = RecommendationEngine.instance.filterAndRankCandidates(
        candidates: [blocked, allowed],
        profile: profile,
      );
      expect(ranked.map((t) => t.id).toList(), ['yt-good']);

      // Even if ONLY suppressed tracks remain, filterAndRankCandidates never falls back to them
      final onlyBlocked = RecommendationEngine.instance.filterAndRankCandidates(
        candidates: [blocked],
        profile: profile,
      );
      expect(onlyBlocked, isEmpty);

      // SmartQueueEngine excludes suppressed tracks
      final seed = _track(id: 'yt-seed', title: 'Pathala Pathala', artist: 'Anirudh Ravichander');
      final queueRanked = SmartQueueEngine.filterAndRank(
        candidates: [blocked, allowed],
        seed: seed,
        existingIds: const {},
        existingSignatures: const {},
      );
      expect(queueRanked.map((t) => t.id).toList(), ['yt-good']);

      // QueueState removes auto-queued suppressed entries immediately
      final qs = QueueState();
      qs.setContext(
        PlaybackContext(
          id: 'mix_1',
          type: PlaybackContextType.artist,
          title: 'Mix',
          tracks: [seed, blocked, allowed],
          startTrack: seed,
        ),
        startIndex: 0,
      );
      qs.autoplayProvider = (_, _, _) async => [blocked, allowed];
      await qs.ensureAutoplay();
      qs.removeSuppressedAutoplayTrack(blocked);
      expect(qs.autoplayNext.any((e) => e.id == 'yt-blocked'), isFalse);
    });
  });

  group('ZenDropdown 3-dot Suggest Less toggle & ReportIssueSheet', () {
    testWidgets('three-dot sheet shows Suggest less / Undo Suggest Less and toggles state', (
      tester,
    ) async {
      await SuggestLessService.instance.init(syncRemote: false);
      final song = _track(id: 'yt-menu_1', title: 'Arabic Kuthu', artist: 'Anirudh Ravichander');
      final player = PlayerState();

      Future<void> openSheet() async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PlayerState>.value(value: player),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => ZenDropdown.showTrackMenu(
                      context: ctx,
                      track: song,
                    ),
                    child: const Text('Menu'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Menu'));
        await tester.pumpAndSettle();
      }

      await openSheet();
      expect(find.text('Suggest less'), findsOneWidget);
      expect(find.text('Report'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Suggest less'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Suggest less'));
      await tester.pumpAndSettle();
      expect(SuggestLessService.instance.isSuppressed(song), isTrue);

      // Reopen menu -> shows Undo Suggest Less and revokes when tapped
      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      expect(find.text('Undo Suggest Less'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Undo Suggest Less'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Undo Suggest Less'));
      await tester.pumpAndSettle();
      expect(SuggestLessService.instance.isSuppressed(song), isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('ReportIssueSheet requires category & solution, caps screenshots at 5, and submits payload', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final song = _track(id: 'yt-rpt_1', title: 'Naa Ready', artist: 'Anirudh Ravichander');
      Map<String, dynamic>? capturedPayload;
      int capturedShotCount = 0;
      var pickRound = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReportIssueSheet(
              track: song,
              contextSource: 'album_screen',
              screenshotPicker: (remaining) async {
                pickRound++;
                if (pickRound == 1) {
                  return List.generate(
                    3,
                    (i) => ReportScreenshotAttachment(
                      bytes: _samplePngBytes,
                      filename: 'shot_$i.png',
                      sizeBytes: _samplePngBytes.length,
                    ),
                  );
                }
                // Return more than remaining to verify strict 5-max clamping
                return List.generate(
                  4,
                  (i) => ReportScreenshotAttachment(
                    bytes: _samplePngBytes,
                    filename: 'extra_$i.png',
                    sizeBytes: _samplePngBytes.length,
                  ),
                );
              },
              onSubmit: ({required payload, required screenshots}) async {
                capturedPayload = payload;
                capturedShotCount = screenshots.length;
                return (
                  ok: true,
                  ticketCode: 'ZNF-RPT-TEST01',
                  error: null,
                  report: <String, dynamic>{'ticketCode': 'ZNF-RPT-TEST01'},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Submitting without category shows validation error
      await tester.tap(find.text('Submit Report'));
      await tester.pump();
      expect(find.textContaining('choose what type of issue'), findsOneWidget);

      // 2. Choose issue category
      await tester.tap(find.text('Lyrics Missing or Out of Sync'));
      await tester.pumpAndSettle();

      // Select sub-issue & severity
      await tester.scrollUntilVisible(
        find.text('Timing is early or delayed'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Timing is early or delayed'));
      await tester.pump();

      // 3. Pick 3 screenshots, then attempt 4 more -> strictly capped at 5 / 5 max
      await tester.scrollUntilVisible(
        find.text('Add Photos'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Add Photos'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 5 max'), findsOneWidget);

      await tester.tap(find.text('Add (2)'));
      await tester.pumpAndSettle();
      expect(find.text('5 / 5 max'), findsOneWidget);
      expect(find.text('Add Photos'), findsNothing);

      // 4. Write user's own suggested solution
      final solField = find.widgetWithText(
        TextField,
        'How would you like Zenify to solve this?',
      );
      await tester.ensureVisible(solField);
      await tester.enterText(
        solField,
        'Sync chorus lines 2 seconds earlier with Tamil script.',
      );
      await tester.pump();

      // 5. Submit report and confirm ticket screen
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(capturedPayload?['category'], 'lyrics_issue');
      expect(capturedPayload?['subIssues'], contains('Timing is early or delayed'));
      expect(
        capturedPayload?['userSolution'],
        'Sync chorus lines 2 seconds earlier with Tamil script.',
      );
      expect(capturedShotCount, 5);
      expect(find.text('Ticket: ZNF-RPT-TEST01'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 12));
    });
  });
}
