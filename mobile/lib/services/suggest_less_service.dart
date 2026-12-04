import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import '../utils/media_normalizer.dart';
import 'api_service.dart';
import 'secure_storage_service.dart';
import 'smart_queue_engine.dart';

/// Persistence abstraction for [SuggestLessService] so unit tests can inject memory storage.
abstract class SuggestLessStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

class MemorySuggestLessStorage implements SuggestLessStorage {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> remove(String key) async => _map.remove(key);
}

class PrefsSuggestLessStorage implements SuggestLessStorage {
  @override
  Future<String?> read(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getString(key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(key, value);
    } catch (_) {}
  }

  @override
  Future<void> remove(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(key);
    } catch (_) {}
  }
}

/// Persisted entry representing a track the user chose "Suggest less" for.
@immutable
class SuppressedTrackEntry {
  const SuppressedTrackEntry({
    required this.trackKey,
    required this.signature,
    required this.title,
    required this.artist,
    this.album,
    this.coverUrl,
    this.isVideo = false,
    this.suppressionLevel = 'ultra_less',
    this.reason = 'suggest_less',
    required this.updatedAtMs,
  });

  final String trackKey;
  final String signature;
  final String title;
  final String artist;
  final String? album;
  final String? coverUrl;
  final bool isVideo;
  final String suppressionLevel;
  final String reason;
  final int updatedAtMs;

  factory SuppressedTrackEntry.fromTrack(
    Track track, {
    int? updatedAtMs,
  }) {
    final key = SuggestLessService.canonicalTrackKey(track.id);
    final cleanTitle = MediaNormalizer.cleanTitle(track.title);
    final cleanArtist = MediaNormalizer.formatArtists(track.artist);
    final sig = SmartQueueEngine.normalizeSignature(cleanTitle, cleanArtist);
    return SuppressedTrackEntry(
      trackKey: key.isNotEmpty ? key : sig,
      signature: sig,
      title: cleanTitle,
      artist: cleanArtist,
      album: track.album.trim().isNotEmpty ? track.album.trim() : null,
      coverUrl: track.coverUrl.trim().isNotEmpty ? track.coverUrl.trim() : null,
      isVideo: track.isVideo,
      suppressionLevel: 'ultra_less',
      reason: 'suggest_less',
      updatedAtMs: updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => {
        'trackKey': trackKey,
        'trackId': trackKey,
        'signature': signature,
        'title': title,
        'artist': artist,
        if (album != null) 'album': album,
        if (coverUrl != null) 'coverUrl': coverUrl,
        'isVideo': isVideo,
        'suppressionLevel': suppressionLevel,
        'reason': reason,
        'updatedAtMs': updatedAtMs,
      };

  factory SuppressedTrackEntry.fromJson(Map<String, dynamic> json) {
    final rawKey = (json['trackKey'] ?? json['trackId'] ?? '').toString();
    final key = SuggestLessService.canonicalTrackKey(rawKey);
    final title = (json['title'] ?? 'Unknown Title').toString().trim();
    final artist = (json['artist'] ?? 'Unknown Artist').toString().trim();
    final sigRaw = (json['signature'] ?? '').toString().trim();
    final sig = sigRaw.isNotEmpty
        ? sigRaw
        : SmartQueueEngine.normalizeSignature(title, artist);
    final rawTs = json['updatedAtMs'];
    int ts;
    if (rawTs is num) {
      ts = rawTs.toInt();
    } else if (json['updatedAt'] is String) {
      ts = DateTime.tryParse(json['updatedAt'] as String)
              ?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch;
    } else {
      ts = DateTime.now().millisecondsSinceEpoch;
    }
    return SuppressedTrackEntry(
      trackKey: key.isNotEmpty ? key : sig,
      signature: sig,
      title: title,
      artist: artist,
      album: json['album']?.toString(),
      coverUrl: json['coverUrl']?.toString(),
      isVideo: json['isVideo'] == true,
      suppressionLevel:
          (json['suppressionLevel'] ?? 'ultra_less').toString(),
      reason: (json['reason'] ?? 'suggest_less').toString(),
      updatedAtMs: ts,
    );
  }

  Track toTrack() => Track(
        id: trackKey.startsWith('yt-') || trackKey.contains('|')
            ? trackKey
            : 'yt-$trackKey',
        title: title,
        artist: artist,
        album: album ?? (isVideo ? 'Music Video' : 'Single'),
        coverUrl: coverUrl ?? '',
        isVideo: isVideo,
      );
}

/// Callback invoked whenever a track becomes newly suppressed so autoplay queues
/// can purge queued recommendation items immediately.
typedef OnTrackSuppressedCallback = void Function(Track track);

/// Manages per-user and cross-reinstall "Suggest less / ultra-less" song suppressions.
///
/// Key guarantees:
/// 1. Tapping "Suggest less" in any 3-dot sheet suppresses the track across
///    Recommendations, Autoplay, Quick Picks, Mixes, Charts, and Album Extras.
/// 2. Tapping the same button again ("Undo Suggest Less") immediately revokes it.
/// 3. Persists locally (with backup key + Android Auto Backup coverage) AND in
///    PostgreSQL per authenticated account (or stable hardware `X-Device-Key` for guests),
///    surviving APK updates and full uninstall + reinstall.
class SuggestLessService extends ChangeNotifier {
  SuggestLessService._();
  static final SuggestLessService instance = SuggestLessService._();

  static const String _itemsPrefix = 'zenify_suggest_less_v1';
  static const String _pendingPrefix = 'zenify_suggest_less_pending_v1';

  SuggestLessStorage storage = PrefsSuggestLessStorage();
  http.Client Function() httpClientFactory = http.Client.new;

  final Map<String, SuppressedTrackEntry> _byKey = {};
  final Map<String, String> _keyBySignature = {};
  // Pending offline sync ops: trackKey -> {'op': 'upsert'|'revoke', ...}
  final Map<String, Map<String, dynamic>> _pendingOps = {};

  final List<OnTrackSuppressedCallback> _onSuppressedHooks = [];

  String? _activeUserId;
  bool _initialized = false;
  bool _syncInFlight = false;

  bool get isInitialized => _initialized;
  int get count => _byKey.length;
  List<SuppressedTrackEntry> get entries =>
      _byKey.values.toList()
        ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));

  Set<String> get suppressedTrackIds {
    final ids = <String>{};
    for (final k in _byKey.keys) {
      ids.add(k);
      if (!k.startsWith('yt-') && !k.contains('|')) {
        ids.add('yt-$k');
      }
    }
    return ids;
  }

  Set<String> get suppressedSignatures => Set<String>.from(_keyBySignature.keys);

  void registerOnSuppressedHook(OnTrackSuppressedCallback hook) {
    if (!_onSuppressedHooks.contains(hook)) {
      _onSuppressedHooks.add(hook);
    }
  }

  void unregisterOnSuppressedHook(OnTrackSuppressedCallback hook) {
    _onSuppressedHooks.remove(hook);
  }

  static String canonicalTrackKey(String rawId) {
    return rawId
        .trim()
        .replaceFirst(RegExp(r'^(yt-|yt:)', caseSensitive: false), '')
        .trim();
  }

  String _scopeSuffix([String? userIdOverride]) {
    final uid = (userIdOverride ?? _activeUserId)?.trim();
    if (uid == null || uid.isEmpty || uid.startsWith('guest_')) {
      return 'guest';
    }
    return 'u_$uid';
  }

  String _itemsKey([String? userIdOverride]) =>
      '${_itemsPrefix}_${_scopeSuffix(userIdOverride)}';
  String _backupItemsKey([String? userIdOverride]) =>
      '${_itemsPrefix}_backup_${_scopeSuffix(userIdOverride)}';
  String _pendingKey([String? userIdOverride]) =>
      '${_pendingPrefix}_${_scopeSuffix(userIdOverride)}';

  Future<void> init({String? userId, bool syncRemote = true}) async {
    _activeUserId = (userId != null && !userId.startsWith('guest_'))
        ? userId.trim()
        : null;
    await _loadFromStorage();
    _initialized = true;
    notifyListeners();
    if (syncRemote) {
      unawaited(syncWithBackend());
    }
  }

  /// Switches storage scope when user logs in, continues as guest, or signs out.
  Future<void> switchUser(
    String? userId, {
    bool isGuest = false,
    bool syncRemote = true,
  }) async {
    final cleanUid =
        (!isGuest && userId != null && userId.trim().isNotEmpty && !userId.startsWith('guest_'))
            ? userId.trim()
            : null;
    if (_initialized && _activeUserId == cleanUid) {
      if (syncRemote) unawaited(syncWithBackend());
      return;
    }

    // If transitioning from guest -> signed-in account, carry any guest-marked songs
    // into the user account so choices made before login are preserved seamlessly.
    final priorEntries = _activeUserId == null && cleanUid != null
        ? List<SuppressedTrackEntry>.from(_byKey.values)
        : const <SuppressedTrackEntry>[];

    _activeUserId = cleanUid;
    await _loadFromStorage();
    _initialized = true;

    if (priorEntries.isNotEmpty) {
      var merged = false;
      for (final item in priorEntries) {
        if (!_byKey.containsKey(item.trackKey)) {
          _addEntryToMemory(item);
          _pendingOps[item.trackKey] = {'op': 'upsert', 'entry': item.toJson()};
          merged = true;
        }
      }
      if (merged) {
        await _saveToStorage();
      }
    }

    notifyListeners();
    if (syncRemote) {
      unawaited(syncWithBackend());
    }
  }

  Future<void> clearForSignOut() async {
    _activeUserId = null;
    await _loadFromStorage();
    notifyListeners();
  }

  /// Testing helper only: resets in-memory state cleanly between tests.
  @visibleForTesting
  void resetForTest({SuggestLessStorage? testStorage}) {
    if (testStorage != null) {
      storage = testStorage;
    }
    _byKey.clear();
    _keyBySignature.clear();
    _pendingOps.clear();
    _activeUserId = null;
    _initialized = false;
    _syncInFlight = false;
    _onSuppressedHooks.clear();
    notifyListeners();
  }

  bool isSuppressed(Track track) => isSuppressedKeyOrSignature(
        id: track.id,
        title: track.title,
        artist: track.artist,
      );

  bool isSuppressedKeyOrSignature({
    String? id,
    String? title,
    String? artist,
  }) {
    if (_byKey.isEmpty) return false;
    if (id != null && id.trim().isNotEmpty) {
      final clean = canonicalTrackKey(id);
      if (clean.isNotEmpty && _byKey.containsKey(clean)) return true;
      if (_byKey.containsKey(id.trim())) return true;
    }
    if (title != null && title.trim().isNotEmpty) {
      final sig = SmartQueueEngine.normalizeSignature(title, artist ?? '');
      if (sig.isNotEmpty && _keyBySignature.containsKey(sig)) return true;
    }
    return false;
  }

  List<Track> filterTracks(Iterable<Track> tracks) {
    if (_byKey.isEmpty) return tracks.toList();
    return tracks.where((t) => !isSuppressed(t)).toList();
  }

  /// Toggles Suggest Less for [track].
  /// Returns `true` if the track is now suppressed, or `false` if revoked/restored.
  Future<bool> toggleSuggestLess(Track track) async {
    if (!_initialized) {
      await _loadFromStorage();
      _initialized = true;
    }
    if (isSuppressed(track)) {
      await revokeSuggestLess(track);
      return false;
    }
    await markSuggestLess(track);
    return true;
  }

  Future<void> markSuggestLess(Track track) async {
    final entry = SuppressedTrackEntry.fromTrack(track);
    _addEntryToMemory(entry);
    _pendingOps[entry.trackKey] = {'op': 'upsert', 'entry': entry.toJson()};
    await _saveToStorage();
    notifyListeners();

    for (final hook in List<OnTrackSuppressedCallback>.from(_onSuppressedHooks)) {
      try {
        hook(track);
      } catch (_) {}
    }

    unawaited(_pushUpsertToBackend(entry));
  }

  Future<void> revokeSuggestLess(Track track) async {
    final key = canonicalTrackKey(track.id);
    final sig = SmartQueueEngine.normalizeSignature(
      MediaNormalizer.cleanTitle(track.title),
      MediaNormalizer.formatArtists(track.artist),
    );
    _removeFromMemory(trackKey: key, signature: sig);
    _pendingOps[key.isNotEmpty ? key : sig] = {
      'op': 'revoke',
      'trackKey': key.isNotEmpty ? key : sig,
      'title': MediaNormalizer.cleanTitle(track.title),
      'artist': MediaNormalizer.formatArtists(track.artist),
    };
    await _saveToStorage();
    notifyListeners();

    unawaited(
      _pushRevokeToBackend(
        trackKey: key.isNotEmpty ? key : sig,
        title: MediaNormalizer.cleanTitle(track.title),
        artist: MediaNormalizer.formatArtists(track.artist),
      ),
    );
  }

  Future<void> revokeByEntry(SuppressedTrackEntry entry) async {
    await revokeSuggestLess(entry.toTrack());
  }

  void _addEntryToMemory(SuppressedTrackEntry entry) {
    _byKey[entry.trackKey] = entry;
    if (entry.signature.isNotEmpty) {
      _keyBySignature[entry.signature] = entry.trackKey;
    }
  }

  void _removeFromMemory({required String trackKey, String? signature}) {
    final removed = _byKey.remove(trackKey);
    if (removed != null && removed.signature.isNotEmpty) {
      _keyBySignature.remove(removed.signature);
    }
    if (signature != null && signature.isNotEmpty) {
      final matchedKey = _keyBySignature.remove(signature);
      if (matchedKey != null) {
        _byKey.remove(matchedKey);
      }
    }
  }

  Future<void> _loadFromStorage() async {
    _byKey.clear();
    _keyBySignature.clear();
    _pendingOps.clear();

    try {
      String? raw = await storage.read(_itemsKey());
      if (raw == null || raw.isEmpty) {
        raw = await storage.read(_backupItemsKey());
      }
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final entry = SuppressedTrackEntry.fromJson(
                Map<String, dynamic>.from(item),
              );
              _addEntryToMemory(entry);
            }
          }
        }
      }

      final pendingRaw = await storage.read(_pendingKey());
      if (pendingRaw != null && pendingRaw.isNotEmpty) {
        final decoded = jsonDecode(pendingRaw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              _pendingOps[k.toString()] = Map<String, dynamic>.from(v);
            }
          });
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SuggestLess] load error: $e');
    }
  }

  Future<void> _saveToStorage() async {
    try {
      final itemsJson = jsonEncode([for (final e in _byKey.values) e.toJson()]);
      await storage.write(_itemsKey(), itemsJson);
      await storage.write(_backupItemsKey(), itemsJson);

      if (_pendingOps.isEmpty) {
        await storage.remove(_pendingKey());
      } else {
        await storage.write(_pendingKey(), jsonEncode(_pendingOps));
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SuggestLess] save error: $e');
    }
  }

  Map<String, String> _requestHeaders() {
    final token = ApiService.authToken;
    final devKey = SecureStorageService.instance.deviceId;
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (devKey.trim().length >= 8) 'X-Device-Key': devKey.trim(),
    };
  }

  Future<void> _pushUpsertToBackend(SuppressedTrackEntry entry) async {
    final headers = _requestHeaders();
    if (!headers.containsKey('Authorization') &&
        !headers.containsKey('X-Device-Key')) {
      return;
    }

    final client = httpClientFactory();
    try {
      for (final base in ApiService.bases) {
        try {
          final res = await client
              .post(
                Uri.parse('$base/api/me/suggestions/less'),
                headers: headers,
                body: jsonEncode(entry.toJson()),
              )
              .timeout(const Duration(seconds: 8));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            _pendingOps.remove(entry.trackKey);
            await _saveToStorage();
            return;
          }
          if (res.statusCode >= 400 && res.statusCode < 500) return;
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }

  Future<void> _pushRevokeToBackend({
    required String trackKey,
    required String title,
    required String artist,
  }) async {
    final headers = _requestHeaders();
    if (!headers.containsKey('Authorization') &&
        !headers.containsKey('X-Device-Key')) {
      return;
    }

    final client = httpClientFactory();
    try {
      for (final base in ApiService.bases) {
        try {
          final uri = Uri.parse(
            '$base/api/me/suggestions/less/${Uri.encodeComponent(trackKey)}',
          ).replace(queryParameters: {'title': title, 'artist': artist});
          final res = await client
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 8));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            _pendingOps.remove(trackKey);
            await _saveToStorage();
            return;
          }
          if (res.statusCode >= 400 && res.statusCode < 500) return;
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }

  /// Synchronizes local Suggest Less entries with PostgreSQL DB.
  /// Handles offline queued revocations, device -> account claim on login,
  /// and full restoration after APK update or uninstall + reinstall.
  Future<bool> syncWithBackend() async {
    if (_syncInFlight) return false;
    final headers = _requestHeaders();
    if (!headers.containsKey('Authorization') &&
        !headers.containsKey('X-Device-Key')) {
      return false;
    }

    _syncInFlight = true;
    final client = httpClientFactory();
    try {
      // 1. Replay pending local revocations first so deleted items aren't resurrected
      final revokedKeys = <String>{};
      for (final opEntry in _pendingOps.entries.toList()) {
        if (opEntry.value['op'] == 'revoke') {
          final tk = (opEntry.value['trackKey'] ?? opEntry.key).toString();
          revokedKeys.add(tk);
          for (final base in ApiService.bases) {
            try {
              final uri = Uri.parse(
                '$base/api/me/suggestions/less/${Uri.encodeComponent(tk)}',
              ).replace(
                queryParameters: {
                  'title': (opEntry.value['title'] ?? '').toString(),
                  'artist': (opEntry.value['artist'] ?? '').toString(),
                },
              );
              final res = await client
                  .delete(uri, headers: headers)
                  .timeout(const Duration(seconds: 8));
              if (res.statusCode >= 200 && res.statusCode < 300) {
                _pendingOps.remove(opEntry.key);
                break;
              }
            } catch (_) {}
          }
        }
      }

      // 2. Sync remaining active local entries & retrieve authoritative DB list
      final activeLocalPayload = [
        for (final e in _byKey.values)
          if (!revokedKeys.contains(e.trackKey)) e.toJson(),
      ];

      for (final base in ApiService.bases) {
        try {
          final res = await client
              .post(
                Uri.parse('$base/api/me/suggestions/less/sync'),
                headers: headers,
                body: jsonEncode({'items': activeLocalPayload}),
              )
              .timeout(const Duration(seconds: 10));

          if (res.statusCode >= 200 && res.statusCode < 300) {
            final data = jsonDecode(res.body);
            final rawItems = data is Map ? (data['items'] as List?) : null;
            if (rawItems != null) {
              var changed = false;
              for (final raw in rawItems) {
                if (raw is Map) {
                  final entry = SuppressedTrackEntry.fromJson(
                    Map<String, dynamic>.from(raw),
                  );
                  if (revokedKeys.contains(entry.trackKey)) continue;
                  final existing = _byKey[entry.trackKey];
                  if (existing == null || entry.updatedAtMs > existing.updatedAtMs) {
                    _addEntryToMemory(entry);
                    changed = true;
                  }
                }
              }
              // Clear synced upserts
              _pendingOps.removeWhere((_, v) => v['op'] == 'upsert');
              await _saveToStorage();
              if (changed) notifyListeners();
            }
            return true;
          }
          if (res.statusCode >= 400 && res.statusCode < 500) return false;
        } catch (_) {}
      }
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('[SuggestLess] sync error: $e');
      return false;
    } finally {
      _syncInFlight = false;
      client.close();
    }
  }
}
