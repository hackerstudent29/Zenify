import '../core/exclusion_snapshot.dart';

/// What the Private Listening UI needs from the exclusion store. The app's
/// `ExclusionStore` implements this, so the UI never imports app singletons.
abstract interface class ExclusionController {
  Set<String> get trackIds;
  Set<String> get playlistIds;
  List<TimeRange> get sessionRanges;
  Future<void> excludeTrack(String trackId);
  Future<void> unexcludeTrack(String trackId);
  Future<void> excludePlaylist(String playlistId);
  Future<void> unexcludePlaylist(String playlistId);
  Future<void> addPrivateSessionRange(DateTime startUtc, DateTime endUtc);
  Future<void> clearAll();
}
