import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../design_system/widgets/album_playlist_cards.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/interactive_artists_text.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_search_field.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/artist_ref.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/motion_artwork_service.dart';
import '../../services/download_service.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../services/zen_player.dart' show AudioPlayer;
import '../../utils/media_normalizer.dart';
import 'artist_screen.dart';
import 'release_page_motion.dart';

/* ------------------------------------------------------------------ */
/*  Spring primitives                                                   */
/* ------------------------------------------------------------------ */
const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 38);
const _kReveal = SpringDescription(mass: 1, stiffness: 280, damping: 33);

/// Curve driven by a real spring so implicit animations overshoot and settle.
class _SpringCurve extends Curve {
  const _SpringCurve();
  static final _sim = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 200, damping: 17),
    0,
    1,
    0,
  );
  @override
  double transformInternal(double t) => _sim.x(t * 0.9);
}

const _spring = _SpringCurve();

/// Press-and-release with a real spring (squishy like iOS).
class _Press extends StatefulWidget {
  const _Press({required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  void _to(double v) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _c.animateWith(SpringSimulation(_kPress, _c.value, v, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _to(widget.scale),
    onTapUp: (_) => _to(1),
    onTapCancel: () => _to(1),
    onTap: widget.onTap,
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _c.value, child: child),
    ),
  );
}

/// Fade + rise entrance driven by a spring.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    void go() => _c.animateWith(SpringSimulation(_kReveal, 0, 1, 0));
    if (widget.delay == Duration.zero) {
      go();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) {
          go();
        }
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? widget.child
      : AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, child) => Opacity(
            opacity: _c.value.clamp(0.0, 1.0).toDouble(),
            child: Transform.translate(
              offset: Offset(0, (1 - _c.value) * 24),
              child: child,
            ),
          ),
        );
}

/* ------------------------------------------------------------------ */
/*  Small widgets                                                       */
/* ------------------------------------------------------------------ */
class _Img extends StatelessWidget {
  const _Img(
    this.url, {
    this.radius = 6.0,
    this.fallbackVideoId,
    this.targetSize = 400,
    this.widescreen = false,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });
  final String url;
  final double radius;
  final String? fallbackVideoId;
  final int targetSize;
  final bool widescreen;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: targetSize,
      memCacheWidth: targetSize,
      isBanner: widescreen,
      fit: fit,
      alignment: alignment,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: Container(color: AppColors.surface2),
      errorWidget: Container(
        color: AppColors.surface2,
        child: const Icon(
          Icons.music_note_rounded,
          color: AppColors.textTertiary,
        ),
      ),
    ),
  );
}

typedef _Eq = EqualizerBars;

class _SecHeader extends StatelessWidget {
  const _SecHeader(this.title, {this.onTap});
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      releaseUnit(context, 17),
      releaseUnit(context, 25),
      releaseUnit(context, 17),
      releaseUnit(context, 12),
    ),
    child: _Press(
      onTap: onTap,
      scale: 0.98,
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              style: TextStyle(
                color: Colors.white,
                fontSize: releaseUnit(context, 20),
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              CupertinoIcons.chevron_right,
              color: Colors.white70,
              size: releaseUnit(context, 14),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Round translucent button used in the action row (shuffle / add).
class _ActionCircle extends StatelessWidget {
  const _ActionCircle({
    required this.child,
    required this.onTap,
    this.active = false,
  });
  final Widget child;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final d = releaseUnit(context, 41);
    return _Press(
      scale: .95,
      onTap: onTap,
      child: SizedBox.square(
        dimension: math.max(44.0, d),
        child: Center(
          child: ReleaseHeroGlassCircle(
            diameter: d,
            active: active,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A release grouped from search results or album discovery.
class _Release {
  _Release(
    this.title,
    this.artist,
    this.cover, {
    this.browseId,
    this.isSingle = false,
    this.isPlaylist = false,
    this.year,
  });
  final String title, artist, cover;
  final String? browseId;
  final bool isSingle;
  final bool isPlaylist;
  final int? year;
  int count = 0;

  factory _Release.fromRef(AlbumReleaseRef r) => _Release(
    r.title,
    r.artist,
    r.coverUrl,
    browseId: r.browseId,
    isSingle: r.isSingle,
    isPlaylist: r.isPlaylist,
    year: r.year,
  )..count = r.isSingle ? 1 : 6;
}

List<_Release> _group(Iterable<Track> tracks, {String? skip}) {
  final map = <String, _Release>{};
  for (final t in tracks) {
    final a = t.album.trim();
    final isSingle =
        a.isEmpty ||
        a.toLowerCase() == 'single' ||
        AlbumResolver.isSingleReleaseTitle(a) ||
        AlbumResolver.isSingleReleaseTitle(t.title);
    final key = (a.isEmpty || a.toLowerCase() == 'single') ? t.title : a;
    if (skip != null && key.toLowerCase() == skip.toLowerCase()) continue;
    final r = map.putIfAbsent(
      key,
      () => _Release(
        key,
        t.artist,
        t.coverUrl,
        browseId: AlbumResolver.sanitizeAlbumBrowseId(t.albumBrowseId),
        isSingle: isSingle,
      ),
    );
    r.count++;
  }
  return map.values.toList();
}

/* ------------------------------------------------------------------ */
/*  Screen                                                              */
/* ------------------------------------------------------------------ */
class AlbumScreen extends StatefulWidget {
  const AlbumScreen({
    super.key,
    required this.albumTitle,
    required this.artistName,
    this.coverUrl,
    this.initialTracks,
    this.browseId,
    this.motionUrl,
    this.isVideo = false,
    this.isSingle = false,
  });

  final String albumTitle;
  final String artistName;
  final String? coverUrl;
  final List<Track>? initialTracks;
  final String? browseId;
  final bool isVideo;
  final bool isSingle;

  /// Optional short muted video loop (Apple-style motion artwork).
  final String? motionUrl;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _sc = ScrollController();
  List<Track> _tracks = [];
  List<Track> _artistPool = [];
  List<Track> _similarVideoPool = [];
  List<Track> _albumMusicVideos = [];
  List<Track> _moreArtistVideos = [];
  List<_Release> _moreByArtist = [];
  List<_Release> _otherVersions = [];
  List<_Release> _youMightAlsoLike = [];
  List<_Release> _featuredPlaylists = [];
  List<AlbumArtistRef> _albumArtistRefs = [];
  bool _extrasLoaded = false;
  final Map<String, String> _videoArtistImages = {};
  ValidatedAlbumResult? _parentAlbum;
  bool _loading = true;
  bool _expanded = false;
  String? _resolvedCover;

  // Rich metadata fields
  String? _resolvedAlbumTitle;
  String? _resolvedArtistName;
  List<String> _albumArtists = [];
  int? _releaseYear;
  String? _recordLabel;
  String? _albumType;
  String? _description;

  // Dominant colour extracted from the supplied release artwork.
  Color _tint = const Color(0xFF3A3A3C);
  String? _coverKey;

  // Actual supplied motion artwork only; no synthetic sensor drift.
  VideoPlayerController? _video;
  bool _videoReady = false;
  bool _reduceMotion = false;
  bool _routeActive = true;
  bool _appResumed = true;
  bool _scrolling = false;
  bool _heroVisible = true;
  double _heroH = 420;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final init = widget.initialTracks;
    if (init != null && init.isNotEmpty) {
      _tracks = init;
      _inspectTracksMetadata();
      // If only 1 placeholder song was passed, keep loading spinner active while fetching full album
      _loading = init.length <= 1;
    } else {
      _loading = true;
    }
    _loadAlbum();
    if (widget.isVideo ||
        (widget.initialTracks != null &&
            widget.initialTracks!.isNotEmpty &&
            widget.initialTracks!.first.isVideo)) {
      _loadMore();
    }
    LibraryStore.instance.ensureLoaded();
    LibraryStore.instance.addListener(_onLibrary);
    _sc.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  String? _decorativeVideoUrl;
  bool _motionLookupStarted = false;

  bool get _canShowMotion =>
      !_reduceMotion &&
      _appResumed &&
      _heroVisible &&
      _routeActive &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _loadReleaseMotion() async {
    _motionLookupStarted = true;
    final release = widget;
    final url =
        release.motionUrl ??
        await MotionArtworkService.instance.resolveRelease(
          release.albumTitle,
          release.artistName,
          isSingle: release.isSingle,
        );
    if (!mounted ||
        widget.albumTitle != release.albumTitle ||
        widget.artistName != release.artistName ||
        url == null ||
        url.isEmpty)
      return;
    _decorativeVideoUrl = url;
    _syncMotion();
  }

  Future<void> _initVideo(String url) async {
    if (await AudioPlayer.isMeteredConnection() ||
        !mounted ||
        !_canShowMotion ||
        _video != null) {
      return;
    }
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _video = controller;
    try {
      await controller.initialize();
      if (!mounted || _video != controller) return;
      await controller.setLooping(true);
      if (!mounted || _video != controller) return;
      await controller.setVolume(0);
      if (!mounted || _video != controller) return;
      await controller.play();
      if (!mounted || _video != controller) return;
      setState(() => _videoReady = true);
    } catch (_) {
      if (!mounted || _video != controller) return;
      _video = null;
      _decorativeVideoUrl = null;
      await controller.dispose();
    }
  }

  void _onScroll() {
    final vis = _offset < _heroH * 0.8;
    if (vis != _heroVisible) {
      setState(() => _heroVisible = vis);
      _syncMotion();
    }
  }

  bool _onScrollNote(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification && !_scrolling) {
      _scrolling = true;
      _syncMotion();
    } else if (n is ScrollEndNotification && _scrolling) {
      _scrolling = false;
      _syncMotion();
    }
    return false;
  }

  /// One place that decides what is allowed to move right now:
  /// nothing when reduce-motion is on, the screen is covered, or the hero is
  /// off-screen; drift/breathing also rest while the finger is scrolling or app is backgrounded.
  void _syncMotion() {
    if (!mounted) return;
    if (!_canShowMotion) {
      final controller = _video;
      if (controller != null) {
        setState(() {
          _video = null;
          _videoReady = false;
        });
        unawaited(controller.dispose());
      }
      return;
    }
    final video = _video;
    if (_scrolling) {
      if (video?.value.isPlaying == true) unawaited(video!.pause());
      return;
    }
    if (video != null && _videoReady && !video.value.isPlaying) {
      unawaited(video.play());
    }
    final url = _decorativeVideoUrl;
    if (_video == null && url != null) {
      unawaited(_initVideo(url));
    } else if (!_motionLookupStarted) {
      unawaited(_loadReleaseMotion());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    if (_appResumed != isResumed) {
      _appResumed = isResumed;
      _syncMotion();
    }
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  final _albumQuery = TextEditingController();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LibraryStore.instance.removeListener(_onLibrary);
    _sc.removeListener(_onScroll);
    _video?.dispose();
    _albumQuery.dispose();
    _sc.dispose();
    super.dispose();
  }

  bool get _isPlaylistView {
    if ((_albumType ?? '').toLowerCase() == 'playlist') return true;
    final bId = (widget.browseId ?? '').trim();
    return !widget.isSingle &&
        (bId.startsWith('VLPL') ||
            bId.startsWith('PL') ||
            bId.startsWith('RD'));
  }

  /* ---------------------------- data ---------------------------- */
  bool get _isSingleReleaseView =>
      widget.isSingle ||
      (!_isVideoAlbum &&
          (_albumType?.toLowerCase() == 'single' ||
              (_tracks.length == 1 &&
                  AlbumResolver.isSingleReleaseTitle(_displayAlbumTitle))));

  Future<void> _loadAlbum() async {
    try {
      if (_isVideoAlbum) {
        if (mounted) {
          setState(() {
            _tracks =
                (widget.initialTracks != null &&
                    widget.initialTracks!.isNotEmpty)
                ? widget.initialTracks!
                      .map((t) => t.copyWith(isVideo: true))
                      .toList()
                : [
                    Track(
                      id: '',
                      title: widget.albumTitle,
                      artist: widget.artistName,
                      album: 'Music Video',
                      coverUrl: widget.coverUrl ?? '',
                      isVideo: true,
                    ),
                  ];
            _loading = false;
          });
          _inspectTracksMetadata();
        }
        return;
      }

      var bId = widget.browseId ?? '';
      final firstTrack = widget.initialTracks?.isNotEmpty == true
          ? widget.initialTracks!.first
          : null;
      if (bId.isEmpty &&
          firstTrack?.albumBrowseId != null &&
          firstTrack!.albumBrowseId!.isNotEmpty) {
        bId = firstTrack.albumBrowseId!;
      }

      // If we were opened from a song (firstTrack != null), NEVER treat bId as a playlist!
      // A song belongs to its original album, not a user-created or curated playlist.
      final bool isExplicitPlaylist =
          firstTrack == null &&
          (bId.startsWith('VL') ||
              bId.startsWith('PL') ||
              bId.startsWith('RD'));

      if (isExplicitPlaylist) {
        final pRes = await InnerTubeService.instance.getPlaylist(bId);
        if (pRes != null && pRes.tracks.isNotEmpty) {
          if (mounted) {
            setState(() {
              _tracks = pRes.tracks;
              if (pRes.coverUrl.isNotEmpty) {
                _resolvedCover = pRes.coverUrl;
              }
              if (pRes.title.isNotEmpty) {
                _resolvedAlbumTitle = MediaNormalizer.cleanAlbumTitle(
                  pRes.title,
                );
              }
              if (pRes.author.isNotEmpty) {
                _resolvedArtistName = MediaNormalizer.formatArtists(
                  pRes.author,
                );
              }
              _loading = false;
            });
            _inspectTracksMetadata();
          }
          return;
        }
      }

      // Sanitize browseId so playlist IDs never hijack an album/single view
      bId = AlbumResolver.sanitizeAlbumBrowseId(bId) ?? '';

      // If bId is missing or not a true album release ID (MPREb_), resolve via WatchNext
      // and validate against variant mismatches (e.g. Unplugged / Remix).
      if ((bId.isEmpty || !bId.startsWith('MPREb_')) && firstTrack != null) {
        final details = await InnerTubeService.instance.resolveSongAlbumDetails(
          firstTrack.id,
        );
        if (details != null) {
          final sourceCtx = '${firstTrack.title} ${firstTrack.album}'.trim();
          final candTitle = details.albumTitle ?? '';
          if (AlbumResolver.isValidAlbumBrowseId(details.albumBrowseId) &&
              !AlbumResolver.isVariantConflict(sourceCtx, candTitle)) {
            bId = details.albumBrowseId!;
          }
          if (candTitle.isNotEmpty &&
              !AlbumResolver.isVariantConflict(sourceCtx, candTitle)) {
            _resolvedAlbumTitle = widget.isSingle
                ? MediaNormalizer.cleanTitle(candTitle)
                : MediaNormalizer.cleanAlbumTitle(candTitle);
          }
          if (details.artistName != null && details.artistName!.isNotEmpty) {
            _resolvedArtistName = MediaNormalizer.formatArtists(
              details.artistName!,
            );
          }
        }
      }

      final res = await InnerTubeService.instance.getAlbum(
        bId,
        albumTitle: widget.isSingle
            ? MediaNormalizer.stripIdNoise(
                MediaNormalizer.cleanTitle(
                  _resolvedAlbumTitle ?? widget.albumTitle,
                ),
              )
            : MediaNormalizer.stripIdNoise(
                MediaNormalizer.cleanAlbumTitle(
                  _resolvedAlbumTitle ?? widget.albumTitle,
                ),
              ),
        artistName: MediaNormalizer.stripIdNoise(
          MediaNormalizer.formatArtists(
            _resolvedArtistName ?? widget.artistName,
          ),
        ),
        videoId: firstTrack?.id,
        songTitle: firstTrack?.title,
        isSingle: widget.isSingle,
        isVideo: false,
      );

      if (res != null && res.tracks.isNotEmpty) {
        final candidateTitle = res.title ?? widget.albumTitle;
        final candidateArtist = res.artist ?? widget.artistName;
        // Validate album when opened from a specific song so wrong albums/Unplugged editions are rejected
        final bool passesSongValidation =
            firstTrack == null ||
            widget.isSingle ||
            !AlbumResolver.isVariantConflict(
                  '${firstTrack.title} ${firstTrack.album}',
                  candidateTitle,
                ) &&
                res.tracks.any(
                  (t) =>
                      !AlbumResolver.isVariantConflict(
                        firstTrack.title,
                        t.title,
                      ) &&
                      AlbumResolver.titlesMatch(firstTrack.title, t.title) &&
                      (AlbumResolver.artistsOverlap(
                            firstTrack.artist,
                            t.artist,
                          ) ||
                          AlbumResolver.artistsOverlap(
                            firstTrack.artist,
                            candidateArtist,
                          )),
                );

        if (passesSongValidation) {
          if (mounted) {
            setState(() {
              _tracks = res.tracks;
              if (res.coverUrl.isNotEmpty) _resolvedCover = res.coverUrl;
              if (res.title != null && res.title!.isNotEmpty) {
                _resolvedAlbumTitle =
                    (widget.isSingle || res.tracks.length == 1)
                    ? MediaNormalizer.cleanTitle(res.title!)
                    : MediaNormalizer.cleanAlbumTitle(res.title!);
              }
              if (res.artist != null && res.artist!.isNotEmpty) {
                _resolvedArtistName = MediaNormalizer.formatArtists(
                  res.artist!,
                );
              }
              if (res.artists != null && res.artists!.isNotEmpty) {
                _albumArtists = res.artists!;
              }
              if (res.year != null && res.year! > 0) {
                _releaseYear = res.year;
              }
              if (res.label != null && res.label!.isNotEmpty) {
                _recordLabel = res.label;
              }
              if (res.description != null && res.description!.isNotEmpty) {
                _description = res.description;
              }
              if (res.albumType != null && res.albumType!.isNotEmpty) {
                _albumType = widget.isSingle && res.tracks.length <= 1
                    ? 'Single'
                    : res.albumType;
              }
              _loading = false;
            });
            _inspectTracksMetadata();
            _resolveParentAlbumForSingle();
            _loadAlbumExtras();
          }
          return;
        }
      }

      // Strictly validated fallback when getAlbum returns nothing or fails validation:
      // only match same-artist, non-variant tracks matching this release title — never dump random tracks.
      final queryTitle = MediaNormalizer.stripIdNoise(widget.albumTitle);
      final queryArtist = MediaNormalizer.stripIdNoise(widget.artistName);
      final r = await InnerTubeService.instance.search(
        '$queryTitle $queryArtist'.trim(),
      );
      final validatedMatches = r.where((t) {
        if (AlbumResolver.isVideoTrack(t)) return false;
        if (AlbumResolver.isVariantConflict(
          queryTitle,
          '${t.title} ${t.album}',
        )) {
          return false;
        }
        if (!AlbumResolver.artistsOverlap(queryArtist, t.artist)) return false;
        if (widget.isSingle || firstTrack != null) {
          return AlbumResolver.titlesMatch(
            firstTrack?.title ?? queryTitle,
            t.title,
          );
        }
        return AlbumResolver.titlesMatch(queryTitle, t.album);
      }).toList();

      if (mounted) {
        setState(() {
          if (firstTrack != null) {
            _tracks = [firstTrack];
            _albumType = 'Single';
          } else if (validatedMatches.isNotEmpty) {
            _tracks = validatedMatches;
          } else {
            _tracks = widget.initialTracks ?? [];
          }
          _loading = false;
        });
        _inspectTracksMetadata();
        _resolveParentAlbumForSingle();
        _loadAlbumExtras();
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _resolveParentAlbumForSingle() {
    if (_isVideoAlbum || _tracks.isEmpty) return;
    final isSing =
        widget.isSingle ||
        _albumType?.toLowerCase() == 'single' ||
        _tracks.length == 1;
    if (!isSing) return;

    AlbumResolver.resolveValidatedParentAlbumForTrack(
          _tracks.first,
          excludeBrowseId: _resolvedBrowseId,
        )
        .then((res) {
          if (mounted && res != null) {
            setState(() => _parentAlbum = res);
          }
        })
        .catchError((_) {});
  }

  void _inspectTracksMetadata() {
    if (_tracks.isEmpty) {
      return;
    }

    if (_resolvedAlbumTitle == null || _resolvedAlbumTitle!.isEmpty) {
      final firstAlbum = _tracks.first.album;
      if (firstAlbum.isNotEmpty &&
          firstAlbum != 'Single' &&
          !firstAlbum.startsWith('UC')) {
        _resolvedAlbumTitle = widget.isSingle
            ? MediaNormalizer.cleanTitle(firstAlbum)
            : MediaNormalizer.cleanAlbumTitle(firstAlbum);
      }
    }

    if (_resolvedArtistName == null || _resolvedArtistName!.isEmpty) {
      final firstArtist = _tracks.first.artist;
      if (firstArtist.isNotEmpty &&
          !firstArtist.startsWith('UC') &&
          firstArtist != 'Unknown Artist') {
        _resolvedArtistName = MediaNormalizer.formatArtists(firstArtist);
      }
    }

    if (_releaseYear == null) {
      final reg = RegExp(r'\b(19\d\d|20\d\d)\b');
      final match =
          reg.firstMatch(widget.albumTitle) ??
          reg.firstMatch(_tracks.first.album);
      if (match != null) {
        _releaseYear = int.tryParse(match.group(1)!);
      }
    }

    if (mounted) setState(() {});
  }

  Future<void> _loadMore() async {
    if (_isVideoAlbum) {
      final rawArtist = MediaNormalizer.formatArtists(
        _resolvedArtistName ?? widget.artistName,
      );
      final artistList = MediaNormalizer.splitArtistNames(rawArtist);
      final primaryArtist = artistList.isNotEmpty
          ? artistList.first
          : rawArtist;
      final currentId =
          widget.initialTracks?.firstOrNull?.id.replaceFirst('yt-', '') ?? '';

      // 1. Pre-resolve artist avatars for bottom Artist cards
      for (final art in artistList.take(3)) {
        final clean = MediaNormalizer.cleanArtistName(art);
        if (clean.isEmpty || clean == 'Unknown Artist') continue;
        final cached = ArtistService.getCachedAvatar(clean);
        if (cached != null && cached.isNotEmpty) {
          _videoArtistImages[clean.toLowerCase()] = cached;
        } else {
          ArtistService.resolveArtistAvatar(clean).then((url) {
            if (mounted && url.isNotEmpty) {
              setState(() => _videoArtistImages[clean.toLowerCase()] = url);
            }
          });
        }
      }

      try {
        // 2. Fetch artist music videos + recommended videos in parallel
        final moreFut =
            primaryArtist.isNotEmpty &&
                primaryArtist != 'Unknown Artist' &&
                primaryArtist != 'Artist'
            ? InnerTubeService.instance
                  .searchVideos('$primaryArtist music videos')
                  .catchError((_) => <Track>[])
            : Future.value(<Track>[]);

        final recQuery =
            '${MediaNormalizer.cleanCompactTitle(widget.albumTitle)} $primaryArtist music video'
                .trim();
        final simFut = InnerTubeService.instance
            .searchVideos(
              recQuery.isNotEmpty ? recQuery : 'official music videos',
            )
            .catchError((_) => <Track>[]);

        final results = await Future.wait([moreFut, simFut]);
        final seenIds = <String>{
          if (currentId.isNotEmpty) 'yt-$currentId',
          if (currentId.isNotEmpty) currentId,
        };
        final artistVids = <Track>[];
        for (final v in results[0]) {
          final vidKey = v.id.replaceFirst('yt-', '');
          if (seenIds.contains(v.id) || seenIds.contains(vidKey)) continue;
          seenIds.add(v.id);
          seenIds.add(vidKey);
          artistVids.add(v.copyWith(isVideo: true));
          if (artistVids.length >= 10) break;
        }

        final recVids = <Track>[];
        for (final v in results[1]) {
          final vidKey = v.id.replaceFirst('yt-', '');
          if (seenIds.contains(v.id) || seenIds.contains(vidKey)) continue;
          seenIds.add(v.id);
          seenIds.add(vidKey);
          recVids.add(v.copyWith(isVideo: true));
          if (recVids.length >= 10) break;
        }

        if (mounted) {
          setState(() {
            if (artistVids.isNotEmpty) _artistPool = artistVids;
            if (recVids.isNotEmpty) _similarVideoPool = recVids;
          });
        }
      } catch (_) {}
      return;
    }
    if (!_isVideoAlbum && !_extrasLoaded) {
      unawaited(_loadAlbumExtras());
      return;
    }
    try {
      final r = await InnerTubeService.instance.search(widget.artistName);
      if (mounted) setState(() => _artistPool = r);
    } catch (_) {
      /* optional sections just stay hidden */
    }
  }

  Future<void> _loadAlbumExtras() async {
    if (_isVideoAlbum || _extrasLoaded) return;
    _extrasLoaded = true;
    try {
      final extras = await InnerTubeService.instance.getAlbumExtras(
        albumTitle: _displayAlbumTitle,
        artistName: _displayArtistName,
        tracks: _tracks,
        browseId: _resolvedBrowseId,
        releaseYear: _releaseYear,
      );
      if (!mounted) return;
      setState(() {
        _albumMusicVideos = extras.albumMusicVideos;
        _moreArtistVideos = extras.moreArtistVideos;
        _moreByArtist = extras.moreByArtist.map(_Release.fromRef).toList();
        _otherVersions = extras.otherVersions.map(_Release.fromRef).toList();
        _youMightAlsoLike = extras.youMightAlsoLike
            .map(_Release.fromRef)
            .toList();
        _featuredPlaylists = extras.featuredPlaylists
            .map(_Release.fromRef)
            .toList();
        _albumArtistRefs = extras.artists;
        if ((_description == null || _description!.isEmpty) &&
            extras.description != null &&
            extras.description!.isNotEmpty) {
          _description = extras.description;
        }
      });
    } catch (_) {
      /* optional discovery shelves simply remain hidden on error */
    }
  }

  Future<void> _extractTint(String url) async {
    final videoId = _isVideoAlbum ? _tracks.firstOrNull?.id : null;
    final key = '$url|$videoId|$_isVideoAlbum';
    final color = await ReleaseArtworkPalette.load(
      url,
      videoId: videoId,
      wide: _isVideoAlbum,
    );
    if (mounted && _coverKey == key && color != null) {
      setState(() => _tint = color);
    }
  }

  /* --------------------------- actions -------------------------- */
  void _play(int i, {bool shuffle = false}) {
    if (_tracks.isEmpty) return;
    HapticFeedback.mediumImpact();
    final startIdx = i.clamp(0, _tracks.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.album,
      id: widget.albumTitle,
      tracks: _tracks,
      startTrack: _tracks[startIdx],
      title: _displayAlbumTitle,
    );
    context.read<PlayerState>().setQueue(
      _tracks,
      startIndex: startIdx,
      shuffle: shuffle,
      collectionLocked: true,
      context: ctx,
    );
  }

  void _openAlbum(_Release r, {BuildContext? from}) {
    final isSing =
        !r.isPlaylist &&
        (r.isSingle || AlbumResolver.isSingleReleaseTitle(r.title));
    MediaRouter.openRelease(
      from ?? context,
      albumTitle: r.isPlaylist
          ? r.title
          : (isSing
                ? MediaNormalizer.cleanTitle(r.title)
                : MediaNormalizer.cleanAlbumTitle(r.title)),
      artistName: MediaNormalizer.formatArtists(r.artist),
      coverUrl: r.cover,
      browseId: r.browseId,
      isSingle: isSing,
    );
  }

  void _openReleaseGrid(String title, List<_Release> items) {
    if (items.isEmpty) return;
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (_) => _ReleaseGridPage(
          title: title,
          items: List<_Release>.unmodifiable(items),
          onOpen: (ctx, item) => _openAlbum(item, from: ctx),
        ),
      ),
    );
  }

  void _openVideo(Track t) {
    MediaRouter.openForTrack(context, t.copyWith(isVideo: true));
  }

  void _openArtist([String? specificArtist]) {
    final target = specificArtist ?? _displayArtistName;
    if (_isVideoAlbum) {
      // Video songs NEVER redirect to an album.
      MediaNavigationSheet.show(
        context: context,
        track: _tracks.firstOrNull,
        artistName: target,
        showAlbum: false,
        isVideo: true,
      );
      return;
    }

    if (_isSingleReleaseView) {
      // On Singles pages, clicking the name opens sheet showing Artist + validated parent Album for redirection.
      final first = _tracks.firstOrNull;
      final List<ArtistRef> refs =
          first != null && first.resolvedArtists.isNotEmpty
          ? first.resolvedArtists
          : ArtistRef.splitFromName(target);
      MediaNavigationSheet.show(
        context: context,
        track: first,
        artists: refs,
        artistName: target,
        albumTitle: _parentAlbum?.title,
        albumArtist: _parentAlbum?.artist ?? _displayArtistName,
        albumCoverUrl: _parentAlbum?.coverUrl ?? _displayCoverUrl,
        albumBrowseId: _parentAlbum?.browseId,
        initialTracks: _parentAlbum?.tracks ?? _tracks,
        excludeAlbumBrowseId: _resolvedBrowseId,
        showAlbum: true,
      );
      return;
    }

    // Already on an Album page: show Artists in sheet cleanly.
    MediaNavigationSheet.show(
      context: context,
      artistName: target,
      albumTitle: null,
      showAlbum: false,
      initialTracks: _tracks,
    );
  }

  void _toggleSaved(String cover) {
    HapticFeedback.mediumImpact();
    LibraryStore.instance.toggleAlbum(
      widget.albumTitle,
      widget.artistName,
      cover,
    );
  }

  void _share() {
    HapticFeedback.selectionClick();
    Clipboard.setData(
      ClipboardData(text: '$_displayAlbumTitle – $_displayArtistName'),
    );
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'copy_album_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Copied',
        body: IslandNotification.itemTitle(
          _displayAlbumTitle,
          fallback: _displayArtistName,
        ),
        leading: const Icon(
          CupertinoIcons.link,
          color: Color(0xFFE11D48),
          size: 18,
        ),
      ),
    );
  }

  void _showMore(bool saved, String cover, {Offset? anchor}) {
    HapticFeedback.selectionClick();
    final dl = DownloadService.instance;
    final allDownloaded =
        _tracks.isNotEmpty && _tracks.every((t) => dl.isDownloaded(t.id));
    final someDownloading = _tracks.any((t) => dl.isDownloading(t.id));

    ZenDropdown.show<void>(
      context: context,
      showHeader: false,
      autoFloating: true,
      anchor: anchor,
      title: _displayAlbumTitle,
      subtitle: '$_displayArtistName · $_metaLine',
      coverUrl: cover,
      shareText: '$_displayAlbumTitle – $_displayArtistName',
      shareUrl:
          'https://zenify.app/album/${Uri.encodeComponent(_displayAlbumTitle)}',
      items: [
        ZenDropdownItem(
          title: saved ? 'Remove from Library' : 'Add to Library',
          icon: saved
              ? CupertinoIcons.checkmark_circle_fill
              : CupertinoIcons.plus_circle,
          onTap: () => _toggleSaved(cover),
        ),
        if (allDownloaded)
          ZenDropdownItem(
            title: 'Remove Album from Downloads',
            subtitle: '${_tracks.length} songs stored offline',
            icon: CupertinoIcons.arrow_down_circle_fill,
            isDestructive: true,
            onTap: () async {
              for (final t in _tracks) {
                await dl.deleteDownload(t.id);
              }
              HapticFeedback.lightImpact();
              IslandNotifier.instance.show(
                IslandNotification(
                  id: 'del_album_dl_${DateTime.now().millisecondsSinceEpoch}',
                  title: 'Downloads Removed',
                  body: '$_displayAlbumTitle removed from offline storage',
                  leading: const Icon(
                    CupertinoIcons.trash,
                    color: Colors.white70,
                    size: 18,
                  ),
                ),
              );
              if (mounted) setState(() {});
            },
          )
        else if (someDownloading)
          ZenDropdownItem(
            title: 'Downloading Album…',
            subtitle: 'Saving tracks for offline playback',
            icon: CupertinoIcons.arrow_down_circle,
            iconColor: const Color(0xFFE11D48),
            onTap: () {},
          )
        else if (_tracks.isNotEmpty)
          ZenDropdownItem(
            title: 'Download Album',
            subtitle:
                '${_tracks.length} songs · Under ~${(_tracks.length * 3.8).toStringAsFixed(0)} MB',
            icon: CupertinoIcons.arrow_down_circle,
            iconColor: const Color(0xFFE11D48),
            onTap: () {
              HapticFeedback.mediumImpact();
              IslandNotifier.instance.show(
                IslandNotification(
                  id: 'dl_album_${DateTime.now().millisecondsSinceEpoch}',
                  title: 'Downloading Album',
                  body:
                      'Downloading ${_tracks.length} songs for offline listening',
                  leading: const Icon(
                    CupertinoIcons.arrow_down_circle,
                    color: Color(0xFFE11D48),
                    size: 18,
                  ),
                ),
              );
              dl.downloadBulk(_tracks).then((count) {
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'dl_album_done_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'Album Downloaded',
                    body: '$count songs from $_displayAlbumTitle saved offline',
                    leading: const Icon(
                      CupertinoIcons.checkmark_circle_fill,
                      color: Color(0xFFE11D48),
                      size: 18,
                    ),
                  ),
                );
              });
            },
          ),
        ZenDropdownItem(
          title: 'Shuffle Album',
          icon: CupertinoIcons.shuffle,
          onTap: () => _play(0, shuffle: true),
        ),
        ZenDropdownItem(
          title: 'Go to Artist',
          icon: CupertinoIcons.person_circle,
          onTap: _openArtist,
        ),
        ZenDropdownItem(
          title: 'Add to Story',
          icon: CupertinoIcons.paperplane_fill,
          onTap: () {
            Navigator.of(context, rootNavigator: true).push(
              CupertinoPageRoute(
                builder: (_) => StoryPreviewScreen(
                  content: AlbumStoryContent(
                    albumTitle: _displayAlbumTitle,
                    artistName: _displayArtistName,
                    coverUrl: cover,
                    year: _releaseYear?.toString(),
                    trackCount: _tracks.isNotEmpty ? _tracks.length : null,
                    tracks: _tracks,
                  ),
                ),
              ),
            );
          },
        ),
        ZenDropdownItem(
          title: 'Copy Album Link',
          icon: CupertinoIcons.link,
          onTap: _share,
        ),
      ],
    );
  }

  /* -------------------------- derived data ----------------------- */
  bool get _isVideoAlbum =>
      widget.isVideo ||
      (_tracks.isNotEmpty && _tracks.first.isVideo) ||
      (widget.albumTitle.toLowerCase() == 'music video' ||
          widget.albumTitle.toLowerCase() == 'video') ||
      Track.detectIsVideo(widget.albumTitle, widget.albumTitle);

  String get _displayAlbumTitle {
    if (_isVideoAlbum) {
      if (_tracks.isNotEmpty) {
        return MediaNormalizer.cleanTitle(_tracks.first.title);
      }
      return MediaNormalizer.cleanTitle(widget.albumTitle);
    }
    if (_resolvedAlbumTitle != null && _resolvedAlbumTitle!.isNotEmpty) {
      return _resolvedAlbumTitle!;
    }
    final t = MediaNormalizer.cleanAlbumTitle(widget.albumTitle);
    if (t.isEmpty || t.startsWith('UC') || t.toLowerCase() == 'single') {
      if (_tracks.isNotEmpty) {
        final a = MediaNormalizer.cleanAlbumTitle(_tracks.first.album);
        if (a.isNotEmpty && a != 'Single' && !a.startsWith('UC')) return a;
        return MediaNormalizer.cleanCompactTitle(_tracks.first.title);
      }
    }
    return t.isNotEmpty ? t : 'Album';
  }

  String get _displayArtistName {
    if (_resolvedArtistName != null && _resolvedArtistName!.isNotEmpty) {
      return _resolvedArtistName!;
    }
    final a = MediaNormalizer.formatArtists(widget.artistName);
    if (a.isEmpty || a.startsWith('UC') || a == 'Unknown Artist') {
      if (_tracks.isNotEmpty &&
          _tracks.first.artist.isNotEmpty &&
          !_tracks.first.artist.startsWith('UC')) {
        return MediaNormalizer.formatArtists(_tracks.first.artist);
      }
    }
    return a.isNotEmpty ? a : 'Artist';
  }

  String get _displayCoverUrl {
    for (final candidate in [
      _resolvedCover,
      widget.coverUrl,
      ..._tracks.take(4).map((track) => track.coverUrl),
    ]) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
    }
    return '';
  }

  String? get _resolvedBrowseId {
    if (widget.browseId != null && widget.browseId!.isNotEmpty) {
      return widget.browseId;
    }
    if (_tracks.isNotEmpty &&
        _tracks.first.albumBrowseId != null &&
        _tracks.first.albumBrowseId!.isNotEmpty) {
      return _tracks.first.albumBrowseId;
    }
    return null;
  }

  int get _totalDurationSeconds => _tracks.fold<int>(
    0,
    (acc, t) => acc + (t.durationSeconds > 0 ? t.durationSeconds : 0),
  );

  /// Exact footer duration: "3 min 23 sec" / "1 hr 12 min 5 sec" / "42 sec".
  String get _footerDuration =>
      MediaNormalizer.formatExactDuration(_totalDurationSeconds);

  String get _computedAlbumType {
    if (_isVideoAlbum) return 'Music Video';
    if (widget.isSingle && (_albumType == null || _tracks.length <= 1))
      return 'Single';
    if (_albumType != null && _albumType!.isNotEmpty) return _albumType!;
    final lower = _displayAlbumTitle.toLowerCase();
    if (lower.contains('soundtrack') || RegExp(r'\bost\b').hasMatch(lower)) {
      return 'Soundtrack';
    }
    if (_tracks.length == 1) return 'Single';
    return 'Album';
  }

  /// One short line under the artist: "Album · 2024".
  String get _metaLine {
    final parts = <String>[_computedAlbumType];
    if (_releaseYear != null && _releaseYear! > 0) parts.add('$_releaseYear');
    return parts.join(' · ');
  }

  /* ----------------------------- build ---------------------------- */
  double get _offset => _sc.hasClients ? _sc.offset : 0.0;

  @override
  Widget build(BuildContext context) {
    final activeId = context.select<PlayerState, String?>(
      (p) => p.currentTrack?.id,
    );
    final playing = context.select<PlayerState, bool>((p) => p.isPlaying);
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final isVideoRelease = _isVideoAlbum;
    final insetW = isVideoRelease
        ? math.min(width - releaseUnit(context, 34), 520.0)
        : releaseUnit(context, 244);
    final insetH = isVideoRelease ? (insetW * 9 / 16) : insetW;
    final artTop = math.max(
      top + releaseUnit(context, 66),
      releaseUnit(context, 106),
    );
    final fullBleedMotion = _videoReady && _video != null && !isVideoRelease;
    final heroH = fullBleedMotion
        ? math.max(top + releaseUnit(context, 360), releaseUnit(context, 410))
        : artTop + insetH + releaseUnit(context, 22);
    _heroH = heroH;
    final saved = LibraryStore.instance.isAlbumSaved(
      widget.albumTitle,
      widget.artistName,
    );
    final cover = _displayCoverUrl;

    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        context.select<SettingsState, bool>(
          (settings) => settings.reduceMotion,
        );
    final active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (reduce != _reduceMotion || active != _routeActive) {
      _reduceMotion = reduce;
      _routeActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
    }

    final paletteVideoId = isVideoRelease ? _tracks.firstOrNull?.id : null;
    final paletteKey = '$cover|$paletteVideoId|$isVideoRelease';
    if (_coverKey != paletteKey) {
      _coverKey = paletteKey;
      _tint = const Color(0xFF252527);
      if (cover.isNotEmpty || paletteVideoId != null) _extractTint(cover);
    }

    final lower = _displayArtistName.toLowerCase();
    final mine = _artistPool.where(
      (t) => t.artist.toLowerCase().contains(lower),
    );
    final theirs = _artistPool.where(
      (t) => !t.artist.toLowerCase().contains(lower),
    );
    final fallbackMoreBy = _group(mine, skip: widget.albumTitle);
    final fallbackSimilar = _group(theirs);
    final moreBy = _moreByArtist.isNotEmpty ? _moreByArtist : fallbackMoreBy;
    final similar = _youMightAlsoLike.isNotEmpty
        ? _youMightAlsoLike
        : fallbackSimilar;

    final title = _displayAlbumTitle;
    final artists = _albumArtists.isNotEmpty
        ? _albumArtists
        : MediaNormalizer.splitArtistNames(_displayArtistName);
    final heroSpace = fullBleedMotion
        ? heroH - releaseUnit(context, 88)
        : artTop + insetH + releaseUnit(context, 18);
    final isPlaylist = _isPlaylistView;
    // Album and single releases show their full track list without search.
    // Keep the existing search for playlist and music-video releases.
    final showReleaseSearch =
        !_isSingleReleaseView && (isPlaylist || _isVideoAlbum);
    final searchHeaderBottom = showReleaseSearch
        ? math.max(top + 4, releaseUnit(context, 51)) +
            releaseUnit(context, 32) +
            6
        : 0.0;
    final query = showReleaseSearch
        ? _albumQuery.text.trim().toLowerCase()
        : '';
    final visibleTrackIndices = <int>[
      for (var i = 0; i < _tracks.length; i++)
        if (query.isEmpty ||
            _tracks[i].title.toLowerCase().contains(query) ||
            _tracks[i].artist.toLowerCase().contains(query))
          i,
    ];

    final backdropMode = context.select<SettingsState, String>(
      (s) => isPlaylist ? s.playlistBackdropMode : s.albumBackdropMode,
    );
    final effectiveBackdropMode = fullBleedMotion
        ? (backdropMode == 'black' ? 'black' : 'color')
        : backdropMode;

    return Scaffold(
      backgroundColor: effectiveBackdropMode == 'black'
          ? Colors.black
          : (fullBleedMotion ? _tint : AppColors.bg),
      body: Stack(
        children: [
          _backdrop(_tint, heroH, cover, effectiveBackdropMode),
          _heroArt(
            artTop,
            heroH,
            insetW,
            insetH,
            cover,
            fullBleedMotion: fullBleedMotion,
          ),
          NotificationListener<ScrollNotification>(
            onNotification: _onScrollNote,
            child: Padding(
              padding: EdgeInsets.only(top: searchHeaderBottom),
              child: CustomScrollView(
                controller: _sc,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const ClampingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  // ---------------- Hero text + actions ----------------
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        SizedBox(
                          height: math.max(0.0, heroSpace - searchHeaderBottom),
                        ),
                        _Reveal(
                          delay: const Duration(milliseconds: 120),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: releaseUnit(context, 17),
                            ),
                            child: Column(
                              children: [
                                if (_isSingleReleaseView && !_isVideoAlbum)
                                  _Press(
                                    scale: 0.98,
                                    onTap: () => _openArtist(),
                                    child: Text(
                                      title,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: releaseUnit(context, 19),
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.35,
                                        height: 1.23,
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    title,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: releaseUnit(context, 19),
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.35,
                                      height: 1.23,
                                    ),
                                  ),
                                SizedBox(height: releaseUnit(context, 3)),
                                _Press(
                                  scale: 0.95,
                                  onTap: () => _openArtist(),
                                  child: InteractiveArtistsText(
                                    artists: artists,
                                    maxLines: 3,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.88,
                                      ),
                                      fontSize: releaseUnit(
                                        context,
                                        artists.length > 3 ? 14.5 : 16,
                                      ),
                                      height: 1.25,
                                      fontWeight: FontWeight.w400,
                                      letterSpacing: -0.2,
                                    ),
                                    onTapArtist: (artist) =>
                                        _openArtist(artist),
                                  ),
                                ),
                                SizedBox(height: releaseUnit(context, 3)),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 400),
                                  child: KeyedSubtree(
                                    key: ValueKey('$_loading-$_metaLine'),
                                    child: _loading || _isVideoAlbum
                                        ? Text(
                                            _loading
                                                ? (_isVideoAlbum
                                                      ? 'Music Video'
                                                      : (widget.isSingle
                                                            ? 'Single'
                                                            : 'Album'))
                                                : _metaLine,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontFamily: 'SF Pro',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF8E8E93),
                                            ),
                                          )
                                        : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  _metaLine,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontFamily: 'SF Pro',
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF8E8E93),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              const SFIcon(
                                                SFIcons.sf_waveform,
                                                fontSize: 11.5,
                                                color: Color(0xFF8E8E93),
                                              ),
                                              const SizedBox(width: 3),
                                              const Text(
                                                'Lossless',
                                                style: TextStyle(
                                                  fontFamily: 'SF Pro',
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF8E8E93),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: releaseUnit(context, 12)),

                        // Shuffle · Play · Add
                        _Reveal(
                          delay: const Duration(milliseconds: 220),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _ActionCircle(
                                onTap: () => _play(0, shuffle: true),
                                child: SFIcon(
                                  SFIcons.sf_shuffle,
                                  color: Colors.white,
                                  fontSize: releaseUnit(context, 17),
                                ),
                              ),
                              SizedBox(width: releaseUnit(context, 10.5)),
                              SizedBox(
                                width: releaseUnit(context, 136),
                                child: _Press(
                                  scale: 0.95,
                                  onTap: () => _play(0),
                                  child: AppleGlass(
                                    borderRadius: BorderRadius.circular(
                                      releaseUnit(context, 21),
                                    ),
                                    shadow: false,
                                    overrideBaseColor: 'white',
                                    child: Container(
                                      height: releaseUnit(context, 41),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: .9,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          releaseUnit(context, 21),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SFIcon(
                                            SFIcons.sf_play_fill,
                                            color: _tint,
                                            fontSize: releaseUnit(context, 14),
                                          ),
                                          const SizedBox(width: 7),
                                          Text(
                                            'Play',
                                            style: TextStyle(
                                              color: _tint,
                                              fontSize: releaseUnit(
                                                context,
                                                14,
                                              ),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(width: releaseUnit(context, 10.5)),
                              _ActionCircle(
                                active: saved,
                                onTap: () => _toggleSaved(cover),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 450),
                                  switchInCurve: _spring,
                                  transitionBuilder: (c, a) =>
                                      ScaleTransition(scale: a, child: c),
                                  child: SFIcon(
                                    saved
                                        ? SFIcons.sf_checkmark
                                        : SFIcons.sf_plus,
                                    key: ValueKey(saved),
                                    fontSize: releaseUnit(context, 17),
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Editorial note (only when the album has one)
                        if (_description != null && _description!.isNotEmpty)
                          _Reveal(
                            delay: const Duration(milliseconds: 300),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _expanded = !_expanded);
                                },
                                child: AnimatedSize(
                                  duration: const Duration(milliseconds: 450),
                                  curve: Curves.easeOutCubic,
                                  alignment: Alignment.topCenter,
                                  child: _expanded
                                      ? Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text.rich(
                                            TextSpan(
                                              children: [
                                                TextSpan(
                                                  text: '$_description ',
                                                ),
                                                const TextSpan(
                                                  text: 'LESS',
                                                  style: TextStyle(
                                                    fontFamily: 'SF Pro',
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                    fontStyle: FontStyle.normal,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            style: const TextStyle(
                                              fontFamily: 'SF Pro',
                                              color: Color(0xFF8E8E93),
                                              fontSize: 15,
                                              fontStyle: FontStyle.italic,
                                              height: 1.33,
                                            ),
                                          ),
                                        )
                                      : Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _description!,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontFamily: 'SF Pro',
                                                  color: Color(0xFF8E8E93),
                                                  fontSize: 15,
                                                  fontStyle: FontStyle.italic,
                                                  height: 1.33,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            const Text(
                                              'MORE',
                                              style: TextStyle(
                                                fontFamily: 'SF Pro',
                                                color: Colors.white,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 14),
                      ],
                    ),
                  ),

                  // Independent lazy slivers: no offscreen track animation controllers.
                  if (showReleaseSearch && _tracks.isNotEmpty)
                    ZenSearchSliver(
                      controller: _albumQuery,
                      hint: 'Find in ${_isVideoAlbum ? "Videos" : "Album"}',
                      onChanged: (_) => setState(() {}),
                    ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: releaseUnit(context, 17) + 31,
                        right: releaseUnit(context, 17),
                      ),
                      child: const Divider(
                        height: 1,
                        thickness: 0.5,
                        color: Color(0x30FFFFFF),
                      ),
                    ),
                  ),
                  if (_loading && _tracks.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(
                          child: CupertinoActivityIndicator(
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    )
                  else if (_tracks.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'No tracks found for this release.',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ),
                    )
                  else ...[
                    if (query.isNotEmpty && visibleTrackIndices.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              'No matching tracks.',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 14,
                                color: Colors.white60,
                              ),
                            ),
                          ),
                        ),
                      ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final originalIndex = visibleTrackIndices[i];
                          final track = _tracks[originalIndex];
                          return Dismissible(
                            key: ValueKey(
                              'album_trk_${track.id}_$originalIndex',
                            ),
                            direction: DismissDirection.startToEnd,
                            background: Container(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.only(left: 20),
                              color: const Color(0xFF007AFF),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    CupertinoIcons.text_badge_plus,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Play Next',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            confirmDismiss: (direction) async {
                              if (direction == DismissDirection.startToEnd) {
                                context
                                    .read<PlayerState>()
                                    .enqueuePlayNextSequential(track);
                                return false;
                              }
                              return false;
                            },
                            child: _TrackRow(
                              index: originalIndex,
                              track: track,
                              showArtist:
                                  !_isSingleReleaseView &&
                                  (artists.length > 1 ||
                                      !track.artist.toLowerCase().contains(
                                        lower,
                                      )),
                              current: activeId == track.id,
                              playing: activeId == track.id && playing,
                              onTap: () => _play(originalIndex),
                            ),
                          );
                        },
                        childCount: visibleTrackIndices.length,
                        addAutomaticKeepAlives: false,
                      ),
                    ),
                    if (!_loading)
                      SliverToBoxAdapter(
                        child: _Footer(
                          songsCount: _tracks.length,
                          duration: _tracks.every((t) => t.durationSeconds > 0)
                              ? _footerDuration
                              : '',
                          year: _releaseYear,
                          label: _isVideoAlbum ? null : _recordLabel,
                          customCountLabel: _isVideoAlbum
                              ? '${_tracks.length} music ${_tracks.length == 1 ? 'video' : 'videos'}'
                              : null,
                        ),
                      ),
                  ],
                  SliverList(
                    delegate: SliverChildListDelegate([
                      if (_isVideoAlbum && _artistPool.isNotEmpty) ...[
                        _Reveal(
                          child: _SecHeader(
                            'More Music Videos by $_displayArtistName',
                          ),
                        ),
                        _Reveal(
                          child: _VideoShelf(
                            videos: _artistPool,
                            onTap: _openVideo,
                          ),
                        ),
                      ],

                      if (_isVideoAlbum && _similarVideoPool.isNotEmpty) ...[
                        const _Reveal(child: _SecHeader('You Might Also Like')),
                        _Reveal(
                          child: _VideoShelf(
                            videos: _similarVideoPool,
                            onTap: _openVideo,
                          ),
                        ),
                      ],

                      if (_isVideoAlbum && artists.isNotEmpty) ...[
                        const _Reveal(child: _SecHeader('Artists')),
                        _Reveal(
                          child: SizedBox(
                            height: releaseShelfHeight(
                              context,
                              releaseUnit(context, 94),
                              people: true,
                            ),
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.symmetric(
                                horizontal: releaseUnit(context, 17),
                              ),
                              physics: ReleaseSnapPhysics(
                                parent: const BouncingScrollPhysics(),
                                itemExtent: releaseUnit(context, 104),
                              ),
                              itemExtent: releaseUnit(context, 104),
                              itemCount: artists.length,
                              itemBuilder: (ctx, i) {
                                final rawA = artists[i];
                                final cleanA = MediaNormalizer.cleanArtistName(
                                  rawA,
                                );
                                final dispA = cleanA.isNotEmpty ? cleanA : rawA;
                                final avatar =
                                    _videoArtistImages[dispA.toLowerCase()] ??
                                    '';
                                return Container(
                                  width: releaseUnit(context, 94),
                                  margin: EdgeInsets.only(
                                    right: releaseUnit(context, 10),
                                  ),
                                  child: _Press(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        ZenPageRoute(
                                          builder: (_) => ArtistScreen(
                                            artistName: dispA,
                                            imageUrl: avatar.isNotEmpty
                                                ? avatar
                                                : null,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: releaseUnit(context, 94),
                                          height: releaseUnit(context, 94),
                                          child: ClipOval(
                                            child: avatar.isNotEmpty
                                                ? _Img(
                                                    avatar,
                                                    radius: 0,
                                                    targetSize: 256,
                                                  )
                                                : DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      color: Colors.white
                                                          .withValues(
                                                            alpha: 0.1,
                                                          ),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Center(
                                                      child: Icon(
                                                        CupertinoIcons
                                                            .person_fill,
                                                        color: Colors.white70,
                                                        size: 30,
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ),
                                        SizedBox(
                                          height: releaseUnit(context, 6),
                                        ),
                                        Text(
                                          dispA,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: releaseUnit(context, 12),
                                            fontWeight: FontWeight.w400,
                                            letterSpacing: -0.1,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],

                      if (!_isVideoAlbum) ...[
                        if (_albumMusicVideos.isNotEmpty) ...[
                          const _Reveal(child: _SecHeader('Music Videos')),
                          _Reveal(
                            child: _VideoShelf(
                              videos: _albumMusicVideos,
                              onTap: _openVideo,
                            ),
                          ),
                        ],
                        if (_moreArtistVideos.isNotEmpty) ...[
                          _Reveal(
                            child: _SecHeader(
                              'More Music Videos by $_displayArtistName',
                            ),
                          ),
                          _Reveal(
                            child: _VideoShelf(
                              videos: _moreArtistVideos,
                              onTap: _openVideo,
                            ),
                          ),
                        ],
                        if (_otherVersions.isNotEmpty) ...[
                          _Reveal(
                            child: _SecHeader(
                              'Other Versions',
                              onTap: () => _openReleaseGrid(
                                'Other Versions',
                                _otherVersions,
                              ),
                            ),
                          ),
                          _Reveal(
                            child: _ReleaseShelf(
                              items: _otherVersions,
                              onTap: _openAlbum,
                              label: 'Album',
                            ),
                          ),
                        ],
                        for (final cleanMoreBy in [
                          moreBy
                              .where(
                                (r) =>
                                    AlbumResolver.isValidAlbumTitle(r.title) &&
                                    !AlbumResolver.isVariantConflict(
                                      title,
                                      r.title,
                                    ),
                              )
                              .toList(),
                        ])
                          if (cleanMoreBy.isNotEmpty) ...[
                            _Reveal(
                              child: _SecHeader(
                                'More by $_displayArtistName',
                                onTap: () => _openReleaseGrid(
                                  'More by $_displayArtistName',
                                  cleanMoreBy,
                                ),
                              ),
                            ),
                            _Reveal(
                              child: _ReleaseShelf(
                                items: cleanMoreBy,
                                onTap: _openAlbum,
                                label: 'Album',
                              ),
                            ),
                          ],
                        if (_featuredPlaylists.isNotEmpty) ...[
                          _Reveal(
                            child: _SecHeader(
                              'Featured On',
                              onTap: () => _openReleaseGrid(
                                'Featured On',
                                _featuredPlaylists,
                              ),
                            ),
                          ),
                          _Reveal(
                            child: _ReleaseShelf(
                              items: _featuredPlaylists,
                              onTap: _openAlbum,
                              showArtist: true,
                              label: 'Playlist',
                            ),
                          ),
                        ],
                        for (final cleanSimilar in [
                          similar
                              .where(
                                (r) =>
                                    AlbumResolver.isValidAlbumTitle(r.title) &&
                                    !AlbumResolver.isVariantConflict(
                                      title,
                                      r.title,
                                    ),
                              )
                              .toList(),
                        ])
                          if (cleanSimilar.isNotEmpty) ...[
                            _Reveal(
                              child: _SecHeader(
                                'You Might Also Like',
                                onTap: () => _openReleaseGrid(
                                  'You Might Also Like',
                                  cleanSimilar,
                                ),
                              ),
                            ),
                            _Reveal(
                              child: _ReleaseShelf(
                                items: cleanSimilar,
                                onTap: _openAlbum,
                                showArtist: true,
                              ),
                            ),
                          ],
                        if (_albumArtistRefs.isNotEmpty) ...[
                          const _Reveal(child: _SecHeader('Artists')),
                          _Reveal(
                            child: SizedBox(
                              height: releaseShelfHeight(
                                context,
                                releaseUnit(context, 94),
                                people: true,
                              ),
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                padding: EdgeInsets.symmetric(
                                  horizontal: releaseUnit(context, 17),
                                ),
                                physics: ReleaseSnapPhysics(
                                  parent: const BouncingScrollPhysics(),
                                  itemExtent: releaseUnit(context, 104),
                                ),
                                itemExtent: releaseUnit(context, 104),
                                itemCount: _albumArtistRefs.length,
                                itemBuilder: (ctx, i) {
                                  final ar = _albumArtistRefs[i];
                                  return Container(
                                    width: releaseUnit(context, 94),
                                    margin: EdgeInsets.only(
                                      right: releaseUnit(context, 10),
                                    ),
                                    child: _Press(
                                      onTap: () => MediaRouter.openArtist(
                                        context,
                                        artistName: ar.name,
                                        browseId: ar.browseId,
                                        imageUrl: ar.imageUrl.isNotEmpty
                                            ? ar.imageUrl
                                            : null,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: releaseUnit(context, 94),
                                            height: releaseUnit(context, 94),
                                            child: ClipOval(
                                              child: ar.imageUrl.isNotEmpty
                                                  ? _Img(
                                                      ar.imageUrl,
                                                      radius: 0,
                                                      targetSize: 256,
                                                    )
                                                  : DecoratedBox(
                                                      decoration: BoxDecoration(
                                                        color: Colors.white
                                                            .withValues(
                                                              alpha: 0.1,
                                                            ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: const Center(
                                                        child: Icon(
                                                          CupertinoIcons
                                                              .person_fill,
                                                          color: Colors.white70,
                                                          size: 30,
                                                        ),
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          SizedBox(
                                            height: releaseUnit(context, 6),
                                          ),
                                          Text(
                                            ar.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: releaseUnit(
                                                context,
                                                12,
                                              ),
                                              fontWeight: FontWeight.w400,
                                              letterSpacing: -0.1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ],

                      SizedBox(
                        height: 180 + MediaQuery.paddingOf(context).bottom,
                      ),
                    ], addAutomaticKeepAlives: false),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: title,
              showBack: true,
              scrollController: _sc,
              revealOffset: heroSpace - 44,
              height: releaseUnit(context, 32),
              horizontalMargin: releaseUnit(context, 8.5),
              topPadding: math.max(top + 4, releaseUnit(context, 51)),
              backIcon: Icons.arrow_back_rounded,
              backIconSize: releaseUnit(context, 17),
              scrollBackdropTint: _tint,
              showProfile: false,
              onBack: () => Navigator.pop(context),
              trailingWidth: releaseUnit(context, 74),
              trailing: MediaHeaderActions(
                scroll: _sc,
                revealOffset: heroSpace - 44,
                diameter: releaseUnit(context, 32),
                gap: releaseUnit(context, 10),
                glyphSize: releaseUnit(context, 17),
                verticalMenu: true,
                onMoreAt: (anchor) => _showMore(saved, cover, anchor: anchor),
                onShare: () => SharePlus.instance.share(
                  ShareParams(text: '$title – $_displayArtistName'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  /// Fixed slow-moving ArtMesh, ambient tint, or pure black backdrop.
  Widget _backdrop(Color base, double heroH, String coverUrl, String mode) =>
      Positioned.fill(
        child: ReleaseConfiguredBackdrop(
          mode: mode,
          scroll: _sc,
          color: base,
          coverUrl: coverUrl,
          distance: heroH,
          animate: _routeActive && _appResumed && _heroVisible,
        ),
      );

  /// Cover media: still image, with the optional video loop fading in over it.
  Widget _cover(String url, double radius, {bool fullBleed = false}) {
    final v = _video;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Img(
            url,
            radius: radius,
            targetSize: 800,
            widescreen: _isVideoAlbum,
            fallbackVideoId: _isVideoAlbum ? _tracks.firstOrNull?.id : null,
            fit: fullBleed && !_isVideoAlbum ? BoxFit.fitWidth : BoxFit.cover,
            alignment: fullBleed && !_isVideoAlbum
                ? Alignment.topCenter
                : Alignment.center,
          ),
          if (_videoReady && v != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 700),
              builder: (_, o, child) => Opacity(opacity: o, child: child),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: FittedBox(
                  fit: fullBleed ? BoxFit.fitWidth : BoxFit.cover,
                  alignment: fullBleed ? Alignment.topCenter : Alignment.center,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: v.value.size.width,
                    height: v.value.size.height,
                    child: VideoPlayer(v),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Stable inset square, 16:9 artwork, or full-bleed Apple Music motion hero.
  Widget _heroArt(
    double artTop,
    double heroH,
    double insetW,
    double insetH,
    String url, {
    bool fullBleedMotion = false,
  }) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    height: heroH,
    child: IgnorePointer(
      child: ClipRect(
        child: ReleaseScrollArt(
          scroll: _sc,
          distance: heroH,
          child: fullBleedMotion
              ? ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white, Colors.white, Colors.transparent],
                    stops: [0.0, 0.56, 1.0],
                  ).createShader(bounds),
                  child: _cover(url, 0, fullBleed: true),
                )
              : Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: EdgeInsets.only(top: artTop),
                    child: SizedBox(
                      width: insetW,
                      height: insetH,
                      child: ReleaseArtworkHalo(
                        color: _tint,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            releaseUnit(context, 11),
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 240),
                            child: SizedBox.expand(
                              key: ValueKey(url),
                              child: _cover(url, 0),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    ),
  );
}

/* ------------------------------------------------------------------ */
/*  Track Row (compact, Apple Music style)                              */
/* ------------------------------------------------------------------ */
class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.index,
    required this.track,
    required this.current,
    required this.playing,
    required this.showArtist,
    required this.onTap,
  });

  final int index;
  final Track track;
  final bool current, playing, showArtist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.985,
    onTap: onTap,
    child: SizedBox(
      height: math.max(
        releaseUnit(context, showArtist ? 52 : 41),
        releaseTextRoom(context, 17, 1) +
            (showArtist ? releaseTextRoom(context, 11.5, 1) : 0) +
            8,
      ),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: releaseUnit(context, 17),
              right: releaseUnit(context, 13),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    switchInCurve: _spring,
                    transitionBuilder: (c, a) =>
                        ScaleTransition(scale: a, child: c),
                    child: current
                        ? Align(
                            key: const ValueKey('eq'),
                            alignment: Alignment.center,
                            child: _Eq(playing: playing),
                          )
                        : Align(
                            key: const ValueKey('n'),
                            alignment: Alignment.center,
                            child: track.isVideo
                                ? const Icon(
                                    CupertinoIcons.play_rectangle_fill,
                                    color: Color(0xFF8E8E93),
                                    size: 15,
                                  )
                                : Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      fontFamily: 'SF Pro',
                                      color: Color(0xFF8E8E93),
                                      fontSize: 17,
                                      fontWeight: FontWeight.w400,
                                      letterSpacing: -0.41,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                          ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 250),
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          color: current ? AppColors.accent : Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w400,
                          letterSpacing: -0.41,
                        ),
                        child: Text(
                          MediaNormalizer.cleanCompactTitle(track.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (showArtist)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            MediaNavigationSheet.show(
                              context: context,
                              track: track,
                            );
                          },
                          child: Text(
                            MediaNormalizer.formatArtists(track.artist),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              color: Colors.white70,
                              fontSize: releaseUnit(context, 11.5),
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _Press(
                  scale: 0.8,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ZenDropdown.showTrackMenu(context: context, track: track);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 3; i++) ...[
                          if (i > 0) const SizedBox(height: 1.6),
                          Container(
                            width: 4.3,
                            height: 4.3,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.6),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: releaseUnit(context, 17) + 31,
            right: releaseUnit(context, 17),
            bottom: 0,
            child: Container(
              height: 0.5,
              color: Colors.white.withValues(alpha: .13),
            ),
          ),
        ],
      ),
    ),
  );
}

/* ------------------------------------------------------------------ */
/*  Footer (minimal, only real data)                                    */
/* ------------------------------------------------------------------ */
class _Footer extends StatelessWidget {
  const _Footer({
    required this.songsCount,
    required this.duration,
    required this.year,
    required this.label,
    this.customCountLabel,
  });

  final int songsCount;
  final String duration;
  final int? year;
  final String? label;
  final String? customCountLabel;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontFamily: 'SF Pro',
      color: AppColors.textSecondary,
      fontSize: 12.5,
      fontWeight: FontWeight.w400,
      height: 1.5,
    );
    final hasYear = year != null && year! > 0;
    final hasLabel = label != null && label!.isNotEmpty;
    final countLabel =
        customCountLabel ?? '$songsCount ${songsCount == 1 ? 'song' : 'songs'}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasYear) Text('$year', style: style),
          Text(
            '$countLabel${duration.isNotEmpty ? ', $duration' : ''}',
            style: style,
          ),
          if (hasLabel) Text(label!, style: style),
        ],
      ),
    );
  }
}

/// Horizontal 16:9 widescreen carousel for video songs on Album pages.
class _VideoShelf extends StatelessWidget {
  const _VideoShelf({required this.videos, required this.onTap});

  final List<Track> videos;
  final void Function(Track) onTap;

  @override
  Widget build(BuildContext context) {
    final w = releaseUnit(context, 302);
    return SizedBox(
      height: releaseShelfHeight(context, w * 9 / 16),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
        physics: ReleaseSnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: w + releaseUnit(context, 10),
        ),
        itemExtent: w + releaseUnit(context, 10),
        itemCount: videos.length,
        itemBuilder: (ctx, i) {
          final t = videos[i];
          return Container(
            width: w,
            margin: EdgeInsets.only(right: releaseUnit(context, 10)),
            child: _AlbumVideoCard(track: t, onTap: () => onTap(t)),
          );
        },
      ),
    );
  }
}

/// 16:9 widescreen video card for album screen (replaces square albums for video singles).
class _AlbumVideoCard extends StatelessWidget {
  const _AlbumVideoCard({required this.track, required this.onTap});
  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Press(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: _Img(
              track.coverUrl,
              radius: releaseUnit(context, 4),
              fallbackVideoId: track.id,
              targetSize: 720,
              widescreen: true,
            ),
          ),
          SizedBox(height: releaseUnit(context, 5)),
          Text(
            MediaNormalizer.cleanVideoTitle(
              track.title,
              knownArtists: track.artist,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: releaseUnit(context, 12.5),
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
            ),
          ),
          Builder(
            builder: (context) {
              final cleanArtist =
                  (!MediaNormalizer.isDistributorOrLabel(track.artist) &&
                      track.artist.trim().isNotEmpty &&
                      track.artist.toLowerCase() != 'unknown artist')
                  ? MediaNormalizer.formatArtists(track.artist)
                  : '';
              final cleanYear = MediaNormalizer.cleanYear(track.year) ?? '';
              final videoMeta = [
                if (cleanArtist.isNotEmpty) cleanArtist,
                if (cleanYear.isNotEmpty) cleanYear,
              ].join(' · ');
              if (videoMeta.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 2),
                  Text(
                    videoMeta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: releaseUnit(context, 11.5),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Horizontal shelf                                                    */
/* ------------------------------------------------------------------ */
class _ReleaseShelf extends StatelessWidget {
  const _ReleaseShelf({
    required this.items,
    required this.onTap,
    this.showArtist = false,
    this.label,
  });
  final List<_Release> items;
  final void Function(_Release) onTap;
  final bool showArtist;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final classic = AlbumPlaylistCards.classic(context);
    final width = classic
        ? AlbumPlaylistCards.square(MediaQuery.sizeOf(context).width)
        : releaseUnit(context, 146);
    final gap = classic ? AlbumPlaylistCards.gap : releaseUnit(context, 10);
    final ext = width + gap;
    return SizedBox(
      height: releaseShelfHeight(context, width),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(
          left: classic ? AlbumPlaylistCards.gutter : releaseUnit(context, 17),
          right: classic
              ? AlbumPlaylistCards.gutter - gap
              : releaseUnit(context, 7),
        ),
        physics: ReleaseSnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: items.length,
        addAutomaticKeepAlives: false,
        itemBuilder: (_, i) => Padding(
          padding: EdgeInsets.only(right: gap),
          child: _ReleaseCard(
            item: items[i],
            showArtist: showArtist,
            label: label,
            onTap: () => onTap(items[i]),
          ),
        ),
      ),
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({
    required this.item,
    required this.onTap,
    this.showArtist = true,
    this.label,
  });
  final _Release item;
  final VoidCallback onTap;
  final bool showArtist;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final classic = AlbumPlaylistCards.classic(context);
    final cover = _Img(
      item.cover,
      radius: classic ? AlbumPlaylistCards.radius : releaseUnit(context, 4),
      targetSize: 400,
    );
    final metadata = [
      if (showArtist && item.artist.trim().isNotEmpty) item.artist,
      if (item.isPlaylist || label == 'Playlist')
        'Playlist'
      else if (item.isSingle)
        'Single'
      else if (label == 'Album')
        'Album',
      if (item.year != null && item.year! > 0) '${item.year}',
    ].join(' · ');
    return _Press(
      onTap: onTap,
      scale: 0.97,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: classic ? AlbumPlaylistCards.outline(cover) : cover,
          ),
          SizedBox(height: releaseUnit(context, 5)),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: releaseUnit(context, 12.5),
              fontWeight: FontWeight.w400,
              height: 1.25,
            ),
          ),
          if (metadata.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              metadata,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white70,
                fontSize: releaseUnit(context, 11.5),
                height: 1.25,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// More-by / Featured On / related releases collection, without fetching fake extras.
class _ReleaseGridPage extends StatefulWidget {
  const _ReleaseGridPage({
    required this.title,
    required this.items,
    required this.onOpen,
  });
  final String title;
  final List<_Release> items;
  final void Function(BuildContext, _Release) onOpen;
  @override
  State<_ReleaseGridPage> createState() => _ReleaseGridPageState();
}

class _ReleaseGridPageState extends State<_ReleaseGridPage> {
  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final classic = AlbumPlaylistCards.classic(context);
    final viewport = MediaQuery.sizeOf(context).width;
    final grid = AlbumPlaylistCards.grid(viewport);
    final inset = classic ? grid.inset : releaseUnit(context, 17);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          GridView.builder(
            controller: _scroll,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(
              inset,
              math.max(
                    releaseUnit(context, 51),
                    MediaQuery.paddingOf(context).top + 4,
                  ) +
                  releaseUnit(context, 44),
              inset,
              180 + MediaQuery.paddingOf(context).bottom,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: classic ? grid.columns : 2,
              crossAxisSpacing: classic
                  ? AlbumPlaylistCards.gap
                  : releaseUnit(context, 10),
              mainAxisSpacing: releaseUnit(context, 14),
              mainAxisExtent: releaseShelfHeight(
                context,
                classic
                    ? grid.width
                    : (viewport - releaseUnit(context, 44)) / 2,
              ),
            ),
            itemCount: widget.items.length,
            itemBuilder: (ctx, i) => _ReleaseCard(
              item: widget.items[i],
              onTap: () => widget.onOpen(ctx, widget.items[i]),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: widget.title,
              showBack: true,
              showProfile: false,
              alwaysShowTitle: true,
              scrollController: _scroll,
              height: releaseUnit(context, 32),
              horizontalMargin: releaseUnit(context, 8.5),
              topPadding: math.max(
                MediaQuery.paddingOf(context).top + 4,
                releaseUnit(context, 51),
              ),
              backIcon: Icons.arrow_back_rounded,
              backIconSize: releaseUnit(context, 17),
              onBack: () => Navigator.maybePop(context),
            ),
          ),
        ],
      ),
    );
  }
}
