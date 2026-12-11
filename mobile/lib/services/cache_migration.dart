// mobile/lib/services/cache_migration.dart
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'artist_service.dart';
import 'innertube_service.dart';
import 'innertube_transport.dart';
import 'lyrics_service.dart';
import 'stream_resolver_service.dart';
import '../data/datasources/catalog_datasource.dart';

const kCacheSchema = 11;

/// One-time cache wipe that runs at app start before any network call.
/// Idempotent: stores `cache_schema` in SharedPreferences.
Future<void> runCacheMigration() async {
  try {
    final p = await SharedPreferences.getInstance();
    final currentSchema = p.getInt('cache_schema') ?? 0;
    if (currentSchema >= kCacheSchema) return;

    if (kDebugMode) {
      debugPrint(
        '[CacheMigration] Running one-time migration (schema $currentSchema -> $kCacheSchema)...',
      );
    }

    // Schema 11+: Fresh-start cache clear for lyrics, songs/streams, artwork & discovery
    // while strictly preserving user history, downloads, favorites, playlists, and settings.
    if (currentSchema >= 10) {
      await _clearNonUserCachesOnly(p);
      await p.setInt('cache_schema', kCacheSchema);
      if (kDebugMode) {
        debugPrint(
          '[CacheMigration] Non-destructive cache reset completed (schema $kCacheSchema).',
        );
      }
      return;
    }

    // 1) Dart in-memory catalog, artist, explore & InnerTube caches + visitor data
    InnerTubeTransport.instance.clearCache();
    InnerTubeService.instance.clearCache();
    ArtistService.clearCache(keepAvatars: false);
    ApiService.clearCache();
    CatalogDataSource.clear();
    StreamResolverService.instance.clearCache();
    await p.remove('zenify_yt_visitor_data');
    await p.remove('innertube_visitor_data');

    // Clear old cached songs/artists/connected tracks/recommendations/history/search caches
    // while strictly preserving user account, auth tokens, preferences, FX & device ID.
    const exactCacheKeys = [
      'zenify_listening_history_v1',
      'zenify_listening_sessions_v1',
      'zenify_artist_play_counts_v1',
      'zenify_track_play_counts_v1',
      'zenify_track_listened_ms_v1',
      'zenify_total_listening_ms_v1',
      'zenify_listen_journal_sync_offset_v1',
      'zenify_persisted_artist_avatars_v1',
      'zenify_recent_search_history_v2',
      'zenify_recent_search_history',
      'search_recent_meta_v1',
      'zenify_search_query_affinities',
      'zenify_replay_exclusions_v1',
      'zenify_home_cache',
      'zenify_explore_cache',
      'zenify_recommendations_cache',
      'atlas.stamps.v1',
      'library_v1',
      'library_legacy_backup',
    ];
    for (final k in exactCacheKeys) {
      await p.remove(k);
    }

    // Remove any keys written by deleted stream resolvers, search caches, lyrics caches,
    // library song lists, or legacy catalog caches (preserving auth, onboarding, FX & zen_* prefs).
    final matchRegex = RegExp(
      r'stream|resolved|saavn|backend|cdn|zenify_search_|recommend|home_feed|explore_cache|lyrics_cache|zenify_suggest_less_|library_user_|zenify_artist_|zenify_track_',
      caseSensitive: false,
    );
    for (final k in p.getKeys().where((k) => matchRegex.hasMatch(k)).toList()) {
      await p.remove(k);
    }

    // 2) Image caches
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    try {
      await DefaultCacheManager().emptyCache();
    } catch (_) {}

    // 3) Native ExoPlayer cache, stream URL cache, InnerTube native cache & player config prefs
    try {
      await const MethodChannel('zenify/audio').invokeMethod('clearAllCaches');
    } catch (_) {}
    try {
      await const MethodChannel('zenify/innertube').invokeMethod('clearCache');
    } catch (_) {}

    // 4) Purge ALL old cached lyrics (both in-memory and SharedPreferences) so songs re-bind to fresh Better Lyrics & Unison word-level synced lyrics
    try {
      await LyricsService.instance.clearAllLyricsCache();
    } catch (_) {}

    // 5) Purge stale local song metadata, listen journals, replay indexes, and cached downloads
    try {
      final docDir = await getApplicationDocumentsDirectory();
      for (final name in const [
        'all_time_index.json',
        'listen_journal.jsonl',
        'track_meta_store.json',
        'achievements_ledger.json',
        'app_counters.json',
      ]) {
        final f = File('${docDir.path}/$name');
        if (await f.exists()) await f.delete();
      }
      final dlDir = Directory('${docDir.path}/downloads');
      if (await dlDir.exists()) {
        await dlDir.delete(recursive: true);
      }
    } catch (_) {}

    await p.setInt('cache_schema', kCacheSchema);
    if (kDebugMode)
      debugPrint(
        '[CacheMigration] Cache migration completed successfully (schema $kCacheSchema).',
      );
  } catch (e) {
    if (kDebugMode) debugPrint('[CacheMigration] Migration error: $e');
  }
}

Future<void> _clearNonUserCachesOnly(SharedPreferences p) async {
  InnerTubeTransport.instance.clearCache();
  InnerTubeService.instance.clearCache();
  ArtistService.clearCache(keepAvatars: false);
  ApiService.clearCache();
  CatalogDataSource.clear();
  StreamResolverService.instance.clearCache();

  for (final k in const [
    'zenify_yt_visitor_data',
    'innertube_visitor_data',
    'zenify_home_cache',
    'zenify_explore_cache',
    'zenify_recommendations_cache',
    'zenify_persisted_artist_avatars_v1',
    'search_recent_meta_v1',
  ]) {
    await p.remove(k);
  }

  final matchRegex = RegExp(
    r'stream|resolved|saavn|backend|cdn|zenify_search_|recommend|home_feed|explore_cache|lyrics_cache|zenify_artist_|zenify_track_',
    caseSensitive: false,
  );
  // Preserve listening history & play counts/time even if key contains zenify_track_
  const preservedKeys = {
    'zenify_track_play_counts_v1',
    'zenify_track_listened_ms_v1',
    'zenify_artist_play_counts_v1',
    'zenify_listening_history_v1',
    'zenify_listening_sessions_v1',
    'zenify_total_listening_ms_v1',
    'zenify_listen_journal_sync_offset_v1',
    'library_v1',
    'library_legacy_backup',
  };
  for (final k in p.getKeys().toList()) {
    if (preservedKeys.contains(k)) continue;
    if (matchRegex.hasMatch(k)) {
      await p.remove(k);
    }
  }

  PaintingBinding.instance.imageCache.clear();
  PaintingBinding.instance.imageCache.clearLiveImages();
  try {
    await DefaultCacheManager().emptyCache();
  } catch (_) {}
  try {
    final tmpDir = await getTemporaryDirectory();
    final thumbnails = Directory('${tmpDir.path}/device_art');
    if (await thumbnails.exists()) await thumbnails.delete(recursive: true);
  } catch (_) {}

  try {
    await const MethodChannel('zenify/audio').invokeMethod('clearAllCaches');
  } catch (_) {}
  try {
    await const MethodChannel('zenify/innertube').invokeMethod('clearCache');
  } catch (_) {}
  try {
    await LyricsService.instance.clearAllLyricsCache();
  } catch (_) {}
}
