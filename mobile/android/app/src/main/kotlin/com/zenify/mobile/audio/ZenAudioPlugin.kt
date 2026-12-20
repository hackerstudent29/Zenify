package com.zenify.mobile.audio

import android.content.Context
import android.database.ContentObserver
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.AudioPlaybackConfiguration
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.Timeline
import androidx.media3.common.VideoSize
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.analytics.PlayerId
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.source.TrackGroupArray
import androidx.media3.exoplayer.trackselection.ExoTrackSelection
import androidx.media3.exoplayer.upstream.Allocator
import com.zenify.mobile.yt.YtDataSource
import com.zenify.mobile.yt.YtEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

/**
 * Channels:
 *  - MethodChannel  zenify/audio           play / setNext / prefetch / prewarm / clearAllCaches / pause / resume / stop / seek / setVolume / setFx / dispose / setLifecycle
 *  - EventChannel   zenify/audio/events    {type: state|position|duration|resolved|error, ...}
 *  - EventChannel   zenify/audio/spectrum  List<double>(36) at about 30 fps
 */
@OptIn(UnstableApi::class)
class ZenAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    companion object {
        @Volatile
        var activeHeaders: Map<String, String> = emptyMap()
        @Volatile
        var currentMediaId: String? = null
    }

    private lateinit var ctx: Context
    private val main = Handler(Looper.getMainLooper())
    private var processor = ZenFxProcessor()
    private var player: ExoPlayer? = null
    private var fadePlayer: ExoPlayer? = null
    private var sourceFactory: MediaSource.Factory? = null
    private var events: EventChannel.EventSink? = null
    private var spectrumSink: EventChannel.EventSink? = null
    private var textureRegistry: TextureRegistry? = null
    private var videoTextureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var videoSurface: Surface? = null
    private var pluginScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var videoJob: Job? = null
    private var useResolvedSource = false
    private val videoIds = ConcurrentHashMap.newKeySet<String>() // next tracks that want video
    @Volatile private var isCurrentVideo: Boolean = false
    @Volatile private var normalizeVolume: Boolean = false
    @Volatile private var currentSongLoudnessDb: Double? = null
    @Volatile private var retriedId: String? = null
    @Volatile private var retriedCount: Int = 0
    private val playGeneration = AtomicInteger(0)
    private val nextGeneration = AtomicInteger(0)
    private var lastDuration = -1L
    private var pending = PlaybackParameters(1f, 1f)

    // ───────────────── AUDIO FOCUS & NETWORK POWER ENGINE ─────────────────
    @Volatile private var allowNetworkBuffering: Boolean = true
    @Volatile private var hasAudioFocus: Boolean = false
    @Volatile private var resumeOnFocusGain: Boolean = false
    @Volatile private var pausedFocusPositionMs: Long = 0L
    @Volatile private var focusLostAtMs: Long = 0L
    @Volatile private var sawExternalAudioAfterLoss: Boolean = false
    @Volatile private var isDuckedByFocus: Boolean = false
    @Volatile private var isDuckedByNotifPlayback: Boolean = false
    @Volatile private var transientPauseGraceActive: Boolean = false
    @Volatile private var duckStartedAtMs: Long = 0L

    private var focusRequest: AudioFocusRequest? = null
    private var playbackCallback: Any? = null
    private var notificationMonitorCallback: Any? = null
    private var quietResumeRunnable: Runnable? = null
    private var transientCheckRunnable: Runnable? = null
    private var transientLateCheckRunnable: Runnable? = null
    private var duckRampRunnable: Runnable? = null
    private var duckWatchdogRunnable: Runnable? = null
    private var notifRestoreRunnable: Runnable? = null

    private val audioManager: AudioManager?
        get() = if (::ctx.isInitialized) ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager else null

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        main.post {
            Log.d("ZenAudioPlugin", "onAudioFocusChange=$focusChange playing=${player?.isPlaying}")
            when (focusChange) {
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    transientPauseGraceActive = false
                    startDuckingForNotification(fromFocusChange = true)
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    val am = audioManager
                    if (am?.mode == AudioManager.MODE_NORMAL &&
                        !isExternalAudioActive(null) &&
                        !isExternalRecordingActive()
                    ) {
                        // Notifications on many OEM ROMs request AUDIOFOCUS_GAIN_TRANSIENT before
                        // starting their notification AudioTrack (or via SoundPool). Duck immediately
                        // without stopping playback, and re-verify shortly that no media/call/mic starts.
                        transientPauseGraceActive = true
                        startDuckingForNotification(fromFocusChange = true)
                        scheduleTransientNotificationRecheck()
                    } else {
                        resetDuckingImmediate()
                        pauseForExternalAudio(permanentLoss = false)
                    }
                }
                AudioManager.AUDIOFOCUS_LOSS -> {
                    resetDuckingImmediate()
                    pauseForExternalAudio(permanentLoss = true)
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    transientPauseGraceActive = false
                    transientCheckRunnable?.let { main.removeCallbacks(it) }
                    transientCheckRunnable = null
                    transientLateCheckRunnable?.let { main.removeCallbacks(it) }
                    transientLateCheckRunnable = null
                    stopPlaybackMonitor()
                    hasAudioFocus = true
                    if (resumeOnFocusGain) {
                        resumeAfterExternalAudio()
                    } else if (isDuckedByFocus || isDuckedByNotifPlayback || duckVol < 0.99f) {
                        restoreVolumeAfterNotification()
                    }
                }
            }
        }
    }

    private fun requestAudioFocus(): Boolean {
        val am = audioManager ?: return true
        val res = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    android.media.AudioAttributes.Builder()
                        .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                        .setContentType(android.media.AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setWillPauseWhenDucked(false)
                .setAcceptsDelayedFocusGain(true)
                .setOnAudioFocusChangeListener(focusChangeListener, main)
                .build()
                .also { focusRequest = it }
            am.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            am.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
        return when (res) {
            AudioManager.AUDIOFOCUS_REQUEST_GRANTED -> {
                hasAudioFocus = true
                true
            }
            AudioManager.AUDIOFOCUS_REQUEST_DELAYED -> {
                hasAudioFocus = false
                resumeOnFocusGain = true
                false
            }
            else -> {
                hasAudioFocus = false
                false
            }
        }
    }

    private fun abandonAudioFocus() {
        hasAudioFocus = false
        transientCheckRunnable?.let { main.removeCallbacks(it) }
        transientCheckRunnable = null
        stopPlaybackMonitor()
        stopNotificationMonitor()
        resetDuckingImmediate()
        val am = audioManager ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { am.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(focusChangeListener)
            }
        } catch (_: Throwable) {}
    }

    private fun isNotificationUsage(usage: Int): Boolean = when (usage) {
        android.media.AudioAttributes.USAGE_NOTIFICATION,
        android.media.AudioAttributes.USAGE_NOTIFICATION_COMMUNICATION_INSTANT,
        android.media.AudioAttributes.USAGE_NOTIFICATION_COMMUNICATION_DELAYED,
        android.media.AudioAttributes.USAGE_NOTIFICATION_EVENT -> true
        else -> false
    }

    private fun isNotificationPlaybackActive(configs: List<AudioPlaybackConfiguration>?): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val am = audioManager ?: return false
        val activeConfigs = configs ?: try {
            am.activePlaybackConfigurations
        } catch (_: Throwable) {
            emptyList()
        }
        return activeConfigs.any { cfg -> isNotificationUsage(cfg.audioAttributes.usage) }
    }

    private fun isExternalRecordingActive(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return false
        val am = audioManager ?: return false
        return try {
            am.activeRecordingConfigurations.isNotEmpty()
        } catch (_: Throwable) {
            false
        }
    }

    private fun isExternalAudioActive(configs: List<AudioPlaybackConfiguration>?): Boolean {
        val am = audioManager ?: return false
        if (am.mode != AudioManager.MODE_NORMAL) return true
        val ownMediaCount =
            (if (player?.isPlaying == true) 1 else 0) +
            (if (fadePlayer?.isPlaying == true) 1 else 0) +
            (if (xf?.inn?.isPlaying == true && xf?.inn !== player) 1 else 0)
        if (am.isMusicActive && ownMediaCount == 0) return true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val activeConfigs = configs ?: try {
            am.activePlaybackConfigurations
        } catch (_: Throwable) {
            emptyList()
        }
        val mediaCount = activeConfigs.count { cfg ->
            cfg.audioAttributes.usage == android.media.AudioAttributes.USAGE_MEDIA
        }
        if (mediaCount > ownMediaCount) return true
        return activeConfigs.any { cfg ->
            when (cfg.audioAttributes.usage) {
                android.media.AudioAttributes.USAGE_GAME,
                android.media.AudioAttributes.USAGE_VOICE_COMMUNICATION,
                android.media.AudioAttributes.USAGE_NOTIFICATION_RINGTONE,
                android.media.AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE,
                android.media.AudioAttributes.USAGE_ASSISTANT,
                android.media.AudioAttributes.USAGE_UNKNOWN -> true
                else -> false
            }
        }
    }

    private fun applyCurrentVolume() {
        if (xf != null) return
        val v = effectiveVol()
        val p = player
        if (p != null && p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
            p.volume = v
        }
        val fp = fadePlayer
        if (fp != null && fp.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
            fp.volume = v
        }
    }

    private fun animateDuckVolume(target: Float, durationMs: Long) {
        duckRampRunnable?.let { main.removeCallbacks(it) }
        duckRampRunnable = null
        val clamped = target.coerceIn(0.15f, 1f)
        val start = duckVol
        if (abs(start - clamped) < 0.01f || durationMs <= 0L) {
            duckVol = clamped
            applyCurrentVolume()
            return
        }
        val startedAt = SystemClock.uptimeMillis()
        val r = object : Runnable {
            override fun run() {
                val t = ((SystemClock.uptimeMillis() - startedAt).toFloat() / durationMs.toFloat())
                    .coerceIn(0f, 1f)
                // Smooth ease-out curve so volume duck/restore has zero clicks.
                val eased = 1f - (1f - t) * (1f - t)
                duckVol = start + (clamped - start) * eased
                applyCurrentVolume()
                if (t < 1f) {
                    main.postDelayed(this, 16L)
                } else {
                    duckRampRunnable = null
                }
            }
        }
        duckRampRunnable = r
        main.post(r)
    }

    private fun startDuckingForNotification(fromFocusChange: Boolean) {
        val p = player
        val isPlaybackLive = p?.playWhenReady == true ||
            p?.isPlaying == true ||
            fadePlayer?.isPlaying == true ||
            xf != null
        if (!isPlaybackLive || resumeOnFocusGain) return

        notifRestoreRunnable?.let { main.removeCallbacks(it) }
        notifRestoreRunnable = null
        if (fromFocusChange) {
            isDuckedByFocus = true
        } else {
            isDuckedByNotifPlayback = true
        }
        duckStartedAtMs = SystemClock.elapsedRealtime()
        val target = if (isDuckedByFocus) 0.36f else 0.48f
        if (duckVol > target + 0.01f) {
            animateDuckVolume(target, 95L)
        }
        emit(
            mapOf(
                "type" to "audioFocus",
                "state" to "ducked",
                "positionMs" to (p?.currentPosition ?: 0L).coerceAtLeast(0L)
            )
        )
        scheduleDuckWatchdog()
    }

    private fun scheduleDuckWatchdog() {
        duckWatchdogRunnable?.let { main.removeCallbacks(it) }
        val r = object : Runnable {
            override fun run() {
                if (!isDuckedByFocus && !isDuckedByNotifPlayback) {
                    duckWatchdogRunnable = null
                    return
                }
                val elapsed = SystemClock.elapsedRealtime() - duckStartedAtMs
                val notifStillActive = isNotificationPlaybackActive(null)
                // Restore as soon as the notification chime finishes (min 650ms grace if focus-driven),
                // or enforce a 4s safety cap so the player never stays ducked indefinitely.
                if ((!notifStillActive && (elapsed >= 650L || !isDuckedByFocus)) || elapsed >= 4000L) {
                    duckWatchdogRunnable = null
                    restoreVolumeAfterNotification()
                } else {
                    main.postDelayed(this, 350L)
                }
            }
        }
        duckWatchdogRunnable = r
        main.postDelayed(r, 700L)
    }

    private fun restoreVolumeAfterNotification() {
        notifRestoreRunnable?.let { main.removeCallbacks(it) }
        notifRestoreRunnable = null
        duckWatchdogRunnable?.let { main.removeCallbacks(it) }
        duckWatchdogRunnable = null
        val wasDucked = isDuckedByFocus || isDuckedByNotifPlayback || duckVol < 0.99f
        isDuckedByFocus = false
        isDuckedByNotifPlayback = false
        if (wasDucked) {
            animateDuckVolume(1f, 220L)
            emit(
                mapOf(
                    "type" to "audioFocus",
                    "state" to "unducked",
                    "positionMs" to (player?.currentPosition ?: 0L).coerceAtLeast(0L)
                )
            )
        }
    }

    private fun resetDuckingImmediate() {
        transientPauseGraceActive = false
        transientCheckRunnable?.let { main.removeCallbacks(it) }
        transientCheckRunnable = null
        transientLateCheckRunnable?.let { main.removeCallbacks(it) }
        transientLateCheckRunnable = null
        notifRestoreRunnable?.let { main.removeCallbacks(it) }
        notifRestoreRunnable = null
        duckWatchdogRunnable?.let { main.removeCallbacks(it) }
        duckWatchdogRunnable = null
        duckRampRunnable?.let { main.removeCallbacks(it) }
        duckRampRunnable = null
        isDuckedByFocus = false
        isDuckedByNotifPlayback = false
        duckVol = 1f
    }

    private fun scheduleTransientNotificationRecheck() {
        transientCheckRunnable?.let { main.removeCallbacks(it) }
        transientLateCheckRunnable?.let { main.removeCallbacks(it) }
        val earlyCheck = Runnable {
            transientCheckRunnable = null
            if (!transientPauseGraceActive || resumeOnFocusGain) return@Runnable
            if (isExternalAudioActive(null) || isExternalRecordingActive()) {
                resetDuckingImmediate()
                pauseForExternalAudio(permanentLoss = false)
            }
        }
        val lateCheck = Runnable {
            transientLateCheckRunnable = null
            if (!transientPauseGraceActive || resumeOnFocusGain) return@Runnable
            transientPauseGraceActive = false
            if (isExternalAudioActive(null) || isExternalRecordingActive()) {
                resetDuckingImmediate()
                pauseForExternalAudio(permanentLoss = false)
            }
        }
        transientCheckRunnable = earlyCheck
        transientLateCheckRunnable = lateCheck
        main.postDelayed(earlyCheck, 180L)
        main.postDelayed(lateCheck, 450L)
    }

    private fun startNotificationMonitor() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (notificationMonitorCallback != null) return
        val am = audioManager ?: return
        val cb = object : AudioManager.AudioPlaybackCallback() {
            override fun onPlaybackConfigChanged(configs: MutableList<AudioPlaybackConfiguration>?) {
                val p = player
                if (p == null || !p.playWhenReady || resumeOnFocusGain) return
                val currentAm = audioManager ?: return
                if (currentAm.mode != AudioManager.MODE_NORMAL ||
                    isExternalAudioActive(configs) ||
                    isExternalRecordingActive()
                ) {
                    if (transientPauseGraceActive) {
                        resetDuckingImmediate()
                        pauseForExternalAudio(permanentLoss = false)
                    }
                    return
                }
                if (isNotificationPlaybackActive(configs)) {
                    startDuckingForNotification(fromFocusChange = false)
                } else if (isDuckedByNotifPlayback && !isDuckedByFocus) {
                    notifRestoreRunnable?.let { main.removeCallbacks(it) }
                    val r = Runnable {
                        notifRestoreRunnable = null
                        if (!isNotificationPlaybackActive(null) && !isDuckedByFocus) {
                            restoreVolumeAfterNotification()
                        }
                    }
                    notifRestoreRunnable = r
                    main.postDelayed(r, 180L)
                }
            }
        }
        notificationMonitorCallback = cb
        try {
            am.registerAudioPlaybackCallback(cb, main)
        } catch (_: Throwable) {
            notificationMonitorCallback = null
        }
    }

    private fun stopNotificationMonitor() {
        notifRestoreRunnable?.let { main.removeCallbacks(it) }
        notifRestoreRunnable = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val cb = notificationMonitorCallback as? AudioManager.AudioPlaybackCallback
            notificationMonitorCallback = null
            if (cb != null) {
                try {
                    audioManager?.unregisterAudioPlaybackCallback(cb)
                } catch (_: Throwable) {}
            }
        } else {
            notificationMonitorCallback = null
        }
    }

    private fun scheduleQuietResumeCheck(configs: List<AudioPlaybackConfiguration>?) {
        quietResumeRunnable?.let { main.removeCallbacks(it) }
        quietResumeRunnable = null
        if (!resumeOnFocusGain) return
        if (isExternalAudioActive(configs)) {
            sawExternalAudioAfterLoss = true
            return
        }
        val elapsedSinceLoss = SystemClock.elapsedRealtime() - focusLostAtMs
        val delayMs = when {
            sawExternalAudioAfterLoss -> 900L
            elapsedSinceLoss < 1800L -> (1800L - elapsedSinceLoss).coerceAtLeast(900L)
            else -> 900L
        }
        val runnable = Runnable {
            quietResumeRunnable = null
            if (!resumeOnFocusGain) return@Runnable
            if (isExternalAudioActive(null)) {
                sawExternalAudioAfterLoss = true
                return@Runnable
            }
            resumeAfterExternalAudio()
        }
        quietResumeRunnable = runnable
        main.postDelayed(runnable, delayMs)
    }

    private fun startPlaybackMonitor() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val am = audioManager ?: return
        stopPlaybackMonitor()
        val cb = object : AudioManager.AudioPlaybackCallback() {
            override fun onPlaybackConfigChanged(configs: MutableList<AudioPlaybackConfiguration>?) {
                if (!resumeOnFocusGain) {
                    stopPlaybackMonitor()
                    return
                }
                scheduleQuietResumeCheck(configs)
            }
        }
        playbackCallback = cb
        try {
            am.registerAudioPlaybackCallback(cb, main)
        } catch (_: Throwable) {}
        scheduleQuietResumeCheck(null)
    }

    private fun stopPlaybackMonitor() {
        quietResumeRunnable?.let { main.removeCallbacks(it) }
        quietResumeRunnable = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val cb = playbackCallback as? AudioManager.AudioPlaybackCallback
            playbackCallback = null
            if (cb != null) {
                try {
                    audioManager?.unregisterAudioPlaybackCallback(cb)
                } catch (_: Throwable) {}
            }
        } else {
            playbackCallback = null
        }
    }

    private fun pauseForExternalAudio(permanentLoss: Boolean) {
        val p = player
        val fp = fadePlayer
        val wasActive = p?.playWhenReady == true ||
            p?.isPlaying == true ||
            fp?.isPlaying == true ||
            xf != null

        hasAudioFocus = false
        allowNetworkBuffering = false
        stopNotificationMonitor()
        resetDuckingImmediate()

        if (!wasActive) {
            if (resumeOnFocusGain) {
                focusLostAtMs = SystemClock.elapsedRealtime()
                if (permanentLoss) startPlaybackMonitor()
            }
            return
        }

        pausedFocusPositionMs = (p?.currentPosition ?: pausedFocusPositionMs).coerceAtLeast(0L)
        resumeOnFocusGain = true
        focusLostAtMs = SystemClock.elapsedRealtime()
        sawExternalAudioAfterLoss = false
        videoJob?.cancel()
        cancelXfade()

        if (p != null) {
            p.playWhenReady = false
            if (p.isCommandAvailable(Player.COMMAND_PLAY_PAUSE)) {
                p.pause()
            }
            if (!isAppInForeground && p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                try {
                    p.clearVideoSurface()
                } catch (_: Throwable) {}
            }
        }
        stopTicker()
        updateSpectrumTickerState()
        updateDueTickerState()
        emit(mapOf("type" to "position", "ms" to pausedFocusPositionMs))
        emitState()
        emit(
            mapOf(
                "type" to "audioFocus",
                "state" to "interrupted",
                "positionMs" to pausedFocusPositionMs,
                "permanent" to permanentLoss
            )
        )
        if (permanentLoss) {
            startPlaybackMonitor()
        }
    }

    private fun resumeAfterExternalAudio() {
        if (!resumeOnFocusGain) return
        val p = player ?: run {
            resumeOnFocusGain = false
            stopPlaybackMonitor()
            return
        }
        if (!requestAudioFocus()) return

        resumeOnFocusGain = false
        stopPlaybackMonitor()
        resetDuckingImmediate()
        allowNetworkBuffering = true
        fadeVol = 1f
        if (p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
            p.volume = effectiveVol()
        }
        if (abs(p.currentPosition - pausedFocusPositionMs) > 250L &&
            p.playbackState != Player.STATE_ENDED
        ) {
            p.seekTo(pausedFocusPositionMs)
        }
        if (isCurrentVideo && isAppInForeground) {
            attachVideoSurface(p)
        }
        if (p.playbackState == Player.STATE_IDLE && p.mediaItemCount > 0) {
            p.prepare()
        }
        p.playWhenReady = true
        if (p.isCommandAvailable(Player.COMMAND_PLAY_PAUSE)) {
            p.play()
        }
        startNotificationMonitor()
        emitProgressSnapshot(p)
        emitState()
        updateTickerState()
        emit(
            mapOf(
                "type" to "audioFocus",
                "state" to "resumed",
                "positionMs" to p.currentPosition.coerceAtLeast(0L)
            )
        )
    }

    // ───────────────── CROSSFADE ENGINE ─────────────────
    private val XF_LEAD_MS = 4000L                 // how early Dart is told to arm
    @Volatile private var xfConfigMs = 0L
    @Volatile private var xfStyle = "smooth"
    @Volatile private var xfBpm = 0f
    private var xfFx = XfFxProcessor()
    @Volatile private var userVol = 1f
    @Volatile private var fadeVol = 1f
    @Volatile private var duckVol = 1f
    private fun effectiveVol(): Float = (userVol * fadeVol * duckVol).coerceIn(0f, 1f)
    private var dueSentFor: String? = null
    private var xf: Xf? = null

    private class Xf(
        val out: ExoPlayer?, val inn: ExoPlayer, val style: String, var ms: Long,
        val outFx: XfFxProcessor?, val inFx: XfFxProcessor, val bpm: Float,
    ) {
        var started = false; var elapsed = 0L; var last = 0L; var lastRate = 0L
        var outSpeed = 1f; var inSpeed = 1f
        var lastClock = 0L
    }

    private fun ss(x: Float): Float { val v = x.coerceIn(0f, 1f); return v * v * (3f - 2f * v) }

    private fun lerpF(a: Float, b: Float, t: Float) = a + (b - a) * t.coerceIn(0f, 1f)
    private fun logF(a: Float, b: Float, t: Float) =
        (a * (b / a).toDouble().pow(t.coerceIn(0f, 1f).toDouble())).toFloat()

    /** Audible dry gain [out, in]. KEEP IDENTICAL to CrossfadeCurves.gains in Dart. */
    private fun xfGains(style: String, f: Float): FloatArray {
        val h = (PI / 2).toFloat()
        return when (style) {
            "echo_out" -> floatArrayOf(1f - ss(f / 0.58f), ss((f - 0.22f) / 0.68f))
            "frequency_bloom" -> floatArrayOf(1f - ss(f / 0.88f), ss(f / 0.82f))
            "soft_landing" -> floatArrayOf(1f - ss(f / 0.72f), ss((f - 0.16f) / 0.84f))
            "linear" -> floatArrayOf(1f - f, f)
            "s_curve", "rnb_glide", "hp_riser" -> { val e = ss(f); floatArrayOf(cos(e * h), sin(e * h)) }
            "dj_blend", "bass_swap" -> {
                val i = ss(f / 0.45f); val o = 1f - ss((f - 0.55f) / 0.45f)
                val n = sqrt(i * i + o * o); val g = if (n > 1f) 1f / n else 1f
                floatArrayOf(o * g, i * g)
            }
            "stutter_gate" -> floatArrayOf(1f - ss((f - 0.65f) / 0.35f), ss((f - 0.35f) / 0.50f))
            "dip" -> floatArrayOf(1f - ss(f / 0.5f), ss((f - 0.5f) / 0.5f))
            "turntable" -> floatArrayOf((1f - f) * (1f - f), sin(ss((f - 0.1f) / 0.9f) * h))
            "filter_sweep" -> floatArrayOf(1f - ss((f - 0.35f) / 0.65f), ss(f / 0.65f))
            "reverb_wash" -> floatArrayOf(1f - ss(f / 0.65f), ss((f - 0.30f) / 0.60f))
            "tape_stop" -> floatArrayOf(1f - ss((f - 0.45f) / 0.33f), ss((f - 0.40f) / 0.40f))
            "spin_up" -> floatArrayOf(1f - ss(f / 0.7f), ss(f / 0.6f))
            "slam_cut" -> floatArrayOf(1f - ss((f - 0.48f) / 0.05f), ss((f - 0.49f) / 0.04f))
            else -> floatArrayOf(cos(f * h), sin(f * h))   // smooth, radio_tune, lofi_dive, flanger_sweep, auto
        }
    }

    /** Every effect knob for one side at progress f. */
    private fun xfPlan(style: String, f: Float, out: Boolean, bpm: Float): FxPlan {
        val p = FxPlan()
        val g = xfGains(style, f)[if (out) 0 else 1]
        p.vol = g
        val beat = if (bpm in 60f..200f) 60000f / bpm else 500f
        val tail = if (f < 0.85f) 1f else 1f - ss((f - 0.85f) / 0.15f)   // lets echo/reverb ring out
        when (style) {
            "echo_out" -> if (out) {
                p.vol = tail
                p.dry = g
                p.echo = 0.36f * ss(f / 0.24f)
                p.echoMs = if (bpm in 60f..200f) beat * 0.75f else 285f
            }
            "frequency_bloom" -> {
                if (out) {
                    p.lp = logF(19500f, 950f, ss(f / 0.82f))
                } else {
                    val open = ss(f / 0.85f)
                    p.hp = logF(1100f, 20f, open)
                    p.lp = logF(2600f, 20000f, open)
                }
            }
            "rnb_glide" -> {
                if (out) { p.lp = logF(8500f, 220f, ss(f / 0.78f)); p.q = 1.25f }
                else { p.hp = logF(2200f, 20f, ss(f / 0.75f)); p.q = 1.15f }
            }
            "bass_swap" -> {
                p.lowFreq = 340f
                p.lowDb = if (out) -32f * ss((f - 0.22f) / 0.26f) else -32f * (1f - ss((f - 0.48f) / 0.20f))
            }
            "filter_sweep" -> {
                if (out) { p.lp = logF(9500f, 140f, ss(f / 0.75f)); p.q = 3.0f }
                else { p.hp = logF(4200f, 20f, ss(f / 0.75f)); p.q = 2.2f }
            }
            "hp_riser" -> {
                if (out) { p.hp = logF(20f, 2400f, ss(f / 0.85f)); p.q = 1.8f }
                else { p.hp = logF(5500f, 20f, ss(f / 0.85f)); p.q = 2.0f }
            }
            "reverb_wash" -> {
                if (out) { p.vol = tail; p.dry = g; p.verb = 1.10f * ss(f / 0.30f); p.lp = logF(18000f, 2200f, ss(f)) }
                else { p.hp = logF(2200f, 20f, ss((f - 0.25f) / 0.60f)) }
            }
            "tape_stop" -> if (out) { val t = (f / 0.78f).coerceIn(0f, 1f); p.speed = 1f - 0.76f * t * t; p.lp = logF(16000f, 650f, t) }
            "turntable" -> if (out) p.speed = 1f - 0.55f * ss(f / 0.82f)
            "spin_up" -> if (!out) { p.speed = lerpF(0.45f, 1f, ss(f / 0.65f)); p.lp = logF(1200f, 20000f, ss(f / 0.72f)) }
            "stutter_gate" -> if (out) { p.gateHz = (1000f / beat) * lerpF(2f, 8f, f); p.gateDepth = lerpF(0.85f, 1f, f) }
            "lofi_dive" -> {
                if (out) { p.hold = 2 + (f * 22f).toInt(); p.crushBits = (7 - (f * 3f).toInt()).coerceIn(4, 7); p.lp = logF(9000f, 1600f, f) }
                else { p.lp = logF(2200f, 20000f, ss(f / 0.78f)) }
            }
            "flanger_sweep" -> { p.flange = if (out) ss(f / 0.65f) else 1f - ss(f / 0.70f) }
            "radio_tune" -> {
                if (out) { p.hp = logF(20f, 950f, ss(f / 0.75f)); p.lp = logF(14000f, 1900f, ss(f / 0.75f)); p.q = 1.9f }
                else { p.hp = logF(950f, 20f, ss(f / 0.80f)); p.lp = logF(1900f, 14000f, ss(f / 0.80f)); p.q = 1.7f }
            }
            "slam_cut" -> if (out) {
                p.vol = if (f < 0.90f) 1f else 1f - ss((f - 0.90f) / 0.10f)
                p.dry = g; p.verb = if (f < 0.44f) 0f else 1.15f * ss((f - 0.44f) / 0.12f)
            }
        }
        return p
    }

    private fun xfHolding() = xf?.started == false   // new player prepared but fade not begun

    private val xfTick = object : Runnable {
        override fun run() {
            val x = xf ?: return
            val now = SystemClock.uptimeMillis()
            val o = x.out
            if (!x.started) {
                val hasDur = o != null && o.duration != C.TIME_UNSET
                val rem = if (hasDur) (o.duration - o.currentPosition).coerceAtLeast(0L) else 0L
                val outEnded = o == null || o.playbackState == Player.STATE_ENDED || (hasDur && rem <= 100L)
                val ready = x.inn.playbackState == Player.STATE_READY
                val playing = o?.playWhenReady != false
                val go = playing && (outEnded || (ready && hasDur && rem <= x.ms))
                if (!go) {
                    if (o != null && !o.playWhenReady) {
                        main.postDelayed(this, 250L)
                        return
                    }
                    val waitMs = if (hasDur && rem > x.ms) (rem - x.ms).coerceIn(20L, 250L) else 20L
                    main.postDelayed(this, waitMs)
                    return
                }
                if (outEnded) {
                    x.ms = minOf(x.ms, 350L)
                } else if (hasDur && rem < x.ms) {
                    x.ms = rem.coerceAtLeast(100L)
                }
                if (outEnded && !ready) {
                    // Let the normal player report buffering and recover if needed.
                    finishXfade()
                    x.inn.playWhenReady = true
                    emitState()
                    updateTickerState()
                    return
                }
                val po0 = xfPlan(x.style, 0f, true, x.bpm)
                val pi0 = xfPlan(x.style, 0f, false, x.bpm)
                if (o != null && abs(po0.speed - x.outSpeed) > 0.01f && o.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
                    x.outSpeed = po0.speed
                    o.playbackParameters = PlaybackParameters(pending.speed * po0.speed, pending.pitch * po0.speed)
                }
                if (abs(pi0.speed - x.inSpeed) > 0.01f && x.inn.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
                    x.inSpeed = pi0.speed
                    x.inn.playbackParameters = PlaybackParameters(pending.speed * pi0.speed, pending.pitch * pi0.speed)
                }
                x.started = true; x.last = now; x.lastRate = now
                x.inn.volume = 0f
                x.outFx?.apply(po0)
                x.inFx.apply(pi0)
                x.inn.playWhenReady = true
                Log.i("ZenAudioPlugin", "xfTick START style=${x.style} ms=${x.ms} bpm=${x.bpm}")
                emitState()
                emit(mapOf("type" to "crossfade", "phase" to "start", "ms" to x.ms, "style" to x.style))
            }
            val dt = (now - x.last).coerceIn(0L, 100L)
            x.last = now
            val advancing = x.inn.isPlaying ||
                (x.inn.playWhenReady && x.inn.playbackState == Player.STATE_ENDED)
            if (advancing) x.elapsed += dt
            val f = (x.elapsed.toFloat() / x.ms).coerceIn(0f, 1f)
            val po = xfPlan(x.style, f, true, x.bpm)
            val pi = xfPlan(x.style, f, false, x.bpm)
            o?.volume = (userVol * duckVol * po.vol).coerceIn(0f, 1f)
            x.inn.volume = (userVol * duckVol * pi.vol).coerceIn(0f, 1f)
            x.outFx?.apply(po); x.inFx.apply(pi)
            if (now - x.lastRate >= 50) {
                x.lastRate = now
                if (o != null && abs(po.speed - x.outSpeed) > 0.01f && o.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
                    x.outSpeed = po.speed
                    o.playbackParameters = PlaybackParameters(pending.speed * po.speed, pending.pitch * po.speed)
                }
                if (abs(pi.speed - x.inSpeed) > 0.01f && x.inn.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
                    x.inSpeed = pi.speed
                    x.inn.playbackParameters = PlaybackParameters(pending.speed * pi.speed, pending.pitch * pi.speed)
                }
            }
            if (now - x.lastClock >= 100L) {
                x.lastClock = now
                emit(mapOf(
                    "type" to "crossfadeClock",
                    "elapsedMs" to x.elapsed,
                    "outMs" to (o?.currentPosition ?: 0L),
                    "outRate" to (if (o?.isPlaying == true) pending.speed * x.outSpeed else 0f)
                ))
            }
            if (f >= 1f) finishXfade() else main.postDelayed(this, 16)
        }
    }

    private fun safeReleasePlayer(p: ExoPlayer?) {
        if (p == null) return
        try {
            if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                p.clearVideoSurface()
            }
            if (p.isCommandAvailable(Player.COMMAND_CHANGE_MEDIA_ITEMS)) {
                p.clearMediaItems()
            }
            if (p.playbackState != Player.STATE_IDLE && p.isCommandAvailable(Player.COMMAND_STOP)) {
                p.stop()
            }
            p.release()
        } catch (_: Throwable) {
            // Defensive catch to prevent debugger break-on-exception pauses
        }
    }

    private fun finishXfade() {
        val x = xf ?: return
        main.removeCallbacks(xfTick)
        safeReleasePlayer(x.out)
        if (fadePlayer === x.out) fadePlayer = null
        x.inFx.resetFx()
        val inn = x.inn
        if (inn.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
            inn.playbackParameters = pending
        }
        if (inn.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
            fadeVol = 1f
            inn.volume = effectiveVol()
        }
        xf = null
        emit(mapOf("type" to "crossfade", "phase" to "end"))
        updateTickerState()
    }

    private fun cancelXfade() {
        main.removeCallbacks(xfTick)
        val had = xf != null
        safeReleasePlayer(fadePlayer)
        fadePlayer = null
        xf = null
        xfFx.resetFx()
        val p = player
        if (p != null) {
            if (p.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
                p.playbackParameters = pending
            }
            if (p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
                fadeVol = 1f
                p.volume = effectiveVol()
            }
        }
        if (had) emit(mapOf("type" to "crossfade", "phase" to "cancel"))
    }

    /**
     * Aborts an armed crossfade whose incoming player has not started fading yet,
     * promoting [out] back to the active [player] so current playback continues
     * uninterrupted without transitioning to a removed next track.
     */
    private fun cancelUnstartedXfadeKeepingOutgoing(): Boolean {
        val x = xf ?: return false
        val out = x.out ?: return false
        if (x.started) return false
        main.removeCallbacks(xfTick)
        safeReleasePlayer(x.inn)
        out.setAudioAttributes(
            AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
            /* handleAudioFocus = */ false
        )
        if (out.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
            fadeVol = 1f
            out.volume = effectiveVol()
        }
        if (out.isCommandAvailable(Player.COMMAND_SET_SPEED_AND_PITCH)) {
            out.playbackParameters = pending
        }
        player = out
        currentMediaId = out.currentMediaItem?.mediaId
        fadePlayer = null
        xf = null
        dueSentFor = null
        xfFx = x.outFx ?: XfFxProcessor()
        emit(mapOf("type" to "crossfade", "phase" to "cancel"))
        updateTickerState()
        updateDueTickerState()
        return true
    }

        /** Replaces `p.prepare(); p.playWhenReady = true` everywhere. */
    private fun beginPlayback(p: ExoPlayer) {
        if (xf?.inn === p) {                       // crossfade: buffer silently, xfTick starts it on time
            allowNetworkBuffering = true
            p.prepare()
            p.playWhenReady = false
            main.removeCallbacks(xfTick); main.post(xfTick)
        } else {
            resumeOnFocusGain = false
            stopPlaybackMonitor()
            allowNetworkBuffering = true
            if (p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
                p.volume = effectiveVol()
            }
            val granted = requestAudioFocus()
            p.prepare()
            if (granted) {
                p.playWhenReady = true
                startNotificationMonitor()
            } else {
                p.playWhenReady = false
                if (resumeOnFocusGain) {
                    focusLostAtMs = SystemClock.elapsedRealtime()
                    sawExternalAudioAfterLoss = true
                    startPlaybackMonitor()
                }
                emitState()
            }
            updateTickerState()
        }
    }

    @Volatile
    private var isDueTickerActive: Boolean = false

    // Works in background too: tells Dart "arm the crossfade now".
    private val dueTicker = object : Runnable {
        override fun run() {
            var delayMs = 250L
            val p = player
            val id = currentMediaId
            if (p != null && xfConfigMs > 0 && xf == null && p.isPlaying && id != null && dueSentFor != id) {
                val d = p.duration
                val minTrackDurationMs = maxOf(xfConfigMs * 2 + 2000L, xfConfigMs + XF_LEAD_MS + 2000L)
                if (d != C.TIME_UNSET && d > minTrackDurationMs) {
                    val rem = d - p.currentPosition
                    // Keep the original cadence near the handoff. A seek,
                    // transition or config change invalidates a distant check.
                    val untilWindow = rem - xfConfigMs - XF_LEAD_MS
                    if (untilWindow > 30000L && p.playbackParameters.speed <= 2f) {
                        delayMs = 2000L
                    }
                    if (rem in 1..(xfConfigMs + XF_LEAD_MS)) {
                        dueSentFor = id
                        emit(mapOf("type" to "crossfadeDue", "mediaId" to id, "remainingMs" to rem))
                    }
                }
            }
            if (player?.isPlaying == true && xfConfigMs > 0) {
                main.postDelayed(this, delayMs)
            } else {
                isDueTickerActive = false
            }
        }
    }

    private fun refreshDueCheck() {
        isDueTickerActive = false
        updateDueTickerState()
    }

    private fun updateDueTickerState() {
        // Reschedule immediately when playback parameters or position change.
        // At steady state the runnable is solely responsible for its next tick.
        val active = player?.isPlaying == true && xfConfigMs > 0
        if (active) {
            if (!isDueTickerActive) {
                isDueTickerActive = true
                main.removeCallbacks(dueTicker)
                main.post(dueTicker)
            }
        } else {
            isDueTickerActive = false
            main.removeCallbacks(dueTicker)
        }
    }

    @Volatile
    private var isAppInForeground: Boolean = true
    @Volatile
    private var isTickerScheduled: Boolean = false

    private fun isTickerActiveNow(p: ExoPlayer?): Boolean {
        if (p == null) return false
        val isSuppressed = p.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE
        return !isSuppressed && p.playWhenReady && (
            p.isPlaying ||
            p.playbackState == Player.STATE_BUFFERING ||
            p.playbackState == Player.STATE_READY
        )
    }

    private val ticker = object : Runnable {
        override fun run() {
            val p = player
            if (isTickerActiveNow(p)) {
                emitProgressSnapshot(p!!)
                val intervalMs = if (isAppInForeground) 250L else 1000L
                main.postDelayed(this, intervalMs)
                isTickerScheduled = true
            } else {
                isTickerScheduled = false
            }
        }
    }

    private fun emitProgressSnapshot(p: ExoPlayer) {
        emit(mapOf("type" to "position", "ms" to p.currentPosition.coerceAtLeast(0L)))
        val d = p.duration
        if (d != C.TIME_UNSET && d > 0L && d != lastDuration) {
            lastDuration = d
            emit(mapOf("type" to "duration", "ms" to d))
        }
    }

    private fun startTicker() {
        main.removeCallbacks(ticker)
        isTickerScheduled = true
        main.post(ticker)
    }

    private var bufferStallRunnable: Runnable? = null

    private fun checkStallWatchdog(p: ExoPlayer) {
        bufferStallRunnable?.let { main.removeCallbacks(it) }
        bufferStallRunnable = null

        if (p.playbackState == Player.STATE_BUFFERING && p.playWhenReady) {
            val r = Runnable {
                val curP = player ?: return@Runnable
                if (curP === p && curP.playbackState == Player.STATE_BUFFERING && curP.playWhenReady) {
                    Log.w("ZenAudioPlugin", "Buffer stall detected at pos=${curP.currentPosition}ms! Recovering...")
                    val pos = curP.currentPosition.coerceAtLeast(0L)
                    curP.seekTo(pos)
                }
            }
            bufferStallRunnable = r
            main.postDelayed(r, 6500L) // 6.5s stall threshold
        }
    }

    private fun stopTicker() {
        isTickerScheduled = false
        main.removeCallbacks(ticker)
        bufferStallRunnable?.let { main.removeCallbacks(it) }
        bufferStallRunnable = null
    }

    private fun updateTickerState() {
        if (isTickerActiveNow(player)) {
            startTicker()
        } else {
            stopTicker()
        }
        updateSpectrumTickerState()
        updateDueTickerState()
    }

    private fun safeReleaseVideoTexture() {
        val p = player
        if (p != null && p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
            try {
                p.clearVideoSurface()
            } catch (_: Throwable) {}
        }
        val surf = videoSurface
        videoSurface = null
        if (surf != null) {
            try {
                if (surf.isValid) {
                    surf.release()
                }
            } catch (_: Throwable) {}
        }
        val entry = videoTextureEntry
        videoTextureEntry = null
        if (entry != null) {
            try {
                entry.release()
            } catch (_: Throwable) {}
        }
    }

    private fun getOrCreateVideoTextureId(): Long {
        if (!isAppInForeground) return -1L
        val existing = videoTextureEntry
        val surf = videoSurface
        if (existing != null && surf != null && surf.isValid) {
            return existing.id()
        }
        safeReleaseVideoTexture()

        val entry = textureRegistry?.createSurfaceTexture() ?: return -1L
        val surface = Surface(entry.surfaceTexture())
        videoTextureEntry = entry
        videoSurface = surface
        val id = entry.id()
        emit(mapOf("type" to "videoTextureId", "id" to id))
        return id
    }

    private fun attachVideoSurface(p: ExoPlayer) {
        if (!isAppInForeground) return
        val entry = videoTextureEntry
        val surf = videoSurface
        if (entry == null || surf == null || !surf.isValid) {
            getOrCreateVideoTextureId()
        }
        val surface = videoSurface
        if (surface != null && surface.isValid) {
            if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                try {
                    p.setVideoSurface(surface)
                } catch (_: Throwable) {}
            }
            val vs = p.videoSize
            if (vs.width > 0 && vs.height > 0) {
                var w = vs.width
                var h = vs.height
                if (vs.unappliedRotationDegrees == 90 || vs.unappliedRotationDegrees == 270) {
                    val tmp = w
                    w = h
                    h = tmp
                }
                if (vs.pixelWidthHeightRatio > 0f && vs.pixelWidthHeightRatio != 1f) {
                    w = (w * vs.pixelWidthHeightRatio).toInt()
                }
                emit(mapOf("type" to "videoSize", "width" to w, "height" to h))
            }
        }
    }

    private fun releaseVideoTexture() {
        safeReleaseVideoTexture()
    }

    private fun handleVideoViewport(state: String, widthPx: Int, heightPx: Int) {
        val p = player ?: return
        when (state) {
            "hidden" -> {
                // Detach surface to pause video decoding pipeline while audio continues seamlessly
                if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                    try {
                        p.clearVideoSurface()
                    } catch (_: Throwable) {}
                }
            }
            "mini", "docked" -> {
                attachVideoSurface(p)
                if (p.isCommandAvailable(Player.COMMAND_SET_TRACK_SELECTION_PARAMETERS)) {
                    try {
                        val maxW = if (widthPx > 0) widthPx else 640
                        val maxH = if (heightPx > 0) heightPx else 480
                        p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                            .setMaxVideoSize(maxW, maxH)
                            .build()
                    } catch (_: Throwable) {}
                }
            }
            "full" -> {
                attachVideoSurface(p)
                if (p.isCommandAvailable(Player.COMMAND_SET_TRACK_SELECTION_PARAMETERS)) {
                    try {
                        p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                            .clearVideoSizeConstraints()
                            .build()
                    } catch (_: Throwable) {}
                }
            }
        }
    }

    @Volatile
    private var isSpectrumTickerActive: Boolean = false

    private val spectrumTicker = object : Runnable {
        override fun run() {
            val sink = spectrumSink ?: return
            val live = player?.isPlaying == true
            if (!isAppInForeground || !live) {
                isSpectrumTickerActive = false
                return
            }
            val b = processor.bands
            try {
                sink.success(List(b.size) { b[it].toDouble() })
            } catch (_: Throwable) {}
            main.postDelayed(this, 33)
        }
    }

    private fun updateSpectrumTickerState() {
        val active = spectrumSink != null && isAppInForeground && player?.isPlaying == true
        processor.hasSpectrumListener = active
        if (active) {
            if (!isSpectrumTickerActive) {
                isSpectrumTickerActive = true
                main.removeCallbacks(spectrumTicker)
                main.post(spectrumTicker)
            }
        } else {
            isSpectrumTickerActive = false
            main.removeCallbacks(spectrumTicker)
        }
    }

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        textureRegistry = b.textureRegistry
        pluginScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        YtEngine.init(ctx)

        MethodChannel(b.binaryMessenger, "zenify/audio").setMethodCallHandler(this)
        EventChannel(b.binaryMessenger, "zenify/audio/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                events = sink
                registerVolObserver()
            }
            override fun onCancel(args: Any?) {
                unregisterVolObserver()
                events = null
            }
        })
        EventChannel(b.binaryMessenger, "zenify/audio/spectrum").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                spectrumSink = sink
                updateSpectrumTickerState()
            }
            override fun onCancel(args: Any?) {
                spectrumSink = null
                updateSpectrumTickerState()
            }
        })
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        unregisterVolObserver()
        stopTicker()
        main.removeCallbacksAndMessages(null)
        pluginScope.cancel()
        abandonAudioFocus()
        releaseVideoTexture()
        textureRegistry = null
        cancelXfade()
        safeReleasePlayer(player)
        player = null
        sourceFactory = null
    }

    private var volObserver: ContentObserver? = null
    private var lastObservedSysVol: Double = -1.0

    private fun readSystemVolume(): Double {
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return 1.0
        val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC)
        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) am.getStreamMinVolume(AudioManager.STREAM_MUSIC) else 0
        val span = (max - min).coerceAtLeast(1)
        return ((cur - min).toDouble() / span.toDouble()).coerceIn(0.0, 1.0)
    }

    private fun registerVolObserver() {
        if (volObserver != null) return
        val obs = object : ContentObserver(main) {
            override fun onChange(selfChange: Boolean) {
                val v = readSystemVolume()
                if (abs(v - lastObservedSysVol) > 0.002) {
                    lastObservedSysVol = v
                    emit(mapOf("type" to "systemVolume", "value" to v))
                }
            }
        }
        volObserver = obs
        try {
            ctx.contentResolver.registerContentObserver(Settings.System.CONTENT_URI, true, obs)
            lastObservedSysVol = readSystemVolume()
            emit(mapOf("type" to "systemVolume", "value" to lastObservedSysVol))
        } catch (_: Throwable) {}
    }

    private fun unregisterVolObserver() {
        val obs = volObserver ?: return
        volObserver = null
        try {
            ctx.contentResolver.unregisterContentObserver(obs)
        } catch (_: Throwable) {}
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        isAppInForeground = true
    }

    override fun onDetachedFromActivityForConfigChanges() {}

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        isAppInForeground = true
    }

    override fun onDetachedFromActivity() {
        isAppInForeground = false
        updateSpectrumTickerState()
    }

    private fun emit(m: Map<String, Any?>) {
        try {
            events?.success(m)
        } catch (_: Throwable) {}
    }

    private fun emitState() {
        if (xfHolding()) return
        val p = player ?: return
        val isSuppressed = p.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE
        val s = when {
            p.playbackState == Player.STATE_ENDED -> "completed"
            p.playbackState == Player.STATE_IDLE -> "stopped"
            isSuppressed || !p.playWhenReady -> "paused"
            p.isPlaying -> "playing"
            p.playWhenReady && p.playbackState == Player.STATE_BUFFERING && !isSuppressed -> "playing"
            else -> "paused"
        }
        val isBuffering = p.playbackState == Player.STATE_BUFFERING && !isSuppressed && p.playWhenReady
        emit(mapOf("type" to "state", "value" to s, "buffering" to isBuffering))
    }

    private fun resolveMediaUri(mediaId: String, isVideo: Boolean = false): Uri {
        return if (mediaId.startsWith("/") || mediaId.startsWith("file://") || mediaId.startsWith("content://")) {
            Uri.parse(if (mediaId.startsWith("/")) "file://$mediaId" else mediaId)
        } else {
            val q = YtEngine.currentQuality
            val vq = YtEngine.videoMaxHeight
            val sep = if (mediaId.contains("?")) "&" else "?"
            val uriStr = if (isVideo) "zenify://video/$mediaId${sep}q=$q&vq=$vq" else "zenify://media/$mediaId${sep}q=$q"
            Uri.parse(uriStr)
        }
    }

    private fun ensurePlayer(): ExoPlayer {
        player?.let { return it }
        val deckStudioFx = processor
        val deckCrossfadeFx = xfFx
        val renderersFactory = object : DefaultRenderersFactory(ctx) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink? {
                return DefaultAudioSink.Builder(context)
                    .setEnableFloatOutput(false)
                    .setEnableAudioTrackPlaybackParams(false) // speed and pitch use Sonic, after FX
                    .setAudioProcessors(arrayOf<AudioProcessor>(deckStudioFx, deckCrossfadeFx))
                    .build()
            }
        }

        val dataSourceFactory = YtDataSource.createDataSourceFactory(ctx) { videoId, resolved ->
            val loudness = resolved.loudnessDb
            currentSongLoudnessDb = loudness
            deckStudioFx.setLoudnessDb(if (normalizeVolume) loudness else 0.0)
            main.post {
                emit(mapOf(
                    "type" to "resolved",
                    "id" to videoId,
                    "client" to resolved.client,
                    "ttlMs" to (resolved.expiresInSec * 1000L),
                    "fromCache" to false,
                    "loudnessDb" to loudness
                ))
            }
        }

        val mediaSourceFactory = DefaultMediaSourceFactory(dataSourceFactory)
        sourceFactory = mediaSourceFactory

        // Balanced startup buffer control + zero wasted network chunks while paused/interrupted
        val baseLoadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                /* minBufferMs = */ 6_000,
                /* maxBufferMs = */ 15_000,
                /* bufferForPlaybackMs = */ 50,
                /* bufferForPlaybackAfterRebufferMs = */ 150
            )
            // Retain only recent seek history and cap audio buffer bytes to keep RSS/PSS low.
            .setBackBuffer(3_000, false)
            .setTargetBufferBytes(4 * 1024 * 1024)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()

        // Explicitly forward all LoadControl methods (including Java default methods added in
        // Media3 1.5+ / 1.9+) because Kotlin `by baseLoadControl` does not delegate Java
        // interface default methods like getBackBufferDurationUs(PlayerId).
        val loadControl = object : LoadControl {
            override fun onPrepared(playerId: PlayerId) = baseLoadControl.onPrepared(playerId)

            override fun onTracksSelected(
                parameters: LoadControl.Parameters,
                trackGroups: TrackGroupArray,
                trackSelections: Array<out ExoTrackSelection?>
            ) = baseLoadControl.onTracksSelected(parameters, trackGroups, trackSelections)

            override fun onStopped(playerId: PlayerId) = baseLoadControl.onStopped(playerId)

            override fun onReleased(playerId: PlayerId) = baseLoadControl.onReleased(playerId)

            override fun getAllocator(playerId: PlayerId): Allocator = baseLoadControl.getAllocator(playerId)

            override fun getBackBufferDurationUs(playerId: PlayerId): Long =
                baseLoadControl.getBackBufferDurationUs(playerId)

            override fun retainBackBufferFromKeyframe(playerId: PlayerId): Boolean =
                baseLoadControl.retainBackBufferFromKeyframe(playerId)

            override fun shouldContinueLoading(parameters: LoadControl.Parameters): Boolean {
                if (!allowNetworkBuffering && parameters.bufferedDurationUs >= 1_500_000L) {
                    return false
                }
                return baseLoadControl.shouldContinueLoading(parameters)
            }

            override fun shouldStartPlayback(parameters: LoadControl.Parameters): Boolean =
                baseLoadControl.shouldStartPlayback(parameters)

            override fun shouldContinuePreloading(
                playerId: PlayerId,
                timeline: Timeline,
                mediaPeriodId: MediaSource.MediaPeriodId,
                bufferedDurationUs: Long
            ): Boolean = baseLoadControl.shouldContinuePreloading(playerId, timeline, mediaPeriodId, bufferedDurationUs)
        }

        val p = ExoPlayer.Builder(ctx, renderersFactory)
            .setMediaSourceFactory(mediaSourceFactory)
            .setLoadControl(loadControl)
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                /* handleAudioFocus = */ false,
            )
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()

        try {
            // Disable hardware DSP offload so AudioProcessor (Studio FX) and progressive
            // container seeking remain sample-accurate across all devices and streams.
            val offloadPrefs = TrackSelectionParameters.AudioOffloadPreferences.Builder()
                .setAudioOffloadMode(TrackSelectionParameters.AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED)
                .build()
            if (p.isCommandAvailable(Player.COMMAND_SET_TRACK_SELECTION_PARAMETERS)) {
                p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                    .setAudioOffloadPreferences(offloadPrefs)
                    .build()
            }
        } catch (e: Throwable) {
            Log.d("ZenAudioPlugin", "AudioOffloadPreferences not supported: ${e.message}")
        }

        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (p !== player) return
                Log.w("ZenAudioPlugin", "state=$state pos=${p.currentPosition} buffered=${p.bufferedPosition}")
                checkStallWatchdog(p)
                emitState()
                if (state == Player.STATE_READY) {
                    if (isCurrentVideo) {
                        attachVideoSurface(p)
                    }
                    emitProgressSnapshot(p)
                }
                updateTickerState()
            }
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (p !== player) return
                Log.w("ZenAudioPlugin", "playWhenReady=$playWhenReady reason=$reason")
                checkStallWatchdog(p)
                if (!playWhenReady) {
                    stopTicker()
                }
                emitState()
                emitProgressSnapshot(p)
                updateTickerState()
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (p !== player) return
                if (!isPlaying && p.playbackState != Player.STATE_BUFFERING) {
                    stopTicker()
                }
                emitState()
                emitProgressSnapshot(p)
                updateTickerState()
            }
            override fun onPlaybackSuppressionReasonChanged(playbackSuppressionReason: Int) {
                if (p !== player) return
                if (playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE) {
                    stopTicker()
                }
                emitState()
                emitProgressSnapshot(p)
                updateTickerState()
            }
            override fun onVideoSizeChanged(videoSize: VideoSize) {
                if (p !== player) return
                var w = videoSize.width
                var h = videoSize.height
                if (videoSize.unappliedRotationDegrees == 90 || videoSize.unappliedRotationDegrees == 270) {
                    val tmp = w
                    w = h
                    h = tmp
                }
                if (videoSize.pixelWidthHeightRatio > 0f && videoSize.pixelWidthHeightRatio != 1f) {
                    w = (w * videoSize.pixelWidthHeightRatio).toInt()
                }
                emit(mapOf(
                    "type" to "videoSize",
                    "width" to w,
                    "height" to h,
                ))
            }
            override fun onPositionDiscontinuity(
                oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int
            ) {
                if (p === player) refreshDueCheck()
            }

            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                if (p !== player) return
                if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) {
                    emit(mapOf("type" to "autoTransition", "mediaId" to (mediaItem?.mediaId ?: "")))
                    // Remove finished media items so that the active item is always at index 0
                    val curP = player
                    if (curP != null && curP.isCommandAvailable(Player.COMMAND_CHANGE_MEDIA_ITEMS)) {
                        val cur = curP.currentMediaItemIndex
                        if (cur > 0 && cur <= curP.mediaItemCount) {
                            curP.removeMediaItems(0, cur)
                        }
                    }
                }
                lastDuration = -1L
                val isVideoItem = isCurrentVideo || mediaItem?.localConfiguration?.tag == "video"
                if (isVideoItem) {
                    attachVideoSurface(p)
                } else {
                    if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                        try {
                            p.clearVideoSurface()
                        } catch (_: Throwable) {}
                    }
                    emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
                }
                emit(mapOf("type" to "position", "ms" to p.currentPosition.coerceAtLeast(0L)))
                val d = p.duration
                if (d != C.TIME_UNSET && d > 0L) {
                    lastDuration = d
                    emit(mapOf("type" to "duration", "ms" to d))
                }
                currentMediaId = mediaItem?.mediaId
                retriedId = null
                retriedCount = 0
                val id = mediaItem?.mediaId
                if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO && id != null && videoIds.remove(id) && !isVideoItem) {
                    startVideoUpgrade(id, mediaItem.mediaMetadata)
                }
                emitState()
                updateTickerState()
            }
            override fun onPlayerError(error: PlaybackException) {
                if (p !== player) return
                stopTicker()
                val id = currentMediaId
                fun causeChainContains(t: Throwable?, needle: String): Boolean {
                    var cur = t
                    var depth = 0
                    while (cur != null && depth++ < 8) {
                        if (cur.message?.contains(needle, ignoreCase = true) == true) return true
                        cur = cur.cause
                    }
                    return false
                }
                val is403 = causeChainContains(error, "403") || error.errorCodeName.contains("BAD_HTTP_STATUS")
                val resolveExhausted = causeChainContains(error, "resolve failed")
                val isParsingError =
                    error.errorCode == PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED ||
                    error.errorCode == PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED ||
                    error.errorCode == PlaybackException.ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED ||
                    error.errorCode == PlaybackException.ERROR_CODE_PARSING_MANIFEST_MALFORMED
                val retryable = error.errorCode == PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS ||
                    error.errorCode == PlaybackException.ERROR_CODE_IO_UNSPECIFIED ||
                    error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED ||
                    error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT ||
                    error.errorCode == PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE ||
                    isParsingError ||
                    is403
                val attemptsForCurrent = if (retriedId == id) retriedCount else 0
                val maxRetriesForTrack = if (resolveExhausted) 0 else 2
                if (!useResolvedSource && id != null && retryable && attemptsForCurrent < maxRetriesForTrack) {
                    retriedCount = attemptsForCurrent + 1
                    retriedId = id
                    val cached = YtEngine.urlCache["$id#${YtEngine.currentQuality}"]
                        ?: YtEngine.urlCache.findAnyForVideo(id)
                    val pos = p.currentPosition.coerceAtLeast(0L)
                    if (!isCurrentVideo && isParsingError && cached != null && isHlsUrl(cached.url)) {
                        activeHeaders = cached.headers
                        p.setMediaItem(audioItem(id, p.mediaMetadata), pos)
                        beginPlayback(p)
                        return
                    }
                    val client = cached?.client
                    if (!client.isNullOrBlank()) {
                        YtEngine.markClientFailed(id, client)
                    }
                    YtDataSource.evictMedia(ctx, id)
                    if (isCurrentVideo) {
                        attachVideoSurface(p)
                        p.setMediaItem(MediaItem.Builder()
                            .setMediaId(id)
                            .setCustomCacheKey(id)
                            .setUri(resolveMediaUri(id, true))
                            .setMediaMetadata(p.mediaMetadata)
                            .setTag("video")
                            .build(), pos)
                    } else {
                        p.setMediaItem(audioItem(id, p.mediaMetadata), pos)
                    }
                    beginPlayback(p)
                    return
                }
                currentMediaId?.let { failedId ->
                    YtDataSource.evictMedia(ctx, failedId)
                }
                Log.w("ZenAudioPlugin", "playback error ${error.errorCodeName}")
                emit(mapOf(
                    "type" to "error",
                    "message" to (error.message ?: "playback error"),
                    "errorCode" to error.errorCode,
                    "errorCodeName" to error.errorCodeName,
                    "is403" to is403
                ))
            }
        })
        p.playbackParameters = pending
        if (!isAppInForeground) {
            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true)
                .build()
        }
        player = p
        return p
    }

    private fun trimUpcomingMediaItems(p: ExoPlayer?) {
        if (p == null || !p.isCommandAvailable(Player.COMMAND_CHANGE_MEDIA_ITEMS)) return
        val idx = p.currentMediaItemIndex
        if (idx >= 0 && p.mediaItemCount > idx + 1) {
            p.removeMediaItems(idx + 1, p.mediaItemCount)
        }
    }

    private fun prepareCrossfade(crossfadeMs: Long): ExoPlayer {
        cancelXfade()
        val old = player
        trimUpcomingMediaItems(old)
        val oldFx = xfFx
        // CRITICAL: stop the old player from reacting to audio-focus loss when the new one takes focus
        old?.setAudioAttributes(
            AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
            /* handleAudioFocus = */ false
        )
        fadePlayer = old
        player = null

        val newProcessor = ZenFxProcessor()
        newProcessor.params = processor.params
        newProcessor.setLoudnessDb(processor.loudnessDb)
        newProcessor.hasSpectrumListener = processor.hasSpectrumListener
        newProcessor.setMono(processor.isMono)
        processor = newProcessor
        xfFx = XfFxProcessor()

        val np = ensurePlayer()
        np.volume = 0f
        val rem = if (old != null && old.duration != C.TIME_UNSET)
            (old.duration - old.currentPosition).coerceAtLeast(0L) else crossfadeMs
        xf = Xf(old, np, xfStyle, min(crossfadeMs, rem).coerceAtLeast(250L), oldFx, xfFx, xfBpm)
        return np
    }

    private fun isHlsUrl(raw: String?): Boolean =
        !raw.isNullOrBlank() && (raw.contains("/manifest/hls") || raw.contains(".m3u8"))

    private fun audioItem(id: String, md: MediaMetadata): MediaItem {
        val cached = YtEngine.urlCache["$id#${YtEngine.currentQuality}"]
        if (cached != null && isHlsUrl(cached.url)) {
            activeHeaders = cached.headers
            return MediaItem.Builder()
                .setMediaId(id)
                .setUri(Uri.parse(cached.url))
                .setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                .setMediaMetadata(md)
                .setTag("audio")
                .build()
        }
        return MediaItem.Builder()
            .setMediaId(id)
            .setCustomCacheKey(id)
            .setUri(resolveMediaUri(id, false))
            .setMediaMetadata(md)
            .setTag("audio")
            .build()
    }

    private fun playbackFormat(): Map<String, Any?> {
        val p = player ?: return emptyMap()
        val audio = p.audioFormat
        val video = p.videoFormat
        return mapOf(
            "audioMime" to audio?.sampleMimeType,
            "audioBitrate" to audio?.bitrate,
            "sampleRate" to audio?.sampleRate,
            "videoWidth" to video?.width,
            "videoHeight" to video?.height,
            "videoBitrate" to video?.bitrate,
        )
    }

    private fun changeCurrentVideoQuality(
        expectedId: String,
        maxHeight: Int,
        result: MethodChannel.Result,
        resolvedUrls: Triple<String, String, Map<String, String>>? = null,
    ) {
        val p = player
        val id = currentMediaId
        if (p == null || id != expectedId || !isCurrentVideo ||
            !expectedId.matches(Regex("[A-Za-z0-9_-]{11}"))) {
            result.success(false)
            return
        }
        val generation = playGeneration.get()
        pluginScope.launch {
            val urls = resolvedUrls ?: try {
                val stream = withTimeoutOrNull(16_000) {
                    YtEngine.resolve(
                        expectedId,
                        wantVideo = true,
                        maxVideoHeight = maxHeight,
                        allowHls = false,
                    )
                }
                val url = stream?.videoUrl
                if (stream != null && !url.isNullOrBlank() &&
                    (stream.videoHeight ?: 0) in 1..maxHeight) {
                    Triple(stream.url, url, stream.headers)
                } else {
                    null
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            withContext(Dispatchers.Main) {
                val factory = sourceFactory
                if (playGeneration.get() != generation || player !== p ||
                    currentMediaId != expectedId || !isCurrentVideo ||
                    urls == null || factory == null) {
                    result.success(false)
                    return@withContext
                }
                val (audioUrl, videoUrl, headers) = urls
                try {
                    val metadata = p.mediaMetadata
                    fun item(url: String) = MediaItem.Builder()
                        .setMediaId(expectedId)
                        .setUri(Uri.parse(url))
                        .setCustomCacheKey("$expectedId#quality#$url")
                        .setMediaMetadata(metadata)
                        .setTag("video")
                        .build()

                    val videoSource = factory.createMediaSource(item(videoUrl))
                    val replacement = if (audioUrl != videoUrl) {
                        MergingMediaSource(
                            false,
                            true,
                            videoSource,
                            factory.createMediaSource(item(audioUrl)),
                        )
                    } else {
                        videoSource
                    }
                    val position = p.currentPosition.coerceAtLeast(0L)
                    val playWhenReady = p.playWhenReady
                    val upcoming = (p.currentMediaItemIndex + 1 until p.mediaItemCount)
                        .map { p.getMediaItemAt(it) }
                    videoJob?.cancel()
                    playGeneration.incrementAndGet()
                    activeHeaders = headers
                    useResolvedSource = true
                    // The landscape viewport may have inherited a mini-player size limit.
                    p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                        .clearVideoSizeConstraints()
                        .build()
                    p.setMediaSource(replacement, position)
                    if (upcoming.isNotEmpty()) p.addMediaItems(upcoming)
                    p.prepare()
                    p.playWhenReady = playWhenReady
                    result.success(true)
                } catch (e: Exception) {
                    result.error("VIDEO_QUALITY", e.message, null)
                }
            }
        }
    }

    private fun startVideoUpgrade(mediaId: String, md: MediaMetadata) {
        if (mediaId.startsWith("/") || mediaId.startsWith("file://") || mediaId.startsWith("content://")) {
            return
        }
        val gen = playGeneration.get()
        val maxHeight = YtEngine.videoMaxHeight
        videoJob?.cancel()
        videoJob = pluginScope.launch {
            val r = try {
                withTimeoutOrNull(20_000) { YtEngine.resolve(mediaId, wantVideo = true, maxVideoHeight = maxHeight) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w("ZenAudioPlugin", "Video upgrade resolve failed for $mediaId: ${e.message}")
                null
            }
            withContext(Dispatchers.Main) {
                val p = player ?: return@withContext
                if (gen != playGeneration.get() || currentMediaId != mediaId) return@withContext
                val vu = r?.videoUrl
                val mf = sourceFactory
                if (r == null || vu.isNullOrBlank() || mf == null || (r.videoHeight ?: 0) > maxHeight) {
                    emit(mapOf("type" to "videoUnavailable")); return@withContext
                }
                if ((r.videoWidth ?: 0) > 0 && (r.videoHeight ?: 0) > 0)
                    emit(mapOf("type" to "videoSizeHint", "width" to r.videoWidth, "height" to r.videoHeight))

                fun item(uri: Uri, key: String?) = MediaItem.Builder().setMediaId(mediaId)
                    .apply { if (key != null) setCustomCacheKey(key) }
                    .setUri(uri).setMediaMetadata(md).setTag("video").build()

                val src: MediaSource = when {
                    r.isHls -> {
                        activeHeaders = r.headers
                        mf.createMediaSource(MediaItem.Builder().setMediaId(mediaId).setUri(Uri.parse(vu))
                            .setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                            .setMediaMetadata(md).setTag("video").build())
                    }
                    vu != r.url -> MergingMediaSource(false, true,
                        mf.createMediaSource(item(Uri.parse("zenify://video/$mediaId"), "$mediaId#v")),
                        mf.createMediaSource(item(Uri.parse("zenify://media/$mediaId?v=1"), mediaId)))
                    else -> mf.createMediaSource(item(Uri.parse("zenify://video/$mediaId"), "$mediaId#v"))
                }
                val pos = p.currentPosition; val wasPlaying = p.playWhenReady
                attachVideoSurface(p)
                p.setMediaSource(src, pos)
                p.prepare()
                p.playWhenReady = wasPlaying
            }
        }
    }

    private fun playMediaId(
        mediaId: String,
        title: String?,
        artist: String?,
        artworkUrl: String?,
        startMs: Long?,
        loudnessDb: Double? = null,
        isVideo: Boolean = false,
        crossfadeMs: Long = 0L
    ) {
        if (mediaId.startsWith("/") || mediaId.startsWith("file://") || mediaId.startsWith("content://")) {
            playUrl(
                url = mediaId,
                mediaId = mediaId,
                title = title,
                artist = artist,
                artworkUrl = artworkUrl,
                startMs = startMs,
                loudnessDb = loudnessDb,
                isVideo = isVideo,
                crossfadeMs = crossfadeMs
            )
            return
        }
        dueSentFor = null
        playGeneration.incrementAndGet()
        currentMediaId = mediaId
        isCurrentVideo = isVideo
        currentSongLoudnessDb = loudnessDb
        val shouldCrossfade = !isVideo && crossfadeMs > 0 && player != null &&
            player?.playbackState != Player.STATE_ENDED &&
            player?.playbackState != Player.STATE_IDLE
        val p = if (shouldCrossfade) {
            prepareCrossfade(crossfadeMs)
        } else {
            val hadFade = xf != null
            cancelXfade()
            if (!hadFade && crossfadeMs > 0) {
                emit(mapOf("type" to "crossfade", "phase" to "cancel"))
            }
            ensurePlayer()
        }
        processor.setLoudnessDb(if (normalizeVolume) currentSongLoudnessDb else 0.0)
        val metadata = MediaMetadata.Builder()
            .setTitle(title)
            .setArtist(artist)
            .setArtworkUri(if (!artworkUrl.isNullOrBlank()) Uri.parse(artworkUrl) else null)
            .build()

        if (!isVideo) {
            videoJob?.cancel()
            retriedId = null
            retriedCount = 0
            if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                try {
                    p.clearVideoSurface()
                } catch (_: Throwable) {}
            }
            emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
            lastDuration = -1L
            p.setMediaItem(audioItem(mediaId, metadata), startMs ?: 0L)
            beginPlayback(p)
            return
        }

        videoJob?.cancel()
        retriedId = null
        retriedCount = 0
        attachVideoSurface(p)
        emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
        lastDuration = -1L

        val effectiveVq = YtEngine.videoMaxHeight.coerceAtMost(1080)
        val cached = YtEngine.urlCache["$mediaId#video#${effectiveVq}p#${YtEngine.currentQuality}"]
        val mf = sourceFactory
        if (cached != null && !cached.videoUrl.isNullOrBlank() && mf != null) {
            val vu = cached.videoUrl
            val src: MediaSource = if (vu != cached.url) {
                MergingMediaSource(
                    false,
                    true,
                    mf.createMediaSource(MediaItem.Builder().setMediaId(mediaId).setUri(Uri.parse("zenify://video/$mediaId")).setCustomCacheKey("$mediaId#v").setMediaMetadata(metadata).setTag("video").build()),
                    mf.createMediaSource(MediaItem.Builder().setMediaId(mediaId).setUri(Uri.parse("zenify://media/$mediaId?v=1")).setCustomCacheKey(mediaId).setMediaMetadata(metadata).setTag("video").build())
                )
            } else {
                mf.createMediaSource(MediaItem.Builder().setMediaId(mediaId).setUri(Uri.parse("zenify://video/$mediaId")).setCustomCacheKey("$mediaId#v").setMediaMetadata(metadata).setTag("video").build())
            }
            p.setMediaSource(src, startMs ?: 0L)
            beginPlayback(p)
            return
        }

        p.setMediaItem(audioItem(mediaId, metadata), startMs ?: 0L) // audio starts immediately
        beginPlayback(p)
        startVideoUpgrade(mediaId, metadata) // video attaches when ready
    }

    private fun playUrl(
        url: String,
        headers: Map<String, String>? = null,
        mediaId: String? = null,
        videoUrl: String? = null,
        title: String? = null,
        artist: String? = null,
        artworkUrl: String? = null,
        startMs: Long? = null,
        loudnessDb: Double? = null,
        isVideo: Boolean = false,
        crossfadeMs: Long = 0L
    ) {
        dueSentFor = null
        playGeneration.incrementAndGet()
        currentMediaId = mediaId
        retriedId = null
        retriedCount = 0
        isCurrentVideo = isVideo || !videoUrl.isNullOrBlank()
        currentSongLoudnessDb = loudnessDb
        val shouldCrossfade = !isCurrentVideo && crossfadeMs > 0 && player != null &&
            player?.playbackState != Player.STATE_ENDED &&
            player?.playbackState != Player.STATE_IDLE
        val p = if (shouldCrossfade) {
            prepareCrossfade(crossfadeMs)
        } else {
            val hadFade = xf != null
            cancelXfade()
            if (!hadFade && crossfadeMs > 0) {
                emit(mapOf("type" to "crossfade", "phase" to "cancel"))
            }
            ensurePlayer()
        }
        processor.setLoudnessDb(if (normalizeVolume) currentSongLoudnessDb else 0.0)
        if (headers != null) {
            activeHeaders = headers
        }
        val metadata = MediaMetadata.Builder()
            .setTitle(title)
            .setArtist(artist)
            .setArtworkUri(if (!artworkUrl.isNullOrBlank()) Uri.parse(artworkUrl) else null)
            .build()
        lastDuration = -1L

        val mf = sourceFactory
        val wantsVideo = isVideo || !videoUrl.isNullOrBlank()
        fun toUri(raw: String): Uri =
            if (raw.startsWith("/")) Uri.parse("file://$raw") else Uri.parse(raw)
        fun isLocal(raw: String): Boolean =
            raw.startsWith("/") || raw.startsWith("file://") || raw.startsWith("content://")
        if (!videoUrl.isNullOrBlank() && videoUrl != url && mf != null) {
            attachVideoSurface(p)
            emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
            val videoItem = MediaItem.Builder()
                .setMediaId(mediaId.orEmpty())
                .setUri(toUri(videoUrl))
                .apply {
                    if (isHlsUrl(videoUrl)) {
                        setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                    } else if (!mediaId.isNullOrBlank() && !isLocal(videoUrl)) {
                        setCustomCacheKey("$mediaId#v#$videoUrl")
                    }
                }
                .setMediaMetadata(metadata)
                .setTag("video")
                .build()
            val audioItem = MediaItem.Builder()
                .setMediaId(mediaId.orEmpty())
                .setUri(toUri(url))
                .apply {
                    if (isHlsUrl(url)) {
                        setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                    } else if (!mediaId.isNullOrBlank() && !isLocal(url)) {
                        setCustomCacheKey("$mediaId#a#$url")
                    }
                }
                .setMediaMetadata(metadata)
                .setTag("video")
                .build()
            val merged = MergingMediaSource(
                false,
                true,
                mf.createMediaSource(videoItem),
                mf.createMediaSource(audioItem)
            )
            p.setMediaSource(merged, startMs ?: 0L)
            beginPlayback(p)
        } else {
            if (wantsVideo) {
                attachVideoSurface(p)
            } else {
                if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                    try {
                        p.clearVideoSurface()
                    } catch (_: Throwable) {}
                }
            }
            emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
            val targetHls = isHlsUrl(url)
            val mediaItem = MediaItem.Builder()
                .setMediaId(mediaId.orEmpty())
                .setUri(toUri(url))
                .apply {
                    if (targetHls) {
                        setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
                    } else if (!mediaId.isNullOrBlank() && !isLocal(url)) {
                        setCustomCacheKey("$mediaId#${if (wantsVideo) "v" else "a"}#$url")
                    }
                }
                .setMediaMetadata(metadata)
                .setTag(if (wantsVideo) "video" else "audio")
                .build()
            p.setMediaItem(mediaItem, startMs ?: 0L)
            beginPlayback(p)
        }
    }

    private fun setNextMediaId(
        mediaId: String?,
        title: String? = null,
        artist: String? = null,
        artworkUrl: String? = null,
        isVideo: Boolean = false
    ) {
        nextGeneration.incrementAndGet()
        val p = player ?: return
        if (!p.isCommandAvailable(Player.COMMAND_CHANGE_MEDIA_ITEMS)) return
        val curIndex = p.currentMediaItemIndex
        val nextIndex = (curIndex + 1).coerceAtLeast(0)
        if (mediaId.isNullOrBlank()) {
            videoIds.clear()
            if (p.mediaItemCount > nextIndex) {
                p.removeMediaItems(nextIndex, p.mediaItemCount)
            }
            if (xf == null) dueSentFor = null
            return
        }
        val metadata = MediaMetadata.Builder()
            .setTitle(title)
            .setArtist(artist)
            .setArtworkUri(if (!artworkUrl.isNullOrBlank()) Uri.parse(artworkUrl) else null)
            .build()

        val isLocal = mediaId.startsWith("/") || mediaId.startsWith("file://") || mediaId.startsWith("content://")
        val mediaItem = if (isLocal) {
            videoIds.remove(mediaId)
            val uri = if (mediaId.startsWith("/")) Uri.parse("file://$mediaId") else Uri.parse(mediaId)
            MediaItem.Builder()
                .setMediaId(mediaId)
                .setUri(uri)
                .setMediaMetadata(metadata)
                .setTag(if (isVideo) "video" else "audio")
                .build()
        } else {
            if (isVideo) videoIds.add(mediaId) else videoIds.remove(mediaId)
            audioItem(mediaId, metadata)
        }
        if (nextIndex < p.mediaItemCount) {
            p.replaceMediaItem(nextIndex, mediaItem)
        } else {
            p.addMediaItem(mediaItem)
        }
        if (xf == null) dueSentFor = null
        if (!isLocal) {
            YtEngine.prefetch(listOf(mediaId))
        }
    }

    private fun setFx(m: Map<String, Any?>) {
        processor.params = FxParams.from(m)
        val speed = ((m["speed"] as? Number)?.toFloat() ?: 1f).coerceIn(0.5f, 2f)
        val pitch = ((m["pitch"] as? Number)?.toFloat() ?: 1f).coerceIn(0.5f, 2f)
        pending = PlaybackParameters(speed, pitch)
        val p = player
        if (p != null && p.playbackParameters != pending) {
            p.playbackParameters = pending
            refreshDueCheck()
        }
    }

    @Suppress("UNCHECKED_CAST")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "play" -> {
                    val mediaId = call.argument<String>("mediaId")
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    val crossfadeMs = call.argument<Number>("crossfadeMs")?.toLong() ?: 0L
                    val xfStyleArg = call.argument<String>("crossfadeStyle") ?: call.argument<String>("style")
                    if (!xfStyleArg.isNullOrBlank()) {
                        val parts = xfStyleArg.split('@')
                        xfStyle = parts[0].let { if (it == "auto") "smooth" else it }
                        xfBpm = parts.getOrNull(1)?.toFloatOrNull() ?: 0f
                    }
                    val url = call.argument<String>("url")
                    val isDirectLocalUrl = !url.isNullOrBlank() &&
                        (url.startsWith("/") || url.startsWith("file://") || url.startsWith("content://"))
                    val useResolvedUrl = call.argument<Boolean>("useResolvedUrl") == true
                    useResolvedSource = useResolvedUrl
                    if (!mediaId.isNullOrBlank() && !isDirectLocalUrl && !useResolvedUrl) {
                        playMediaId(
                            mediaId = mediaId,
                            title = call.argument<String>("title"),
                            artist = call.argument<String>("artist"),
                            artworkUrl = call.argument<String>("artworkUrl"),
                            startMs = call.argument<Number>("startMs")?.toLong(),
                            loudnessDb = call.argument<Number>("loudnessDb")?.toDouble(),
                            isVideo = isVideo,
                            crossfadeMs = crossfadeMs
                        )
                    } else {
                        val rawHeaders = call.argument<Map<String, Any?>>("headers")
                        val headersMap = rawHeaders?.mapNotNull { (k, v) -> if (v != null) k to v.toString() else null }?.toMap()
                        if (!url.isNullOrBlank()) {
                            playUrl(
                                url = url,
                                headers = headersMap,
                                mediaId = mediaId,
                                videoUrl = call.argument<String>("videoUrl"),
                                title = call.argument<String>("title"),
                                artist = call.argument<String>("artist"),
                                artworkUrl = call.argument<String>("artworkUrl"),
                                startMs = call.argument<Number>("startMs")?.toLong(),
                                loudnessDb = call.argument<Number>("loudnessDb")?.toDouble(),
                                isVideo = isVideo,
                                crossfadeMs = crossfadeMs
                            )
                        } else {
                            emit(mapOf("type" to "error", "message" to "Missing mediaId and url"))
                            result.error("INVALID_ARGS", "Missing mediaId and url", null)
                            return
                        }
                    }
                    result.success(null)
                }
                "setNext" -> {
                    val mediaId = call.argument<String>("mediaId")
                    val title = call.argument<String>("title")
                    val artist = call.argument<String>("artist")
                    val artworkUrl = call.argument<String>("artworkUrl")
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    setNextMediaId(mediaId, title, artist, artworkUrl, isVideo)
                    result.success(null)
                }
                "setCrossfade" -> {
                    xfConfigMs = call.argument<Number>("ms")?.toLong() ?: 0L
                    val raw = call.argument<String>("style") ?: "smooth"
                    val parts = raw.split('@')
                    xfStyle = parts[0].let { if (it == "auto") "smooth" else it }
                    xfBpm = parts.getOrNull(1)?.toFloatOrNull() ?: 0f
                    Log.i("ZenAudioPlugin", "setCrossfade raw=$raw resolved=$xfStyle ms=$xfConfigMs bpm=$xfBpm activeStarted=${xf?.started}")
                    if (xfConfigMs > 0) {
                        trimUpcomingMediaItems(player)
                    }
                    refreshDueCheck()
                    result.success(null)
                }
                "resetCrossfadeDue" -> {
                    dueSentFor = null
                    refreshDueCheck()
                    result.success(null)
                }
                "cancelCrossfade" -> {
                    val keepOutgoing = call.argument<Boolean>("keepOutgoingIfUnstarted") ?: false
                    if (!keepOutgoing || !cancelUnstartedXfadeKeepingOutgoing()) {
                        cancelXfade()
                    }
                    result.success(null)
                }
                "prefetch" -> {
                    val mediaIds = call.argument<List<String>>("mediaIds") ?: emptyList()
                    if (allowNetworkBuffering && !resumeOnFocusGain) {
                        YtEngine.prefetch(mediaIds)
                    }
                    result.success(null)
                }
                "prewarm" -> {
                    if (allowNetworkBuffering && !resumeOnFocusGain) {
                        YtEngine.prewarm()
                    }
                    result.success(null)
                }
                "setAudioQuality" -> {
                    val quality = call.argument<String>("quality") ?: "high"
                    YtEngine.currentQuality = quality
                    YtEngine.urlCache.clear()
                    result.success(null)
                }
                "getPlaybackFormat" -> result.success(playbackFormat())
                "changeCurrentVideoQuality" -> {
                    val height = call.argument<Int>("maxHeight") ?: 0
                    val mediaId = call.argument<String>("mediaId").orEmpty()
                    if (height !in setOf(360, 480, 720, 1080, 1440, 2160, 4320)) {
                        result.success(false)
                    } else {
                        val audioUrl = call.argument<String>("audioUrl")
                        val videoUrl = call.argument<String>("videoUrl")
                        val headers = call.argument<Map<String, String>>("headers").orEmpty()
                        val urls = if (!audioUrl.isNullOrBlank() && !videoUrl.isNullOrBlank()) {
                            Triple(audioUrl, videoUrl, headers)
                        } else {
                            null
                        }
                        changeCurrentVideoQuality(mediaId, height, result, urls)
                    }
                }
                "setVideoQuality" -> {
                    val quality = call.argument<String>("quality") ?: "720p"
                    val maxH = when (quality.lowercase()) {
                        "360p" -> 360
                        "480p" -> 480
                        "720p" -> 720
                        "1080p" -> 1080
                        "2k", "1440p" -> 1440
                        "4k", "2160p" -> 2160
                        "8k", "4320p" -> 4320
                        else -> 720
                    }
                    YtEngine.videoMaxHeight = maxH
                    YtEngine.urlCache.clear()
                    result.success(null)
                }
                "clearAllCaches" -> {
                    YtEngine.clearAll(ctx)
                    YtDataSource.clearCache(ctx)
                    result.success(null)
                }
                "pause" -> {
                    resumeOnFocusGain = false
                    allowNetworkBuffering = false
                    abandonAudioFocus()
                    val p = player
                    if (p != null) {
                        p.playWhenReady = false
                        if (p.isCommandAvailable(Player.COMMAND_PLAY_PAUSE)) p.pause()
                    }
                    val fp = fadePlayer
                    if (fp != null && fp.isCommandAvailable(Player.COMMAND_PLAY_PAUSE)) fp.pause()
                    stopTicker()
                    updateSpectrumTickerState()
                    updateDueTickerState()
                    emitState()
                    result.success(null)
                }
                "resume" -> {
                    resumeOnFocusGain = false
                    stopPlaybackMonitor()
                    allowNetworkBuffering = true
                    val p = player
                    if (p == null || p.mediaItemCount == 0) {
                        abandonAudioFocus()
                        emitState()
                        result.success(null)
                        return
                    }
                    if (requestAudioFocus()) {
                        if (xf?.started != false) {
                            if (xf == null && p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
                                p.volume = effectiveVol()
                            }
                            if (p.playbackState == Player.STATE_ENDED) {
                                p.seekToDefaultPosition()
                                p.prepare()
                            } else if (p.playbackState == Player.STATE_IDLE) {
                                p.prepare()
                            }
                            p.playWhenReady = true
                            if (p.isCommandAvailable(Player.COMMAND_PLAY_PAUSE)) {
                                p.play()
                            }
                        }
                        val fp = fadePlayer
                        if (fp != null && fp.isCommandAvailable(Player.COMMAND_PLAY_PAUSE)) {
                            fp.play()
                        }
                        startNotificationMonitor()
                        emitState()
                        emitProgressSnapshot(p)
                    } else {
                        p.playWhenReady = false
                        if (resumeOnFocusGain) {
                            focusLostAtMs = SystemClock.elapsedRealtime()
                            sawExternalAudioAfterLoss = true
                            startPlaybackMonitor()
                        }
                        emitState()
                    }
                    updateTickerState()
                    updateSpectrumTickerState()
                    result.success(null)
                }
                "stop" -> {
                    resumeOnFocusGain = false
                    allowNetworkBuffering = false
                    fadeVol = 1f
                    retriedId = null
                    retriedCount = 0
                    abandonAudioFocus()
                    videoJob?.cancel()
                    videoIds.clear()
                    playGeneration.incrementAndGet()
                    nextGeneration.incrementAndGet()
                    currentMediaId = null
                    cancelXfade()
                    val p = player
                    if (p != null) {
                        if (p.playbackState != Player.STATE_IDLE && p.isCommandAvailable(Player.COMMAND_STOP)) {
                            p.stop()
                        }
                        if (p.isCommandAvailable(Player.COMMAND_CHANGE_MEDIA_ITEMS)) {
                            p.clearMediaItems()
                        }
                        if (p.isCommandAvailable(Player.COMMAND_SET_VIDEO_SURFACE)) {
                            try {
                                p.clearVideoSurface()
                            } catch (_: Throwable) {}
                        }
                    }
                    emit(mapOf("type" to "videoSize", "width" to 0, "height" to 0))
                    stopTicker()
                    result.success(null)
                }
                "seek" -> {
                    dueSentFor = null
                    val ms = (call.argument<Number>("ms")?.toLong() ?: 0L).coerceAtLeast(0L)
                    val p = player
                    if (p != null) {
                        val count = p.mediaItemCount
                        val idx = p.currentMediaItemIndex.coerceAtLeast(0)
                        if (p.playbackState == Player.STATE_IDLE && count > 0 && idx < count) {
                            resumeOnFocusGain = false
                            allowNetworkBuffering = true
                            requestAudioFocus()
                            startNotificationMonitor()
                            p.seekTo(idx, ms)
                            p.prepare()
                            p.playWhenReady = true
                        } else if (p.playbackState == Player.STATE_ENDED && count > 0 && idx < count) {
                            resumeOnFocusGain = false
                            allowNetworkBuffering = true
                            requestAudioFocus()
                            startNotificationMonitor()
                            p.seekTo(idx, ms)
                            p.playWhenReady = true
                        } else {
                            if (resumeOnFocusGain) pausedFocusPositionMs = ms
                            p.seekTo(ms)
                        }
                        emit(mapOf("type" to "position", "ms" to ms))
                        updateTickerState()
                    }
                    result.success(null)
                }
                "setLifecycle" -> {
                    val foreground = call.argument<Boolean>("isForeground") ?: true
                    isAppInForeground = foreground
                    player?.let { p ->
                        // Activity reattachment may have already updated the flag.
                        // Reconcile the renderer itself without touching audio state.
                        if (p.isCommandAvailable(Player.COMMAND_SET_TRACK_SELECTION_PARAMETERS)) {
                            p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
                                .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, !foreground)
                                .build()
                        }
                        if (foreground) {
                            emitState()
                            emitProgressSnapshot(p)
                            if (isCurrentVideo) attachVideoSurface(p)
                        }
                    }
                    // Detaching the surface alone retains its graphics buffers.
                    if (!foreground) safeReleaseVideoTexture()
                    updateTickerState()
                    result.success(null)
                }
                "getPosition" -> {
                    val p = player
                    val posMs = p?.currentPosition?.coerceAtLeast(0L) ?: 0L
                    val durMs = p?.duration?.let { if (it != C.TIME_UNSET && it > 0L) it else -1L } ?: -1L
                    if (p != null && isTickerActiveNow(p)) {
                        updateTickerState()
                    }
                    result.success(mapOf(
                        "positionMs" to posMs,
                        "durationMs" to durMs,
                        "isPlaying" to (p?.isPlaying == true)
                    ))
                }
                "setMaxCacheSize" -> {
                    val bytes = call.argument<Number>("bytes")?.toLong() ?: (128L * 1024L * 1024L)
                    com.zenify.mobile.yt.YtDataSource.setMaxCacheSizeBytes(bytes)
                    result.success(null)
                }
                "setVolume" -> {
                    userVol = (call.argument<Number>("v")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                    if (xf == null) {
                        val p = player
                        if (p != null && p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
                            p.volume = effectiveVol()
                        }
                    }
                    result.success(null)
                }
                "setFadeVolume" -> {
                    fadeVol = (call.argument<Number>("v")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                    if (xf == null) {
                        val p = player
                        if (p != null && p.isCommandAvailable(Player.COMMAND_SET_VOLUME)) {
                            p.volume = effectiveVol()
                        }
                    }
                    result.success(null)
                }
                "getSystemVolume" -> {
                    result.success(readSystemVolume())
                }
                "setSystemVolume" -> {
                    val v = (call.argument<Number>("v")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                    val am = ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    if (am != null) {
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) am.getStreamMinVolume(AudioManager.STREAM_MUSIC) else 0
                        val span = (max - min).coerceAtLeast(1)
                        val idx = (min + (v * span).toFloat().roundToInt()).coerceIn(min, max)
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, idx, 0)
                        lastObservedSysVol = ((idx - min).toDouble() / span.toDouble()).coerceIn(0.0, 1.0)
                    }
                    result.success(null)
                }
                "setNormalizeVolume" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    normalizeVolume = enabled
                    val db = if (enabled) currentSongLoudnessDb else 0.0
                    processor.setLoudnessDb(db)
                    result.success(null)
                }
                "setMono" -> {
                    val mono = call.argument<Boolean>("mono") ?: false
                    processor.setMono(mono)
                    result.success(null)
                }
                "isWifiConnected", "isMeteredConnection" -> {
                    val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager
                    val caps = cm?.let { it.getNetworkCapabilities(it.activeNetwork) }
                    val unmetered = caps?.hasCapability(
                        android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED
                    ) == true
                    val isWifi = caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true ||
                        caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) == true
                    result.success(if (call.method == "isWifiConnected") isWifi && unmetered else !unmetered)
                }
                "setLoudnessDb" -> {
                    val db = call.argument<Number>("loudnessDb")?.toDouble()
                    if (db != null) currentSongLoudnessDb = db
                    processor.setLoudnessDb(if (normalizeVolume) currentSongLoudnessDb else 0.0)
                    result.success(null)
                }
                "setFx" -> {
                    val m = call.arguments as? Map<String, Any?> ?: emptyMap()
                    setFx(m)
                    result.success(null)
                }
                "setVideoViewport" -> {
                    val state = call.argument<String>("state") ?: "full"
                    val widthPx = call.argument<Int>("widthPx") ?: 0
                    val heightPx = call.argument<Int>("heightPx") ?: 0
                    handleVideoViewport(state, widthPx, heightPx)
                    result.success(null)
                }
                "getVideoTextureId" -> { result.success(getOrCreateVideoTextureId()) }
                "releaseVideoSurface" -> { releaseVideoTexture(); result.success(null) }
                "dispose" -> {
                    resumeOnFocusGain = false
                    allowNetworkBuffering = false
                    abandonAudioFocus()
                    videoJob?.cancel()
                    videoIds.clear()
                    playGeneration.incrementAndGet()
                    nextGeneration.incrementAndGet()
                    releaseVideoTexture()
                    cancelXfade()
                    safeReleasePlayer(player)
                    player = null
                    sourceFactory = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("zen_audio", e.message, null)
        }
    }
}
