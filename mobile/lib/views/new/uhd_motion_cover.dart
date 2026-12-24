import 'package:visibility_detector/visibility_detector.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../services/settings_service.dart';

/// Looping 320px motion artwork for New page chart/section covers,
/// backed by matching 320px JPEG posters for instant display & fallback.
class UhdMotionCover extends StatefulWidget {
  const UhdMotionCover({
    super.key,
    required this.assetId,
    required this.size,
    required this.radius,
    this.posterPath,
  });

  final String assetId;
  final String? posterPath;
  final double size;
  final double radius;

  static String? assetIdForTitle(String title) {
    final t = title.toLowerCase();
    if (t.contains('top 25')) return null;
    if (t.contains('shazam')) return '03_shazam';
    if (t.contains('spatial')) return '04_spatial_audio';
    if (t.contains('most-read') ||
        t.contains('most read') ||
        t.contains('lyrics')) {
      return '05_most_read_lyrics';
    }
    if (t.contains('sing')) return '06_sing';
    if (t.contains('fitness') || t.contains('workout')) return '07_fitness';
    if (t.contains('india')) return '02_india';
    if (t.contains('usa') || t.contains('united states')) return '18_usa';
    if (t.contains('uk') || t.contains('united kingdom')) return '19_uk';
    if (t.contains('canada')) return '20_canada';
    if (t.contains('radio') && t.contains('global')) return '08_radio_global';
    if (t.contains('global')) return '01_global';
    if (t.contains('pop')) return '09_radio_pop';
    if (t.contains('hip-hop') || t.contains('hip hop'))
      return '10_radio_hip_hop';
    if (t.contains('rock')) return '11_radio_rock';
    if (t.contains('alternative')) return '12_radio_alternative';
    if (t.contains('dance')) return '13_radio_dance';
    if (t.contains('electronic')) return '14_radio_electronic';
    if (t.contains('r&b') || t.contains('rnb')) return '15_radio_rnb';
    if (t.contains('country')) return '16_radio_country';
    if (t.contains('latin')) return '17_radio_latin';
    return null;
  }

  @override
  State<UhdMotionCover> createState() => _UhdMotionCoverState();
}

class _UhdMotionCoverState extends State<UhdMotionCover>
    with WidgetsBindingObserver {
  static const int _maxActiveVideos = 1;
  static final Set<_UhdMotionCoverState> _activeOwners = {};

  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SettingsState.instance.addListener(_motionChanged);
  }

  static final _waiting = <_UhdMotionCoverState>{};
  bool _reduced = SettingsState.instance.reduceMotion;
  void _motionChanged() {
    if (!mounted || _reduced == SettingsState.instance.reduceMotion) return;
    _reduced = SettingsState.instance.reduceMotion;
    setState(_sync);
  }

  void _release() {
    _waiting.remove(this);
    if (!_activeOwners.remove(this)) return;
    scheduleMicrotask(() {
      for (final next in _waiting.toList()) {
        if (_activeOwners.length >= _maxActiveVideos) break;
        _waiting.remove(next);
        if (next.mounted && next._active) next._sync();
      }
    });
  }

  final _visibilityKey = UniqueKey();
  bool _onScreen = false;
  bool _visible = false;
  bool get _active =>
      _onScreen &&
      _visible &&
      !SettingsState.instance.reduceMotion &&
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(_sync);
  }

  @override
  void didUpdateWidget(covariant UhdMotionCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetId != widget.assetId) {
      _disposeController();
      _failed = false;
    }
    _sync();
  }

  void _sync() {
    if (!_active) {
      _disposeController();
    } else if (_controller == null && !_failed) {
      if (_activeOwners.length >= _maxActiveVideos) {
        _waiting.add(this);
        return;
      }
      _waiting.remove(this);
      _activeOwners.add(this);
      unawaited(_initVideo());
    }
  }

  Future<void> _initVideo() async {
    final ctrl = VideoPlayerController.asset(
      'assets/chart_motion/motion/${widget.assetId}.mp4',
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = ctrl;
    try {
      await ctrl.initialize();
      if (!mounted || _controller != ctrl) {
        return;
      }
      await ctrl.setLooping(true);
      if (_controller != ctrl) return;
      await ctrl.setVolume(0);
      if (_active && _controller == ctrl) {
        await ctrl.play();
      }
      if (mounted && _controller == ctrl) {
        setState(() => _ready = true);
      }
    } catch (_) {
      if (mounted && _controller == ctrl) {
        setState(() => _failed = true);
      }
      if (_controller == ctrl) {
        _release();
        _controller = null;
        unawaited(ctrl.dispose());
      }
    }
  }

  void _disposeController() {
    _release();
    final c = _controller;
    _controller = null;
    _ready = false;
    if (c != null) {
      unawaited(c.dispose());
    }
  }

  @override
  void dispose() {
    SettingsState.instance.removeListener(_motionChanged);
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = !_active;
    final ctrl = _controller;
    final poster = Image.asset(
      widget.posterPath ?? 'assets/chart_motion/posters/${widget.assetId}.jpg',
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      cacheWidth: 320,
      filterQuality: FilterQuality.high,
    );

    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        final visible = info.visibleFraction >= .5;
        if (!mounted || visible == _onScreen) return;
        setState(() {
          _onScreen = visible;
          _sync();
        });
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox.square(
          dimension: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              poster,
              if (!reduce && !_failed && _ready && ctrl != null)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  builder: (_, opacity, child) =>
                      Opacity(opacity: opacity, child: child),
                  duration: const Duration(milliseconds: 200),
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: ctrl.value.size.width > 0
                          ? ctrl.value.size.width
                          : widget.size,
                      height: ctrl.value.size.height > 0
                          ? ctrl.value.size.height
                          : widget.size,
                      child: VideoPlayer(ctrl),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
