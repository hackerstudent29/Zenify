import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/track.dart';
import 'artist_service.dart';
import 'tidal_service.dart';
import 'zen_player.dart' show AudioPlayer;

typedef _Cached<T> = ({T value, DateTime until});

/// Resolves short decorative clips for visible Now Playing and artist screens.
class MotionArtworkService {
  MotionArtworkService._();
  static final instance = MotionArtworkService._();

  final _canvas = _CommunityCanvasIndex();
  final _tracks = <String, _Cached<String?>>{};
  final _trackRequests = <String, Future<String?>>{};
  static const _tidalEndpoint = String.fromEnvironment('ZENIFY_TIDAL_MOTION_URL');
  static final _artistSeparators = RegExp(
    r"\s*,\s*|\s*&\s*|\s+×\s+|\s+x\s+|\b(?:feat|ft|featuring|with|con)\b",
    caseSensitive: false,
  );
  static final _apostrophes = RegExp(r"[’'`´]");
  static final _nonWords = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
  static const _unknownAlbums = {
    '',
    'single',
    'ep',
    'unknown album',
    'youtube',
    'youtube music',
    'youtube music video',
    'youtube music charts',
    'youtube shorts',
    'apple music charts',
  };

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(_apostrophes, '')
      .replaceAll(_nonWords, ' ')
      .trim();

  static List<String> _credits(Track track) {
    final seen = <String>{};
    final source = track.artists.isEmpty
        ? <String>[track.artist]
        : track.artists.map((artist) => artist.name);
    return [
      for (final group in source)
        for (final name in group.split(_artistSeparators))
          if (_normalize(name).isNotEmpty && seen.add(_normalize(name)))
            name.trim(),
    ];
  }

  static bool _eligible(Track track) =>
      track.id.isNotEmpty &&
      !track.isVideo &&
      !track.isLocal &&
      !track.id.startsWith('device_');

  Future<String?> resolveTrack(Track track) async {
    if (!_eligible(track) || await AudioPlayer.isMeteredConnection()) {
      return null;
    }

    final credits = _credits(track);
    final title = _normalize(track.title);
    final album = _normalize(track.album);
    final artists = _normalize(credits.join(' '));
    if (title.isEmpty || artists.isEmpty || artists == 'unknown artist') {
      return null;
    }
    final primaryArtist = track.artists.isNotEmpty &&
            track.artists.first.name.trim().isNotEmpty
        ? track.artists.first.name.trim()
        : credits.first;
    final key = jsonEncode(['track', track.id, title, artists, album]);
    return _cachedResolve(key, () async {
      final hasAlbum = !_unknownAlbums.contains(album);
      // 1. Check Apple Music first, then fall back to TIDAL / community canvas.
      final appleUrl = _appleClip(
        await ArtistService.instance.fetchAppleMusicAlbumMotionVideo(
          hasAlbum ? track.album : track.title,
          artist: primaryArtist,
        ),
      );
      if (appleUrl != null) return appleUrl;

      final tidalFallback =
          await TidalService.instance.fetchMotionArtwork(
            kind: 'track',
            title: track.title,
            artist: primaryArtist,
          ) ??
          await _tidalClip({
            'kind': 'track',
            'title': track.title,
            'artist': primaryArtist,
            if (hasAlbum) 'album': track.album,
            if (track.durationSeconds > 0) 'duration': '${track.durationSeconds}',
          });
      if (tidalFallback != null) return tidalFallback;

      final indexed = hasAlbum
          ? await _canvas.find('t|$title|$artists|$album', 'a|$artists|$album')
          : (track: null, album: null);
      return indexed.track ?? indexed.album;
    });
  }

  Future<String?> resolveRelease(
    String title,
    String artist, {
    bool isSingle = false,
  }) async {
    if (title.trim().isEmpty || artist.trim().isEmpty ||
        await AudioPlayer.isMeteredConnection()) return null;
    final key = jsonEncode(['release', _normalize(title), _normalize(artist), isSingle]);
    return _cachedResolve(key, () async =>
        _appleClip(ArtistService.getCachedAlbumMotionVideo(title, artist: artist)) ??
        _appleClip(await ArtistService.instance.fetchAppleMusicAlbumMotionVideo(title, artist: artist)) ??
        await TidalService.instance.fetchMotionArtwork(
          kind: 'release',
          title: title,
          artist: artist,
        ) ??
        await _tidalClip({
          'kind': 'release',
          'title': title,
          'artist': artist,
          'single': '$isSingle',
        }));
  }

  Future<String?> _cachedResolve(String key, Future<String?> Function() lookup) {
    final cached = _tracks.remove(key);
    if (cached != null && DateTime.now().isBefore(cached.until)) {
      _tracks[key] = cached;
      return Future.value(cached.value);
    }
    return _trackRequests.putIfAbsent(key, () async {
      try {
        final url = await lookup();
        final lifetime = url == null
            ? const Duration(minutes: 5)
            : const Duration(hours: 1);
        _tracks[key] = (value: url, until: DateTime.now().add(lifetime));
        if (_tracks.length > 200) _tracks.remove(_tracks.keys.first);
        return url;
      } catch (_) {
        return null;
      } finally {
        _trackRequests.remove(key);
      }
    });
  }

  Future<String?> _tidalClip(Map<String, String> query) async {
    final endpoint = Uri.tryParse(_tidalEndpoint);
    if (endpoint == null || !endpoint.isScheme('https') ||
        endpoint.host.isEmpty || endpoint.userInfo.isNotEmpty) return null;
    try {
      final response = await http.get(endpoint.replace(queryParameters: {
        ...endpoint.queryParameters,
        ...query,
      }), headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 || response.bodyBytes.length > 8192) return null;
      final decoded = jsonDecode(response.body);
      final value = decoded is Map ? decoded['url'] : null;
      final url = value is String ? Uri.tryParse(value) : null;
      return url != null && url.isScheme('https') &&
              url.host == 'resources.tidal.com' && url.userInfo.isEmpty && url.port == 443
          ? url.toString()
          : null;
    } catch (_) {
      return null;
    }
  }

  List<Track> artistSeeds(String artist, Iterable<Track> tracks) {
    final identity = _normalize(artist);
    final seen = <String>{};
    if (identity.isEmpty) return const [];
    return tracks.where((track) {
      if (!_eligible(track)) return false;
      final credits = _credits(track);
      return credits.isNotEmpty &&
          (_normalize(credits.first) == identity ||
              _normalize(credits.join(' ')) == identity) &&
          seen.add(track.id);
    }).take(4).toList(growable: false);
  }

  Future<String?> resolveArtist(
    String name,
    List<Track> seeds, {
    required bool Function() isActive,
  }) async {
    if (await AudioPlayer.isMeteredConnection() || !isActive()) return null;

    final dedicated = await _cachedResolve(
      jsonEncode(['artist', name.trim()]),
      () async =>
          _appleClip(await ArtistService.instance.fetchAppleMusicArtistMotionVideo(name)) ??
          await TidalService.instance.fetchMotionArtwork(
            kind: 'artist',
            title: name,
          ) ??
          await _tidalClip({'kind': 'artist', 'artist': name}),
    );
    if (!isActive()) return null;
    if (dedicated != null) return dedicated;

    for (final seed in seeds) {
      if (!isActive()) return null;
      final url = await resolveTrack(seed);
      if (url != null) return isActive() ? url : null;
    }
    return null;
  }

  static String? _appleClip(String? value) {
    final uri = value == null ? null : Uri.tryParse(value);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host == 'mvod.itunes.apple.com' &&
            uri.userInfo.isEmpty &&
            uri.port == 443 &&
            uri.path.endsWith('.m3u8')
        ? uri.toString()
        : null;
  }
}

class _CommunityCanvasIndex {
  static const _root = 'https://raw.githubusercontent.com/'
      'LUC4N3X/Levyra-deepsound/canvas-data/catalog/index/v2';
  static const _maxShardBytes = 192 * 1024;
  static final _digestPattern = RegExp(r'^[0-9a-f]{64}$');
  static final _lookupHashPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');

  final _client = http.Client();
  _Cached<_CanvasManifest?>? _manifest;
  Future<_CanvasManifest?>? _manifestRequest;
  final _shards = <String, _Cached<Map<String, String>>>{};
  final _shardRequests = <String, Future<Map<String, String>>>{};

  Future<({String? track, String? album})> find(
    String trackKey,
    String albumKey,
  ) async {
    final manifest = await _loadManifest();
    if (manifest == null) return (track: null, album: null);

    Future<String?> lookup(String key, String scope) async {
      final digest = sha256.convert(utf8.encode(key));
      final prefix = digest.toString().substring(0, manifest.prefixLength);
      if (!manifest.hasShard(prefix)) return null;
      final hash = base64UrlEncode(digest.bytes).replaceAll('=', '');
      final rows = await _loadShard(manifest, prefix);
      return rows['$scope:$hash'];
    }

    final matches = await Future.wait([
      lookup(trackKey, 't'),
      lookup(albumKey, 'a'),
    ]);
    return (track: matches[0], album: matches[1]);
  }

  Future<_CanvasManifest?> _loadManifest() {
    final cached = _manifest;
    if (cached != null && DateTime.now().isBefore(cached.until)) {
      return Future.value(cached.value);
    }
    return _manifestRequest ??= _fetchManifest().whenComplete(
      () => _manifestRequest = null,
    );
  }

  Future<_CanvasManifest?> _fetchManifest() async {
    final payload = await _readJson('$_root/manifest.json', 256 * 1024);
    _CanvasManifest? manifest;
    final digest = payload?['contentDigest'];
    final prefix = payload?['prefixChars'];
    final bitmap = payload?['shardBitmap'];
    final largest = payload?['largestShardBytes'];
    if (payload?['version'] == 2 &&
        payload?['hash'] == 'sha256' &&
        payload?['hashEncoding'] == 'base64url' &&
        digest is String &&
        _digestPattern.hasMatch(digest) &&
        prefix is int &&
        prefix >= 2 &&
        prefix <= 5 &&
        largest is int &&
        largest > 0 &&
        largest <= _maxShardBytes &&
        bitmap is String) {
      final directory = 'g${digest.substring(0, 16)}/p$prefix';
      try {
        final bits = base64Decode(bitmap);
        if (payload?['shardDirectory'] == directory &&
            bits.length == (1 << (4 * prefix)) ~/ 8) {
          manifest = _CanvasManifest(directory, prefix, bits);
        }
      } on FormatException {
        // Try again after the short manifest backoff.
      }
    }
    final ttl = manifest == null
        ? const Duration(minutes: 3)
        : const Duration(hours: 6);
    _manifest = (value: manifest, until: DateTime.now().add(ttl));
    return manifest;
  }

  Future<Map<String, String>> _loadShard(_CanvasManifest manifest, String prefix) {
    final key = '${manifest.directory}/shards/$prefix.json';
    final hit = _shards.remove(key);
    if (hit != null && DateTime.now().isBefore(hit.until)) {
      _shards[key] = hit;
      return Future.value(hit.value);
    }
    return _shardRequests.putIfAbsent(key, () async {
      try {
        final payload = await _readJson('$_root/$key', _maxShardBytes);
        final items = payload?['items'];
        if (payload?['version'] != 2 || items is! List) return const {};
        final rows = <String, String>{};
        for (final item in items.whereType<Map>()) {
          final scope = item['s'];
          final hash = item['h'];
          final value = item['u'];
          if ((scope != 't' && scope != 'a') ||
              hash is! String ||
              !_lookupHashPattern.hasMatch(hash) ||
              value is! String) continue;
          final uri = Uri.tryParse(value);
          if (uri == null ||
              uri.scheme != 'https' ||
              uri.host != 'canvaz.scdn.co' ||
              uri.userInfo.isNotEmpty ||
              uri.port != 443 ||
              !uri.path.startsWith('/upload/') ||
              !uri.path.endsWith('.mp4')) continue;
          rows.putIfAbsent('$scope:$hash', () => uri.toString());
        }
        _shards[key] = (
          value: rows,
          until: DateTime.now().add(const Duration(hours: 6)),
        );
        if (_shards.length > 16) _shards.remove(_shards.keys.first);
        return rows;
      } finally {
        _shardRequests.remove(key);
      }
    });
  }

  Future<Map<String, dynamic>?> _readJson(String url, int limit) async {
    const budget = Duration(seconds: 3);
    final elapsed = Stopwatch()..start();
    try {
      final request = http.Request('GET', Uri.parse(url))
        ..followRedirects = false
        ..headers['Accept'] = 'application/json';
      final response = await _client.send(request).timeout(budget);
      if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
        await response.stream.listen((_) {}).cancel();
        return null;
      }
      var read = 0;
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(budget)) {
        read += chunk.length;
        if (read > limit || elapsed.elapsed > budget) return null;
        bytes.addAll(chunk);
      }
      final body = jsonDecode(utf8.decode(bytes));
      return body is Map<String, dynamic> ? body : null;
    } on TimeoutException {
      return null;
    } on http.ClientException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

class _CanvasManifest {
  const _CanvasManifest(this.directory, this.prefixLength, this.bitmap);
  final String directory;
  final int prefixLength;
  final List<int> bitmap;

  bool hasShard(String prefix) {
    final index = int.parse(prefix, radix: 16);
    return (bitmap[index ~/ 8] & (1 << (index % 8))) != 0;
  }
}
