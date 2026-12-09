import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/track.dart';
import 'artist_service.dart';
import 'zen_player.dart' show AudioPlayer;

typedef _Cached<T> = ({T value, DateTime until});

/// Resolves short decorative clips for visible Now Playing and artist screens.
class MotionArtworkService {
  MotionArtworkService._();
  static final instance = MotionArtworkService._();

  final _canvas = _CommunityCanvasIndex();
  final _tracks = <String, _Cached<String?>>{};
  final _trackRequests = <String, Future<String?>>{};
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
    if (title.isEmpty || artists.isEmpty || artists == 'unknown artist') return null;
    final key = jsonEncode([track.id, title, artists, album]);
    final now = DateTime.now();
    final cached = _tracks.remove(key);
    if (cached != null && now.isBefore(cached.until)) {
      _tracks[key] = cached;
      return cached.value;
    }

    return _trackRequests.putIfAbsent(key, () async {
      try {
        final hasAlbum = !_unknownAlbums.contains(album);
        final index = hasAlbum
            ? await _canvas.find('t|$title|$artists|$album', 'a|$artists|$album')
            : (track: null, album: null);
        final apple = index.track == null && index.album == null
            ? await ArtistService.instance.fetchAppleMusicAlbumMotionVideo(
                hasAlbum ? track.album : track.title,
                artist: credits.first,
              )
            : null;
        final tidal = index.track == null && index.album == null && apple == null
            ? await _fetchTidalVideoCover(track.title, credits.first)
            : null;
        final url = index.track ?? index.album ?? _appleClip(apple) ?? tidal;
        final lifetime = url == null
            ? const Duration(minutes: 10)
            : const Duration(hours: 4);
        _tracks[key] = (value: url, until: DateTime.now().add(lifetime));
        if (_tracks.length > 200) _tracks.remove(_tracks.keys.first);
        return url;
      } finally {
        _trackRequests.remove(key);
      }
    });
  }

  static const _tidalToken = 'vNVdglQOjFJJGG2U';

  Future<String?> _fetchTidalVideoCover(String title, String artist) async {
    final cleanTitle = _normalize(title);
    final cleanArtist = _normalize(artist);
    if (cleanTitle.isEmpty || cleanArtist.isEmpty) return null;
    try {
      final uri = Uri.https('api.tidal.com', '/v1/search', {
        'query': '${title.trim()} ${artist.trim()}',
        'limit': '5',
        'types': 'TRACKS',
        'countryCode': 'US',
      });
      final res = await http
          .get(uri, headers: const {'X-Tidal-Token': _tidalToken})
          .timeout(const Duration(milliseconds: 2500));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return null;
      final tracks = decoded['tracks'];
      final items = (tracks is Map ? tracks['items'] : decoded['items']);
      if (items is! List) return null;
      for (final item in items) {
        if (item is! Map) continue;
        final itemTitle = _normalize(item['title']?.toString() ?? '');
        if (!itemTitle.contains(cleanTitle) && !cleanTitle.contains(itemTitle)) {
          continue;
        }
        final album = item['album'];
        final uuid = (album is Map ? album['videoCover'] : null)?.toString().trim() ?? '';
        if (uuid.isEmpty || !uuid.contains('-')) continue;
        final parts = uuid.split('-').where((p) => p.isNotEmpty).toList();
        if (parts.length < 4) continue;
        return 'https://resources.tidal.com/videos/${parts.join('/')}/1280x1280.mp4';
      }
    } catch (_) {}
    return null;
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

    final dedicated = _appleClip(
      await ArtistService.instance.fetchAppleMusicArtistMotionVideo(name),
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
