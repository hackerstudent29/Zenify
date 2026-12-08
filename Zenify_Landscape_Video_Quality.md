# Zenify landscape video quality and internet usage

This revision combines the landscape video quality picker, the three-dot playback format readout, and the internet usage fixes in one file.

## Changes

| Area | Behaviour |
|---|---|
| Landscape player | Uses the existing 52 dp control target and 46 dp surface. The dropdown offers maximum resolutions from 360p to 4320p. Resolves the new source while the current video plays and keeps the latest position and play or pause state at handoff. The picker is available for supported Android online videos. |
| Three-dot menu | Shows the active format from the player, including video resolution, codec, sample rate and bitrate where reported. |
| Audio settings | Adds separate Wi-Fi and metered audio limits. The stricter of the network limit and the general audio setting applies when a stream starts or is resolved again. Ultra Data Saver, Data Saver and Medium use ceilings of 60, 85 and 140 kbps. Capped resolution rejects unchecked CDN, proxy, native audio and muxed fallbacks. A source with no compliant format can fail to play. |
| Video settings | Rejects oversized Dart fallbacks and known oversized native results. The media data source uses each request's cap without modifying the global preference. Cache keys distinguish video variants. |
| Background video | Disables the Android video track while the app is backgrounded and enables it on return. A muxed stream can still transfer video bytes with audio. |
| Downloads | Treats metered Wi-Fi as ineligible for Wi-Fi-only downloads. Monitors the network roughly once per second during the download and cancels the active media transfer if Wi-Fi is lost. Retry after reconnecting. File downloads also use the separate audio and video preferences. |
| Browsing and lyrics | Skips speculative search and online queue prefetch on metered connections, gates decorative playback video, limits supported artist-hero URLs by artwork quality, and defers uncached lyrics until requested. Existing album and artist images serve as the static fallback for motion artwork. |

## Apply

Apply after `Zenify_Optimization_Code_Changes.md`. The artist bio patch may be applied separately. Save this file beside `mobile/` and keep the original Markdown line endings. Run this from the directory containing both the file and `mobile/`.

- Use the command as shown if you have only applied the optimization patch.
- If you already applied the previous six-file landscape quality patch, change the first line to `python - --from-landscape <<'PYTHON'` to apply just the newer changes.

```bash
python - <<'PYTHON'
from pathlib import Path
import re
import subprocess
import sys

document = Path("Zenify_Landscape_Video_Quality.md").read_bytes()
tag = b"incremental-diff" if "--from-landscape" in sys.argv else b"diff"
pattern = rb"^```" + tag + rb"\r?\n(.*?)^```"
patch = b"".join(re.findall(pattern, document, re.M | re.S))
assert patch, "No patch found in the Markdown"
subprocess.run(["git", "apply", "--check", "-"], input=patch, check=True)
subprocess.run(["git", "apply", "-"], input=patch, check=True)
PYTHON
```

## Verification

The full patch and the incremental upgrade were applied to their respective baselines and compared against the edited sources. Compatibility with the Artist Bio patch was checked for the full patch. Flutter and Android device testing were unavailable.

Test landscape quality switches while playing and paused, 360p fallback selection, a Wi-Fi-only video download across a network switch, and lyrics opened on metered data. Measure actual mobile data before and after. This revision does not automatically resume an interrupted download or replace a playing audio stream as soon as the network changes. Other features such as Room Together and history syncing keep their current behaviour.

## Full patch

### `mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt`

```diff
diff --git a/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt b/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
index 9f1220c..56e6083 100644
--- a/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
+++ b/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
@@ -98,4 +98,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
     private var pluginScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
     private var videoJob: Job? = null
+    private var useResolvedSource = false
     private val videoIds = ConcurrentHashMap.newKeySet<String>() // next tracks that want video
     @Volatile private var isCurrentVideo: Boolean = false
@@ -1662,5 +1663,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                 val attemptsForCurrent = if (retriedId == id) retriedCount else 0
                 val maxRetriesForTrack = if (resolveExhausted) 0 else 2
-                if (id != null && retryable && attemptsForCurrent < maxRetriesForTrack) {
+                if (!useResolvedSource && id != null && retryable && attemptsForCurrent < maxRetriesForTrack) {
                     retriedCount = attemptsForCurrent + 1
                     retriedId = id
@@ -1708,4 +1709,9 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         })
         p.playbackParameters = pending
+        if (!isAppInForeground) {
+            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
+                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true)
+                .build()
+        }
         player = p
         return p
@@ -1773,4 +1779,108 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
     }
 
+    private fun playbackFormat(): Map<String, Any?> {
+        val p = player ?: return emptyMap()
+        val audio = p.audioFormat
+        val video = p.videoFormat
+        return mapOf(
+            "audioMime" to audio?.sampleMimeType,
+            "audioBitrate" to audio?.bitrate,
+            "sampleRate" to audio?.sampleRate,
+            "videoWidth" to video?.width,
+            "videoHeight" to video?.height,
+            "videoBitrate" to video?.bitrate,
+        )
+    }
+
+    private fun changeCurrentVideoQuality(
+        expectedId: String,
+        maxHeight: Int,
+        result: MethodChannel.Result,
+        resolvedUrls: Triple<String, String, Map<String, String>>? = null,
+    ) {
+        val p = player
+        val id = currentMediaId
+        if (p == null || id != expectedId || !isCurrentVideo ||
+            !expectedId.matches(Regex("[A-Za-z0-9_-]{11}"))) {
+            result.success(false)
+            return
+        }
+        val generation = playGeneration.get()
+        pluginScope.launch {
+            val urls = resolvedUrls ?: try {
+                val stream = withTimeoutOrNull(16_000) {
+                    YtEngine.resolve(
+                        expectedId,
+                        wantVideo = true,
+                        maxVideoHeight = maxHeight,
+                        allowHls = false,
+                    )
+                }
+                val url = stream?.videoUrl
+                if (stream != null && !url.isNullOrBlank() &&
+                    (stream.videoHeight ?: 0) in 1..maxHeight) {
+                    Triple(stream.url, url, stream.headers)
+                } else {
+                    null
+                }
+            } catch (e: CancellationException) {
+                throw e
+            } catch (_: Exception) {
+                null
+            }
+            withContext(Dispatchers.Main) {
+                val factory = sourceFactory
+                if (playGeneration.get() != generation || player !== p ||
+                    currentMediaId != expectedId || !isCurrentVideo ||
+                    urls == null || factory == null) {
+                    result.success(false)
+                    return@withContext
+                }
+                val (audioUrl, videoUrl, headers) = urls
+                try {
+                    val metadata = p.mediaMetadata
+                    fun item(url: String) = MediaItem.Builder()
+                        .setMediaId(expectedId)
+                        .setUri(Uri.parse(url))
+                        .setCustomCacheKey("$expectedId#quality#$url")
+                        .setMediaMetadata(metadata)
+                        .setTag("video")
+                        .build()
+
+                    val videoSource = factory.createMediaSource(item(videoUrl))
+                    val replacement = if (audioUrl != videoUrl) {
+                        MergingMediaSource(
+                            false,
+                            true,
+                            videoSource,
+                            factory.createMediaSource(item(audioUrl)),
+                        )
+                    } else {
+                        videoSource
+                    }
+                    val position = p.currentPosition.coerceAtLeast(0L)
+                    val playWhenReady = p.playWhenReady
+                    val upcoming = (p.currentMediaItemIndex + 1 until p.mediaItemCount)
+                        .map { p.getMediaItemAt(it) }
+                    videoJob?.cancel()
+                    playGeneration.incrementAndGet()
+                    activeHeaders = headers
+                    useResolvedSource = true
+                    // The landscape viewport may have inherited a mini-player size limit.
+                    p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
+                        .clearVideoSizeConstraints()
+                        .build()
+                    p.setMediaSource(replacement, position)
+                    if (upcoming.isNotEmpty()) p.addMediaItems(upcoming)
+                    p.prepare()
+                    p.playWhenReady = playWhenReady
+                    result.success(true)
+                } catch (e: Exception) {
+                    result.error("VIDEO_QUALITY", e.message, null)
+                }
+            }
+        }
+    }
+
     private fun startVideoUpgrade(mediaId: String, md: MediaMetadata) {
         if (mediaId.startsWith("/") || mediaId.startsWith("file://") || mediaId.startsWith("content://")) {
@@ -1778,8 +1888,9 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         }
         val gen = playGeneration.get()
+        val maxHeight = YtEngine.videoMaxHeight
         videoJob?.cancel()
         videoJob = pluginScope.launch {
             val r = try {
-                withTimeoutOrNull(20_000) { YtEngine.resolve(mediaId, wantVideo = true) }
+                withTimeoutOrNull(20_000) { YtEngine.resolve(mediaId, wantVideo = true, maxVideoHeight = maxHeight) }
             } catch (e: CancellationException) {
                 throw e
@@ -1793,5 +1904,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                 val vu = r?.videoUrl
                 val mf = sourceFactory
-                if (r == null || vu.isNullOrBlank() || mf == null) {
+                if (r == null || vu.isNullOrBlank() || mf == null || (r.videoHeight ?: 0) > maxHeight) {
                     emit(mapOf("type" to "videoUnavailable")); return@withContext
                 }
@@ -1975,4 +2086,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
             emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
             val videoItem = MediaItem.Builder()
+                .setMediaId(mediaId.orEmpty())
                 .setUri(toUri(videoUrl))
                 .apply {
@@ -1980,5 +2092,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                     } else if (!mediaId.isNullOrBlank() && !isLocal(videoUrl)) {
-                        setCustomCacheKey("$mediaId#v")
+                        setCustomCacheKey("$mediaId#v#$videoUrl")
                     }
                 }
@@ -1987,4 +2099,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                 .build()
             val audioItem = MediaItem.Builder()
+                .setMediaId(mediaId.orEmpty())
                 .setUri(toUri(url))
                 .apply {
@@ -1992,5 +2105,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                     } else if (!mediaId.isNullOrBlank() && !isLocal(url)) {
-                        setCustomCacheKey(mediaId)
+                        setCustomCacheKey("$mediaId#a#$url")
                     }
                 }
@@ -2019,4 +2132,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
             val targetHls = isHlsUrl(url)
             val mediaItem = MediaItem.Builder()
+                .setMediaId(mediaId.orEmpty())
                 .setUri(toUri(url))
                 .apply {
@@ -2024,5 +2138,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                     } else if (!mediaId.isNullOrBlank() && !isLocal(url)) {
-                        setCustomCacheKey(if (wantsVideo) "$mediaId#v" else mediaId)
+                        setCustomCacheKey("$mediaId#${if (wantsVideo) "v" else "a"}#$url")
                     }
                 }
@@ -2112,5 +2226,7 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     val isDirectLocalUrl = !url.isNullOrBlank() &&
                         (url.startsWith("/") || url.startsWith("file://") || url.startsWith("content://"))
-                    if (!mediaId.isNullOrBlank() && !isDirectLocalUrl) {
+                    val useResolvedUrl = call.argument<Boolean>("useResolvedUrl") == true
+                    useResolvedSource = useResolvedUrl
+                    if (!mediaId.isNullOrBlank() && !isDirectLocalUrl && !useResolvedUrl) {
                         playMediaId(
                             mediaId = mediaId,
@@ -2201,4 +2317,22 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     result.success(null)
                 }
+                "getPlaybackFormat" -> result.success(playbackFormat())
+                "changeCurrentVideoQuality" -> {
+                    val height = call.argument<Int>("maxHeight") ?: 0
+                    val mediaId = call.argument<String>("mediaId").orEmpty()
+                    if (height !in setOf(360, 480, 720, 1080, 1440, 2160, 4320)) {
+                        result.success(false)
+                    } else {
+                        val audioUrl = call.argument<String>("audioUrl")
+                        val videoUrl = call.argument<String>("videoUrl")
+                        val headers = call.argument<Map<String, String>>("headers").orEmpty()
+                        val urls = if (!audioUrl.isNullOrBlank() && !videoUrl.isNullOrBlank()) {
+                            Triple(audioUrl, videoUrl, headers)
+                        } else {
+                            null
+                        }
+                        changeCurrentVideoQuality(mediaId, height, result, urls)
+                    }
+                }
                 "setVideoQuality" -> {
                     val quality = call.argument<String>("quality") ?: "720p"
@@ -2352,4 +2486,9 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     isAppInForeground = call.argument<Boolean>("isForeground") ?: true
                     player?.let { p ->
+                        if (wasForeground != isAppInForeground) {
+                            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
+                                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, !isAppInForeground)
+                                .build()
+                        }
                         if (!wasForeground && isAppInForeground) {
                             emitState()
@@ -2436,11 +2575,13 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     result.success(null)
                 }
-                "isWifiConnected" -> {
+                "isWifiConnected", "isMeteredConnection" -> {
                     val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager
-                    val activeNetwork = cm?.activeNetwork
-                    val caps = cm?.getNetworkCapabilities(activeNetwork)
+                    val caps = cm?.let { it.getNetworkCapabilities(it.activeNetwork) }
+                    val unmetered = caps?.hasCapability(
+                        android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED
+                    ) == true
                     val isWifi = caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true ||
-                                 caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) == true
-                    result.success(isWifi)
+                        caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) == true
+                    result.success(if (call.method == "isWifiConnected") isWifi && unmetered else !unmetered)
                 }
                 "setLoudnessDb" -> {
```

### `mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt`

```diff
diff --git a/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt b/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
index 9ef6f6c..e7fa59c 100644
--- a/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
+++ b/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
@@ -315,9 +315,8 @@ object YtDataSource {
                 val qualityParam = uri.getQueryParameter("q") ?: YtEngine.currentQuality
                 val vqParam = uri.getQueryParameter("vq")?.toIntOrNull()
-                if (vqParam != null && vqParam > 0) {
-                    YtEngine.videoMaxHeight = vqParam
-                }
+                val maxVideoHeight = vqParam?.takeIf { it > 0 }
+                val limit = maxVideoHeight ?: YtEngine.videoMaxHeight
                 val resolved = try {
-                    runBlocking { YtEngine.resolve(videoId, wantVideo = wantVideo, quality = qualityParam) }
+                    runBlocking { YtEngine.resolve(videoId, wantVideo = wantVideo, quality = qualityParam, maxVideoHeight = maxVideoHeight) }
                 } catch (e: InterruptedException) {
                     throw java.io.InterruptedIOException("resolve interrupted")
@@ -326,5 +325,5 @@ object YtDataSource {
                 } catch (e: Throwable) {
                     try {
-                        runBlocking { YtEngine.resolve(videoId, force = true, wantVideo = wantVideo, quality = qualityParam) }
+                        runBlocking { YtEngine.resolve(videoId, force = true, wantVideo = wantVideo, quality = qualityParam, maxVideoHeight = maxVideoHeight) }
                     } catch (e2: Throwable) {
                         throw java.io.IOException("resolve failed: ${e2.message}", e2)
@@ -332,4 +331,7 @@ object YtDataSource {
                 }
                 onResolved?.invoke(videoId, resolved)
+                if (isVideoUri && (resolved.videoHeight ?: 0) > limit) {
+                    throw java.io.IOException("Resolved video exceeds the selected maximum height")
+                }
                 val targetUrl = if (isVideoUri && !resolved.videoUrl.isNullOrBlank()) {
                     resolved.videoUrl
@@ -338,8 +340,9 @@ object YtDataSource {
                 }
                 val headers = resolved.headers.ifEmpty { StreamHeaders.forClient(resolved.client) }
-                val cacheKey = if ((resolved.itag ?: 0) > 0) {
-                    "${videoId}${if (isVideoUri) "#v" else ""}#${resolved.itag}"
+                val cacheKey = if (isVideoUri) {
+                    val videoVariant = Uri.parse(targetUrl).getQueryParameter("itag") ?: targetUrl
+                    "$videoId#v#${resolved.videoHeight ?: limit}#$videoVariant"
                 } else {
-                    "${videoId}${if (isVideoUri) "#v" else ""}"
+                    "$videoId#a#${resolved.itag ?: qualityParam}"
                 }
                 dataSpec.buildUpon()
```

### `mobile/lib/design_system/widgets/zen_dropdown.dart`

```diff
diff --git a/mobile/lib/design_system/widgets/zen_dropdown.dart b/mobile/lib/design_system/widgets/zen_dropdown.dart
index ef0daf1..647e7c6 100644
--- a/mobile/lib/design_system/widgets/zen_dropdown.dart
+++ b/mobile/lib/design_system/widgets/zen_dropdown.dart
@@ -236,8 +236,13 @@ class ZenDropdown {
     List<ZenDropdownItem>? extraItems,
     bool landscape = false,
+    String? playbackQuality,
   }) {
     if (track != null &&
         (track.source == 'local' || track.id.startsWith('device_'))) {
-      return DeviceScreen.showOfflineTrackMenu(context, track);
+      return DeviceScreen.showOfflineTrackMenu(
+        context,
+        track,
+        playbackQuality: playbackQuality,
+      );
     }
     HapticFeedback.mediumImpact();
@@ -286,4 +291,5 @@ class ZenDropdown {
       initialLiked: isLiked,
       extraItems: extraItems,
+      playbackQuality: playbackQuality,
       isLandscape: isLandscape,
     );
@@ -576,4 +582,5 @@ class _TrackActionSheetContent extends StatefulWidget {
     this.initialLiked,
     this.extraItems,
+    this.playbackQuality,
     this.isLandscape = false,
   });
@@ -597,4 +604,5 @@ class _TrackActionSheetContent extends StatefulWidget {
   final bool? initialLiked;
   final List<ZenDropdownItem>? extraItems;
+  final String? playbackQuality;
   final bool isLandscape;
 
@@ -1167,4 +1175,15 @@ class _TrackActionSheetContentState extends State<_TrackActionSheetContent> {
                   ),
                 ),
+                if (widget.playbackQuality case final quality?) ...[
+                  const SizedBox(height: 4),
+                  Text(
+                    'Playback quality · $quality',
+                    style: const TextStyle(
+                      fontFamily: 'SF Pro',
+                      fontSize: 12,
+                      color: Colors.white70,
+                    ),
+                  ),
+                ],
               ],
             ),
```

### `mobile/lib/services/artist_service.dart`

```diff
diff --git a/mobile/lib/services/artist_service.dart b/mobile/lib/services/artist_service.dart
index 600cd8b..fd49c70 100644
--- a/mobile/lib/services/artist_service.dart
+++ b/mobile/lib/services/artist_service.dart
@@ -9,4 +9,5 @@ import '../utils/media_normalizer.dart';
 import 'innertube_service.dart';
 import 'user_preferences_service.dart';
+import 'zen_player.dart' show AudioPlayer;
 
 typedef YTArtistCard = ({
@@ -841,4 +842,5 @@ class ArtistService {
     if (clean.isEmpty) return null;
     final key = clean.toLowerCase();
+    if (await AudioPlayer.isMeteredConnection()) return null;
     await ensureAvatarsLoaded();
     if (_appleArtistVideoCache.containsKey(key)) {
@@ -912,4 +914,5 @@ class ArtistService {
     final cleanArtist = MediaNormalizer.formatArtists(artist ?? '').trim();
     final key = '${cleanTitle.toLowerCase()}|${cleanArtist.toLowerCase()}';
+    if (await AudioPlayer.isMeteredConnection()) return null;
     await ensureAvatarsLoaded();
     if (_appleAlbumVideoCache.containsKey(key)) {
```

### `mobile/lib/services/download_service.dart`

```diff
diff --git a/mobile/lib/services/download_service.dart b/mobile/lib/services/download_service.dart
index 19530c6..f28da99 100644
--- a/mobile/lib/services/download_service.dart
+++ b/mobile/lib/services/download_service.dart
@@ -687,5 +687,18 @@ class DownloadService extends ChangeNotifier {
 
     HttpClient? httpClient;
+    Timer? networkMonitor;
+    var checkingNetwork = false;
+    var lostAllowedNetwork = false;
+    final wifiOnly = SettingsState.instance.downloadWifiOnly;
+    Future<void> checkDownloadNetwork() async {
+      if (lostAllowedNetwork ||
+          (wifiOnly && !await ZenPlayer.instance.isWifiConnected())) {
+        lostAllowedNetwork = true;
+        throw const SocketException('Wi-Fi-only download lost its network');
+      }
+    }
+
     try {
+      await checkDownloadNetwork();
       final dlAudioQuality = SettingsState.instance.downloadAudioQuality;
       final dlVideoQuality = SettingsState.instance.downloadVideoQuality;
@@ -697,4 +710,18 @@ class DownloadService extends ChangeNotifier {
         ..idleTimeout = const Duration(seconds: 20);
 
+      if (wifiOnly) {
+        networkMonitor = Timer.periodic(const Duration(seconds: 1), (_) async {
+          if (checkingNetwork || lostAllowedNetwork) return;
+          checkingNetwork = true;
+          try {
+            await checkDownloadNetwork();
+          } on SocketException {
+            httpClient?.close(force: true);
+          } finally {
+            checkingNetwork = false;
+          }
+        });
+      }
+
       String audioPath = audioFile.path;
       String? videoPath;
@@ -710,4 +737,5 @@ class DownloadService extends ChangeNotifier {
         if (coverTargetUrl.isNotEmpty && coverTargetUrl.startsWith('http')) {
           try {
+            await checkDownloadNetwork();
             final imgRes = await http
                 .get(Uri.parse(coverTargetUrl))
@@ -724,4 +752,5 @@ class DownloadService extends ChangeNotifier {
           : () async {
               try {
+                await checkDownloadNetwork();
                 final lyrics = await LyricsService.instance
                     .fetchLyrics(track)
@@ -817,4 +846,5 @@ class DownloadService extends ChangeNotifier {
         })?> Function()>[
           () async {
+            if (SettingsState.audioBitrateCeiling(dlAudioQuality) != null) return null;
             final n = await InnerTubeService.instance.getStreamUrl(
               cleanVideoId,
@@ -824,5 +854,6 @@ class DownloadService extends ChangeNotifier {
               allowHls: false,
             );
-            if (n == null) return null;
+            if (n == null || (n.videoHeight ?? 0) < 1 ||
+                n.videoHeight! > targetMaxH) return null;
             return (
               audioUrl: n.url,
@@ -837,4 +868,5 @@ class DownloadService extends ChangeNotifier {
               cleanVideoId,
               quality: dlVideoQuality,
+              audioQuality: dlAudioQuality,
               preferMuxed: false,
             );
@@ -852,4 +884,5 @@ class DownloadService extends ChangeNotifier {
               cleanVideoId,
               quality: dlVideoQuality,
+              audioQuality: dlAudioQuality,
               preferMuxed: true,
             );
@@ -907,8 +940,10 @@ class DownloadService extends ChangeNotifier {
 
         // Step A: Try Android native InnerTube channel with user's download quality
-        final resolvedNative = await InnerTubeService.instance.getStreamUrl(
-          cleanVideoId,
-          quality: dlAudioQuality,
-        );
+        final resolvedNative = SettingsState.audioBitrateCeiling(dlAudioQuality) == null
+            ? await InnerTubeService.instance.getStreamUrl(
+                cleanVideoId,
+                quality: dlAudioQuality,
+              )
+            : null;
         if (resolvedNative != null && resolvedNative.url.isNotEmpty) {
           streamUrl = resolvedNative.url;
@@ -925,4 +960,5 @@ class DownloadService extends ChangeNotifier {
           if (directStream != null && directStream.url.isNotEmpty) {
             streamUrl = directStream.url;
+            streamHeaders = directStream.headers;
           }
         }
@@ -936,4 +972,5 @@ class DownloadService extends ChangeNotifier {
           if (directStream != null && directStream.url.isNotEmpty) {
             streamUrl = directStream.url;
+            streamHeaders = directStream.headers;
           }
         }
@@ -941,4 +978,7 @@ class DownloadService extends ChangeNotifier {
         // Step D: Fallback to proxy only if on-device resolution completely fails
         if (streamUrl == null || streamUrl.isEmpty) {
+          if (SettingsState.audioBitrateCeiling(dlAudioQuality) != null) {
+            throw StateError('No stream meets the download audio limit');
+          }
           final watch = 'https://www.youtube.com/watch?v=$cleanVideoId';
           streamUrl =
@@ -974,4 +1014,5 @@ class DownloadService extends ChangeNotifier {
 
       savedLyricsPath = await lyricsDownloadFuture;
+      await checkDownloadNetwork();
 
       final totalSongBytes =
@@ -1019,4 +1060,5 @@ class DownloadService extends ChangeNotifier {
       return true;
     } catch (e) {
+      networkMonitor?.cancel();
       debugPrint('[DownloadService] download failed for ${track.id}: $e');
       if (httpClient != null) {
@@ -1032,4 +1074,6 @@ class DownloadService extends ChangeNotifier {
       notifyListeners();
       return false;
+    } finally {
+      networkMonitor?.cancel();
     }
   }
```

### `mobile/lib/services/player_state.dart`

```diff
diff --git a/mobile/lib/services/player_state.dart b/mobile/lib/services/player_state.dart
index 9c05cea..ac057ab 100644
--- a/mobile/lib/services/player_state.dart
+++ b/mobile/lib/services/player_state.dart
@@ -99,4 +99,80 @@ class PlayerState extends ChangeNotifier
   final ValueNotifier<Size> videoSizeNotifier = ValueNotifier<Size>(Size.zero);
 
+  bool get canChangeCurrentVideoQuality {
+    final track = _currentTrack;
+    if (track == null || !track.isVideo || _isLocalDeviceTrack(track) ||
+        kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
+      return false;
+    }
+    final id = track.id.replaceFirst('yt-', '');
+    return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) &&
+        DownloadService.instance.getLocalVideoPath(track.id) == null &&
+        DownloadService.instance.getLocalAudioPath(track.id) == null;
+  }
+
+  Future<bool> changeCurrentVideoQuality(int maxHeight) async {
+    final track = _currentTrack;
+    final token = _playToken;
+    if (track == null || !canChangeCurrentVideoQuality) return false;
+    final quality = await SettingsState.instance.effectiveAudioQuality();
+    if (token != _playToken || _disposed) return false;
+    final mediaId = track.id.replaceFirst('yt-', '');
+    if (SettingsState.audioBitrateCeiling(quality) == null) {
+      return _audioPlayer.changeCurrentVideoQuality(mediaId, maxHeight);
+    }
+    final streams = await StreamResolverService.instance.resolveVideoStreams(
+      mediaId,
+      quality: '${maxHeight}p',
+      audioQuality: quality,
+    );
+    final videoUrl = streams?.videoUrl;
+    if (token != _playToken || _disposed || streams == null ||
+        videoUrl == null || videoUrl.isEmpty) return false;
+    return _audioPlayer.changeCurrentVideoQuality(
+      mediaId,
+      maxHeight,
+      audioUrl: streams.audioUrl,
+      videoUrl: videoUrl,
+      headers: streams.headers,
+    );
+  }
+
+  Future<String?> currentPlaybackQuality() async {
+    final token = _playToken;
+    final format = await _audioPlayer.getPlaybackFormat();
+    if (format == null || token != _playToken || _disposed) return null;
+    int valid(String key) {
+      final value = (format[key] as num?)?.round() ?? 0;
+      return value > 0 ? value : 0;
+    }
+
+    final w = valid('videoWidth');
+    final h = valid('videoHeight');
+    final videoBitrate = valid('videoBitrate');
+    final audioBitrate = valid('audioBitrate');
+    final sampleRate = valid('sampleRate');
+    final mime = format['audioMime'] as String?;
+    final codec = switch (mime) {
+      'audio/mp4a-latm' => 'AAC',
+      'audio/opus' => 'Opus',
+      'audio/flac' => 'FLAC',
+      'audio/mpeg' => 'MP3',
+      'audio/raw' => 'PCM',
+      'audio/vorbis' => 'Vorbis',
+      _ => mime?.split('/').last.toUpperCase(),
+    };
+    final details = [
+      if (w > 0 && h > 0)
+        '${math.min(w, h)}p${videoBitrate > 0 ? ' · ${(videoBitrate / 1000).round()} kbps video' : ''}',
+      if (codec != null || audioBitrate > 0 || sampleRate > 0)
+        [
+          if (codec != null) codec,
+          if (audioBitrate > 0) '${(audioBitrate / 1000).round()} kbps',
+          if (sampleRate > 0) '${(sampleRate / 1000).toStringAsFixed(sampleRate % 1000 == 0 ? 0 : 1)} kHz',
+        ].join(' '),
+    ];
+    return details.isEmpty ? null : details.join(' · ');
+  }
+
   /// Real-time aspect ratio (w/h, null = unknown) for aspect-aware video card layouts.
   final ValueNotifier<double?> videoAspectNotifier = ValueNotifier<double?>(
@@ -273,4 +349,5 @@ class PlayerState extends ChangeNotifier
             token,
             audioCounterpart: audioCounterpart,
+            userRequested: true,
             forceRetry: audioCounterpart != null && !_lyricsUsedCounterpart,
           ),
@@ -2161,6 +2238,7 @@ class PlayerState extends ChangeNotifier
     }
 
-    final audioQuality = SettingsState.instance.audioQuality;
-    final isLowData = audioQuality == 'low' || audioQuality == 'ultra_low';
+    final audioQuality = await SettingsState.instance.effectiveAudioQuality();
+    if (token != _playToken || _disposed) return;
+    final hasAudioCeiling = SettingsState.audioBitrateCeiling(audioQuality) != null;
     final videoId = track.id.replaceFirst('yt-', '').trim();
     final hasValidVideoId =
@@ -2172,5 +2250,5 @@ class PlayerState extends ChangeNotifier
     // 1. Direct clean CDN URL (JioSaavn / R2) for high / medium quality
     // (If user selected low or ultra_low, prefer on-device low-bitrate Opus streams first to save data!)
-    if (!isLowData &&
+    if (!hasAudioCeiling && !track.isVideo &&
         track.streamUrl != null &&
         track.streamUrl!.isNotEmpty &&
@@ -2241,5 +2319,5 @@ class PlayerState extends ChangeNotifier
     // 2. Native ExoPlayer + YtEngine Pipeline FIRST on Android for instant playback
     //    (checks 256MB SimpleCache, 500-entry StreamUrlCache, prewarmed cipher/OkHttp pool, and 512KB chunked streaming)
-    if (isAndroid && hasValidVideoId) {
+    if (isAndroid && hasValidVideoId && !hasAudioCeiling) {
       try {
         if (token != _playToken) return;
@@ -2273,4 +2351,5 @@ class PlayerState extends ChangeNotifier
       crossfadeMs: crossfadeMs,
       crossfadeStyle: crossfadeStyle,
+      audioQuality: audioQuality,
     )) {
       return;
@@ -2278,5 +2357,5 @@ class PlayerState extends ChangeNotifier
 
     // 4. Native ExoPlayer retry fallback if resolver failed
-    if (!isAndroid && hasValidVideoId) {
+    if (!isAndroid && hasValidVideoId && !hasAudioCeiling) {
       try {
         if (token != _playToken) return;
@@ -2302,5 +2381,5 @@ class PlayerState extends ChangeNotifier
 
     // 4. Fallback: clean CDN if skipped earlier due to low-data mode
-    if (track.streamUrl != null &&
+    if (!hasAudioCeiling && !track.isVideo && track.streamUrl != null &&
         track.streamUrl!.isNotEmpty &&
         !track.streamUrl!.contains('audio-ssl') &&
@@ -2357,4 +2436,7 @@ class PlayerState extends ChangeNotifier
     void Function(Object e)? onError,
   }) async {
+    final quality = await SettingsState.instance.effectiveAudioQuality();
+    if (track.isVideo || SettingsState.audioBitrateCeiling(quality) != null ||
+        token != _playToken) return false;
     try {
       final hasYtId =
@@ -2401,6 +2483,9 @@ class PlayerState extends ChangeNotifier
     String? crossfadeStyle,
     bool forceRefresh = false,
+    String? audioQuality,
   }) async {
     final videoId = track.id.replaceFirst('yt-', '').trim();
+    final quality = audioQuality ?? await SettingsState.instance.effectiveAudioQuality();
+    if (token != _playToken || _disposed) return false;
 
     if (track.isVideo && videoId.length == 11 && !videoId.contains(' ')) {
@@ -2412,7 +2497,9 @@ class PlayerState extends ChangeNotifier
               videoId,
               quality: SettingsState.instance.videoQuality,
+              audioQuality: quality,
             );
         if (token != _playToken) return false;
         if (streams != null &&
+            streams.videoUrl?.isNotEmpty == true &&
             streams.audioUrl.isNotEmpty &&
             !streams.audioUrl.contains('mzstatic') &&
@@ -2420,4 +2507,5 @@ class PlayerState extends ChangeNotifier
           await _audioPlayer.playUrl(
             url: streams.audioUrl,
+            useResolvedUrl: true,
             mediaId: videoId,
             videoUrl: streams.videoUrl,
@@ -2439,10 +2527,12 @@ class PlayerState extends ChangeNotifier
         }
       }
+      return false;
     }
+    if (track.isVideo) return false;
 
     try {
       final resolved = await StreamResolverService.instance.resolveTrack(
         track,
-        quality: SettingsState.instance.audioQuality,
+        quality: quality,
         forceRefresh: forceRefresh,
       );
@@ -2454,4 +2544,5 @@ class PlayerState extends ChangeNotifier
         await _audioPlayer.playUrl(
           url: resolved.url,
+          useResolvedUrl: true,
           mediaId: videoId,
           headers: resolved.headers.isNotEmpty
@@ -2481,5 +2572,5 @@ class PlayerState extends ChangeNotifier
   }
 
-  void _prefetchNext() {
+  Future<void> _prefetchNext() async {
     if (!_isPlaying || _interruptedByAudioFocus) {
       // Never spend internet bandwidth prefetching while paused or interrupted.
@@ -2543,4 +2634,14 @@ class PlayerState extends ChangeNotifier
     if (_isLocalDeviceTrack(nextTrack)) return;
 
+    final token = _playToken;
+    if (!nextIsOffline &&
+        (await ap.AudioPlayer.isMeteredConnection() ||
+            SettingsState.audioBitrateCeiling(SettingsState.instance.audioQuality) != null ||
+            SettingsState.audioBitrateCeiling(SettingsState.instance.wifiQuality) != null)) {
+      if (token == _playToken && !_disposed) unawaited(_audioPlayer.setNext(null));
+      return;
+    }
+    if (token != _playToken || !_isPlaying || _disposed) return;
+
     final nextKey = nextTrack != null
         ? '${nextTrack.id}:${nextTrack.isVideo}'
@@ -3632,4 +3733,5 @@ class PlayerState extends ChangeNotifier
     int token, {
     bool forceRetry = false,
+    bool userRequested = false,
     bool deferredToPending = false,
     Track? audioCounterpart,
@@ -3646,4 +3748,18 @@ class PlayerState extends ChangeNotifier
       return;
     }
+    if (!userRequested &&
+        LyricsService.instance.getCachedSync(track.id) == null &&
+        DownloadService.instance.getLocalLyrics(track.id) == null &&
+        await ap.AudioPlayer.isMeteredConnection()) {
+      if (token != _playToken || _lyricsFetchingToken == token) return;
+      if (deferredToPending && _pendingLyricsToken == token) {
+        _pendingLyricsReady = true;
+      } else {
+        _isLoadingLyrics = false;
+        notifyListeners();
+      }
+      return;
+    }
+    if (token != _playToken || _disposed) return;
     final hold =
         deferredToPending &&
```

### `mobile/lib/services/settings_service.dart`

```diff
diff --git a/mobile/lib/services/settings_service.dart b/mobile/lib/services/settings_service.dart
index e0626ea..cf80d50 100644
--- a/mobile/lib/services/settings_service.dart
+++ b/mobile/lib/services/settings_service.dart
@@ -24,4 +24,23 @@ class SettingsState extends ChangeNotifier {
   final Map<String, String> _syncTimestamps = {};
 
+  static int? audioBitrateCeiling(String quality) => switch (quality) {
+    'ultra_low' => 60000,
+    'low' => 85000,
+    'medium' => 140000,
+    _ => null,
+  };
+
+  Future<String> effectiveAudioQuality() async {
+    final metered = await AudioPlayer.isMeteredConnection();
+    const tiers = ['ultra_low', 'low', 'medium', 'high'];
+    int rank(String quality) {
+      final index = tiers.indexOf(quality);
+      return index < 0 ? tiers.length - 1 : index;
+    }
+    final global = rank(audioQuality);
+    final network = rank(metered ? cellularQuality : wifiQuality);
+    return tiers[global < network ? global : network];
+  }
+
   // ==================== AUDIO & VIDEO QUALITY SETTINGS ====================
   // high (160kbps Opus / 320kbps Studio) | medium (128kbps AAC) | low (70kbps Opus Data Saver) | ultra_low (50kbps Opus)
@@ -405,5 +424,8 @@ class SettingsState extends ChangeNotifier {
 
         applyIfNewer('audioQuality', s['audioQuality'], () {
-          _wifiQuality = s['audioQuality'] == 'lossless' ? 'lossless' : (s['audioQuality'] == 'low' ? 'low' : 'high');
+          final quality = s['audioQuality']?.toString();
+          if (const ['ultra_low', 'low', 'medium', 'high', 'lossless'].contains(quality)) {
+            _wifiQuality = quality!;
+          }
           _prefs.setString('zen_wifi_quality', _wifiQuality);
         });
@@ -507,5 +529,4 @@ class SettingsState extends ChangeNotifier {
     StreamResolverService.instance.clearCache();
     AudioPlayer.setGlobalAudioQuality(q);
-    _recordChange('audioQuality', q);
     notifyListeners();
   }
```

### `mobile/lib/services/stream_resolver_service.dart`

```diff
diff --git a/mobile/lib/services/stream_resolver_service.dart b/mobile/lib/services/stream_resolver_service.dart
index 707b8be..18c119b 100644
--- a/mobile/lib/services/stream_resolver_service.dart
+++ b/mobile/lib/services/stream_resolver_service.dart
@@ -188,5 +188,6 @@ class StreamResolverService {
         if (topId.length == 11) {
           _searchIdCache[searchCacheKey] = topId;
-          if (!kIsWeb &&
+          if (SettingsState.audioBitrateCeiling(qPref) == null &&
+              !kIsWeb &&
               defaultTargetPlatform == TargetPlatform.android &&
               (!forceRefresh || topId != videoId)) {
@@ -364,5 +365,9 @@ class StreamResolverService {
       if (manifest == null) return null;
 
-      final audioStreams = manifest.audioOnly.toList();
+      final ceiling = SettingsState.audioBitrateCeiling(qPref);
+      final audioStreams = manifest.audioOnly.where((stream) {
+        final bits = stream.bitrate.bitsPerSecond;
+        return ceiling == null || (bits > 0 && bits <= ceiling);
+      }).toList();
       final StreamInfo chosen;
 
@@ -404,5 +409,5 @@ class StreamResolverService {
           chosen = audioStreams.first;
         }
-      } else if (manifest.muxed.isNotEmpty) {
+      } else if (ceiling == null && manifest.muxed.isNotEmpty) {
         final muxed = manifest.muxed.toList();
         if (qPref == 'ultra_low') {
@@ -465,7 +470,7 @@ class StreamResolverService {
   static int videoQualityToMaxHeight(String quality) =>
       switch (quality.toLowerCase()) {
-        '8k' => 4320,
-        '4k' => 2160,
-        '2k' => 1440,
+        '8k' || '4320p' => 4320,
+        '4k' || '2160p' => 2160,
+        '2k' || '1440p' => 1440,
         '1080p' => 1080,
         '720p' => 720,
@@ -483,4 +488,5 @@ class StreamResolverService {
     String? quality,
     bool preferMuxed = false,
+    String? audioQuality,
   }) async {
     final videoId = rawVideoId.replaceFirst('yt-', '').trim();
@@ -504,5 +510,7 @@ class StreamResolverService {
     final qPref = quality ?? SettingsState.instance.videoQuality;
     final targetMaxHeight = videoQualityToMaxHeight(qPref);
-    final cacheKey = '${videoId}_${targetMaxHeight}_${preferMuxed ? "m" : "a"}';
+    final audioPref = audioQuality ?? SettingsState.instance.audioQuality;
+    final audioCeiling = SettingsState.audioBitrateCeiling(audioPref);
+    final cacheKey = '${videoId}_${targetMaxHeight}_${preferMuxed ? "m" : "a"}_$audioPref';
 
     final cached = _videoStreamsCache[cacheKey];
@@ -570,6 +578,8 @@ class StreamResolverService {
 
       // 1. Prepare Audio streams
-      final audioPref = SettingsState.instance.audioQuality;
-      final audioList = manifest.audioOnly.toList();
+      final audioList = manifest.audioOnly.where((stream) {
+        final bits = stream.bitrate.bitsPerSecond;
+        return audioCeiling == null || (bits > 0 && bits <= audioCeiling);
+      }).toList();
       if (audioList.isNotEmpty) {
         if (audioPref == 'ultra_low') {
@@ -637,11 +647,4 @@ class StreamResolverService {
         });
         candidates = underOrAtCap;
-      } else if (allVideos.isNotEmpty) {
-        // If all available videos are above target, sort ascending to pick lowest above cap
-        allVideos.sort(
-          (a, b) =>
-              a.videoResolution.height.compareTo(b.videoResolution.height),
-        );
-        candidates = allVideos;
       } else {
         candidates = [];
@@ -650,5 +653,5 @@ class StreamResolverService {
       // 3. Prepare Muxed streams
       MuxedStreamInfo? chosenMuxed;
-      if (manifest.muxed.isNotEmpty) {
+      if (audioCeiling == null && manifest.muxed.isNotEmpty) {
         final muxed = manifest.muxed.toList();
         final underCapMuxed = muxed
@@ -715,29 +718,4 @@ class StreamResolverService {
       }
 
-      // E. Fallback to any muxed stream
-      if (manifest.muxed.isNotEmpty) {
-        final muxed = manifest.muxed.toList();
-        final underCapMuxed = muxed
-            .where((m) => m.videoResolution.height <= targetMaxHeight)
-            .toList();
-        final chosenFallbackMuxed = underCapMuxed.isNotEmpty
-            ? (underCapMuxed..sort(
-                    (a, b) => b.videoResolution.height.compareTo(
-                      a.videoResolution.height,
-                    ),
-                  ))
-                  .first
-            : (muxed..sort(
-                    (a, b) => a.videoResolution.height.compareTo(
-                      b.videoResolution.height,
-                    ),
-                  ))
-                  .first;
-        final url = chosenFallbackMuxed.url.toString();
-        final res = (audioUrl: url, videoUrl: url, headers: streamHeaders);
-        _videoStreamsCache[cacheKey] = res;
-        return res;
-      }
-
       if (audioList.isNotEmpty) {
         final res = (
```

### `mobile/lib/services/zen_player.dart`

```diff
diff --git a/mobile/lib/services/zen_player.dart b/mobile/lib/services/zen_player.dart
index 46b2e2d..e599f03 100644
--- a/mobile/lib/services/zen_player.dart
+++ b/mobile/lib/services/zen_player.dart
@@ -214,4 +214,50 @@ class AudioPlayer implements FxEngine {
   }
 
+  static Future<bool> isMeteredConnection() async {
+    try {
+      return await _method.invokeMethod<bool>('isMeteredConnection') ?? false;
+    } on MissingPluginException {
+      return false;
+    } on PlatformException {
+      return false;
+    }
+  }
+
+  Future<Map<String, dynamic>?> getPlaybackFormat() async {
+    try {
+      return await _method.invokeMapMethod<String, dynamic>('getPlaybackFormat');
+    } on MissingPluginException {
+      return null;
+    } on PlatformException {
+      return null;
+    }
+  }
+
+  Future<bool> changeCurrentVideoQuality(
+    String mediaId,
+    int maxHeight, {
+    String? audioUrl,
+    String? videoUrl,
+    Map<String, String>? headers,
+  }) async {
+    try {
+      final changed = await _method.invokeMethod<bool>(
+        'changeCurrentVideoQuality',
+        {
+          'mediaId': mediaId,
+          'maxHeight': maxHeight,
+          'audioUrl': ?audioUrl,
+          'videoUrl': ?videoUrl,
+          'headers': ?headers,
+        },
+      );
+      return changed ?? false;
+    } on MissingPluginException {
+      return false;
+    } on PlatformException {
+      return false;
+    }
+  }
+
   static Future<void> setGlobalVideoQuality(String quality) async {
     try {
@@ -265,4 +311,5 @@ class AudioPlayer implements FxEngine {
     String? mediaId,
     String? videoUrl,
+    bool useResolvedUrl = false,
     Map<String, String>? headers,
     String? title,
@@ -279,4 +326,5 @@ class AudioPlayer implements FxEngine {
         'mediaId': ?mediaId,
         'videoUrl': ?videoUrl,
+        if (useResolvedUrl) 'useResolvedUrl': true,
         'headers': ?headers,
         'title': ?title,
@@ -406,7 +454,7 @@ class ZenPlayer {
     try {
       final res = await _ch.invokeMethod<bool>('isWifiConnected');
-      return res ?? true;
+      return res ?? false;
     } catch (_) {
-      return true;
+      return false;
     }
   }
```

### `mobile/lib/views/details/album_screen.dart`

```diff
diff --git a/mobile/lib/views/details/album_screen.dart b/mobile/lib/views/details/album_screen.dart
index 70882b2..ddd9666 100644
--- a/mobile/lib/views/details/album_screen.dart
+++ b/mobile/lib/views/details/album_screen.dart
@@ -30,4 +30,5 @@ import '../../services/media_router.dart';
 import '../../services/player_state.dart';
 import '../../services/settings_service.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../../utils/media_normalizer.dart';
 import 'artist_screen.dart';
@@ -448,4 +449,6 @@ class _AlbumScreenState extends State<AlbumScreen>
 
   Future<void> _initVideo(String url) async {
+    if (await AudioPlayer.isMeteredConnection() || !mounted ||
+        !_canShowMotion || _video != null) return;
     final controller = VideoPlayerController.networkUrl(
       Uri.parse(url),
```

### `mobile/lib/views/details/artist_screen.dart`

```diff
diff --git a/mobile/lib/views/details/artist_screen.dart b/mobile/lib/views/details/artist_screen.dart
index 49e93bb..3a444ec 100644
--- a/mobile/lib/views/details/artist_screen.dart
+++ b/mobile/lib/views/details/artist_screen.dart
@@ -30,4 +30,5 @@ import '../../services/library_store.dart';
 import '../../services/player_state.dart';
 import '../../services/settings_service.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../../utils/media_normalizer.dart';
 import 'album_screen.dart';
@@ -1561,5 +1562,10 @@ class _ArtistScreenState extends State<ArtistScreen>
         '',
       );
-      return '$base=w720-l85-rj';
+      final size = switch (SettingsState.instance.imageQuality) {
+        'low' => 180,
+        'high' => 720,
+        _ => 400,
+      };
+      return '$base=w$size-l85-rj';
     }
     return MediaNormalizer.upgradeBannerUrl(u);
@@ -1657,4 +1663,6 @@ class _ArtistScreenState extends State<ArtistScreen>
 
   Future<void> _initHeroVideo(String url) async {
+    if (await AudioPlayer.isMeteredConnection() || !mounted ||
+        !_canShowMotion || _heroVideo != null) return;
     final controller = VideoPlayerController.networkUrl(
       Uri.parse(url),
@@ -1917,5 +1925,7 @@ class _ArtistScreenState extends State<ArtistScreen>
         }
         _resolveVideosMetadata(info.musicVideos);
-        for (final rel in info.relatedArtists.take(6)) {
+        final metered = await AudioPlayer.isMeteredConnection();
+        if (!mounted) return;
+        for (final rel in info.relatedArtists.take(metered ? 0 : 6)) {
           unawaited(
             ArtistService.instance.fetchAppleMusicHeroBanner(rel.name).then((
```

### `mobile/lib/views/device/device_screen.dart`

```diff
diff --git a/mobile/lib/views/device/device_screen.dart b/mobile/lib/views/device/device_screen.dart
index 217b356..c2d3597 100644
--- a/mobile/lib/views/device/device_screen.dart
+++ b/mobile/lib/views/device/device_screen.dart
@@ -244,4 +244,5 @@ class DeviceScreen extends StatefulWidget {
     Track track, {
     DeviceMediaItem? item,
+    String? playbackQuality,
     VoidCallback? onRemoveFromPlaylist,
   }) {
@@ -255,4 +256,5 @@ class DeviceScreen extends StatefulWidget {
     final durSec = (track.durationSeconds % 60).toString().padLeft(2, '0');
     final metaParts = <String>[
+      if (playbackQuality != null) 'Playback quality · $playbackQuality',
       track.artist,
       '$durMin:$durSec',
```

### `mobile/lib/views/player/player_shell.dart`

```diff
diff --git a/mobile/lib/views/player/player_shell.dart b/mobile/lib/views/player/player_shell.dart
index 5478bf9..2e601a1 100644
--- a/mobile/lib/views/player/player_shell.dart
+++ b/mobile/lib/views/player/player_shell.dart
@@ -19,4 +19,5 @@ import '../../services/player_state.dart';
 import '../../services/queue_state.dart';
 import '../../services/settings_service.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../lyrics/lyrics_sheet.dart';
 import 'bleed_artwork.dart';
@@ -656,4 +657,7 @@ class PlayerShellState extends State<PlayerShell>
   Timer? _vidTapTimer;
   bool _videoFill = false;
+  bool _videoQualityMenuOpen = false;
+  bool _changingVideoQuality = false;
+  bool _trackMenuOpen = false;
   double _vidScale = 1.0;
   double _vidDrag = 0.0;
@@ -1229,4 +1233,11 @@ class PlayerShellState extends State<PlayerShell>
     if (key == _trackKey) return;
     _trackKey = key;
+    if (_open && (_panel == _Panel.lyrics || (_landscape && _videoLyrics))) {
+      WidgetsBinding.instance.addPostFrameCallback((_) {
+        if (mounted && _open && _trackKey == key) {
+          context.read<PlayerState>().requestLyricsNow();
+        }
+      });
+    }
     final trackId = track.id?.toString();
     _currentVideoTrackId = trackId;
@@ -1870,13 +1881,10 @@ class PlayerShellState extends State<PlayerShell>
     _showChrome(); // every panel switch starts with the controls visible
 
+    if (p == _Panel.lyrics) context.read<PlayerState>().requestLyricsNow();
+
     // ── LANDSCAPE: the cover stays on the left, only the right pane swaps.
     // One spring on `_bodyIn` drives the whole cross-fade (controls scale /
     // fade out, body lifts / fades in). Interruptible, velocity-carrying.
     if (_landscape) {
-      if (p == _Panel.lyrics) {
-        try {
-          context.read<PlayerState>().requestLyricsNow();
-        } catch (_) {}
-      }
       if (p == _Panel.art) {
         _bodyShowing = false;
@@ -2205,16 +2213,127 @@ class PlayerShellState extends State<PlayerShell>
   /* ───────────────────────── actions ───────────────────────── */
 
-  void _showTrackMenu(dynamic track) {
-    if (track == null && _trackKey == null) return;
+  Future<void> _showTrackMenu(dynamic track) async {
+    if (_trackMenuOpen || (track == null && _trackKey == null)) return;
     final Track t = _toTrack(track);
-    final isLocal = t.source == 'local' || t.id.startsWith('device_');
-    ZenDropdown.showTrackMenu(
-      context: context,
-      track: t,
-      landscape: _landscape,
-      onGoToArtist: (isLocal || t.resolvedArtists.length > 1)
-          ? null
-          : () => _openArtist(t.artist),
-      onGoToAlbum: isLocal ? null : () => _openAlbum(t),
+    final player = context.read<PlayerState>();
+    _trackMenuOpen = true;
+    try {
+      final quality = await player.currentPlaybackQuality();
+      if (!mounted || player.currentTrack?.id != t.id) return;
+      final isLocal = t.source == 'local' || t.id.startsWith('device_');
+      await ZenDropdown.showTrackMenu(
+        context: context,
+        track: t,
+        landscape: _landscape,
+        playbackQuality: quality ?? 'Unavailable',
+        onGoToArtist: (isLocal || t.resolvedArtists.length > 1)
+            ? null
+            : () => _openArtist(t.artist),
+        onGoToAlbum: isLocal ? null : () => _openAlbum(t),
+      );
+    } finally {
+      _trackMenuOpen = false;
+    }
+  }
+
+  Future<void> _showVideoQualityMenu(PlayerState player) async {
+    if (!_open || !_landscape || !_isVideo || _videoQualityMenuOpen ||
+        _changingVideoQuality || !player.canChangeCurrentVideoQuality) {
+      return;
+    }
+    final id = player.currentTrack?.id;
+    final selectedHeight = _displayVideoHeight(player.videoSizeNotifier.value);
+    _videoQualityMenuOpen = true;
+    _setVideoUi(true);
+    int? height;
+    try {
+      height = await ZenDropdown.showLandscapePanel<int>(
+        context,
+        builder: (menuContext) => Material(
+          color: Colors.transparent,
+          child: ListView(
+            shrinkWrap: true,
+            padding: const EdgeInsets.symmetric(vertical: 8),
+            children: [
+              const ListTile(
+                title: Text(
+                  'Video Quality',
+                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
+                ),
+                subtitle: Text(
+                  'Maximum resolution for this video',
+                  style: TextStyle(color: Colors.white70),
+                ),
+              ),
+              for (final option in const [360, 480, 720, 1080, 1440, 2160, 4320])
+                ListTile(
+                  title: Text('${option}p', style: const TextStyle(color: Colors.white)),
+                  trailing: option == selectedHeight
+                      ? const Icon(CupertinoIcons.checkmark, color: Colors.white, size: 18)
+                      : null,
+                  onTap: () => Navigator.of(menuContext).pop(option),
+                ),
+            ],
+          ),
+        ),
+      );
+    } finally {
+      _videoQualityMenuOpen = false;
+    }
+    if (!mounted) return;
+    _pokeVideoUi();
+    if (height == null || !_open || !_landscape ||
+        id != player.currentTrack?.id || height == selectedHeight) return;
+
+    setState(() => _changingVideoQuality = true);
+    try {
+      final changed = await player.changeCurrentVideoQuality(height);
+      if (!changed && mounted && id == player.currentTrack?.id) {
+        IslandNotifier.instance.show(
+          IslandNotification(
+            id: 'video_quality_unavailable',
+            title: 'No compatible stream',
+            body: 'Up to ${height}p is unavailable for this video.',
+            leading: const Icon(CupertinoIcons.film, color: Colors.white),
+          ),
+        );
+      }
+    } finally {
+      if (mounted) {
+        setState(() => _changingVideoQuality = false);
+        if (_open && _landscape && _isVideo) _pokeVideoUi();
+      }
+    }
+  }
+
+  int _displayVideoHeight(Size size) =>
+      math.min(size.width, size.height).round();
+
+  Widget _landscapeVideoQualityButton(PlayerState player) {
+    return ValueListenableBuilder<Size>(
+      valueListenable: player.videoSizeNotifier,
+      builder: (_, size, _) {
+        final height = _displayVideoHeight(size);
+        return _SpringButton(
+          size: 52,
+          label: height > 0 ? 'Video quality, ${height}p' : 'Video quality',
+          onTap: () => unawaited(_showVideoQualityMenu(player)),
+          child: _vidDisc(
+            46,
+            _changingVideoQuality
+                ? const CupertinoActivityIndicator(color: Colors.white, radius: 9)
+                : height > 0
+                ? Text(
+                    '${height}p',
+                    style: const TextStyle(
+                      color: Colors.white,
+                      fontSize: 10,
+                      fontWeight: FontWeight.w700,
+                    ),
+                  )
+                : const Icon(CupertinoIcons.film, color: Colors.white, size: 19),
+          ),
+        );
+      },
     );
   }
@@ -2323,17 +2442,4 @@ class PlayerShellState extends State<PlayerShell>
     _syncPlaying(_playing);
 
-    if (_panel == _Panel.lyrics &&
-        !player.isLoadingLyrics &&
-        !player.hasLyrics) {
-      WidgetsBinding.instance.addPostFrameCallback((_) {
-        if (!mounted) return;
-        if (_panel == _Panel.lyrics &&
-            !player.isLoadingLyrics &&
-            !player.hasLyrics) {
-          _setPanel(_Panel.art);
-        }
-      });
-    }
-
     // pre-mount the sheet once, so opening never builds it mid-animation
     _warmTimer ??= Timer(const Duration(milliseconds: 700), () {
@@ -4626,31 +4732,58 @@ class PlayerShellState extends State<PlayerShell>
                             crossAxisAlignment: CrossAxisAlignment.start,
                             children: [
-                              MarqueeScroll(
-                                resetKey: _trackKey,
-                                animate: _playing,
-                                child: Text(
-                                  artist,
-                                  style: const TextStyle(
-                                    fontFamily: 'SF Pro',
-                                    color: Colors.white,
-                                    fontSize: 15,
-                                    fontWeight: FontWeight.w600,
+                              Row(
+                                children: [
+                                  Expanded(
+                                    child: Column(
+                                      mainAxisSize: MainAxisSize.min,
+                                      crossAxisAlignment: CrossAxisAlignment.start,
+                                      children: [
+                                        MarqueeScroll(
+                                          resetKey: _trackKey,
+                                          animate: _playing,
+                                          child: Text(
+                                            artist,
+                                            style: const TextStyle(
+                                              fontFamily: 'SF Pro',
+                                              color: Colors.white,
+                                              fontSize: 15,
+                                              fontWeight: FontWeight.w600,
+                                            ),
+                                          ),
+                                        ),
+                                        MarqueeScroll(
+                                          resetKey: _trackKey,
+                                          animate: _playing,
+                                          child: Text(
+                                            title,
+                                            style: const TextStyle(
+                                              fontFamily: 'SF Pro Display',
+                                              color: Colors.white,
+                                              fontSize: 26,
+                                              height: 1.2,
+                                              fontWeight: FontWeight.w700,
+                                              letterSpacing: -0.4,
+                                            ),
+                                          ),
+                                        ),
+                                      ],
+                                    ),
                                   ),
-                                ),
-                              ),
-                              MarqueeScroll(
-                                resetKey: _trackKey,
-                                animate: _playing,
-                                child: Text(
-                                  title,
-                                  style: const TextStyle(
-                                    fontFamily: 'SF Pro Display',
-                                    color: Colors.white,
-                                    fontSize: 26,
-                                    height: 1.2,
-                                    fontWeight: FontWeight.w700,
-                                    letterSpacing: -0.4,
+                                  if (player.canChangeCurrentVideoQuality)
+                                    _landscapeVideoQualityButton(player),
+                                  _SpringButton(
+                                    size: 52,
+                                    label: 'More options',
+                                    onTap: () => unawaited(_showTrackMenu(track)),
+                                    child: _vidDisc(
+                                      46,
+                                      const Icon(
+                                        CupertinoIcons.ellipsis,
+                                        color: Colors.white,
+                                        size: 21,
+                                      ),
+                                    ),
                                   ),
-                                ),
+                                ],
                               ),
                               const SizedBox(height: 6),
@@ -5700,4 +5833,7 @@ class _AppleMotionTrackCoverState extends State<_AppleMotionTrackCover>
 
   Future<void> _resolveMotion(String url) async {
+    if (await AudioPlayer.isMeteredConnection() || !mounted ||
+        !_appResumed || !_tickerActive || _reduceMotion || !widget.active ||
+        widget.motionUrl != url || _vc != null) return;
     final c = VideoPlayerController.networkUrl(
       Uri.parse(url),
```

### `mobile/lib/views/search/search_screen.dart`

```diff
diff --git a/mobile/lib/views/search/search_screen.dart b/mobile/lib/views/search/search_screen.dart
index 0e0d098..b4f72bb 100644
--- a/mobile/lib/views/search/search_screen.dart
+++ b/mobile/lib/views/search/search_screen.dart
@@ -33,4 +33,5 @@ import '../../services/library_store.dart';
 import '../../services/media_router.dart';
 import '../../services/player_state.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../../services/search_nav.dart';
 import '../../services/stream_resolver_service.dart';
@@ -1053,13 +1054,13 @@ class _SearchScreenState extends State<SearchScreen>
           ];
           if (prewarmIds.isNotEmpty) {
-            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
-              if (mounted) {
-                context.read<PlayerState>().prefetchTracks(
-                  prewarmIds.take(2).toList(),
-                );
+            unawaited(() async {
+              if (await AudioPlayer.isMeteredConnection() || !mounted ||
+                  id != _searchRequestId) return;
+              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
+                context.read<PlayerState>().prefetchTracks(prewarmIds.take(2).toList());
+              } else {
+                StreamResolverService.instance.prewarmTrackIds(prewarmIds, limit: 2);
               }
-            } else {
-              StreamResolverService.instance.prewarmTrackIds(prewarmIds, limit: 2);
-            }
+            }());
           }
           setState(() {
```

### `mobile/lib/views/settings/settings_screen.dart`

```diff
diff --git a/mobile/lib/views/settings/settings_screen.dart b/mobile/lib/views/settings/settings_screen.dart
index d98b2e6..29bb73f 100644
--- a/mobile/lib/views/settings/settings_screen.dart
+++ b/mobile/lib/views/settings/settings_screen.dart
@@ -836,17 +836,33 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
   }
 
-  Future<void> _pickAudioQuality(SettingsState s) async {
+  Future<void> _pickAudioQuality(
+    SettingsState s, {
+    bool cellular = false,
+    bool wifi = false,
+  }) async {
+    final title = cellular ? 'Metered Audio Quality' : wifi ? 'Wi-Fi Audio Quality' : 'Audio Quality';
+    final preferredQuality = cellular ? s.cellularQuality : wifi ? s.wifiQuality : s.audioQuality;
     await _showQualityPickerSheet(
       context: context,
-      title: 'Audio Quality',
-      subtitle: 'Streaming fidelity for music playback',
+      title: title,
+      subtitle: cellular
+          ? 'Maximum quality on mobile data and metered Wi-Fi'
+          : wifi
+          ? 'Maximum quality on unmetered connections'
+          : 'Maximum quality across all connections',
       options: _audioQualityOptions,
-      currentCode: s.audioQuality,
+      currentCode: preferredQuality == 'lossless' ? 'high' : preferredQuality,
       isAudio: true,
       onSelected: (code) {
-        s.setAudioQuality(code);
+        if (cellular) {
+          s.setCellularQuality(code);
+        } else if (wifi) {
+          s.setWifiQuality(code);
+        } else {
+          s.setAudioQuality(code);
+        }
         appleToast(
           context,
-          'Audio quality set to ${_audioQualityLabel(code)}',
+          '$title set to ${_audioQualityLabel(code)}',
           icon: CupertinoIcons.waveform,
         );
@@ -1095,4 +1111,16 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
               onTap: () => _pickAudioQuality(s),
             ),
+            AMRow(
+              title: 'Wi-Fi Audio Quality',
+              value: _audioQualityLabel(s.wifiQuality == 'lossless' ? 'high' : s.wifiQuality),
+              chevron: true,
+              onTap: () => _pickAudioQuality(s, wifi: true),
+            ),
+            AMRow(
+              title: 'Metered Audio Quality',
+              value: _audioQualityLabel(s.cellularQuality),
+              chevron: true,
+              onTap: () => _pickAudioQuality(s, cellular: true),
+            ),
             AMRow(
               title: 'Video Streaming Quality',
```

## Upgrade from the earlier landscape patch

### `mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt`

```incremental-diff
diff --git a/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt b/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
index 8189b00..56e6083 100644
--- a/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
+++ b/mobile/android/app/src/main/kotlin/com/zenify/mobile/audio/ZenAudioPlugin.kt
@@ -98,4 +98,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
     private var pluginScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
     private var videoJob: Job? = null
+    private var useResolvedSource = false
     private val videoIds = ConcurrentHashMap.newKeySet<String>() // next tracks that want video
     @Volatile private var isCurrentVideo: Boolean = false
@@ -1662,5 +1663,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                 val attemptsForCurrent = if (retriedId == id) retriedCount else 0
                 val maxRetriesForTrack = if (resolveExhausted) 0 else 2
-                if (id != null && retryable && attemptsForCurrent < maxRetriesForTrack) {
+                if (!useResolvedSource && id != null && retryable && attemptsForCurrent < maxRetriesForTrack) {
                     retriedCount = attemptsForCurrent + 1
                     retriedId = id
@@ -1708,4 +1709,9 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         })
         p.playbackParameters = pending
+        if (!isAppInForeground) {
+            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
+                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true)
+                .build()
+        }
         player = p
         return p
@@ -1791,4 +1797,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         maxHeight: Int,
         result: MethodChannel.Result,
+        resolvedUrls: Triple<String, String, Map<String, String>>? = null,
     ) {
         val p = player
@@ -1801,6 +1808,6 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         val generation = playGeneration.get()
         pluginScope.launch {
-            val stream = try {
-                withTimeoutOrNull(16_000) {
+            val urls = resolvedUrls ?: try {
+                val stream = withTimeoutOrNull(16_000) {
                     YtEngine.resolve(
                         expectedId,
@@ -1810,4 +1817,13 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     )
                 }
+                val url = stream?.videoUrl
+                if (stream != null && !url.isNullOrBlank() &&
+                    (stream.videoHeight ?: 0) in 1..maxHeight) {
+                    Triple(stream.url, url, stream.headers)
+                } else {
+                    null
+                }
+            } catch (e: CancellationException) {
+                throw e
             } catch (_: Exception) {
                 null
@@ -1815,13 +1831,11 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
             withContext(Dispatchers.Main) {
                 val factory = sourceFactory
-                val videoUrl = stream?.videoUrl
-                val height = stream?.videoHeight ?: 0
                 if (playGeneration.get() != generation || player !== p ||
                     currentMediaId != expectedId || !isCurrentVideo ||
-                    stream == null || videoUrl.isNullOrBlank() ||
-                    height !in 1..maxHeight || factory == null) {
+                    urls == null || factory == null) {
                     result.success(false)
                     return@withContext
                 }
+                val (audioUrl, videoUrl, headers) = urls
                 try {
                     val metadata = p.mediaMetadata
@@ -1835,10 +1849,10 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
 
                     val videoSource = factory.createMediaSource(item(videoUrl))
-                    val replacement = if (stream.url != videoUrl) {
+                    val replacement = if (audioUrl != videoUrl) {
                         MergingMediaSource(
                             false,
                             true,
                             videoSource,
-                            factory.createMediaSource(item(stream.url)),
+                            factory.createMediaSource(item(audioUrl)),
                         )
                     } else {
@@ -1851,5 +1865,6 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     videoJob?.cancel()
                     playGeneration.incrementAndGet()
-                    activeHeaders = stream.headers
+                    activeHeaders = headers
+                    useResolvedSource = true
                     // The landscape viewport may have inherited a mini-player size limit.
                     p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
@@ -1873,8 +1888,9 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
         }
         val gen = playGeneration.get()
+        val maxHeight = YtEngine.videoMaxHeight
         videoJob?.cancel()
         videoJob = pluginScope.launch {
             val r = try {
-                withTimeoutOrNull(20_000) { YtEngine.resolve(mediaId, wantVideo = true) }
+                withTimeoutOrNull(20_000) { YtEngine.resolve(mediaId, wantVideo = true, maxVideoHeight = maxHeight) }
             } catch (e: CancellationException) {
                 throw e
@@ -1888,5 +1904,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                 val vu = r?.videoUrl
                 val mf = sourceFactory
-                if (r == null || vu.isNullOrBlank() || mf == null) {
+                if (r == null || vu.isNullOrBlank() || mf == null || (r.videoHeight ?: 0) > maxHeight) {
                     emit(mapOf("type" to "videoUnavailable")); return@withContext
                 }
@@ -2070,4 +2086,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
             emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
             val videoItem = MediaItem.Builder()
+                .setMediaId(mediaId.orEmpty())
                 .setUri(toUri(videoUrl))
                 .apply {
@@ -2075,5 +2092,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                     } else if (!mediaId.isNullOrBlank() && !isLocal(videoUrl)) {
-                        setCustomCacheKey("$mediaId#v")
+                        setCustomCacheKey("$mediaId#v#$videoUrl")
                     }
                 }
@@ -2082,4 +2099,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                 .build()
             val audioItem = MediaItem.Builder()
+                .setMediaId(mediaId.orEmpty())
                 .setUri(toUri(url))
                 .apply {
@@ -2087,5 +2105,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                     } else if (!mediaId.isNullOrBlank() && !isLocal(url)) {
-                        setCustomCacheKey(mediaId)
+                        setCustomCacheKey("$mediaId#a#$url")
                     }
                 }
@@ -2114,4 +2132,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
             val targetHls = isHlsUrl(url)
             val mediaItem = MediaItem.Builder()
+                .setMediaId(mediaId.orEmpty())
                 .setUri(toUri(url))
                 .apply {
@@ -2119,5 +2138,5 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                     } else if (!mediaId.isNullOrBlank() && !isLocal(url)) {
-                        setCustomCacheKey(if (wantsVideo) "$mediaId#v" else mediaId)
+                        setCustomCacheKey("$mediaId#${if (wantsVideo) "v" else "a"}#$url")
                     }
                 }
@@ -2207,5 +2226,7 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     val isDirectLocalUrl = !url.isNullOrBlank() &&
                         (url.startsWith("/") || url.startsWith("file://") || url.startsWith("content://"))
-                    if (!mediaId.isNullOrBlank() && !isDirectLocalUrl) {
+                    val useResolvedUrl = call.argument<Boolean>("useResolvedUrl") == true
+                    useResolvedSource = useResolvedUrl
+                    if (!mediaId.isNullOrBlank() && !isDirectLocalUrl && !useResolvedUrl) {
                         playMediaId(
                             mediaId = mediaId,
@@ -2303,5 +2324,13 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                         result.success(false)
                     } else {
-                        changeCurrentVideoQuality(mediaId, height, result)
+                        val audioUrl = call.argument<String>("audioUrl")
+                        val videoUrl = call.argument<String>("videoUrl")
+                        val headers = call.argument<Map<String, String>>("headers").orEmpty()
+                        val urls = if (!audioUrl.isNullOrBlank() && !videoUrl.isNullOrBlank()) {
+                            Triple(audioUrl, videoUrl, headers)
+                        } else {
+                            null
+                        }
+                        changeCurrentVideoQuality(mediaId, height, result, urls)
                     }
                 }
@@ -2457,4 +2486,9 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     isAppInForeground = call.argument<Boolean>("isForeground") ?: true
                     player?.let { p ->
+                        if (wasForeground != isAppInForeground) {
+                            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
+                                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, !isAppInForeground)
+                                .build()
+                        }
                         if (!wasForeground && isAppInForeground) {
                             emitState()
@@ -2541,11 +2575,13 @@ class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityA
                     result.success(null)
                 }
-                "isWifiConnected" -> {
+                "isWifiConnected", "isMeteredConnection" -> {
                     val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager
-                    val activeNetwork = cm?.activeNetwork
-                    val caps = cm?.getNetworkCapabilities(activeNetwork)
+                    val caps = cm?.let { it.getNetworkCapabilities(it.activeNetwork) }
+                    val unmetered = caps?.hasCapability(
+                        android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED
+                    ) == true
                     val isWifi = caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true ||
-                                 caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) == true
-                    result.success(isWifi)
+                        caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) == true
+                    result.success(if (call.method == "isWifiConnected") isWifi && unmetered else !unmetered)
                 }
                 "setLoudnessDb" -> {
```

### `mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt`

```incremental-diff
diff --git a/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt b/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
index 9ef6f6c..e7fa59c 100644
--- a/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
+++ b/mobile/android/app/src/main/kotlin/com/zenify/mobile/yt/YtDataSource.kt
@@ -315,9 +315,8 @@ object YtDataSource {
                 val qualityParam = uri.getQueryParameter("q") ?: YtEngine.currentQuality
                 val vqParam = uri.getQueryParameter("vq")?.toIntOrNull()
-                if (vqParam != null && vqParam > 0) {
-                    YtEngine.videoMaxHeight = vqParam
-                }
+                val maxVideoHeight = vqParam?.takeIf { it > 0 }
+                val limit = maxVideoHeight ?: YtEngine.videoMaxHeight
                 val resolved = try {
-                    runBlocking { YtEngine.resolve(videoId, wantVideo = wantVideo, quality = qualityParam) }
+                    runBlocking { YtEngine.resolve(videoId, wantVideo = wantVideo, quality = qualityParam, maxVideoHeight = maxVideoHeight) }
                 } catch (e: InterruptedException) {
                     throw java.io.InterruptedIOException("resolve interrupted")
@@ -326,5 +325,5 @@ object YtDataSource {
                 } catch (e: Throwable) {
                     try {
-                        runBlocking { YtEngine.resolve(videoId, force = true, wantVideo = wantVideo, quality = qualityParam) }
+                        runBlocking { YtEngine.resolve(videoId, force = true, wantVideo = wantVideo, quality = qualityParam, maxVideoHeight = maxVideoHeight) }
                     } catch (e2: Throwable) {
                         throw java.io.IOException("resolve failed: ${e2.message}", e2)
@@ -332,4 +331,7 @@ object YtDataSource {
                 }
                 onResolved?.invoke(videoId, resolved)
+                if (isVideoUri && (resolved.videoHeight ?: 0) > limit) {
+                    throw java.io.IOException("Resolved video exceeds the selected maximum height")
+                }
                 val targetUrl = if (isVideoUri && !resolved.videoUrl.isNullOrBlank()) {
                     resolved.videoUrl
@@ -338,8 +340,9 @@ object YtDataSource {
                 }
                 val headers = resolved.headers.ifEmpty { StreamHeaders.forClient(resolved.client) }
-                val cacheKey = if ((resolved.itag ?: 0) > 0) {
-                    "${videoId}${if (isVideoUri) "#v" else ""}#${resolved.itag}"
+                val cacheKey = if (isVideoUri) {
+                    val videoVariant = Uri.parse(targetUrl).getQueryParameter("itag") ?: targetUrl
+                    "$videoId#v#${resolved.videoHeight ?: limit}#$videoVariant"
                 } else {
-                    "${videoId}${if (isVideoUri) "#v" else ""}"
+                    "$videoId#a#${resolved.itag ?: qualityParam}"
                 }
                 dataSpec.buildUpon()
```

### `mobile/lib/services/artist_service.dart`

```incremental-diff
diff --git a/mobile/lib/services/artist_service.dart b/mobile/lib/services/artist_service.dart
index 600cd8b..fd49c70 100644
--- a/mobile/lib/services/artist_service.dart
+++ b/mobile/lib/services/artist_service.dart
@@ -9,4 +9,5 @@ import '../utils/media_normalizer.dart';
 import 'innertube_service.dart';
 import 'user_preferences_service.dart';
+import 'zen_player.dart' show AudioPlayer;
 
 typedef YTArtistCard = ({
@@ -841,4 +842,5 @@ class ArtistService {
     if (clean.isEmpty) return null;
     final key = clean.toLowerCase();
+    if (await AudioPlayer.isMeteredConnection()) return null;
     await ensureAvatarsLoaded();
     if (_appleArtistVideoCache.containsKey(key)) {
@@ -912,4 +914,5 @@ class ArtistService {
     final cleanArtist = MediaNormalizer.formatArtists(artist ?? '').trim();
     final key = '${cleanTitle.toLowerCase()}|${cleanArtist.toLowerCase()}';
+    if (await AudioPlayer.isMeteredConnection()) return null;
     await ensureAvatarsLoaded();
     if (_appleAlbumVideoCache.containsKey(key)) {
```

### `mobile/lib/services/download_service.dart`

```incremental-diff
diff --git a/mobile/lib/services/download_service.dart b/mobile/lib/services/download_service.dart
index 19530c6..f28da99 100644
--- a/mobile/lib/services/download_service.dart
+++ b/mobile/lib/services/download_service.dart
@@ -687,5 +687,18 @@ class DownloadService extends ChangeNotifier {
 
     HttpClient? httpClient;
+    Timer? networkMonitor;
+    var checkingNetwork = false;
+    var lostAllowedNetwork = false;
+    final wifiOnly = SettingsState.instance.downloadWifiOnly;
+    Future<void> checkDownloadNetwork() async {
+      if (lostAllowedNetwork ||
+          (wifiOnly && !await ZenPlayer.instance.isWifiConnected())) {
+        lostAllowedNetwork = true;
+        throw const SocketException('Wi-Fi-only download lost its network');
+      }
+    }
+
     try {
+      await checkDownloadNetwork();
       final dlAudioQuality = SettingsState.instance.downloadAudioQuality;
       final dlVideoQuality = SettingsState.instance.downloadVideoQuality;
@@ -697,4 +710,18 @@ class DownloadService extends ChangeNotifier {
         ..idleTimeout = const Duration(seconds: 20);
 
+      if (wifiOnly) {
+        networkMonitor = Timer.periodic(const Duration(seconds: 1), (_) async {
+          if (checkingNetwork || lostAllowedNetwork) return;
+          checkingNetwork = true;
+          try {
+            await checkDownloadNetwork();
+          } on SocketException {
+            httpClient?.close(force: true);
+          } finally {
+            checkingNetwork = false;
+          }
+        });
+      }
+
       String audioPath = audioFile.path;
       String? videoPath;
@@ -710,4 +737,5 @@ class DownloadService extends ChangeNotifier {
         if (coverTargetUrl.isNotEmpty && coverTargetUrl.startsWith('http')) {
           try {
+            await checkDownloadNetwork();
             final imgRes = await http
                 .get(Uri.parse(coverTargetUrl))
@@ -724,4 +752,5 @@ class DownloadService extends ChangeNotifier {
           : () async {
               try {
+                await checkDownloadNetwork();
                 final lyrics = await LyricsService.instance
                     .fetchLyrics(track)
@@ -817,4 +846,5 @@ class DownloadService extends ChangeNotifier {
         })?> Function()>[
           () async {
+            if (SettingsState.audioBitrateCeiling(dlAudioQuality) != null) return null;
             final n = await InnerTubeService.instance.getStreamUrl(
               cleanVideoId,
@@ -824,5 +854,6 @@ class DownloadService extends ChangeNotifier {
               allowHls: false,
             );
-            if (n == null) return null;
+            if (n == null || (n.videoHeight ?? 0) < 1 ||
+                n.videoHeight! > targetMaxH) return null;
             return (
               audioUrl: n.url,
@@ -837,4 +868,5 @@ class DownloadService extends ChangeNotifier {
               cleanVideoId,
               quality: dlVideoQuality,
+              audioQuality: dlAudioQuality,
               preferMuxed: false,
             );
@@ -852,4 +884,5 @@ class DownloadService extends ChangeNotifier {
               cleanVideoId,
               quality: dlVideoQuality,
+              audioQuality: dlAudioQuality,
               preferMuxed: true,
             );
@@ -907,8 +940,10 @@ class DownloadService extends ChangeNotifier {
 
         // Step A: Try Android native InnerTube channel with user's download quality
-        final resolvedNative = await InnerTubeService.instance.getStreamUrl(
-          cleanVideoId,
-          quality: dlAudioQuality,
-        );
+        final resolvedNative = SettingsState.audioBitrateCeiling(dlAudioQuality) == null
+            ? await InnerTubeService.instance.getStreamUrl(
+                cleanVideoId,
+                quality: dlAudioQuality,
+              )
+            : null;
         if (resolvedNative != null && resolvedNative.url.isNotEmpty) {
           streamUrl = resolvedNative.url;
@@ -925,4 +960,5 @@ class DownloadService extends ChangeNotifier {
           if (directStream != null && directStream.url.isNotEmpty) {
             streamUrl = directStream.url;
+            streamHeaders = directStream.headers;
           }
         }
@@ -936,4 +972,5 @@ class DownloadService extends ChangeNotifier {
           if (directStream != null && directStream.url.isNotEmpty) {
             streamUrl = directStream.url;
+            streamHeaders = directStream.headers;
           }
         }
@@ -941,4 +978,7 @@ class DownloadService extends ChangeNotifier {
         // Step D: Fallback to proxy only if on-device resolution completely fails
         if (streamUrl == null || streamUrl.isEmpty) {
+          if (SettingsState.audioBitrateCeiling(dlAudioQuality) != null) {
+            throw StateError('No stream meets the download audio limit');
+          }
           final watch = 'https://www.youtube.com/watch?v=$cleanVideoId';
           streamUrl =
@@ -974,4 +1014,5 @@ class DownloadService extends ChangeNotifier {
 
       savedLyricsPath = await lyricsDownloadFuture;
+      await checkDownloadNetwork();
 
       final totalSongBytes =
@@ -1019,4 +1060,5 @@ class DownloadService extends ChangeNotifier {
       return true;
     } catch (e) {
+      networkMonitor?.cancel();
       debugPrint('[DownloadService] download failed for ${track.id}: $e');
       if (httpClient != null) {
@@ -1032,4 +1074,6 @@ class DownloadService extends ChangeNotifier {
       notifyListeners();
       return false;
+    } finally {
+      networkMonitor?.cancel();
     }
   }
```

### `mobile/lib/services/player_state.dart`

```incremental-diff
diff --git a/mobile/lib/services/player_state.dart b/mobile/lib/services/player_state.dart
index 3e2aad0..ac057ab 100644
--- a/mobile/lib/services/player_state.dart
+++ b/mobile/lib/services/player_state.dart
@@ -113,8 +113,26 @@ class PlayerState extends ChangeNotifier
   Future<bool> changeCurrentVideoQuality(int maxHeight) async {
     final track = _currentTrack;
+    final token = _playToken;
     if (track == null || !canChangeCurrentVideoQuality) return false;
+    final quality = await SettingsState.instance.effectiveAudioQuality();
+    if (token != _playToken || _disposed) return false;
+    final mediaId = track.id.replaceFirst('yt-', '');
+    if (SettingsState.audioBitrateCeiling(quality) == null) {
+      return _audioPlayer.changeCurrentVideoQuality(mediaId, maxHeight);
+    }
+    final streams = await StreamResolverService.instance.resolveVideoStreams(
+      mediaId,
+      quality: '${maxHeight}p',
+      audioQuality: quality,
+    );
+    final videoUrl = streams?.videoUrl;
+    if (token != _playToken || _disposed || streams == null ||
+        videoUrl == null || videoUrl.isEmpty) return false;
     return _audioPlayer.changeCurrentVideoQuality(
-      track.id.replaceFirst('yt-', ''),
+      mediaId,
       maxHeight,
+      audioUrl: streams.audioUrl,
+      videoUrl: videoUrl,
+      headers: streams.headers,
     );
   }
@@ -331,4 +349,5 @@ class PlayerState extends ChangeNotifier
             token,
             audioCounterpart: audioCounterpart,
+            userRequested: true,
             forceRetry: audioCounterpart != null && !_lyricsUsedCounterpart,
           ),
@@ -2219,6 +2238,7 @@ class PlayerState extends ChangeNotifier
     }
 
-    final audioQuality = SettingsState.instance.audioQuality;
-    final isLowData = audioQuality == 'low' || audioQuality == 'ultra_low';
+    final audioQuality = await SettingsState.instance.effectiveAudioQuality();
+    if (token != _playToken || _disposed) return;
+    final hasAudioCeiling = SettingsState.audioBitrateCeiling(audioQuality) != null;
     final videoId = track.id.replaceFirst('yt-', '').trim();
     final hasValidVideoId =
@@ -2230,5 +2250,5 @@ class PlayerState extends ChangeNotifier
     // 1. Direct clean CDN URL (JioSaavn / R2) for high / medium quality
     // (If user selected low or ultra_low, prefer on-device low-bitrate Opus streams first to save data!)
-    if (!isLowData &&
+    if (!hasAudioCeiling && !track.isVideo &&
         track.streamUrl != null &&
         track.streamUrl!.isNotEmpty &&
@@ -2299,5 +2319,5 @@ class PlayerState extends ChangeNotifier
     // 2. Native ExoPlayer + YtEngine Pipeline FIRST on Android for instant playback
     //    (checks 256MB SimpleCache, 500-entry StreamUrlCache, prewarmed cipher/OkHttp pool, and 512KB chunked streaming)
-    if (isAndroid && hasValidVideoId) {
+    if (isAndroid && hasValidVideoId && !hasAudioCeiling) {
       try {
         if (token != _playToken) return;
@@ -2331,4 +2351,5 @@ class PlayerState extends ChangeNotifier
       crossfadeMs: crossfadeMs,
       crossfadeStyle: crossfadeStyle,
+      audioQuality: audioQuality,
     )) {
       return;
@@ -2336,5 +2357,5 @@ class PlayerState extends ChangeNotifier
 
     // 4. Native ExoPlayer retry fallback if resolver failed
-    if (!isAndroid && hasValidVideoId) {
+    if (!isAndroid && hasValidVideoId && !hasAudioCeiling) {
       try {
         if (token != _playToken) return;
@@ -2360,5 +2381,5 @@ class PlayerState extends ChangeNotifier
 
     // 4. Fallback: clean CDN if skipped earlier due to low-data mode
-    if (track.streamUrl != null &&
+    if (!hasAudioCeiling && !track.isVideo && track.streamUrl != null &&
         track.streamUrl!.isNotEmpty &&
         !track.streamUrl!.contains('audio-ssl') &&
@@ -2415,4 +2436,7 @@ class PlayerState extends ChangeNotifier
     void Function(Object e)? onError,
   }) async {
+    final quality = await SettingsState.instance.effectiveAudioQuality();
+    if (track.isVideo || SettingsState.audioBitrateCeiling(quality) != null ||
+        token != _playToken) return false;
     try {
       final hasYtId =
@@ -2459,6 +2483,9 @@ class PlayerState extends ChangeNotifier
     String? crossfadeStyle,
     bool forceRefresh = false,
+    String? audioQuality,
   }) async {
     final videoId = track.id.replaceFirst('yt-', '').trim();
+    final quality = audioQuality ?? await SettingsState.instance.effectiveAudioQuality();
+    if (token != _playToken || _disposed) return false;
 
     if (track.isVideo && videoId.length == 11 && !videoId.contains(' ')) {
@@ -2470,7 +2497,9 @@ class PlayerState extends ChangeNotifier
               videoId,
               quality: SettingsState.instance.videoQuality,
+              audioQuality: quality,
             );
         if (token != _playToken) return false;
         if (streams != null &&
+            streams.videoUrl?.isNotEmpty == true &&
             streams.audioUrl.isNotEmpty &&
             !streams.audioUrl.contains('mzstatic') &&
@@ -2478,4 +2507,5 @@ class PlayerState extends ChangeNotifier
           await _audioPlayer.playUrl(
             url: streams.audioUrl,
+            useResolvedUrl: true,
             mediaId: videoId,
             videoUrl: streams.videoUrl,
@@ -2497,10 +2527,12 @@ class PlayerState extends ChangeNotifier
         }
       }
+      return false;
     }
+    if (track.isVideo) return false;
 
     try {
       final resolved = await StreamResolverService.instance.resolveTrack(
         track,
-        quality: SettingsState.instance.audioQuality,
+        quality: quality,
         forceRefresh: forceRefresh,
       );
@@ -2512,4 +2544,5 @@ class PlayerState extends ChangeNotifier
         await _audioPlayer.playUrl(
           url: resolved.url,
+          useResolvedUrl: true,
           mediaId: videoId,
           headers: resolved.headers.isNotEmpty
@@ -2539,5 +2572,5 @@ class PlayerState extends ChangeNotifier
   }
 
-  void _prefetchNext() {
+  Future<void> _prefetchNext() async {
     if (!_isPlaying || _interruptedByAudioFocus) {
       // Never spend internet bandwidth prefetching while paused or interrupted.
@@ -2601,4 +2634,14 @@ class PlayerState extends ChangeNotifier
     if (_isLocalDeviceTrack(nextTrack)) return;
 
+    final token = _playToken;
+    if (!nextIsOffline &&
+        (await ap.AudioPlayer.isMeteredConnection() ||
+            SettingsState.audioBitrateCeiling(SettingsState.instance.audioQuality) != null ||
+            SettingsState.audioBitrateCeiling(SettingsState.instance.wifiQuality) != null)) {
+      if (token == _playToken && !_disposed) unawaited(_audioPlayer.setNext(null));
+      return;
+    }
+    if (token != _playToken || !_isPlaying || _disposed) return;
+
     final nextKey = nextTrack != null
         ? '${nextTrack.id}:${nextTrack.isVideo}'
@@ -3690,4 +3733,5 @@ class PlayerState extends ChangeNotifier
     int token, {
     bool forceRetry = false,
+    bool userRequested = false,
     bool deferredToPending = false,
     Track? audioCounterpart,
@@ -3704,4 +3748,18 @@ class PlayerState extends ChangeNotifier
       return;
     }
+    if (!userRequested &&
+        LyricsService.instance.getCachedSync(track.id) == null &&
+        DownloadService.instance.getLocalLyrics(track.id) == null &&
+        await ap.AudioPlayer.isMeteredConnection()) {
+      if (token != _playToken || _lyricsFetchingToken == token) return;
+      if (deferredToPending && _pendingLyricsToken == token) {
+        _pendingLyricsReady = true;
+      } else {
+        _isLoadingLyrics = false;
+        notifyListeners();
+      }
+      return;
+    }
+    if (token != _playToken || _disposed) return;
     final hold =
         deferredToPending &&
```

### `mobile/lib/services/settings_service.dart`

```incremental-diff
diff --git a/mobile/lib/services/settings_service.dart b/mobile/lib/services/settings_service.dart
index e0626ea..cf80d50 100644
--- a/mobile/lib/services/settings_service.dart
+++ b/mobile/lib/services/settings_service.dart
@@ -24,4 +24,23 @@ class SettingsState extends ChangeNotifier {
   final Map<String, String> _syncTimestamps = {};
 
+  static int? audioBitrateCeiling(String quality) => switch (quality) {
+    'ultra_low' => 60000,
+    'low' => 85000,
+    'medium' => 140000,
+    _ => null,
+  };
+
+  Future<String> effectiveAudioQuality() async {
+    final metered = await AudioPlayer.isMeteredConnection();
+    const tiers = ['ultra_low', 'low', 'medium', 'high'];
+    int rank(String quality) {
+      final index = tiers.indexOf(quality);
+      return index < 0 ? tiers.length - 1 : index;
+    }
+    final global = rank(audioQuality);
+    final network = rank(metered ? cellularQuality : wifiQuality);
+    return tiers[global < network ? global : network];
+  }
+
   // ==================== AUDIO & VIDEO QUALITY SETTINGS ====================
   // high (160kbps Opus / 320kbps Studio) | medium (128kbps AAC) | low (70kbps Opus Data Saver) | ultra_low (50kbps Opus)
@@ -405,5 +424,8 @@ class SettingsState extends ChangeNotifier {
 
         applyIfNewer('audioQuality', s['audioQuality'], () {
-          _wifiQuality = s['audioQuality'] == 'lossless' ? 'lossless' : (s['audioQuality'] == 'low' ? 'low' : 'high');
+          final quality = s['audioQuality']?.toString();
+          if (const ['ultra_low', 'low', 'medium', 'high', 'lossless'].contains(quality)) {
+            _wifiQuality = quality!;
+          }
           _prefs.setString('zen_wifi_quality', _wifiQuality);
         });
@@ -507,5 +529,4 @@ class SettingsState extends ChangeNotifier {
     StreamResolverService.instance.clearCache();
     AudioPlayer.setGlobalAudioQuality(q);
-    _recordChange('audioQuality', q);
     notifyListeners();
   }
```

### `mobile/lib/services/stream_resolver_service.dart`

```incremental-diff
diff --git a/mobile/lib/services/stream_resolver_service.dart b/mobile/lib/services/stream_resolver_service.dart
index 707b8be..18c119b 100644
--- a/mobile/lib/services/stream_resolver_service.dart
+++ b/mobile/lib/services/stream_resolver_service.dart
@@ -188,5 +188,6 @@ class StreamResolverService {
         if (topId.length == 11) {
           _searchIdCache[searchCacheKey] = topId;
-          if (!kIsWeb &&
+          if (SettingsState.audioBitrateCeiling(qPref) == null &&
+              !kIsWeb &&
               defaultTargetPlatform == TargetPlatform.android &&
               (!forceRefresh || topId != videoId)) {
@@ -364,5 +365,9 @@ class StreamResolverService {
       if (manifest == null) return null;
 
-      final audioStreams = manifest.audioOnly.toList();
+      final ceiling = SettingsState.audioBitrateCeiling(qPref);
+      final audioStreams = manifest.audioOnly.where((stream) {
+        final bits = stream.bitrate.bitsPerSecond;
+        return ceiling == null || (bits > 0 && bits <= ceiling);
+      }).toList();
       final StreamInfo chosen;
 
@@ -404,5 +409,5 @@ class StreamResolverService {
           chosen = audioStreams.first;
         }
-      } else if (manifest.muxed.isNotEmpty) {
+      } else if (ceiling == null && manifest.muxed.isNotEmpty) {
         final muxed = manifest.muxed.toList();
         if (qPref == 'ultra_low') {
@@ -465,7 +470,7 @@ class StreamResolverService {
   static int videoQualityToMaxHeight(String quality) =>
       switch (quality.toLowerCase()) {
-        '8k' => 4320,
-        '4k' => 2160,
-        '2k' => 1440,
+        '8k' || '4320p' => 4320,
+        '4k' || '2160p' => 2160,
+        '2k' || '1440p' => 1440,
         '1080p' => 1080,
         '720p' => 720,
@@ -483,4 +488,5 @@ class StreamResolverService {
     String? quality,
     bool preferMuxed = false,
+    String? audioQuality,
   }) async {
     final videoId = rawVideoId.replaceFirst('yt-', '').trim();
@@ -504,5 +510,7 @@ class StreamResolverService {
     final qPref = quality ?? SettingsState.instance.videoQuality;
     final targetMaxHeight = videoQualityToMaxHeight(qPref);
-    final cacheKey = '${videoId}_${targetMaxHeight}_${preferMuxed ? "m" : "a"}';
+    final audioPref = audioQuality ?? SettingsState.instance.audioQuality;
+    final audioCeiling = SettingsState.audioBitrateCeiling(audioPref);
+    final cacheKey = '${videoId}_${targetMaxHeight}_${preferMuxed ? "m" : "a"}_$audioPref';
 
     final cached = _videoStreamsCache[cacheKey];
@@ -570,6 +578,8 @@ class StreamResolverService {
 
       // 1. Prepare Audio streams
-      final audioPref = SettingsState.instance.audioQuality;
-      final audioList = manifest.audioOnly.toList();
+      final audioList = manifest.audioOnly.where((stream) {
+        final bits = stream.bitrate.bitsPerSecond;
+        return audioCeiling == null || (bits > 0 && bits <= audioCeiling);
+      }).toList();
       if (audioList.isNotEmpty) {
         if (audioPref == 'ultra_low') {
@@ -637,11 +647,4 @@ class StreamResolverService {
         });
         candidates = underOrAtCap;
-      } else if (allVideos.isNotEmpty) {
-        // If all available videos are above target, sort ascending to pick lowest above cap
-        allVideos.sort(
-          (a, b) =>
-              a.videoResolution.height.compareTo(b.videoResolution.height),
-        );
-        candidates = allVideos;
       } else {
         candidates = [];
@@ -650,5 +653,5 @@ class StreamResolverService {
       // 3. Prepare Muxed streams
       MuxedStreamInfo? chosenMuxed;
-      if (manifest.muxed.isNotEmpty) {
+      if (audioCeiling == null && manifest.muxed.isNotEmpty) {
         final muxed = manifest.muxed.toList();
         final underCapMuxed = muxed
@@ -715,29 +718,4 @@ class StreamResolverService {
       }
 
-      // E. Fallback to any muxed stream
-      if (manifest.muxed.isNotEmpty) {
-        final muxed = manifest.muxed.toList();
-        final underCapMuxed = muxed
-            .where((m) => m.videoResolution.height <= targetMaxHeight)
-            .toList();
-        final chosenFallbackMuxed = underCapMuxed.isNotEmpty
-            ? (underCapMuxed..sort(
-                    (a, b) => b.videoResolution.height.compareTo(
-                      a.videoResolution.height,
-                    ),
-                  ))
-                  .first
-            : (muxed..sort(
-                    (a, b) => a.videoResolution.height.compareTo(
-                      b.videoResolution.height,
-                    ),
-                  ))
-                  .first;
-        final url = chosenFallbackMuxed.url.toString();
-        final res = (audioUrl: url, videoUrl: url, headers: streamHeaders);
-        _videoStreamsCache[cacheKey] = res;
-        return res;
-      }
-
       if (audioList.isNotEmpty) {
         final res = (
```

### `mobile/lib/services/zen_player.dart`

```incremental-diff
diff --git a/mobile/lib/services/zen_player.dart b/mobile/lib/services/zen_player.dart
index 74d2743..e599f03 100644
--- a/mobile/lib/services/zen_player.dart
+++ b/mobile/lib/services/zen_player.dart
@@ -214,4 +214,14 @@ class AudioPlayer implements FxEngine {
   }
 
+  static Future<bool> isMeteredConnection() async {
+    try {
+      return await _method.invokeMethod<bool>('isMeteredConnection') ?? false;
+    } on MissingPluginException {
+      return false;
+    } on PlatformException {
+      return false;
+    }
+  }
+
   Future<Map<String, dynamic>?> getPlaybackFormat() async {
     try {
@@ -224,9 +234,21 @@ class AudioPlayer implements FxEngine {
   }
 
-  Future<bool> changeCurrentVideoQuality(String mediaId, int maxHeight) async {
+  Future<bool> changeCurrentVideoQuality(
+    String mediaId,
+    int maxHeight, {
+    String? audioUrl,
+    String? videoUrl,
+    Map<String, String>? headers,
+  }) async {
     try {
       final changed = await _method.invokeMethod<bool>(
         'changeCurrentVideoQuality',
-        {'mediaId': mediaId, 'maxHeight': maxHeight},
+        {
+          'mediaId': mediaId,
+          'maxHeight': maxHeight,
+          'audioUrl': ?audioUrl,
+          'videoUrl': ?videoUrl,
+          'headers': ?headers,
+        },
       );
       return changed ?? false;
@@ -289,4 +311,5 @@ class AudioPlayer implements FxEngine {
     String? mediaId,
     String? videoUrl,
+    bool useResolvedUrl = false,
     Map<String, String>? headers,
     String? title,
@@ -303,4 +326,5 @@ class AudioPlayer implements FxEngine {
         'mediaId': ?mediaId,
         'videoUrl': ?videoUrl,
+        if (useResolvedUrl) 'useResolvedUrl': true,
         'headers': ?headers,
         'title': ?title,
@@ -430,7 +454,7 @@ class ZenPlayer {
     try {
       final res = await _ch.invokeMethod<bool>('isWifiConnected');
-      return res ?? true;
+      return res ?? false;
     } catch (_) {
-      return true;
+      return false;
     }
   }
```

### `mobile/lib/views/details/album_screen.dart`

```incremental-diff
diff --git a/mobile/lib/views/details/album_screen.dart b/mobile/lib/views/details/album_screen.dart
index 70882b2..ddd9666 100644
--- a/mobile/lib/views/details/album_screen.dart
+++ b/mobile/lib/views/details/album_screen.dart
@@ -30,4 +30,5 @@ import '../../services/media_router.dart';
 import '../../services/player_state.dart';
 import '../../services/settings_service.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../../utils/media_normalizer.dart';
 import 'artist_screen.dart';
@@ -448,4 +449,6 @@ class _AlbumScreenState extends State<AlbumScreen>
 
   Future<void> _initVideo(String url) async {
+    if (await AudioPlayer.isMeteredConnection() || !mounted ||
+        !_canShowMotion || _video != null) return;
     final controller = VideoPlayerController.networkUrl(
       Uri.parse(url),
```

### `mobile/lib/views/details/artist_screen.dart`

```incremental-diff
diff --git a/mobile/lib/views/details/artist_screen.dart b/mobile/lib/views/details/artist_screen.dart
index 49e93bb..3a444ec 100644
--- a/mobile/lib/views/details/artist_screen.dart
+++ b/mobile/lib/views/details/artist_screen.dart
@@ -30,4 +30,5 @@ import '../../services/library_store.dart';
 import '../../services/player_state.dart';
 import '../../services/settings_service.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../../utils/media_normalizer.dart';
 import 'album_screen.dart';
@@ -1561,5 +1562,10 @@ class _ArtistScreenState extends State<ArtistScreen>
         '',
       );
-      return '$base=w720-l85-rj';
+      final size = switch (SettingsState.instance.imageQuality) {
+        'low' => 180,
+        'high' => 720,
+        _ => 400,
+      };
+      return '$base=w$size-l85-rj';
     }
     return MediaNormalizer.upgradeBannerUrl(u);
@@ -1657,4 +1663,6 @@ class _ArtistScreenState extends State<ArtistScreen>
 
   Future<void> _initHeroVideo(String url) async {
+    if (await AudioPlayer.isMeteredConnection() || !mounted ||
+        !_canShowMotion || _heroVideo != null) return;
     final controller = VideoPlayerController.networkUrl(
       Uri.parse(url),
@@ -1917,5 +1925,7 @@ class _ArtistScreenState extends State<ArtistScreen>
         }
         _resolveVideosMetadata(info.musicVideos);
-        for (final rel in info.relatedArtists.take(6)) {
+        final metered = await AudioPlayer.isMeteredConnection();
+        if (!mounted) return;
+        for (final rel in info.relatedArtists.take(metered ? 0 : 6)) {
           unawaited(
             ArtistService.instance.fetchAppleMusicHeroBanner(rel.name).then((
```

### `mobile/lib/views/player/player_shell.dart`

```incremental-diff
diff --git a/mobile/lib/views/player/player_shell.dart b/mobile/lib/views/player/player_shell.dart
index 74c8be6..2e601a1 100644
--- a/mobile/lib/views/player/player_shell.dart
+++ b/mobile/lib/views/player/player_shell.dart
@@ -19,4 +19,5 @@ import '../../services/player_state.dart';
 import '../../services/queue_state.dart';
 import '../../services/settings_service.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../lyrics/lyrics_sheet.dart';
 import 'bleed_artwork.dart';
@@ -1232,4 +1233,11 @@ class PlayerShellState extends State<PlayerShell>
     if (key == _trackKey) return;
     _trackKey = key;
+    if (_open && (_panel == _Panel.lyrics || (_landscape && _videoLyrics))) {
+      WidgetsBinding.instance.addPostFrameCallback((_) {
+        if (mounted && _open && _trackKey == key) {
+          context.read<PlayerState>().requestLyricsNow();
+        }
+      });
+    }
     final trackId = track.id?.toString();
     _currentVideoTrackId = trackId;
@@ -1873,13 +1881,10 @@ class PlayerShellState extends State<PlayerShell>
     _showChrome(); // every panel switch starts with the controls visible
 
+    if (p == _Panel.lyrics) context.read<PlayerState>().requestLyricsNow();
+
     // ── LANDSCAPE: the cover stays on the left, only the right pane swaps.
     // One spring on `_bodyIn` drives the whole cross-fade (controls scale /
     // fade out, body lifts / fades in). Interruptible, velocity-carrying.
     if (_landscape) {
-      if (p == _Panel.lyrics) {
-        try {
-          context.read<PlayerState>().requestLyricsNow();
-        } catch (_) {}
-      }
       if (p == _Panel.art) {
         _bodyShowing = false;
@@ -2437,17 +2442,4 @@ class PlayerShellState extends State<PlayerShell>
     _syncPlaying(_playing);
 
-    if (_panel == _Panel.lyrics &&
-        !player.isLoadingLyrics &&
-        !player.hasLyrics) {
-      WidgetsBinding.instance.addPostFrameCallback((_) {
-        if (!mounted) return;
-        if (_panel == _Panel.lyrics &&
-            !player.isLoadingLyrics &&
-            !player.hasLyrics) {
-          _setPanel(_Panel.art);
-        }
-      });
-    }
-
     // pre-mount the sheet once, so opening never builds it mid-animation
     _warmTimer ??= Timer(const Duration(milliseconds: 700), () {
@@ -5841,4 +5833,7 @@ class _AppleMotionTrackCoverState extends State<_AppleMotionTrackCover>
 
   Future<void> _resolveMotion(String url) async {
+    if (await AudioPlayer.isMeteredConnection() || !mounted ||
+        !_appResumed || !_tickerActive || _reduceMotion || !widget.active ||
+        widget.motionUrl != url || _vc != null) return;
     final c = VideoPlayerController.networkUrl(
       Uri.parse(url),
```

### `mobile/lib/views/search/search_screen.dart`

```incremental-diff
diff --git a/mobile/lib/views/search/search_screen.dart b/mobile/lib/views/search/search_screen.dart
index 0e0d098..b4f72bb 100644
--- a/mobile/lib/views/search/search_screen.dart
+++ b/mobile/lib/views/search/search_screen.dart
@@ -33,4 +33,5 @@ import '../../services/library_store.dart';
 import '../../services/media_router.dart';
 import '../../services/player_state.dart';
+import '../../services/zen_player.dart' show AudioPlayer;
 import '../../services/search_nav.dart';
 import '../../services/stream_resolver_service.dart';
@@ -1053,13 +1054,13 @@ class _SearchScreenState extends State<SearchScreen>
           ];
           if (prewarmIds.isNotEmpty) {
-            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
-              if (mounted) {
-                context.read<PlayerState>().prefetchTracks(
-                  prewarmIds.take(2).toList(),
-                );
+            unawaited(() async {
+              if (await AudioPlayer.isMeteredConnection() || !mounted ||
+                  id != _searchRequestId) return;
+              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
+                context.read<PlayerState>().prefetchTracks(prewarmIds.take(2).toList());
+              } else {
+                StreamResolverService.instance.prewarmTrackIds(prewarmIds, limit: 2);
               }
-            } else {
-              StreamResolverService.instance.prewarmTrackIds(prewarmIds, limit: 2);
-            }
+            }());
           }
           setState(() {
```

### `mobile/lib/views/settings/settings_screen.dart`

```incremental-diff
diff --git a/mobile/lib/views/settings/settings_screen.dart b/mobile/lib/views/settings/settings_screen.dart
index d98b2e6..29bb73f 100644
--- a/mobile/lib/views/settings/settings_screen.dart
+++ b/mobile/lib/views/settings/settings_screen.dart
@@ -836,17 +836,33 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
   }
 
-  Future<void> _pickAudioQuality(SettingsState s) async {
+  Future<void> _pickAudioQuality(
+    SettingsState s, {
+    bool cellular = false,
+    bool wifi = false,
+  }) async {
+    final title = cellular ? 'Metered Audio Quality' : wifi ? 'Wi-Fi Audio Quality' : 'Audio Quality';
+    final preferredQuality = cellular ? s.cellularQuality : wifi ? s.wifiQuality : s.audioQuality;
     await _showQualityPickerSheet(
       context: context,
-      title: 'Audio Quality',
-      subtitle: 'Streaming fidelity for music playback',
+      title: title,
+      subtitle: cellular
+          ? 'Maximum quality on mobile data and metered Wi-Fi'
+          : wifi
+          ? 'Maximum quality on unmetered connections'
+          : 'Maximum quality across all connections',
       options: _audioQualityOptions,
-      currentCode: s.audioQuality,
+      currentCode: preferredQuality == 'lossless' ? 'high' : preferredQuality,
       isAudio: true,
       onSelected: (code) {
-        s.setAudioQuality(code);
+        if (cellular) {
+          s.setCellularQuality(code);
+        } else if (wifi) {
+          s.setWifiQuality(code);
+        } else {
+          s.setAudioQuality(code);
+        }
         appleToast(
           context,
-          'Audio quality set to ${_audioQualityLabel(code)}',
+          '$title set to ${_audioQualityLabel(code)}',
           icon: CupertinoIcons.waveform,
         );
@@ -1095,4 +1111,16 @@ class _SettingsScreenState extends State<SettingsScreen> with HideDocksMixin {
               onTap: () => _pickAudioQuality(s),
             ),
+            AMRow(
+              title: 'Wi-Fi Audio Quality',
+              value: _audioQualityLabel(s.wifiQuality == 'lossless' ? 'high' : s.wifiQuality),
+              chevron: true,
+              onTap: () => _pickAudioQuality(s, wifi: true),
+            ),
+            AMRow(
+              title: 'Metered Audio Quality',
+              value: _audioQualityLabel(s.cellularQuality),
+              chevron: true,
+              onTap: () => _pickAudioQuality(s, cellular: true),
+            ),
             AMRow(
               title: 'Video Streaming Quality',
```

