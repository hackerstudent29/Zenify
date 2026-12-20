import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import '../models/artist_ref.dart';

class DeviceMediaItem {
  const DeviceMediaItem({
    required this.track,
    required this.uri,
    required this.dateAddedSec,
    required this.sizeBytes,
    this.folder = '',
    this.albumId = '',
    this.trackNumber = 0,
  });

  final Track track;
  final String uri;
  final int dateAddedSec;
  final int sizeBytes;
  final String folder;
  final String albumId;
  final int trackNumber;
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

/// A collection assembled solely from the device's own media tags.
class DeviceCollection {
  const DeviceCollection(this.key, this.name, this.items, {this.subtitle = ''});
  final String key, name, subtitle;
  final List<DeviceMediaItem> items;
  int get songCount => items.where((i) => !i.track.isVideo).length;
  int get videoCount => items.length - songCount;
  List<Track> get tracks => items.map((i) => i.track).toList(growable: false);
  DeviceMediaItem? get artworkItem => items.where((i) => i.track.coverUrl.isNotEmpty).firstOrNull ?? items.firstOrNull;
}

/// Scans local audio and video files stored on the user's phone via Android MediaStore,
/// and manages 100% isolated offline playlists, filters, and smart queues.
class DeviceMediaService extends ChangeNotifier {
  DeviceMediaService._() {
    _prefsReady = _loadPrefs();
  }
  late final Future<void> _prefsReady;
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
  Map<String, DeviceMediaItem> _byId = {};
  List<DeviceCollection> _artists = const [], _albums = const [], _folders = const [];
  Map<String, String> _searchKeys = {};
  final Map<String, int> _plays = {}, _lastPlayed = {};
  final Map<String, Future<String>> _thumbnailJobs = {};
  final Map<String, String> _resolvedThumbnails = {};
  int _activeThumbWorkers = 0;
  final List<Completer<void>> _thumbWaiters = [];
  List<DeviceCollection> get artists => _artists;
  List<DeviceCollection> get albums => _albums;
  List<DeviceCollection> get folders => _folders;
  List<DeviceMediaItem> get items => _byId.values.toList(growable: false);
  List<Track> get favoriteTracks => [for (final id in _favoriteIds) if (_byId.containsKey(id)) _byId[id]!.track];
  int get favoriteCount => favoriteTracks.length;
  DeviceMediaItem? findItemById(String trackId) => _byId[trackId];
  static String keyOf(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  static List<String> artistNames(Track t) {
    final raw = t.artist.trim();
    if (['', '<unknown>', 'unknown artist', 'device video', 'various artists'].contains(keyOf(raw))) return const [];
    final seen = <String>{};
    return ArtistRef.splitFromName(raw).map((a) => a.name.trim()).where((n) => n.isNotEmpty && keyOf(n) != 'unknown artist' && seen.add(keyOf(n))).toList();
  }
  static bool hasAlbum(Track t) => !t.isVideo && !['', '<unknown>', 'unknown album', 'device music', 'device video'].contains(keyOf(t.album));
  String albumKey(DeviceMediaItem i) => i.albumId.isNotEmpty && i.albumId != '0'
      ? 'album:${i.albumId}' : 'album:${keyOf(i.track.album)}|${keyOf(i.track.artist)}';
  DeviceCollection? albumFor(Track t) {
    final item = _byId[t.id];
    if (item == null || !hasAlbum(t)) return null;
    final key = albumKey(item);
    return _albums.where((a) => a.key == key).firstOrNull;
  }
  List<DeviceCollection> artistsFor(Track t) {
    final keys = artistNames(t).map((n) => 'artist:${keyOf(n)}').toSet();
    return _artists.where((a) => keys.contains(a.key)).toList();
  }
  List<DeviceCollection> albumsFor(DeviceCollection artist) {
    final keys = artist.items.where((i) => hasAlbum(i.track)).map(albumKey).toSet();
    return _albums.where((a) => keys.contains(a.key)).toList();
  }
  void _index() {
    _byId = {for (final i in [..._songs, ..._videos]) i.track.id: i};
    _searchKeys = {for (final i in _byId.values) i.track.id: keyOf('${i.track.title} ${i.track.artist} ${i.track.album} ${i.folder}')};
    final names = <String, String>{}, subtitles = <String, String>{};
    final groups = <String, List<DeviceMediaItem>>{};
    void add(String k, String n, DeviceMediaItem i, [String sub = '']) {
      names.putIfAbsent(k, () => n); subtitles.putIfAbsent(k, () => sub);
      groups.putIfAbsent(k, () => []).add(i);
    }
    for (final i in _byId.values) {
      for (final n in artistNames(i.track)) { add('artist:${keyOf(n)}', n, i); }
      if (hasAlbum(i.track)) add(albumKey(i), i.track.album, i, i.track.artist);
      if (i.folder.trim().isNotEmpty) add('folder:${i.folder}', i.folder, i);
    }
    List<DeviceCollection> collect(String prefix) {
      final result = <DeviceCollection>[];
      for (final entry in groups.entries.where((e) => e.key.startsWith(prefix))) {
        final list = entry.value;
        if (prefix == 'album:') list.sort((a,b) {
          final x = a.trackNumber > 0 ? a.trackNumber : 999999;
          final y = b.trackNumber > 0 ? b.trackNumber : 999999;
          final order = x.compareTo(y);
          return order != 0 ? order : keyOf(a.track.title).compareTo(keyOf(b.track.title));
        });
        result.add(DeviceCollection(entry.key, names[entry.key]!, List.unmodifiable(list), subtitle: subtitles[entry.key]!));
      }
      result.sort((a,b) => keyOf(a.name).compareTo(keyOf(b.name)));
      return List.unmodifiable(result);
    }
    _artists = collect('artist:'); _albums = collect('album:'); _folders = collect('folder:');
  }
  bool matches(DeviceMediaItem i, String q) => (_searchKeys[i.track.id] ?? '').contains(keyOf(q));
  List<DeviceMediaItem> get eligibleSongs => _songs.where((i) => i.track.durationSeconds >= _minDurationSec).toList();
  List<DeviceMediaItem> get recentItems => items..sort((a,b) => b.dateAddedSec.compareTo(a.dateAddedSec));
  List<DeviceMediaItem> get recentlyPlayed => items.where((i) => _lastPlayed.containsKey(i.track.id)).toList()..sort((a,b) => _lastPlayed[b.track.id]!.compareTo(_lastPlayed[a.track.id]!));
  int playCount(String id) => _plays[id] ?? 0;
  List<DeviceMediaItem> get onRepeat => eligibleSongs.where((i) => playCount(i.track.id) > 0).toList()..sort((a,b) => playCount(b.track.id).compareTo(playCount(a.track.id)));
  List<DeviceMediaItem> get rediscover => eligibleSongs..sort((a,b) => (_lastPlayed[a.track.id] ?? 0).compareTo(_lastPlayed[b.track.id] ?? 0));
  List<DeviceMediaItem> get personalMix {
    final list = eligibleSongs;
    final rng = math.Random(DateTime.now().year * 1000 + DateTime.now().month * 40 + DateTime.now().day);
    list.shuffle(rng);
    return list;
  }
  Future<void> recordLocalPlay(Track track) async {
    if (!track.isLocal) return;
    await _prefsReady;
    _plays[track.id] = playCount(track.id) + 1;
    _lastPlayed[track.id] = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('zen_device_history_v1', jsonEncode({'plays': _plays, 'last': _lastPlayed}));
    } catch (_) {}
  }
  Future<String> thumbnail(DeviceMediaItem item) {
    if (item.track.coverUrl.startsWith('file://')) return Future.value(item.track.coverUrl);
    final cached = _resolvedThumbnails[item.track.id];
    if (cached != null && cached.startsWith('file://')) return Future.value(cached);
    return _thumbnailJobs.putIfAbsent(item.track.id, () async {
      while (_activeThumbWorkers >= 4) {
        final w = Completer<void>();
        _thumbWaiters.add(w);
        await w.future;
      }
      _activeThumbWorkers++;
      try {
        final path = await _mediaCh.invokeMethod<String>('thumbnail', {'uri': item.uri, 'video': item.track.isVideo});
        final uri = (path == null || path.isEmpty) ? '' : Uri.file(path).toString();
        if (uri.startsWith('file://')) {
          _resolvedThumbnails[item.track.id] = uri;
        } else {
          _thumbnailJobs.remove(item.track.id);
        }
        return uri;
      } catch (_) {
        _thumbnailJobs.remove(item.track.id);
        return '';
      } finally {
        _activeThumbWorkers--;
        if (_thumbWaiters.isNotEmpty) {
          _thumbWaiters.removeAt(0).complete();
        }
      }
    });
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
      final history = prefs.getString('zen_device_history_v1');
      if (history != null) {
        try {
          final h = jsonDecode(history) as Map;
          for (final e in (h['plays'] as Map).entries) { if (e.value is num) _plays[e.key.toString()] = (e.value as num).toInt(); }
          for (final e in (h['last'] as Map).entries) { if (e.value is num) _lastPlayed[e.key.toString()] = (e.value as num).toInt(); }
        } catch (_) {}
      }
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
    await _prefsReady;
    if (trackId.isEmpty || !_byId.containsKey(trackId)) return;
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
    await _prefsReady;
    if (_loading) return;

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final ok = await checkPermission();
      if (!ok) {
        _songs = const []; _videos = const []; _index();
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

      _thumbnailJobs.clear();
      _resolvedThumbnails.clear();
      _index();
    } catch (e) {
      _error = 'Failed to scan device media: $e';
      if (kDebugMode) debugPrint('[DeviceMediaService] scan error: $e');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  // Missing or temporarily inaccessible files remain in saved playlists/favourites.
  List<Track> resolvePlaylistTracks(DevicePlaylist playlist) => [for (final id in playlist.trackIds) if (_byId.containsKey(id)) _byId[id]!.track];

  Future<DevicePlaylist> createPlaylist(String name, List<String> trackIds) async {
    await _prefsReady;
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
    await _prefsReady;
    _playlists = _playlists.where((p) => p.id != playlistId).toList();
    notifyListeners();
    await _savePlaylists();
  }

  Future<void> addTrackToPlaylist(String playlistId, String trackId) async {
    await _prefsReady;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId || p.trackIds.contains(trackId)) return p;
      return p.copyWith(trackIds: [...p.trackIds, trackId]);
    }).toList();
    notifyListeners();
    await _savePlaylists();
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await _prefsReady;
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
    if (id.isEmpty || !(uri.startsWith('content://') || uri.startsWith('file://'))) return null;

    final title =
        (m['title'] ?? (isVideo ? 'Device Video' : 'Unknown Track')).toString();
    final artist =
        (m['artist'] ?? (isVideo ? 'Device Video' : 'Unknown Artist'))
            .toString();
    final album =
        (m['album'] ?? (isVideo ? 'Device Video' : 'Device Music')).toString();
    final folder = (m['folder'] ?? '').toString();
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
      coverUrl: artPath.startsWith('file://') ? artPath : '',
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
      albumId: (m['albumId'] ?? '').toString(),
      trackNumber: (m['trackNumber'] as num?)?.toInt() ?? 0,
    );
  }
}
