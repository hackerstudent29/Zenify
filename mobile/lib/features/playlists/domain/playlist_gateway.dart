import 'dart:convert';
import 'dart:io';

import 'playlist_models.dart';

/// Where created playlists go. The app implements this with its library store;
/// [LocalPlaylistGateway] is a complete, file-backed fallback.
abstract interface class ReplayPlaylistGateway {
  /// Creates the playlist and returns its id.
  Future<String> create(PlaylistDraft draft);
}

class StoredPlaylist {
  StoredPlaylist({required this.id, required this.name, required this.description, required this.tracks, required this.createdAtMs, this.kind = 'overall'});
  final String id;
  String name;
  String description;
  final List<PlaylistTrack> tracks;
  final int createdAtMs;
  final String kind;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'kind': kind,
        'createdAtMs': createdAtMs,
        'tracks': [for (final t in tracks) t.toJson()],
      };

  factory StoredPlaylist.fromJson(Map<String, dynamic> j) => StoredPlaylist(
        id: j['id']?.toString() ?? '',
        name: j['name']?.toString() ?? 'Playlist',
        description: j['description']?.toString() ?? '',
        kind: j['kind']?.toString() ?? 'overall',
        createdAtMs: (j['createdAtMs'] as num?)?.toInt() ?? 0,
        tracks: [for (final t in (j['tracks'] as List? ?? const [])) if (t is Map) PlaylistTrack.fromJson(Map<String, dynamic>.from(t))],
      );
}

/// File-backed playlists: create, rename, remove/move tracks, delete.
/// Atomic writes; a corrupt file is moved aside instead of crashing.
class LocalPlaylistGateway implements ReplayPlaylistGateway {
  LocalPlaylistGateway(this.file, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final File file;
  final DateTime Function() _clock;

  Future<List<StoredPlaylist>> all() async {
    try {
      if (!await file.exists()) return [];
      final d = jsonDecode(await file.readAsString());
      if (d is List) return [for (final e in d) if (e is Map) StoredPlaylist.fromJson(Map<String, dynamic>.from(e))];
    } catch (_) {
      try {
        await file.rename('${file.path}.corrupt');
      } catch (_) {}
    }
    return [];
  }

  Future<void> _save(List<StoredPlaylist> l) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final p in l) p.toJson()]), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<String> create(PlaylistDraft draft) async {
    final l = await all();
    final now = _clock().millisecondsSinceEpoch;
    final id = 'rp_${now}_${l.length}';
    final name = draft.name.trim().isEmpty ? 'My Replay Mix' : draft.name.trim();
    l.add(StoredPlaylist(
      id: id,
      name: name.length > 80 ? name.substring(0, 80) : name,
      description: draft.description,
      kind: draft.kind.name,
      createdAtMs: now,
      tracks: [...draft.tracks],
    ));
    await _save(l);
    return id;
  }

  Future<void> rename(String id, String name) async {
    final l = await all();
    for (final p in l) {
      if (p.id == id && name.trim().isNotEmpty) p.name = name.trim();
    }
    await _save(l);
  }

  Future<void> removeTrack(String id, String trackId) async {
    final l = await all();
    for (final p in l) {
      if (p.id == id) p.tracks.removeWhere((t) => t.trackId == trackId);
    }
    await _save(l);
  }

  Future<void> moveTrack(String id, int from, int to) async {
    final l = await all();
    for (final p in l) {
      if (p.id == id && from >= 0 && from < p.tracks.length) {
        final t = p.tracks.removeAt(from);
        p.tracks.insert(to.clamp(0, p.tracks.length), t);
      }
    }
    await _save(l);
  }

  Future<void> delete(String id) async {
    final l = await all()..removeWhere((p) => p.id == id);
    await _save(l);
  }
}
