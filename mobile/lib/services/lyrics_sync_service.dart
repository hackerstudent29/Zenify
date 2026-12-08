import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';

/// Persists per-user, per-song lyrics timing offsets (`offsetMs`) both locally
/// in [SharedPreferences] (for instant 0ms lookup when opening lyrics) and in
/// the PostgreSQL database via `/api/me/lyrics-sync`.
class LyricsSyncService extends ChangeNotifier {
  LyricsSyncService._();
  static final LyricsSyncService instance = LyricsSyncService._();

  static const int minOffsetMs = -60000;
  static const int maxOffsetMs = 60000;
  static const String _prefsPrefix = 'zenify_lyrics_sync_v1_';

  String _userKey = 'guest';
  Map<String, int> _offsets = {};
  final Set<String> _fetchedThisSession = {};
  final Map<String, Timer> _saveTimers = {};
  bool _loaded = false;
  Future<void>? _loadFuture;

  String _storageKeyFor(String userKey) => '$_prefsPrefix$userKey';

  static String? _normalizeTrackKey(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.length > 128 ? trimmed.substring(0, 128) : trimmed;
  }

  /// Ensures local cache is loaded for the current user.
  Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loadFuture ??= _loadFromPrefs(_userKey);
  }

  /// Switches active user scope (e.g. on login, logout, or app startup)
  /// and hydrates saved offsets from the backend when authenticated.
  Future<void> switchUser(String? userId) async {
    final nextKey = (userId == null || userId.trim().isEmpty)
        ? 'guest'
        : userId.trim();
    if (nextKey != _userKey || !_loaded) {
      for (final t in _saveTimers.values) {
        t.cancel();
      }
      _saveTimers.clear();
      _fetchedThisSession.clear();
      _userKey = nextKey;
      _loaded = false;
      await _loadFromPrefs(nextKey);
      notifyListeners();
    }
    if (nextKey != 'guest' &&
        (ApiService.authToken?.isNotEmpty ?? false)) {
      await syncFromBackend();
    }
  }

  Future<void> _loadFromPrefs(String userKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKeyFor(userKey));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final next = <String, int>{};
          decoded.forEach((k, v) {
            final key = _normalizeTrackKey(k?.toString());
            final val = (v is num) ? v.toInt().clamp(minOffsetMs, maxOffsetMs) : 0;
            if (key != null && val != 0) {
              next[key] = val;
            }
          });
          _offsets = next;
        }
      } else {
        _offsets = {};
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[LyricsSyncService] prefs load error: $e');
      _offsets = {};
    } finally {
      _loaded = true;
      _loadFuture = null;
    }
  }

  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKeyFor(_userKey), jsonEncode(_offsets));
    } catch (e) {
      if (kDebugMode) debugPrint('[LyricsSyncService] prefs save error: $e');
    }
  }

  /// Synchronous lookup of the saved offset in ms for [trackId] (defaults to 0).
  int getOffsetMs(String? trackId) {
    final key = _normalizeTrackKey(trackId);
    if (key == null) return 0;
    return _offsets[key] ?? 0;
  }

  /// Hydrates all saved offsets for the current authenticated user from backend DB.
  Future<void> syncFromBackend() async {
    if ((ApiService.authToken ?? '').isEmpty) return;
    await ensureLoaded();

    for (final base in ApiService.bases) {
      try {
        final res = await http
            .get(
              Uri.parse('$base/api/me/lyrics-sync'),
              headers: ApiService.authHeaders,
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final rawMap = data is Map ? data['offsets'] : null;
          if (rawMap is Map) {
            var changed = false;
            final merged = Map<String, int>.from(_offsets);
            rawMap.forEach((k, v) {
              final key = _normalizeTrackKey(k?.toString());
              final val = (v is num)
                  ? v.toInt().clamp(minOffsetMs, maxOffsetMs)
                  : 0;
              if (key != null && val != 0 && merged[key] != val) {
                merged[key] = val;
                changed = true;
              }
            });
            if (changed) {
              _offsets = merged;
              await _saveToPrefs();
              notifyListeners();
            }
          }
          return;
        }
        if (res.statusCode == 401 || res.statusCode == 403) return;
      } catch (_) {}
    }
  }

  /// Fetches the saved offset for a single track from backend DB once per session.
  Future<int> fetchOffsetForTrack(String? trackId) async {
    final key = _normalizeTrackKey(trackId);
    if (key == null) return 0;
    await ensureLoaded();

    if ((ApiService.authToken ?? '').isEmpty ||
        _fetchedThisSession.contains(key)) {
      return _offsets[key] ?? 0;
    }
    _fetchedThisSession.add(key);

    final encodedKey = Uri.encodeComponent(key);
    for (final base in ApiService.bases) {
      try {
        final res = await http
            .get(
              Uri.parse('$base/api/me/lyrics-sync/$encodedKey'),
              headers: ApiService.authHeaders,
            )
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final rawVal = data is Map ? data['offsetMs'] : null;
          final val = (rawVal is num)
              ? rawVal.toInt().clamp(minOffsetMs, maxOffsetMs)
              : 0;
          final prev = _offsets[key] ?? 0;
          if (val != prev) {
            if (val == 0) {
              _offsets.remove(key);
            } else {
              _offsets[key] = val;
            }
            await _saveToPrefs();
            notifyListeners();
          }
          return val;
        }
        if (res.statusCode == 401 || res.statusCode == 403) break;
      } catch (_) {}
    }
    return _offsets[key] ?? 0;
  }

  /// Updates the syncer offset for [trackId], persists locally immediately,
  /// and debounces saving to the database for the current user.
  Future<void> setOffsetMs(String? trackId, int offsetMs) async {
    final key = _normalizeTrackKey(trackId);
    if (key == null) return;
    await ensureLoaded();

    final clamped = offsetMs.clamp(minOffsetMs, maxOffsetMs);
    final prev = _offsets[key] ?? 0;
    if (clamped == prev) return;

    if (clamped == 0) {
      _offsets.remove(key);
    } else {
      _offsets[key] = clamped;
    }
    _fetchedThisSession.add(key);
    notifyListeners();
    unawaited(_saveToPrefs());

    if ((ApiService.authToken ?? '').isEmpty) return;

    _saveTimers[key]?.cancel();
    _saveTimers[key] = Timer(const Duration(milliseconds: 350), () {
      _saveTimers.remove(key);
      unawaited(_pushOffsetToBackend(key, clamped));
    });
  }

  Future<void> _pushOffsetToBackend(String trackKey, int offsetMs) async {
    if ((ApiService.authToken ?? '').isEmpty) return;
    final encodedKey = Uri.encodeComponent(trackKey);
    final body = jsonEncode({'offsetMs': offsetMs});

    for (final base in ApiService.bases) {
      try {
        final res = await http
            .put(
              Uri.parse('$base/api/me/lyrics-sync/$encodedKey'),
              headers: {
                'Content-Type': 'application/json',
                ...ApiService.authHeaders,
              },
              body: body,
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) return;
        if (res.statusCode == 401 || res.statusCode == 403) return;
      } catch (_) {}
    }
  }
}
