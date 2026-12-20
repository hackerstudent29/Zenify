import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design/zen/zen_adaptive_glass.dart';
import 'package:mobile/design/zen/zen_glass.dart';
import 'package:mobile/features/playlists/domain/playlist_gateway.dart';
import 'package:mobile/features/playlists/domain/playlist_models.dart';
import 'package:mobile/features/profile/domain/user_profile.dart';
import 'package:mobile/features/replay/core/exclusion_snapshot.dart';
import 'package:mobile/features/replay/domain/all_time_index.dart';
import 'package:mobile/features/replay/domain/exclusion_controller.dart';
import 'package:mobile/features/replay/domain/listen_event.dart';
import 'package:mobile/features/replay/domain/listener_personality.dart';
import 'package:mobile/features/replay/domain/models/gift_models.dart';
import 'package:mobile/features/replay/domain/track_meta.dart';
import 'package:mobile/features/replay/presentation/v2/replay_controller.dart';
import 'package:mobile/features/replay/presentation/v2/replay_host.dart';
import 'package:mobile/features/replay/presentation/v2/replay_pages.dart';
import 'package:mobile/features/replay/presentation/v2/replay_widgets.dart';

class _MemExclusions extends ChangeNotifier implements ExclusionController {
  final Set<String> _tracks = {};
  final Set<String> _playlists = {};
  final List<TimeRange> _ranges = [];

  @override
  Set<String> get trackIds => Set.unmodifiable(_tracks);
  @override
  Set<String> get playlistIds => Set.unmodifiable(_playlists);
  @override
  List<TimeRange> get sessionRanges => List.unmodifiable(_ranges);

  @override
  Future<void> excludeTrack(String trackId) async {
    _tracks.add(trackId);
    notifyListeners();
  }

  @override
  Future<void> unexcludeTrack(String trackId) async {
    _tracks.remove(trackId);
    notifyListeners();
  }

  @override
  Future<void> excludePlaylist(String playlistId) async {
    _playlists.add(playlistId);
    notifyListeners();
  }

  @override
  Future<void> unexcludePlaylist(String playlistId) async {
    _playlists.remove(playlistId);
    notifyListeners();
  }

  @override
  Future<void> addPrivateSessionRange(
    DateTime startUtc,
    DateTime endUtc,
  ) async {
    _ranges.add(TimeRange(startUtc: startUtc, endUtc: endUtc));
    notifyListeners();
  }

  @override
  Future<void> clearAll() async {
    _tracks.clear();
    _playlists.clear();
    _ranges.clear();
    notifyListeners();
  }
}

class _FakeHost extends ReplayHost {
  _FakeHost({
    required this.dir,
    required this.journalFile,
    required this.index,
  });

  final Directory dir;
  final File journalFile;
  final AllTimeIndex index;
  final _MemExclusions _ex = _MemExclusions();
  final List<String> playedTitles = [];
  final List<ReplayHistoryEntry> history = [
    ReplayHistoryEntry(
      eventId: 'ev-1',
      trackId: 't-1',
      title: 'Arabic Kuthu',
      artist: 'Anirudh',
      album: 'Beast',
      listenedMs: 180000,
      durationMs: 240000,
      startedAt: DateTime.now().subtract(const Duration(minutes: 15)),
      dateKey:
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}',
    ),
    ReplayHistoryEntry(
      eventId: 'ev-2',
      trackId: 't-2',
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      album: 'After Hours',
      listenedMs: 200000,
      durationMs: 200000,
      startedAt: DateTime.now().subtract(const Duration(days: 1, hours: 2)),
      dateKey:
          '${DateTime.now().subtract(const Duration(days: 1)).year}-${DateTime.now().subtract(const Duration(days: 1)).month.toString().padLeft(2, '0')}-${DateTime.now().subtract(const Duration(days: 1)).day.toString().padLeft(2, '0')}',
    ),
  ];
  final List<String> deletedIds = [];

  @override
  Future<String> dataDir() async => dir.path;
  @override
  Future<String> journalPath() async => journalFile.path;
  @override
  ExclusionSnapshot exclusions() => ExclusionSnapshot(
    trackIds: _ex.trackIds,
    playlistIds: _ex.playlistIds,
    sessionRanges: _ex.sessionRanges,
  );
  @override
  String exclusionSignature() =>
      '${_ex.trackIds.length}_${_ex.playlistIds.length}_${_ex.sessionRanges.length}';
  @override
  Map<String, TrackMeta> trackMeta() => {
    't-1': TrackMeta(
      trackId: 't-1',
      language: 'Tamil',
      composers: const ['Anirudh'],
      singers: const ['Anirudh'],
      movie: 'Beast',
      country: 'IN',
      year: 2022,
      genres: const ['Kuthu', 'Soundtrack'],
      fetchedAt: DateTime.utc(2026, 11, 1),
    ),
    't-2': TrackMeta(
      trackId: 't-2',
      language: 'English',
      composers: const ['The Weeknd'],
      singers: const ['The Weeknd'],
      country: 'CA',
      year: 2020,
      genres: const ['Synthwave'],
      fetchedAt: DateTime.utc(2026, 11, 1),
    ),
  };
  @override
  AllTimeIndex? allTimeIndex() => index;
  @override
  bool isLiked(String trackId) => trackId == 't-1';
  @override
  int likedCount() => 1;
  @override
  int playlistCount() => 1;
  @override
  ExclusionController get exclusionsController => _ex;
  @override
  ReplayPlaylistGateway get playlists =>
      LocalPlaylistGateway(File('${dir.path}/playlists.json'));
  @override
  Future<void> playTracks(
    List<PlaylistTrack> tracks, {
    int startIndex = 0,
    String title = '',
  }) async {
    playedTitles.add(title);
  }

  @override
  Future<void> shareText(String text) async {}
  @override
  Future<String?> registerGift(GiftSong gift) async => null;
  @override
  UserProfile? seedProfileFromPreferences() => null;
  @override
  bool get isSignedIn => false;
  @override
  List<ReplayUserPlaylist> userPlaylists() => [
    ReplayUserPlaylist(
      id: 'pl-1',
      name: 'Night Drive',
      trackCount: 12,
      createdAt: DateTime(2026, 11, 10),
    ),
  ];
  @override
  Future<List<ReplayHistoryEntry>> fetchHistory({String query = ''}) async {
    if (query.trim().isEmpty) return history;
    final q = query.trim().toLowerCase();
    return history
        .where(
          (e) =>
              e.title.toLowerCase().contains(q) ||
              e.artist.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<void> deleteHistoryEntry(String eventId) async {
    deletedIds.add(eventId);
    history.removeWhere((e) => e.eventId == eventId);
  }
}

void main() {
  late Directory tempDir;
  late File journalFile;
  late AllTimeIndex index;
  late _FakeHost host;
  late ReplayController ctrl;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('replay_v2_restored_');
    journalFile = File('${tempDir.path}/listen_journal.jsonl');
    index = AllTimeIndex();
    final now = DateTime.now().toUtc();
    final events = <ListenEvent>[
      // 4 consecutive plays -> triggers loop & heavy rotation trigger check
      for (var i = 0; i < 4; i++)
        ListenEvent(
          id: 'e-loop-$i',
          trackId: 't-1',
          title: 'Arabic Kuthu',
          artistRaw: 'Anirudh',
          albumId: 'alb-beast',
          albumTitle: 'Beast',
          startedAtUtc: now.subtract(Duration(minutes: 40 - i * 5)),
          tzOffsetMin: 0,
          listenedMs: 210000,
          durationMs: 240000,
          userAdvanced: false,
          endedNaturally: true,
        ),
      ListenEvent(
        id: 'e-2',
        trackId: 't-2',
        title: 'Blinding Lights',
        artistRaw: 'The Weeknd',
        startedAtUtc: now.subtract(const Duration(minutes: 10)),
        tzOffsetMin: 0,
        listenedMs: 180000,
        durationMs: 200000,
        userAdvanced: false,
        endedNaturally: true,
      ),
    ];
    for (final e in events) {
      index.apply(e);
    }
    index.firstQualifiedPlayByArtist['anirudh'] = now.subtract(
      const Duration(days: 45),
    );
    await journalFile.writeAsString(
      events.map((e) => jsonEncode(e.toJson())).join('\n'),
    );
    host = _FakeHost(dir: tempDir, journalFile: journalFile, index: index);
    ctrl = ReplayController(host, clock: () => now.toLocal());
    await ctrl.init();
  });

  tearDown(() async {
    ctrl.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Widget wrap(Widget child) => ZenAdaptiveGlass(
    initial: GlassStrength.medium,
    child: MaterialApp(home: child),
  );

  testWidgets(
    'ReplayHubPage renders All Time segment, sync banner, at-a-glance, persona, and created mixes',
    (tester) async {
      await tester.pumpWidget(wrap(ReplayHubPage(c: ctrl)));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('All Time'), findsOneWidget);
      expect(find.text('Sync your Replay'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Plays'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Plays'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text(ListenerPersonality.compute(ctrl.aggregate!).name),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text(ListenerPersonality.compute(ctrl.aggregate!).name),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Your Mixes'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Your Mixes'), findsOneWidget);
      expect(find.text('Night Drive'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('All Time'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('All Time'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(ctrl.period.isAllTime, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'TastePage, AlbumsVideosPage, MomentsPage, TrophyRoomPage, HistoryPage and Privacy render restored sections',
    (tester) async {
      // TastePage: Genres + Country podium
      await tester.pumpWidget(wrap(TastePage(c: ctrl)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Genres'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('India'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('India'), findsOneWidget);

      // AlbumsVideosPage: Loop Obsessions
      await tester.pumpWidget(wrap(AlbumsVideosPage(c: ctrl)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Loop Obsessions'), findsOneWidget);

      // MomentsPage: Personality + Focus + Loyalty + Discovery
      await tester.pumpWidget(wrap(MomentsPage(c: ctrl)));
      await tester.pump(const Duration(seconds: 1));
      await tester.scrollUntilVisible(
        find.text('Listening focus'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Listening focus'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Artist loyalty'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Artist loyalty'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Discovery'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Discovery'), findsOneWidget);

      // TrophyRoomPage: Badges + category switch + Moments tab (no ticker crashes)
      await tester.pumpWidget(wrap(TrophyRoomPage(c: ctrl)));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Plays'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Moments'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Unique Songs'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Song #1 · Arabic Kuthu'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Song #1 · Arabic Kuthu'), findsOneWidget);

      // HistoryPage: Search + Swipe Dismiss Delete
      await tester.pumpWidget(wrap(HistoryPage(c: ctrl)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Arabic Kuthu'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      await tester.drag(find.text('Arabic Kuthu'), const Offset(-500, 0));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(host.deletedIds, contains('ev-1'));

      // QuizPage: opens and renders cleanly without initState MediaQuery error
      await tester.pumpWidget(wrap(QuizPage(c: ctrl)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Privacy Sheet: Playlist exclusions
      await tester.pumpWidget(
        wrap(
          Builder(
            builder: (ctx) {
              return Center(
                child: ElevatedButton(
                  onPressed: () => showPrivacySheet(ctx, ctrl),
                  child: const Text('OpenPrivacy'),
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('OpenPrivacy'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Hide a playlist'), findsOneWidget);
      expect(find.text('Night Drive'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );
}
