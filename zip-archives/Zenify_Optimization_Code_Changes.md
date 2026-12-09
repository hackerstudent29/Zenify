# Zenify battery, RAM and storage code changes

Base version: `zenify_mobile_bundle(1).zip`, app version `1.11.24+2038`.

Each section contains an actual unified diff against the updated bundle. Apply all sections together from the folder that contains `mobile/`.

Save this Markdown into that folder and run the following with Python 3 and Git. The command reads the original Markdown bytes and checks the combined patch before applying it.

```bash
python - <<'PYTHON'
from pathlib import Path
import re
import subprocess

document = Path("Zenify_Optimization_Code_Changes.md").read_bytes()
patch = b"".join(re.findall(rb"```diff\r?\n(.*?)^```", document, re.M | re.S))
assert patch.count(b"diff --git ") == 12, "Expected 12 file patches"
subprocess.run(["git", "apply", "--check", "-"], input=patch, check=True)
subprocess.run(["git", "apply", "-"], input=patch, check=True)
PYTHON
```

## Verification and remaining work

- The combined patch was checked and applied to a clean extraction of the named bundle. Flutter, Dart, and Android device verification were unavailable.
- Verify slow and broken HTTP ranges, process termination during a download, a cache clear with existing history and saved lyrics offsets, and repeated navigation between animated artist, album and player screens.
- Audio offload, explicit audio-only selection for hidden music videos, and a device-wide battery-saver policy still need Android integration and device testing. This patch also leaves dynamic cache-budget resizing, legacy orphan-file deletion, per-cache storage attribution, and journal migration open. Temporary directory usage is a filesystem measurement and excludes caches stored in preferences.
- Files with CRLF source line endings retain them in the diff. If an editor has rewritten the Markdown line endings, use the original download for the extraction command.

## `mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt`

Stops native spectrum processing when playback or foreground visibility ends.

```diff
diff --git a/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt b/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
index f58544b..9f1220c 100644
--- a/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
+++ b/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
@@ -1268,6 +1268,7 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
 
     private fun updateSpectrumTickerState() {
         val active = spectrumSink != null && isAppInForeground && player?.isPlaying == true
+        processor.hasSpectrumListener = active
         if (active) {
             if (!isSpectrumTickerActive) {
                 isSpectrumTickerActive = true
@@ -1300,12 +1301,10 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         EventChannel(b.binaryMessenger, "zenify/audio/spectrum").setStreamHandler(object : EventChannel.StreamHandler {
             override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                 spectrumSink = sink
-                processor.hasSpectrumListener = true
                 updateSpectrumTickerState()
             }
             override fun onCancel(args: Any?) {
                 spectrumSink = null
-                processor.hasSpectrumListener = false
                 updateSpectrumTickerState()
             }
         })
@@ -1376,6 +1375,7 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
 
     override fun onDetachedFromActivity() {
         isAppInForeground = false
+        updateSpectrumTickerState()
     }
 
     private fun emit(m: Map<String, Any?>) {
```

## `mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt`

Limits the clear command to the media cache and preserves WebView data.

```diff
diff --git a/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt b/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
index d998fa5..9ef6f6c 100644
--- a/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
+++ b/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
@@ -248,17 +248,6 @@ object YtDataSource {
                     cacheDir.deleteRecursively()
                 }
             }
-            // Clear headless WebView disk cache and DOM storage
-            try {
-                android.os.Handler(android.os.Looper.getMainLooper()).post {
-                    try {
-                        android.webkit.WebStorage.getInstance().deleteAllData()
-                        val webView = android.webkit.WebView(context.applicationContext)
-                        webView.clearCache(true)
-                        webView.destroy()
-                    } catch (_: Throwable) {}
-                }
-            } catch (_: Throwable) {}
         } catch (e: Throwable) {
             Log.w(TAG, "Failed clearing audio cache: ${e.message}")
         }
```

## `mobile/lib/services/artist_service.dart`

Bounds Apple artwork and biography maps and registers their persisted cache keys for clearing.

```diff
diff --git a/mobile/lib/services/artist_service.dart b/mobile/lib/services/artist_service.dart
index e15ab6c..600cd8b 100644
--- a/mobile/lib/services/artist_service.dart
+++ b/mobile/lib/services/artist_service.dart
@@ -242,9 +242,9 @@ class ArtistService {
             final key = k.toString().toLowerCase();
             final bio = v['bio']?.toString();
             final genre = v['genre']?.toString();
-            if (bio != null && bio.isNotEmpty) _appleBioCache[key] = bio;
+            if (bio != null && bio.isNotEmpty) _rememberArtwork(_appleBioCache, key, bio);
             if (genre != null && genre.isNotEmpty)
-              _appleGenreCache[key] = genre;
+              _rememberArtwork(_appleGenreCache, key, genre);
           }
         });
       }
@@ -334,6 +334,37 @@ class ArtistService {
     _inFlightAvatars.clear();
   }
 
+  static Future<void> clearPersistedArtworkCache() async {
+    clearCache(keepAvatars: false);
+    _avatarSaveTimer?.cancel();
+    _appleHeroSaveTimer?.cancel();
+    _appleVideoSaveTimer?.cancel();
+    _appleDetailsSaveTimer?.cancel();
+    _appleHeroCache.clear();
+    _appleArtistVideoCache.clear();
+    _appleAlbumVideoCache.clear();
+    _appleBioCache.clear();
+    _appleGenreCache.clear();
+    final prefs = await SharedPreferences.getInstance();
+    for (final key in [
+      _avatarCachePrefKey,
+      _appleHeroCachePrefKey,
+      _appleArtistVideoCachePrefKey,
+      _appleAlbumVideoCachePrefKey,
+      _appleDetailsCachePrefKey,
+    ]) {
+      await prefs.remove(key);
+    }
+  }
+
+  static void _rememberArtwork<T>(Map<String, T> cache, String key, T value) {
+    cache.remove(key);
+    cache[key] = value;
+    while (cache.length > 128) {
+      cache.remove(cache.keys.first);
+    }
+  }
+
   static String? getCachedAppleHero(String artistName) {
     final key = artistName.trim().toLowerCase();
     final v = _appleHeroCache[key];
@@ -546,7 +577,7 @@ class ArtistService {
         final decoded = jsonDecode(lookupRes.body);
         final results = (decoded is Map ? decoded['results'] : null) as List?;
         if (results == null || results.isEmpty) {
-          _appleHeroCache[key] = null;
+          _rememberArtwork(_appleHeroCache, key, null);
           return null;
         }
 
@@ -563,7 +594,7 @@ class ArtistService {
             ? (results.first as Map)['artistLinkUrl']?.toString()
             : null;
         if (artistLinkUrl == null || artistLinkUrl.isEmpty) {
-          _appleHeroCache[key] = null;
+          _rememberArtwork(_appleHeroCache, key, null);
           return null;
         }
 
@@ -614,7 +645,7 @@ class ArtistService {
                 !imgUrl.contains('Features') &&
                 !imgUrl.contains('ami-identity') &&
                 !imgUrl.contains('_cropped'))) {
-          _appleHeroCache[key] = null;
+          _rememberArtwork(_appleHeroCache, key, null);
           return null;
         }
 
@@ -623,7 +654,7 @@ class ArtistService {
           RegExp(r'/\d+x\d+cw\.(png|jpg|webp)$', caseSensitive: false),
           '/1200x1200cc.jpg',
         );
-        _appleHeroCache[key] = imgUrl;
+        _rememberArtwork(_appleHeroCache, key, imgUrl);
         _avatarCache[key] = imgUrl;
         _persistAppleHeroesDebounced();
         _persistAvatarsDebounced();
@@ -707,8 +738,8 @@ class ArtistService {
         final decoded = jsonDecode(lookupRes.body);
         final results = (decoded is Map ? decoded['results'] : null) as List?;
         if (results == null || results.isEmpty) {
-          _appleBioCache[key] = null;
-          _appleGenreCache[key] = null;
+          _rememberArtwork(_appleBioCache, key, null);
+          _rememberArtwork(_appleGenreCache, key, null);
           return (bio: null, genre: null);
         }
 
@@ -725,10 +756,10 @@ class ArtistService {
         final artistLinkUrl = matched?['artistLinkUrl']?.toString();
         final genre = matched?['primaryGenreName']?.toString().trim();
         if (genre != null && genre.isNotEmpty) {
-          _appleGenreCache[key] = genre;
+          _rememberArtwork(_appleGenreCache, key, genre);
         }
         if (artistLinkUrl == null || artistLinkUrl.isEmpty) {
-          _appleBioCache[key] = null;
+          _rememberArtwork(_appleBioCache, key, null);
           if (genre != null && genre.isNotEmpty)
             _persistAppleDetailsDebounced();
           return (bio: null, genre: genre);
@@ -778,11 +809,11 @@ class ArtistService {
           if (totalBytes > 1572864) break;
         }
 
-        _appleBioCache[key] = bio;
+        _rememberArtwork(_appleBioCache, key, bio);
         if (m3u8 != null &&
             m3u8.isNotEmpty &&
             !_appleArtistVideoCache.containsKey(key)) {
-          _appleArtistVideoCache[key] = m3u8;
+          _rememberArtwork(_appleArtistVideoCache, key, m3u8);
           _persistAppleVideosDebounced();
         }
         if ((bio != null && bio.isNotEmpty) ||
@@ -830,7 +861,7 @@ class ArtistService {
         final decoded = jsonDecode(lookupRes.body);
         final results = (decoded is Map ? decoded['results'] : null) as List?;
         if (results == null || results.isEmpty) {
-          _appleArtistVideoCache[key] = null;
+          _rememberArtwork(_appleArtistVideoCache, key, null);
           return null;
         }
         String? artistLinkUrl;
@@ -846,12 +877,12 @@ class ArtistService {
             ? (results.first as Map)['artistLinkUrl']?.toString()
             : null;
         if (artistLinkUrl == null || artistLinkUrl.isEmpty) {
-          _appleArtistVideoCache[key] = null;
+          _rememberArtwork(_appleArtistVideoCache, key, null);
           return null;
         }
 
         final m3u8 = await _extractMvodM3u8FromApplePage(artistLinkUrl);
-        _appleArtistVideoCache[key] = m3u8;
+        _rememberArtwork(_appleArtistVideoCache, key, m3u8);
         if (m3u8 != null && m3u8.isNotEmpty) {
           _persistAppleVideosDebounced();
         }
@@ -920,7 +951,7 @@ class ArtistService {
           }
         }
         if (results == null || results.isEmpty) {
-          _appleAlbumVideoCache[key] = null;
+          _rememberArtwork(_appleAlbumVideoCache, key, null);
           return null;
         }
 
@@ -947,12 +978,12 @@ class ArtistService {
             ? (results.first as Map)['collectionViewUrl']?.toString()
             : null;
         if (collectionUrl == null || collectionUrl.isEmpty) {
-          _appleAlbumVideoCache[key] = null;
+          _rememberArtwork(_appleAlbumVideoCache, key, null);
           return null;
         }
 
         final m3u8 = await _extractMvodM3u8FromApplePage(collectionUrl);
-        _appleAlbumVideoCache[key] = m3u8;
+        _rememberArtwork(_appleAlbumVideoCache, key, m3u8);
         if (m3u8 != null && m3u8.isNotEmpty) {
           _persistAppleVideosDebounced();
         }
```

## `mobile/lib/services/cache_service.dart`

Clears known temporary stores, preserves listening history and recents, and measures the temporary directory.

```diff
diff --git a/mobile/lib/services/cache_service.dart b/mobile/lib/services/cache_service.dart
index c6040f0..9e34249 100644
--- a/mobile/lib/services/cache_service.dart
+++ b/mobile/lib/services/cache_service.dart
@@ -1,76 +1,61 @@
 import 'package:flutter/painting.dart';
 import 'package:flutter/services.dart';
 import 'package:flutter_cache_manager/flutter_cache_manager.dart';
-import 'package:shared_preferences/shared_preferences.dart';
+import 'dart:io';
+
+import 'package:path_provider/path_provider.dart';
+import '../views/player/bleed_artwork.dart';
 
-import '../data/datasources/catalog_datasource.dart';
-import '../features/story_sharing/story_service.dart';
-import '../views/search/search_data_service.dart';
 import 'api_service.dart';
 import 'artist_service.dart';
 import 'innertube_service.dart';
-import 'listening_history_service.dart';
 import 'lyrics_service.dart';
 import 'stream_resolver_service.dart';
 
 class CacheService {
   CacheService._();
 
-  /// Completely clears all in-memory, disk image, lyrics, recommendation, and metadata
-  /// caches while strictly preserving user accounts, tokens, and saved libraries.
+  static Future<int> temporaryBytes() async {
+    final dir = await getTemporaryDirectory();
+    if (!await dir.exists()) return 0;
+    var bytes = 0;
+    await for (final entry in dir.list(recursive: true, followLinks: false)) {
+      if (entry is File) {
+        try {
+          bytes += await entry.length();
+        } on FileSystemException {
+          // A cache entry can disappear while the directory is scanned.
+        }
+      }
+    }
+    return bytes;
+  }
+
+  /// Clears registered disposable stores and leaves user data intact.
   static Future<void> clearAllMediaAndArtworkCache() async {
-    // 1. Clear in-memory service caches
-    ArtistService.clearCache();
     ApiService.clearCache();
     InnerTubeService.instance.clearCache();
-    CatalogDataSource.clear();
     StreamResolverService.instance.clearCache();
+    BleedArtworkService.instance.clearCache();
+    await ArtistService.clearPersistedArtworkCache();
+    await LyricsService.instance.clearAllLyricsCache();
+
+    await DefaultCacheManager().emptyCache();
+    final dir = await getTemporaryDirectory();
+    final thumbnails = Directory('${dir.path}/device_art');
+    if (await thumbnails.exists()) await thumbnails.delete(recursive: true);
+    PaintingBinding.instance.imageCache.clear();
+    PaintingBinding.instance.imageCache.clearLiveImages();
+
+    await _clearNative('zenify/audio', 'clearAllCaches');
+    await _clearNative('zenify/innertube', 'clearCache');
+  }
 
-    // 2. Clear all cached lyrics (both in-memory and SharedPreferences)
-    try {
-      await LyricsService.instance.clearAllLyricsCache();
-    } catch (_) {}
-
-    // 3. Clear disk image caches (cached_network_image / flutter_cache_manager)
-    try {
-      await DefaultCacheManager().emptyCache();
-      await StoryImageRenderer.cleanupOldTempStoryFiles();
-    } catch (_) {}
-
-    // 4. Clear Flutter in-memory decoded image cache, native ExoPlayer & InnerTube caches
-    try {
-      PaintingBinding.instance.imageCache.clear();
-      PaintingBinding.instance.imageCache.clearLiveImages();
-      await const MethodChannel('zenify/audio').invokeMethod('clearAllCaches');
-      await const MethodChannel('zenify/innertube').invokeMethod('clearCache');
-    } catch (_) {}
-
-    // 5. Clear search recents & listening/recommendation/stream history caches
-    try {
-      await SearchDataService.instance.clearRecents();
-      await ListeningHistoryService.instance.clearHistory();
-      final prefs = await SharedPreferences.getInstance();
-      final staleKeys = prefs.getKeys().where((k) =>
-          k.startsWith('zenify_search_') ||
-          k.startsWith('lyrics_cache_') ||
-          k.startsWith('stream_cache_') ||
-          k.startsWith('zenify_listening_') ||
-          k.startsWith('zenify_artist_') ||
-          k.startsWith('zenify_track_') ||
-          k.contains('recommend') ||
-          k.contains('explore_cache') ||
-          k.contains('home_feed') ||
-          k.contains('history') ||
-          k.contains('resolved_stream'));
-      for (final k in staleKeys.toList()) {
-        await prefs.remove(k);
-      }
-    } catch (_) {}
-
-    // 6. Re-initialize fresh HD catalog from YouTube Music InnerTube
+  static Future<void> _clearNative(String channel, String method) async {
     try {
-      await CatalogDataSource.initialize();
-    } catch (_) {}
+      await MethodChannel(channel).invokeMethod<void>(method);
+    } on MissingPluginException {
+      // Native cache is specific to Android.
+    }
   }
 }
-
```

## `mobile/lib/services/download_service.dart`

Validates HTTP byte ranges, falls back to a sequential streamed download, writes partial files and the index atomically, and measures offline files.

```diff
diff --git a/mobile/lib/services/download_service.dart b/mobile/lib/services/download_service.dart
index c56cdd9..19530c6 100644
--- a/mobile/lib/services/download_service.dart
+++ b/mobile/lib/services/download_service.dart
@@ -145,6 +145,33 @@ class DownloadService extends ChangeNotifier {
   int get totalDownloadedBytes =>
       _items.values.fold(0, (sum, item) => sum + item.fileSizeBytes);
 
+  Future<({int audio, int video, int other})> measureDiskUsage() async {
+    await init();
+    final dir = _downloadsDir;
+    if (dir == null || !await dir.exists()) {
+      return (audio: 0, video: 0, other: 0);
+    }
+    var audio = 0;
+    var video = 0;
+    var other = 0;
+    await for (final entry in dir.list(followLinks: false)) {
+      if (entry is! File) continue;
+      try {
+        final bytes = await entry.length();
+        if (entry.path.endsWith('.m4a')) {
+          audio += bytes;
+        } else if (entry.path.endsWith('.mp4')) {
+          video += bytes;
+        } else {
+          other += bytes;
+        }
+      } on FileSystemException {
+        // A file can be moved or removed during enumeration.
+      }
+    }
+    return (audio: audio, video: video, other: other);
+  }
+
   String get formattedTotalSize {
     final bytes = totalDownloadedBytes;
     if (bytes <= 0) return '0 MB';
@@ -251,7 +278,11 @@ class DownloadService extends ChangeNotifier {
     }
   }
 
-  Future<void> init() async {
+  Future<void>? _initialization;
+
+  Future<void> init() => _initialization ??= _initialize();
+
+  Future<void> _initialize() async {
     if (_initialized) return;
     try {
       final docDir = await getApplicationDocumentsDirectory();
@@ -260,6 +291,16 @@ class DownloadService extends ChangeNotifier {
         await _downloadsDir!.create(recursive: true);
       }
 
+      await for (final entry in _downloadsDir!.list(followLinks: false)) {
+        if (entry is File && entry.path.endsWith('.part')) {
+          try {
+            await entry.delete();
+          } on FileSystemException {
+            // Leave inaccessible files alone and continue loading downloads.
+          }
+        }
+      }
+
       final indexFile = File('${_downloadsDir!.path}/$_kIndexFile');
       if (await indexFile.exists()) {
         final content = await indexFile.readAsString();
@@ -309,7 +350,7 @@ class DownloadService extends ChangeNotifier {
             }
           }
           if (indexNeedsResave) {
-            unawaited(_saveIndex());
+            await _saveIndex();
           }
         }
       }
@@ -321,16 +362,21 @@ class DownloadService extends ChangeNotifier {
     }
   }
 
-  Future<void> _saveIndex() async {
+  final _indexWrites = _AsyncLock();
+
+  Future<void> _saveIndex() => _indexWrites.synchronized(() async {
+    final directory = _downloadsDir;
+    if (directory == null) return;
+    final indexFile = File('${directory.path}/$_kIndexFile');
+    final partial = File('${indexFile.path}.part');
     try {
-      if (_downloadsDir == null) return;
-      final indexFile = File('${_downloadsDir!.path}/$_kIndexFile');
-      final list = _items.values.map((s) => s.toJson()).toList();
-      await indexFile.writeAsString(jsonEncode(list));
-    } catch (e) {
-      debugPrint('[DownloadService] _saveIndex error: $e');
+      final list = _items.values.map((song) => song.toJson()).toList();
+      await partial.writeAsString(jsonEncode(list), flush: true);
+      await partial.rename(indexFile.path);
+    } finally {
+      if (await partial.exists()) await partial.delete();
     }
-  }
+  });
 
   void _applyHeaders(HttpClientRequest req, Map<String, String> headers) {
     if (headers.isNotEmpty) {
@@ -368,14 +414,63 @@ class DownloadService extends ChangeNotifier {
     required double endProgress,
     required String trackId,
     int? knownContentLength,
+  }) async {
+    final partial = File('${targetFile.path}.part');
+    try {
+      try {
+        await _downloadStream(
+          client: client,
+          url: url,
+          headers: headers,
+          targetFile: partial,
+          estimatedDurationSeconds: estimatedDurationSeconds,
+          startProgress: startProgress,
+          endProgress: endProgress,
+          trackId: trackId,
+          knownContentLength: knownContentLength,
+        );
+      } on FormatException {
+        await _downloadStream(
+          client: client,
+          url: url,
+          headers: headers,
+          targetFile: partial,
+          estimatedDurationSeconds: estimatedDurationSeconds,
+          startProgress: startProgress,
+          endProgress: endProgress,
+          trackId: trackId,
+          useRanges: false,
+        );
+      }
+      await partial.rename(targetFile.path);
+    } finally {
+      if (await partial.exists()) await partial.delete();
+    }
+  }
+
+  Future<void> _downloadStream({
+    required HttpClient client,
+    required String url,
+    required Map<String, String> headers,
+    required File targetFile,
+    required int estimatedDurationSeconds,
+    required double startProgress,
+    required double endProgress,
+    required String trackId,
+    int? knownContentLength,
+    bool useRanges = true,
   }) async {
     // 1. Send initial Range probe for chunk 0 (0 to _kChunkSize - 1)
     final probeReq = await client.getUrl(Uri.parse(url));
     _applyHeaders(probeReq, headers);
-    probeReq.headers.set(
-      HttpHeaders.rangeHeader,
-      'bytes=0-${_kChunkSize - 1}',
-    );
+    if (useRanges) {
+      probeReq.headers.set(
+        HttpHeaders.rangeHeader,
+        'bytes=0-${_kChunkSize - 1}',
+      );
+    } else {
+      probeReq.headers.removeAll(HttpHeaders.rangeHeader);
+    }
 
     var probeRes = await probeReq.close();
     if (probeRes.statusCode >= 400) {
@@ -398,29 +493,34 @@ class DownloadService extends ChangeNotifier {
               : 4000000);
 
       var receivedBytes = 0;
-      final sink = targetFile.openWrite(mode: FileMode.writeOnly);
+      final output = await targetFile.open(mode: FileMode.writeOnly);
       int lastNotifyMs = 0;
       double lastProgress = startProgress;
 
-      await for (final chunk in probeRes) {
-        sink.add(chunk);
-        receivedBytes += chunk.length;
-        final now = DateTime.now().millisecondsSinceEpoch;
-        if (now - lastNotifyMs >= 200) {
-          final fraction = (receivedBytes / contentLength).clamp(0.0, 1.0);
-          final p = startProgress + (endProgress - startProgress) * fraction;
-          if ((p - lastProgress) >= 0.04 || p >= (endProgress - 0.02)) {
-            lastNotifyMs = now;
-            lastProgress = p;
-            _downloadingProgress[trackId] = p;
-            notifyListeners();
+      try {
+        await for (final chunk in probeRes) {
+          await output.writeFrom(chunk);
+          receivedBytes += chunk.length;
+          final now = DateTime.now().millisecondsSinceEpoch;
+          if (now - lastNotifyMs >= 200) {
+            final fraction = (receivedBytes / contentLength).clamp(0.0, 1.0);
+            final p = startProgress + (endProgress - startProgress) * fraction;
+            if ((p - lastProgress) >= 0.04 || p >= (endProgress - 0.02)) {
+              lastNotifyMs = now;
+              lastProgress = p;
+              _downloadingProgress[trackId] = p;
+              notifyListeners();
+            }
           }
         }
-      }
-      await sink.flush();
-      await sink.close();
-      if (receivedBytes <= 0) {
-        throw Exception('Stream returned 0 bytes');
+        if (receivedBytes == 0 ||
+            (probeRes.contentLength > 0 &&
+                receivedBytes != probeRes.contentLength)) {
+          throw const FormatException('Incomplete media response');
+        }
+        await output.flush();
+      } finally {
+        await output.close();
       }
       return;
     }
@@ -436,17 +536,18 @@ class DownloadService extends ChangeNotifier {
       totalBytes = knownContentLength;
     }
 
-    final chunk0Builder = BytesBuilder(copy: false);
-    await for (final b in probeRes) {
-      chunk0Builder.add(b);
+    final firstLength = min(_kChunkSize, totalBytes);
+    if (!useRanges ||
+        probeRes.statusCode != HttpStatus.partialContent ||
+        totalBytes <= 0 ||
+        cr != 'bytes 0-${firstLength - 1}/$totalBytes') {
+      await probeRes.listen(null).cancel();
+      throw const FormatException('Invalid initial media range');
     }
-    final chunk0Bytes = chunk0Builder.takeBytes();
+    final chunk0Bytes = await _readRange(probeRes, firstLength);
 
-    // If totalBytes is unknown or single chunk covers everything
-    if (totalBytes <= 0 || chunk0Bytes.length >= totalBytes) {
+    if (chunk0Bytes.length == totalBytes) {
       await targetFile.writeAsBytes(chunk0Bytes, flush: true);
-      _downloadingProgress[trackId] = endProgress;
-      notifyListeners();
       return;
     }
 
@@ -488,15 +589,15 @@ class DownloadService extends ChangeNotifier {
                   'bytes=${task.start}-${task.end}',
                 );
                 final res = await req.close();
-                if (res.statusCode == 206 || res.statusCode == 200) {
-                  final bb = BytesBuilder(copy: false);
-                  await for (final b in res) {
-                    bb.add(b);
-                  }
-                  chunkBytes = bb.takeBytes();
-                } else {
-                  throw Exception('Chunk HTTP ${res.statusCode}');
+                final expectedRange = 'bytes ${task.start}-${task.end}/$totalBytes';
+                if (res.statusCode != HttpStatus.partialContent ||
+                    res.headers.value(HttpHeaders.contentRangeHeader) != expectedRange) {
+                  await res.listen(null).cancel();
+                  throw const FormatException('Server returned an invalid media range');
                 }
+                chunkBytes = await _readRange(res, task.end - task.start + 1);
+              } on FormatException {
+                rethrow;
               } catch (e) {
                 if (retries <= 0) rethrow;
                 await Future.delayed(const Duration(milliseconds: 150));
@@ -538,6 +639,20 @@ class DownloadService extends ChangeNotifier {
     }
   }
 
+  Future<Uint8List> _readRange(HttpClientResponse response, int expected) async {
+    final bytes = BytesBuilder(copy: false);
+    await for (final chunk in response) {
+      if (bytes.length + chunk.length > expected) {
+        throw const FormatException('Media range exceeded its declared size');
+      }
+      bytes.add(chunk);
+    }
+    if (bytes.length != expected) {
+      throw const FormatException('Media range ended early');
+    }
+    return bytes.takeBytes();
+  }
+
   /// Downloads a single track or music video at jet speed:
   /// Uses direct on-device stream resolution honoring [SettingsState.downloadAudioQuality]
   /// and [SettingsState.downloadVideoQuality], with direct streaming I/O.
@@ -557,6 +672,7 @@ class DownloadService extends ChangeNotifier {
 
     await init();
     if (_downloadsDir == null) return false;
+    if (isDownloaded(track.id) || isDownloading(track.id)) return true;
 
     _downloadingProgress[track.id] = 0.05;
     notifyListeners();
@@ -886,7 +1002,12 @@ class DownloadService extends ChangeNotifier {
       );
 
       _items[track.id] = song;
-      await _saveIndex();
+      try {
+        await _saveIndex();
+      } catch (_) {
+        _items.remove(track.id);
+        rethrow;
+      }
 
       _downloadingProgress.remove(track.id);
       notifyListeners();
```

## `mobile/lib/services/lyrics_service.dart`

Bounds decoded lyrics in RAM and sweeps expired persisted lyrics during initialization.

```diff
diff --git a/mobile/lib/services/lyrics_service.dart b/mobile/lib/services/lyrics_service.dart
index 1a735df..a275d07 100644
--- a/mobile/lib/services/lyrics_service.dart
+++ b/mobile/lib/services/lyrics_service.dart
@@ -1157,6 +1157,16 @@ class LyricsService {
   static String _cap(String s) =>
       s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
 
+  void _rememberLyrics(String key, LyricsResult result) {
+    final now = DateTime.now();
+    _memCache.removeWhere((_, entry) => !now.isBefore(entry.expires));
+    _memCache.remove(key);
+    _memCache[key] = (result: result, expires: now.add(_memCacheTtl));
+    while (_memCache.length > 32) {
+      _memCache.remove(_memCache.keys.first);
+    }
+  }
+
   /// Completely clears all in-memory and on-disk cached lyrics so tracks re-resolve
   /// fresh word-level / syllable synced lyrics from Better Lyrics & Unison.
   Future<void> clearAllLyricsCache() async {
@@ -1187,7 +1197,12 @@ class LyricsService {
           if (raw != null) {
             try {
               final json = jsonDecode(raw);
-              if (json is Map && json['synced'] != true) {
+              final cachedAt = json is Map ? json['cachedAt'] : null;
+              if (json is! Map ||
+                  json['synced'] != true ||
+                  cachedAt is! num ||
+                  DateTime.now().millisecondsSinceEpoch - cachedAt >
+                      _diskCacheTtl.inMilliseconds) {
                 await prefs.remove(k);
               }
             } catch (_) {
@@ -1213,10 +1228,7 @@ class LyricsService {
         audioCounterpart.id != track.id) {
       return fetchLyrics(audioCounterpart, force: force).then((res) {
         if (res != null && res.isNotEmpty) {
-          _memCache[track.id] = (
-            result: res,
-            expires: DateTime.now().add(_memCacheTtl),
-          );
+          _rememberLyrics(track.id, res);
           return res;
         }
         return _fetchDirectLyrics(track, force: force);
@@ -1353,10 +1365,7 @@ class LyricsService {
                   source: json['source'] ?? 'offline_cache',
                   rawLrc: rawLrc,
                 );
-                _memCache[cacheKey] = (
-                  result: result,
-                  expires: DateTime.now().add(_memCacheTtl),
-                );
+                _rememberLyrics(cacheKey, result);
                 if (kDebugMode) {
                   debugPrint('[LyricsFlow] DISK_CACHE_HIT key=$cacheKey source=${result.source}');
                 }
@@ -2720,10 +2729,7 @@ class LyricsService {
       source: source,
       rawLrc: rawLrc,
     );
-    _memCache[cacheKey] = (
-      result: result,
-      expires: DateTime.now().add(_memCacheTtl),
-    );
+    _rememberLyrics(cacheKey, result);
 
     // Cache persistently on disk only when synced
     if (synced) {
```

## `mobile/lib/services/settings_service.dart`

Uses a 128 MiB streaming-cache default for profiles without an existing saved limit.

```diff
diff --git a/mobile/lib/services/settings_service.dart b/mobile/lib/services/settings_service.dart
index dec0c55..e0626ea 100644
--- a/mobile/lib/services/settings_service.dart
+++ b/mobile/lib/services/settings_service.dart
@@ -238,7 +238,7 @@ class SettingsState extends ChangeNotifier {
   bool _downloadWifiOnly = false;
   bool get downloadWifiOnly => _downloadWifiOnly;
 
-  double _maxCacheGb = 0.25; // 0.1 to 1.0 GB live streaming cache cap
+  double _maxCacheGb = 0.125; // 0.1 to 1.0 GB live streaming cache cap
   double get maxCacheGb => _maxCacheGb;
 
   // ==================== CONTENT & REGION ====================
@@ -339,7 +339,7 @@ class SettingsState extends ChangeNotifier {
     _shareAnonymousErrors = _prefs.getBool('zen_share_errors') ?? true;
 
     _downloadWifiOnly = _prefs.getBool('zen_download_wifi_only') ?? false;
-    _maxCacheGb = _prefs.getDouble('zen_max_cache_gb') ?? 0.25;
+    _maxCacheGb = _prefs.getDouble('zen_max_cache_gb') ?? 0.125;
     const MethodChannel('zenify/audio').invokeMethod('setMaxCacheSize', {
       'bytes': (_maxCacheGb * 1024 * 1024 * 1024).round(),
     }).catchError((_) {});
```

## `mobile/lib/views/details/album_screen.dart`

Initializes decorative video when visible and releases its controller when hidden.

```diff
diff --git a/mobile/lib/views/details/album_screen.dart b/mobile/lib/views/details/album_screen.dart
index 0712662..70882b2 100644
--- a/mobile/lib/views/details/album_screen.dart
+++ b/mobile/lib/views/details/album_screen.dart
@@ -426,60 +426,54 @@ class _AlbumScreenState extends State<AlbumScreen>
     LibraryStore.instance.ensureLoaded();
     LibraryStore.instance.addListener(_onLibrary);
     _sc.addListener(_onScroll);
-    final mu = widget.motionUrl;
-    if (mu != null && mu.isNotEmpty) {
-      _initVideo(mu);
-    } else {
-      final cachedMotion = ArtistService.getCachedAlbumMotionVideo(
-        widget.albumTitle,
-        artist: widget.artistName,
-      );
-      if (cachedMotion != null && cachedMotion.isNotEmpty) {
-        _initVideo(cachedMotion);
-      } else {
-        unawaited(_loadAppleMusicMotionVideo());
-      }
-    }
     WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
   }
 
+  String? _decorativeVideoUrl;
+  bool _motionLookupStarted = false;
+
+  bool get _canShowMotion =>
+      !_reduceMotion && _appResumed && _heroVisible && _routeActive &&
+      (ModalRoute.of(context)?.isCurrent ?? true);
+
   Future<void> _loadAppleMusicMotionVideo() async {
-    final url = await ArtistService.instance.fetchAppleMusicAlbumMotionVideo(
-      widget.albumTitle,
-      artist: widget.artistName,
-    );
-    if (!mounted || url == null || url.isEmpty || _video != null) return;
-    await _initVideo(url);
+    _motionLookupStarted = true;
+    final url = widget.motionUrl ??
+        ArtistService.getCachedAlbumMotionVideo(widget.albumTitle, artist: widget.artistName) ??
+        await ArtistService.instance.fetchAppleMusicAlbumMotionVideo(widget.albumTitle, artist: widget.artistName);
+    if (!mounted || url == null || url.isEmpty) return;
+    _decorativeVideoUrl = url;
+    _syncMotion();
   }
 
-  /* ------------------------- living cover ------------------------ */
   Future<void> _initVideo(String url) async {
+    final controller = VideoPlayerController.networkUrl(
+      Uri.parse(url),
+      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
+    );
+    _video = controller;
     try {
-      final c = VideoPlayerController.networkUrl(
-        Uri.parse(url),
-        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
-      );
-      _video = c;
-      await c.initialize();
-      if (!mounted || _video != c) return;
-      await c.setLooping(true);
-      await c.setVolume(0);
-      if (!mounted || _video != c) return;
+      await controller.initialize();
+      if (!mounted || _video != controller) return;
+      await controller.setLooping(true);
+      if (!mounted || _video != controller) return;
+      await controller.setVolume(0);
+      if (!mounted || _video != controller) return;
+      await controller.play();
+      if (!mounted || _video != controller) return;
       setState(() => _videoReady = true);
-      _syncMotion();
     } catch (_) {
-      if (mounted) {
-        final failed = _video;
-        _video = null;
-        if (failed != null) await failed.dispose();
-      }
+      if (!mounted || _video != controller) return;
+      _video = null;
+      _decorativeVideoUrl = null;
+      await controller.dispose();
     }
   }
 
   void _onScroll() {
     final vis = _offset < _heroH * 0.8;
     if (vis != _heroVisible) {
-      _heroVisible = vis;
+      setState(() => _heroVisible = vis);
       _syncMotion();
     }
   }
@@ -501,19 +495,30 @@ class _AlbumScreenState extends State<AlbumScreen>
   /// off-screen; drift/breathing also rest while the finger is scrolling or app is backgrounded.
   void _syncMotion() {
     if (!mounted) return;
-    final canRun =
-        !_reduceMotion &&
-        _routeActive &&
-        _heroVisible &&
-        _appResumed &&
-        !_scrolling;
-    final v = _video;
-    if (v != null && _videoReady) {
-      if (canRun && !v.value.isPlaying) {
-        v.play();
-      } else if (!canRun && v.value.isPlaying) {
-        v.pause();
+    if (!_canShowMotion) {
+      final controller = _video;
+      if (controller != null) {
+        setState(() {
+          _video = null;
+          _videoReady = false;
+        });
+        unawaited(controller.dispose());
       }
+      return;
+    }
+    final video = _video;
+    if (_scrolling) {
+      if (video?.value.isPlaying == true) unawaited(video!.pause());
+      return;
+    }
+    if (video != null && _videoReady && !video.value.isPlaying) {
+      unawaited(video.play());
+    }
+    final url = _decorativeVideoUrl;
+    if (_video == null && url != null) {
+      unawaited(_initVideo(url));
+    } else if (!_motionLookupStarted) {
+      unawaited(_loadAppleMusicMotionVideo());
     }
   }
 
@@ -1398,8 +1403,10 @@ class _AlbumScreenState extends State<AlbumScreen>
     );
     final cover = _displayCoverUrl;
 
-    final reduce = MediaQuery.disableAnimationsOf(context);
-    final active = TickerMode.valuesOf(context).enabled;
+    final reduce = MediaQuery.disableAnimationsOf(context) ||
+        context.select<SettingsState, bool>((settings) => settings.reduceMotion);
+    final active = TickerMode.valuesOf(context).enabled &&
+        (ModalRoute.of(context)?.isCurrent ?? true);
     if (reduce != _reduceMotion || active != _routeActive) {
       _reduceMotion = reduce;
       _routeActive = active;
@@ -2224,7 +2231,7 @@ class _AlbumScreenState extends State<AlbumScreen>
           color: base,
           coverUrl: coverUrl,
           distance: heroH,
-          animate: _routeActive && _appResumed,
+          animate: _routeActive && _appResumed && _heroVisible,
         ),
       );
 
```

## `mobile/lib/views/details/artist_screen.dart`

Applies the same video lifecycle to artist heroes and stops off-screen mesh motion.

```diff
diff --git a/mobile/lib/views/details/artist_screen.dart b/mobile/lib/views/details/artist_screen.dart
index 9bdb25f..49e93bb 100644
--- a/mobile/lib/views/details/artist_screen.dart
+++ b/mobile/lib/views/details/artist_screen.dart
@@ -1633,56 +1633,49 @@ class _ArtistScreenState extends State<ArtistScreen>
     }
 
     _load();
-    final cachedArtistVideo = ArtistService.getCachedAppleArtistVideo(
-      widget.artistName,
-    );
-    if (cachedArtistVideo != null && cachedArtistVideo.isNotEmpty) {
-      _initHeroVideo(cachedArtistVideo);
-    } else {
-      unawaited(_loadAppleHeroVideo());
-    }
     LibraryStore.instance.ensureLoaded();
     LibraryStore.instance.addListener(_onLibrary);
     _sc.addListener(_onScroll);
     WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
   }
 
+  String? _decorativeVideoUrl;
+  bool _motionLookupStarted = false;
+
+  bool get _canShowMotion =>
+      !_reduceMotion && _appResumed && _heroVisible && _routeActive &&
+      (ModalRoute.of(context)?.isCurrent ?? true);
+
   Future<void> _loadAppleHeroVideo() async {
-    final url = await ArtistService.instance.fetchAppleMusicArtistMotionVideo(
-      widget.artistName,
-    );
-    if (!mounted || url == null || url.isEmpty || _heroVideo != null) return;
-    await _initHeroVideo(url);
+    _motionLookupStarted = true;
+    final url = ArtistService.getCachedAppleArtistVideo(widget.artistName) ??
+        await ArtistService.instance.fetchAppleMusicArtistMotionVideo(widget.artistName);
+    if (!mounted || url == null || url.isEmpty) return;
+    _decorativeVideoUrl = url;
+    _syncMotion();
   }
 
   Future<void> _initHeroVideo(String url) async {
+    final controller = VideoPlayerController.networkUrl(
+      Uri.parse(url),
+      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
+    );
+    _heroVideo = controller;
     try {
-      final c = VideoPlayerController.networkUrl(
-        Uri.parse(url),
-        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
-      );
-      _heroVideo = c;
-      await c.initialize();
-      if (!mounted || _heroVideo != c) {
-        await c.dispose();
-        return;
-      }
-      await c.setLooping(true);
-      await c.setVolume(0);
-      if (!mounted || _heroVideo != c) {
-        await c.dispose();
-        return;
-      }
+      await controller.initialize();
+      if (!mounted || _heroVideo != controller) return;
+      await controller.setLooping(true);
+      if (!mounted || _heroVideo != controller) return;
+      await controller.setVolume(0);
+      if (!mounted || _heroVideo != controller) return;
+      await controller.play();
+      if (!mounted || _heroVideo != controller) return;
       setState(() => _heroVideoReady = true);
-      _syncMotion();
     } catch (_) {
-      final failed = _heroVideo;
-      if (failed != null) {
-        _heroVideo = null;
-        try {
-          await failed.dispose();
-        } catch (_) {}
-      }
+      if (!mounted || _heroVideo != controller) return;
+      _heroVideo = null;
+      _decorativeVideoUrl = null;
+      await controller.dispose();
     }
   }
 
@@ -1710,7 +1703,7 @@ class _ArtistScreenState extends State<ArtistScreen>
   void _onScroll() {
     final vis = _offset < _heroH * .82;
     if (vis != _heroVisible) {
-      _heroVisible = vis;
+      setState(() => _heroVisible = vis);
       _syncMotion();
     }
   }
@@ -1735,15 +1728,30 @@ class _ArtistScreenState extends State<ArtistScreen>
     _live.stop();
     _stopTilt();
     _tilt.value = Offset.zero;
-    final v = _heroVideo;
-    if (v != null && _heroVideoReady) {
-      final shouldPlay =
-          !_reduceMotion && _appResumed && _heroVisible && _routeActive;
-      if (shouldPlay && !v.value.isPlaying) {
-        v.play();
-      } else if (!shouldPlay && v.value.isPlaying) {
-        v.pause();
+    if (!_canShowMotion) {
+      final controller = _heroVideo;
+      if (controller != null) {
+        setState(() {
+          _heroVideo = null;
+          _heroVideoReady = false;
+        });
+        unawaited(controller.dispose());
       }
+      return;
+    }
+    final video = _heroVideo;
+    if (_scrolling) {
+      if (video?.value.isPlaying == true) unawaited(video!.pause());
+      return;
+    }
+    if (video != null && _heroVideoReady && !video.value.isPlaying) {
+      unawaited(video.play());
+    }
+    final url = _decorativeVideoUrl;
+    if (_heroVideo == null && url != null) {
+      unawaited(_initHeroVideo(url));
+    } else if (!_motionLookupStarted) {
+      unawaited(_loadAppleHeroVideo());
     }
   }
 
@@ -2328,8 +2336,10 @@ class _ArtistScreenState extends State<ArtistScreen>
     final screenH = MediaQuery.sizeOf(context).height;
     final textScaler = MediaQuery.textScalerOf(context);
 
-    final reduce = MediaQuery.disableAnimationsOf(context);
-    final active = TickerMode.valuesOf(context).enabled;
+    final reduce = MediaQuery.disableAnimationsOf(context) ||
+        context.select<SettingsState, bool>((settings) => settings.reduceMotion);
+    final active = TickerMode.valuesOf(context).enabled &&
+        (ModalRoute.of(context)?.isCurrent ?? true);
     if (reduce != _reduceMotion || active != _routeActive) {
       _reduceMotion = reduce;
       _routeActive = active;
@@ -3419,7 +3429,7 @@ class _ArtistScreenState extends State<ArtistScreen>
           color: base,
           coverUrl: artistImg,
           distance: heroH,
-          animate: _routeActive && _appResumed && !_showBio,
+          animate: _routeActive && _appResumed && _heroVisible && !_showBio,
           maxDarken: .48,
         ),
       );
```

## `mobile/lib/views/player/bleed_artwork.dart`

Reduces large baked cover retention from 16 to four and caps decorative mesh repaint frequency.

```diff
diff --git a/mobile/lib/views/player/bleed_artwork.dart b/mobile/lib/views/player/bleed_artwork.dart
index 9e559e6..e7eff3f 100644
--- a/mobile/lib/views/player/bleed_artwork.dart
+++ b/mobile/lib/views/player/bleed_artwork.dart
@@ -85,7 +85,13 @@ class BleedArtworkService {
   BleedArtworkService._();
   static final BleedArtworkService instance = BleedArtworkService._();
 
-  static const int _maxEntries = 16;
+  static const int _maxEntries = 4;
+  static const int _maxMeshEntries = 24;
+
+  void clearCache() {
+    _cache.clear();
+    _meshCache.clear();
+  }
 
   // Evicted images are NOT disposed on purpose: a widget may still be drawing
   // them. They are small and released by the GC.
@@ -128,7 +134,7 @@ class BleedArtworkService {
   void _publishMesh(String key, ArtMeshField field) {
     _meshCache.remove(key);
     _meshCache[key] = field;
-    while (_meshCache.length > _maxEntries) {
+    while (_meshCache.length > _maxMeshEntries) {
       _meshCache.remove(_meshCache.keys.first);
     }
     for (final callback
@@ -793,8 +799,12 @@ class _BleedBackdropState extends State<BleedBackdrop>
 
   void _tick(Duration elapsed) {
     final last = _lastTick;
+    if (last == null) {
+      _lastTick = elapsed;
+      return;
+    }
+    if (elapsed - last < const Duration(microseconds: 33333)) return;
     _lastTick = elapsed;
-    if (last == null) return;
     // Do not catch up an entire backgrounded interval in one frame.
     final dt = ((elapsed - last).inMicroseconds / 1e6)
         .clamp(0.0, .10)
```

## `mobile/lib/views/player/player_shell.dart`

Defers motion artwork and mesh work until needed, uses one motion lookup path, and releases the decorative controller when inactive.

```diff
diff --git a/mobile/lib/views/player/player_shell.dart b/mobile/lib/views/player/player_shell.dart
index 0c1832c..5478bf9 100644
--- a/mobile/lib/views/player/player_shell.dart
+++ b/mobile/lib/views/player/player_shell.dart
@@ -1158,6 +1158,8 @@ class PlayerShellState extends State<PlayerShell>
   }
 
   void _ensureBleed() {
+    if ((!_open && _sheet.value <= 0.05) ||
+        !SettingsState.instance.fluidMeshBg) return;
     final url = _bleedUrl;
     if (url.isEmpty || _bleedArt?.key == url || _bakingUrl == url) return;
     if (_bakeFailed &&
@@ -1228,7 +1230,10 @@ class PlayerShellState extends State<PlayerShell>
     _trackKey = key;
     final trackId = track.id?.toString();
     _currentVideoTrackId = trackId;
-    _resolveTrackMotion(track);
+    if (_motionTrackId != trackId) {
+      _motionTrackId = null;
+      _motionUrl = null;
+    }
     final isLocalTrack =
         (track.source?.toString() == 'local') ||
         (trackId != null && trackId.startsWith('device_'));
@@ -2270,7 +2275,7 @@ class PlayerShellState extends State<PlayerShell>
     } catch (_) {
       isFullBleed = SettingsState.instance.fullBleedArtworkPlayer;
     }
-    if (!_isVideo && (_motionUrl?.isNotEmpty ?? false)) {
+    if (!_isVideo && !_reduceMotion && (_motionUrl?.isNotEmpty ?? false)) {
       isFullBleed = true;
     }
     final player = context.read<PlayerState>();
@@ -2309,6 +2314,11 @@ class PlayerShellState extends State<PlayerShell>
     }
 
     _syncTrack(track);
+    if (_open && _panel == _Panel.art && !_reduceMotion &&
+        (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
+            AppLifecycleState.resumed) {
+      _resolveTrackMotion(track);
+    }
     _ensureBleed();
     _syncPlaying(_playing);
 
@@ -2688,7 +2698,7 @@ class PlayerShellState extends State<PlayerShell>
             final land = size.width > size.height;
             final landVideo = land && _isVideo;
             final hasMotionCover =
-                !_isVideo && (_motionUrl?.isNotEmpty ?? false);
+                !_isVideo && !_reduceMotion && (_motionUrl?.isNotEmpty ?? false);
             final bleed = isFullBleed && !_isVideo;
             final mini = _miniGeo(safe).artRect(size, ar);
             // Landscape: video flies out to FULL SCREEN, normal songs to the
@@ -2730,7 +2740,7 @@ class PlayerShellState extends State<PlayerShell>
                   coverUrl: url,
                   isVideo: _isVideo,
                   videoFit: BoxFit.contain,
-                  motionActive: _sheet.value > 0.04,
+                  motionActive: _open && _panel == _Panel.art && !_reduceMotion,
                   motionUrl: _motionUrl,
                 );
 
@@ -3116,7 +3126,7 @@ class PlayerShellState extends State<PlayerShell>
                   // No alternate palette or panel-specific rendering mode.
                   // The service cache supplies the artwork-derived field.
                   fallbackColors: const [],
-                  flowEnabled: !_reduceMotion,
+                  flowEnabled: !_reduceMotion && _panel == _Panel.art && _motionUrl == null,
                   managedArtwork: true,
                 ),
               ),
@@ -5536,7 +5546,6 @@ class _TrackMediaView extends StatelessWidget {
       if (track == null) return CoverImage(coverUrl);
       return _AppleMotionTrackCover(
         key: ValueKey('motion_${track.id}'),
-        track: track,
         coverUrl: coverUrl,
         active: motionActive,
         motionUrl: motionUrl,
@@ -5610,13 +5619,11 @@ class _TrackMediaView extends StatelessWidget {
 class _AppleMotionTrackCover extends StatefulWidget {
   const _AppleMotionTrackCover({
     super.key,
-    required this.track,
     required this.coverUrl,
     this.active = true,
     this.motionUrl,
   });
 
-  final Track track;
   final String coverUrl;
   final bool active;
   final String? motionUrl;
@@ -5639,7 +5646,6 @@ class _AppleMotionTrackCoverState extends State<_AppleMotionTrackCover>
     WidgetsBinding.instance.addObserver(this);
     final lifecycle = WidgetsBinding.instance.lifecycleState;
     _appResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
-    _resolveMotion();
   }
 
   @override
@@ -5662,29 +5668,23 @@ class _AppleMotionTrackCoverState extends State<_AppleMotionTrackCover>
   @override
   void didUpdateWidget(covariant _AppleMotionTrackCover oldWidget) {
     super.didUpdateWidget(oldWidget);
-    if (oldWidget.track.id != widget.track.id) {
-      _disposeVideo();
-      _resolveMotion();
-    } else if (oldWidget.motionUrl != widget.motionUrl &&
-        widget.motionUrl != null &&
-        widget.motionUrl!.isNotEmpty &&
-        _vc == null) {
-      _resolveMotion();
-    } else if (oldWidget.active != widget.active) {
-      _syncPlayback();
+    if (oldWidget.motionUrl != widget.motionUrl) {
+      unawaited(_disposeVideo());
     }
+    _syncPlayback();
   }
 
   void _syncPlayback() {
-    final c = _vc;
-    if (c == null || !_ready || !c.value.isInitialized) return;
-    final shouldPlay =
-        _appResumed && _tickerActive && !_reduceMotion && widget.active;
-    if (shouldPlay && !c.value.isPlaying) {
-      c.play();
-    } else if (!shouldPlay && c.value.isPlaying) {
-      c.pause();
+    final url = widget.motionUrl;
+    final shouldPlay = _appResumed && _tickerActive && !_reduceMotion &&
+        widget.active && url != null && url.isNotEmpty;
+    if (!shouldPlay) {
+      if (_vc != null) {
+        setState(() => unawaited(_disposeVideo()));
+      }
+      return;
     }
+    if (_vc == null && url != null) unawaited(_resolveMotion(url));
   }
 
   Future<void> _disposeVideo() async {
@@ -5698,46 +5698,26 @@ class _AppleMotionTrackCoverState extends State<_AppleMotionTrackCover>
     }
   }
 
-  Future<void> _resolveMotion() async {
-    final t = widget.track;
-    final albumName = t.album.trim();
-    final queryTitle =
-        (albumName.isNotEmpty &&
-            albumName.toLowerCase() != 'single' &&
-            albumName.toLowerCase() != 'unknown album')
-        ? albumName
-        : t.title;
-    final url =
-        (widget.motionUrl?.isNotEmpty == true ? widget.motionUrl : null) ??
-        ArtistService.getCachedAlbumMotionVideo(queryTitle, artist: t.artist) ??
-        await ArtistService.instance.fetchAppleMusicAlbumMotionVideo(
-          queryTitle,
-          artist: t.artist,
-        );
-    if (!mounted || widget.track.id != t.id || url == null || url.isEmpty) {
-      return;
-    }
+  Future<void> _resolveMotion(String url) async {
+    final c = VideoPlayerController.networkUrl(
+      Uri.parse(url),
+      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
+    );
+    _vc = c;
     try {
-      final c = VideoPlayerController.networkUrl(
-        Uri.parse(url),
-        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
-      );
-      _vc = c;
       await c.initialize();
-      if (!mounted || _vc != c) {
-        await c.dispose();
-        return;
-      }
+      if (!mounted || _vc != c) return;
       await c.setLooping(true);
+      if (!mounted || _vc != c) return;
       await c.setVolume(0);
-      if (!mounted || _vc != c) {
-        await c.dispose();
-        return;
-      }
+      if (!mounted || _vc != c) return;
+      await c.play();
+      if (!mounted || _vc != c) return;
       setState(() => _ready = true);
-      _syncPlayback();
     } catch (_) {
-      await _disposeVideo();
+      if (mounted && _vc == c) {
+        setState(() => unawaited(_disposeVideo()));
+      }
     }
   }
 
```

## `mobile/lib/views/settings/settings_screen.dart`

Displays measured temporary and offline bytes and handles cache-clear failures.

```diff
diff --git a/mobile/lib/views/settings/settings_screen.dart b/mobile/lib/views/settings/settings_screen.dart
index 03d6640..d98b2e6 100644
--- a/mobile/lib/views/settings/settings_screen.dart
+++ b/mobile/lib/views/settings/settings_screen.dart
@@ -951,8 +951,24 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
     );
   }
 
-  void _showStorageManagement(BuildContext context) {
+  Future<void> _showStorageManagement(BuildContext context) async {
     final downloads = DownloadService.instance;
+    String formatBytes(int bytes) =>
+        '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
+    String temporarySize;
+    var offlineFiles = 'Size unavailable';
+    try {
+      final size = await downloads.measureDiskUsage();
+      offlineFiles = '${formatBytes(size.audio)} audio · '
+          '${formatBytes(size.video)} video · ${formatBytes(size.other)} other';
+    } catch (_) {}
+    try {
+      final bytes = await CacheService.temporaryBytes();
+      temporarySize = formatBytes(bytes);
+    } catch (_) {
+      temporarySize = 'Size unavailable';
+    }
+    if (!context.mounted) return;
     ZenDropdown.show(
       context: context,
       title: 'Storage Management',
@@ -964,9 +980,14 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
               '${downloads.downloadedCount} ${downloads.downloadedCount == 1 ? 'song' : 'songs'} (${downloads.formattedTotalSize})',
           icon: CupertinoIcons.arrow_down_circle,
         ),
-        const ZenDropdownItem(
-          title: 'Streaming & Artwork Cache',
-          subtitle: 'Temporary audio, lyrics and artwork files',
+        ZenDropdownItem(
+          title: 'Offline Files on Disk',
+          subtitle: offlineFiles,
+          icon: CupertinoIcons.folder,
+        ),
+        ZenDropdownItem(
+          title: 'Temporary Files',
+          subtitle: temporarySize,
           icon: CupertinoIcons.archivebox,
         ),
         ZenDropdownItem(
@@ -993,7 +1014,12 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
       icon: CupertinoIcons.trash,
     );
     if (ok && mounted) {
-      await CacheService.clearAllMediaAndArtworkCache();
+      try {
+        await CacheService.clearAllMediaAndArtworkCache();
+      } catch (_) {
+        if (mounted) appleToast(context, 'Some temporary files could not be cleared');
+        return;
+      }
       if (mounted) {
         appleToast(
           context,
```

