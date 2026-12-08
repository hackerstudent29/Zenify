package com.zenify.mobile.yt

import android.content.Context
import android.util.Log
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.InnerTubeLogger
import com.metrolist.innertubex.cipher.PlayerConfigRepository
import com.metrolist.innertubex.cipher.RemotePlayerConfigStore
import com.metrolist.innertubex.cipher.YouTubeCipherService
import com.metrolist.innertubex.extraction.AudioQuality
import com.metrolist.innertubex.extraction.ContentHints
import com.metrolist.innertubex.extraction.ExtractedStream
import com.metrolist.innertubex.extraction.InnerTubeExtractor
import com.metrolist.innertubex.extraction.StreamResolveException
import com.metrolist.innertubex.extraction.YtConfigParser
import com.metrolist.innertubex.extraction.YtConfigParserImpl
import com.metrolist.innertubex.extraction.strategy.ClientFailureKind
import com.metrolist.innertubex.extraction.strategy.ClientFallbackStrategy
import com.metrolist.innertubex.extraction.strategy.ClientHealthMonitor
import com.metrolist.innertubex.extraction.strategy.ClientHealthScope
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.HttpClient
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

object YtEngine {
    private const val TAG = "YtEngine"
    private const val EXCLUDE_TTL_MS = 2 * 60_000L // 2 minutes failure cooldown per video
    private const val AUDIO_BUDGET_MS = 4_500L
    private const val VIDEO_BUDGET_MS = 14_000L

    @Volatile var videoMaxHeight: Int = 1080 // set from the settings quality

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val inflight = ConcurrentHashMap<String, Deferred<Resolved>>()
    private val excluded = ConcurrentHashMap<String, Pair<Set<String>, Long>>()
    val urlCache = StreamUrlCache()

    private val lastCipherRefresh = AtomicLong(0)
    private val prefetching = AtomicInteger(0)

    @Volatile
    var currentQuality: String = "high"

    data class Resolved(
        val url: String,
        val headers: Map<String, String>,
        val client: String,
        val itag: Int?,
        val expiresInSec: Int,
        val contentLength: Long?,
        val loudnessDb: Double?,
        val title: String?,
        val artist: String?,
        val videoUrl: String? = null,
        val videoWidth: Int? = null,
        val videoHeight: Int? = null,
        val isHls: Boolean = false,
    )

    private val ktorClient: HttpClient by lazy {
        HttpClient(OkHttp) {
            engine {
                preconfigured = Net.api
            }
            install(ContentNegotiation) {
                json(Json {
                    ignoreUnknownKeys = true
                    isLenient = true
                })
            }
        }
    }

    private val innerTube: InnerTube by lazy {
        InnerTube(httpClient = ktorClient)
    }

    @Volatile
    private var cipherServiceInstance: YouTubeCipherService? = null

    private val cipherService: YouTubeCipherService
        get() = cipherServiceInstance ?: synchronized(this) {
            cipherServiceInstance ?: YouTubeCipherService(httpClient = ktorClient).also { cipherServiceInstance = it }
        }

    private class AndroidPlayerConfigRepository(context: Context) : PlayerConfigRepository {
        private val preferences = context.getSharedPreferences("innertubex_player_config", Context.MODE_PRIVATE)

        override val enabled: Boolean = true
        override val sourceUrl: String = PLAYER_CONFIG_URL
        override val defaultSourceUrl: String = PLAYER_CONFIG_URL
        override var cachedJson: String
            get() = preferences.getString("json", "").orEmpty()
            set(value) = preferences.edit().putString("json", value).apply()
        override var cachedAtMs: Long
            get() = preferences.getLong("cached_at_ms", 0L)
            set(value) = preferences.edit().putLong("cached_at_ms", value).apply()
        override var cachedSourceUrl: String
            get() = preferences.getString("source_url", "").orEmpty()
            set(value) = preferences.edit().putString("source_url", value).apply()
        override var cachedEtag: String
            get() = preferences.getString("etag", "").orEmpty()
            set(value) = preferences.edit().putString("etag", value).apply()

        private companion object {
            const val PLAYER_CONFIG_URL =
                "https://raw.githubusercontent.com/MetrolistGroup/faraday/master/registry/player_configs.json"
        }
    }

    private fun YtConfigParser.withEmbeddedConfigFallback(): YtConfigParser =
        object : YtConfigParser by this {
            override suspend fun fetchConfig(
                videoId: String,
                useLoginCookies: Boolean,
            ) =
                try {
                    this@withEmbeddedConfigFallback.fetchConfig(videoId, useLoginCookies)
                } catch (e: IllegalStateException) {
                    this@withEmbeddedConfigFallback.fetchEmbeddedConfig(videoId, useLoginCookies = false)
                }
        }

    private object ZenifyClientStrategy : ClientFallbackStrategy {
        override fun resolveClients(hints: ContentHints): List<YouTubeClient> {
            return if (hints.wantVideo) {
                listOf(
                    YouTubeClient.ANDROID_VR_NO_AUTH,
                    YouTubeClient.ANDROID_VR_1_65_10,
                    YouTubeClient.IOS,
                    YouTubeClient.VISIONOS,
                    YouTubeClient.ANDROID,
                    YouTubeClient.TVHTML5_SIMPLY,
                    YouTubeClient.WEB,
                    YouTubeClient.WEB_REMIX,
                )
            } else {
                listOf(
                    YouTubeClient.ANDROID_VR_NO_AUTH,
                    YouTubeClient.IOS,
                    YouTubeClient.ANDROID_MUSIC,
                    YouTubeClient.ANDROID,
                    YouTubeClient.ANDROID_VR_1_65_10,
                    YouTubeClient.VISIONOS,
                    YouTubeClient.IOS_MUSIC,
                    YouTubeClient.TVHTML5_SIMPLY,
                    YouTubeClient.WEB_REMIX,
                    YouTubeClient.WEB,
                )
            }
        }
    }

    /** Tracks client blocks/failures across tracks so blocked clients are skipped automatically on subsequent plays. */
    private object ZenifyClientHealthMonitor : ClientHealthMonitor {
        private const val PENALTY_MS = 45_000L
        private val blockedUntil = ConcurrentHashMap<String, Long>()

        private fun key(clientId: String, wantVideo: Boolean) = "$clientId#$wantVideo"

        override fun scoreAdjustment(clientId: String, scope: ClientHealthScope?): Int {
            val wantVideo = scope?.wantVideo ?: false
            val until = blockedUntil[key(clientId, wantVideo)] ?: return 0
            return if (System.currentTimeMillis() < until) -1000 else {
                blockedUntil.remove(key(clientId, wantVideo))
                0
            }
        }

        override fun recordSuccess(clientId: String, scope: ClientHealthScope?) {
            val wantVideo = scope?.wantVideo ?: false
            blockedUntil.remove(key(clientId, wantVideo))
        }

        override fun recordFailure(
            clientId: String,
            kind: ClientFailureKind,
            scope: ClientHealthScope?,
        ) {
            val wantVideo = scope?.wantVideo ?: false
            val ttl = when (kind) {
                ClientFailureKind.MEDIA_FORBIDDEN,
                ClientFailureKind.TOKEN,
                ClientFailureKind.PLAYABILITY -> PENALTY_MS
                else -> 60_000L
            }
            blockedUntil[key(clientId, wantVideo)] = System.currentTimeMillis() + ttl
            Log.w(TAG, "Client health penalized: client=$clientId kind=$kind wantVideo=$wantVideo")
        }

        fun markForbidden(clientId: String) {
            blockedUntil[key(clientId, false)] = System.currentTimeMillis() + PENALTY_MS
            blockedUntil[key(clientId, true)] = System.currentTimeMillis() + PENALTY_MS
        }

        fun clear() = blockedUntil.clear()
    }

    @Volatile
    private var poTokenGenerator: PoTokenGenerator? = null

    @Volatile
    var appContext: Context? = null
    @Volatile
    private var extractorInstance: InnerTubeExtractor? = null

    fun init(context: Context) {
        val appCtx = context.applicationContext
        appContext = appCtx
        if (extractorInstance == null) {
            synchronized(this) {
                if (extractorInstance == null) {
                    val configRepo = AndroidPlayerConfigRepository(appCtx)
                    val remoteStore = RemotePlayerConfigStore(ktorClient, configRepo, InnerTubeLogger.NONE)
                    val cipher = YouTubeCipherService(
                        httpClient = ktorClient,
                        remotePlayerConfigStore = remoteStore,
                        logger = InnerTubeLogger.NONE
                    )
                    cipherServiceInstance = cipher

                    val rawParser = YtConfigParserImpl(
                        httpClient = ktorClient,
                        innerTube = innerTube,
                        cipherService = cipher
                    )
                    val safeParser = rawParser.withEmbeddedConfigFallback()

                    val poTokenGen = PoTokenGenerator(appCtx)
                    poTokenGenerator = poTokenGen

                    extractorInstance = InnerTubeExtractor(
                        configParser = safeParser,
                        cipherService = cipher,
                        innerTube = innerTube,
                        fallbackStrategy = ZenifyClientStrategy,
                        tokenProvider = poTokenGen,
                        clientHealthMonitor = ZenifyClientHealthMonitor,
                        logger = InnerTubeLogger.NONE,
                    )
                }
            }
        }
    }

    private fun getExtractor(): InnerTubeExtractor {
        return extractorInstance ?: error("YtEngine must be initialized with Context via init(context)")
    }

    suspend fun resolve(
        videoId: String,
        force: Boolean = false,
        wantVideo: Boolean = false,
        quality: String = currentQuality,
        maxVideoHeight: Int? = null,
        allowHls: Boolean = true,
    ): Resolved {
        val effectiveQuality = if (quality.isNotBlank()) quality else currentQuality
        val effectiveMaxHeight = (maxVideoHeight ?: videoMaxHeight).coerceAtLeast(144)
        val hlsTag = if (allowHls) "" else "#nohls"
        val cacheKey = if (wantVideo) {
            "$videoId#video#${effectiveMaxHeight}p#$effectiveQuality$hlsTag"
        } else {
            "$videoId#$effectiveQuality"
        }
        if (force) {
            urlCache.invalidate(videoId)
            excluded.remove(videoId)
        } else {
            urlCache[cacheKey]?.let { cached ->
                val videoOk = !wantVideo ||
                    (!cached.videoUrl.isNullOrBlank() &&
                        (allowHls || (!cached.videoUrl.contains("/manifest/hls") && !cached.videoUrl.contains(".m3u8"))))
                if (videoOk) {
                    return cached.toResolved()
                }
            }
        }
        val d = inflight.getOrPut(cacheKey) {
            scope.async {
                doResolve(
                    videoId,
                    wantVideo = wantVideo,
                    cacheKey = cacheKey,
                    quality = effectiveQuality,
                    maxVideoHeight = effectiveMaxHeight,
                    allowHls = allowHls,
                )
            }
        }
        return try {
            d.await()
        } finally {
            inflight.remove(cacheKey, d)
        }
    }

    private suspend fun doResolve(
        videoId: String,
        wantVideo: Boolean,
        cacheKey: String,
        quality: String,
        maxVideoHeight: Int = videoMaxHeight,
        allowHls: Boolean = true,
    ): Resolved {
        val gen = urlCache.generation(cacheKey)
        val aq = if (quality == "low" || quality == "ultra_low") AudioQuality.LOW else AudioQuality.HIGH

        suspend fun runPass(passAllowHls: Boolean, maxAttempts: Int, clearPermanentOnFailure: Boolean): Resolved? {
            val ex = excludedClients(videoId).toMutableSet()
            var clearedOnce = false
            for (attempt in 0 until maxAttempts) {
                val s = try {
                    extract(videoId, ex, aq, wantVideo, maxVideoHeight, passAllowHls)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: StreamResolveException) {
                    Log.w(TAG, "extract failed ($videoId, hls=$passAllowHls, ex=$ex): ${e.message}")
                    if (!clearedOnce && ex.isNotEmpty() && clearPermanentOnFailure) {
                        clearedOnce = true
                        ex.clear()
                        excluded.remove(videoId)
                        continue
                    }
                    return null
                } catch (e: Throwable) {
                    Log.w(TAG, "extract error ($videoId, hls=$passAllowHls, ex=$ex): ${e.message}")
                    if (!clearedOnce && ex.isNotEmpty() && clearPermanentOnFailure) {
                        clearedOnce = true
                        ex.clear()
                        excluded.remove(videoId)
                        continue
                    }
                    return null
                }
                if (s.sabrBootstrap != null) {
                    excludeClient(videoId, s.clientName)
                    ex += s.clientName
                    continue
                }
                if (s.audioUrl.isBlank()) {
                    excludeClient(videoId, s.clientName)
                    ex += s.clientName
                    continue
                }
                if (!passAllowHls) {
                    val targetUrl = if (wantVideo) s.videoUrl else s.audioUrl
                    val isHlsUrl = targetUrl.isNullOrBlank() ||
                        targetUrl.contains("/manifest/hls") ||
                        targetUrl.contains(".m3u8")
                    if (isHlsUrl) {
                        if (wantVideo) {
                            excludeClient(videoId, s.clientName)
                        }
                        ex += s.clientName
                        continue
                    }
                }
                // Return immediately without blocking network probe; ExoPlayer handles native byte ranges
                return s.toResolved()
            }
            return null
        }

        val result = withTimeoutOrNull(if (wantVideo) VIDEO_BUDGET_MS else AUDIO_BUDGET_MS) {
            if (!wantVideo) {
                // Single pass per capability: InnerTubeExtractor.extract already iterates all ZenifyClientStrategy clients internally.
                runPass(passAllowHls = false, maxAttempts = 1, clearPermanentOnFailure = false)
                    ?: if (allowHls) {
                        runPass(passAllowHls = true, maxAttempts = 1, clearPermanentOnFailure = false)
                    } else {
                        null
                    }
            } else {
                runPass(
                    passAllowHls = allowHls,
                    maxAttempts = 1,
                    clearPermanentOnFailure = true,
                )
            }
        }
        if (result == null) {
            throw IOException("resolve failed/timeout: $videoId")
        }
        urlCache.put(cacheKey, result, gen)
        return result
    }

    private suspend fun extract(
        id: String,
        ex: Set<String>,
        q: AudioQuality,
        wantVideo: Boolean = false,
        maxVideoHeight: Int = videoMaxHeight,
        allowHls: Boolean = true,
    ): ExtractedStream {
        val hints = ContentHints(
            wantVideo = wantVideo,
            maxVideoHeight = if (wantVideo) maxVideoHeight else null,
        ).withStreamCapabilities(
            allowHls = allowHls,
            allowSabr = false,
            allowBoundedRange = true, // Must allow bounded range: YouTube video streams require byte range requests
        )
        return getExtractor().extract(
            videoId = id,
            hints = hints,
            excludedClients = ex,
            audioQuality = q,
            clientPlaybackNonce = UUID.randomUUID().toString(),
        ) ?: throw StreamResolveException(
            StreamResolveException.Reason.NO_PLAYABLE_STREAM,
            "No playable stream found for $id"
        )
    }

    private fun ExtractedStream.toResolved(): Resolved {
        val headers = StreamHeaders.forClient(clientName, this.headers)
        val now = System.currentTimeMillis()
        val expiresMs = expiresAt?.toEpochMilliseconds() ?: (now + 6 * 3600 * 1000L)
        val expiresInSec = ((expiresMs - now) / 1000).coerceAtLeast(0).toInt()
        val isHls = audioUrl.contains("/manifest/hls") ||
            audioUrl.contains(".m3u8") ||
            (videoUrl ?: "").let { it.contains("/manifest/hls") || it.contains(".m3u8") }
        return Resolved(
            url = audioUrl,
            headers = headers,
            client = clientName,
            itag = itag,
            expiresInSec = expiresInSec,
            contentLength = contentLengthBytes,
            loudnessDb = loudnessDb,
            title = mediaMetadata?.title,
            artist = mediaMetadata?.author,
            videoUrl = videoUrl,
            videoWidth = videoWidth,
            videoHeight = videoHeight,
            isHls = isHls,
        )
    }

    private fun excludeClient(videoId: String, client: String) {
        excluded.compute(videoId) { _, e -> ((e?.first ?: emptySet()) + client) to System.currentTimeMillis() }
        val now = System.currentTimeMillis(); val last = lastCipherRefresh.get()
        if (now - last > 60_000 && lastCipherRefresh.compareAndSet(last, now)) {
            scope.launch { try { cipherService.refreshAfterStreamRejection() } catch (e: Throwable) {} }
        }
    }

    fun markClientFailed(videoId: String, client: String) { // used by playback 403 path
        excludeClient(videoId, client)
        urlCache.invalidate(videoId)
    }

    private fun excludedClients(videoId: String): Set<String> {
        val entry = excluded[videoId] ?: return emptySet()
        val (set, timestamp) = entry
        return if (System.currentTimeMillis() - timestamp < EXCLUDE_TTL_MS) {
            set
        } else {
            excluded.remove(videoId)
            emptySet()
        }
    }

    fun prefetch(videoIds: List<String>) {
        if (!prefetching.compareAndSet(0, 1)) return
        scope.launch {
            try {
                val jobs = videoIds
                    .filterNot { it.startsWith("/") || it.startsWith("file://") || it.startsWith("content://") }
                    .take(3)
                    .mapNotNull { id ->
                    val key = "$id#$currentQuality"
                    if (urlCache[key] != null || inflight.containsKey(key)) {
                        null
                    } else {
                        launch {
                            try {
                                resolve(id)
                            } catch (e: Throwable) {
                                if (e is CancellationException) throw e
                                Log.w(TAG, "Prefetch skipped $id: ${e.message}")
                            }
                        }
                    }
                }
                jobs.forEach { it.join() }
            } finally { prefetching.set(0) }
        }
    }

    fun prewarm() {
        scope.launch {
            try {
                getExtractor().prewarm()
                cipherService.prewarmEjs()
            } catch (e: Throwable) {
                Log.w(TAG, "Prewarm failed: ${e.message}")
            }
        }
    }

    fun clearAll(context: Context) {
        urlCache.clear()
        excluded.clear()
        ZenifyClientHealthMonitor.clear()
        scope.launch {
            try {
                poTokenGenerator?.invalidateAttestation()
            } catch (e: Throwable) {}
        }
    }
}
