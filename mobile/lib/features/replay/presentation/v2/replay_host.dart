import 'package:flutter/widgets.dart';

import '../../../playlists/domain/playlist_gateway.dart';
import '../../../playlists/domain/playlist_models.dart';
import '../../../profile/domain/public_profile.dart';
import '../../../profile/domain/user_profile.dart';
import '../../core/exclusion_snapshot.dart';
import '../../domain/all_time_index.dart';
import '../../domain/exclusion_controller.dart';
import '../../domain/models/gift_models.dart';
import '../../domain/models/match_models.dart';
import '../../domain/track_meta.dart';

class ReplayMatchInvite {
  const ReplayMatchInvite({required this.code, required this.shareUrl});
  final String code;
  final String shareUrl;
}

/// Lightweight live playlist summary surfaced inside Replay.
class ReplayUserPlaylist {
  const ReplayUserPlaylist({
    required this.id,
    required this.name,
    required this.trackCount,
    this.createdAt,
  });

  final String id;
  final String name;
  final int trackCount;
  final DateTime? createdAt;
}

/// Lightweight play-history event rendered on the Replay History page.
class ReplayHistoryEntry {
  const ReplayHistoryEntry({
    required this.eventId,
    required this.trackId,
    required this.title,
    required this.artist,
    this.album = '',
    this.coverUrl = '',
    required this.listenedMs,
    required this.durationMs,
    required this.startedAt,
    required this.dateKey,
  });

  final String eventId;
  final String trackId;
  final String title;
  final String artist;
  final String album;
  final String coverUrl;
  final int listenedMs;
  final int durationMs;
  final DateTime startedAt;
  final String dateKey;
}

/// Everything Replay needs from the host app, behind one small interface.
/// The app provides one implementation (see `replay_host_adapter.dart`); tests
/// and previews can provide a fake. Nothing else in Replay touches app singletons.
abstract class ReplayHost {
  /// Folder for Replay's private files (journal lives here too).
  Future<String> dataDir();

  /// Absolute path of the listening journal (JSONL).
  Future<String> journalPath();

  ExclusionSnapshot exclusions();
  String exclusionSignature();
  Map<String, TrackMeta> trackMeta();
  AllTimeIndex? allTimeIndex();

  /// Whether the user liked [trackId] in the library.
  bool isLiked(String trackId);
  int likedCount();
  int playlistCount();

  /// Replay's own exclusions store (private listening), exposed for the UI.
  ExclusionController get exclusionsController;

  /// Where created playlists are stored (library store or local fallback).
  ReplayPlaylistGateway get playlists;

  /// Starts playback of [tracks] as a queue.
  Future<void> playTracks(
    List<PlaylistTrack> tracks, {
    int startIndex = 0,
    String title = '',
  });

  /// Opens the system share sheet with [text].
  Future<void> shareText(String text);

  /// Registers a gift on the server and returns its public URL, or null when
  /// offline/unavailable (callers then share a plain-text message instead).
  Future<String?> registerGift(GiftSong gift);

  /// Fetches a server-hosted gift by token, or null when unavailable.
  Future<GiftSong?> fetchGift(String token) async => null;

  /// Creates a short invite code + URL on the backend for Match sharing.
  Future<ReplayMatchInvite?> createMatchInvite(MatchSnapshot snapshot) async =>
      null;

  /// Fetches a friend's snapshot by 10-char server invite code.
  Future<MatchSnapshot?> fetchMatchInvite(String code) async => null;

  /// Computes Match on the backend server; returns null when offline/guest.
  Future<MatchResult?> calculateMatchServer(
    MatchSnapshot a,
    MatchSnapshot b,
  ) async => null;

  /// Publishes allowlisted public profile to the backend when signed in.
  Future<bool> syncPublicProfile(PublicProfile profile) async => false;

  /// Deletes the user's public profile from the backend when requested.
  Future<void> deletePublicProfile() async {}

  /// Fetches a public profile by username.
  Future<PublicProfile?> fetchPublicProfile(String username) async => null;

  /// Returns an unsaved starter profile prefilled from app taste preferences.
  UserProfile? seedProfileFromPreferences() => null;

  /// Enriches missing track metadata in background and returns count added.
  Future<int> enrichTracks(Iterable<String> trackIds) async => 0;

  /// Resolves original artist profile image URLs keyed by lowercase artist name.
  Future<Map<String, String>> enrichArtistImages(
    Iterable<String> artistNames,
  ) async =>
      const {};

  /// Whether a user account is currently signed in for cloud Replay sync.
  bool get isSignedIn => false;

  /// Launches the sign-in flow and returns true if authentication completed.
  Future<bool> signIn(BuildContext context) async => false;

  /// Live user-created playlists from LibraryStore.
  List<ReplayUserPlaylist> userPlaylists() => const [];

  /// Starts playback of a user playlist by [playlistId].
  Future<void> playUserPlaylist(String playlistId) async {}

  /// Fetches chronological listening history entries (local + optional server).
  Future<List<ReplayHistoryEntry>> fetchHistory({String query = ''}) async => const [];

  /// Deletes a single listening history entry by [eventId].
  Future<void> deleteHistoryEntry(String eventId) async {}
}
