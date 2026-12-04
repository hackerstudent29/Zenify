import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show MaterialPageRoute, Navigator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../models/playback_context.dart';
import '../../../../models/track.dart';
import '../../../../services/api_service.dart';
import '../../../../services/artist_service.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/auth_state.dart' show AuthState;
import '../../../../services/innertube_service.dart';
import '../../../../services/library_store.dart';
import '../../../../services/listening_history_service.dart';
import '../../../../services/listening_tracker_service.dart';
import '../../../../services/player_state.dart';
import '../../../../services/secure_storage_service.dart';
import '../../../../services/user_preferences_service.dart';
import '../../../../utils/media_normalizer.dart';
import '../../../../views/auth/welcome_screen.dart';
import '../../../playlists/domain/playlist_gateway.dart';
import '../../../playlists/domain/playlist_models.dart';
import '../../../profile/domain/public_profile.dart';
import '../../../profile/domain/user_profile.dart';
import '../../data/all_time_index_store.dart';
import '../../data/exclusion_store.dart';
import '../../data/replay_journal_reader.dart';
import '../../data/track_meta_enricher.dart';
import '../../data/track_meta_store.dart';
import '../../domain/all_time_index.dart';
import '../../domain/exclusion_controller.dart';
import '../../domain/listen_event.dart';
import '../../domain/models/gift_models.dart';
import '../../domain/models/match_models.dart';
import '../../domain/track_meta.dart';
import 'replay_host.dart';

/// Bridges Replay Mix creation directly into Zenify's [LibraryStore] & cloud sync.
class LibraryStorePlaylistGateway implements ReplayPlaylistGateway {
  const LibraryStorePlaylistGateway();

  @override
  Future<String> create(PlaylistDraft draft) async {
    final tracks = [
      for (final t in draft.tracks)
        ListeningHistoryService.instance.findTrackById(t.trackId) ??
            Track(
              id: t.trackId,
              title: t.title,
              artist: t.artist,
              album: t.album,
              coverUrl: t.coverUrl ?? '',
              durationSeconds: t.durationSec > 0 ? t.durationSec : 210,
            ),
    ];
    final created = LibraryStore.instance.importPlaylist(draft.name, tracks);
    return created.id;
  }
}

/// Connects Replay v2 to Zenify's live services (PlayerState, LibraryStore,
/// ListeningTrackerService, TrackMetaEnricher, AuthService, and `/api/replay/*`).
class AppReplayHost implements ReplayHost {
  AppReplayHost({
    required this.playerState,
    this.authState,
    ReplayPlaylistGateway? playlists,
    Future<void> Function(String text)? onShare,
    this.giftEndpoint,
    this.apiBaseUrl,
    this.authHeader,
    http.Client? httpClient,
  })  : playlists = playlists ?? const LibraryStorePlaylistGateway(),
        _share = onShare,
        _http = httpClient ?? http.Client();

  final PlayerState playerState;
  final AuthState? authState;
  @override
  final ReplayPlaylistGateway playlists;
  final Uri? giftEndpoint;
  final String? apiBaseUrl;
  final Future<String?> Function()? authHeader;
  final http.Client _http;

  final Future<void> Function(String text)? _share;
  final Map<String, String> _artistImageCache = {};
  String? _dir;

  String get _base => (apiBaseUrl ?? ApiService.baseUrl).replaceAll(RegExp(r'/+$'), '');
  Uri get _effectiveGiftEndpoint => giftEndpoint ?? Uri.parse('$_base/api/replay/gifts');

  Future<String?> _getAuthHeader() async {
    if (authHeader != null) return authHeader!.call();
    try {
      final token = await AuthService.instance.getAccessToken();
      if (token == null || token.isEmpty) return null;
      return 'Bearer $token';
    } catch (_) {
      return null;
    }
  }

  /// Initialise stores Replay depends on, sync history, and migrate legacy sessions.
  Future<void> prepare() async {
    await ExclusionStore.instance.init();
    await AllTimeIndexStore.instance.init();
    await TrackMetaStore.instance.init();

    // Restore server history on fresh install / signed-in devices if journal is empty
    try {
      await ListeningTrackerService.instance.restoreHistoryFromServer();
    } catch (_) {}

    await _ensureJournal();

    // Push any local journal events to backend non-blockingly
    try {
      unawaited(ListeningTrackerService.instance.drainJournal());
    } catch (_) {}
  }

  @override
  Future<String> dataDir() async => _dir ??= (await getApplicationDocumentsDirectory()).path;

  @override
  Future<String> journalPath() async => '${await dataDir()}/listen_journal.jsonl';

  /// One-time migration from legacy sessions into the append-only journal.
  Future<void> _ensureJournal() async {
    try {
      final file = File(await journalPath());
      if (await file.exists() && await file.length() > 0) return;
      final legacy = ListeningHistoryService.instance.getLocalSessions();
      if (legacy.isEmpty) return;
      final lines = StringBuffer();
      for (final s in legacy) {
        try {
          final started = DateTime.tryParse(s['startedAt']?.toString() ?? '');
          if (started == null) continue;
          final duration = (s['trackDurationMs'] as num? ?? 210000).toInt();
          final listened = (s['listenedMs'] as num? ?? duration).toInt();
          final reason = s['endReason']?.toString();
          final e = ListenEvent(
            id: s['eventId']?.toString() ?? 'hist_${s['trackId']}_${started.millisecondsSinceEpoch}',
            trackId: s['trackId']?.toString() ?? '',
            title: s['trackTitle']?.toString() ?? 'Track',
            artistRaw: s['artistName']?.toString() ?? 'Artist',
            albumTitle: s['trackAlbum']?.toString(),
            startedAtUtc: started.toUtc(),
            tzOffsetMin: (s['tzOffsetMin'] as num?)?.toInt() ?? started.timeZoneOffset.inMinutes,
            endedAtUtc: started.add(Duration(milliseconds: listened)).toUtc(),
            listenedMs: listened,
            durationMs: duration,
            userAdvanced: reason == 'skip' || reason == 'skipped' || reason == 'user_next',
            endedNaturally: reason == 'completed',
            loopOne: false,
            source: PlaySource.stream,
            schemaVersion: 1,
          );
          lines.writeln(jsonEncode(e.toJson()));
        } catch (_) {}
      }
      if (lines.isNotEmpty) {
        await file.writeAsString(lines.toString(), mode: FileMode.append, flush: true);
      }
    } catch (e) {
      debugPrint('[Replay] legacy migration skipped: $e');
    }
  }

  @override
  ExclusionSnapshot exclusions() => ExclusionStore.instance.snapshot();

  @override
  String exclusionSignature() => ExclusionStore.instance.signature;

  @override
  ExclusionController get exclusionsController => ExclusionStore.instance;

  @override
  Map<String, TrackMeta> trackMeta() => TrackMetaStore.instance.snapshot();

  @override
  AllTimeIndex? allTimeIndex() => AllTimeIndexStore.instance.index;

  @override
  bool isLiked(String trackId) => LibraryStore.instance.isLikedId(trackId);

  @override
  int likedCount() => LibraryStore.instance.likedCount;

  @override
  int playlistCount() => LibraryStore.instance.playlists.length;

  @override
  Future<void> playTracks(List<PlaylistTrack> tracks, {int startIndex = 0, String title = ''}) async {
    if (tracks.isEmpty) return;
    final list = [
      for (final t in tracks)
        ListeningHistoryService.instance.findTrackById(t.trackId) ??
            Track(
              id: t.trackId,
              title: t.title,
              artist: t.artist,
              album: t.album,
              coverUrl: t.coverUrl ?? '',
              durationSeconds: t.durationSec > 0 ? t.durationSec : 210,
            ),
    ];
    final i = startIndex.clamp(0, list.length - 1);
    await playerState.setQueue(
      list,
      startIndex: i,
      context: PlaybackContext(
        type: PlaybackContextType.library,
        id: 'replay_${title.hashCode}',
        tracks: list,
        startTrack: list[i],
        title: title.isEmpty ? 'Replay' : title,
      ),
    );
  }

  @override
  Future<void> shareText(String text) async {
    final share = _share;
    if (share != null) return share(text);
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  @override
  Future<String?> registerGift(GiftSong gift) async {
    final url = _effectiveGiftEndpoint;
    if (url.scheme != 'https' && url.scheme != 'http') return null;
    try {
      final auth = await _getAuthHeader();
      if (auth == null) return null;
      final res = await _http
          .post(
            url,
            headers: {'Content-Type': 'application/json', 'Authorization': auth},
            body: jsonEncode({
              'trackId': gift.trackId,
              'title': gift.title,
              'artist': gift.artist,
              if (gift.coverUrl != null && gift.coverUrl!.startsWith('https://')) 'coverUrl': gift.coverUrl,
              'note': gift.note,
              if (gift.senderName.isNotEmpty) 'senderName': gift.senderName,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 201 && res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      final u = d is Map ? (d['giftUrl'] ?? d['url'])?.toString() : null;
      final parsed = u == null ? null : Uri.tryParse(u);
      return (parsed != null && parsed.scheme == 'https') ? parsed.toString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<GiftSong?> fetchGift(String token) async {
    try {
      final clean = token.trim();
      if (!RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(clean)) return null;
      final res = await _http
          .get(
            Uri.parse('$_base/api/replay/gifts/$clean'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['gift'] is! Map) return null;
      final g = Map<String, dynamic>.from(decoded['gift'] as Map);
      g['token'] = clean;
      return GiftSong.fromJson(g);
    } catch (_) {
      return null;
    }
  }

  /// Normalizes [MatchSnapshot] weights and ratio bounds so backend Zod schemas accept it cleanly.
  static Map<String, dynamic> _toApiSnapshot(MatchSnapshot s) {
    final topArtists = <String, double>{};
    for (final entry in s.topArtists.entries.take(40)) {
      final k = entry.key.trim();
      if (k.isEmpty || k.length > 60) continue;
      topArtists[k] = entry.value.clamp(0.0, 1.0);
    }
    final tracks = [
      for (final t in s.topTracks.take(60))
        if (t.trim().isNotEmpty && t.trim().length <= 40) t.trim(),
    ];
    final ratio = s.discoveryPct > 1.0 ? (s.discoveryPct / 100.0).clamp(0.0, 1.0) : s.discoveryPct.clamp(0.0, 1.0);
    return {
      'userId': s.userId.length > 40 ? s.userId.substring(0, 40) : s.userId,
      'displayName': s.displayName.trim().isEmpty ? 'You' : (s.displayName.length > 30 ? s.displayName.substring(0, 30) : s.displayName),
      'periodKey': s.periodKey.length > 30 ? s.periodKey.substring(0, 30) : s.periodKey,
      'totalMinutes': s.totalMinutes.clamp(0, 10000000),
      'uniqueSongsCount': s.uniqueSongsCount.clamp(0, 1000000),
      'uniqueArtistsCount': s.uniqueArtistsCount.clamp(0, 1000000),
      'discoveryPct': ratio,
      'topArtists': topArtists,
      'topTracks': tracks,
      if (s.languageDistribution != null) 'languageDistribution': s.languageDistribution,
      if (s.genreDistribution != null) 'genreDistribution': s.genreDistribution,
      'daypartDistribution': s.daypartDistribution,
      if (s.topGenre != null && s.topGenre!.trim().isNotEmpty)
        'topGenre': s.topGenre!.trim().length > 30 ? s.topGenre!.trim().substring(0, 30) : s.topGenre!.trim(),
      if (s.topLanguage != null && s.topLanguage!.trim().isNotEmpty)
        'topLanguage': s.topLanguage!.trim().length > 30 ? s.topLanguage!.trim().substring(0, 30) : s.topLanguage!.trim(),
    };
  }

  @override
  Future<ReplayMatchInvite?> createMatchInvite(MatchSnapshot snapshot) async {
    try {
      final auth = await _getAuthHeader();
      if (auth == null) return null;
      final res = await _http
          .post(
            Uri.parse('$_base/api/replay/match/invite'),
            headers: {'Content-Type': 'application/json', 'Authorization': auth},
            body: jsonEncode({'snapshot': _toApiSnapshot(snapshot)}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 201 && res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      if (d is! Map) return null;
      final code = d['inviteCode']?.toString();
      final shareUrl = d['shareUrl']?.toString();
      if (code == null || code.isEmpty || shareUrl == null || shareUrl.isEmpty) return null;
      return ReplayMatchInvite(code: code, shareUrl: shareUrl);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<MatchSnapshot?> fetchMatchInvite(String code) async {
    try {
      final clean = code.trim().toUpperCase();
      if (!RegExp(r'^[A-HJ-NP-Z2-9]{10}$').hasMatch(clean)) return null;
      final res = await _http
          .get(
            Uri.parse('$_base/api/replay/match/invite/$clean'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      if (d is! Map || d['snapshot'] is! Map) return null;
      return MatchSnapshot.fromJson(Map<String, dynamic>.from(d['snapshot'] as Map));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<MatchResult?> calculateMatchServer(MatchSnapshot a, MatchSnapshot b) async {
    try {
      final auth = await _getAuthHeader();
      if (auth == null) return null;
      final res = await _http
          .post(
            Uri.parse('$_base/api/replay/match/calculate'),
            headers: {'Content-Type': 'application/json', 'Authorization': auth},
            body: jsonEncode({'snapshotA': _toApiSnapshot(a), 'snapshotB': _toApiSnapshot(b)}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      if (d is! Map) return null;
      final serverWinner = d['winner']?.toString() ?? 'draw';
      final clientWinner = serverWinner == 'A' ? 'me' : (serverWinner == 'B' ? 'friend' : 'draw');
      return MatchResult(
        compatibilityScore: (d['compatibilityScore'] as num?)?.toInt() ?? 0,
        artistOverlap: (d['artistOverlap'] as num?)?.toDouble() ?? 0.0,
        trackOverlap: (d['trackOverlap'] as num?)?.toDouble() ?? 0.0,
        daypartOverlap: (d['daypartOverlap'] as num?)?.toDouble() ?? 0.0,
        languageOverlap: (d['languageOverlap'] as num?)?.toDouble(),
        genreOverlap: (d['genreOverlap'] as num?)?.toDouble(),
        battleScoreMe: (d['battleScoreA'] as num?)?.toDouble() ?? 0.5,
        battleScoreFriend: (d['battleScoreB'] as num?)?.toDouble() ?? 0.5,
        winner: clientWinner,
        sharedArtists: (d['sharedArtists'] as List? ?? const []).map((e) => e.toString()).toList(),
        sharedTracks: (d['sharedTracks'] as List? ?? const []).map((e) => e.toString()).toList(),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> syncPublicProfile(PublicProfile profile) async {
    try {
      final auth = await _getAuthHeader();
      if (auth == null) return false;
      final res = await _http
          .put(
            Uri.parse('$_base/api/replay/profiles/me'),
            headers: {'Content-Type': 'application/json', 'Authorization': auth},
            body: jsonEncode(profile.toJson()),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> deletePublicProfile() async {
    try {
      final auth = await _getAuthHeader();
      if (auth == null) return;
      await _http
          .delete(
            Uri.parse('$_base/api/replay/profiles/me'),
            headers: {'Authorization': auth},
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  @override
  Future<PublicProfile?> fetchPublicProfile(String username) async {
    try {
      final clean = username.trim().toLowerCase();
      if (!ProfileRules.usernameRe.hasMatch(clean)) return null;
      final res = await _http
          .get(
            Uri.parse('$_base/api/replay/profiles/$clean'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      if (d is! Map || d['profile'] is! Map) return null;
      final j = Map<String, dynamic>.from(d['profile'] as Map);
      return PublicProfile(
        username: j['username']?.toString() ?? clean,
        bio: j['bio']?.toString() ?? '',
        titleId: j['titleId']?.toString(),
        realName: j['realName']?.toString(),
        age: (j['age'] as num?)?.toInt(),
        gender: j['gender']?.toString(),
        country: j['country']?.toString(),
        languages: (j['languages'] as List? ?? const []).map((e) => e.toString()).toList(),
        genres: (j['genres'] as List? ?? const []).map((e) => e.toString()).toList(),
        hours: (j['hours'] as num?)?.toInt(),
        artists: (j['artists'] as num?)?.toInt(),
        songs: (j['songs'] as num?)?.toInt(),
        streakBest: (j['streakBest'] as num?)?.toInt(),
        memberSinceYm: j['memberSince']?.toString(),
        topArtists: (j['topArtists'] as List? ?? const []).map((e) => e.toString()).toList(),
        showcase: (j['showcase'] as List? ?? const []).map((e) => e.toString()).toList(),
        badgeCount: (j['badgeCount'] as num?)?.toInt(),
        titleCount: (j['titleCount'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  UserProfile? seedProfileFromPreferences() {
    try {
      final prefs = UserPreferencesService.instance.currentPrefs;
      if (!prefs.completed && prefs.displayName.trim().isEmpty && prefs.languages.isEmpty) {
        return null;
      }
      final suggestedUser = prefs.displayName
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
      final gender = switch (prefs.gender?.toLowerCase()) {
        'female' => Gender.female,
        'male' => Gender.male,
        'non-binary' || 'nonbinary' => Gender.nonBinary,
        'other' => Gender.other,
        'prefer not to say' => Gender.preferNot,
        _ => null,
      };
      return UserProfile(
        username: ProfileRules.validateUsername(suggestedUser) == null ? suggestedUser : '',
        realName: ProfileRules.clean(prefs.displayName, ProfileRules.nameMax),
        age: (prefs.age != null && prefs.age! >= 13 && prefs.age! <= 120) ? prefs.age : null,
        gender: gender,
        country: ProfileRules.cleanCountry(prefs.countryCode),
        languages: ProfileRules.cleanList(prefs.languages),
        genres: ProfileRules.cleanList(prefs.genres),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<int> enrichTracks(Iterable<String> trackIds) async {
    try {
      final ids = trackIds.where((id) => id.trim().isNotEmpty).take(40).toList();
      if (ids.isEmpty) return 0;

      await TrackMetaStore.instance.init();
      final localUpdates = <TrackMeta>[];
      final backendMissing = <String>[];

      // Build quick lookup from local LibraryStore (liked + playlists) & sessions
      final localTrackMap = <String, Track>{};
      for (final t in LibraryStore.instance.likedTracks) {
        localTrackMap[t.id] = t;
      }
      for (final p in LibraryStore.instance.playlists) {
        for (final t in LibraryStore.instance.playlistTracks(p)) {
          localTrackMap.putIfAbsent(t.id, () => t);
        }
      }
      final sessionCoverMap = <String, String>{};
      try {
        for (final group in ListeningHistoryService.instance.getLocalSessions()) {
          final events = group['events'] as List? ?? const [];
          for (final ev in events) {
            if (ev is Map) {
              final tid = ev['trackId']?.toString() ?? '';
              final cov = ev['coverUrl']?.toString() ?? '';
              if (tid.isNotEmpty && cov.startsWith('https://')) {
                sessionCoverMap.putIfAbsent(tid, () => cov);
              }
            }
          }
        }
      } catch (_) {}

      for (final id in ids) {
        final existing = TrackMetaStore.instance.get(id);
        if (existing == null) backendMissing.add(id);

        if (existing != null &&
            existing.coverUrl != null &&
            existing.coverUrl!.startsWith('https://')) {
          continue;
        }

        final liveTrack =
            ListeningHistoryService.instance.findTrackById(id) ??
            localTrackMap[id];
        final isVid =
            liveTrack != null &&
            (liveTrack.isVideo ||
                Track.detectIsVideo(
                  liveTrack.title,
                  liveTrack.album,
                  coverUrl: liveTrack.coverUrl,
                ));
        var resolvedCover = liveTrack?.coverUrl ?? sessionCoverMap[id] ?? '';
        final rawYt = id.startsWith('yt-') ? id.substring(3) : null;
        if (resolvedCover.isEmpty &&
            rawYt != null &&
            RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(rawYt)) {
          resolvedCover = 'https://i.ytimg.com/vi/$rawYt/hqdefault.jpg';
        } else if (resolvedCover.isNotEmpty) {
          resolvedCover = MediaNormalizer.upgradeArtworkUrl(
            resolvedCover,
            videoId: rawYt,
          );
        }
        if (resolvedCover.startsWith('https://') || isVid) {
          if (existing != null) {
            localUpdates.add(
              existing.copyWith(
                coverUrl: resolvedCover.startsWith('https://')
                    ? resolvedCover
                    : null,
                isVideo: isVid || existing.isVideo,
              ),
            );
          } else {
            localUpdates.add(
              TrackMeta(
                trackId: id,
                language: liveTrack?.language.isNotEmpty == true
                    ? liveTrack!.language
                    : 'Unknown',
                composers: const [],
                singers: liveTrack?.artistNames ?? const [],
                coverUrl: resolvedCover.startsWith('https://')
                    ? resolvedCover
                    : null,
                isVideo: isVid,
                durationMs: liveTrack != null && liveTrack.durationSeconds > 0
                    ? liveTrack.durationSeconds * 1000
                    : null,
                fetchedAt: DateTime.now().toUtc(),
              ),
            );
          }
        }
      }

      if (localUpdates.isNotEmpty) {
        await TrackMetaStore.instance.putBatch(localUpdates);
      }

      var backendAdded = 0;
      if (backendMissing.isNotEmpty) {
        backendAdded = await TrackMetaEnricher.instance.enrichMissing(
          backendMissing,
          customBaseUrl: _base,
        );
      }
      return localUpdates.length + backendAdded;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<Map<String, String>> enrichArtistImages(
    Iterable<String> artistNames,
  ) async {
    final cleanNames = artistNames
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty && n.toLowerCase() != 'unknown artist')
        .toSet()
        .take(12)
        .toList();
    if (cleanNames.isEmpty) return const {};

    final out = <String, String>{};
    final toFetch = <String>[];
    for (final name in cleanNames) {
      final key = name.toLowerCase();
      final cached = _artistImageCache[key];
      if (cached != null && cached.isNotEmpty) {
        out[key] = cached;
      } else {
        toFetch.add(name);
      }
    }

    if (toFetch.isNotEmpty) {
      await Future.wait(
        toFetch.map((name) async {
          try {
            final profile = await ArtistService.instance
                .getArtist(name)
                .timeout(const Duration(seconds: 5), onTimeout: () => null);
            var img = profile?.imageUrl;
            if (img == null || img.isEmpty) {
              final hits = await InnerTubeService.instance
                  .searchArtists(name)
                  .timeout(const Duration(seconds: 5), onTimeout: () => const []);
              if (hits.isNotEmpty && hits.first.image.isNotEmpty) {
                img = hits.first.image;
              }
            }
            if (img != null && img.startsWith('https://')) {
              final key = name.toLowerCase();
              _artistImageCache[key] = img;
              out[key] = img;
            }
          } catch (_) {}
        }),
      );
    }
    return out;
  }

  @override
  bool get isSignedIn {
    if (authState != null) return authState!.isLoggedIn;
    final token = SecureStorageService.instance.accessToken;
    return token != null && token.isNotEmpty;
  }

  @override
  Future<bool> signIn(BuildContext context) async {
    if (!context.mounted) return false;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WelcomeScreen(
          onFinished: () {
            Navigator.of(context, rootNavigator: true).pop();
          },
        ),
      ),
    );
    if (isSignedIn) {
      try {
        await ListeningTrackerService.instance.restoreHistoryFromServer();
      } catch (_) {}
    }
    return isSignedIn;
  }

  @override
  List<ReplayUserPlaylist> userPlaylists() => [
        for (final p in LibraryStore.instance.playlists)
          ReplayUserPlaylist(
            id: p.id,
            name: p.name,
            trackCount: p.trackIds.length,
            createdAt: p.createdAt,
          ),
      ];

  @override
  Future<void> playUserPlaylist(String playlistId) async {
    final p = LibraryStore.instance.playlistById(playlistId);
    if (p == null) return;
    final tracks = LibraryStore.instance.playlistTracks(p);
    if (tracks.isEmpty) return;
    await playerState.setQueue(
      tracks,
      startIndex: 0,
      context: PlaybackContext(
        type: PlaybackContextType.playlist,
        id: p.id,
        tracks: tracks,
        startTrack: tracks.first,
        title: p.name,
      ),
    );
  }

  @override
  Future<List<ReplayHistoryEntry>> fetchHistory({String query = ''}) async {
    final q = query.trim().toLowerCase();
    final entries = <ReplayHistoryEntry>[];
    final seenIds = <String>{};

    void addRawSessionList(List<dynamic> sessions) {
      for (final group in sessions) {
        if (group is! Map) continue;
        final events = group['events'] as List? ?? const [];
        for (final raw in events) {
          if (raw is! Map) continue;
          final ev = Map<String, dynamic>.from(raw);
          final id = ev['eventId']?.toString() ?? '';
          final title = ev['trackTitle']?.toString() ?? 'Unknown';
          final artist = ev['artistName']?.toString() ?? 'Unknown Artist';
          final album = ev['trackAlbum']?.toString() ?? '';
          if (q.isNotEmpty &&
              !title.toLowerCase().contains(q) &&
              !artist.toLowerCase().contains(q) &&
              !album.toLowerCase().contains(q)) {
            continue;
          }
          final started = DateTime.tryParse(ev['startedAt']?.toString() ?? '')?.toLocal() ??
              DateTime.now();
          final dedupKey = id.isNotEmpty
              ? id
              : '${ev['trackId']}_${started.millisecondsSinceEpoch}';
          if (!seenIds.add(dedupKey)) continue;
          entries.add(
            ReplayHistoryEntry(
              eventId: id.isNotEmpty ? id : dedupKey,
              trackId: ev['trackId']?.toString() ?? '',
              title: title,
              artist: artist,
              album: album,
              coverUrl: ev['coverUrl']?.toString() ?? '',
              listenedMs: (ev['listenedMs'] as num?)?.toInt() ?? 0,
              durationMs: (ev['trackDurationMs'] as num?)?.toInt() ?? 210000,
              startedAt: started,
              dateKey: ev['date']?.toString() ?? _dateKey(started),
            ),
          );
        }
      }
    }

    // 1. Server history if authenticated
    final auth = await _getAuthHeader();
    if (auth != null) {
      try {
        final uri = Uri.parse(
          '$_base/api/me/history${q.isNotEmpty ? '?search=${Uri.encodeComponent(query.trim())}' : ''}',
        );
        final res = await _http
            .get(uri, headers: {'Authorization': auth})
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final d = jsonDecode(res.body);
          if (d is Map && d['sessions'] is List) {
            addRawSessionList(d['sessions'] as List);
          }
        }
      } catch (_) {}
    }

    // 2. Local ListeningHistoryService sessions
    try {
      addRawSessionList(
        ListeningHistoryService.instance.getLocalSessions(query: query.trim()),
      );
    } catch (_) {}

    // 3. Fallback directly to append-only Replay journal if still empty
    if (entries.isEmpty) {
      try {
        final file = File(await journalPath());
        final excl = exclusions();
        await for (final ev in const ReplayJournalReader().readEvents(file)) {
          if (excl.isExcluded(ev)) continue;
          if (q.isNotEmpty &&
              !ev.title.toLowerCase().contains(q) &&
              !ev.artistRaw.toLowerCase().contains(q) &&
              !(ev.albumTitle ?? '').toLowerCase().contains(q)) {
            continue;
          }
          if (!seenIds.add(ev.id)) continue;
          final local = ev.startedAtUtc.toLocal();
          entries.add(
            ReplayHistoryEntry(
              eventId: ev.id,
              trackId: ev.trackId,
              title: ev.title,
              artist: ev.artistRaw,
              album: ev.albumTitle ?? '',
              listenedMs: ev.listenedMs,
              durationMs: ev.durationMs,
              startedAt: local,
              dateKey: _dateKey(local),
            ),
          );
        }
      } catch (_) {}
    }

    entries.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return entries;
  }

  @override
  Future<void> deleteHistoryEntry(String eventId) async {
    try {
      ListeningHistoryService.instance.deleteLocalEvent(eventId);
    } catch (_) {}
    final auth = await _getAuthHeader();
    if (auth == null || eventId.startsWith('local_')) return;
    try {
      await _http
          .delete(
            Uri.parse('$_base/api/me/history/${Uri.encodeComponent(eventId)}'),
            headers: {'Authorization': auth},
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  static String _dateKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}
