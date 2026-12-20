import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'zen_player.dart' as ap;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color, Colors, Icon;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide RepeatMode;

import '../atlas/services/passport_store.dart';
import '../data/datasources/catalog_datasource.dart';
import '../design_system/widgets/dynamic_island_header.dart';
import '../features/replay/data/track_meta_store.dart';
import '../features/replay/domain/track_meta.dart';
import '../models/track.dart';
import '../utils/media_normalizer.dart';
import 'api_service.dart';
import 'auto_crossfade.dart';
import 'crossfade_controller.dart';
import 'download_service.dart';
import 'device_media_service.dart';
import 'innertube_service.dart';
import 'studio_fx_state.dart';
import 'playback_bridge.dart';
import 'library_store.dart';
import 'listening_history_service.dart';
import 'listening_tracker_service.dart';
import 'lyrics_service.dart';
import 'permission_service.dart';
import 'queue_state.dart';
import 'settings_service.dart';
import 'smart_queue_engine.dart';
import 'stream_resolver_service.dart';
import 'zenify_audio_handler.dart';

typedef ZenifyRepeatMode = RepeatMode;

/// Player controller modelled on Apple Music behaviour.
///
/// CRITICAL RULE: Playback position NEVER lives in PlayerState; it lives in
/// [positionNotifier]. Everything that changes at frame rate (position, lyric
/// line, scrubbing, volume, sheet expansion) has its own notifier so the
/// whole tree never rebuilds for it.
class PlayerState extends ChangeNotifier
    with WidgetsBindingObserver
    implements PlaybackBridge {
  PlayerState() {
    _initAudioPlayer();
    WidgetsBinding.instance.addObserver(this);
    final all = CatalogDataSource.allTracks;
    if (all.isNotEmpty) {
      _queue = List.of(all);
      _originalQueue = List.of(all);
      _currentTrack = _queue.first;
      _duration = Duration(seconds: _currentTrack!.durationSeconds);
    }
  }

  final ap.AudioPlayer _audioPlayer = ap.AudioPlayer();

  /// Real-time 36-band audio spectrum stream from native ZenFxProcessor.
  Stream<List<double>> get spectrumStream => _audioPlayer.spectrum;
  final List<StreamSubscription<dynamic>> _subs = [];
  final math.Random _rng = math.Random();

  // ---- Isolated high-frequency notifiers ------------------------------------
  /// Strictly isolated position notifier for 60/120fps scrubbers.
  final ValueNotifier<Duration> positionNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );

  /// Index of the active lyric line (-1 = none). Only fires when the line changes.
  final ValueNotifier<int> lyricIndexNotifier = ValueNotifier<int>(-1);

  /// True while the user is dragging the scrubber (UI thickens the bar).
  final ValueNotifier<bool> scrubbingNotifier = ValueNotifier<bool>(false);

  /// User volume 0..1.
  final ValueNotifier<double> volumeNotifier = ValueNotifier<double>(1.0);

  /// Device hardware media volume 0..1 (`AudioManager.STREAM_MUSIC`).
  final ValueNotifier<double> systemVolumeNotifier = ValueNotifier<double>(0.6);
  DateTime? _lastSysVolDragAt;
  Timer? _sysVolThrottle;
  double? _pendingSysVol;

  /// Now Playing sheet expansion 0 (mini player) .. 1 (full). Written by the UI
  /// so the tab bar, mini player and background can react to the drag.
  final ValueNotifier<double> expansionNotifier = ValueNotifier<double>(0.0);

  /// Dominant artwork colour for the animated Now Playing background.
  final ValueNotifier<Color?> accentColorNotifier = ValueNotifier<Color?>(null);

  /// Android native ExoPlayer SurfaceTexture ID for live YouTube video rendering.
  final ValueNotifier<int?> videoTextureIdNotifier = ValueNotifier<int?>(null);

  /// Natural rendered video dimensions reported by ExoPlayer (0x0 until first frame).
  final ValueNotifier<Size> videoSizeNotifier = ValueNotifier<Size>(Size.zero);

  bool get canChangeCurrentVideoQuality {
    final track = _currentTrack;
    if (track == null ||
        !track.isVideo ||
        _isLocalDeviceTrack(track) ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final id = track.id.replaceFirst('yt-', '');
    return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) &&
        DownloadService.instance.getLocalVideoPath(track.id) == null &&
        DownloadService.instance.getLocalAudioPath(track.id) == null;
  }

  Future<bool> changeCurrentVideoQuality(int maxHeight) async {
    final track = _currentTrack;
    final token = _playToken;
    if (track == null || !canChangeCurrentVideoQuality) return false;
    final quality = await SettingsState.instance.effectiveAudioQuality();
    if (token != _playToken || _disposed) return false;
    final mediaId = track.id.replaceFirst('yt-', '');
    if (SettingsState.audioBitrateCeiling(quality) == null) {
      return _audioPlayer.changeCurrentVideoQuality(mediaId, maxHeight);
    }
    final streams = await StreamResolverService.instance.resolveVideoStreams(
      mediaId,
      quality: '${maxHeight}p',
      audioQuality: quality,
    );
    final videoUrl = streams?.videoUrl;
    if (token != _playToken ||
        _disposed ||
        streams == null ||
        videoUrl == null ||
        videoUrl.isEmpty) {
      return false;
    }
    return _audioPlayer.changeCurrentVideoQuality(
      mediaId,
      maxHeight,
      audioUrl: streams.audioUrl,
      videoUrl: videoUrl,
      headers: streams.headers,
    );
  }

  Future<String?> currentPlaybackQuality() async {
    final token = _playToken;
    final format = await _audioPlayer.getPlaybackFormat();
    if (format == null || token != _playToken || _disposed) return null;
    int valid(String key) {
      final value = (format[key] as num?)?.round() ?? 0;
      return value > 0 ? value : 0;
    }

    final w = valid('videoWidth');
    final h = valid('videoHeight');
    final videoBitrate = valid('videoBitrate');
    final audioBitrate = valid('audioBitrate');
    final sampleRate = valid('sampleRate');
    final mime = format['audioMime'] as String?;
    final codec = switch (mime) {
      'audio/mp4a-latm' => 'AAC',
      'audio/opus' => 'Opus',
      'audio/flac' => 'FLAC',
      'audio/mpeg' => 'MP3',
      'audio/raw' => 'PCM',
      'audio/vorbis' => 'Vorbis',
      _ => mime?.split('/').last.toUpperCase(),
    };
    final details = [
      if (w > 0 && h > 0)
        '${math.min(w, h)}p${videoBitrate > 0 ? ' · ${(videoBitrate / 1000).round()} kbps video' : ''}',
      if (codec != null || audioBitrate > 0 || sampleRate > 0)
        [
          ?codec,
          if (audioBitrate > 0) '${(audioBitrate / 1000).round()} kbps',
          if (sampleRate > 0)
            '${(sampleRate / 1000).toStringAsFixed(sampleRate % 1000 == 0 ? 0 : 1)} kHz',
        ].join(' '),
    ];
    return details.isEmpty ? null : details.join(' · ');
  }

  /// Real-time aspect ratio (w/h, null = unknown) for aspect-aware video card layouts.
  final ValueNotifier<double?> videoAspectNotifier = ValueNotifier<double?>(
    null,
  );

  /// Resolved Song <-> Video counterpart for the current track (null if unavailable).
  final ValueNotifier<Track?> counterpartTrackNotifier = ValueNotifier<Track?>(
    null,
  );

  /// True while switching the active track between Song and Video modes.
  final ValueNotifier<bool> isSwitchingMediaModeNotifier = ValueNotifier<bool>(
    false,
  );

  final Map<String, Track?> _counterpartCache = {};
  bool _background = false;
  int? _deferredVideoLookup;

  @override
  void didHaveMemoryPressure() {
    _counterpartCache.clear();
    LyricsService.instance.trimMemory(keep: 1);
  }

  /// Plug in a palette extractor (e.g. palette_generator) from the UI layer.
  Future<Color?> Function(Track track)? accentResolver;

  // ---- State ------------------------------------------------------------------
  Track? _currentTrack;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isShuffle = false;
  bool _autoplay = false;
  bool _crossfadingToNext = false;
  String? _armedCrossfadeStyle;
  String? _armedCrossfadeTarget;
  final ValueNotifier<XfPreview?> previewNotifier = ValueNotifier<XfPreview?>(
    null,
  );
  bool _previewActive = false, _previewXfStarted = false;
  Timer? _previewTimer;
  _PreviewSnap? _snap;
  ZenifyRepeatMode _repeatMode = ZenifyRepeatMode.off;
  Duration _duration = const Duration(seconds: 210);
  List<Track> _queue = [];
  List<Track> _originalQueue = [];
  final List<Track> _history = [];
  int _currentIndex = 0;
  int _consecutivePlayNextCount = 0;
  bool _roomPlaybackLocked = false;
  bool get roomPlaybackLocked => _roomPlaybackLocked;
  Track? _roomCurrentTrack;
  Track? get roomCurrentTrack => _roomCurrentTrack;
  final ValueNotifier<Duration> roomPositionNotifier = ValueNotifier(Duration.zero);
  bool get isRoomAudioActive => _roomPlaybackLocked && _roomCurrentTrack != null;
  Map<String, dynamic>? _personalSnapshot;

  void enterRoomPlaybackOwnership() {
    if (_roomPlaybackLocked) return;
    _personalSnapshot = {
      'queue': List<Track>.from(_queue),
      'originalQueue': List<Track>.from(_originalQueue),
      'currentTrack': _currentTrack,
      'currentIndex': _currentIndex,
      'positionMs': livePosition.inMilliseconds,
      'shuffle': _isShuffle,
      'autoplay': _autoplay,
      'collectionLocked': _collectionLocked,
    };
    _roomPlaybackLocked = true;
    _cancelEarlyTimers();
    _crossfadingToNext = false;
    _armedCrossfadeStyle = null;
    if (!_previewActive) {
      CrossfadeController.instance.end();
    }
    unawaited(_audioPlayer.setNext(null));
    unawaited(_audioPlayer.resetCrossfadeDue());
    unawaited(pause());
    notifyListeners();
  }

  Future<void> exitRoomPlaybackOwnership() async {
    if (!_roomPlaybackLocked) return;
    _roomPlaybackLocked = false;
    _roomCurrentTrack = null;
    roomPositionNotifier.value = Duration.zero;
    final snap = _personalSnapshot;
    _personalSnapshot = null;
    await pause();
    if (snap == null) {
      notifyListeners();
      return;
    }
    final q = snap['queue'] as List<Track>;
    final oq = snap['originalQueue'] as List<Track>;
    final ct = snap['currentTrack'] as Track?;
    final ci = snap['currentIndex'] as int;
    final posMs = snap['positionMs'] as int;
    _isShuffle = snap['shuffle'] as bool;
    _autoplay = snap['autoplay'] as bool;
    _collectionLocked = snap['collectionLocked'] as bool;
    _queue = q;
    _originalQueue = oq;
    _currentTrack = ct;
    _currentIndex = q.isEmpty ? 0 : ci.clamp(0, q.length - 1);
    if (ct != null && posMs > 0) {
      unawaited(seek(Duration(milliseconds: posMs)));
    }
    notifyListeners();
  }
  int? _autoplayStartIndex;
  bool _collectionLocked = true;
  bool get isCollectionLocked => _collectionLocked;
  DateTime? _lastTransitionHandled;
  String? _lastError;
  final Set<String> _playedSessionTrackIds = <String>{};
  bool _prepopulatingRadio = false;
  int _mixToken = 0;

  /// Optional test/override provider for [startMix].
  Future<List<Track>> Function(
    Track seed,
    Set<String> excludeIds,
    Set<String> excludeSignatures,
  )?
  mixProvider;

  // Engine coordination
  int _playToken = 0;
  int _rampToken = 0;
  bool _isTransitioning = false;
  bool _isAdvancing = false;
  bool _pausing = false;
  double _appliedVolume = 1.0;
  double _fadeVolume = 1.0;
  String? _lastPrefetchedNextKey;
  bool _isRecoveringError = false;
  bool _interruptedByAudioFocus = false;
  bool get isInterruptedByAudioFocus => _interruptedByAudioFocus;
  int _consecutiveErrorCount = 0;
  String? _recoveryAttemptKey;
  int _recoveryStage =
      0; // 0 = initial, 1 = resolver tried, 2 = backend proxy tried
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  bool get isCurrentVideo => _currentTrack?.isVideo ?? false;

  // Scrub / seek smoothing
  bool _isScrubbing = false;
  Duration? _seekTarget;
  DateTime _seekGuardUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _lastReportedPosition = Duration.zero;
  final Stopwatch _sinceReport = Stopwatch()..start();

  // Lyrics
  String? _lyricsTrackId;
  List<Map<String, dynamic>> _lyricsLines = [];
  List<String> _lyricsCredits = [];
  List<int> _lyricTimes = [];
  bool _lyricsSynced = false;
  bool _isLoadingLyrics = false;
  bool _lyricsUsedCounterpart = false;
  // Deferred lyrics for incoming track while outgoing crossfade song finishes
  String? _pendingLyricsTrackId;
  int? _pendingLyricsToken;
  List<Map<String, dynamic>> _pendingLyricsLines = [];
  List<String> _pendingLyricsCredits = [];
  List<int> _pendingLyricTimes = [];
  bool _pendingLyricsSynced = false;
  bool _pendingLyricsReady = false;
  static const int _lyricLeadMs = 150;

  // Sleep timer
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  bool _sleepAtEndOfTrack = false;

  // Early-skip data saver timers
  Timer? _prefetchDebounceTimer;
  Timer? _startupWatchdogTimer;
  Timer? _lyricsFetchTimer;
  int? _lyricsFetchingToken;
  int? _lyricsCompletedToken;
  Timer? _radioDebounceTimer;
  bool _hasPrefetchedNext = false;

  void _cancelEarlyTimers() {
    _prefetchDebounceTimer?.cancel();
    _prefetchDebounceTimer = null;
    _startupWatchdogTimer?.cancel();
    _startupWatchdogTimer = null;
    _lyricsFetchTimer?.cancel();
    _lyricsFetchTimer = null;
    _radioDebounceTimer?.cancel();
    _radioDebounceTimer = null;
  }

  static bool _isLocalDeviceTrack(Track? t) =>
      t != null && (t.source == 'local' || t.id.startsWith('device_'));

  /// Immediately triggers lyrics loading (e.g. when user opens lyrics sheet/tab)
  void requestLyricsNow() {
    if (_holdingCrossfadeLyrics) {
      return;
    }
    _lyricsFetchTimer?.cancel();
    _lyricsFetchTimer = null;
    final track = _currentTrack;
    if (track == null ||
        _isLocalDeviceTrack(track) ||
        _lyricsLines.isNotEmpty) {
      return;
    }
    final isVid =
        track.isVideo ||
        Track.detectIsVideo(track.title, track.album, coverUrl: track.coverUrl);
    final cp =
        _counterpartCache['${track.id}:v'] ?? counterpartTrackNotifier.value;
    final audioCounterpart = (isVid && cp != null && !cp.isVideo) ? cp : null;
    final token = _playToken;
    if (_lyricsFetchingToken == token || _lyricsCompletedToken == token) {
      if (audioCounterpart != null && !_lyricsUsedCounterpart) {
        // Retry once with resolved audio counterpart
      } else {
        return;
      }
    }
    Future.microtask(() {
      if (_holdingCrossfadeLyrics) return;
      if (_currentTrack?.id == track.id &&
          token == _playToken &&
          _lyricsLines.isEmpty &&
          _lyricsFetchingToken != token) {
        unawaited(
          _loadLyricsForTrack(
            track,
            token,
            audioCounterpart: audioCounterpart,
            userRequested: true,
            forceRetry: audioCounterpart != null && !_lyricsUsedCounterpart,
          ),
        );
      }
    });
  }

  // Studio FX Engine Connection
  StudioFxState? _fxState;
  QueueState? _queueState;
  int _prefetchGen = 0;

  QueueState? get queueState => _queueState;
  StudioFxState? get fxState => _fxState;

  FxEngine get fxEngine => _audioPlayer;

  void attachStudioFx(StudioFxState fx) {
    if (_fxState == fx) return;
    _fxState = fx;
    fx.attachEngine(_audioPlayer);
  }

  void attachQueue(QueueState queue) {
    if (_queueState == queue) return;
    _queueState?.removeListener(_onQueueStateChanged);
    _queueState = queue;
    queue.addListener(_onQueueStateChanged);
    if (_currentTrack != null && queue.current == null) {
      queue.syncCurrent(_currentTrack);
    }
    if (_currentTrack != null) {
      _prefetchNext();
    }
  }

  void _onQueueStateChanged() {
    final q = _queueState;
    if (q != null) {
      _autoplay = q.autoplay;
      _collectionLocked = q.isCollectionLocked;
      _syncInternalQueueFromQueueState();
    }
    if (_currentTrack == null || _isTransitioning || _isAdvancing) return;
    _syncNextAfterQueueMutation();
  }

  /// Keeps [_queue] tail strictly mirrored with [_queueState.upNext] so removed
  /// or replaced upcoming tracks are never retained in fallback lists or UI getters.
  void _syncInternalQueueFromQueueState() {
    final q = _queueState;
    if (q == null) return;
    final up = q.upNext.map((e) => e.track).toList();
    if (_queue.isEmpty) {
      if (q.current != null) {
        _queue = [q.current!, ...up];
        _currentIndex = 0;
      }
      return;
    }
    final safeIdx = _currentIndex.clamp(0, _queue.length - 1);
    final curId = _queue[safeIdx].id;
    if (q.current != null && q.current!.id == curId) {
      final keepCount = safeIdx + 1;
      if (_queue.length > keepCount) {
        _queue.removeRange(keepCount, _queue.length);
      }
      _queue.addAll(up);
      _currentIndex = safeIdx;
    }
  }

  /// Synchronously invalidates any prefetched/preloaded/armed crossfade for an
  /// outdated next song whenever upcoming queue entries change or are replaced.
  void _invalidateNextTransition({bool forceResetDue = true}) {
    _prefetchGen++;
    _lastPrefetchedNextKey = '__none__';
    _hasPrefetchedNext = false;
    unawaited(_audioPlayer.setNext(null));
    if (forceResetDue) {
      unawaited(_audioPlayer.resetCrossfadeDue());
    }
    if (!_previewActive) {
      final xfSession = CrossfadeController.instance.session.value;
      // If crossfade armed/previewed away from a track that is still our active track,
      // disarm it cleanly so it never transitions to an old removed song.
      if (xfSession != null &&
          _currentTrack != null &&
          xfSession.from.id == _currentTrack!.id) {
        _crossfadingToNext = false;
        _armedCrossfadeStyle = null;
        CrossfadeController.instance.end();
        unawaited(_audioPlayer.cancelCrossfade(keepOutgoingIfUnstarted: true));
      } else if (_crossfadingToNext && xfSession == null) {
        _crossfadingToNext = false;
        _armedCrossfadeStyle = null;
      }
    }
  }

  /// Re-evaluates the upcoming next track after a queue mutation and cancels
  /// stale ExoPlayer / crossfade preloads when the next track changed.
  void _syncNextAfterQueueMutation() {
    final next = _peekNext();
    final nextKey = next != null ? '${next.id}:${next.isVideo}' : '__none__';
    if (nextKey != _lastPrefetchedNextKey) {
      _invalidateNextTransition(forceResetDue: true);
    }
    if (_currentTrack != null && _isPlaying && !_interruptedByAudioFocus) {
      _prefetchNext();
    }
  }

  void _onStudioFxChanged() {
    // Handled natively by ExoPlayer AudioProcessor in ZenFxProcessor
  }

  // ---- Getters ------------------------------------------------------------------
  @override
  Track? get currentTrack => _currentTrack;
  @override
  bool get isPlaying => _isPlaying;
  @override
  bool get isBuffering => _isBuffering;
  bool get isShuffle => _queueState?.shuffle ?? _isShuffle;
  @override
  bool get shuffle => _queueState?.shuffle ?? _isShuffle;
  bool get autoplay => _queueState?.autoplay ?? _autoplay;
  ZenifyRepeatMode get repeatMode => _queueState?.repeatMode ?? _repeatMode;
  @override
  RepeatMode get repeat => _queueState?.repeatMode ?? _repeatMode;
  @override
  Duration get duration => _duration;
  @override
  ValueListenable<Duration> get position => positionNotifier;
  @override
  double get volume => volumeNotifier.value;
  List<Track> get queue => _queue;
  int get currentIndex => _currentIndex;
  String? get lastError => _lastError;

  /// Tracks after the current one (the "Up Next" list).
  List<Track> get upNext => _queue.length > _currentIndex + 1
      ? _queue.sublist(_currentIndex + 1)
      : const [];

  /// Where the Autoplay section starts inside [queue], or null.
  int? get autoplayStartIndex => _autoplayStartIndex;

  /// Recently played, newest first.
  List<Track> get history => List.unmodifiable(_history);

  @override
  bool get hasNext {
    if (_repeatMode == ZenifyRepeatMode.all) return true;
    if (_queueState != null) {
      return _queueState!.hasNext || _autoplay;
    }
    return _currentIndex < _queue.length - 1 || _autoplay;
  }

  @override
  bool get hasPrevious {
    if (_repeatMode == ZenifyRepeatMode.all) return true;
    if (_queueState != null) {
      return _queueState!.hasPrevious;
    }
    return _currentIndex > 0;
  }

  String? get lyricsTrackId => _lyricsTrackId ?? _currentTrack?.id;
  List<Map<String, dynamic>> get lyricsLines => _lyricsLines;
  List<Map<String, dynamic>> get crossfadeLyricsPreview =>
      _holdingCrossfadeLyrics &&
          _pendingLyricsReady &&
          _pendingLyricsToken == _playToken &&
          _pendingLyricsTrackId == _currentTrack?.id
      ? _pendingLyricsLines
      : const [];
  bool get isLoadingLyrics => _isLoadingLyrics;
  bool get hasLyrics => _lyricsLines.isNotEmpty;
  bool get lyricsSynced => _lyricsSynced;
  List<String> get lyricsCredits => _lyricsCredits;

  Set<String> get lovedIds =>
      LibraryStore.instance.likedTracks.map((t) => t.id).toSet();
  bool isLoved(Track t) => t.isLocal ? DeviceMediaService.instance.isFavorite(t.id) : LibraryStore.instance.isLiked(t);
  @override
  bool isFavorite(Track track) => isLoved(track);

  DateTime? get sleepEndsAt => _sleepEndsAt;
  bool get sleepAtEndOfTrack => _sleepAtEndOfTrack;
  bool get sleepTimerActive => _sleepEndsAt != null || _sleepAtEndOfTrack;

  /// Frame-accurate position estimate. Engine position events arrive roughly
  /// every 200ms, so a Ticker-driven scrubber should read this each frame to
  /// get a perfectly smooth bar at 60/120Hz.
  Duration get livePosition {
    final base =
        isRoomAudioActive ? roomPositionNotifier.value : positionNotifier.value;
    if (!_isPlaying || _isScrubbing || _isBuffering) return base;
    final estimate = _lastReportedPosition + _sinceReport.elapsed;
    return estimate > _duration ? _duration : estimate;
  }

  // ---- Engine wiring ------------------------------------------------------------
  void _initAudioPlayer() {
    unawaited(
      _audioPlayer.setNormalizeVolume(SettingsState.instance.normalizeVolume),
    );
    unawaited(_audioPlayer.setMono(SettingsState.instance.monoAudio));
    _subs.add(_audioPlayer.onCrossfadeDueMedia.listen(_onCrossfadeDue));
    _subs.add(
      _audioPlayer.onCrossfadeClock.listen((sample) {
        CrossfadeController.instance.syncNativeClock(
          elapsedMs: sample.elapsedMs,
          outgoingMs: sample.outMs,
          outgoingRate: sample.outRate,
        );
      }),
    );
    _subs.add(
      _audioPlayer.onCrossfade.listen((e) {
        if (e.phase == 'start') {
          if (_previewActive) _previewXfStarted = true;
          CrossfadeController.instance.onNativeStart(e.ms);
        } else {
          CrossfadeController.instance.end();
          if (e.phase == 'end' && _previewActive && _previewXfStarted) {
            _previewTimer?.cancel();
            _previewTimer = Timer(
              const Duration(seconds: XfPreview.kTail),
              stopCrossfadePreview,
            );
          }
        }
      }),
    );
    unawaited(
      _audioPlayer.setCrossfade(
        SettingsState.instance.crossfadeSeconds * 1000,
        SettingsState.instance.crossfadeStyle,
      ),
    );
    _subs.add(_audioPlayer.onPlayerStateChanged.listen(_onEngineState));
    _subs.add(
      _audioPlayer.onBufferingChanged.listen((b) {
        if (_isBuffering != b) {
          _isBuffering = b;
          notifyListeners();
        }
      }),
    );
    _subs.add(_audioPlayer.onPositionChanged.listen(_onEnginePosition));
    _subs.add(
      _audioPlayer.onDurationChanged.listen((d) {
        if (d > Duration.zero && d != _duration) {
          _duration = d;
          final cur = _currentTrack;
          final realSec = d.inSeconds;
          if (cur != null && realSec > 0 && cur.durationSeconds != realSec) {
            final updated = cur.copyWith(durationSeconds: realSec);
            if (_history.isNotEmpty && _history.first.id == updated.id) {
              _history[0] = updated;
            }
            if (cur.durationSeconds <= 0 ||
                cur.durationSeconds == 210 ||
                cur.durationSeconds == 240) {
              _currentTrack = updated;
              if (_currentIndex >= 0 &&
                  _currentIndex < _queue.length &&
                  _queue[_currentIndex].id == updated.id) {
                _queue[_currentIndex] = updated;
              }
              if (_holdingCrossfadeLyrics) {
                if (_pendingLyricsLines.isEmpty &&
                    !_pendingLyricsReady &&
                    _lyricsCompletedToken != _playToken &&
                    _lyricsFetchingToken != _playToken) {
                  unawaited(
                    _loadLyricsForTrack(
                      updated,
                      _playToken,
                      forceRetry: true,
                      deferredToPending: true,
                    ),
                  );
                }
              } else if (_lyricsLines.isEmpty &&
                  _lyricsCompletedToken == _playToken &&
                  _lyricsFetchingToken != _playToken) {
                unawaited(
                  _loadLyricsForTrack(updated, _playToken, forceRetry: true),
                );
              }
            }
          }
          final pv = previewNotifier.value;
          if (_previewActive &&
              !_previewXfStarted &&
              pv != null &&
              cur != null &&
              cur.id == pv.from.id &&
              CrossfadeController.instance.session.value == null &&
              realSec > 0) {
            final newStartSec = math.max(
              0,
              realSec - (pv.xf + XfPreview.kLead),
            );
            if ((pv.startSec - newStartSec).abs() >= 2) {
              final newLead = (realSec - newStartSec - pv.xf)
                  .clamp(0, XfPreview.kLead)
                  .toDouble();
              previewNotifier.value = XfPreview(
                from: cur.copyWith(durationSeconds: realSec),
                to: pv.to,
                startSec: newStartSec,
                lead: newLead,
                xf: pv.xf,
                style: pv.style,
                reason: pv.reason,
              );
              final targetPos = Duration(seconds: newStartSec);
              _seekTarget = targetPos;
              _seekGuardUntil = DateTime.now().add(
                const Duration(milliseconds: 450),
              );
              _setPosition(targetPos);
              unawaited(_audioPlayer.resetCrossfadeDue());
              unawaited(_audioPlayer.seek(targetPos));
              _previewTimer?.cancel();
              _previewTimer = Timer(
                Duration(
                  seconds: pv.xf * 2 + XfPreview.kLead + XfPreview.kTail + 25,
                ),
                stopCrossfadePreview,
              );
            }
          }
          notifyListeners();
        }
      }),
    );
    _subs.add(_audioPlayer.onPlayerComplete.listen((_) => _onComplete()));
    _subs.add(
      _audioPlayer.onAutoTransition.listen((id) => _onAutoTransition(id)),
    );
    _subs.add(
      _audioPlayer.onVideoSizeHint.listen((hint) {
        if (hint.width > 0 && hint.height > 0) {
          final ar = hint.width / hint.height;
          videoAspectNotifier.value = ar;
          if (videoSizeNotifier.value.width <= 0 ||
              videoSizeNotifier.value.height <= 0) {
            videoSizeNotifier.value = Size(
              hint.width.toDouble(),
              hint.height.toDouble(),
            );
          }
          if (videoTextureIdNotifier.value == null) {
            unawaited(_ensureVideoTexturePrepared());
          }
        }
      }),
    );
    _subs.add(
      _audioPlayer.onVideoSizeChanged.listen((sz) {
        if (sz.width > 0 && sz.height > 0) {
          videoSizeNotifier.value = Size(
            sz.width.toDouble(),
            sz.height.toDouble(),
          );
          final ar = sz.width / sz.height;
          videoAspectNotifier.value = ar;
          if (videoTextureIdNotifier.value == null) {
            unawaited(_ensureVideoTexturePrepared());
          }
        }
      }),
    );
    _subs.add(
      _audioPlayer.onVideoUnavailable.listen((_) {
        if (_isLocalDeviceTrack(_currentTrack) ||
            (_currentTrack != null &&
                DownloadService.instance.getLocalVideoPath(_currentTrack!.id) !=
                    null)) {
          return;
        }
        videoTextureIdNotifier.value = null;
        videoSizeNotifier.value = Size.zero;
        videoAspectNotifier.value = null;
        notifyListeners();
      }),
    );
    _subs.add(
      _audioPlayer.onVideoTextureId.listen((tid) {
        if (!_background && tid >= 0) {
          videoTextureIdNotifier.value = tid;
        }
      }),
    );
    _subs.add(_audioPlayer.onError.listen(_onEngineError));
    unawaited(
      _audioPlayer.getSystemVolume().then((v) {
        if (_lastSysVolDragAt == null) {
          systemVolumeNotifier.value = v;
        }
      }),
    );
    _subs.add(
      _audioPlayer.onSystemVolumeChanged.listen((v) {
        final dragAt = _lastSysVolDragAt;
        if (dragAt != null &&
            DateTime.now().difference(dragAt) <
                const Duration(milliseconds: 350)) {
          return;
        }
        systemVolumeNotifier.value = v;
      }),
    );
    _subs.add(_audioPlayer.onAudioFocusChanged.listen(_onAudioFocus));
    CrossfadeController.instance.session.addListener(
      _onCrossfadeSessionChanged,
    );
    CrossfadeController.instance.outPosition.addListener(
      _onCrossfadeOutPosition,
    );
  }

  bool get _holdingCrossfadeLyrics {
    final xf = CrossfadeController.instance.session.value;
    if (xf == null) return false;
    return _pendingLyricsToken != null ||
        (_lyricsTrackId != null && _lyricsTrackId != _currentTrack?.id) ||
        _lyricsTrackId == xf.from.id;
  }

  void _clearPendingLyrics() {
    _pendingLyricsTrackId = null;
    _pendingLyricsToken = null;
    _pendingLyricsLines = [];
    _pendingLyricsCredits = [];
    _pendingLyricTimes = [];
    _pendingLyricsSynced = false;
    _pendingLyricsReady = false;
  }

  void _onCrossfadeOutPosition() {
    if (!_holdingCrossfadeLyrics) {
      return;
    }
    _updateLyricIndex(CrossfadeController.instance.outPosition.value);
  }

  void _onCrossfadeSessionChanged() {
    if (CrossfadeController.instance.session.value == null) {
      _commitPendingLyrics();
    }
  }

  void _commitPendingLyrics() {
    final token = _pendingLyricsToken;
    if (token == null) return;
    if (token != _playToken) {
      _clearPendingLyrics();
      return;
    }
    final nextId = _pendingLyricsTrackId ?? _currentTrack?.id;
    final ready = _pendingLyricsReady;
    final lines = _pendingLyricsLines;
    final credits = _pendingLyricsCredits;
    final times = _pendingLyricTimes;
    final synced = _pendingLyricsSynced;
    _clearPendingLyrics();

    _lyricsTrackId = nextId;
    if (ready) {
      _lyricsLines = lines;
      _lyricsCredits = credits;
      _lyricTimes = times;
      _lyricsSynced = synced;
      _isLoadingLyrics = false;
      _lyricsCompletedToken = token;
      _updateLyricIndex(livePosition);
    } else {
      _lyricsLines = [];
      _lyricsCredits = [];
      _lyricTimes = [];
      _lyricsSynced = false;
      _isLoadingLyrics = _lyricsFetchingToken == token;
      lyricIndexNotifier.value = -1;
    }
    notifyListeners();
  }

  void _onAudioFocus(({String state, int positionMs}) event) {
    if (event.state == 'ducked' || event.state == 'unducked') {
      // Notification ducking lowers volume transiently in native ExoPlayer without
      // interrupting playback, seekbar progress, or play/pause controls.
      _interruptedByAudioFocus = false;
      return;
    }
    if (event.state == 'interrupted') {
      _interruptedByAudioFocus = true;
      _isTransitioning = false;
      _pausing = false;
      _isBuffering = false;
      _rampToken++;
      _prefetchDebounceTimer?.cancel();
      _prefetchDebounceTimer = null;
      _radioDebounceTimer?.cancel();
      _radioDebounceTimer = null;
      if (event.positionMs >= 0 && !_isScrubbing) {
        final frozen = _clampPosition(Duration(milliseconds: event.positionMs));
        positionNotifier.value = frozen;
        _lastReportedPosition = frozen;
        if (!_holdingCrossfadeLyrics) {
          _updateLyricIndex(frozen);
        }
      }
      if (_isPlaying) {
        _isPlaying = false;
        CrossfadeController.instance.setPlaying(false);
        ListeningTrackerService.instance.onPlaybackStateChanged(false);
      }
      notifyListeners();
    } else if (event.state == 'resumed') {
      _interruptedByAudioFocus = false;
      _isTransitioning = false;
      _pausing = false;
      _isBuffering = false;
      if (event.positionMs >= 0 && !_isScrubbing) {
        final pos = _clampPosition(Duration(milliseconds: event.positionMs));
        positionNotifier.value = pos;
        _lastReportedPosition = pos;
        if (!_holdingCrossfadeLyrics) {
          _updateLyricIndex(pos);
        }
      }
      if (!_isPlaying) {
        _isPlaying = true;
        CrossfadeController.instance.setPlaying(true);
        ListeningTrackerService.instance.onPlaybackStateChanged(true);
      }
      if (_appliedVolume < volumeNotifier.value * 0.9) {
        unawaited(_applyVolume(volumeNotifier.value));
      }
      if (_fadeVolume < 0.99) {
        unawaited(_applyFadeVolume(1.0));
      }
      if (_currentTrack?.isVideo == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_restoreVideoSurfaceAndViewport());
      }
      notifyListeners();
    }
  }

  void _onEngineError(String message) {
    if (_pausing) return;
    _isTransitioning = false;
    if (kDebugMode) {
      debugPrint('[PlayerState] Native engine playback error: $message');
    }
    final track = _currentTrack;
    if (track != null && !_isRecoveringError) {
      unawaited(_recoverFromEngineError(track, _playToken, message));
      return;
    }
    _crossfadingToNext = false;
    CrossfadeController.instance.end();
    _isPlaying = false;
    _isBuffering = false;
    _lastError = 'Playback error: $message';
    notifyListeners();
  }

  Future<void> _recoverFromEngineError(
    Track track,
    int token,
    String message,
  ) async {
    _startupWatchdogTimer?.cancel();
    _startupWatchdogTimer = null;
    final attemptKey = '${track.id}:$token';
    if (_recoveryAttemptKey != attemptKey) {
      _recoveryAttemptKey = attemptKey;
      _recoveryStage = 0;
    }
    if (_recoveryStage >= 2) {
      await _skipAfterErrorOrStop(track, token, message);
      return;
    }
    _isRecoveringError = true;
    _isBuffering = true;
    notifyListeners();

    try {
      if (_fadeVolume < 0.99) {
        unawaited(_applyFadeVolume(1.0));
      }
      final resumePosMs = livePosition.inMilliseconds;
      final canResumeAtOffset =
          _lastReportedPosition > const Duration(seconds: 2) &&
          resumePosMs > 2000 &&
          (_duration.inMilliseconds <= 10000 ||
              resumePosMs < (_duration.inMilliseconds - 5000));

      if (_recoveryStage == 0) {
        _recoveryStage = 1;
        final recovered = await _playViaResolver(
          track,
          token,
          startMs: canResumeAtOffset ? resumePosMs : null,
          forceRefresh: true,
        ).timeout(const Duration(seconds: 5), onTimeout: () => false);
        if (token != _playToken) return;
        if (recovered) {
          _isPlaying = true;
          _isBuffering = true;
          _lastError = null;
          notifyListeners();
          return;
        }
      }

      if (_recoveryStage == 1) {
        _recoveryStage = 2;
        final videoId = track.id.replaceFirst('yt-', '').trim();
        if (await _playViaServerProxy(
          track,
          videoId,
          token,
          startMs: canResumeAtOffset ? resumePosMs : null,
        )) {
          if (token != _playToken) return;
          _isPlaying = true;
          _isBuffering = true;
          _lastError = null;
          notifyListeners();
          return;
        }
      }

      await _skipAfterErrorOrStop(track, token, message);
    } finally {
      _isRecoveringError = false;
    }
  }

  Future<void> _skipAfterErrorOrStop(
    Track track,
    int token,
    String message,
  ) async {
    if (token != _playToken) return;
    final hasMore =
        (_queueState?.hasNext ?? false) ||
        (_queueState?.autoplay == true) ||
        _currentIndex < _queue.length - 1;
    if (hasMore && _consecutiveErrorCount < 3) {
      _consecutiveErrorCount++;
      await advance(reason: AdvanceReason.trackCompleted);
      return;
    }
    _crossfadingToNext = false;
    CrossfadeController.instance.end();
    _isPlaying = false;
    _isBuffering = false;
    _lastError = 'Unable to play "${track.title}": $message';
    notifyListeners();
  }

  void _onEngineState(ap.PlayerState state) {
    if (state == ap.PlayerState.completed) {
      return; // handled by onPlayerComplete
    }
    final playing = state == ap.PlayerState.playing;
    // If the engine paused or stopped externally (audio focus loss, headphones unplugged, phone call),
    // never ignore it even if transitioning or pausing.
    if (!playing) {
      _isTransitioning = false;
      _pausing = false;
      _isBuffering = false;
      _startupWatchdogTimer?.cancel();
      _startupWatchdogTimer = null;
      _prefetchDebounceTimer?.cancel();
      _prefetchDebounceTimer = null;
      _radioDebounceTimer?.cancel();
      _radioDebounceTimer = null;
    } else if (_isTransitioning || _pausing) {
      return;
    } else {
      _interruptedByAudioFocus = false;
    }
    if (_isPlaying != playing) {
      _isPlaying = playing;
      CrossfadeController.instance.setPlaying(playing);
      ListeningTrackerService.instance.onPlaybackStateChanged(playing);
      notifyListeners();
    }
  }

  String? _offlineHistoryPending;
  void _onEnginePosition(Duration pos) {
    if (_isScrubbing) return;
    if (_isTransitioning) {
      if (pos > Duration.zero && !_pausing) {
        _isTransitioning = false;
      } else {
        return;
      }
    }

    // Drop stale events that arrive right after a seek.
    final target = _seekTarget;
    if (target != null) {
      final guarded = DateTime.now().isBefore(_seekGuardUntil);
      if (guarded && (pos - target).abs() > const Duration(seconds: 1)) return;
      _seekTarget = null;
    }

    _setPosition(pos);
    final local = _currentTrack;
    if (!_previewActive && _isPlaying && local != null && local.isLocal &&
        _offlineHistoryPending == local.id && pos >= Duration(seconds: math.min(3, local.durationSeconds))) {
      _offlineHistoryPending = null;
      unawaited(DeviceMediaService.instance.recordLocalPlay(local));
    }
    if (pos > const Duration(seconds: 2) && _isPlaying) {
      _consecutiveErrorCount = 0;
      _recoveryAttemptKey = null;
      _recoveryStage = 0;
    }
    if (pos > Duration.zero) {
      _startupWatchdogTimer?.cancel();
      _startupWatchdogTimer = null;
    }
    if (_isBuffering && pos > Duration.zero) {
      _isBuffering = false;
      notifyListeners();
    }
  }

  /// Re-synchronizes elapsed position & duration directly from the native player.
  Future<void> syncPositionNow() async {
    if (_isScrubbing || _currentTrack == null) return;
    final snap = await _audioPlayer.getPosition();
    if (snap == null) return;
    if (snap.durationMs > 0) {
      final d = Duration(milliseconds: snap.durationMs);
      if (d != _duration) {
        _duration = d;
        notifyListeners();
      }
    }
    if (!_isScrubbing && snap.positionMs >= 0) {
      final pos = Duration(milliseconds: snap.positionMs);
      if ((pos - positionNotifier.value).abs() >
          const Duration(milliseconds: 120)) {
        _setPosition(pos);
      }
    }
  }

  Future<void> _onComplete() async {
    if (_roomPlaybackLocked) return;
    await advance(reason: AdvanceReason.trackCompleted);
  }

  Future<void> _onAutoTransition(String mediaId) async {
    if (_roomPlaybackLocked) return;
    await advance(
      reason: AdvanceReason.trackCompleted,
      autoTransitionMediaId: mediaId,
    );
  }

  void _setPosition(Duration pos) {
    if (_roomPlaybackLocked && _roomCurrentTrack != null) {
      roomPositionNotifier.value = pos;
    } else {
      positionNotifier.value = pos;
    }
    _lastReportedPosition = pos;
    _sinceReport
      ..reset()
      ..start();
    if (!_holdingCrossfadeLyrics) {
      _updateLyricIndex(pos);
    }

    // If track has been playing for >= 12s, ensure next track is prefetched for gapless transition
    if (!_hasPrefetchedNext &&
        _isPlaying &&
        !_interruptedByAudioFocus &&
        pos.inSeconds >= 12 &&
        _currentTrack != null) {
      _hasPrefetchedNext = true;
      _prefetchNext();
    }
  }

  Track? _peekNext() {
    final queue = _queueState;
    if (queue != null && queue.hasNext && queue.upNext.isNotEmpty) {
      return queue.upNext.first.track;
    }
    return _currentIndex + 1 < _queue.length ? _queue[_currentIndex + 1] : null;
  }

  void _onCrossfadeDue(String nativeMediaId) {
    final track = _currentTrack;
    final next = _peekNext();
    if (track == null || next == null || !_canCrossfade()) return;
    final mediaId = track.id.replaceFirst('yt-', '').trim();
    final localPath = DownloadService.instance.getLocalAudioPath(track.id);
    if (nativeMediaId.isNotEmpty &&
        nativeMediaId != mediaId &&
        nativeMediaId != track.id &&
        nativeMediaId != track.streamUrl &&
        nativeMediaId != localPath &&
        (localPath == null || nativeMediaId != 'file://$localPath')) {
      return;
    }
    final resolvedFrom = (track.durationSeconds <= 0 && _duration.inSeconds > 0)
        ? track.copyWith(durationSeconds: _duration.inSeconds)
        : track;
    final s = SettingsState.instance;
    final pick = AutoCrossfade.resolve(
      from: resolvedFrom,
      to: next,
      setting: s.crossfadeStyle,
      seconds: s.crossfadeSeconds,
      allowFx: s.crossfadeAutoFx,
      disabledStyles: s.disabledAutoCrossfadeStyles,
    );
    if (kDebugMode) {
      debugPrint(
        '[Crossfade] ${resolvedFrom.title} -> ${next.title}: setting=${s.crossfadeStyle} pick=${pick.nativeId} (${pick.reason})',
      );
    }
    _crossfadingToNext = true;
    _armedCrossfadeStyle = pick.nativeId;
    _armedCrossfadeTarget = next.id;
    CrossfadeController.instance.arm(
      from: resolvedFrom,
      pos: livePosition,
      duration: _duration,
      style: pick.style,
      ms: s.crossfadeSeconds * 1000,
    );
    unawaited(advance(reason: AdvanceReason.trackCompleted));
  }

  bool _canCrossfade() {
    if (SettingsState.instance.crossfadeSeconds <= 0) return false;
    if (_isAdvancing ||
        _isTransitioning ||
        _crossfadingToNext ||
        !_isPlaying ||
        _isScrubbing)
      return false;
    if (_sleepAtEndOfTrack || repeatMode == RepeatMode.one || isCurrentVideo)
      return false;
    final last = _lastTransitionHandled;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(milliseconds: 800)) {
      return false;
    }
    final next = _peekNext();
    return next != null &&
        !next.isVideo &&
        !Track.detectIsVideo(next.title, next.album, coverUrl: next.coverUrl);
  }

  /// Audio-only preview through the REAL engine:
  /// last (X + 5)s of [from] -> X s crossfade -> 5 s of [to]. Queue is restored after.
  Future<void> startCrossfadePreview(Track from, Track to) async {
    final s = SettingsState.instance;
    var sec = s.crossfadeSeconds;
    if (sec <= 0) {
      sec = 6;
      s.setCrossfadeSeconds(6);
    }
    if (_previewActive || from.id == to.id || from.isVideo || to.isVideo)
      return;
    if (!_previewActive && _currentTrack != null) {
      _snap = _PreviewSnap(
        List.of(_queue),
        _currentIndex,
        livePosition.inMilliseconds,
        _isPlaying,
        _collectionLocked,
      );
    }
    _previewTimer?.cancel();
    _previewXfStarted = false;
    _previewActive = true;
    CrossfadeController.instance.end();

    final dur = from.durationSeconds;
    final startSec = math.max(0, dur - (sec + XfPreview.kLead));
    final lead = (dur - startSec - sec).clamp(0, XfPreview.kLead).toDouble();
    final pick = AutoCrossfade.resolve(
      from: from,
      to: to,
      setting: s.crossfadeStyle,
      seconds: sec,
      allowFx: s.crossfadeAutoFx,
      disabledStyles: s.disabledAutoCrossfadeStyles,
    );
    previewNotifier.value = XfPreview(
      from: from,
      to: to,
      startSec: startSec,
      lead: lead,
      xf: sec,
      style: pick.style,
      reason: pick.reason,
    );

    await setQueue(
      [from, to],
      startIndex: 0,
      shuffle: false,
      collectionLocked: true,
      startMs: startSec * 1000,
    );
    if (!_previewActive ||
        previewNotifier.value?.from.id != from.id ||
        previewNotifier.value?.to.id != to.id)
      return;
    // safety net: preview can never run forever
    _previewTimer = Timer(
      Duration(seconds: sec * 2 + XfPreview.kLead + XfPreview.kTail + 25),
      stopCrossfadePreview,
    );
  }

  Future<void> stopCrossfadePreview() async {
    if (!_previewActive || previewNotifier.value == null) return;
    _previewTimer?.cancel();
    previewNotifier.value = null;
    CrossfadeController.instance.end();
    final snap = _snap;
    _snap = null;
    if (snap == null || snap.queue.isEmpty) {
      await _endOfQueue();
    } else {
      await setQueue(
        snap.queue,
        startIndex: snap.index,
        shuffle: false,
        collectionLocked: snap.locked,
        startMs: snap.posMs,
      );
      if (!snap.playing) await pause();
    }
    _previewActive =
        false; // cleared last so the restore isn't logged as a play either
  }

  // ---- Queue ----------------------------------------------------------------------

  /// Replace the queue and start playing. If [shuffle] is null the current
  /// shuffle setting is kept (like Apple Music).
  /// When [collectionLocked] is true (default), playback strictly stays inside
  /// [tracks] and never injects external Radio Mix / autoplay tracks.
  void _notifyRoomPlaybackLocked() {
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'room_playback_locked',
        title: 'Room Together Active',
        body: 'Leave the room to play personal music',
      ),
    );
  }

  Future<void> setQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool? shuffle,
    bool collectionLocked = true,
    PlaybackContext? context,
    int? startMs,
  }) async {
    if (_roomPlaybackLocked) {
      _notifyRoomPlaybackLocked();
      return;
    }
    if (tracks.isEmpty) return;
    final localQueue = tracks[startIndex.clamp(0, tracks.length - 1)].isLocal;
    if (tracks.any((t) => t.isLocal != localQueue)) return;
    if (localQueue) {
      collectionLocked = true;
      context = PlaybackContext(type: PlaybackContextType.library, id: 'device_collection', tracks: tracks, startTrack: tracks[startIndex.clamp(0, tracks.length - 1)]);
    }
    _mixToken++;
    _lastTransitionHandled = null;
    _cancelEarlyTimers();
    _crossfadingToNext = false;
    _armedCrossfadeStyle = null;
    _clearPendingLyrics();
    if (!_previewActive) {
      CrossfadeController.instance.end();
    }
    _collectionLocked = collectionLocked;
    _autoplay = !collectionLocked;
    _autoplayStartIndex = null;
    _lastPrefetchedNextKey = '__none__';
    _hasPrefetchedNext = false;
    unawaited(_audioPlayer.setNext(null));
    unawaited(_audioPlayer.resetCrossfadeDue());

    final ctx =
        context ??
        PlaybackContext(
          type: collectionLocked
              ? PlaybackContextType.album
              : PlaybackContextType.queueOnly,
          id: 'ctx_${DateTime.now().millisecondsSinceEpoch}',
          tracks: tracks,
          startTrack: tracks[startIndex.clamp(0, tracks.length - 1)],
        );

    final doShuffle = shuffle ?? (_queueState?.shuffle ?? _isShuffle);
    _isShuffle = doShuffle;

    _originalQueue = List.of(tracks);
    _queue = List.of(tracks);
    _consecutivePlayNextCount = 0;
    _currentIndex = startIndex.clamp(0, _queue.length - 1);

    if (_queueState != null) {
      _queueState!.setAutoplay(
        !collectionLocked,
        unlockIfEnabling: !collectionLocked,
      );
      _queueState!.setCollectionLocked(collectionLocked);
      _queueState!.setContext(
        ctx,
        startIndex: startIndex,
        shuffle: doShuffle,
        collectionLocked: collectionLocked,
      );
      final cur = _queueState!.current;
      if (cur != null) {
        await _startCurrentTrack(cur, startMs: startMs);
        return;
      }
    }

    await _startCurrent(startMs: startMs);
  }

  /// The big "Shuffle" button on albums and playlists.
  Future<void> shuffleAll(List<Track> tracks) {
    if (tracks.isEmpty) return Future.value();
    return setQueue(
      tracks,
      startIndex: _rng.nextInt(tracks.length),
      shuffle: true,
      collectionLocked: true,
    );
  }

  /// Play one track. If it is in the queue the queue is kept, otherwise it is
  /// inserted right after the current song.
  Future<void> playTrack(Track track, {bool syncQueue = true}) async {
    if (track.isLocal || _currentTrack?.isLocal == true) {
      if (_currentTrack?.isLocal != track.isLocal || !_queue.any((t) => t.id == track.id)) {
        await setQueue([track], shuffle: false, collectionLocked: true);
        return;
      }
    }
    final isOffline =
        _isLocalDeviceTrack(track) ||
        DownloadService.instance.isDownloaded(track.id) ||
        DownloadService.instance.getLocalAudioPath(track.id) != null;
    if (syncQueue) {
      _queueState?.syncCurrent(track);
      if (!isOffline &&
          !_collectionLocked &&
          (_queueState?.autoplay ?? false)) {
        unawaited(_queueState?.ensureAutoplay());
      }
    }
    final idx = _queue.indexWhere((t) => t.id == track.id);
    if (idx >= 0) {
      _currentIndex = idx;
    } else {
      final at = _queue.isEmpty ? 0 : _currentIndex + 1;
      _queue.insert(at, track);
      _originalQueue.add(track);
      _currentIndex = at;
    }
    await _startCurrent();
  }

  /// "Play Next": insert directly after the current song.
  void playNext(Track track) {
    if (_roomPlaybackLocked) {
      _notifyRoomPlaybackLocked();
      return;
    }
    if (_currentTrack != null && _currentTrack!.isLocal != track.isLocal) return;
    _queueState?.playNext(track);
    if (_queue.isEmpty) {
      setQueue([track]);
      return;
    }
    _queue.insert(_currentIndex + 1, track);
    final cur = _queue[_currentIndex];
    final oi = _originalQueue.indexWhere((t) => t.id == cur.id);
    _originalQueue.insert(oi >= 0 ? oi + 1 : _originalQueue.length, track);
    _syncNextAfterQueueMutation();
    HapticFeedback.lightImpact();
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'play_next_${track.id}_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Playing Next',
        body: IslandNotification.itemTitle(track.title, fallback: track.artist),
        leading: IslandNotification.trackThumb(
          track.coverUrl,
          fallbackIcon: CupertinoIcons.arrow_turn_right_up,
          iconColor: const Color(0xFFE11D48),
        ),
      ),
    );
    notifyListeners();
  }

  /// Sequential "Play Next" queueing (FIFO for Up Next):
  /// 1st swiped song -> inserted as the very next song (#1 Up Next).
  /// 2nd swiped song -> inserted directly after the 1st (#2 Up Next).
  /// 3rd swiped song -> inserted directly after the 2nd (#3 Up Next), etc.
  void enqueuePlayNextSequential(Track track) {
    if (_roomPlaybackLocked) {
      _notifyRoomPlaybackLocked();
      return;
    }
    if (_currentTrack != null && _currentTrack!.isLocal != track.isLocal) return;
    if (_queue.isEmpty) {
      setQueue([track]);
      _consecutivePlayNextCount = 1;
      return;
    }
    final insertIndex = (_currentIndex + 1 + _consecutivePlayNextCount).clamp(
      0,
      _queue.length,
    );
    _queue.insert(insertIndex, track);
    _consecutivePlayNextCount++;

    final cur = _queue[_currentIndex];
    final oi = _originalQueue.indexWhere((t) => t.id == cur.id);
    final origInsertIndex = oi >= 0
        ? (oi + _consecutivePlayNextCount).clamp(0, _originalQueue.length)
        : _originalQueue.length;
    _originalQueue.insert(origInsertIndex, track);

    _queueState?.addToQueue(track);
    _syncNextAfterQueueMutation();

    HapticFeedback.lightImpact();
    final queueTitle = _consecutivePlayNextCount == 1
        ? 'Playing Next'
        : 'Queued (#$_consecutivePlayNextCount in Up Next)';
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'play_next_${track.id}_${DateTime.now().millisecondsSinceEpoch}',
        title: queueTitle,
        body: IslandNotification.itemTitle(track.title, fallback: track.artist),
        leading: IslandNotification.trackThumb(
          track.coverUrl,
          fallbackIcon: CupertinoIcons.arrow_turn_right_up,
          iconColor: const Color(0xFFE11D48),
        ),
      ),
    );
    notifyListeners();
  }

  /// "Play Last": append to the end of Up Next.
  void playLast(Track track) {
    if (_roomPlaybackLocked) {
      _notifyRoomPlaybackLocked();
      return;
    }
    if (_currentTrack != null && _currentTrack!.isLocal != track.isLocal) return;
    _queueState?.addToQueue(track);
    if (_queue.isEmpty) {
      setQueue([track]);
      return;
    }
    _queue.add(track);
    _originalQueue.add(track);
    _syncNextAfterQueueMutation();
    HapticFeedback.lightImpact();
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'add_queue_${track.id}_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Queued',
        body: IslandNotification.itemTitle(track.title, fallback: track.artist),
        leading: IslandNotification.trackThumb(
          track.coverUrl,
          fallbackIcon: CupertinoIcons.text_badge_plus,
          iconColor: const Color(0xFFE11D48),
        ),
      ),
    );
    notifyListeners();
  }

  /// Bulk "Add to Queue": appends all [tracks] and shows a single artwork-free
  /// count notification instead of firing per-song notifications one by one.
  int playLastBatch(
    List<Track> tracks, {
    bool silent = false,
    bool forceBulkNotification = false,
  }) {
    if (tracks.isEmpty) return 0;
    if (tracks.any((t) => t.isLocal != (_currentTrack?.isLocal ?? tracks.first.isLocal))) return 0;
    if (tracks.length == 1 && !forceBulkNotification) {
      if (!silent) {
        playLast(tracks.first);
      } else {
        _queueState?.addToQueue(tracks.first);
        if (_queue.isEmpty) {
          unawaited(setQueue(tracks));
        } else {
          _queue.add(tracks.first);
          _originalQueue.add(tracks.first);
          _syncNextAfterQueueMutation();
          notifyListeners();
        }
      }
      return 1;
    }

    if (_queue.isEmpty) {
      unawaited(setQueue(tracks));
    } else {
      _queueState?.addAll(tracks);
      _queue.addAll(tracks);
      _originalQueue.addAll(tracks);
      _syncNextAfterQueueMutation();
      notifyListeners();
    }

    if (!silent) {
      HapticFeedback.lightImpact();
      final count = tracks.length;
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'add_queue_batch_${DateTime.now().millisecondsSinceEpoch}',
          title: '$count ${count == 1 ? "song" : "songs"} added to queue',
        ),
      );
    }
    return tracks.length;
  }

  /// Starts a Radio Mix from [seed] without restarting playback from 0:00 if
  /// [seed] is already the active track.
  /// Synchronously replaces any stale upcoming songs and disarms pending
  /// crossfades so crossfade follows ONLY the new Radio Mix tracks, matching the
  /// seed song's language, vibe, genre, and audio/video format with fresh variety.
  Future<void> startMix(Track seed, {String? contextHint}) async {
    if (seed.isLocal) {
      await setQueue(DeviceMediaService.instance.buildSmartQueue(seed, isVideo: seed.isVideo), shuffle: false, collectionLocked: true);
      return;
    }
    final mixToken = ++_mixToken;
    _cancelEarlyTimers();

    final seedNorm = seed.id.replaceFirst('yt-', '').trim();
    final curNorm = _currentTrack?.id.replaceFirst('yt-', '').trim() ?? '';
    final isAlreadyCurrent =
        _currentTrack != null &&
        ((seedNorm.isNotEmpty && seedNorm == curNorm) ||
            _currentTrack!.id == seed.id);

    final activeSeed = isAlreadyCurrent ? _currentTrack! : seed;
    final contextLabel = contextHint ?? _queueState?.context?.title;

    // Collect old upcoming IDs/signatures before clearing so refresh gives fresh songs
    final oldUpcoming = _queueState != null
        ? _queueState!.upNext.map((e) => e.track).toList()
        : (_currentIndex + 1 < _queue.length
              ? _queue.sublist(_currentIndex + 1)
              : const <Track>[]);

    _collectionLocked = false;
    _autoplay = true;
    _autoplayStartIndex = isAlreadyCurrent ? (_currentIndex + 1) : 1;

    if (isAlreadyCurrent) {
      // Synchronously replace upcoming queue & cancel stale crossfade/next item
      // BEFORE awaiting network recommendations.
      if (_currentIndex + 1 < _queue.length) {
        _queue.removeRange(_currentIndex + 1, _queue.length);
      }
      final keepIds = _queue.map((t) => t.id).toSet();
      _originalQueue.removeWhere((t) => !keepIds.contains(t.id));
      _queueState?.clearUpcomingForMix(activeSeed);
      _invalidateNextTransition(forceResetDue: true);
      notifyListeners();

      if (!_isPlaying) {
        await resume();
      }
    } else {
      // Switching to a new seed track: wipe old queue & disarm crossfade immediately.
      _crossfadingToNext = false;
      _armedCrossfadeStyle = null;
      if (!_previewActive) {
        CrossfadeController.instance.end();
      }
      _lastPrefetchedNextKey = '__none__';
      _hasPrefetchedNext = false;
      unawaited(_audioPlayer.setNext(null));
      unawaited(_audioPlayer.resetCrossfadeDue());
      _queue = [activeSeed];
      _originalQueue = [activeSeed];
      _currentIndex = 0;
      _queueState?.clearUpcomingForMix(activeSeed);
      await _startCurrent(source: 'mix');
    }

    if (mixToken != _mixToken) return;
    if (seedNorm.isEmpty) return;

    try {
      final activeNorm = activeSeed.id.replaceFirst('yt-', '').trim();
      final removedIds = <String>{
        for (final t in oldUpcoming) ...[
          t.id,
          t.id.replaceFirst('yt-', '').trim(),
        ],
      }..removeWhere((s) => s.isEmpty);
      final removedSigs = <String>{
        for (final t in oldUpcoming)
          SmartQueueEngine.normalizeSignature(t.title, t.artist),
      }..remove('');

      final baseExcludeIds = <String>{
        activeSeed.id,
        if (activeNorm.isNotEmpty) activeNorm,
        ..._playedSessionTrackIds,
        if (_queueState != null)
          ..._queueState!.history.reversed
              .take(SmartQueueWeights.duplicateHistoryWindow)
              .expand(
                (e) => [e.track.id, e.track.id.replaceFirst('yt-', '').trim()],
              ),
      }..removeWhere((s) => s.isEmpty);

      final baseExcludeSigs = <String>{
        SmartQueueEngine.normalizeSignature(
          activeSeed.title,
          activeSeed.artist,
        ),
        if (_queueState != null)
          ..._queueState!.history.reversed
              .take(SmartQueueWeights.duplicateHistoryWindow)
              .map(
                (e) => SmartQueueEngine.normalizeSignature(e.title, e.artist),
              ),
      }..remove('');

      Future<List<Track>> fetchMix(
        Set<String> exIds,
        Set<String> exSigs,
      ) async {
        final provider = mixProvider ?? _queueState?.autoplayProvider;
        if (mixProvider != null) {
          return SmartQueueEngine.filterAndRank(
            candidates: await mixProvider!(activeSeed, exIds, exSigs),
            seed: activeSeed,
            existingIds: exIds,
            existingSignatures: exSigs,
            count: 20,
            randomize: true,
            contextHint: contextLabel,
          );
        }
        final fetched = await SmartQueueEngine.fetchAndRank(
          seed: activeSeed,
          existingIds: exIds,
          existingSignatures: exSigs,
          count: 20,
          randomize: true,
          contextHint: contextLabel,
        );
        if (fetched.isNotEmpty) return fetched;
        if (provider != null) {
          return SmartQueueEngine.filterAndRank(
            candidates: await provider(activeSeed, exIds, exSigs),
            seed: activeSeed,
            existingIds: exIds,
            existingSignatures: exSigs,
            count: 20,
            randomize: true,
            contextHint: contextLabel,
          );
        }
        return const [];
      }

      var fresh = await fetchMix(
        {...baseExcludeIds, ...removedIds},
        {...baseExcludeSigs, ...removedSigs},
      );

      // If strict removal exclusion left too few tracks on a tiny catalog, retry
      // while keeping base session/seed exclusions.
      if (fresh.isEmpty && removedIds.isNotEmpty) {
        fresh = await fetchMix(baseExcludeIds, baseExcludeSigs);
      }

      if (mixToken != _mixToken) return;
      final stillSameSeed =
          _currentTrack != null &&
          (_currentTrack!.id == activeSeed.id ||
              (activeNorm.isNotEmpty &&
                  _currentTrack!.id.replaceFirst('yt-', '').trim() ==
                      activeNorm) ||
              SmartQueueEngine.normalizeSignature(
                    _currentTrack!.title,
                    _currentTrack!.artist,
                  ) ==
                  SmartQueueEngine.normalizeSignature(
                    activeSeed.title,
                    activeSeed.artist,
                  ));
      if (!stillSameSeed || fresh.isEmpty) return;

      // Replace upcoming queue strictly with the fresh Radio Mix tracks
      if (_currentIndex + 1 < _queue.length) {
        _queue.removeRange(_currentIndex + 1, _queue.length);
      }
      _queue.addAll(fresh);
      _originalQueue = List.of(_queue);
      _queueState?.setRadioMixQueue(activeSeed, fresh);

      _syncNextAfterQueueMutation();
      notifyListeners();

      final count = fresh.length;
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'start_mix_${DateTime.now().millisecondsSinceEpoch}',
          title: 'Radio Mix Started',
          body: '$count matching ${count == 1 ? "song" : "songs"} queued',
        ),
      );
    } catch (_) {}
  }

  /// Tap a row in "Playing Next": advance directly to this queue entry.
  Future<void> jumpTo(QueueEntry e) async {
    _invalidateNextTransition(forceResetDue: true);
    _queueState?.jumpTo(e);
    await _startCurrentTrack(e.track);
  }

  /// Tap a row in "History": rewind and play from history.
  Future<void> playFromHistory(QueueEntry e) async {
    _invalidateNextTransition(forceResetDue: true);
    _queueState?.playFromHistory(e);
    await _startCurrentTrack(e.track);
  }

  Future<void> _startCurrentTrack(
    Track track, {
    int? startMs,
    String source = 'manual',
  }) async {
    _currentTrack = track;
    final idx = _queue.indexWhere((t) => t.id == track.id);
    if (idx >= 0) {
      _currentIndex = idx;
    } else {
      final at = _queue.isEmpty ? 0 : _currentIndex + 1;
      _queue.insert(at, track);
      _originalQueue.add(track);
      _currentIndex = at;
    }
    if (!_previewActive && !_isLocalDeviceTrack(track)) {
      unawaited(PassportStore.instance.stampForTrack(track));
    }
    await _startCurrent(startMs: startMs, source: source);
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length || index == _currentIndex) return;
    final removed = _queue.removeAt(index);
    if (index < _currentIndex) _currentIndex--;
    final oi = _originalQueue.indexWhere((t) => t.id == removed.id);
    if (oi >= 0) _originalQueue.removeAt(oi);
    if (_autoplayStartIndex != null && index < _autoplayStartIndex!) {
      _autoplayStartIndex = _autoplayStartIndex! - 1;
    }
    _syncNextAfterQueueMutation();
    notifyListeners();
  }

  /// Reorder with ReorderableListView semantics.
  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (oldIndex < newIndex) newIndex -= 1;
    newIndex = newIndex.clamp(0, _queue.length - 1);
    if (oldIndex == newIndex) return;

    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);

    if (oldIndex == _currentIndex) {
      _currentIndex = newIndex;
    } else if (oldIndex < _currentIndex && newIndex >= _currentIndex) {
      _currentIndex--;
    } else if (oldIndex > _currentIndex && newIndex <= _currentIndex) {
      _currentIndex++;
    }
    _syncNextAfterQueueMutation();
    notifyListeners();
  }

  void clearUpNext() {
    if (_queue.length <= _currentIndex + 1) return;
    _queue.removeRange(_currentIndex + 1, _queue.length);
    final keep = _queue.map((t) => t.id).toSet();
    _originalQueue.removeWhere((t) => !keep.contains(t.id));
    _autoplayStartIndex = null;
    _invalidateNextTransition(forceResetDue: true);
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'queue_clear_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Queue Cleared',
        leading: const Icon(
          CupertinoIcons.clear_circled,
          color: Colors.white70,
          size: 18,
        ),
      ),
    );
    notifyListeners();
  }

  // ---- Transport ------------------------------------------------------------------

  /// Plays a track directly (used by search, library, and Room Together)
  Future<void> playMedia(
    Track track, {
    int? startMs,
    String source = 'manual',
  }) async {
    if (source == 'room') {
      await _playRoomMedia(track, startMs: startMs);
      return;
    }
    if (_roomPlaybackLocked) {
      _notifyRoomPlaybackLocked();
      return;
    }
    if (track.isLocal || _currentTrack?.isLocal == true) {
      if (_currentTrack?.isLocal != track.isLocal || !_queue.any((t) => t.id == track.id)) {
        await setQueue([track], shuffle: false, collectionLocked: true, startMs: startMs);
        return;
      }
    }
    if (source != 'room' && source != 'mix' && _queue.isEmpty) {
      _collectionLocked = true;
      _autoplay = false;
    }
    _currentTrack = track;
    final idx = _queue.indexWhere((t) => t.id == track.id);
    if (idx >= 0) {
      _currentIndex = idx;
    } else {
      final at = _queue.isEmpty ? 0 : _currentIndex + 1;
      _queue.insert(at, track);
      _originalQueue.add(track);
      _currentIndex = at;
    }
    if (!_previewActive && !_isLocalDeviceTrack(track)) {
      unawaited(PassportStore.instance.stampForTrack(track));
    }
    await _startCurrent(startMs: startMs, source: source);
  }

  /// Isolated Room Together playback: never modifies personal [_queue],
  /// [_currentTrack], listening history, or the streaming app MiniPlayer.
  Future<void> _playRoomMedia(Track track, {int? startMs}) async {
    final token = ++_playToken;
    _rampToken++;
    _roomCurrentTrack = track;
    _isTransitioning = true;
    _pausing = false;
    _recoveryAttemptKey = null;
    _recoveryStage = 0;
    _isBuffering = true;
    _isPlaying = true;
    _lastError = null;
    _isScrubbing = false;
    scrubbingNotifier.value = false;
    _seekTarget = null;
    _duration = Duration(seconds: track.durationSeconds);
    roomPositionNotifier.value =
        startMs != null ? Duration(milliseconds: startMs) : Duration.zero;
    _lastReportedPosition = roomPositionNotifier.value;
    _prepareLyricsForTrack(track, token, isOffline: false, isVid: false);
    _cancelEarlyTimers();
    try {
      if (videoTextureIdNotifier.value != null) {
        videoTextureIdNotifier.value = null;
        unawaited(_audioPlayer.releaseVideoSurface());
      }
      await _playWithFallback(track, token, startMs: startMs);
      if (token != _playToken) return;
      _onStudioFxChanged();
      _isTransitioning = false;
      notifyListeners();
    } catch (e) {
      if (token != _playToken) return;
      _isTransitioning = false;
      _isBuffering = false;
      _isPlaying = false;
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> _enrichUnknownTrackMetadata(Track track, int token) async {
    if (_isLocalDeviceTrack(track)) return;
    final rawArtist = track.artist.trim().toLowerCase();
    if (rawArtist.isNotEmpty &&
        rawArtist != 'unknown artist' &&
        !MediaNormalizer.isDistributorOrLabel(track.artist)) {
      return;
    }
    try {
      final enriched = await InnerTubeService.instance
          .enrichTrackArtistIfUnknown(track);
      if (token != _playToken) return;
      if (enriched.artist == track.artist && enriched.title == track.title) {
        return;
      }
      _currentTrack = enriched;
      if (_currentIndex >= 0 &&
          _currentIndex < _queue.length &&
          _queue[_currentIndex].id == enriched.id) {
        _queue[_currentIndex] = enriched;
      }
      LibraryStore.instance.registerTrack(enriched);
      notifyListeners();
      if (_lyricsLines.isEmpty) {
        _lyricsCompletedToken = null;
        unawaited(_loadLyricsForTrack(enriched, token));
      }
    } catch (_) {}
  }

  Future<void> _startCurrent({int? startMs, String source = 'manual'}) async {
    if (_queue.isEmpty) return;
    if (_consecutivePlayNextCount > 0) {
      _consecutivePlayNextCount--;
    }
    _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
    var track = _queue[_currentIndex];
    if (_crossfadingToNext &&
        (_armedCrossfadeTarget != track.id ||
            SettingsState.instance.crossfadeSeconds <= 0)) {
      _crossfadingToNext = false;
      _armedCrossfadeStyle = null;
      CrossfadeController.instance.end();
    }
    _armedCrossfadeTarget = null;
    final token = ++_playToken;
    _rampToken++; // cancel any fade in flight

    _currentTrack = track;
    if (!_isLocalDeviceTrack(track)) LibraryStore.instance.registerTrack(track);
    unawaited(_enrichUnknownTrackMetadata(track, token));
    // Request media notification permission on Android 13+ when playback begins
    unawaited(PermissionService.instance.ensureNotificationPermission());
    _isTransitioning = true;
    _pausing = false;
    _recoveryAttemptKey = null;
    _recoveryStage = 0;
    _isBuffering = !_crossfadingToNext;
    _isPlaying = true;
    _lastError = null;
    _isScrubbing = false;
    scrubbingNotifier.value = false;
    _seekTarget = null;
    _lastPrefetchedNextKey = null;
    videoSizeNotifier.value = Size.zero;
    videoAspectNotifier.value = null;
    _duration = Duration(seconds: track.durationSeconds);
    _setPosition(
      startMs != null ? Duration(milliseconds: startMs) : Duration.zero,
    );
    _pushHistory(track);
    final isOffline =
        _isLocalDeviceTrack(track) ||
        DownloadService.instance.isDownloaded(track.id) ||
        DownloadService.instance.getLocalAudioPath(track.id) != null;
    if (isOffline) {
      final downloaded = DownloadService.instance.getDownloaded(track.id);
      if (downloaded != null) {
        track = downloaded.toTrack();
        _currentTrack = track;
        if (_currentIndex >= 0 && _currentIndex < _queue.length) {
          _queue[_currentIndex] = track;
        }
      } else {
        final localCover = DownloadService.instance.getLocalCoverPath(track.id);
        if (localCover != null && File(localCover).existsSync()) {
          track = track.copyWith(coverUrl: 'file://$localCover');
          _currentTrack = track;
          if (_currentIndex >= 0 && _currentIndex < _queue.length) {
            _queue[_currentIndex] = track;
          }
        }
      }
    }
    final isLoopOne = _queueState?.repeatMode == RepeatMode.one;
    final ctx = _queueState?.context;
    final contextTypeStr = ctx?.type.name;
    final contextIdStr = ctx?.id;

    if (!_previewActive && !_isLocalDeviceTrack(track)) {
      ListeningTrackerService.instance.startTrack(
        trackId: track.id,
        trackTitle: track.title,
        trackAlbum: track.album,
        trackDurationMs: track.durationSeconds * 1000,
        offline: isOffline,
        loopOne: isLoopOne,
        contextType: contextTypeStr,
        contextId: contextIdStr,
        artists: [
          for (final name in track.artistNames)
            {
              'artistKey': name,
              'artistName': name,
              'isPrimary': name == track.artistNames.firstOrNull,
            },
        ],
      );
      _cacheTrackArtworkForReplay(track);
    }

    final isVid = (source == 'mode_switch' || _isLocalDeviceTrack(track))
        ? track.isVideo
        : (track.isVideo ||
              Track.detectIsVideo(
                track.title,
                track.album,
                coverUrl: track.coverUrl,
              ));
    if (isVid && !track.isVideo) {
      track = track.copyWith(isVideo: true);
      _queue[_currentIndex] = track;
      _currentTrack = track;
    }
    if (source == 'mode_switch') {
      notifyListeners();
    }

    _prepareLyricsForTrack(track, token, isOffline: isOffline, isVid: isVid);

    _cancelEarlyTimers();
    _hasPrefetchedNext = false;

    unawaited(_resolveAccent(track, token));
    unawaited(_resolveCounterpartForTrack(track, token));

    try {
      if (isVid) {
        await _ensureVideoTexturePrepared(token);
        if (token != _playToken) return;
      } else if (videoTextureIdNotifier.value != null) {
        videoTextureIdNotifier.value = null;
        unawaited(_audioPlayer.releaseVideoSurface());
      }
      final xfadeSec = SettingsState.instance.crossfadeSeconds;
      final isCrossfading = _crossfadingToNext && xfadeSec > 0;
      final crossfadeMs = isCrossfading ? (xfadeSec * 1000) : 0;
      final crossfadeStyle = isCrossfading ? _armedCrossfadeStyle : null;

      if (!isCrossfading && source != 'mode_switch') {
        unawaited(_applyFadeVolume(1.0));
      }
      await _playWithFallback(
        track,
        token,
        startMs: startMs,
        crossfadeMs: crossfadeMs,
        crossfadeStyle: crossfadeStyle,
      );
      if (token != _playToken) return;

      _onStudioFxChanged();
      _isTransitioning = false;
      if (isCrossfading) _isBuffering = false;
      notifyListeners();

      if (!isOffline && !isCrossfading) {
        _startupWatchdogTimer?.cancel();
        _startupWatchdogTimer = Timer(const Duration(milliseconds: 5500), () {
          if (token == _playToken &&
              _isPlaying &&
              _isBuffering &&
              (_lastReportedPosition == Duration.zero ||
                  (startMs != null &&
                      (_lastReportedPosition.inMilliseconds - startMs).abs() <
                          400)) &&
              !_isRecoveringError &&
              !_pausing &&
              _recoveryStage == 0) {
            if (kDebugMode) {
              debugPrint(
                '[PlayerState] Startup stalled >4.5s for "${track.title}" — triggering fast fallback',
              );
            }
            unawaited(_recoverFromEngineError(track, token, 'startup_timeout'));
          }
        });
      }

      if (!isCrossfading) {
        unawaited(_applyFadeVolume(1.0));
      }
      _crossfadingToNext = false;
      _armedCrossfadeStyle = null;

      _playedSessionTrackIds.add(track.id);
      _playedSessionTrackIds.add(track.id.replaceFirst('yt-', ''));

      // If next track is already cached offline, prepare it immediately (0 network bytes).
      // Otherwise schedule metadata prefetch after 4s so the next track plays in 0ms.
      Track? peekNext;
      if (_queueState != null && _queueState!.hasNext) {
        peekNext = _queueState!.upNext.first.track;
      } else if (_currentIndex + 1 < _queue.length) {
        peekNext = _queue[_currentIndex + 1];
      }
      final nextIsOffline =
          peekNext != null &&
          DownloadService.instance.getLocalAudioPath(peekNext.id) != null;

      if (isOffline && !nextIsOffline) {
        // When playing offline song and next track is not offline, DO NOT prefetch over network!
      } else if (nextIsOffline) {
        _hasPrefetchedNext = true;
        _prefetchNext();
      } else {
        _prefetchDebounceTimer = Timer(const Duration(seconds: 1), () {
          if (token == _playToken && _isPlaying && !_hasPrefetchedNext) {
            _hasPrefetchedNext = true;
            _prefetchNext();
          }
        });
      }

      // Defer radio / autoplay population until track is verified playing (>=15s)
      if (!isOffline) {
        _radioDebounceTimer = Timer(const Duration(seconds: 15), () {
          if (token == _playToken && _isPlaying) {
            if (_queueState != null) {
              if (!_collectionLocked &&
                  _queueState!.autoplay &&
                  _queueState!.upNext.length <= 2) {
                unawaited(_queueState!.ensureAutoplay());
              }
            } else if (!_collectionLocked &&
                _autoplay &&
                (_queue.length - _currentIndex) <= 3) {
              unawaited(_prepopulateRadio(track));
            }
          }
        });
      }
    } catch (e) {
      unawaited(_applyFadeVolume(1.0));
      if (token != _playToken) return;
      if (kDebugMode) debugPrint('Audio playback error: $e');
      _crossfadingToNext = false;
      CrossfadeController.instance.end();
      _isTransitioning = false;
      if (source == 'auto') {
        await _skipAfterErrorOrStop(track, token, '$e');
        return;
      }
      _isBuffering = false;
      _isPlaying = false;
      _lastError = 'Unable to play "${track.title}".';
      notifyListeners();
    }
  }

  Future<void> _ensureVideoTexturePrepared([int? token]) async {
    if (_background || videoTextureIdNotifier.value != null) return;
    final tid = await _audioPlayer.getVideoTextureId();
    if (token != null && token != _playToken) return;
    if (!_background && !_disposed && tid != null && tid >= 0) {
      videoTextureIdNotifier.value = tid;
    }
  }

  Future<void> _playWithFallback(
    Track track,
    int token, {
    int? startMs,
    int crossfadeMs = 0,
    String? crossfadeStyle,
  }) async {
    if (token != _playToken) return;
    _isPlaying = true;
    _isBuffering = crossfadeMs == 0;
    notifyListeners();

    // Volume normalization (Settings) & Mono
    final norm = SettingsState.instance.normalizeVolume;
    unawaited(_audioPlayer.setNormalizeVolume(norm));
    unawaited(_audioPlayer.setMono(SettingsState.instance.monoAudio));
    final double? loudnessDb = null;

    Object? error;

    // 0. TOP PRIORITY: Offline Local Storage (100% offline playback, 0 network, instant)
    final localAudio = DownloadService.instance.getLocalAudioPath(track.id);
    final localVideo = DownloadService.instance.getLocalVideoPath(track.id);
    final isOfflineVideo =
        (track.isVideo || localVideo != null) && localVideo != null;
    final localCover = DownloadService.instance.getLocalCoverPath(track.id);
    final effectiveArtwork =
        (localCover != null && File(localCover).existsSync())
        ? 'file://$localCover'
        : track.coverUrl;

    if (localAudio != null) {
      try {
        if (token != _playToken) return;
        if (isOfflineVideo) {
          await _ensureVideoTexturePrepared(token);
          if (token != _playToken) return;
          await _audioPlayer.playUrl(
            url: localAudio,
            mediaId: localAudio,
            videoUrl: localVideo,
            title: track.title,
            artist: track.artist,
            artworkUrl: effectiveArtwork,
            startMs: startMs,
            isVideo: true,
            crossfadeMs: crossfadeMs,
            crossfadeStyle: crossfadeStyle,
          );
        } else {
          await _audioPlayer.playMedia(
            mediaId: localAudio,
            title: track.title,
            artist: track.artist,
            artworkUrl: effectiveArtwork,
            startMs: startMs,
            isVideo: false,
            crossfadeMs: crossfadeMs,
            crossfadeStyle: crossfadeStyle,
          );
        }
        return;
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[PlayerState] offline local audio play error: $e');
        }
        // If this was an offline download, DO NOT fall through to network streaming!
        if (DownloadService.instance.isDownloaded(track.id)) {
          rethrow;
        }
      }
    }

    // 0b. Device-local files (content:// / file:// from user's phone):
    // 100% isolated — never use internet, low-data stream resolver, or server proxy.
    if (_isLocalDeviceTrack(track)) {
      final uri = track.streamUrl?.trim() ?? '';
      if (uri.isEmpty) {
        throw StateError('Missing local media URI for "${track.title}"');
      }
      if (token != _playToken) return;
      if (track.isVideo) {
        await _ensureVideoTexturePrepared(token);
        if (token != _playToken) return;
        await _audioPlayer.playUrl(
          url: uri,
          mediaId: uri,
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          isVideo: true,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
      } else {
        await _audioPlayer.playUrl(
          url: uri,
          mediaId: uri,
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          isVideo: false,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
      }
      return;
    }

    final audioQuality = await SettingsState.instance.effectiveAudioQuality();
    if (token != _playToken || _disposed) return;
    final hasAudioCeiling =
        SettingsState.audioBitrateCeiling(audioQuality) != null;
    final videoId = track.id.replaceFirst('yt-', '').trim();
    final hasValidVideoId =
        videoId.length == 11 &&
        !videoId.contains(' ') &&
        !videoId.startsWith('http') &&
        !videoId.startsWith('gen-');

    // 1. Direct clean CDN URL (JioSaavn / R2) for high / medium quality
    // (If user selected low or ultra_low, prefer on-device low-bitrate Opus streams first to save data!)
    if (!hasAudioCeiling &&
        !track.isVideo &&
        track.streamUrl != null &&
        track.streamUrl!.isNotEmpty &&
        !track.streamUrl!.contains('audio-ssl') &&
        !track.streamUrl!.contains('mzstatic') &&
        !track.streamUrl!.contains('googlevideo.com') &&
        !track.streamUrl!.contains('localhost') &&
        !track.streamUrl!.contains('stream-youtube')) {
      try {
        if (token != _playToken) return;
        await _audioPlayer.playUrl(
          url: track.streamUrl!,
          mediaId: track.id,
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          loudnessDb: loudnessDb,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
        return;
      } catch (e) {
        error = e;
      }
    }

    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    // 1b. Instant 0ms memory-cached stream URL (non-Android only; Android uses YtEngine SimpleCache/StreamUrlCache)
    if (!isAndroid && !track.isVideo && hasValidVideoId) {
      final prewarmed = StreamResolverService.instance.getCachedStream(
        videoId,
        quality: audioQuality,
      );
      if (prewarmed != null &&
          prewarmed.url.isNotEmpty &&
          !prewarmed.url.contains('mzstatic') &&
          !prewarmed.url.contains('audio-ssl')) {
        try {
          if (token != _playToken) return;
          await _audioPlayer.playUrl(
            url: prewarmed.url,
            mediaId: videoId,
            headers: prewarmed.headers.isNotEmpty
                ? prewarmed.headers
                : const {
                    'User-Agent':
                        'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU OS 18_3_2 like Mac OS X)',
                    'Referer': 'https://music.youtube.com/',
                  },
            title: track.title,
            artist: track.artist,
            artworkUrl: track.coverUrl,
            startMs: startMs,
            loudnessDb: loudnessDb,
            crossfadeMs: crossfadeMs,
            crossfadeStyle: crossfadeStyle,
          );
          return;
        } catch (e) {
          error = e;
        }
      }
    }

    // 2. Native ExoPlayer + YtEngine Pipeline FIRST on Android for instant playback
    //    (checks 256MB SimpleCache, 500-entry StreamUrlCache, prewarmed cipher/OkHttp pool, and 512KB chunked streaming)
    if (isAndroid && hasValidVideoId && !hasAudioCeiling) {
      try {
        if (token != _playToken) return;
        if (track.isVideo) {
          unawaited(_ensureVideoTexturePrepared(token));
        }
        await _audioPlayer.playMedia(
          mediaId: videoId,
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          loudnessDb: loudnessDb,
          isVideo: track.isVideo,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
        return;
      } catch (e) {
        error = e;
        if (kDebugMode) debugPrint('[PlayerState] native playMedia error: $e');
      }
    }

    // 3. Direct On-Device Stream Resolution fallback (non-Android, search-resolved IDs, or fallback)
    if (await _playViaResolver(
      track,
      token,
      startMs: startMs,
      loudnessDb: loudnessDb,
      crossfadeMs: crossfadeMs,
      crossfadeStyle: crossfadeStyle,
      audioQuality: audioQuality,
    )) {
      return;
    }

    // 4. Native ExoPlayer retry fallback if resolver failed
    if (!isAndroid && hasValidVideoId && !hasAudioCeiling) {
      try {
        if (token != _playToken) return;
        if (track.isVideo) {
          unawaited(_ensureVideoTexturePrepared(token));
        }
        await _audioPlayer.playMedia(
          mediaId: videoId,
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          loudnessDb: loudnessDb,
          isVideo: track.isVideo,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
        return;
      } catch (e) {
        error = e;
      }
    }

    // 4. Fallback: clean CDN if skipped earlier due to low-data mode
    if (!hasAudioCeiling &&
        !track.isVideo &&
        track.streamUrl != null &&
        track.streamUrl!.isNotEmpty &&
        !track.streamUrl!.contains('audio-ssl') &&
        !track.streamUrl!.contains('mzstatic') &&
        !track.streamUrl!.contains('googlevideo.com') &&
        !track.streamUrl!.contains('localhost') &&
        !track.streamUrl!.contains('stream-youtube')) {
      try {
        if (token != _playToken) return;
        await _audioPlayer.playUrl(
          url: track.streamUrl!,
          mediaId: track.id,
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          loudnessDb: loudnessDb,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
        return;
      } catch (e) {
        error = e;
      }
    }

    // 5. Emergency server proxy (/stream-youtube) as absolute last resort
    if (hasValidVideoId &&
        await _playViaServerProxy(
          track,
          videoId,
          token,
          startMs: startMs,
          loudnessDb: loudnessDb,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
          onError: (e) => error = e,
        )) {
      return;
    }

    throw error ??
        StateError('Unable to resolve audio stream for "${track.title}"');
  }

  Future<bool> _playViaServerProxy(
    Track track,
    String videoId,
    int token, {
    int? startMs,
    double? loudnessDb,
    int crossfadeMs = 0,
    String? crossfadeStyle,
    void Function(Object e)? onError,
  }) async {
    final quality = await SettingsState.instance.effectiveAudioQuality();
    if (track.isVideo ||
        SettingsState.audioBitrateCeiling(quality) != null ||
        token != _playToken) {
      return false;
    }
    try {
      final hasYtId =
          videoId.length == 11 &&
          !videoId.contains(' ') &&
          !videoId.startsWith('http') &&
          !videoId.startsWith('gen-');
      final urlParam = hasYtId
          ? 'https://www.youtube.com/watch?v=$videoId'
          : (track.artist.isNotEmpty
                ? '${track.artist} - ${track.title}'
                : track.title);
      final proxyUrl =
          '${ApiService.baseUrl}/api/utils/stream-youtube'
          '?url=${Uri.encodeQueryComponent(urlParam)}'
          '&title=${Uri.encodeQueryComponent(track.title)}'
          '&artist=${Uri.encodeQueryComponent(track.artist)}'
          '&trackId=${Uri.encodeQueryComponent(track.id)}';
      if (token != _playToken) return false;
      await _audioPlayer.playUrl(
        url: proxyUrl,
        mediaId: hasYtId ? videoId : track.id,
        title: track.title,
        artist: track.artist,
        artworkUrl: track.coverUrl,
        startMs: startMs,
        loudnessDb: loudnessDb,
        crossfadeMs: crossfadeMs,
        crossfadeStyle: crossfadeStyle,
      );
      return true;
    } catch (e) {
      onError?.call(e);
      return false;
    }
  }

  Future<bool> _playViaResolver(
    Track track,
    int token, {
    int? startMs,
    double? loudnessDb,
    int crossfadeMs = 0,
    String? crossfadeStyle,
    bool forceRefresh = false,
    String? audioQuality,
  }) async {
    final videoId = track.id.replaceFirst('yt-', '').trim();
    final quality =
        audioQuality ?? await SettingsState.instance.effectiveAudioQuality();
    if (token != _playToken || _disposed) return false;

    if (track.isVideo && videoId.length == 11 && !videoId.contains(' ')) {
      try {
        await _ensureVideoTexturePrepared(token);
        if (token != _playToken) return false;
        final streams = await StreamResolverService.instance
            .resolveVideoStreams(
              videoId,
              quality: SettingsState.instance.videoQuality,
              audioQuality: quality,
            );
        if (token != _playToken) return false;
        if (streams != null &&
            streams.videoUrl?.isNotEmpty == true &&
            streams.audioUrl.isNotEmpty &&
            !streams.audioUrl.contains('mzstatic') &&
            !streams.audioUrl.contains('audio-ssl')) {
          await _audioPlayer.playUrl(
            url: streams.audioUrl,
            useResolvedUrl: true,
            mediaId: videoId,
            videoUrl: streams.videoUrl,
            headers: streams.headers,
            title: track.title,
            artist: track.artist,
            artworkUrl: track.coverUrl,
            startMs: startMs,
            loudnessDb: loudnessDb,
            isVideo: streams.videoUrl != null && streams.videoUrl!.isNotEmpty,
            crossfadeMs: crossfadeMs,
            crossfadeStyle: crossfadeStyle,
          );
          return true;
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[PlayerState] resolveVideoStreams error: $e');
        }
      }
      return false;
    }
    if (track.isVideo) return false;

    try {
      final resolved = await StreamResolverService.instance.resolveTrack(
        track,
        quality: quality,
        forceRefresh: forceRefresh,
      );
      if (token != _playToken) return false;
      if (resolved != null &&
          resolved.url.isNotEmpty &&
          !resolved.url.contains('mzstatic') &&
          !resolved.url.contains('audio-ssl')) {
        await _audioPlayer.playUrl(
          url: resolved.url,
          useResolvedUrl: true,
          mediaId: videoId,
          headers: resolved.headers.isNotEmpty
              ? resolved.headers
              : const {
                  'User-Agent':
                      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU OS 18_3_2 like Mac OS X)',
                  'Referer': 'https://music.youtube.com/',
                },
          title: track.title,
          artist: track.artist,
          artworkUrl: track.coverUrl,
          startMs: startMs,
          loudnessDb: loudnessDb,
          crossfadeMs: crossfadeMs,
          crossfadeStyle: crossfadeStyle,
        );
        // EchoMusic-style 1-2 track ahead queue pre-warming for instant transitions
        if (_queue.isNotEmpty && _currentIndex >= 0) {
          final upcoming = <String>[];
          for (int i = _currentIndex + 1;
              i < _queue.length && upcoming.length < 2;
              i++) {
            final next = _queue[i];
            if (!next.isVideo && next.id.isNotEmpty) {
              upcoming.add(next.id);
            }
          }
          if (upcoming.isNotEmpty) {
            StreamResolverService.instance.prewarmTrackIds(upcoming, limit: 2);
          }
        }
        return true;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PlayerState] StreamResolverService error: $e');
      }
    }

    return false;
  }

  Future<void> _prefetchNext() async {
    if (!_isPlaying || _interruptedByAudioFocus) {
      // Never spend internet bandwidth prefetching while paused or interrupted.
      return;
    }
    if (_isLocalDeviceTrack(_currentTrack)) {
      Track? nextLocalDev;
      if (_queueState != null && _queueState!.hasNext) {
        nextLocalDev = _queueState!.upNext.first.track;
      } else if (_currentIndex + 1 < _queue.length) {
        nextLocalDev = _queue[_currentIndex + 1];
      }
      if (nextLocalDev != null && _isLocalDeviceTrack(nextLocalDev)) {
        final isGapless = SettingsState.instance.gaplessPlayback;
        final xfadeSec = SettingsState.instance.crossfadeSeconds;
        if (isGapless && xfadeSec == 0 && !nextLocalDev.isVideo) {
          unawaited(
            _audioPlayer.setNext(
              nextLocalDev.streamUrl ?? nextLocalDev.id,
              title: nextLocalDev.title,
              artist: nextLocalDev.artist,
              artworkUrl: nextLocalDev.coverUrl,
              isVideo: false,
            ),
          );
        } else {
          unawaited(_audioPlayer.setNext(null));
        }
      } else {
        unawaited(_audioPlayer.setNext(null));
      }
      return;
    }
    final curIsOffline =
        _currentTrack != null &&
        (DownloadService.instance.isDownloaded(_currentTrack!.id) ||
            DownloadService.instance.getLocalAudioPath(_currentTrack!.id) !=
                null);

    Track? nextTrack;

    if (_queueState != null && _queueState!.hasNext) {
      nextTrack = _queueState!.upNext.first.track;
    } else {
      final n = _currentIndex + 1;
      if (n < _queue.length) {
        nextTrack = _queue[n];
      }
    }

    final nextIsOffline =
        nextTrack != null &&
        (DownloadService.instance.isDownloaded(nextTrack.id) ||
            DownloadService.instance.getLocalAudioPath(nextTrack.id) != null);

    if (curIsOffline && !nextIsOffline) {
      // Offline mode: do not prefetch online streams
      return;
    }

    if (_isLocalDeviceTrack(nextTrack)) return;

    final token = _playToken;
    final prefetchGen = _prefetchGen;
    if (!nextIsOffline &&
        (await ap.AudioPlayer.isMeteredConnection() ||
            SettingsState.audioBitrateCeiling(
                  SettingsState.instance.audioQuality,
                ) !=
                null ||
            SettingsState.audioBitrateCeiling(
                  SettingsState.instance.wifiQuality,
                ) !=
                null)) {
      if (token == _playToken && prefetchGen == _prefetchGen && !_disposed) {
        unawaited(_audioPlayer.setNext(null));
      }
      return;
    }
    if (token != _playToken ||
        prefetchGen != _prefetchGen ||
        !_isPlaying ||
        _disposed) {
      return;
    }
    if (nextTrack?.id != _peekNext()?.id) return;

    final nextKey = nextTrack != null
        ? '${nextTrack.id}:${nextTrack.isVideo}'
        : '__none__';
    if (_lastPrefetchedNextKey == nextKey) return;
    _lastPrefetchedNextKey = nextKey;

    if (nextTrack != null) {
      if (isCurrentVideo &&
          !nextTrack.isVideo &&
          !_counterpartCache.containsKey('${nextTrack.id}:a')) {
        final target = nextTrack;
        unawaited(
          InnerTubeService.instance
              .getCounterpartTrack(target)
              .then((cp) {
                if (_disposed) return;
                _counterpartCache['${target.id}:a'] = cp;
                if (cp != null) {
                  _counterpartCache['${cp.id}:v'] ??= target;
                }
              })
              .catchError((_) {}),
        );
      }
      _hasPrefetchedNext = true;
      final isAndroid =
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      final nextVidId = nextTrack.id.replaceFirst('yt-', '').trim();
      final hasNextValidVid =
          nextVidId.length == 11 &&
          !nextVidId.contains(' ') &&
          !nextVidId.startsWith('http');

      if (nextTrack.isVideo && videoTextureIdNotifier.value == null) {
        unawaited(_ensureVideoTexturePrepared());
      }
      if (!nextIsOffline && !(isAndroid && hasNextValidVid)) {
        if (nextTrack.isVideo) {
          unawaited(
            StreamResolverService.instance.resolveVideoStreams(
              nextTrack.id,
              quality: SettingsState.instance.videoQuality,
            ),
          );
        } else {
          unawaited(
            StreamResolverService.instance.resolveTrack(
              nextTrack,
              quality: SettingsState.instance.audioQuality,
            ),
          );
        }
      }
      if (!nextIsOffline &&
          !nextTrack.isVideo &&
          !Track.detectIsVideo(
            nextTrack.title,
            nextTrack.album,
            coverUrl: nextTrack.coverUrl,
          )) {
        unawaited(LyricsService.instance.fetchLyrics(nextTrack));
      }
      // Gapless next track setup & native engine prefetch with metadata (respects Settings)
      final isGapless = SettingsState.instance.gaplessPlayback;
      final xfadeSec = SettingsState.instance.crossfadeSeconds;
      final nextLocal = DownloadService.instance.getLocalAudioPath(
        nextTrack.id,
      );
      final nextLocalCover = DownloadService.instance.getLocalCoverPath(
        nextTrack.id,
      );
      final nextArtwork =
          (nextLocalCover != null && File(nextLocalCover).existsSync())
          ? 'file://$nextLocalCover'
          : nextTrack.coverUrl;
      if (token != _playToken ||
          prefetchGen != _prefetchGen ||
          !_isPlaying ||
          _disposed ||
          nextTrack.id != _peekNext()?.id) {
        return;
      }
      if (isGapless && xfadeSec == 0) {
        unawaited(
          _audioPlayer.setNext(
            nextLocal ?? nextTrack.id,
            title: nextTrack.title,
            artist: nextTrack.artist,
            artworkUrl: nextArtwork,
            isVideo: nextTrack.isVideo,
          ),
        );
      } else {
        unawaited(_audioPlayer.setNext(null));
        if (!nextIsOffline &&
            isAndroid &&
            hasNextValidVid &&
            !nextTrack.isVideo) {
          unawaited(_audioPlayer.prefetch([nextVidId]));
        }
      }
    } else {
      // Clear next item in native player at queue boundary so it doesn't auto-transition
      unawaited(_audioPlayer.setNext(null));
    }
  }

  void prewarm() {
    unawaited(_audioPlayer.prewarm());
  }

  void prefetchTracks(List<String> mediaIds) {
    if (mediaIds.isEmpty) return;
    unawaited(_audioPlayer.prefetch(mediaIds));
  }

  void _pushHistory(Track t) {
    _offlineHistoryPending = !_previewActive && t.isLocal ? t.id : null;
    if (_previewActive || _isLocalDeviceTrack(t)) return;
    if (_history.isNotEmpty && _history.first.id == t.id) return;
    _history.insert(0, t);
    if (_history.length > 50) _history.removeRange(50, _history.length);
    unawaited(ListeningHistoryService.instance.recordPlay(t));
  }

  @override
  Future<void> play() => resume();

  @override
  Future<void> togglePlayPause() => togglePlay();

  Future<void> togglePlay() => _isPlaying ? pause() : resume();

  /// Pauses with a short volume fade (no audible click).
  @override
  Future<void> pause({
    Duration fade = const Duration(milliseconds: 180),
  }) async {
    _interruptedByAudioFocus = false;
    _prefetchDebounceTimer?.cancel();
    _prefetchDebounceTimer = null;
    _radioDebounceTimer?.cancel();
    _radioDebounceTimer = null;
    if (!_isPlaying) {
      try {
        await _audioPlayer.pause();
      } catch (_) {}
      return;
    }
    ListeningTrackerService.instance.onPlaybackStateChanged(false);
    _isPlaying = false;
    CrossfadeController.instance.setPlaying(false);
    _pausing = true;
    notifyListeners();

    final completed = await _rampFadeVolume(0, fade, curve: Curves.easeInCubic);
    if (!completed) return; // a newer command owns the state now
    try {
      await _audioPlayer.pause();
    } catch (_) {
    } finally {
      _pausing = false;
    }
  }

  Future<void> resume() async {
    if (_queue.isEmpty) return;
    _interruptedByAudioFocus = false;
    _pausing = false;

    final st = _audioPlayer.state;
    if (_currentTrack == null ||
        st == ap.PlayerState.stopped ||
        st == ap.PlayerState.completed) {
      await _startCurrent();
      return;
    }

    _isPlaying = true;
    CrossfadeController.instance.setPlaying(true);
    ListeningTrackerService.instance.onPlaybackStateChanged(true);
    notifyListeners();
    try {
      if (_appliedVolume != volumeNotifier.value) {
        unawaited(_applyVolume(volumeNotifier.value));
      }
      if (st != ap.PlayerState.playing) {
        _rampToken++;
        await _applyFadeVolume(0);
        await _audioPlayer.resume();
      }
      await _rampFadeVolume(1.0, const Duration(milliseconds: 240));
    } catch (_) {
      unawaited(_applyFadeVolume(1.0));
    }
  }

  @override
  Future<void> seek(Duration pos) async {
    final clamped = _clampPosition(pos);
    if (_currentTrack != null &&
        _audioPlayer.state == ap.PlayerState.stopped &&
        !_isTransitioning) {
      await _startCurrent(startMs: clamped.inMilliseconds);
      return;
    }
    _seekTarget = clamped;
    _seekGuardUntil = DateTime.now().add(const Duration(milliseconds: 450));
    _setPosition(clamped);
    try {
      await _audioPlayer.seek(clamped);
    } catch (_) {}
  }

  // ---- Scrubbing ------------------------------------------------------------------
  void beginScrub() {
    _isScrubbing = true;
    scrubbingNotifier.value = true;
    HapticFeedback.selectionClick();
  }

  void updateScrub(Duration pos) => _setPosition(_clampPosition(pos));

  Future<void> endScrub(Duration pos) async {
    _isScrubbing = false;
    scrubbingNotifier.value = false;
    await seek(pos);
  }

  Duration _clampPosition(Duration p) {
    if (p < Duration.zero) return Duration.zero;
    if (p > _duration) return _duration;
    return p;
  }

  // ---- Skip -----------------------------------------------------------------------
  // ---- Unified Advance & Skip -----------------------------------------------------

  /// The SINGLE advance path across UI next, background/notification controls,
  /// and track completion events.
  Future<void> advance({
    required AdvanceReason reason,
    String? autoTransitionMediaId,
  }) async {
    _cancelEarlyTimers();
    final now = DateTime.now();
    // Guard against completion events firing twice in rapid succession (<800ms)
    if (reason == AdvanceReason.trackCompleted &&
        _lastTransitionHandled != null &&
        now.difference(_lastTransitionHandled!) <
            const Duration(milliseconds: 800)) {
      return;
    }
    _lastTransitionHandled = now;

    if (!_previewActive) {
      ListeningTrackerService.instance.endTrack(
        reason == AdvanceReason.trackCompleted ? 'completed' : 'skipped',
      );
    }

    if (_sleepAtEndOfTrack) {
      _clearSleep();
      _isPlaying = false;
      _setPosition(Duration.zero);
      notifyListeners();
      return;
    }

    if (reason == AdvanceReason.userNext) {
      _crossfadingToNext = false;
      _armedCrossfadeStyle = null;
      _clearPendingLyrics();
      if (!_previewActive) {
        CrossfadeController.instance.end();
      }
    }

    final wasVideoMode = isCurrentVideo;
    _isAdvancing = true;
    try {
      final q = _queueState;
      if (q != null) {
        // 1. Repeat One + Track Completed -> replay current track (seek to 0)
        if (q.repeatMode == RepeatMode.one &&
            reason == AdvanceReason.trackCompleted) {
          _crossfadingToNext = false;
          _armedCrossfadeStyle = null;
          if (!_previewActive) {
            CrossfadeController.instance.end();
          }
          await seek(Duration.zero);
          try {
            await _audioPlayer.resume();
          } catch (_) {}
          return;
        }

        // 2. Delegate advance to QueueState single advance path
        final nextSource = reason == AdvanceReason.trackCompleted
            ? 'auto'
            : 'manual';
        final nextEntry = q.advance(reason: reason);
        Track? track = nextEntry?.track;

        // If QueueState was exhausted or did not have the next item, check our internal queue
        if (track == null && _currentIndex < _queue.length - 1) {
          _currentIndex++;
          track = _queue[_currentIndex];
        }

        final cleanMediaId =
            autoTransitionMediaId?.replaceFirst('yt-', '').trim() ?? '';
        if (track == null &&
            cleanMediaId.isNotEmpty &&
            _currentIndex + 1 < _queue.length) {
          final upcomingSlice = _queue.sublist(_currentIndex + 1);
          final relIdx = upcomingSlice.indexWhere(
            (t) => t.id.replaceFirst('yt-', '').trim() == cleanMediaId,
          );
          if (relIdx >= 0) {
            _currentIndex = _currentIndex + 1 + relIdx;
            track = _queue[_currentIndex];
          }
        }

        if (track != null) {
          final cleanTrackId = track.id.replaceFirst('yt-', '').trim();

          if (cleanMediaId.isNotEmpty &&
              cleanMediaId == cleanTrackId &&
              !track.isVideo) {
            // Native engine already transitioned smoothly to this track (audio only)
            _currentTrack = track;
            final token = ++_playToken;
            if (!_isLocalDeviceTrack(track)) LibraryStore.instance.registerTrack(track);
            final idx = _queue.indexWhere((t) => t.id == track!.id);
            if (idx >= 0) _currentIndex = idx;
            q.syncCurrent(track);
            _isTransitioning = false;
            _pausing = false;
            _isBuffering = false;
            _isPlaying = true;
            _lastError = null;
            _lastPrefetchedNextKey = null;
            _consecutiveErrorCount = 0;
            _recoveryAttemptKey = null;
            _recoveryStage = 0;
            videoSizeNotifier.value = Size.zero;
            videoAspectNotifier.value = null;
            if (track.isVideo) {
              unawaited(_ensureVideoTexturePrepared(token));
            } else if (videoTextureIdNotifier.value != null) {
              videoTextureIdNotifier.value = null;
              unawaited(_audioPlayer.releaseVideoSurface());
            }
            _duration = Duration(seconds: track.durationSeconds);
            _setPosition(Duration.zero);
            _pushHistory(track);

            final isOffline =
                _isLocalDeviceTrack(track) ||
                DownloadService.instance.isDownloaded(track.id) ||
                DownloadService.instance.getLocalAudioPath(track.id) != null;
            final isVid =
                track.isVideo ||
                Track.detectIsVideo(
                  track.title,
                  track.album,
                  coverUrl: track.coverUrl,
                );
            final isLoopOne = q.repeatMode == RepeatMode.one;
            final ctx = q.context;
            final contextTypeStr = ctx?.type.name;
            final contextIdStr = ctx?.id;

            if (!_previewActive && !_isLocalDeviceTrack(track)) {
              ListeningTrackerService.instance.startTrack(
                trackId: track.id,
                trackTitle: track.title,
                trackAlbum: track.album,
                trackDurationMs: track.durationSeconds * 1000,
                offline: isOffline,
                loopOne: isLoopOne,
                contextType: contextTypeStr,
                contextId: contextIdStr,
                artists: [
                  for (final name in track.artistNames)
                    {
                      'artistKey': name,
                      'artistName': name,
                      'isPrimary': name == track.artistNames.firstOrNull,
                    },
                ],
              );
            }
            _prepareLyricsForTrack(
              track,
              token,
              isOffline: isOffline,
              isVid: isVid,
              deferredNotify: true,
            );
            notifyListeners();
            unawaited(_resolveAccent(track, token));
            unawaited(_resolveCounterpartForTrack(track, token));
            _prefetchNext();
            if (!isOffline && q.autoplay && q.upNext.length <= 2) {
              unawaited(q.ensureAutoplay());
            }
            return;
          }

          track = await _resolveVideoModeForNext(track, wasVideoMode);
          await _startCurrentTrack(track, source: nextSource);
          return;
        }

        // 3. Queue is empty. Only refill when Radio Mix / autoplay is explicitly active and collection is not locked
        if (q.autoplay &&
            !_collectionLocked &&
            !_isLocalDeviceTrack(_currentTrack)) {
          await q.ensureAutoplay(force: true);
          final autoEntry = q.advance(reason: reason);
          if (autoEntry != null) {
            final nextAutoTrack = await _resolveVideoModeForNext(
              autoEntry.track,
              wasVideoMode,
            );
            await _startCurrentTrack(nextAutoTrack, source: nextSource);
            return;
          }
        }

        // 4. End of queue reached
        await _endOfQueue();
        return;
      }

      // Fallback if _queueState is not attached
      if (_queue.isEmpty) return;
      final fallbackSource = reason == AdvanceReason.trackCompleted
          ? 'auto'
          : 'manual';
      if (_currentIndex < _queue.length - 1) {
        _currentIndex++;
        _queue[_currentIndex] = await _resolveVideoModeForNext(
          _queue[_currentIndex],
          wasVideoMode,
        );
        await _startCurrent(source: fallbackSource);
      } else if (_repeatMode == RepeatMode.all) {
        _currentIndex = 0;
        _queue[_currentIndex] = await _resolveVideoModeForNext(
          _queue[_currentIndex],
          wasVideoMode,
        );
        await _startCurrent(source: fallbackSource);
      } else {
        await _endOfQueue();
      }
    } finally {
      _isAdvancing = false;
    }
  }

  Future<Track> _resolveVideoModeForNext(Track track, bool wasVideoMode) async {
    if (!wasVideoMode || track.isVideo || _isLocalDeviceTrack(track)) {
      return track;
    }
    final cacheKey = '${track.id}:a';
    Track? vid;
    if (_counterpartCache.containsKey(cacheKey)) {
      vid = _counterpartCache[cacheKey];
    } else {
      try {
        vid = await InnerTubeService.instance
            .getCounterpartTrack(track)
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
      } catch (_) {
        vid = null;
      }
      _counterpartCache[cacheKey] = vid;
      if (vid != null) {
        _counterpartCache['${vid.id}:v'] ??= track;
      }
    }
    if (vid != null) {
      _queueState?.replaceCurrentInPlace(vid);
      if (_currentIndex >= 0 && _currentIndex < _queue.length) {
        _queue[_currentIndex] = vid;
      }
      counterpartTrackNotifier.value = track;
      return vid;
    }
    return track;
  }

  @override
  Future<void> next({String source = 'manual'}) =>
      advance(reason: AdvanceReason.userNext);

  @override
  Future<void> previous() async {
    ListeningTrackerService.instance.endTrack('previous');
    // Apple Music rule: past 3s, restart current song instead of going back
    if (livePosition.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }

    if (_queueState != null && _queueState!.hasPrevious) {
      final prevEntry = _queueState!.takePrevious();
      if (prevEntry != null) {
        await _startCurrentTrack(prevEntry.track);
        return;
      }
    }

    if (_queue.isEmpty) return;
    if (_currentIndex > 0) {
      _currentIndex--;
      await _startCurrent();
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> _endOfQueue() async {
    _crossfadingToNext = false;
    _armedCrossfadeStyle = null;
    _clearPendingLyrics();
    CrossfadeController.instance.end();
    _isPlaying = false;
    _setPosition(Duration.zero);
    notifyListeners();
    try {
      await _audioPlayer.stop();
    } catch (_) {}
  }

  /// Populates radio tracks matching the seed track's language, vibe, genre,
  /// and audio/video format without repeats.
  Future<void> _prepopulateRadio(Track seed) async {
    if (_prepopulatingRadio || _collectionLocked || !_autoplay) return;
    _prepopulatingRadio = true;
    try {
      final existingIds = {
        seed.id,
        seed.id.replaceFirst('yt-', '').trim(),
        ..._queue.map((t) => t.id),
        ..._queue.map((t) => t.id.replaceFirst('yt-', '')),
        ..._playedSessionTrackIds,
      }..removeWhere((s) => s.isEmpty);
      final existingSignatures = {
        SmartQueueEngine.normalizeSignature(seed.title, seed.artist),
        ..._queue.map(
          (t) => SmartQueueEngine.normalizeSignature(t.title, t.artist),
        ),
      }..remove('');

      final fresh = await SmartQueueEngine.fetchAndRank(
        seed: seed,
        existingIds: existingIds,
        existingSignatures: existingSignatures,
        count: 20,
        randomize: true,
        contextHint: _queueState?.context?.title,
      );

      if (fresh.isNotEmpty && !_collectionLocked && _autoplay) {
        _autoplayStartIndex ??= _queue.length;
        _queue.addAll(fresh);
        _originalQueue.addAll(fresh);
        notifyListeners();
        _syncNextAfterQueueMutation();
      }
    } catch (_) {
    } finally {
      _prepopulatingRadio = false;
    }
  }

  // ---- Modes ----------------------------------------------------------------------
  @override
  void toggleShuffle() {
    if (_queueState != null) {
      _queueState!.toggleShuffle();
      _isShuffle = _queueState!.shuffle;
    } else {
      _isShuffle = !_isShuffle;
    }
    _syncNextAfterQueueMutation();
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  void toggleRepeat() => cycleRepeat();

  @override
  void cycleRepeat() {
    if (_queueState != null) {
      _queueState!.cycleRepeat();
      _repeatMode = _queueState!.repeatMode;
    } else {
      _repeatMode = switch (_repeatMode) {
        RepeatMode.off => RepeatMode.all,
        RepeatMode.all => RepeatMode.one,
        RepeatMode.one => RepeatMode.off,
      };
    }
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  void toggleAutoplay({bool refreshIfOn = false}) {
    if (_currentTrack?.isLocal == true) return;
    if (_queueState != null) {
      _queueState!.toggleAutoplay(refreshIfOn: refreshIfOn);
      _autoplay = _queueState!.autoplay;
      _collectionLocked = _queueState!.isCollectionLocked;
      _syncInternalQueueFromQueueState();
    } else {
      if (_autoplay && refreshIfOn) {
        _collectionLocked = false;
        if (_currentIndex + 1 < _queue.length) {
          _queue.removeRange(_currentIndex + 1, _queue.length);
        }
        if (_currentTrack != null) {
          unawaited(_prepopulateRadio(_currentTrack!));
        }
      } else {
        _autoplay = !_autoplay;
        _collectionLocked = !_autoplay;
        if (!_autoplay &&
            _autoplayStartIndex != null &&
            _autoplayStartIndex! < _queue.length) {
          final start = math.max(_currentIndex + 1, _autoplayStartIndex!);
          if (start < _queue.length) _queue.removeRange(start, _queue.length);
          _autoplayStartIndex = null;
        }
      }
    }
    _syncNextAfterQueueMutation();
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  void toggleLove(Track track) {
    if (track.isLocal) {
      unawaited(DeviceMediaService.instance.toggleFavorite(track.id).then((_) => notifyListeners()));
      HapticFeedback.mediumImpact();
      return;
    }
    if (!_isLocalDeviceTrack(track)) LibraryStore.instance.registerTrack(track);
    LibraryStore.instance.toggleLike(track);
    HapticFeedback.mediumImpact();
    notifyListeners();
  }

  @override
  void toggleFavorite(Track track) => toggleLove(track);

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  // ---- Volume ---------------------------------------------------------------------
  void setSystemVolume(double v) {
    final value = v.clamp(0.0, 1.0);
    _lastSysVolDragAt = DateTime.now();
    systemVolumeNotifier.value = value;
    _pendingSysVol = value;
    _sysVolThrottle ??= Timer(const Duration(milliseconds: 16), () {
      _sysVolThrottle = null;
      final p = _pendingSysVol;
      _pendingSysVol = null;
      if (p != null) unawaited(_audioPlayer.setSystemVolume(p));
    });
  }

  @override
  Future<void> setVolume(double v) async {
    final value = v.clamp(0.0, 1.0);
    volumeNotifier.value = value;
    await _applyVolume(value);
  }

  Future<void> _applyVolume(double v) async {
    _appliedVolume = v.clamp(0.0, 1.0);
    try {
      await _audioPlayer.setVolume(_appliedVolume);
    } catch (_) {}
  }

  Future<void> _applyFadeVolume(double v) async {
    _fadeVolume = v.clamp(0.0, 1.0);
    try {
      await _audioPlayer.setFadeVolume(_fadeVolume);
    } catch (_) {}
  }

  /// Eased fade multiplier ramp (0..1). Returns false if a newer ramp / command cancelled it.
  Future<bool> _rampFadeVolume(
    double to,
    Duration duration, {
    Curve curve = Curves.easeOutCubic,
  }) async {
    final token = ++_rampToken;
    final from = _fadeVolume;
    final ms = duration.inMilliseconds;
    if (ms <= 0) {
      await _applyFadeVolume(to);
      return token == _rampToken;
    }
    final sw = Stopwatch()..start();
    while (true) {
      if (_disposed || token != _rampToken) return false;
      final t = (sw.elapsedMilliseconds / ms).clamp(0.0, 1.0);
      await _applyFadeVolume(from + (to - from) * curve.transform(t));
      if (t >= 1.0) return true;
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (_disposed || token != _rampToken) return false;
    }
  }

  // ---- Song <-> Video Counterpart Switching ------------------------------------------

  void _cacheTrackArtworkForReplay(Track track) {
    final rawCover = track.coverUrl.trim();
    final isVid =
        track.isVideo ||
        Track.detectIsVideo(track.title, track.album, coverUrl: rawCover);
    final rawYt = track.id.startsWith('yt-') ? track.id.substring(3) : null;
    final upgraded = rawCover.startsWith('https://')
        ? MediaNormalizer.upgradeArtworkUrl(rawCover, videoId: rawYt)
        : '';
    if (!upgraded.startsWith('https://') && !isVid) return;
    final existing = TrackMetaStore.instance.get(track.id);
    if (existing != null &&
        existing.coverUrl ==
            (upgraded.isNotEmpty ? upgraded : existing.coverUrl) &&
        existing.isVideo == isVid) {
      return;
    }
    final meta = existing != null
        ? existing.copyWith(
            coverUrl: upgraded.isNotEmpty ? upgraded : null,
            isVideo: isVid,
          )
        : TrackMeta(
            trackId: track.id,
            language: track.language.isNotEmpty ? track.language : 'Unknown',
            composers: const [],
            singers: track.artistNames,
            coverUrl: upgraded.isNotEmpty ? upgraded : null,
            isVideo: isVid,
            durationMs: track.durationSeconds > 0
                ? track.durationSeconds * 1000
                : null,
            fetchedAt: DateTime.now().toUtc(),
          );
    unawaited(TrackMetaStore.instance.putBatch([meta]));
  }

  Future<void> _resolveCounterpartForTrack(Track track, int token) async {
    if (_isLocalDeviceTrack(track)) {
      if (token == _playToken && !_disposed) {
        counterpartTrackNotifier.value = null;
      }
      return;
    }
    final currentlyVideo =
        track.isVideo ||
        Track.detectIsVideo(track.title, track.album, coverUrl: track.coverUrl);
    while (_counterpartCache.length > 48) {
      _counterpartCache.remove(_counterpartCache.keys.first);
    }
    final cacheKey = '${track.id}:${currentlyVideo ? 'v' : 'a'}';

    if (_counterpartCache.containsKey(cacheKey)) {
      if (token == _playToken && !_disposed) {
        final cachedCp = _counterpartCache[cacheKey];
        counterpartTrackNotifier.value = cachedCp;
        if (currentlyVideo &&
            cachedCp != null &&
            !cachedCp.isVideo &&
            !_lyricsUsedCounterpart &&
            (_lyricsLines.isEmpty || !_lyricsSynced) &&
            _lyricsFetchingToken != token) {
          unawaited(
            _loadLyricsForTrack(
              track,
              token,
              audioCounterpart: cachedCp,
              forceRetry: true,
            ),
          );
        }
      }
      return;
    }

    if (token == _playToken && !_disposed) {
      counterpartTrackNotifier.value = null;
    }

    try {
      // Audio-only background playback does not need a video search. Keep
      // audio lookups for video tracks because lyrics depend on them.
      if (_background && !currentlyVideo) {
        _deferredVideoLookup = token;
        return;
      }
      final matched = await InnerTubeService.instance.getCounterpartTrack(
        track,
      );
      if (token != _playToken || _disposed) return;

      _counterpartCache[cacheKey] = matched;
      if (matched != null) {
        final reverseKey = '${matched.id}:${currentlyVideo ? 'a' : 'v'}';
        _counterpartCache[reverseKey] ??= track;
      }
      counterpartTrackNotifier.value = matched;
      if (currentlyVideo &&
          matched != null &&
          !matched.isVideo &&
          !_lyricsUsedCounterpart &&
          (_lyricsLines.isEmpty || !_lyricsSynced) &&
          _lyricsFetchingToken != token) {
        unawaited(
          _loadLyricsForTrack(
            track,
            token,
            audioCounterpart: matched,
            forceRetry: true,
          ),
        );
      }
    } catch (_) {
      if (token == _playToken && !_disposed) {
        counterpartTrackNotifier.value = null;
      }
    }
  }

  /// Switches the currently playing track between Normal Song and Video Song
  /// at the current playback position, restoring the counterpart's artwork and
  /// stream when available.
  Future<void> toggleSongVideoMode() async {
    final current = _currentTrack;
    final target = counterpartTrackNotifier.value;
    if (current == null ||
        target == null ||
        isSwitchingMediaModeNotifier.value) {
      return;
    }

    isSwitchingMediaModeNotifier.value = true;
    try {
      var resumeMs = _lastReportedPosition.inMilliseconds;
      if (resumeMs < 0) resumeMs = 0;
      if (target.durationSeconds > 0 &&
          resumeMs >= (target.durationSeconds * 1000 - 1500)) {
        resumeMs = 0;
      }

      final currentlyVideo =
          current.isVideo ||
          Track.detectIsVideo(
            current.title,
            current.album,
            coverUrl: current.coverUrl,
          );
      _counterpartCache['${current.id}:${currentlyVideo ? 'v' : 'a'}'] = target;
      _counterpartCache['${target.id}:${target.isVideo ? 'v' : 'a'}'] = current;

      if (_currentIndex >= 0 && _currentIndex < _queue.length) {
        _queue[_currentIndex] = target;
      } else {
        _queue.add(target);
        _currentIndex = _queue.length - 1;
      }
      _queueState?.replaceCurrentInPlace(target);
      counterpartTrackNotifier.value = current;

      try {
        await _startCurrent(startMs: resumeMs, source: 'mode_switch');
      } catch (_) {
        if (!_disposed) {
          await _startCurrent(startMs: 0, source: 'mode_switch');
        }
      }
      if (!_disposed) {
        unawaited(_applyFadeVolume(1.0));
      }
    } finally {
      if (!_disposed) {
        isSwitchingMediaModeNotifier.value = false;
      }
    }
  }

  // ---- Sleep timer ------------------------------------------------------------------
  static const Duration minSleepDuration = Duration(minutes: 10);
  static const Duration maxSleepDuration = Duration(hours: 6);

  Duration? get sleepRemaining {
    final ends = _sleepEndsAt;
    if (ends == null) return null;
    final diff = ends.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  String _formatSleepDuration(Duration d) {
    final totalMins = d.inMinutes.clamp(1, 360);
    final hrs = totalMins ~/ 60;
    final mins = totalMins % 60;
    if (hrs > 0 && mins > 0) return '${hrs}h ${mins}m';
    if (hrs > 0) return '${hrs}h';
    return '${mins}m';
  }

  void setSleepTimer(Duration after) {
    final clamped = after < minSleepDuration
        ? minSleepDuration
        : (after > maxSleepDuration ? maxSleepDuration : after);
    _clearSleep();
    _sleepEndsAt = DateTime.now().add(clamped);
    SettingsState.instance.setSleepTimer(clamped.inMinutes);
    _sleepTimer = Timer(clamped, () async {
      _clearSleep();
      final fade = SettingsState.instance.sleepFadeOut
          ? const Duration(seconds: 4)
          : Duration.zero;
      await pause(fade: fade);
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'sleep_timer_ended_${DateTime.now().millisecondsSinceEpoch}',
          title: 'Sleep Timer Ended',
          body: 'Playback paused',
          leading: const Icon(
            CupertinoIcons.moon_zzz_fill,
            color: Color(0xFFE11D48),
            size: 18,
          ),
        ),
      );
      notifyListeners();
    });
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'sleep_timer_set_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Sleep Timer',
        body: 'Stops in ${_formatSleepDuration(clamped)}',
        leading: const Icon(
          CupertinoIcons.moon_zzz_fill,
          color: Color(0xFFE11D48),
          size: 18,
        ),
      ),
    );
    notifyListeners();
  }

  void extendSleepTimer(Duration extra) {
    final rem = sleepRemaining;
    if (rem == null) {
      setSleepTimer(extra);
      return;
    }
    setSleepTimer(rem + extra);
  }

  void sleepAtEndOfCurrentTrack() {
    _clearSleep();
    _sleepAtEndOfTrack = true;
    SettingsState.instance.setSleepTimer(-1);
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'sleep_timer_track_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Sleep Timer',
        body: isCurrentVideo ? 'End of video' : 'End of song',
        leading: const Icon(
          CupertinoIcons.moon_zzz_fill,
          color: Color(0xFFE11D48),
          size: 18,
        ),
      ),
    );
    notifyListeners();
  }

  void cancelSleepTimer() {
    _clearSleep();
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'sleep_timer_cancel_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Sleep Timer Off',
        leading: const Icon(
          CupertinoIcons.moon_zzz,
          color: Colors.white70,
          size: 18,
        ),
      ),
    );
    notifyListeners();
  }

  void _clearSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    _sleepAtEndOfTrack = false;
    SettingsState.instance.setSleepTimer(0);
  }

  // ---- Lyrics ---------------------------------------------------------------------
  void _prepareLyricsForTrack(
    Track track,
    int token, {
    required bool isOffline,
    required bool isVid,
    bool deferredNotify = false,
  }) {
    final holdForCrossfade = CrossfadeController.instance.session.value != null;
    final cachedCp = isVid ? _counterpartCache['${track.id}:v'] : null;
    final audioCounterpart = (cachedCp != null && !cachedCp.isVideo)
        ? cachedCp
        : null;
    final offlineLyrics =
        DownloadService.instance.getLocalLyrics(track.id) ??
        (audioCounterpart != null
            ? DownloadService.instance.getLocalLyrics(audioCounterpart.id)
            : null);
    final memCached =
        (audioCounterpart != null
            ? LyricsService.instance.getCachedSync(audioCounterpart.id)
            : null) ??
        LyricsService.instance.getCachedSync(track.id);
    final initialLyrics = offlineLyrics ?? memCached;

    if (holdForCrossfade) {
      // Outgoing track is still playing during crossfade: preserve its active
      // lyrics and load the upcoming song silently until crossfade ends.
      _pendingLyricsTrackId = track.id;
      _pendingLyricsToken = token;
      _pendingLyricsLines = [];
      _pendingLyricTimes = [];
      _pendingLyricsSynced = false;
      _pendingLyricsReady = false;

      if (initialLyrics != null && initialLyrics.isNotEmpty) {
        _pendingLyricsLines = initialLyrics.lines;
        _pendingLyricTimes = initialLyrics.lines
            .map((l) => ((l['timeMs'] ?? l['startMs']) as num?)?.toInt() ?? 0)
            .toList();
        _pendingLyricsSynced = initialLyrics.synced;
        _pendingLyricsReady = true;
      } else if (isOffline && audioCounterpart == null) {
        _pendingLyricsReady = true;
      } else {
        unawaited(
          _loadLyricsForTrack(
            track,
            token,
            deferredToPending: true,
            audioCounterpart: audioCounterpart,
          ),
        );
      }
      return;
    }

    _clearPendingLyrics();
    _lyricsTrackId = track.id;
    _lyricsLines = [];
    _lyricsCredits = [];
    _lyricTimes = [];
    _lyricsSynced = false;
    _lyricsUsedCounterpart = false;
    _lyricsFetchingToken = null;
    _lyricsCompletedToken = null;
    lyricIndexNotifier.value = -1;

    if (initialLyrics != null && initialLyrics.isNotEmpty) {
      _lyricsLines = initialLyrics.lines;
      _lyricsCredits = initialLyrics.credits;
      _lyricTimes = initialLyrics.lines
          .map((l) => ((l['timeMs'] ?? l['startMs']) as num?)?.toInt() ?? 0)
          .toList();
      _lyricsSynced = initialLyrics.synced;
      _lyricsUsedCounterpart = audioCounterpart != null;
      _isLoadingLyrics = false;
      _lyricsCompletedToken = token;
      if (!deferredNotify) notifyListeners();
      _maybeTranslateActiveLyrics(track.id, token, initialLyrics.lines);
    } else if (isOffline && audioCounterpart == null) {
      _isLoadingLyrics = false;
      if (!deferredNotify) notifyListeners();
    } else {
      _isLoadingLyrics = true;
      if (!deferredNotify) notifyListeners();
      unawaited(
        _loadLyricsForTrack(track, token, audioCounterpart: audioCounterpart),
      );
    }
  }

  Future<bool> reloadLyricsWithProvider(String providerId) async {
    final track = _currentTrack;
    final token = _playToken;
    if (track == null || _disposed || _isLocalDeviceTrack(track)) return false;
    _isLoadingLyrics = true;
    notifyListeners();
    try {
      final lyricsRes = await LyricsService.instance.fetchLyricsFromProvider(
        track,
        providerId,
      );
      if (token != _playToken || _disposed) return false;
      if (lyricsRes == null || lyricsRes.isEmpty) {
        _isLoadingLyrics = false;
        notifyListeners();
        return false;
      }
      final lines = List<Map<String, dynamic>>.from(lyricsRes.lines);
      final synced =
          lyricsRes.synced ||
          lines.any((l) => (l['timeMs'] ?? l['startMs']) is num);
      if (synced) {
        lines.sort(
          (a, b) => (((a['timeMs'] ?? a['startMs']) ?? 0) as num).compareTo(
            ((b['timeMs'] ?? b['startMs']) ?? 0) as num,
          ),
        );
      }
      final times = synced
          ? lines
              .map((l) => (((l['timeMs'] ?? l['startMs']) ?? 0) as num).toInt())
              .toList()
          : <int>[];
      _clearPendingLyrics();
      _lyricsTrackId = track.id;
      _lyricsLines = lines;
      _lyricsCredits = lyricsRes.credits;
      _lyricsSynced = synced;
      _lyricsUsedCounterpart = false;
      _lyricTimes = times;
      _isLoadingLyrics = false;
      _lyricsCompletedToken = token;
      _updateLyricIndex(livePosition);
      notifyListeners();
      _maybeTranslateActiveLyrics(track.id, token, lines);
      return true;
    } catch (_) {
      if (token == _playToken && !_disposed) {
        _isLoadingLyrics = false;
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> _loadLyricsForTrack(
    Track track,
    int token, {
    bool forceRetry = false,
    bool userRequested = false,
    bool deferredToPending = false,
    Track? audioCounterpart,
  }) async {
    if (token != _playToken) return;
    if (_isLocalDeviceTrack(track)) {
      _lyricsTrackId = track.id;
      _lyricsLines = [];
      _lyricTimes = [];
      _lyricsSynced = false;
      _isLoadingLyrics = false;
      lyricIndexNotifier.value = -1;
      if (!deferredToPending) notifyListeners();
      return;
    }
    if (token != _playToken || _disposed) return;
    final hold =
        deferredToPending &&
        CrossfadeController.instance.session.value != null &&
        _pendingLyricsToken == token;
    final isVid =
        track.isVideo ||
        Track.detectIsVideo(track.title, track.album, coverUrl: track.coverUrl);
    final rawCp =
        audioCounterpart ?? (isVid ? _counterpartCache['${track.id}:v'] : null);
    final counterpart = (rawCp != null && !rawCp.isVideo) ? rawCp : null;

    if (_lyricsFetchingToken == token && !forceRetry) return;
    _lyricsFetchingToken = token;

    if (!hold && _lyricsLines.isEmpty) {
      _lyricsTrackId = track.id;
      _isLoadingLyrics = true;
      _lyricsLines = [];
      _lyricTimes = [];
      _lyricsSynced = false;
      lyricIndexNotifier.value = -1;
      notifyListeners();
    }

    try {
      // Check offline downloaded lyrics first (instant, 100% offline)
      final isOffline =
          (DownloadService.instance.isDownloaded(track.id) ||
              DownloadService.instance.getLocalAudioPath(track.id) != null) &&
          counterpart == null;
      final offlineLyrics =
          DownloadService.instance.getLocalLyrics(track.id) ??
          (counterpart != null
              ? DownloadService.instance.getLocalLyrics(counterpart.id)
              : null);
      if (offlineLyrics != null && offlineLyrics.isNotEmpty) {
        if (token != _playToken) return;
        final offTimes = offlineLyrics.lines
            .map((l) => ((l['timeMs'] ?? l['startMs']) as num?)?.toInt() ?? 0)
            .toList();
        if (CrossfadeController.instance.session.value != null &&
            _pendingLyricsToken == token) {
          _pendingLyricsLines = offlineLyrics.lines;
          _pendingLyricTimes = offTimes;
          _pendingLyricsSynced = offlineLyrics.synced;
          _pendingLyricsReady = true;
          notifyListeners();
        } else {
          _clearPendingLyrics();
          _lyricsTrackId = track.id;
          _lyricsLines = offlineLyrics.lines;
          _lyricsCredits = offlineLyrics.credits;
          _lyricTimes = offTimes;
          _lyricsSynced = offlineLyrics.synced;
          _lyricsUsedCounterpart = counterpart != null;
          _isLoadingLyrics = false;
          notifyListeners();
        }
        return;
      }

      if (isOffline) {
        if (token != _playToken) return;
        if (CrossfadeController.instance.session.value != null &&
            _pendingLyricsToken == token) {
          _pendingLyricsLines = [];
          _pendingLyricsCredits = [];
          _pendingLyricTimes = [];
          _pendingLyricsSynced = false;
          _pendingLyricsReady = true;
        } else {
          _clearPendingLyrics();
          _lyricsTrackId = track.id;
          _lyricsLines = [];
          _lyricsCredits = [];
          _lyricTimes = [];
          _lyricsSynced = false;
          _isLoadingLyrics = false;
          notifyListeners();
        }
        return;
      }

      var lines = <Map<String, dynamic>>[];
      LyricsResult? lyricsRes;
      var showedProvisional = false;
      void showProvisional(LyricsResult result) {
        if (_disposed || token != _playToken || _lyricsFetchingToken != token || _lyricsTrackId != track.id ||
            (CrossfadeController.instance.session.value != null && _pendingLyricsToken == token) ||
            (!showedProvisional && _lyricsLines.isNotEmpty)) return;
        final preview = List<Map<String, dynamic>>.of(result.lines)
          ..sort((a, b) => (((a['timeMs'] ?? a['startMs']) ?? 0) as num)
              .compareTo(((b['timeMs'] ?? b['startMs']) ?? 0) as num));
        _lyricsLines = preview;
        _lyricsCredits = result.credits;
        _lyricsSynced = true;
        _lyricTimes = preview.map((line) => ((line['timeMs'] ?? line['startMs'] ?? 0) as num).toInt()).toList();
        _isLoadingLyrics = false;
        showedProvisional = true;
        _updateLyricIndex(livePosition);
        notifyListeners();
      }

      try {
        lyricsRes = await LyricsService.instance
            .fetchLyrics(
              track,
              force: forceRetry,
              audioCounterpart: counterpart,
              onSynced: showProvisional,
            )
            .timeout(const Duration(seconds: 10), onTimeout: () => null);
        if (token != _playToken) return;
        if (lyricsRes != null && lyricsRes.lines.isNotEmpty) {
          lines = List.of(lyricsRes.lines);
        }
      } catch (_) {
        if (token != _playToken) return;
      }

      if (lines.isEmpty && _lyricsLines.isNotEmpty && !hold) {
        // Keep existing lyrics if a counterpart upgrade returned empty
        return;
      }

      final synced =
          lyricsRes?.synced ??
          (lines.isNotEmpty &&
              lines.any((l) => (l['timeMs'] ?? l['startMs']) is num));
      if (synced) {
        lines.sort(
          (a, b) => (((a['timeMs'] ?? a['startMs']) ?? 0) as num).compareTo(
            ((b['timeMs'] ?? b['startMs']) ?? 0) as num,
          ),
        );
      }

      final times = synced
          ? lines
                .map(
                  (l) => (((l['timeMs'] ?? l['startMs']) ?? 0) as num).toInt(),
                )
                .toList()
          : <int>[];
      if (CrossfadeController.instance.session.value != null &&
          _pendingLyricsToken == token) {
        _pendingLyricsLines = lines;
        _pendingLyricsCredits = lyricsRes?.credits ?? const [];
        _pendingLyricTimes = times;
        _pendingLyricsSynced = synced;
        _pendingLyricsReady = true;
        notifyListeners();
      } else {
        _clearPendingLyrics();
        _lyricsTrackId = track.id;
        _lyricsLines = lines;
        _lyricsCredits = lyricsRes?.credits ?? const [];
        _lyricsSynced = synced;
        _lyricsUsedCounterpart = counterpart != null;
        _lyricTimes = times;
        _isLoadingLyrics = false;
        _lyricsCompletedToken = token;
        _updateLyricIndex(livePosition);
        notifyListeners();
        _maybeTranslateActiveLyrics(track.id, token, lines);
      }
    } finally {
      if (_lyricsFetchingToken == token) {
        _lyricsFetchingToken = null;
      }
      if (token == _playToken) {
        final holding =
            CrossfadeController.instance.session.value != null &&
            _pendingLyricsToken == token;
        if (!holding) {
          if (userRequested || _lyricsLines.isNotEmpty) {
            _lyricsCompletedToken = token;
          }
          if (_isLoadingLyrics) {
            _isLoadingLyrics = false;
            notifyListeners();
          }
        }
      }
    }
  }

  void _maybeTranslateActiveLyrics(
    String trackId,
    int token,
    List<Map<String, dynamic>> lines,
  ) {
    if (lines.isEmpty) return;
    unawaited(
      LyricsService.instance.translateLinesIfNeeded(lines).then((translated) {
        if (_disposed || translated == null || token != _playToken) return;
        if (_lyricsTrackId == trackId && identical(_lyricsLines, lines)) {
          _lyricsLines = translated;
          notifyListeners();
        } else if (_pendingLyricsTrackId == trackId &&
            identical(_pendingLyricsLines, lines)) {
          _pendingLyricsLines = translated;
          notifyListeners();
        }
      }).catchError((_) {}),
    );
  }

  void _updateLyricIndex(Duration pos) {
    if (_lyricTimes.isEmpty) {
      lyricIndexNotifier.value = -1;
      return;
    }
    final ms = pos.inMilliseconds + _lyricLeadMs;
    var lo = 0, hi = _lyricTimes.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_lyricTimes[mid] <= ms) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    lyricIndexNotifier.value = ans; // ValueNotifier ignores unchanged values
  }

  // ---- Artwork accent ---------------------------------------------------------------
  Future<void> _resolveAccent(Track track, int token) async {
    final resolver = accentResolver;
    if (resolver == null) return;
    try {
      final color = await resolver(track);
      if (token == _playToken) accentColorNotifier.value = color;
    } catch (_) {}
  }

  Future<void> setVideoViewport({
    required String state,
    int widthPx = 0,
    int heightPx = 0,
  }) async {
    try {
      await _audioPlayer.setVideoViewport(
        state: state,
        widthPx: widthPx,
        heightPx: heightPx,
      );
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is also emitted during lock-screen transitions and focus
    // changes. Only restore visual resources when actually resumed.
    if (state == AppLifecycleState.inactive) return;
    final isForeground = state == AppLifecycleState.resumed;
    if (_background == !isForeground) return;
    _background = !isForeground;
    unawaited(_audioPlayer.setLifecycle(isForeground));
    if (!isForeground) {
      LyricsService.instance.trimMemory(keep: 2);
      videoTextureIdNotifier.value = null;
    } else {
      final track = _currentTrack;
      if (track != null && _deferredVideoLookup == _playToken) {
        unawaited(_resolveCounterpartForTrack(track, _playToken));
      }
      _deferredVideoLookup = null;
      if (_isPlaying) {
        unawaited(syncPositionNow());
      }
      if (_currentTrack?.isVideo == true ||
          videoTextureIdNotifier.value != null) {
        unawaited(_restoreVideoSurfaceAndViewport());
      }
      notifyListeners();
    }
  }

  Future<void> _restoreVideoSurfaceAndViewport() async {
    if (_background || _disposed) return;
    final token = _playToken;
    try {
      final tid = await _audioPlayer.getVideoTextureId();
      if (_background || _disposed || token != _playToken) return;
      if (tid != null && tid >= 0) {
        videoTextureIdNotifier.value = tid;
      }
      final isExpanded = expansionNotifier.value > 0.1;
      await setVideoViewport(state: isExpanded ? 'full' : 'mini');
    } catch (_) {}
  }

  /// Completely stops audio playback, releases engine resources,
  /// and clears the background audio service/notification when the app is exited.
  Future<void> stopAndCleanForExit() async {
    _cancelEarlyTimers();
    _isPlaying = false;
    notifyListeners();
    try {
      ListeningTrackerService.instance.onPlaybackStateChanged(false);
    } catch (_) {}
    try {
      await _audioPlayer.stop();
    } catch (_) {}
    try {
      await ZenifyAudioHandler.instance?.shutdown();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _rampToken++;
    _playToken++;
    CrossfadeController.instance.session.removeListener(
      _onCrossfadeSessionChanged,
    );
    CrossfadeController.instance.outPosition.removeListener(
      _onCrossfadeOutPosition,
    );
    WidgetsBinding.instance.removeObserver(this);
    _queueState?.removeListener(_onQueueStateChanged);
    for (final s in _subs) {
      s.cancel();
    }
    _cancelEarlyTimers();
    _previewTimer?.cancel();
    _sleepTimer?.cancel();
    _sysVolThrottle?.cancel();
    _audioPlayer.dispose();
    previewNotifier.dispose();
    positionNotifier.dispose();
    lyricIndexNotifier.dispose();
    scrubbingNotifier.dispose();
    volumeNotifier.dispose();
    systemVolumeNotifier.dispose();
    expansionNotifier.dispose();
    accentColorNotifier.dispose();
    videoTextureIdNotifier.dispose();
    videoSizeNotifier.dispose();
    videoAspectNotifier.dispose();
    counterpartTrackNotifier.dispose();
    isSwitchingMediaModeNotifier.dispose();
    super.dispose();
  }
}

class _PreviewSnap {
  _PreviewSnap(this.queue, this.index, this.posMs, this.playing, this.locked);
  final List<Track> queue;
  final int index, posMs;
  final bool playing, locked;
}
