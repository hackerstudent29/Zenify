import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';

class DeviceMediaItem {
  const DeviceMediaItem({
    required this.track,
    required this.uri,
    required this.dateAddedSec,
    required this.sizeBytes,
    this.folder = '',
  });

  final Track track;
  final String uri;
  final int dateAddedSec;
  final int sizeBytes;
  final String folder;
}

class DevicePlaylist {
  const DevicePlaylist({
    required this.id,
    required this.name,
    required this.trackIds,
    required this.createdAtMs,
  });

  final String id;
  final String name;
  final List<String> trackIds;
  final int createdAtMs;

  DevicePlaylist copyWith({String? name, List<String>? trackIds}) =>
      DevicePlaylist(
        id: id,
        name: name ?? this.name,
        trackIds: trackIds ?? this.trackIds,
        createdAtMs: createdAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'trackIds': trackIds,
        'createdAtMs': createdAtMs,
      };

  factory DevicePlaylist.fromJson(Map<String, dynamic> json) => DevicePlaylist(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? 'Offline Playlist').toString(),
        trackIds: (json['trackIds'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// Scans local audio and video files stored on the user's phone via Android MediaStore,
/// and manages 100% isolated offline playlists, filters, and smart queues.
class DeviceMediaService extends ChangeNotifier {
  DeviceMediaService._() {
    unawaited(_loadPrefs());
  }
  static final DeviceMediaService instance = DeviceMediaService._();

  static const MethodChannel _appCh = MethodChannel('com.zenify.mobile/app');
  static const MethodChannel _mediaCh = MethodChannel('com.zenify.mobile/local_media');

  static const String _playlistsPrefKey = 'zen_device_playlists_v1';
  static const String _favoritesPrefKey = 'zen_device_favorites_v1';
  static const String _minDurationPrefKey = 'zen_device_min_duration_sec';

  List<DeviceMediaItem> _songs = const [];
  List<DeviceMediaItem> _videos = const [];
  List<DevicePlaylist> _playlists = const [];
  List<String> _favoriteIds = const [];
  int _minDurationSec = 0; // 0 = off, 10, 30, 60
  bool _loading = false;
  bool _hasPermission = false;
  bool _hasAudioPermission = false;
  bool _hasVideoPermission = false;
  bool _permissionChecked = false;
  String? _error;

  List<DeviceMediaItem> get songs => _songs;
  List<DeviceMediaItem> get videos => _videos;
  List<DevicePlaylist> get playlists => _playlists;
  List<String> get favoriteIds => _favoriteIds;
  bool isFavorite(String trackId) => _favoriteIds.contains(trackId);
  List<Track> get favoriteTracks {
    final byId = <String, Track>{
      for (final s in _songs) s.track.id: s.track,
      for (final v in _videos) v.track.id: v.track,
    };
    return [
      for (final id in _favoriteIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }
  int get favoriteCount => favoriteTracks.length;
  DeviceMediaItem? findItemById(String trackId) {
    for (final s in _songs) {
      if (s.track.id == trackId) return s;
    }
    for (final v in _videos) {
      if (v.track.id == trackId) return v;
    }
    return null;
  }
  int get minDurationSec => _minDurationSec;
  bool get loading => _loading;
  bool get hasPermission => _hasPermission;
  bool get hasAudioPermission => _hasAudioPermission;
  bool get hasVideoPermission => _hasVideoPermission;
  bool get permissionChecked => _permissionChecked;
  String? get error => _error;

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _minDurationSec = prefs.getInt(_minDurationPrefKey) ?? 0;
      final rawPl = prefs.getString(_playlistsPrefKey);
      if (rawPl != null && rawPl.isNotEmpty) {
        final decoded = jsonDecode(rawPl);
        if (decoded is List) {
          _playlists = decoded
              .whereType<Map>()
              .map((m) => DevicePlaylist.fromJson(Map<String, dynamic>.from(m)))
              .where((p) => p.id.isNotEmpty)
              .toList();
        }
      }
      final rawFavs = prefs.getStringList(_favoritesPrefKey);
      if (rawFavs != null) {
        _favoriteIds = rawFavs.where((id) => id.isNotEmpty).toList();
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favoritesPrefKey, _favoriteIds);
    } catch (_) {}
  }

  Future<void> toggleFavorite(String trackId) async {
    if (trackId.isEmpty) return;
    if (_favoriteIds.contains(trackId)) {
      _favoriteIds = _favoriteIds.where((id) => id != trackId).toList();
    } else {
      _favoriteIds = [trackId, ..._favoriteIds];
    }
    notifyListeners();
    await _saveFavorites();
  }

  Future<void> _savePlaylists() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _playlistsPrefKey,
        jsonEncode(_playlists.map((p) => p.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> setMinDurationSec(int sec) async {
    if (_minDurationSec == sec) return;
    _minDurationSec = sec;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_minDurationPrefKey, sec);
    } catch (_) {}
  }

  Future<bool> checkPermission() async {
    if (!Platform.isAndroid) {
      _hasPermission = false;
      _hasAudioPermission = false;
      _hasVideoPermission = false;
      _permissionChecked = true;
      notifyListeners();
      return false;
    }
    try {
      final detail = await _appCh.invokeMapMethod<String, dynamic>(
        'getMediaPermissionDetail',
      );
      if (detail != null) {
        _hasAudioPermission = detail['audio'] == true;
        _hasVideoPermission = detail['video'] == true;
        _hasPermission = _hasAudioPermission || _hasVideoPermission;
      } else {
        final ok =
            await _appCh.invokeMethod<bool>('hasMediaStoragePermission') ??
            false;
        _hasAudioPermission = ok;
        _hasVideoPermission = ok;
        _hasPermission = ok;
      }
      _permissionChecked = true;
      notifyListeners();
      return _hasPermission;
    } catch (_) {
      _permissionChecked = true;
      notifyListeners();
      return false;
    }
  }

  Future<void> openAppSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _appCh.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }

  Future<bool> requestPermissionAndScan({bool force = false}) async {
    if (!Platform.isAndroid) {
      _permissionChecked = true;
      _hasPermission = false;
      _error = 'Local device scanning is available on Android.';
      notifyListeners();
      return false;
    }
    try {
      final granted =
          await _appCh.invokeMethod<bool>('requestMediaStoragePermission') ??
          false;
      await checkPermission();
      if (!granted && !_hasPermission) {
        _error =
            'Audio and video storage permissions are required to read local songs and videos from your device.';
        notifyListeners();
        return false;
      }
      await scan(force: force);
      return true;
    } catch (e) {
      _error = 'Could not request media permission: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> scan({bool force = false}) async {
    if (_loading) return;
    if (!force && (_songs.isNotEmpty || _videos.isNotEmpty)) return;
    if (!Platform.isAndroid) return;

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final ok = await checkPermission();
      if (!ok) {
        _loading = false;
        notifyListeners();
        return;
      }

      final results = await Future.wait([
        _hasAudioPermission
            ? _mediaCh.invokeListMethod<dynamic>('scanAudio')
            : Future<List<dynamic>?>.value(const []),
        _hasVideoPermission
            ? _mediaCh.invokeListMethod<dynamic>('scanVideos')
            : Future<List<dynamic>?>.value(const []),
      ]);

      final rawSongs = results[0] ?? const [];
      final rawVideos = results[1] ?? const [];

      _songs = rawSongs
          .map((e) => _parseItem(e, isVideo: false))
          .whereType<DeviceMediaItem>()
          .toList();
      _videos = rawVideos
          .map((e) => _parseItem(e, isVideo: true))
          .whereType<DeviceMediaItem>()
          .toList();

      _syncPlaylistsWithAvailableMedia();
    } catch (e) {
      _error = 'Failed to scan device media: $e';
      if (kDebugMode) debugPrint('[DeviceMediaService] scan error: $e');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void _syncPlaylistsWithAvailableMedia() {
    final availableIds = <String>{
      for (final s in _songs) s.track.id,
      for (final v in _videos) v.track.id,
    };
    if (_favoriteIds.isNotEmpty) {
      final keptFavs = _favoriteIds.where(availableIds.contains).toList();
      if (keptFavs.length != _favoriteIds.length) {
        _favoriteIds = keptFavs;
        unawaited(_saveFavorites());
      }
    }
    if (_playlists.isEmpty) return;
    var changed = false;
    final synced = <DevicePlaylist>[];
    for (final pl in _playlists) {
      final kept = pl.trackIds.where(availableIds.contains).toList();
      if (kept.length != pl.trackIds.length) {
        changed = true;
        synced.add(pl.copyWith(trackIds: kept));
      } else {
        synced.add(pl);
      }
    }
    if (changed) {
      _playlists = synced;
      unawaited(_savePlaylists());
    }
  }

  List<Track> resolvePlaylistTracks(DevicePlaylist playlist) {
    final byId = <String, Track>{
      for (final s in _songs) s.track.id: s.track,
      for (final v in _videos) v.track.id: v.track,
    };
    return [
      for (final id in playlist.trackIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  Future<DevicePlaylist> createPlaylist(String name, List<String> trackIds) async {
    final clean = name.trim().isEmpty ? 'Offline Playlist' : name.trim();
    final pl = DevicePlaylist(
      id: 'dev_pl_${DateTime.now().millisecondsSinceEpoch}',
      name: clean,
      trackIds: trackIds.toSet().toList(),
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _playlists = [pl, ..._playlists];
    notifyListeners();
    await _savePlaylists();
    return pl;
  }

  Future<void> deletePlaylist(String playlistId) async {
    _playlists = _playlists.where((p) => p.id != playlistId).toList();
    notifyListeners();
    await _savePlaylists();
  }

  Future<void> addTrackToPlaylist(String playlistId, String trackId) async {
    _playlists = _playlists.map((p) {
      if (p.id != playlistId || p.trackIds.contains(trackId)) return p;
      return p.copyWith(trackIds: [...p.trackIds, trackId]);
    }).toList();
    notifyListeners();
    await _savePlaylists();
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      return p.copyWith(
        trackIds: p.trackIds.where((id) => id != trackId).toList(),
      );
    }).toList();
    notifyListeners();
    await _savePlaylists();
  }

  /// Builds a 100% offline Smart Queue using strictly the available device media
  /// (separated by audio vs video, and respecting [minDurationSec]).
  List<Track> buildSmartQueue(Track seed, {required bool isVideo}) {
    final pool = (isVideo ? _videos : _songs)
        .where((i) => i.track.durationSeconds >= _minDurationSec)
        .map((i) => i.track)
        .where((t) => t.id != seed.id)
        .toList();
    if (pool.isEmpty) return [seed];

    final seedArtist = seed.artist.trim().toLowerCase();
    final seedAlbum = seed.album.trim().toLowerCase();
    final rng = math.Random();

    final scored = <(Track, double)>[];
    for (final t in pool) {
      var score = rng.nextDouble() * 1.5;
      final ta = t.artist.trim().toLowerCase();
      final tb = t.album.trim().toLowerCase();
      if (seedArtist.isNotEmpty &&
          seedArtist != 'unknown artist' &&
          ta == seedArtist) {
        score += 4.0;
      }
      if (seedAlbum.isNotEmpty &&
          seedAlbum != 'device music' &&
          seedAlbum != 'device video' &&
          tb == seedAlbum) {
        score += 3.0;
      }
      final durDiff = (t.durationSeconds - seed.durationSeconds).abs();
      if (durDiff <= 45) score += 1.2;
      scored.add((t, score));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [seed, ...scored.map((e) => e.$1)];
  }

  static DeviceMediaItem? _parseItem(dynamic raw, {required bool isVideo}) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final id = (m['id'] ?? '').toString().trim();
    final uri = (m['uri'] ?? '').toString().trim();
    if (id.isEmpty || uri.isEmpty) return null;

    final title =
        (m['title'] ?? (isVideo ? 'Device Video' : 'Unknown Track')).toString();
    final artist =
        (m['artist'] ?? (isVideo ? 'Device Video' : 'Unknown Artist'))
            .toString();
    final album =
        (m['album'] ?? (isVideo ? 'Device Video' : 'Device Music')).toString();
    final folder = (m['folder'] ?? album).toString();
    final durationMs = (m['durationMs'] as num?)?.toInt() ?? 0;
    final dateAdded = (m['dateAdded'] as num?)?.toInt() ?? 0;
    final sizeBytes = (m['sizeBytes'] as num?)?.toInt() ?? 0;
    final rawArtPath = (m['artPath'] ?? '').toString().trim();
    final artPath = (rawArtPath.isNotEmpty &&
            !rawArtPath.startsWith('file://') &&
            !rawArtPath.startsWith('content://') &&
            !rawArtPath.startsWith('http'))
        ? 'file://$rawArtPath'
        : rawArtPath;

    final track = Track(
      id: isVideo ? 'device_video_$id' : 'device_audio_$id',
      title: title,
      artist: artist,
      album: album,
      coverUrl: artPath,
      streamUrl: uri,
      durationSeconds: (durationMs / 1000).round().clamp(1, 86400),
      hasLyrics: false,
      source: 'local',
      isVideo: isVideo,
    );

    return DeviceMediaItem(
      track: track,
      uri: uri,
      dateAddedSec: dateAdded,
      sizeBytes: sizeBytes,
      folder: folder,
    );
  }
}
