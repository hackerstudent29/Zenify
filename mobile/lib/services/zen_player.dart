import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'studio_fx_state.dart';

/// Drop-in replacement for the small part of `audioplayers` that PlayerState
/// uses. In player_state.dart change only the import:
///
///   import 'package:audioplayers/audioplayers.dart' as ap;
///   ->
///   import 'zen_player.dart' as ap;
///
/// Playback runs in a native ExoPlayer whose audio path goes through the
/// Studio FX DSP (EQ, reverb, echo, chorus, 8D, vocal isolator, ...).
enum PlayerState { stopped, playing, paused, completed, disposed }

class UrlSource {
  const UrlSource(this.url, {this.headers = const {}});
  final String url;
  final Map<String, String> headers;
}

class AudioPlayer implements FxEngine {
  AudioPlayer() {
    _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (_) {});
  }

  static const MethodChannel _method = MethodChannel('zenify/audio');
  static const EventChannel _events = EventChannel('zenify/audio/events');
  static const EventChannel _spectrumCh = EventChannel('zenify/audio/spectrum');

  StreamSubscription<dynamic>? _sub;
  PlayerState _state = PlayerState.stopped;

  final _stateC = StreamController<PlayerState>.broadcast();
  final _bufferingC = StreamController<bool>.broadcast();
  final _posC = StreamController<Duration>.broadcast();
  final _durC = StreamController<Duration>.broadcast();
  final _doneC = StreamController<void>.broadcast();
  final _autoTransitionC = StreamController<String>.broadcast();
  final _errorC = StreamController<String>.broadcast();
  final _videoSizeC = StreamController<({int width, int height})>.broadcast();
  final _videoSizeHintC = StreamController<({int width, int height})>.broadcast();
  final _videoUnavailableC = StreamController<void>.broadcast();
  final _videoTextureIdC = StreamController<int>.broadcast();
  final _xfClockC =
      StreamController<({int elapsedMs, int outMs, double outRate})>.broadcast();
  final _xfDueMediaC = StreamController<String>.broadcast();
  final _xfDueC = StreamController<void>.broadcast();
  final _xfC = StreamController<({String phase, int ms})>.broadcast();
  final _sysVolC = StreamController<double>.broadcast();
  final _audioFocusC =
      StreamController<({String state, int positionMs})>.broadcast();

  Stream<PlayerState> get onPlayerStateChanged => _stateC.stream;
  Stream<bool> get onBufferingChanged => _bufferingC.stream;
  Stream<Duration> get onPositionChanged => _posC.stream;
  Stream<Duration> get onDurationChanged => _durC.stream;
  Stream<void> get onPlayerComplete => _doneC.stream;
  Stream<String> get onAutoTransition => _autoTransitionC.stream;
  Stream<String> get onError => _errorC.stream;
  Stream<({int width, int height})> get onVideoSizeChanged => _videoSizeC.stream;
  Stream<({int width, int height})> get onVideoSizeHint => _videoSizeHintC.stream;
  Stream<void> get onVideoUnavailable => _videoUnavailableC.stream;
  Stream<int> get onVideoTextureId => _videoTextureIdC.stream;
  Stream<({int elapsedMs, int outMs, double outRate})> get onCrossfadeClock =>
      _xfClockC.stream;
  Stream<String> get onCrossfadeDueMedia => _xfDueMediaC.stream;
  Stream<void> get onCrossfadeDue => _xfDueC.stream;
  Stream<({String phase, int ms})> get onCrossfade => _xfC.stream;
  Stream<double> get onSystemVolumeChanged => _sysVolC.stream;
  Stream<({String state, int positionMs})> get onAudioFocusChanged =>
      _audioFocusC.stream;
  PlayerState get state => _state;

  void _onEvent(dynamic e) {
    if (e is! Map) return;
    switch (e['type']) {
      case 'crossfadeDue':
        _xfDueC.add(null);
        _xfDueMediaC.add(e['mediaId'] as String? ?? '');
      case 'crossfadeClock':
        _xfClockC.add((
          elapsedMs: (e['elapsedMs'] as num?)?.toInt() ?? 0,
          outMs: (e['outMs'] as num?)?.toInt() ?? 0,
          outRate: (e['outRate'] as num?)?.toDouble() ?? 0,
        ));
      case 'crossfade':
        _xfC.add((phase: e['phase'] as String? ?? 'end', ms: (e['ms'] as num?)?.toInt() ?? 0));
      case 'autoTransition':
        final id = e['mediaId'] as String? ?? '';
        _autoTransitionC.add(id);
      case 'state':
        final s = switch (e['value']) {
          'playing' => PlayerState.playing,
          'paused' => PlayerState.paused,
          'completed' => PlayerState.completed,
          _ => PlayerState.stopped,
        };
        _state = s;
        _stateC.add(s);
        if (e['buffering'] is bool) {
          _bufferingC.add(e['buffering'] as bool);
        }
        if (s == PlayerState.completed) _doneC.add(null);
      case 'position':
        _posC.add(Duration(milliseconds: (e['ms'] as num).toInt()));
      case 'duration':
        _durC.add(Duration(milliseconds: (e['ms'] as num).toInt()));
      case 'resolved':
        if (kDebugMode) {
          final ttl = e['ttlMs'] ?? e['ms'];
          final ldb = e['loudnessDb'];
          final ldbStr = ldb != null ? ' loudness=${ldb}dB' : '';
          debugPrint('ZenPlayer: resolved ${e['id']} via client ${e['client']} (ttlMs=$ttl, fromCache=${e['fromCache']})$ldbStr');
        }
      case 'error':
        final errMsg = e['message']?.toString() ?? e['kind']?.toString() ?? 'playback error';
        if (kDebugMode) debugPrint('ZenPlayer error: $errMsg');
        _state = PlayerState.stopped;
        _stateC.add(_state);
        _errorC.add(errMsg);
      case 'videoSize':
        final w = (e['width'] as num?)?.toInt() ?? 0;
        final h = (e['height'] as num?)?.toInt() ?? 0;
        _videoSizeC.add((width: w, height: h));
      case 'videoSizeHint':
        final w = (e['width'] as num?)?.toInt() ?? 0;
        final h = (e['height'] as num?)?.toInt() ?? 0;
        _videoSizeHintC.add((width: w, height: h));
      case 'videoUnavailable':
        _videoUnavailableC.add(null);
      case 'videoTextureId':
        final tid = (e['id'] as num?)?.toInt();
        if (tid != null) {
          _videoTextureIdC.add(tid);
        }
      case 'systemVolume':
        final v = (e['value'] as num?)?.toDouble();
        if (v != null) _sysVolC.add(v.clamp(0.0, 1.0));
      case 'audioFocus':
        final s = e['state']?.toString() ?? '';
        final posMs = (e['positionMs'] as num?)?.toInt() ?? -1;
        if (s.isNotEmpty) {
          _audioFocusC.add((state: s, positionMs: posMs));
        }
    }
  }

  Future<void> _call(String m, [Object? args]) async {
    try {
      await _method.invokeMethod<void>(m, args);
    } on MissingPluginException {
      if (kDebugMode) debugPrint('ZenPlayer: native engine missing (Android only). Call: $m');
    }
  }

  Future<void> playMedia({
    required String mediaId,
    String? title,
    String? artist,
    String? artworkUrl,
    int? startMs,
    double? loudnessDb,
    bool isVideo = false,
    int crossfadeMs = 0,
    String? crossfadeStyle,
  }) {
    final args = <String, dynamic>{
      'mediaId': mediaId.replaceFirst('yt-', '').trim(),
      'title': title ?? '',
      'artist': artist ?? '',
      'artworkUrl': artworkUrl ?? '',
      'startMs': startMs,
      'isVideo': isVideo,
      'crossfadeMs': crossfadeMs,
    };
    if (loudnessDb != null) {
      args['loudnessDb'] = loudnessDb;
    }
    if (crossfadeStyle != null && crossfadeStyle.isNotEmpty) {
      args['crossfadeStyle'] = crossfadeStyle;
    }
    return _call('play', args);
  }

  Future<void> setLoudnessDb(double? db) =>
      _call('setLoudnessDb', {'loudnessDb': db});

  Future<void> setNormalizeVolume(bool enabled) =>
      _call('setNormalizeVolume', {'enabled': enabled});

  Future<void> setMono(bool mono) =>
      _call('setMono', {'mono': mono});

  Future<bool> isWifiConnected() async {
    try {
      final res = await _method.invokeMethod<bool>('isWifiConnected');
      return res ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setAudioQuality(String quality) =>
      _call('setAudioQuality', {'quality': quality});

  static Future<void> setGlobalAudioQuality(String quality) async {
    try {
      await _method.invokeMethod('setAudioQuality', {'quality': quality});
    } catch (_) {}
  }

  static Future<bool> isMeteredConnection() async {
    try {
      return await _method.invokeMethod<bool>('isMeteredConnection') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<Map<String, dynamic>?> getPlaybackFormat() async {
    try {
      return await _method.invokeMapMethod<String, dynamic>('getPlaybackFormat');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> changeCurrentVideoQuality(
    String mediaId,
    int maxHeight, {
    String? audioUrl,
    String? videoUrl,
    Map<String, String>? headers,
  }) async {
    try {
      final changed = await _method.invokeMethod<bool>(
        'changeCurrentVideoQuality',
        {
          'mediaId': mediaId,
          'maxHeight': maxHeight,
          'audioUrl': ?audioUrl,
          'videoUrl': ?videoUrl,
          'headers': ?headers,
        },
      );
      return changed ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> setGlobalVideoQuality(String quality) async {
    try {
      await _method.invokeMethod('setVideoQuality', {'quality': quality});
    } catch (_) {}
  }

  Future<void> setCrossfade(int ms, String style) =>
      _call('setCrossfade', {'ms': ms, 'style': style});

  static Future<void> setGlobalCrossfade(int ms, String style) async {
    try {
      await _method.invokeMethod('setCrossfade', {'ms': ms, 'style': style});
    } catch (_) {}
  }

  Future<void> setNext(
    String? mediaId, {
    String? title,
    String? artist,
    String? artworkUrl,
    bool isVideo = false,
  }) =>
      _call('setNext', {
        'mediaId': mediaId?.replaceFirst('yt-', '').trim(),
        'title': title ?? '',
        'artist': artist ?? '',
        'artworkUrl': artworkUrl ?? '',
        'isVideo': isVideo,
      });

  Future<void> resetCrossfadeDue() => _call('resetCrossfadeDue');

  Future<void> cancelCrossfade({bool keepOutgoingIfUnstarted = false}) =>
      _call('cancelCrossfade', {
        'keepOutgoingIfUnstarted': keepOutgoingIfUnstarted,
      });

  Future<int?> getVideoTextureId() async {
    try {
      return await _method.invokeMethod<int>('getVideoTextureId');
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> releaseVideoSurface() => _call('releaseVideoSurface');

  Future<void> playUrl({
    required String url,
    String? mediaId,
    String? videoUrl,
    bool useResolvedUrl = false,
    Map<String, String>? headers,
    String? title,
    String? artist,
    String? artworkUrl,
    int? startMs,
    double? loudnessDb,
    bool isVideo = false,
    int crossfadeMs = 0,
    String? crossfadeStyle,
  }) =>
      _call('play', {
        'url': url,
        'mediaId': ?mediaId,
        'videoUrl': ?videoUrl,
        if (useResolvedUrl) 'useResolvedUrl': true,
        'headers': ?headers,
        'title': ?title,
        'artist': ?artist,
        'artworkUrl': ?artworkUrl,
        'startMs': ?startMs,
        'loudnessDb': ?loudnessDb,
        'isVideo': isVideo,
        'crossfadeMs': crossfadeMs,
        'crossfadeStyle': ?crossfadeStyle,
      });

  Future<void> prefetch(List<String> mediaIds) =>
      _call('prefetch', {'mediaIds': mediaIds.map((id) => id.replaceFirst('yt-', '').trim()).toList()});

  Future<void> prewarm() => _call('prewarm');

  Future<void> clearAllCaches() => _call('clearAllCaches');

  Future<void> play(UrlSource source) =>
      _call('play', {'url': source.url, 'headers': source.headers});
  Future<void> pause() => _call('pause');
  Future<void> resume() => _call('resume');
  Future<void> stop() => _call('stop');
  Future<void> seek(Duration p) => _call('seek', {'ms': p.inMilliseconds});
  Future<void> setVolume(double v) => _call('setVolume', {'v': v});
  Future<void> setFadeVolume(double v) => _call('setFadeVolume', {'v': v});
  Future<double> getSystemVolume() async {
    try {
      final res = await _method.invokeMethod<num>('getSystemVolume');
      return res?.toDouble().clamp(0.0, 1.0) ?? 0.6;
    } catch (_) {
      return 0.6;
    }
  }

  Future<void> setSystemVolume(double v) =>
      _call('setSystemVolume', {'v': v.clamp(0.0, 1.0)});
  Future<void> setPlaybackRate(double rate) => _call('setFx', {'speed': rate});
  Future<void> setBalance(double balance) async {}
  Future<void> setLifecycle(bool isForeground) =>
      _call('setLifecycle', {'isForeground': isForeground});

  Future<({int positionMs, int durationMs, bool isPlaying})?> getPosition() async {
    try {
      final res = await _method.invokeMapMethod<String, dynamic>('getPosition');
      if (res == null) return null;
      return (
        positionMs: (res['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (res['durationMs'] as num?)?.toInt() ?? -1,
        isPlaying: res['isPlaying'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> setVideoViewport({
    required String state,
    int widthPx = 0,
    int heightPx = 0,
  }) => _call('setVideoViewport', {
    'state': state,
    'widthPx': widthPx,
    'heightPx': heightPx,
  });

  Future<void> dispose() async {
    _state = PlayerState.disposed;
    _fxTimer?.cancel();
    await _sub?.cancel();
    await _call('dispose');
    for (final c in [
      _stateC,
      _bufferingC,
      _posC,
      _durC,
      _errorC,
      _autoTransitionC,
      _videoSizeC,
      _videoSizeHintC,
      _videoUnavailableC,
      _xfDueC,
      _xfDueMediaC,
      _xfClockC,
      _xfC,
      _sysVolC,
      _audioFocusC,
    ]) {
      await c.close();
    }
    await _doneC.close();
  }

  // ---- FxEngine --------------------------------------------------------------
  Timer? _fxTimer;
  FxMap? _pendingFx;

  @override
  bool get isAvailable => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Latest-wins throttle (about 60 Hz) so dragging sliders never floods the channel.
  @override
  void applyFx(FxMap fx) {
    _pendingFx = fx;
    _fxTimer ??= Timer(const Duration(milliseconds: 16), () {
      _fxTimer = null;
      final p = _pendingFx;
      _pendingFx = null;
      if (p != null) unawaited(_call('setFx', p));
    });
  }

  @override
  Stream<List<double>> get spectrum => _sharedSpectrum;

  // Keep one native subscription until the last Dart listener detaches.
  static final Stream<List<double>> _sharedSpectrum = _spectrumCh
      .receiveBroadcastStream()
      .map((e) => (e as List).map((x) => (x as num).toDouble()).toList());
}

/// Global ZenPlayer platform helper for checking connectivity, volume normalization, and mono audio.
class ZenPlayer {
  ZenPlayer._();
  static final ZenPlayer instance = ZenPlayer._();
  static const MethodChannel _ch = MethodChannel('zenify/audio');

  Future<bool> isWifiConnected() async {
    try {
      final res = await _ch.invokeMethod<bool>('isWifiConnected');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setNormalizeVolume(bool enabled) async {
    try {
      await _ch.invokeMethod<void>('setNormalizeVolume', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> setMono(bool mono) async {
    try {
      await _ch.invokeMethod<void>('setMono', {'mono': mono});
    } catch (_) {}
  }
}

