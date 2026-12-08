import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import 'artist_service.dart';
import 'innertube_service.dart';
import 'lyrics_service.dart';
import 'secure_storage_service.dart';

/// A horizontal "shelf" on the Listen Now / Browse screens (Apple Music style).
class Shelf {
  const Shelf({required this.id, required this.title, required this.tracks, this.subtitle});
  final String id;
  final String title;
  final String? subtitle;
  final List<Track> tracks;
}

enum ArtworkSize { thumb, medium, large }

class _CacheEntry {
  _CacheEntry(this.value, Duration ttl) : expires = DateTime.now().add(ttl);
  final dynamic value;
  final DateTime expires;
  bool get fresh => DateTime.now().isBefore(expires);
}

class _Resp {
  const _Resp(this.data, this.base);
  final dynamic data;
  final String base;
}

class ApiService {
  /// Live production cloud backend on Heroku
  static const String liveCloudUrl = 'https://zenify-78e257420386.herokuapp.com';
  static const String fallbackHeroku = liveCloudUrl;

  /// Default to live cloud backend so phone works anywhere without USB cable!
  /// Override during local USB debugging with: --dart-define=ZENIFY_API_BASE=http://localhost:3000
  static const String baseUrl =
      String.fromEnvironment('ZENIFY_API_BASE', defaultValue: liveCloudUrl);

  static final http.Client _client = http.Client();
  static String? _authToken;
  static String? get authToken => _authToken;
  static void setAuthToken(String? token) {
    _authToken = token;
  }

  static Map<String, String> get _headers {
    final devId = SecureStorageService.instance.deviceId;
    return {
      'Accept': 'application/json',
      if (_authToken != null && _authToken!.isNotEmpty)
        'Authorization': 'Bearer $_authToken',
      if (devId.trim().length >= 8) 'X-Device-Key': devId.trim(),
    };
  }

  /// Exposes request headers (auth token + persistent device key) for feature services.
  static Map<String, String> get authHeaders => Map<String, String>.from(_headers);

  /// Prioritizes live cloud or configured baseUrl with failover.
  static List<String> get bases {
    if (baseUrl != liveCloudUrl) {
      return [baseUrl, liveCloudUrl];
    }
    return [liveCloudUrl];
  }
  static List<String> get _bases => bases;

  // ---------------------------------------------------------------------------
  // Cache + in-flight de-duplication, so screens feel instant and never
  // fire the same request twice.
  // ---------------------------------------------------------------------------
  static final Map<String, _CacheEntry> _cache = {};
  static final Map<String, Future<dynamic>> _inflight = {};

  static Future<T> _memo<T>(
    String key,
    Duration ttl,
    Future<T> Function() loader, {
    bool Function(T value)? cacheable,
  }) {
    final hit = _cache[key];
    if (hit != null && hit.fresh) return Future<T>.value(hit.value as T);

    final running = _inflight[key];
    if (running != null) return running as Future<T>;

    final future = loader().then((value) {
      if (cacheable?.call(value) ?? true) {
        _cache[key] = _CacheEntry(value, ttl);
        if (_cache.length > 120) _cache.remove(_cache.keys.first);
      }
      return value;
    }).whenComplete(() => _inflight.remove(key));

    _inflight[key] = future;
    return future;
  }

  static void clearCache() => _cache.clear();

  /// GET with automatic failover. Returns null when nothing worked.
  static Future<_Resp?> _getJson(
    String path, {
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    for (final base in _bases) {
      try {
        var uri = Uri.parse('$base$path');
        if (query != null) uri = uri.replace(queryParameters: query);
        final res = await _client.get(uri, headers: _headers).timeout(timeout);
        if (res.statusCode == 200) {
          return _Resp(jsonDecode(utf8.decode(res.bodyBytes)), base);
        }
        // Client errors will not improve on another server.
        if (res.statusCode >= 400 && res.statusCode < 500) return null;
      } catch (e) {
        if (kDebugMode) debugPrint('ApiService GET $base$path failed: $e');
      }
    }
    return null;
  }

  static List<Track> _parseTracks(dynamic data, String base) {
    final raw = data is List ? data : (data is Map ? data['tracks'] : null);
    if (raw is! List) return const [];
    final out = <Track>[];
    for (final item in raw) {
      if (item is Map) {
        try {
          out.add(Track.fromJson(Map<String, dynamic>.from(item), baseUrl: base));
        } catch (_) {}
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // ---------------------------------------------------------------------------
  // Dynamic catalogue loaded from live Cloud API.
  // ---------------------------------------------------------------------------
  static List<Track> featuredTracks = [];

  // ---------------------------------------------------------------------------
  // Streaming + artwork helpers
  // ---------------------------------------------------------------------------

  /// Resolves a playable media ID for [track].
  static String resolveStreamUrl(Track track, {String? base}) {
    return track.id.replaceFirst('yt-', '');
  }

  /// Right-sized artwork: sharp small thumbnails for lists, 1280x720 / 1200x1200 HD for Now Playing.
  static String artworkUrl(Track track, {ArtworkSize size = ArtworkSize.medium}) {
    final url = track.coverUrl;
    if (url.contains('ytimg.com/vi/')) {
      const names = {
        ArtworkSize.thumb: 'hqdefault',
        ArtworkSize.medium: 'sddefault',
        ArtworkSize.large: 'maxresdefault',
      };
      final clean = url.split('?').first;
      return clean.replaceFirst(RegExp(r'/[a-z0-9_]+\.(?:jpg|webp)$', caseSensitive: false), '/${names[size]}.jpg');
    }
    if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
      final px = switch (size) {
        ArtworkSize.thumb => 400,
        ArtworkSize.medium => 800,
        ArtworkSize.large => 1200,
      };
      return upgradeArtworkUrl(url, targetSize: px);
    }
    return url;
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  /// Direct on-device YouTube Music search with failover and offline fallback.
  /// (Strict on-device client-side execution from the user's IP - no backend proxying).
  static Future<List<Track>> search(String query, {String? source}) async {
    final q = query.trim();
    if (q.isEmpty) return featuredTracks;

    // 1. Direct on-device YouTube InnerTube search (from user's device IP)
    try {
      final ytTracks = await InnerTubeService.instance.searchOrThrow(q);
      if (ytTracks.isNotEmpty) return ytTracks;
    } on InnerTubeException catch (e) {
      if (kDebugMode) debugPrint('[ApiService] on-device search notice: $e');
    } catch (e) {
      if (kDebugMode) debugPrint('[ApiService] on-device search notice: $e');
    }

    // 2. Cloud backend catalog fallback (JioSaavn + iTunes + Database)
    try {
      final cloudData = await searchCloud(q);
      if (cloudData != null && cloudData['tracks'] is List) {
        final cloudList = (cloudData['tracks'] as List)
            .whereType<Map>()
            .map((m) => Track.fromJson(Map<String, dynamic>.from(m), baseUrl: liveCloudUrl))
            .where((t) => t.title.isNotEmpty)
            .toList();
        if (cloudList.isNotEmpty) return cloudList;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[ApiService] cloud search fallback error: $e');
    }

    // 3. Local catalogue fallback
    return _localSearch(q);
  }

  /// Global search on backend database & cloud catalog (JioSaavn + iTunes + Postgres).
  static Future<Map<String, dynamic>?> searchCloud(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;
    return _memo('search_cloud_$q', const Duration(minutes: 5), () async {
      final res = await _getJson(
        '/api/search',
        query: {'q': q},
        timeout: const Duration(seconds: 8),
      );
      if (res != null && res.data is Map) {
        return Map<String, dynamic>.from(res.data as Map);
      }
      return null;
    });
  }

  static List<Track> _localSearch(String query) {
    final q = query.toLowerCase();
    return featuredTracks
        .where((t) =>
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q) ||
            t.album.toLowerCase().contains(q))
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Per-User Library API (Auth-scoped to user's JWT token)
  // ---------------------------------------------------------------------------

  /// Fetches the authenticated user's library from backend DB.
  static Future<Map<String, dynamic>?> fetchUserLibrary() async {
    final res = await _getJson('/api/me/library', timeout: const Duration(seconds: 8));
    return res != null && res.data is Map ? Map<String, dynamic>.from(res.data as Map) : null;
  }

  /// Saves an album to the authenticated user's backend library.
  static Future<bool> saveUserAlbum(Map<String, dynamic> albumData) async {
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/me/library/albums');
        final res = await _client.post(
          uri,
          headers: {'Content-Type': 'application/json', ..._headers},
          body: jsonEncode(albumData),
        ).timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) return true;
      } catch (e) {
        if (kDebugMode) debugPrint('[ApiService] saveUserAlbum error: $e');
      }
    }
    return false;
  }

  /// Likes or unlikes a track on the backend database.
  static Future<bool?> toggleTrackLike(String trackId, [Map<String, dynamic>? metadata]) async {
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/tracks/$trackId/like');
        final res = await _client.post(
          uri,
          headers: {'Content-Type': 'application/json', ..._headers},
          body: jsonEncode(metadata ?? {}),
        ).timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = jsonDecode(res.body);
          if (data is Map) return data['liked'] as bool?;
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[ApiService] toggleTrackLike error: $e');
      }
    }
    return null;
  }

  /// Imports a playlist from a YouTube Music, YouTube, or Spotify URL.
  static Future<Map<String, dynamic>?> importPlaylist(String url) async {
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/playlists/import');
        final res = await _client.post(
          uri,
          headers: {'Content-Type': 'application/json', ..._headers},
          body: jsonEncode({'url': url.trim()}),
        ).timeout(const Duration(seconds: 40));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = jsonDecode(res.body);
          if (data is Map) return Map<String, dynamic>.from(data);
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[ApiService] importPlaylist error: $e');
      }
    }
    return null;
  }

  /// Deletes a playlist from the backend.
  static Future<bool> deletePlaylist(String playlistId) async {
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/playlists/$playlistId');
        final res = await _client.delete(uri, headers: _headers).timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) return true;
      } catch (e) {
        if (kDebugMode) debugPrint('[ApiService] deletePlaylist error: $e');
      }
    }
    return false;
  }

  /// Removes an album from the authenticated user's backend library.
  static Future<bool> removeUserAlbum(String title, String artist) async {
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/me/library/albums').replace(
          queryParameters: {'title': title, 'artist': artist},
        );
        final res = await _client.delete(uri, headers: _headers).timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) return true;
      } catch (e) {
        if (kDebugMode) debugPrint('[ApiService] removeUserAlbum error: $e');
      }
    }
    return false;
  }

  /// Batch synchronizes user's albums and artists with backend DB.
  static Future<bool> syncUserLibrary(Map<String, dynamic> payload) async {
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/me/library/sync');
        final res = await _client.post(
          uri,
          headers: {'Content-Type': 'application/json', ..._headers},
          body: jsonEncode(payload),
        ).timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) return true;
      } catch (e) {
        if (kDebugMode) debugPrint('[ApiService] syncUserLibrary error: $e');
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Song Reports & Feedback API
  // ---------------------------------------------------------------------------

  /// Submits a structured track complaint / bug report with up to 5 screenshot files.
  static Future<({bool ok, String? ticketCode, String? error, Map<String, dynamic>? report})>
      submitSongReport({
    required Map<String, dynamic> payload,
    List<({List<int> bytes, String filename})> screenshots = const [],
  }) async {
    if (screenshots.length > 5) {
      return (
        ok: false,
        ticketCode: null,
        error: 'Maximum 5 screenshots allowed per report.',
        report: null,
      );
    }

    String? lastError;
    for (final base in _bases) {
      try {
        final uri = Uri.parse('$base/api/me/reports');
        final req = http.MultipartRequest('POST', uri);
        req.headers.addAll(_headers);
        req.fields['payload'] = jsonEncode(payload);

        for (var i = 0; i < screenshots.length; i++) {
          final shot = screenshots[i];
          req.files.add(
            http.MultipartFile.fromBytes(
              'screenshot_$i',
              shot.bytes,
              filename: shot.filename,
            ),
          );
        }

        final streamed = await req.send().timeout(const Duration(seconds: 30));
        final res = await http.Response.fromStream(streamed);
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));

        if (res.statusCode >= 200 && res.statusCode < 300) {
          final map = decoded is Map ? Map<String, dynamic>.from(decoded) : null;
          final rep = map?['report'] is Map
              ? Map<String, dynamic>.from(map!['report'] as Map)
              : null;
          return (
            ok: true,
            ticketCode: map?['ticketCode']?.toString(),
            error: null,
            report: rep,
          );
        }

        final errMsg = decoded is Map
            ? (decoded['error'] ?? decoded['message'] ?? 'Report failed').toString()
            : 'Report failed (${res.statusCode})';
        lastError = errMsg;
        if (res.statusCode >= 400 && res.statusCode < 500) {
          return (ok: false, ticketCode: null, error: errMsg, report: null);
        }
      } catch (e) {
        lastError = e.toString();
        if (kDebugMode) debugPrint('[ApiService] submitSongReport error: $e');
      }
    }

    return (
      ok: false,
      ticketCode: null,
      error: lastError ?? 'Could not reach Zenify servers. Please try again.',
      report: null,
    );
  }

  /// Fetches reports submitted by this user / persistent device key.
  static Future<List<Map<String, dynamic>>> fetchMySongReports() async {
    final res = await _getJson('/api/me/reports', timeout: const Duration(seconds: 10));
    final data = res?.data;
    if (data is Map && data['reports'] is List) {
      return (data['reports'] as List)
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    }
    return const [];
  }

  // ---------------------------------------------------------------------------
  // Recent searches + suggestions (Apple Music search screen)
  // ---------------------------------------------------------------------------
  static final ValueNotifier<List<String>> recentSearches = ValueNotifier<List<String>>(const []);

  /// Call when the user submits a search (not on every keystroke).
  static void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    final list = recentSearches.value.where((s) => s.toLowerCase() != q.toLowerCase()).toList();
    list.insert(0, q);
    recentSearches.value = list.take(10).toList();
  }

  static void removeRecentSearch(String query) =>
      recentSearches.value = recentSearches.value.where((s) => s != query).toList();

  static void clearRecentSearches() => recentSearches.value = const [];

  /// Instant, offline suggestions: recents first, then catalogue titles/artists.
  static List<String> suggest(String query, {int limit = 6}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return recentSearches.value.take(limit).toList();

    final seen = <String>{};
    final out = <String>[];
    void add(String s) {
      final v = s.trim();
      if (v.isNotEmpty && v.toLowerCase().contains(q) && seen.add(v.toLowerCase())) out.add(v);
    }

    recentSearches.value.forEach(add);
    for (final t in featuredTracks) {
      add(t.title);
      t.artist.split(',').forEach(add);
      add(t.album);
    }
    out.sort((a, b) {
      final ap = a.toLowerCase().startsWith(q) ? 0 : 1;
      final bp = b.toLowerCase().startsWith(q) ? 0 : 1;
      return ap != bp ? ap - bp : a.length - b.length;
    });
    return out.take(limit).toList();
  }

  // ---------------------------------------------------------------------------
  // Browse
  // ---------------------------------------------------------------------------

  /// Live YouTube Music trending / home feed.
  static Future<List<Track>> fetchTrending() async {
    // 1. Direct on-device YouTube InnerTube home feed
    try {
      final homeTracks = await InnerTubeService.instance.getHomeFeed();
      if (homeTracks.isNotEmpty) {
        featuredTracks = homeTracks;
        return homeTracks;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[ApiService] on-device home feed notice: $e');
    }

    // 2. YouTube Charts / Search fallback
    try {
      final chartData = await InnerTubeService.instance.getCharts();
      if (chartData.tracks.isNotEmpty) {
        featuredTracks = chartData.tracks;
        return chartData.tracks;
      }
      final searchTrending =
          await InnerTubeService.instance.search('Top Hits Trending');
      if (searchTrending.isNotEmpty) {
        featuredTracks = searchTrending;
        return searchTrending;
      }
    } catch (_) {}

    // 3. Fallback
    final tracks = await _memo<List<Track>>(
      'trending',
      const Duration(minutes: 10),
      () async {
        final res = await _getJson('/api/search', query: {'q': 'trending'}, timeout: const Duration(seconds: 10));
        final list = res == null ? const <Track>[] : _parseTracks(res.data, res.base);
        if (list.isNotEmpty) {
          featuredTracks = list;
        }
        return list;
      },
      cacheable: (l) => l.isNotEmpty,
    );
    return tracks.isNotEmpty ? tracks : featuredTracks;
  }

  /// "Listen Now" shelves: Top Picks, Trending, then one shelf per language.
  static Future<List<Shelf>> fetchHomeShelves() {
    return _memo<List<Shelf>>('home-shelves', const Duration(minutes: 5), () async {
      final trending = await fetchTrending();
      final featured = featuredTracks;

      final seen = <String>{};
      final pool = [...featured, ...trending].where((t) => seen.add(t.id)).toList();

      final shelves = <Shelf>[
        Shelf(id: 'top-picks', title: 'Top Picks', subtitle: 'Made for you', tracks: featured),
        Shelf(id: 'trending', title: 'Trending Now', subtitle: 'What everyone is playing', tracks: trending),
      ];

      final byLanguage = <String, List<Track>>{};
      for (final t in pool) {
        final lang = t.language.trim().toLowerCase();
        if (lang.isNotEmpty) (byLanguage[lang] ??= []).add(t);
      }
      byLanguage.forEach((lang, tracks) {
        if (tracks.length >= 3) {
          shelves.add(Shelf(id: 'lang-$lang', title: '${_titleCase(lang)} Hits', tracks: tracks));
        }
      });
      return shelves;
    });
  }

  /// Similar songs for Autoplay, built from the seed's lead artist.
  static Future<List<Track>> fetchRelated(Track seed, {int limit = 20}) async {
    final artist = seed.artist.split(',').first.trim();
    final results = await search(artist);
    final extra = results.length < 5 ? await fetchTrending() : <Track>[];
    final seen = <String>{seed.id};
    return [...results, ...extra].where((t) => seen.add(t.id)).take(limit).toList();
  }

  // ---------------------------------------------------------------------------
  // Artist & Discography
  // ---------------------------------------------------------------------------

  /// Fetches rich artist profile, full discography, albums, and listener counts from Zenify backend.
  static Future<Map<String, dynamic>?> getArtist(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return null;
    return _memo('artist_full_$clean', const Duration(hours: 6), () async {
      final res = await _getJson('/api/artists/${Uri.encodeComponent(clean)}', timeout: const Duration(seconds: 5));
      final data = res?.data;
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return null;
    });
  }

  /// Fetches full album tracklist, high-res artwork, and release metadata from Zenify backend.
  static Future<Map<String, dynamic>?> getAlbum(String albumIdOrTitle, {String? artistName}) async {
    final clean = albumIdOrTitle.trim();
    if (clean.isEmpty) return null;
    final query = <String, String>{};
    if (artistName != null && artistName.trim().isNotEmpty) {
      query['artist'] = artistName.trim();
    }
    return _memo('album_full_${clean}_${artistName ?? ''}', const Duration(hours: 6), () async {
      final res = await _getJson(
        '/api/albums/${Uri.encodeComponent(clean)}',
        query: query.isNotEmpty ? query : null,
        timeout: const Duration(seconds: 6),
      );
      final data = res?.data;
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return null;
    });
  }

  /// Fetches rich artist biography extract and Wikipedia article URL from Wikipedia REST API.
  static Future<({String extract, String? url, String? imageUrl})?> fetchWikipediaSummary(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return null;
    return _memo('wiki_bio_$clean', const Duration(hours: 12), () async {
      final slug = clean.replaceAll(' ', '_');
      final candidates = [
        slug,
        '${slug}_(musician)',
        '${slug}_(singer)',
        '${slug}_(composer)',
      ];
      for (final title in candidates) {
        try {
          final uri = Uri.parse('https://en.wikipedia.org/api/rest_v1/page/summary/${Uri.encodeComponent(title)}');
          final res = await _client.get(uri, headers: {
            'User-Agent': 'ZenifyApp/1.0 (contact@zenify.app)',
            'Accept': 'application/json',
          }).timeout(const Duration(seconds: 4));
          if (res.statusCode == 200) {
            final data = jsonDecode(utf8.decode(res.bodyBytes));
            if (data is Map) {
              final extract = (data['extract'] as String?)?.trim() ?? '';
              final pageUrl = (data['content_urls']?['desktop']?['page'] as String?) ??
                  (data['content_urls']?['mobile']?['page'] as String?);
              final imgUrl = (data['thumbnail']?['source'] as String?) ??
                  (data['originalimage']?['source'] as String?);
              if (extract.isNotEmpty) {
                return (extract: extract, url: pageUrl, imageUrl: imgUrl);
              }
            }
          }
        } catch (_) {}
      }
      return null;
    });
  }

  // ---------------------------------------------------------------------------
  // Lyrics
  // ---------------------------------------------------------------------------

  /// Direct backend proxy for raw cloud lyrics resolution.
  static Future<Map<String, dynamic>?> fetchBackendLyrics(
    String trackId,
    Map<String, String> queryParams,
  ) async {
    final res = await _getJson(
      '/api/lyrics/${Uri.encodeComponent(trackId)}',
      query: queryParams,
      timeout: const Duration(seconds: 8),
    );
    final data = res?.data;
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  /// Synced / plain lyrics with multi-provider fallback (Backend -> LRCLIB -> InnerTube).
  static Future<Map<String, dynamic>?> fetchLyrics(Track track) async {
    final res = await LyricsService.instance.fetchLyrics(track);
    if (res == null || res.isEmpty) return null;
    return {
      'lines': res.lines,
      'synced': res.synced,
      'source': res.source,
      if (res.rawLrc != null) 'rawLrc': res.rawLrc,
    };
  }

  /// Fire-and-forget warm-up so the next song's lyrics appear instantly.
  static Future<void> prefetchLyrics(Track track) async {
    try {
      await fetchLyrics(track);
    } catch (_) {}
  }

  /// Call once at app start to pre-fill caches while the splash is visible.
  static void warmUp() {
    unawaited(fetchHomeShelves());
  }

  /// Flushes all memory and persistent caches across all services.
  static Future<void> clearAllCaches() async {
    clearCache();
    ArtistService.clearCache();
    InnerTubeService.instance.clearCache();
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith('lyrics_cache_') || k.startsWith('zenify_search_'));
      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }

  static String _titleCase(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}