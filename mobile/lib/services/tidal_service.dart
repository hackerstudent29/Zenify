import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/track.dart';
import 'api_service.dart';

class TidalTrackMetadata {
  const TidalTrackMetadata({
    required this.tidalId,
    this.bpm,
    this.key,
    this.keyScale,
    this.isrc,
    this.animatedCoverUrl,
    this.coverUrl,
    this.explicit = false,
    this.copyright,
  });

  final String tidalId;
  final double? bpm;
  final String? key;
  final String? keyScale;
  final String? isrc;
  final String? animatedCoverUrl;
  final String? coverUrl;
  final bool explicit;
  final String? copyright;
}

class TidalSearchBucket {
  const TidalSearchBucket({
    this.songs = const [],
    this.artists = const [],
    this.albums = const [],
    this.playlists = const [],
  });

  final List<Track> songs;
  final List<({String id, String name, String? imageUrl})> artists;
  final List<({String id, String title, String artist, String? coverUrl, String? year})> albums;
  final List<({String id, String title, String description, String? coverUrl})> playlists;

  bool get isEmpty =>
      songs.isEmpty && artists.isEmpty && albums.isEmpty && playlists.isEmpty;
}

/// Client for Zenify's backend TIDAL Developer API proxy (`/api/tidal/*`).
/// Keeps TIDAL Client ID / Secret strictly on the backend.
class TidalService {
  TidalService._();
  static final TidalService instance = TidalService._();

  final Map<String, ({dynamic value, DateTime expires})> _cache = {};
  final Map<String, Future<dynamic>> _inFlight = {};

  T? _getCached<T>(String key) {
    final entry = _cache.remove(key);
    if (entry != null && DateTime.now().isBefore(entry.expires)) {
      _cache[key] = entry;
      return entry.value as T;
    }
    return null;
  }

  void _setCached(String key, dynamic value, Duration ttl) {
    _cache[key] = (value: value, expires: DateTime.now().add(ttl));
    if (_cache.length > 200) {
      _cache.remove(_cache.keys.first);
    }
  }

  Future<Map<String, dynamic>?> _getJson(
    String path,
    Map<String, String> query, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    try {
      final base = Uri.parse(ApiService.baseUrl);
      final uri = base.replace(
        path: '${base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path}/api/tidal$path',
        queryParameters: query,
      );
      final res = await http
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(timeout);
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[TidalService] $path failed: $e');
      }
      return null;
    }
  }

  Future<TidalTrackMetadata?> fetchTrackMetadata(Track track) {
    final title = track.title.trim();
    final artist = track.artist.trim();
    if (title.isEmpty) return Future.value(null);
    final key = 'meta:${title.toLowerCase()}|${artist.toLowerCase()}';
    final cached = _getCached<TidalTrackMetadata?>(key);
    if (cached != null) return Future.value(cached);
    if (_inFlight.containsKey(key)) {
      return _inFlight[key]!.then((v) => v as TidalTrackMetadata?);
    }

    final future = () async {
      final json = await _getJson('/metadata', {
        'title': title,
        if (artist.isNotEmpty) 'artist': artist,
        if (track.album.trim().isNotEmpty) 'album': track.album.trim(),
      });
      final item = json?['item'];
      if (item is! Map) {
        _setCached(key, null, const Duration(minutes: 5));
        return null;
      }
      final meta = TidalTrackMetadata(
        tidalId: item['id']?.toString() ?? '',
        bpm: (item['bpm'] as num?)?.toDouble(),
        key: item['key']?.toString(),
        keyScale: item['keyScale']?.toString(),
        isrc: item['isrc']?.toString(),
        animatedCoverUrl: item['animatedCoverUrl']?.toString(),
        coverUrl: item['coverUrl']?.toString(),
        explicit: item['explicit'] == true,
        copyright: item['copyright']?.toString(),
      );
      _setCached(key, meta, const Duration(hours: 1));
      return meta;
    }();

    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  Future<String?> fetchMotionArtwork({
    required String kind,
    required String title,
    String? artist,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return null;
    final key = 'motion:$kind:${cleanTitle.toLowerCase()}|${(artist ?? '').toLowerCase()}';
    final cached = _getCached<String?>(key);
    if (cached != null) return cached;

    final json = await _getJson('/motion', {
      'kind': kind,
      'title': cleanTitle,
      if (artist != null && artist.trim().isNotEmpty) 'artist': artist.trim(),
    }, timeout: const Duration(seconds: 5));
    final rawUrl = json?['url']?.toString().trim();
    final url = (rawUrl != null && rawUrl.startsWith('https://')) ? rawUrl : null;
    _setCached(key, url, url == null ? const Duration(minutes: 5) : const Duration(hours: 1));
    return url;
  }

  Future<List<Track>> fetchRecommendations(Track seed, {int limit = 12}) {
    final title = seed.title.trim();
    final artist = seed.artist.trim();
    if (title.isEmpty) return Future.value(const []);
    final key = 'rec:${title.toLowerCase()}|${artist.toLowerCase()}';
    final cached = _getCached<List<Track>>(key);
    if (cached != null) return Future.value(cached);
    if (_inFlight.containsKey(key)) {
      return _inFlight[key]!.then((v) => v as List<Track>);
    }

    final future = () async {
      final json = await _getJson('/recommendations', {
        'title': title,
        if (artist.isNotEmpty) 'artist': artist,
        'limit': '$limit',
      }, timeout: const Duration(milliseconds: 2800));
      final rawTracks = json?['tracks'];
      if (rawTracks is! List) return const <Track>[];
      final out = <Track>[];
      for (final r in rawTracks.whereType<Map>()) {
        final tTitle = r['title']?.toString().trim() ?? '';
        final tArtist = r['artist']?.toString().trim() ?? '';
        final tid = r['id']?.toString().trim() ?? '';
        if (tTitle.isEmpty || tArtist.isEmpty || tid.isEmpty) continue;
        out.add(
          Track(
            id: 'tidal_$tid',
            title: tTitle,
            artist: tArtist,
            album: r['album']?.toString().trim() ?? '',
            coverUrl: r['coverUrl']?.toString().trim() ?? '',
            durationSeconds: (r['durationSeconds'] as num?)?.toInt() ?? 0,
            source: 'tidal',
          ),
        );
      }
      _setCached(key, out, const Duration(minutes: 20));
      return out;
    }();

    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  Future<TidalSearchBucket> search(String query) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const TidalSearchBucket());
    final key = 'search:${q.toLowerCase()}';
    final cached = _getCached<TidalSearchBucket>(key);
    if (cached != null) return Future.value(cached);
    if (_inFlight.containsKey(key)) {
      return _inFlight[key]!.then((v) => v as TidalSearchBucket);
    }

    final future = () async {
      final json = await _getJson('/search', {'q': q});
      if (json == null) return const TidalSearchBucket();

      final songs = <Track>[];
      if (json['songs'] is List) {
        for (final r in (json['songs'] as List).whereType<Map>()) {
          final id = r['id']?.toString() ?? '';
          final title = r['title']?.toString().trim() ?? '';
          final artist = r['artist']?.toString().trim() ?? '';
          if (id.isEmpty || title.isEmpty || artist.isEmpty) continue;
          songs.add(
            Track(
              id: 'tidal_$id',
              title: title,
              artist: artist,
              album: r['album']?.toString().trim() ?? '',
              coverUrl: r['coverUrl']?.toString().trim() ?? '',
              durationSeconds: (r['durationSeconds'] as num?)?.toInt() ?? 0,
              source: 'tidal',
            ),
          );
        }
      }

      final artists = <({String id, String name, String? imageUrl})>[];
      if (json['artists'] is List) {
        for (final a in (json['artists'] as List).whereType<Map>()) {
          final id = a['id']?.toString() ?? '';
          final name = a['name']?.toString().trim() ?? '';
          if (id.isEmpty || name.isEmpty) continue;
          artists.add((id: 'tidal_artist_$id', name: name, imageUrl: a['imageUrl']?.toString()));
        }
      }

      final albums = <({String id, String title, String artist, String? coverUrl, String? year})>[];
      if (json['albums'] is List) {
        for (final al in (json['albums'] as List).whereType<Map>()) {
          final id = al['id']?.toString() ?? '';
          final title = al['title']?.toString().trim() ?? '';
          if (id.isEmpty || title.isEmpty) continue;
          albums.add((
            id: 'tidal_album_$id',
            title: title,
            artist: al['artist']?.toString().trim() ?? '',
            coverUrl: al['coverUrl']?.toString(),
            year: al['year']?.toString(),
          ));
        }
      }

      final playlists = <({String id, String title, String description, String? coverUrl})>[];
      if (json['playlists'] is List) {
        for (final pl in (json['playlists'] as List).whereType<Map>()) {
          final id = pl['id']?.toString() ?? '';
          final title = pl['title']?.toString().trim() ?? '';
          if (id.isEmpty || title.isEmpty) continue;
          playlists.add((
            id: 'tidal_pl_$id',
            title: title,
            description: pl['description']?.toString().trim() ?? '',
            coverUrl: pl['coverUrl']?.toString(),
          ));
        }
      }

      final bucket = TidalSearchBucket(
        songs: songs,
        artists: artists,
        albums: albums,
        playlists: playlists,
      );
      _setCached(key, bucket, const Duration(minutes: 10));
      return bucket;
    }();

    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }
}
