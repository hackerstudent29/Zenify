import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui'
    show FontFeature, FontVariation, ImageFilter, TextBox, PathFillType;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderProxyBox, RenderTransform, PipelineOwner;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/track.dart';
import '../../services/crossfade_controller.dart';
import '../../services/lyrics_sync_service.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';

part 'lyrics_engine/lyrics_config.dart';
part 'lyrics_engine/lyrics_models.dart';
part 'lyrics_engine/lyrics_physics.dart';
part 'lyrics_engine/lyrics_line_motion.dart';
part 'lyrics_engine/lyrics_karaoke_renderer.dart';
part 'lyrics_engine/lyrics_phrase_renderer.dart';
part 'lyrics_engine/lyrics_wave_mesh.dart';
part 'lyrics_engine/lyrics_interlude.dart';
part 'lyrics_engine/lyrics_controls.dart';

/// Natural iOS-style lyric scrolling, shared by live and full lyrics.
class ZenifyLyricScrollPhysics extends BouncingScrollPhysics {
  const ZenifyLyricScrollPhysics({super.parent})
    : super(decelerationRate: ScrollDecelerationRate.normal);

  @override
  ZenifyLyricScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      ZenifyLyricScrollPhysics(parent: buildParent(ancestor));

  @override
  double get maxFlingVelocity => 5500.0;
}

// ---------------------------------------------------------------------------
// Connected sheet
// ---------------------------------------------------------------------------

class LyricsSheet extends StatefulWidget {
  const LyricsSheet({
    super.key,
    this.onImmersiveChanged,
    this.immersiveListenable,
    this.open = true,
    this.revealAnimation,
    this.lockTrackId,
    this.bottomControlsInset = 12.0,
    this.horizontalControlsInset,
    this.lyricsFadeBuilder,
    this.roomMode = false,
    this.onRoomSeek,
  });

  final ValueChanged<bool>? onImmersiveChanged;
  final ValueListenable<bool>? immersiveListenable;
  final bool open;
  final Animation<double>? revealAnimation;
  final String? lockTrackId;
  final double bottomControlsInset;
  final double? horizontalControlsInset;
  final Widget Function(Widget child)? lyricsFadeBuilder;
  final bool roomMode;
  final ValueChanged<Duration>? onRoomSeek;

  static Duration _ms(dynamic v) =>
      Duration(milliseconds: (v is num ? v : 0).toInt());

  static List<LyricLine> parseLines(List<Map<String, dynamic>> raw) {
    return raw.asMap().entries.map((entry) {
      final m = entry.value;
      final lineStart = _ms(m['timeMs'] ?? m['startMs']);
      Duration? nextDistinct;
      for (var j = entry.key + 1; j < raw.length; j++) {
        final t = _ms(raw[j]['timeMs'] ?? raw[j]['startMs']);
        if (t > lineStart) {
          nextDistinct = t;
          break;
        }
      }
      final rawWords = m['words'];
      final suppliedLineEnd = m['endMs'] ?? m['endTimeMs'] ?? m['end'];
      List<LyricWord>? words;
      if (rawWords is List && rawWords.isNotEmpty) {
        words = [];
        for (var idx = 0; idx < rawWords.length; idx++) {
          final w = rawWords[idx];
          if (w is Map) {
            final wordText = (w['word'] ?? w['text'] ?? '').toString();
            final start = LyricsSheet._ms(w['timeMs'] ?? w['startMs']);
            Duration end;
            final rawEnd = w['endMs'] ?? w['endTimeMs'];
            if (rawEnd is num && rawEnd > start.inMilliseconds) {
              end = Duration(milliseconds: rawEnd.toInt());
            } else if (idx + 1 < rawWords.length && rawWords[idx + 1] is Map) {
              final nextW = rawWords[idx + 1] as Map;
              final nextStart = LyricsSheet._ms(
                nextW['timeMs'] ?? nextW['startMs'],
              );
              end = nextStart > start
                  ? nextStart
                  : start + const Duration(milliseconds: 320);
            } else {
              final candidate = LyricsSheet._ms(suppliedLineEnd);
              end = candidate > start
                  ? candidate
                  : (nextDistinct != null && nextDistinct > start
                        ? start +
                              Duration(
                                milliseconds: (nextDistinct - start)
                                    .inMilliseconds
                                    .clamp(420, 2600)
                                    .toInt(),
                              )
                        : start + const Duration(milliseconds: 650));
            }
            final rawAcc = w['accent'];
            final double? acc = (rawAcc is num)
                ? rawAcc.toDouble().clamp(0.0, 1.0).toDouble()
                : null;
            final newLine = w['newLine'] == true;
            words.add(
              LyricWord(
                text: wordText,
                start: start,
                end: end,
                accent: acc,
                newLine: newLine,
              ),
            );
          }
        }
      }
      final rawEnd = m['endMs'] ?? m['endTimeMs'] ?? m['end'];
      Duration? derivedEnd = rawEnd is num ? _ms(rawEnd) : null;
      for (final w in words ?? const <LyricWord>[]) {
        if (derivedEnd == null || w.end > derivedEnd) derivedEnd = w.end;
      }
      final rawBacking = m['backing'] ?? m['isBacking'] ?? m['isBackground'];
      final explicitLane =
          m['alignment'] ??
          m['align'] ??
          m['textAlign'] ??
          m['lane'] ??
          m['position'];
      final alignment = explicitLane is String
          ? explicitLane
          : (m['isCentered'] == true || m['centered'] == true
                ? 'center'
                : (m['oppositeAligned'] == true ||
                          m['isOppositeAligned'] == true ||
                          m['rightAligned'] == true ||
                          m['isRightAligned'] == true
                      ? 'right'
                      : null));
      return LyricLine(
        start: LyricsSheet._ms(m['timeMs'] ?? m['startMs']),
        end: derivedEnd,
        text: (m['text'] ?? '').toString(),
        translation: m['translation']?.toString(),
        words: words,
        singer:
            (m['singer'] ??
                    m['agent'] ??
                    m['voice'] ??
                    m['speaker'] ??
                    m['agentId'] ??
                    m['voiceId'])
                ?.toString(),
        isBacking: rawBacking is bool ? rawBacking : null,
        groupId: m['groupId'] ?? m['blockId'],
        alignment: alignment,
      );
    }).toList();
  }

  /// Clears all per-song lyrics display overrides so every track uses the
  /// global Lyrics Appearance setting.
  static void clearSongLangOverrides() =>
      _LyricsSheetState.clearSongLangOverrides();

  @override
  State<LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<LyricsSheet> {
  static const _kLangPrefsKey = 'zenify_lyrics_song_langs_v1';
  static final Map<String, LyricsLang> _songLangs = {};
  static final ValueNotifier<int> _langPrefsVersion = ValueNotifier<int>(0);
  static bool _langHydrated = false;

  static LyricsLang _defaultLangFromSettings() =>
      switch (SettingsState.instance.lyricsDisplayMode) {
        'original' => LyricsLang.original,
        'english' => LyricsLang.english,
        _ => LyricsLang.both,
      };

  static void clearSongLangOverrides() {
    _songLangs.clear();
    _langPrefsVersion.value++;
    unawaited(
      SharedPreferences.getInstance()
          .then((prefs) => prefs.remove(_kLangPrefsKey))
          .catchError((_) => false),
    );
  }

  @override
  void initState() {
    super.initState();
    LyricsSyncService.instance.addListener(_onSavedOffset);
    SettingsState.instance.addListener(_onSettingsChanged);
    _langPrefsVersion.addListener(_onSavedOffset);
    if (!_langHydrated) {
      _langHydrated = true;
      unawaited(
        SharedPreferences.getInstance().then((prefs) {
          final raw = prefs.getString(_kLangPrefsKey);
          if (raw == null || raw.isEmpty) return;
          final decoded = jsonDecode(raw);
          if (decoded is! Map) return;
          var changed = false;
          for (final entry in decoded.entries) {
            final key = entry.key.toString();
            final val = entry.value?.toString();
            final parsed = LyricsLang.values.where((e) => e.name == val).firstOrNull;
            if (key.isNotEmpty && parsed != null && _songLangs[key] != parsed) {
              _songLangs[key] = parsed;
              changed = true;
            }
          }
          if (changed && mounted) setState(() {});
        }).catchError((_) {}),
      );
    }
  }

  static LyricsLang _langForTrack(String? trackId) {
    final fallback = _defaultLangFromSettings();
    final id = trackId?.trim() ?? '';
    if (id.isEmpty) return fallback;
    return _songLangs[id] ?? fallback;
  }

  static void _saveLangForTrack(String? trackId, LyricsLang lang) {
    final id = trackId?.trim() ?? '';
    if (id.isEmpty) return;
    _songLangs.remove(id);
    _songLangs[id] = lang;
    if (_songLangs.length > 500) {
      _songLangs.remove(_songLangs.keys.first);
    }
    final encoded = jsonEncode({
      for (final e in _songLangs.entries) e.key: e.value.name,
    });
    unawaited(
      SharedPreferences.getInstance()
          .then((prefs) => prefs.setString(_kLangPrefsKey, encoded))
          .catchError((_) => false),
    );
  }

  String _lastLyricsDisplayMode = SettingsState.instance.lyricsDisplayMode;

  void _onSettingsChanged() {
    final next = SettingsState.instance.lyricsDisplayMode;
    if (next == _lastLyricsDisplayMode) return;
    _lastLyricsDisplayMode = next;
    if (mounted) setState(() {});
  }

  void _onSavedOffset() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LyricsSyncService.instance.removeListener(_onSavedOffset);
    SettingsState.instance.removeListener(_onSettingsChanged);
    _langPrefsVersion.removeListener(_onSavedOffset);
    super.dispose();
  }

  Track? _frozenTrack;
  List<Map<String, dynamic>>? _frozenRawLines;
  List<LyricLine>? _frozenLines;
  bool _frozenSynced = false;
  bool _frozenLoading = false;
  bool _frozenPlaying = false;
  ValueListenable<Duration>? _frozenPosition;

  static List<LyricLine> _parseLines(List<Map<String, dynamic>> raw) =>
      LyricsSheet.parseLines(raw);

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerState>();
    return ValueListenableBuilder<XfadeSession?>(
      valueListenable: CrossfadeController.instance.session,
      builder: (context, xfSession, _) {
        final ownerId = player.lyricsTrackId;
        final exitingOldTrack =
            widget.lockTrackId != null &&
            ownerId != null &&
            ownerId != widget.lockTrackId &&
            _frozenRawLines != null;

        final Track? track = widget.roomMode
            ? player.roomCurrentTrack
            : (exitingOldTrack
                ? _frozenTrack
                : (xfSession?.from ?? player.currentTrack));
        final bool isLoading = exitingOldTrack
            ? _frozenLoading
            : player.isLoadingLyrics;
        final bool isSynced = exitingOldTrack
            ? _frozenSynced
            : player.lyricsSynced;
        final List<Map<String, dynamic>> rawLines = exitingOldTrack
            ? _frozenRawLines!
            : player.lyricsLines;
        final bool hasLyrics = rawLines.isNotEmpty;
        final ValueListenable<Duration> posListenable = widget.roomMode
            ? player.roomPositionNotifier
            : (exitingOldTrack
                ? (_frozenPosition ?? player.position)
                : (xfSession != null
                      ? CrossfadeController.instance.outPosition
                      : player.position));
        final bool isPlaying = exitingOldTrack ? false : player.isPlaying;

        if (!exitingOldTrack) {
          if (widget.open && !hasLyrics && !isLoading && xfSession == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              player.requestLyricsNow();
            });
          }
          _frozenTrack = track;
          _frozenLoading = isLoading;
          _frozenSynced = isSynced;
          _frozenPlaying = isPlaying;
          _frozenPosition = posListenable;
          if (!identical(_frozenRawLines, rawLines)) {
            _frozenRawLines = rawLines;
            _frozenLines = _parseLines(rawLines);
          }
        }

        if (isLoading && !hasLyrics) {
          return Center(
            child: Padding(
              // Lift the spinner up so it sits in the visual centre of the screen.
              padding: EdgeInsets.only(
                bottom: MediaQuery.sizeOf(context).height * 0.16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Loading lyrics...',
                    style: TextStyle(
                      fontFamily: _kTextFont,
                      fontFamilyFallback: _kFontFamilyFallback,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.65),
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (!hasLyrics) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lyrics_outlined,
                    size: 52,
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Lyrics Not Available',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: _kDisplayFont,
                      fontFamilyFallback: _kFontFamilyFallback,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track != null
                        ? 'Synchronized lyrics aren\'t available for "${track.title}".'
                        : 'No lyrics available for this track.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: _kTextFont,
                      fontFamilyFallback: _kFontFamilyFallback,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.55),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final rawLinesList = exitingOldTrack
            ? (_frozenLines ?? _parseLines(rawLines))
            : (_frozenLines ??= _parseLines(rawLines));
        final extracted = _LyricsCreditsExtractor.extract(
          rawLinesList,
          isSynced: isSynced,
          track: track,
          providerCredits: exitingOldTrack ? const [] : player.lyricsCredits,
        );
        final lines = extracted.lines;

        final isDuetTrack =
            track != null &&
            (track.artists.length >= 2 ||
                RegExp(
                  r'[,&]|\b(?:feat\.?|ft\.?)\b',
                  caseSensitive: false,
                ).hasMatch(track.artist));

        return LyricsView(
          lines: lines,
          credits: extracted.credits,
          isDuetTrack: isDuetTrack,
          nextLyrics: !exitingOldTrack && xfSession != null
              ? player.crossfadeLyricsPreview
              : const [],
          nextTitle: player.currentTrack?.title,
          nextPosition: !exitingOldTrack && xfSession != null
              ? player.position
              : null,
          initialOffsetMs: LyricsSyncService.instance.getOffsetMs(track?.id),
          onOffsetChanged: (ms) {
            final id = track?.id;
            if (id != null && id.isNotEmpty) {
              unawaited(LyricsSyncService.instance.setOffsetMs(id, ms));
            }
          },
          position: posListenable,
          isPlaying: _frozenPlaying && !exitingOldTrack,
          onSeek: widget.roomMode
              ? widget.onRoomSeek
              : (xfSession == null && !exitingOldTrack ? player.seek : null),
          onPlay: widget.roomMode
              ? null
              : () {
                  if (!player.isPlaying) {
                    unawaited(player.play());
                  }
                },
          isSynced: isSynced,
          onImmersiveChanged: widget.onImmersiveChanged,
          immersiveListenable: widget.immersiveListenable,
          open: widget.open,
          trackId: track?.id,
          initialLang: _langForTrack(track?.id),
          onLangChanged: (l) => _saveLangForTrack(track?.id, l),
          revealAnimation: widget.revealAnimation,
          bottomControlsInset: widget.bottomControlsInset,
          horizontalControlsInset: widget.horizontalControlsInset,
          lyricsFadeBuilder: widget.lyricsFadeBuilder,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// LyricsView
// ---------------------------------------------------------------------------

class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.lines,
    required this.position,
    this.credits = const [],
    this.isDuetTrack = false,
    this.nextLyrics = const [],
    this.nextTitle,
    this.nextPosition,
    this.isPlaying = true,
    this.onSeek,
    this.onPlay,
    this.initialOffsetMs = 0,
    this.onOffsetChanged,
    this.trackId,
    this.initialLang = LyricsLang.both,
    this.onLangChanged,
    this.isSynced = true,
    this.onImmersiveChanged,
    this.immersiveListenable,
    this.onShareLyrics,
    this.open = true,
    this.revealAnimation,
    this.bottomControlsInset = 12.0,
    this.horizontalControlsInset,
    this.lyricsFadeBuilder,
  });

  final List<LyricLine> lines;
  final List<String> credits;
  final bool isDuetTrack;
  final List<Map<String, dynamic>> nextLyrics;
  final String? nextTitle;
  final ValueListenable<Duration>? nextPosition;
  final ValueListenable<Duration> position;
  final bool isPlaying;
  final ValueChanged<Duration>? onSeek;
  final VoidCallback? onPlay;
  final int initialOffsetMs;
  final ValueChanged<int>? onOffsetChanged;
  final String? trackId;
  final LyricsLang initialLang;
  final ValueChanged<LyricsLang>? onLangChanged;
  final bool isSynced;
  final ValueChanged<bool>? onImmersiveChanged;
  final ValueListenable<bool>? immersiveListenable;
  final VoidCallback? onShareLyrics;
  final bool open;
  final Animation<double>? revealAnimation;
  final double bottomControlsInset;
  final double? horizontalControlsInset;
  final Widget Function(Widget child)? lyricsFadeBuilder;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _step = kLyricsSyncStepMs;
  static const _maxOffset = kLyricsSyncMaxOffsetMs;

  final _scroll = _LyricScrollController();
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_onFrame);

  late final AnimationController _revealCtl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
    reverseDuration: const Duration(milliseconds: 520),
  );
  Animation<double> get _reveal => widget.revealAnimation ?? _revealCtl;

  late List<_Item> _items;
  late List<GlobalKey> _keys;
  late String _sig;

  List<int> _dists = const [];

  late int _offsetMs = widget.initialOffsetMs;
  late LyricsLang _lang = widget.initialLang;

  int _active = -1; // latest singing line, never anticipated
  int _focusAnchor = -1; // independent visual scroll target
  bool _snapNextFollow = false;
  bool _followQueued = false;
  bool _forceFollow = false;
  int _followEpoch = 0;
  double? _drivenTarget;
  double? _driftStart;
  double _driftDurationMs = kLyricTravelMs.toDouble();
  _TravelCurve _motionCurve = const _TravelCurve();
  int? _driftAnchor;
  double? _phaseAtPixels;
  double _phaseTime = 0.0;
  final Map<int, double> _carriedOffsets = {};
  final Map<int, int> _groupOrder = {};
  final List<double> _events = [];
  double _lastTick = double.negativeInfinity;
  double _nextEvent = double.negativeInfinity;
  bool _canCoast = false;
  final _motionRevision = ValueNotifier<int>(0);
  late final Listenable _rowMotion = Listenable.merge([_scroll, _motionRevision]);
  bool _layoutFollowPending = false;
  int? _tappedIndex;
  double? _pendingSeekSec;
  bool _dispatchingSeek = false;
  Timer? _seekTimeout;

  void _clearPendingSeek({bool clearTap = false}) {
    _seekTimeout?.cancel();
    _seekTimeout = null;
    _pendingSeekSec = null;
    if (clearTap) _tappedIndex = null;
  }

  Timer? _layoutFollowTimer;
  final Map<int, double> _clusterEnds = {};
  final Map<int, double> _clusterStarts = {};
  Set<int> _activeIndices = const {};
  Set<int> _revealedIndices = const {};
  bool _manual = false;
  bool _isAutoScrolling = false;
  Timer? _resume;

  late bool _immersive = widget.immersiveListenable?.value ?? false;
  Timer? _idle;
  int _pointers = 0;

  double _clockSampleSec = 0;
  final Stopwatch _clockWatch = Stopwatch();
  double _clockCorrectionSec = 0;

  bool _didFirstFollow = false;
  bool _appActive = true;

  bool get _hasTranslation =>
      widget.lines.any((l) => (l.translation ?? '').trim().isNotEmpty);

  static String _signature(List<LyricLine> l) => Object.hashAll(
    l.map(
      (x) => Object.hash(
        x.start,
        x.end,
        x.text,
        x.translation,
        x.singer,
        x.isBacking,
        x.groupId,
        x.alignment,
        Object.hashAll(
          (x.words ?? const <LyricWord>[]).map(
            (w) => Object.hash(w.text, w.start, w.end, w.accent, w.newLine),
          ),
        ),
      ),
    ),
  ).toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sig = _signature(widget.lines);
    _rebuildItems();
    widget.immersiveListenable?.addListener(_onExternalImmersive);
    if (widget.isSynced) {
      widget.position.addListener(_onPosition);
      _syncClockSample(
        _posSeconds(),
        advancing: widget.isPlaying,
        discontinuity: true,
      );
      _publish(_posSeconds());
      _syncTicker();
      _queueFollow();
    }
    if (widget.immersiveListenable == null) _armIdle();

    if (widget.revealAnimation == null && widget.open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealCtl.forward();
      });
    }
  }

  @override
  void didUpdateWidget(covariant LyricsView old) {
    super.didUpdateWidget(old);
    if (old.immersiveListenable != widget.immersiveListenable) {
      old.immersiveListenable?.removeListener(_onExternalImmersive);
      widget.immersiveListenable?.addListener(_onExternalImmersive);
      if (widget.immersiveListenable != null) {
        _idle?.cancel();
        _onExternalImmersive();
      } else {
        _armIdle();
      }
    }
    if (old.position != widget.position || old.isSynced != widget.isSynced) {
      _clearPendingSeek(clearTap: true);
      old.position.removeListener(_onPosition);
      if (widget.isSynced) widget.position.addListener(_onPosition);
      _syncClockSample(
        _posSeconds(),
        advancing: widget.isPlaying,
        discontinuity: true,
      );
      _snapNextFollow = true;
      _manual = false;
      _resume?.cancel();
      if (widget.isSynced) _publish(_posSeconds());
    }
    final sig = identical(old.lines, widget.lines)
        ? _sig
        : _signature(widget.lines);
    if (sig != _sig || old.isSynced != widget.isSynced) {
      final wasCrossfading = old.nextLyrics.isNotEmpty;
      _clearPendingSeek(clearTap: true);
      _sig = sig;
      _rebuildItems();
      _resume?.cancel();
      _manual = false;
      if (wasCrossfading) {
        _didFirstFollow = true;
        _snapNextFollow = false;
        if (_scroll.hasClients) _scroll.jumpTo(0);
      } else {
        _didFirstFollow = false;
      }
      _snapNextFollow = true;
      _syncClockSample(
        _posSeconds(),
        advancing: widget.isPlaying,
        discontinuity: true,
      );
      _publish(_posSeconds());
      _queueFollow(force: true);
    }
    if ((old.trackId != widget.trackId || old.initialLang != widget.initialLang) &&
        _lang != widget.initialLang) {
      _lang = widget.initialLang;
    }
    if (old.initialOffsetMs != widget.initialOffsetMs &&
        _offsetMs != widget.initialOffsetMs) {
      _clearPendingSeek(clearTap: true);
      _offsetMs = widget.initialOffsetMs.clamp(-_maxOffset, _maxOffset).toInt();
      _resume?.cancel();
      _manual = false;
      _snapNextFollow = true;
      _publish(_posSeconds());
      _queueFollow(force: true);
    }
    if (old.isPlaying != widget.isPlaying ||
        old.isSynced != widget.isSynced ||
        old.position != widget.position)
      _syncTicker();

    if (old.open != widget.open && widget.revealAnimation == null) {
      widget.open ? _revealCtl.forward() : _revealCtl.reverse();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appActive == active) return;
    _appActive = active;
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.immersiveListenable?.removeListener(_onExternalImmersive);
    widget.position.removeListener(_onPosition);
    _clearPendingSeek(clearTap: true);
    _clockWatch.stop();
    _ticker.dispose();
    _revealCtl.dispose();
    _resume?.cancel();
    _layoutFollowTimer?.cancel();
    _idle?.cancel();
    _scroll.dispose();
    _motionRevision.dispose();
    _clock.dispose();
    super.dispose();
  }

  void _onExternalImmersive() {
    final v = widget.immersiveListenable?.value ?? false;
    _setImmersive(v);
  }

  // ----- idle (hide controls after 3s without touch) -----

  void _setImmersive(bool v) {
    if (_immersive == v || !mounted) return;
    setState(() => _immersive = v);
    widget.onImmersiveChanged?.call(v);
  }

  void _armIdle() {
    if (widget.immersiveListenable != null) return;
    _idle?.cancel();
    _idle = Timer(_kIdleHide, () {
      if (mounted && _pointers == 0) _setImmersive(true);
    });
  }

  void _pointerDown() {
    _pointers++;
    _idle?.cancel();
    if (widget.immersiveListenable == null) _setImmersive(false);
  }

  void _pointerUp() {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers == 0) {
      _armIdle();
      if (_manual &&
          _scroll.hasClients &&
          !_scroll.position.isScrollingNotifier.value)
        _onUserScrollEnd();
    }
  }

  // ----- items -----

  void _rebuildItems() {
    _driftStart = null;
    _driftAnchor = null;
    _phaseAtPixels = null;
    _groupOrder.clear();
    _events.clear();
    _canCoast = false;
    _carriedOffsets.clear();
    _layoutFollowPending = false;
    _clusterEnds.clear();
    _clusterStarts.clear();
    _active = -1;
    _focusAnchor = -1;
    _activeIndices = const {};
    _revealedIndices = const {};
    final L = widget.isSynced
        ? _spreadSimultaneous(widget.lines)
        : widget.lines;
    _keys = [];
    _items = [];
    if (!widget.isSynced) {
      for (final l in L) {
        final backing = l.isBacking ?? _isBackingText(l.text);
        final lane = l.alignment?.trim().toLowerCase().split('.').last;
        final center =
            lane == 'center' ||
            lane == 'centre' ||
            (lane == null && !backing && _isCenterHook(l.text));
        _items.add(
          _Item.line(
            0,
            0,
            l,
            right:
                lane == 'right' ||
                lane == 'end' ||
                (lane == null && _isRtl(l.text)),
            center: center,
            backing: backing,
          ),
        );
      }
      // Never leave an entire song 100% Right-aligned (unless RTL) or 100% Centered;
      // Left-only is valid for solo songs, Right/Center are only for multi-lane contrast.
      final nonRtlLeads = [
        for (final item in _items)
          if (!item.interlude &&
              !item.backing &&
              item.line != null &&
              !_isRtl(item.line!.text))
            item,
      ];
      if (nonRtlLeads.isNotEmpty) {
        final allRight = nonRtlLeads.every((it) => it.right && !it.center);
        final allCenter = nonRtlLeads.every((it) => it.center);
        if (allRight || allCenter) {
          for (var i = 0; i < _items.length; i++) {
            final it = _items[i];
            if (it.interlude || it.line == null || _isRtl(it.line!.text))
              continue;
            _items[i] = _Item.line(
              it.start,
              it.end,
              it.line!,
              right: false,
              center: false,
              backing: it.backing,
              grouped: it.grouped,
              scrollAnchor: it.scrollAnchor,
            );
          }
        }
      }
      _keys = List.generate(_items.length, (_) => GlobalKey());
      _computeDists();
      return;
    }
    double s(Duration d) => d.inMicroseconds / 1e6;

    double? knownEnd(LyricLine l) {
      double? result = l.end == null ? null : s(l.end!);
      for (final w in l.words ?? const <LyricWord>[]) {
        final end = s(w.end);
        result = result == null ? end : math.max(result, end);
      }
      return result;
    }

    final singers = <String>[];
    var hasExplicitAlignment = false;
    for (final l in L) {
      if (l.alignment != null && l.alignment!.trim().isNotEmpty) {
        hasExplicitAlignment = true;
      }
      if (l.isBacking ?? _isBackingText(l.text)) continue;
      final sg = _normSinger(l.singer);
      if (sg != null && !_kGroupSingers.contains(sg) && !singers.contains(sg)) {
        singers.add(sg);
      }
    }
    final duet = singers.length >= 2;
    final useSmartLanes = !duet && singers.isEmpty && !hasExplicitAlignment;

    int wordCountOf(String raw) =>
        raw.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

    var lastRight = false;
    var smartRight = false;
    var lastSmartSectionBreak = false;
    final flags = [for (final l in L) l.isBacking ?? _isBackingText(l.text)];
    bool isGrouped(int i) =>
        flags[i] &&
        ((i > 0 && flags[i - 1]) || (i + 1 < flags.length && flags[i + 1]));

    int? lastLeadItemIdx;
    Object? lastGroupId;
    final groupAnchors = <Object, int>{};

    if (L.isNotEmpty && s(L.first.start) >= _kInterludeMin) {
      _items.add(_Item.gap(0, s(L.first.start), scrollAnchor: 0));
    }
    for (var i = 0; i < L.length; i++) {
      final start = s(L[i].start);
      final hasNext = i + 1 < L.length;
      final nextStart = hasNext ? s(L[i + 1].start) : start + 4;
      var nextDistinct = start + 4.0;
      for (var j = i + 1; j < L.length; j++) {
        if (s(L[j].start) > start + _kSameStartEps) {
          nextDistinct = s(L[j].start);
          break;
        }
      }
      final known = knownEnd(L[i]);
      final fallbackEnd = math.max(
        start + (flags[i] ? 0.8 : 0.4),
        math.min(nextDistinct, start + 7),
      );
      final end = math.max(
        start + 0.25,
        (known != null && known > start + 0.15) ? known : fallbackEnd,
      );

      if (_isInstrumentalOrDots(L[i].text)) {
        final idx = _items.length;
        _items.add(
          _Item.gap(
            start,
            hasNext ? nextStart : math.max(start + 4.0, end),
            scrollAnchor: idx,
          ),
        );
        lastLeadItemIdx = null;
        lastGroupId = null;
        continue;
      }

      final backing = flags[i];
      final grouped = isGrouped(i);
      final sg = _normSinger(L[i].singer);
      bool center = false;
      bool right = false;

      if (backing) {
        if (useSmartLanes &&
            lastLeadItemIdx != null &&
            !_isRtl(L[i].text) &&
            !_items[lastLeadItemIdx].center &&
            (start - _items[lastLeadItemIdx].start) <= 2.8) {
          // Call-and-response backing vocals sit opposite their lead line.
          right = !_items[lastLeadItemIdx].right;
        } else {
          right = lastLeadItemIdx != null
              ? _items[lastLeadItemIdx].right
              : _isRtl(L[i].text);
        }
      } else if (sg != null && _kGroupSingers.contains(sg)) {
        // Center group vocals only for short 1-2 word cues; longer lines use Left/Right.
        if (wordCountOf(L[i].text) <= 2) {
          center = true;
        } else {
          right = lastRight;
        }
      } else if (useSmartLanes && !_isRtl(L[i].text)) {
        final rawTrim = L[i].text.trim();
        final speakerMatch = RegExp(
          r'^(chorus|all|both|together|crowd|hook|male|female|singer\s*[12])\s*[:\-]\s*',
          caseSensitive: false,
        ).firstMatch(rawTrim);
        final speaker = speakerMatch?.group(1)?.toLowerCase();
        final bodyText = speakerMatch != null
            ? rawTrim.substring(speakerMatch.end).trim()
            : rawTrim;
        final wc = wordCountOf(bodyText);

        if (speaker == 'female' || speaker == 'singer 2') {
          right = true;
          smartRight = true;
        } else if (speaker == 'male' || speaker == 'singer 1') {
          right = false;
          smartRight = false;
        } else if ((speaker == 'chorus' ||
                speaker == 'all' ||
                speaker == 'both' ||
                speaker == 'together' ||
                speaker == 'crowd' ||
                speaker == 'hook') &&
            wc <= 2) {
          center = true;
          lastSmartSectionBreak = true;
        } else if (wc <= 2 &&
            bodyText.length <= 14 &&
            lastLeadItemIdx != null &&
            (start - _items[lastLeadItemIdx].end) >= 4.0 &&
            (nextDistinct - end) >= 2.0) {
          // Only center a short 1-2 word cue when isolated between long gaps
          // so an ongoing singer's lane is never broken mid-verse.
          center = true;
          lastSmartSectionBreak = true;
        } else if (widget.isDuetTrack) {
          final prevLead = lastLeadItemIdx != null
              ? _items[lastLeadItemIdx]
              : null;
          final gapFromPrev = prevLead != null ? (start - prevLead.end) : 0.0;
          if (lastSmartSectionBreak || prevLead == null || gapFromPrev >= 0.85) {
            if (prevLead != null || lastSmartSectionBreak) {
              smartRight = !smartRight;
            }
            lastSmartSectionBreak = false;
          }
          right = smartRight;
        } else {
          // Solo song without explicit singer tags stays cleanly on the Left lane.
          right = false;
        }
      } else if (!duet) {
        right = _isRtl(L[i].text);
      } else if (sg == null) {
        right = lastRight;
      } else {
        right = singers.indexOf(sg) > 0;
      }
      // Explicit lanes win; backing vocals inherit their lead unless marked.
      final lane = L[i].alignment?.trim().toLowerCase().split('.').last;
      if (lane == 'left' || lane == 'start') {
        right = false;
        center = false;
      }
      if (lane == 'right' || lane == 'end') {
        right = true;
        center = false;
      }
      if (lane == 'center' || lane == 'centre' || lane == 'middle') {
        center = true;
        right = false;
      }
      if (backing && lane == null && lastLeadItemIdx != null) {
        center = _items[lastLeadItemIdx].center;
      }
      if (duet && !backing && !center) lastRight = right;

      final thisIdx = _items.length;
      int scrollAnchor = thisIdx;
      final groupId = L[i].groupId;
      final existingGroup = groupId == null ? null : groupAnchors[groupId];
      if (existingGroup != null && start - _items[existingGroup].start < 12.0) {
        scrollAnchor = existingGroup;
      } else if (groupId != null &&
          lastLeadItemIdx != null &&
          groupId == lastGroupId) {
        scrollAnchor = _items[lastLeadItemIdx].scrollAnchor ?? lastLeadItemIdx;
      } else if (backing && lastLeadItemIdx != null) {
        final parent = _items[lastLeadItemIdx];
        if (start - parent.end <= 1.8 && start >= parent.start) {
          scrollAnchor = parent.scrollAnchor ?? lastLeadItemIdx;
        }
      }
      // Only infer a shared phrase from close, overlapping vocal timing;
      // never merge ordinary consecutive main lines just because they are short.
      if (!backing && lastLeadItemIdx != null && L[i].groupId == null) {
        final lead = _items[lastLeadItemIdx];
        if (start - lead.start <= _kSameStartEps) {
          scrollAnchor = lead.scrollAnchor ?? lastLeadItemIdx;
        }
      }
      if (!backing) {
        lastLeadItemIdx = thisIdx;
        lastGroupId = L[i].groupId;
      }

      if (groupId != null) groupAnchors[groupId] = scrollAnchor;
      _items.add(
        _Item.line(
          start,
          end,
          L[i],
          right: right,
          center: center,
          backing: backing,
          grouped: grouped && scrollAnchor == thisIdx,
          scrollAnchor: scrollAnchor,
        ),
      );

      final coveredEnd = _items.fold<double>(
        end,
        (value, item) => item.interlude ? value : math.max(value, item.end),
      );
      if (known != null &&
          hasNext &&
          nextStart - coveredEnd >= _kInterludeMin) {
        final gapIdx = _items.length;
        _items.add(_Item.gap(coveredEnd, nextStart, scrollAnchor: gapIdx));
        lastLeadItemIdx = null;
        lastGroupId = null;
      }
    }
    // Never leave an entire song 100% Right-aligned (unless RTL) or 100% Centered;
    // Left-only is valid for solo songs, Right/Center are only for multi-lane contrast.
    final nonRtlLeads = [
      for (final item in _items)
        if (!item.interlude &&
            !item.backing &&
            item.line != null &&
            !_isRtl(item.line!.text))
          item,
    ];
    if (nonRtlLeads.isNotEmpty) {
      final allRight = nonRtlLeads.every((it) => it.right && !it.center);
      final allCenter = nonRtlLeads.every((it) => it.center);
      if (allRight || allCenter) {
        for (var i = 0; i < _items.length; i++) {
          final it = _items[i];
          if (it.interlude || it.line == null || _isRtl(it.line!.text))
            continue;
          _items[i] = _Item.line(
            it.start,
            it.end,
            it.line!,
            right: false,
            center: false,
            backing: it.backing,
            grouped: it.grouped,
            scrollAnchor: it.scrollAnchor,
          );
        }
      }
    }
    _keys = List.generate(_items.length, (_) => GlobalKey());
    for (var i = 0; i < _items.length; i++) {
      final a = _anchorFor(i);
      final item = _items[i];
      _groupOrder.putIfAbsent(a, () => _groupOrder.length);
      _clusterStarts[a] = math.min(_clusterStarts[a] ?? item.start, item.start);
      _clusterEnds[a] = math.max(_clusterEnds[a] ?? item.end, item.end);
    }
    // Index all discrete changes. Every frame still updates the painter
    // clock, but the UI only scans lyrics when crossing an event boundary.
    for (var i = 0; i < _items.length; i++) {
      final row = _items[i];
      final group = _anchorFor(i);
      final first = _clusterStarts[group] ?? row.start;
      final last = _clusterEnds[group] ?? row.end;
      _events.addAll([
        row.start, row.end, row.end + _graceFor(row),
        first - _kScrollLead, last - _kScrollLead, first, last,
        if (row.backing) math.min(first - .22, row.start - .28),
        if (row.backing) math.max(last, row.end) + .12,
      ]);
    }
    _events.sort();
    _computeDists();
  }

  double _graceFor(_Item row) => row.backing ? .12 : .17;

  double _eventAfter(double time) {
    var low = 0, high = _events.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_events[mid] <= time) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < _events.length ? _events[low] : double.infinity;
  }

  // ----- smooth clock (PlaybackClock interpolation) -----

  double _posSeconds() => widget.position.value.inMicroseconds / 1e6;

  double _raw() {
    final advancing = _ticker.isActive;
    if (!advancing) return math.max(0.0, _clockSampleSec);
    final elapsed = _clockWatch.elapsedMicroseconds / 1e6;
    final window = math.max(.22, _clockCorrectionSec.abs() * 2.5);
    return math.max(
      0.0,
      _clockSampleSec +
          elapsed +
          _clockCorrectionSec * (1.0 - _smoothUnit(elapsed / window)),
    );
  }

  void _syncClockSample(
    double actualSec, {
    required bool advancing,
    bool discontinuity = false,
  }) {
    final predicted = _raw();
    final delta = predicted - actualSec;

    // Preserve animation continuity between playback samples.
    // Explicit seeks and sync adjustments still reset immediately.
    _clockCorrectionSec =
        (!discontinuity && advancing && _ticker.isActive && delta.isFinite)
        ? delta
        : 0.0;

    _clockSampleSec = math.max(0.0, actualSec);

    _clockWatch.reset();

    if (advancing) {
      _clockWatch.start();
    } else {
      _clockWatch.stop();
    }
  }

  void _syncTicker() {
    if (!widget.isSynced) {
      _ticker.stop();
      _clockWatch.stop();
      return;
    }
    final want = _appActive && widget.isPlaying;
    if (want && !_ticker.isActive) {
      final sample = _pendingSeekSec == null ? _posSeconds() : _raw();
      _syncClockSample(sample, advancing: true, discontinuity: true);
      _ticker.start();
    } else if (!want && _ticker.isActive) {
      final sample = _pendingSeekSec == null ? _posSeconds() : _raw();
      _ticker.stop();
      _syncClockSample(sample, advancing: false, discontinuity: true);
      _publish(sample);
    }
  }

  void _onPosition() {
    final pos = _posSeconds();
    // PlayerState may emit the old position while the backend processes seek.
    // Do not let those samples pull the pressed lyric back down the screen.
    final requested = _pendingSeekSec;
    if (requested != null) {
      // PlayerState.seek publishes its target synchronously, before native
      // playback moves. Keep guarding against the previous tap's samples.
      if (_dispatchingSeek) return;
      final predicted = _raw();
      if (pos < requested - .025 || pos > predicted + .45 ||
          pos < predicted - .85) return;
      _clearPendingSeek();
      final confirmed = math.max(requested, pos);
      _syncClockSample(confirmed, advancing: _ticker.isActive);
      _publish(_raw());
      return;
    }
    if (_ticker.isActive) {
      final discontinuity = (pos - _raw()).abs() > 1.8;
      if (discontinuity && _tappedIndex == null) {
        _snapNextFollow = true;
        _resume?.cancel();
        _manual = false;
      }
      _syncClockSample(pos, advancing: true, discontinuity: discontinuity);
      if (discontinuity) _publish(pos);
    } else {
      if ((pos - _raw()).abs() > 1.8 &&
          _tappedIndex == null) {
        _snapNextFollow = true;
        _resume?.cancel();
        _manual = false;
      }
      _syncClockSample(pos, advancing: false, discontinuity: true);
      _publish(pos);
    }
  }

  void _onFrame(Duration elapsed) {
    _publish(_raw());
  }

  static bool _setEquals(Set<int> a, Set<int> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final v in a) {
      if (!b.contains(v)) return false;
    }
    return true;
  }

  int _anchorFor(int index) =>
      index < 0 ? -1 : (_items[index].scrollAnchor ?? index);

  int _visualAnchor(double eff, int singing) {
    // Preserve the existing animated tap-to-seek.
    final tapped = _tappedIndex;

    if (tapped != null && tapped < _items.length) {
      final a = _anchorFor(tapped);

      if (_pendingSeekSec != null ||
          (eff >= _items[tapped].start - .50 &&
              eff <= (_clusterEnds[a] ?? _items[tapped].end) + .25)) {
        return a;
      }

      _tappedIndex = null;
    }

    final current = _anchorFor(singing);

    if (current < 0) return current;

    final previous = _focusAnchor;

    // Protect unfinished backing vocals while following (unless snapping/seeking).
    if (!_snapNextFollow &&
        !_manual &&
        _didFirstFollow &&
        previous >= 0 &&
        previous < _items.length &&
        !_items[previous].interlude) {
      for (var k = 0; k < _items.length; k++) {
        final item = _items[k];

        if (item.backing &&
            _anchorFor(k) == previous &&
            item.start <= eff &&
            eff < item.end) {
          return previous;
        }
      }
    }

    // Do not anticipate during seeks, initial positioning
    // or paused playback, while still honoring any overlapping singing voice.
    if (!widget.isPlaying || !_didFirstFollow || _snapNextFollow || _manual) {
      var anchor = current;
      for (var k = 0; k <= singing; k++) {
        final item = _items[k];
        if (!item.interlude && item.start <= eff && eff < item.end) {
          anchor = math.min(anchor, _anchorFor(k));
        }
      }
      return anchor;
    }

    // Preserve the instrumental transition fix.
    if (_items[current].interlude) {
      return current;
    }

    // Preserve a previously anticipated destination.
    // Prevent the timeline from pulling the lyrics back.
    var anchor = math.max(current, previous);

    if (anchor >= _items.length) {
      anchor = current;
    }

    final anchorStart = _clusterStarts[anchor] ?? _items[anchor].start;

    if (eff < anchorStart) {
      return anchor;
    }

    // Keep overlapping / same-duration lines on screen until they actually
    // finish singing; only scroll them off the top after their end time.
    if (!_snapNextFollow &&
        !_manual &&
        _didFirstFollow &&
        previous >= 0 &&
        previous < _items.length &&
        !_items[previous].interlude) {
      final prevEnd = _clusterEnds[previous] ?? _items[previous].end;
      final overlapping = current > previous &&
          (_clusterStarts[current] ?? _items[current].start) + _kSameStartEps < prevEnd;
      if (eff < prevEnd - (overlapping ? 0.0 : _kScrollLead)) {
        return previous;
      }
    }

    // If playback has already advanced, follow that phrase
    // before attempting another anticipated transition.
    if (current > previous) {
      return current;
    }

    // Begin the gentle acceleration near the previous phrase's ending,
    // without changing vocal illumination or moving an unfinished ad-lib.
    final finished = _clusterEnds[anchor] ?? _items[anchor].end;
    if (eff < finished - _kScrollLead) {
      return anchor;
    }

    // Locate the upcoming independent phrase.
    for (var k = anchor + 1; k < _items.length; k++) {
      final item = _items[k];
      final next = _anchorFor(k);

      // Secondary and simultaneous vocals belonging
      // to the same phrase must not trigger scrolling.
      if (next <= anchor) continue;

      // Instrumental transitions use their existing logic.
      if (item.interlude) break;

      final nextStart = _clusterStarts[next] ?? item.start;

      // Move the next phrase into position before singing.
      if (nextStart + _kSameStartEps >= finished &&
          eff >= nextStart - _kScrollLead) {
        return next;
      }

      break;
    }

    return anchor;
  }

  Set<int> _computeActiveSet(double eff, int primaryActive) {
    if (!widget.isSynced || primaryActive < 0) return const {};
    final set = <int>{};
    for (var k = 0; k < _items.length; k++) {
      final item = _items[k];
      if (item.start > eff) continue;
      if (item.interlude) {
        if (eff < item.end) set.add(k);
        continue;
      }
      // The group owns scroll focus only. A later ad-lib must never keep
      // the finished lead bright until the end of the whole group.
      if (eff < item.end + _graceFor(item)) set.add(k);
    }
    return set;
  }

  void _publish(double raw) {
    if (!mounted) return;
    final eff = raw + _offsetMs / 1000;
    _clock.value = eff;
    final coast = widget.isPlaying && widget.isSynced && _didFirstFollow &&
        !_manual && !_snapNextFollow && _tappedIndex == null &&
        _pendingSeekSec == null;
    final sameInterval = _canCoast && coast && eff >= _lastTick && eff < _nextEvent;
    _lastTick = eff;
    _canCoast = coast;
    if (sameInterval) return;
    _nextEvent = _eventAfter(eff);
    final i = _indexFor(eff);
    final focus = _visualAnchor(eff, i);
    final changed = focus != _focusAnchor;
    _focusAnchor = focus;
    final nextSet = _computeActiveSet(eff, i);
    final revealed = <int>{
      for (var k = 0; k < _items.length; k++)
        if (_items[k].collapsible && _isTileRevealed(k)) k,
    };
    if (i != _active ||
        changed ||
        !_setEquals(_activeIndices, nextSet) ||
        !_setEquals(_revealedIndices, revealed)) {
      setState(() {
        _active = i;
        _activeIndices = nextSet;
        _revealedIndices = revealed;
        _computeDists();
      });
    }
    if (changed) _canCoast = false;
    if (changed || _snapNextFollow || !_didFirstFollow) _queueFollow();
  }

  int _indexFor(double eff) {
    if (!widget.isSynced) return -1;
    final n = _items.length;
    if (_active >= 0 &&
        _active < n &&
        _items[_active].start <= eff &&
        (_active + 1 >= n || _items[_active + 1].start > eff)) {
      return _active;
    }
    for (var i = n - 1; i >= 0; i--) {
      if (_items[i].start <= eff) return i;
    }
    return -1;
  }

  void _computeDists() {
    final n = _items.length;
    final d = List<int>.filled(n, 0);
    if (widget.isSynced) {
      var c = 0;
      for (var i = _focusAnchor + 1; i < n; i++) {
        d[i] = 1 + c;
        if (!_items[i].collapsible) c++;
      }
      c = 0;
      for (var i = math.min(_focusAnchor, n) - 1; i >= 0; i--) {
        d[i] = -(1 + c);
        if (!_items[i].collapsible) c++;
      }
    }
    _dists = d;
  }

  bool _isTileRevealed(int i) {
    final item = _items[i];

    if (!widget.isSynced || !item.collapsible) {
      return true;
    }

    final eff = _clock.value;

    // Preserve the original instrumental animation.
    if (item.interlude) {
      return eff >= item.start && eff < item.end;
    }

    final anchor = _anchorFor(i);

    final parentStart = _clusterStarts[anchor] ?? item.start;

    final phraseEnd = _clusterEnds[anchor] ?? item.end;

    // Reveal before the main lyric's first fill if timing allows,
    // and never cut off an unfinished backing vocal.
    final revealAt = math.min(
      parentStart - .22,
      item.start - .28,
    );

    final hideAt = math.max(
      phraseEnd,
      item.end,
    ) + .12;

    return eff >= revealAt && eff < hideAt;
  }

  // Native scroll position is the displayed position. No FLIP offsets and
  // no correctBy calls while render objects are laying out.
  void _queueFollow({bool force = false}) {
    _forceFollow = _forceFollow || force;
    if (_followQueued || !mounted) return;
    _followQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followQueued = false;
      final f = _forceFollow;
      _forceFollow = false;
      if (mounted) _follow(forceAnimated: f);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  double _collapsedBackingSpace(int i) {
    if (i <= 0 || !_items[i].backing || !_items[i].collapsible) return 0;
    final previous = _items[i - 1];
    return !previous.backing &&
            !previous.interlude &&
            _anchorFor(i) == _anchorFor(i - 1)
        ? 12.0
        : 0.0;
  }

  // Measure the destination in the *settled* layout. A closing row is
  // still present in the first layout pass, but must not count toward travel.
  double _closingGapHeight(int index, int focus) {
    final item = _items[index];
    if (!item.collapsible) return 0;
    // A departing backing row can still be visible during anticipation
    // and the 120 ms vocal grace period. Count its final spacer only.
    final departing = item.backing && index < focus &&
        _anchorFor(index) < focus &&
        _clock.value >= (_clusterEnds[_anchorFor(index)] ?? item.end) - _kScrollLead;
    if (!departing &&
        (_isTileRevealed(index) || _activeIndices.contains(index))) {
      return 0;
    }
    final box = _keys[index].currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return 0;
    final finalHeight = item.backing ? _collapsedBackingSpace(index) : 0.0;
    return math.max(0.0, box.size.height - finalHeight);
  }

  double _readingInset(double height) =>
      (height * .055).clamp(22.0, 42.0).toDouble();

  int get _followAnchor {
    final tapped = _tappedIndex;
    return tapped == null ? _focusAnchor : _anchorFor(tapped);
  }

  void _follow({bool forceAnimated = false}) {
    if (!widget.isSynced || !mounted || _manual || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!pos.hasContentDimensions) return;
    // A backing vocal seeks to its own timestamp but travels with its lead.
    final focusIdx = _followAnchor;
    double target = 0;
    double closingTotal = 0;
    double closingAbove = 0;
    for (var k = 0; k < _items.length; k++) {
      final closing = _closingGapHeight(k, focusIdx);
      closingTotal += closing;
      if (k < focusIdx) closingAbove += closing;
    }
    if (focusIdx >= 0 && focusIdx < _keys.length) {
      final ro = _keys[focusIdx].currentContext?.findRenderObject();
      if (ro == null || !ro.attached) return;
      final beforeReserve = _readingInset(pos.viewportDimension);
      target =
          RenderAbstractViewport.of(ro).getOffsetToReveal(ro, 0).offset -
          beforeReserve - closingAbove;
    }
    if (focusIdx == 0 || (focusIdx == 1 && _items.isNotEmpty && _items.first.interlude)) {
      target = pos.minScrollExtent;
    }
    final finalMax = math.max(
      pos.minScrollExtent,
      pos.maxScrollExtent - closingTotal,
    );
    target = target.clamp(pos.minScrollExtent, finalMax).toDouble();
    _snapNextFollow = false;
    final delta = target - pos.pixels;
    final first = !_didFirstFollow;
    _didFirstFollow = true;
    // Do not interrupt and restart an in-flight animation with a near-identical
    // destination during dot collapse or repeated post-layout notifications.
    if (_isAutoScrolling &&
        _drivenTarget != null &&
        (_drivenTarget! - target).abs() < 6.0) {
      return;
    }
    if (delta.abs() < .75 && !_isAutoScrolling) {
      _tappedIndex = null;
      return;
    }

    // Derive the previous segment's instantaneous velocity from its actual
    // native position before retargeting. This avoids re-starting at zero
    // speed when a rapid new lyric arrives during a glide.
    final previousVelocity = _currentGlideVelocity();
    final wasGliding = _isAutoScrolling;
    // Snapshot on-screen offsets before replacing a glide. Otherwise a rapid
    // handoff makes a delayed row jump to the native scroll position.
    final carry = <int, double>{};
    if (wasGliding && _driftStart != null) {
      for (final group in _groupOrder.keys) {
        if (_keys[group].currentContext == null || _dists[group].abs() > 11) {
          continue;
        }
        final dy = _lyricDriftOffset(group);
        if (dy.abs() > .05) carry[group] = dy;
      }
    }
    _carriedOffsets
      ..clear()
      ..addAll(carry);
    final epoch = ++_followEpoch;

    _isAutoScrolling = true;
    _drivenTarget = target;
    _driftStart = null;
    _phaseAtPixels = null;
    _layoutFollowPending = false;

    final reduce = MediaQuery.disableAnimationsOf(context);

    final animateRequested = forceAnimated || _tappedIndex != null;

    // Only jump without animation on initial open (first) or when OS animations are disabled.
    if (reduce || (!animateRequested && first)) {
      _scroll.jumpTo(target);
      _tappedIndex = null;

      _isAutoScrolling = false;
      _drivenTarget = null;
      _driftStart = null;
      _driftAnchor = null;
      _carriedOffsets.clear();
      _motionRevision.value++;
      return;
    }

    // Tapping, resuming and playback share one group travel profile.
    // Only the instrumental spacer uses a distance-dependent transition.
    final lyricTravel = focusIdx >= 0 &&
        focusIdx < _items.length &&
        !_items[focusIdx].interlude;
    final duration = lyricTravel
        ? kLyricTravelMs
        : (animateRequested
            ? (540 + delta.abs() * .45).round().clamp(540, 1000).toInt()
            : (630 + delta.abs() * .48).round().clamp(630, 900).toInt());

    // Match the old motion's direction and speed on interrupted segments.
    // Direction reversals/seeks ease in from rest instead of overshooting.
    final slope = wasGliding && delta.abs() > 1.0 &&
            previousVelocity * delta > 0
        ? (previousVelocity * (duration / 1000.0) / delta)
            .clamp(0.0, 2.1).toDouble()
        : 0.0;
    _motionCurve = _TravelCurve(slope);
    _driftStart = pos.pixels;
    _driftDurationMs = duration.toDouble();
    _driftAnchor = lyricTravel ? focusIdx : null;

    _scroll.animateTo(
      target,
      duration: Duration(milliseconds: duration),
      curve: _motionCurve,
    ).whenComplete(() {
      if (!mounted || epoch != _followEpoch) return;
      _isAutoScrolling = false;
      _drivenTarget = null;
      _driftStart = null;
      _driftAnchor = null;
      _carriedOffsets.clear();
      _phaseAtPixels = null;
      _tappedIndex = null;
      _motionRevision.value++;
      // A backing row may settle while the scroll is moving. Recheck once
      // after its layout animation rather than chase every intermediate frame.
      if (_layoutFollowPending && !_manual) {
        _layoutFollowPending = false;
        _layoutFollowTimer?.cancel();
        _layoutFollowTimer = Timer(const Duration(milliseconds: 120), () {
          if (mounted && !_manual && !_isAutoScrolling) _queueFollow();
        });
      }
    });
  }

  void _interruptGlide() {
    ++_followEpoch;
    _isAutoScrolling = false;
    _drivenTarget = null;
    _snapNextFollow = false;
    _driftStart = null;
    _driftAnchor = null;
    _carriedOffsets.clear();
    _phaseAtPixels = null;
    _layoutFollowPending = false;
    _motionRevision.value++;
    // Native drag activity itself interrupts automatic scrolling.
  }

  // Derive the time of the native scroll once per frame. The row transforms
  // share its phase, including frames dropped by the device or interrupted by
  // a seek. There are no independent row timers.
  double _glideTime(double start, double target) {
    final pixels = _scroll.position.pixels;
    if (_phaseAtPixels != pixels) {
      _phaseAtPixels = pixels;
      _phaseTime = _motionCurve.timeAt(_unitClamp((pixels - start) / (target - start)));
    }
    return _phaseTime;
  }

  double _currentGlideVelocity() {
    final start = _driftStart;
    final target = _drivenTarget;
    if (!_isAutoScrolling || start == null || target == null ||
        !_scroll.hasClients || (target - start).abs() < .5) return 0.0;
    return _motionCurve.slopeAt(_glideTime(start, target)) *
        (target - start) * 1000.0 / _driftDurationMs;
  }

  double _lyricDriftOffset(int index) {
    final start = _driftStart;
    final target = _drivenTarget;
    if (start == null || target == null || !_isAutoScrolling ||
        _manual || !_scroll.hasClients || (target - start).abs() < .5 ||
        index < 0 || index >= _items.length) return 0.0;
    final group = _anchorFor(index);
    final carry = _carriedOffsets[group] ?? 0.0;
    final anchor = _driftAnchor;
    // The destination and outgoing text travel together. Delay groups on
    // the trailing side only, mirroring the order when seeking backwards.
    final relative = anchor == null
        ? 0
        : (_groupOrder[group] ?? 0) - (_groupOrder[anchor] ?? 0);
    final rank = target >= start ? relative : -relative;
    if (rank <= 0 && carry == 0) return 0.0;
    final time = _glideTime(start, target);
    final phase = _motionCurve.phase(time, rank, _driftDurationMs);
    final fraction = _motionCurve.transform(phase);
    final travelled = _scroll.position.pixels - start;
    final distance = target - start;
    final lag = travelled - distance * fraction;
    // On very tall lines limit separation between adjacent paragraphs while
    // preserving the shape of the delay, including its trailing deceleration.
    final factor = math.min(1.0, 185.0 / distance.abs());
    return lag * factor + carry * (1.0 - fraction);
  }

  Widget _withLyricDrift(int index, Widget child) {
    final anchor = _anchorFor(index);
    final distance = anchor >= 0 && anchor < _dists.length ? _dists[anchor] : 0;
    final eligible = widget.isSynced && !_manual &&
        !MediaQuery.disableAnimationsOf(context) &&
        !_items[index].interlude && distance.abs() <= 11;
    return _LyricDrift(
      motion: eligible ? _rowMotion : null,
      offset: () => _lyricDriftOffset(index),
      child: child,
    );
  }

  void _onTileResize(int index, double delta, RenderBox box) {
    if (!mounted || _manual || index >= _followAnchor) {
      return;
    }
    if (_isAutoScrolling) {
      _layoutFollowPending = true;
      return;
    }
    // The in-flight destination already excludes the closing gap. Only verify
    // once the layout has settled, never chase the animated intermediate size.
    _layoutFollowTimer?.cancel();
    _layoutFollowTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted && !_manual && !_isAutoScrolling) _queueFollow();
    });
  }

  void _seekToLine(int i) {
    final line = _items[i].line;
    final seek = widget.onSeek;
    if (!widget.isSynced || line == null || seek == null) return;
    HapticFeedback.selectionClick();
    _resume?.cancel();
    _layoutFollowTimer?.cancel();
    _clearPendingSeek(clearTap: true);
    final seekMs = math.max(0, line.start.inMilliseconds - _offsetMs);
    final seconds = seekMs / 1000.0;
    if (_manual) setState(() => _manual = false);
    _tappedIndex = i;
    _pendingSeekSec = seconds;
    _snapNextFollow = false;
    final willPlay = widget.isPlaying || widget.onPlay != null;
    _syncClockSample(seconds, advancing: willPlay, discontinuity: true);
    _publish(seconds);
    _queueFollow(force: true);
    _seekTimeout = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted || _pendingSeekSec == null) return;
      // If the backend never acknowledges the seek, reconcile with real audio
      // instead of permanently locking playback to an optimistic position.
      _clearPendingSeek(clearTap: true);
      final actual = _posSeconds();
      _syncClockSample(
        actual,
        advancing: widget.isPlaying,
        discontinuity: true,
      );
      _snapNextFollow = true;
      _publish(actual);
      _queueFollow(force: true);
    });
    _dispatchingSeek = true;
    try {
      seek(Duration(milliseconds: seekMs));
    } finally {
      _dispatchingSeek = false;
    }
    // Some players emit no second sample when paused at the exact target.
    // Match the player's seek guard, then release without replaying the glide.
    if (mounted && _pendingSeekSec == seconds &&
        (_posSeconds() - seconds).abs() < .001) {
      _seekTimeout?.cancel();
      _seekTimeout = Timer(const Duration(milliseconds: 450), () {
        if (mounted) _clearPendingSeek();
      });
    }
    if (!widget.isPlaying) {
      widget.onPlay?.call();
    }
  }

  void _applyOffset(int value) {
    _clearPendingSeek(clearTap: true);
    _resume?.cancel();
    _layoutFollowTimer?.cancel();
    _manual = false;
    _snapNextFollow = true;
    setState(() => _offsetMs = value.clamp(-_maxOffset, _maxOffset).toInt());
    // Offset changes are timeline seeks even when audio stays paused.
    _syncClockSample(
      _posSeconds(),
      advancing: widget.isPlaying,
      discontinuity: true,
    );
    _publish(_posSeconds());
    _queueFollow(force: true);
    widget.onOffsetChanged?.call(_offsetMs);
  }

  void _changeOffset(int delta) {
    HapticFeedback.selectionClick();
    _applyOffset(_offsetMs + delta);
  }

  void _resetOffset() {
    HapticFeedback.lightImpact();
    _applyOffset(0);
  }

  void _onUserScrollEnd() {
    _resume?.cancel();
    _resume = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      if (_pointers > 0 ||
          (_scroll.hasClients && _scroll.position.isScrollingNotifier.value)) {
        _onUserScrollEnd();
        return;
      }
      setState(() => _manual = false);
      _queueFollow(force: true);
    });
  }

  String get _offsetLabel => formatLyricsOffsetLabel(_offsetMs);

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;

    // Keep the first line clear of the controls just like later phrases.
    // The inset is static while the shell's overlay fades in and out.
    final viewport = _LyricsViewportMask(
      enabled: widget.isSynced,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          const Color(0x75FFFFFF),
          Colors.white,
          Colors.white,
          const Color(0xDAFFFFFF),
          const Color(0x91FFFFFF),
          const Color(0x36FFFFFF),
          Colors.transparent,
        ],
        stops: const [0.0, .035, .105, .49, .64, .79, .92, 1.0],
              ).createShader(r),
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  // Flutter may emit UserScrollNotification when a viewport
                  // changes or driven activity goes idle. Only a real drag
                  // should suspend automatic lyrics follow.
                  if (n.depth != 0) return false;
                  final isUserDrag =
                      (n is ScrollStartNotification && n.dragDetails != null) ||
                      (n is ScrollUpdateNotification && n.dragDetails != null) ||
                      (n is OverscrollNotification && n.dragDetails != null);

                  if (isUserDrag) {
                    _resume?.cancel();
                    if (!_manual) {
                      _interruptGlide();
                      _tappedIndex = null;
                      setState(() => _manual = true);
                    }
                  } else if (n is ScrollEndNotification && _manual) {
                    _onUserScrollEnd();
                  }
                  return false;
                },
                child: SingleChildScrollView(
                  controller: _scroll,
                  physics: const ZenifyLyricScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: EdgeInsets.only(
                    top: widget.isSynced ? _readingInset(h * .80) : 16.0,
                    bottom: h * 0.82,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < _items.length; i++)
                        RepaintBoundary(
                          key: _keys[i],
                          child: _withLyricDrift(
                            i,
                            _LineTile(
                              item: _items[i],
                              followedByBacking:
                                  i + 1 < _items.length &&
                                  _items[i + 1].backing &&
                                  _anchorFor(i + 1) == _anchorFor(i),
                              index: i,
                              seeking: _tappedIndex != null,
                              lang: _lang,
                              clock: _clock,
                              reveal: _reveal,
                              synced: widget.isSynced,
                              current:
                                  widget.isSynced && _activeIndices.contains(i),
                              revealed: _isTileRevealed(i),
                              past:
                                  widget.isSynced &&
                                  !_items[i].interlude &&
                                  _clock.value >= _items[i].end,
                              dist: _dists[i].clamp(-4, 7),
                              manual: _manual,
                              collapsedBackingSpace: _collapsedBackingSpace(i),
                              onResize: _onTileResize,
                              onTap: () {
                                if (widget.onSeek != null) _seekToLine(i);
                              },
                            ),
                          ),
                        ),
                      if (widget.credits.isNotEmpty)
                        _LyricsCreditsFooter(credits: widget.credits),
                      if (widget.nextLyrics.isNotEmpty)
                        _NextSongLyrics(
                          title: widget.nextTitle,
                          lines: widget.nextLyrics,
                          position: widget.nextPosition,
                          manual: _manual,
                        ),
                    ],
                  ),
                ),
              ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _pointerDown(),
        onPointerUp: (_) => _pointerUp(),
        onPointerCancel: (_) => _pointerUp(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.lyricsFadeBuilder?.call(viewport) ?? viewport,
            if (widget.isSynced)
              Positioned(
                top: 2,
                right: 0,
                child: AnimatedBuilder(
                  animation: _reveal,
                  builder: (context, child) {
                    final v = Curves.easeOut.transform(
                      _reveal.value.clamp(0.0, 1.0),
                    );
                    return Opacity(
                      opacity: v,
                      child: Transform.translate(
                        offset: Offset(0, (v - 1) * 12),
                        child: child,
                      ),
                    );
                  },
                  child: AnimatedOpacity(
                    opacity: _immersive ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    child: IgnorePointer(
                      ignoring: _immersive,
                      child: _Controls(
                        showOffset: widget.isSynced,
                        offsetLabel: _offsetLabel,
                        offsetIsZero: _offsetMs == 0,
                        onMinus: () => _changeOffset(-_step),
                        onPlus: () => _changeOffset(_step),
                        onReset: _resetOffset,
                      ),
                    ),
                  ),
                ),
              ),
            if (_hasTranslation)
              Positioned(
                left: widget.horizontalControlsInset ??
                    math.max(24.0, MediaQuery.paddingOf(context).left + 16.0),
                bottom: widget.bottomControlsInset,
                child: AnimatedBuilder(
                  animation: _reveal,
                  builder: (context, child) {
                    final v = Curves.easeOut.transform(
                      _reveal.value.clamp(0.0, 1.0),
                    );
                    return Opacity(
                      opacity: v,
                      child: Transform.translate(
                        offset: Offset(0, (1 - v) * 10),
                        child: child,
                      ),
                    );
                  },
                  child: AnimatedOpacity(
                    opacity: _immersive ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    child: IgnorePointer(
                      ignoring: _immersive,
                      child: _LyricsTranslationButton(
                        lang: _lang,
                        onLang: (l) {
                          HapticFeedback.selectionClick();
                          _clearPendingSeek(clearTap: true);
                          setState(() => _lang = l);
                          widget.onLangChanged?.call(l);
                          _manual = false;
                          _snapNextFollow = true;
                          _queueFollow(force: true);
                        },
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A stable wrapper: never remount the scroll view when manual browsing starts.
/// PlayerShell handles the outer controls/edge fade, this handles reading depth.
class _LyricsViewportMask extends StatelessWidget {
  const _LyricsViewportMask({
    required this.enabled,
    required this.shaderCallback,
    required this.child,
  });
  final bool enabled;
  final ui.Shader Function(Rect) shaderCallback;
  final Widget child;
  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: enabled
        ? shaderCallback
        : (r) => const LinearGradient(
            colors: [Colors.black, Colors.black],
          ).createShader(r),
    child: child,
  );
}

/// Live-timed continuation of the incoming crossfade song's opening lyrics,
/// aligned to the exact 28px horizontal inset of regular [_LineTile] rows.
class _NextSongLyrics extends StatefulWidget {
  const _NextSongLyrics({
    required this.title,
    required this.lines,
    this.position,
    this.manual = false,
  });

  final String? title;
  final List<Map<String, dynamic>> lines;
  final ValueListenable<Duration>? position;
  final bool manual;

  @override
  State<_NextSongLyrics> createState() => _NextSongLyricsState();
}

class _NextSongLyricsState extends State<_NextSongLyrics>
    with SingleTickerProviderStateMixin {
  late List<_Item> _opening = _extractOpening(widget.lines);
  final ValueNotifier<double> _nextClock = ValueNotifier<double>(0.0);
  late final Ticker _ticker = createTicker(_onTick);
  double _anchorPosSec = 0.0;
  int _anchorMicros = 0;
  int _activeIdx = -1;

  static List<_Item> _extractOpening(List<Map<String, dynamic>> raw) {
    final parsed = LyricsSheet.parseLines(raw.take(18).toList());
    final items = <_Item>[];
    for (var i = 0; i < parsed.length && items.length < 6; i++) {
      final line = parsed[i];
      if (line.text.trim().isEmpty) continue;
      final start = line.start.inMilliseconds / 1000.0;
      final end = (line.end?.inMilliseconds ??
              (line.start.inMilliseconds + 4500)) /
          1000.0;
      items.add(
        _Item.line(
          start,
          math.max(start + 0.5, end),
          line,
          backing: line.isBacking == true,
          scrollAnchor: items.length,
        ),
      );
    }
    return items;
  }

  @override
  void initState() {
    super.initState();
    widget.position?.addListener(_onPosChanged);
    _syncFromPosition();
  }

  @override
  void dispose() {
    widget.position?.removeListener(_onPosChanged);
    _ticker.dispose();
    _nextClock.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _NextSongLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      oldWidget.position?.removeListener(_onPosChanged);
      widget.position?.addListener(_onPosChanged);
      _syncFromPosition();
    }
    if (!identical(oldWidget.lines, widget.lines)) {
      _opening = _extractOpening(widget.lines);
      _anchorPosSec = 0.0;
      _anchorMicros = 0;
      _activeIdx = -1;
      _nextClock.value = 0.0;
      if (_ticker.isActive) _ticker.stop();
      _syncFromPosition();
    }
  }

  void _onPosChanged() {
    _syncFromPosition();
  }

  void _syncFromPosition() {
    final pos = widget.position?.value ?? Duration.zero;
    final posSec = pos.inMilliseconds / 1000.0;
    _anchorPosSec = posSec;
    _anchorMicros = DateTime.now().microsecondsSinceEpoch;
    _updateClock(posSec);
    if (posSec > 0 && !_ticker.isActive && mounted) {
      _ticker.start();
    } else if (posSec <= 0 && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration _) {
    if (!mounted || _anchorPosSec <= 0) return;
    final nowUs = DateTime.now().microsecondsSinceEpoch;
    final elapsed = (nowUs - _anchorMicros) / 1000000.0;
    _updateClock(_anchorPosSec + elapsed.clamp(0.0, 0.8));
  }

  void _updateClock(double sec) {
    _nextClock.value = sec;
    final nextIdx = _activeLineIndex(sec);
    if (nextIdx != _activeIdx && mounted) {
      setState(() => _activeIdx = nextIdx);
    }
  }

  int _activeLineIndex(double sec) {
    if (_opening.isEmpty || sec <= 0) return -1;
    for (var i = _opening.length - 1; i >= 0; i--) {
      if (_opening[i].start <= sec) return i;
    }
    return -1;
  }

  @override
  Widget build(BuildContext context) {
    if (_opening.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _opening.length; i++)
          RepaintBoundary(
            child: _LineTile(
              item: _opening[i],
              followedByBacking:
                  i + 1 < _opening.length && _opening[i + 1].backing,
              index: i,
              lang: LyricsLang.original,
              clock: _nextClock,
              reveal: const AlwaysStoppedAnimation<double>(1.0),
              synced: true,
              current: _activeIdx >= 0 && i == _activeIdx,
              revealed: true,
              past: _activeIdx >= 0 && i < _activeIdx,
              dist: _activeIdx >= 0 ? math.max(0, i - _activeIdx) : i + 1,
              manual: widget.manual,
              onResize: (_, _, _) {},
              onTap: () {},
            ),
          ),
      ],
    );
  }
}

/// Extracts inline credit/header lines from lyrics and formats them for the
/// subtle bottom-of-lyrics footer (matching Apple Music).
class _LyricsCreditsExtractor {
  static final RegExp _explicitCreditRe = RegExp(
    r'^(written\s+by|lyrics\s+by|words\s+by|music\s+by|composed\s+by|produced\s+by|arranged\s+by|mixed\s+by|mastered\s+by|recorded\s+by|performed\s+by|vocals|writers?|songwriters?|lyricists?|composers?|producers?|arrangers?|credits?|作词|作詞|作曲|编曲|編曲|制作人|製作人|词曲|詞曲|词|曲|和声|和聲|混音|母带|母帶|录音|錄音|监制|監製|演唱|出品|发行|發行|작사|작곡|편곡)\s*[:：]\s*(.+)$',
    caseSensitive: false,
  );

  static String _normalizeLabel(String rawLabel) {
    final key = rawLabel.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    switch (key) {
      case 'written by':
      case 'lyrics by':
      case 'words by':
      case 'lyricist':
      case 'lyricists':
      case 'writer':
      case 'writers':
      case 'songwriter':
      case 'songwriters':
      case '作词':
      case '作詞':
      case '词':
      case '작사':
        return 'Written by';
      case 'composed by':
      case 'music by':
      case 'composer':
      case 'composers':
      case '作曲':
      case '曲':
      case '작곡':
        return 'Composed by';
      case 'arranged by':
      case 'arranger':
      case 'arrangers':
      case '编曲':
      case '編曲':
      case '편곡':
        return 'Arranged by';
      case 'produced by':
      case 'producer':
      case 'producers':
      case '制作人':
      case '製作人':
        return 'Produced by';
      case '词曲':
      case '詞曲':
        return 'Written & Composed by';
      default:
        return key.isEmpty
            ? 'Credits'
            : '${key[0].toUpperCase()}${key.substring(1)}';
    }
  }

  static String _formatNames(String raw) {
    if (!raw.contains('/')) return raw.trim();
    final parts = raw
        .split('/')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.length >= 2 ? parts.join(', ') : raw.trim();
  }

  static bool _looksLikeSlashCredits(String text) {
    if (text.contains('?') || text.contains('!')) return false;
    final slashCount = '/'.allMatches(text).length;
    if (slashCount < 1) return false;
    final parts = text
        .split('/')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2) return false;
    if (slashCount == 1 && !parts.every((p) => p.contains(' '))) return false;
    return parts.every((p) => p.length >= 2 && p.length <= 55);
  }

  static String _normMeta(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
      .trim();

  static bool _isTitleArtistHeader(String text, Track? track) {
    if (track == null || !text.contains(' - ')) return false;
    final title = _normMeta(track.title);
    final artist = _normMeta(track.artist);
    if (title.isEmpty || artist.isEmpty) return false;
    final normLine = _normMeta(text);
    return normLine == '$title $artist' || normLine == '$artist $title';
  }

  static ({List<LyricLine> lines, List<String> credits}) extract(
    List<LyricLine> rawLines, {
    required bool isSynced,
    Track? track,
    List<String> providerCredits = const [],
  }) {
    if (rawLines.isEmpty) {
      return (lines: rawLines, credits: providerCredits);
    }

    final kept = <LyricLine>[];
    final extractedCredits = <String>[];
    final seenCredits = <String>{};

    void addCredit(String credit) {
      final clean = credit.trim();
      if (clean.isEmpty) return;
      final key = clean.toLowerCase();
      if (seenCredits.add(key)) {
        extractedCredits.add(clean);
      }
    }

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i];
      final text = line.text.trim();
      final nearStart = i < 6 && (!isSynced || line.start <= const Duration(seconds: 20));
      final nearEnd = i >= rawLines.length - 4;

      if (i < 2 &&
          (!isSynced || line.start <= const Duration(seconds: 5)) &&
          _isTitleArtistHeader(text, track)) {
        continue;
      }

      final explicit = _explicitCreditRe.firstMatch(text);
      if (explicit != null && (nearStart || nearEnd || RegExp(r'[\u4e00-\u9fff\uac00-\ud7af]').hasMatch(explicit.group(1)!))) {
        final label = _normalizeLabel(explicit.group(1)!);
        final names = _formatNames(explicit.group(2)!);
        if (names.isNotEmpty) {
          addCredit('$label: $names');
        }
        continue;
      }

      if ((i < 4 && (!isSynced || line.start <= const Duration(seconds: 20)) || i >= rawLines.length - 3) &&
          _looksLikeSlashCredits(text)) {
        addCredit('Written by: ${_formatNames(text)}');
        continue;
      }

      kept.add(line);
    }

    for (final c in providerCredits) {
      addCredit(c);
    }

    if (kept.isEmpty) {
      return (lines: rawLines, credits: providerCredits);
    }
    return (lines: kept, credits: extractedCredits);
  }
}

class _LyricsCreditsFooter extends StatelessWidget {
  const _LyricsCreditsFooter({required this.credits});

  final List<String> credits;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < credits.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i + 1 < credits.length ? 4 : 0),
              child: Text(
                credits[i],
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  fontFamilyFallback: _kFontFamilyFallback,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
