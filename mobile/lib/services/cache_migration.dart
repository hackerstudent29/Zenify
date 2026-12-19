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

    // Even an old or missing schema can belong to a populated installation.
    // Never delete an offline library, journal, or account data on upgrade.
    await _clearNonUserCachesOnly(p);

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

  await clearDerivedPreferences(p);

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

@visibleForTesting
Future<void> clearDerivedPreferences(SharedPreferences prefs) async {
  const disposable = {
    'zenify_yt_visitor_data',
    'innertube_visitor_data',
    'zenify_home_cache',
    'zenify_explore_cache',
    'zenify_recommendations_cache',
    'zenify_persisted_artist_avatars_v1',
    'search_recent_meta_v1',
  };
  for (final key in prefs.getKeys()) {
    if (disposable.contains(key) || key.startsWith('lyrics_cache_')) {
      await prefs.remove(key);
    }
  }
}
