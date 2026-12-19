import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

import '../views/player/bleed_artwork.dart';
import 'api_service.dart';
import 'artist_service.dart';
import 'artwork_color_service.dart';
import 'innertube_service.dart';
import 'lyrics_service.dart';
import 'stream_resolver_service.dart';

class CacheService {
  CacheService._();

  static Future<int> temporaryBytes() async {
    final dir = await getTemporaryDirectory();
    if (!await dir.exists()) return 0;
    var bytes = 0;
    await for (final entry in dir.list(recursive: true, followLinks: false)) {
      if (entry is File) {
        try {
          bytes += await entry.length();
        } on FileSystemException {
          // A cache entry can disappear while the directory is scanned.
        }
      }
    }
    return bytes;
  }

  /// Clears registered disposable stores and leaves user data intact.
  static Future<void> clearAllMediaAndArtworkCache() async {
    ApiService.clearCache();
    InnerTubeService.instance.clearCache();
    StreamResolverService.instance.clearCache();
    BleedArtworkService.instance.clearCache();
    await ArtistService.clearPersistedArtworkCache();
    await ArtworkColorService.instance.clear();
    await LyricsService.instance.clearAllLyricsCache();

    await DefaultCacheManager().emptyCache();
    final dir = await getTemporaryDirectory();
    final thumbnails = Directory('${dir.path}/device_art');
    if (await thumbnails.exists()) await thumbnails.delete(recursive: true);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();

    await _clearNative('zenify/audio', 'clearAllCaches');
    await _clearNative('zenify/innertube', 'clearCache');
  }

  static Future<void> _clearNative(String channel, String method) async {
    try {
      await MethodChannel(channel).invokeMethod<void>(method);
    } on MissingPluginException {
      // Native cache is specific to Android.
    }
  }
}
