import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/exclusion_snapshot.dart';
import '../domain/exclusion_controller.dart';
import '../domain/listen_event.dart';

export '../core/exclusion_snapshot.dart' show TimeRange, ExclusionChecker, ExclusionSnapshot;

/// Stores user exclusions (tracks, playlists, and private listening sessions).
///
/// **Exclusion is strictly applied at read time**:
/// Nothing is ever deleted from history; exclusions can be toggled on or off
/// reversibly at any time.
class ExclusionStore extends ChangeNotifier implements ExclusionChecker, ExclusionController {
  ExclusionStore({SharedPreferences? prefs}) {
    _prefs = prefs;
  }

  static const String _storageKey = 'zenify_replay_exclusions_v1';
  static ExclusionStore? _instance;

  static ExclusionStore get instance => _instance ??= ExclusionStore();

  SharedPreferences? _prefs;
  bool _initialized = false;

  final Set<String> _trackIds = {};
  final Set<String> _playlistIds = {};
  final List<TimeRange> _sessionRanges = [];

  int _version = 0;

  /// Monotonically increasing version counter used to invalidate aggregation caches.
  int get version => _version;

  @override
  Set<String> get trackIds => Set.unmodifiable(_trackIds);
  @override
  Set<String> get playlistIds => Set.unmodifiable(_playlistIds);
  @override
  List<TimeRange> get sessionRanges => List.unmodifiable(_sessionRanges);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs?.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>?;
        if (map != null) {
          _trackIds.clear();
          if (map['trackIds'] is List) {
            _trackIds.addAll((map['trackIds'] as List).map((e) => e.toString()));
          }

          _playlistIds.clear();
          if (map['playlistIds'] is List) {
            _playlistIds.addAll((map['playlistIds'] as List).map((e) => e.toString()));
          }

          _sessionRanges.clear();
          if (map['sessionRanges'] is List) {
            for (final r in map['sessionRanges'] as List) {
              if (r is Map) {
                _sessionRanges.add(TimeRange.fromJson(Map<String, dynamic>.from(r)));
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[ExclusionStore] Error initializing: $e');
    }
  }

  bool isTrackExcluded(String trackId) => _trackIds.contains(trackId);
  bool isPlaylistExcluded(String playlistId) => _playlistIds.contains(playlistId);

  /// True if the event is excluded by track ID, playlist context, or private session range.
  /// Immutable, isolate-sendable copy of the current exclusions.
  ExclusionSnapshot snapshot() => ExclusionSnapshot(
        trackIds: Set<String>.of(_trackIds),
        playlistIds: Set<String>.of(_playlistIds),
        sessionRanges: List<TimeRange>.of(_sessionRanges),
      );

  /// Cheap change signature for cache keys.
  String get signature =>
      '${_trackIds.length}.${_playlistIds.length}.${_sessionRanges.length}.'
      '${Object.hashAllUnordered(_trackIds)}.${Object.hashAllUnordered(_playlistIds)}.'
      '${Object.hashAll(_sessionRanges)}';

  @override
  bool isExcluded(ListenEvent e) {
    // 1. Excluded track
    if (_trackIds.contains(e.trackId)) return true;

    // 2. Excluded playlist
    if (e.contextType == ContextType.playlist &&
        e.contextId != null &&
        _playlistIds.contains(e.contextId)) {
      return true;
    }

    // 3. Private listening session time range
    for (final r in _sessionRanges) {
      if (r.contains(e.startedAtUtc)) return true;
    }

    return false;
  }

  @override
  Future<void> excludeTrack(String trackId) async {
    if (_trackIds.add(trackId)) {
      _bump();
      await _persist();
    }
  }

  @override
  Future<void> unexcludeTrack(String trackId) async {
    if (_trackIds.remove(trackId)) {
      _bump();
      await _persist();
    }
  }

  Future<void> toggleTrackExclusion(String trackId) async {
    if (_trackIds.contains(trackId)) {
      await unexcludeTrack(trackId);
    } else {
      await excludeTrack(trackId);
    }
  }

  @override
  Future<void> excludePlaylist(String playlistId) async {
    if (_playlistIds.add(playlistId)) {
      _bump();
      await _persist();
    }
  }

  @override
  Future<void> unexcludePlaylist(String playlistId) async {
    if (_playlistIds.remove(playlistId)) {
      _bump();
      await _persist();
    }
  }

  Future<void> togglePlaylistExclusion(String playlistId) async {
    if (_playlistIds.contains(playlistId)) {
      await unexcludePlaylist(playlistId);
    } else {
      await excludePlaylist(playlistId);
    }
  }

  @override
  Future<void> addPrivateSessionRange(DateTime startUtc, DateTime endUtc) async {
    _sessionRanges.add(TimeRange(startUtc: startUtc.toUtc(), endUtc: endUtc.toUtc()));
    _bump();
    await _persist();
  }

  Future<void> addPrivateSession(TimeRange range) async {
    _sessionRanges.add(range);
    _bump();
    await _persist();
  }

  @override
  Future<void> clearAll() async {
    _trackIds.clear();
    _playlistIds.clear();
    _sessionRanges.clear();
    _bump();
    await _persist();
  }

  void _bump() {
    _version++;
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final map = {
        'trackIds': _trackIds.toList(),
        'playlistIds': _playlistIds.toList(),
        'sessionRanges': _sessionRanges.map((r) => r.toJson()).toList(),
      };
      await _prefs?.setString(_storageKey, jsonEncode(map));
    } catch (e) {
      debugPrint('[ExclusionStore] Error saving: $e');
    }
  }
}
