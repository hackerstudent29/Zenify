# Zenify — Release Pages & Essentials Redesign

Baseline: zenify_pages_bundle.zip. Reference: 1000089722.mp4 (116.33 seconds).

Replace the existing album_screen.dart and category_screen.dart, and create release_page_motion.dart in the same directory. These are complete source files, not snippets. Keep the Optical Glass V4 AppShell, mini-player, Dynamic Island, artist page, settings, shader and other files unchanged. The new share circles use the existing AppleGlass and share_plus dependency already present in zen_dropdown.dart. No new package or shader registration is needed for this update.

## Changes
- Shared AlbumScreen handles audio albums, singles and video singles. Inset square for audio; 16:9 for video, with wide-image request and existing video ID fallback. Compact title, centred multi-artist links, 41px circular actions, 136x41 play pill, short metadata and numbered rows.
- Artwork-driven background stays tinted during scroll; bounded parallax, blur and opacity; no continuously running synthetic tilt or glow. Actual motion cover video remains supported and pauses while scrolling/offscreen. Artwork palette animation isolated from track list.
- Lazy track sliver, selected playback subscriptions, swipe-to-play-next, existing save/download/menu/artist routing, and conditional existing data shelves preserved.
- More by, Other Versions, Featured On and You Might Also Like can open lazy release grids using the same existing data and MediaRouter.
- CategoryScreen uses full-width Essentials typography, existing artwork introduction if available, gradient into actual category title, circular shuffle and queue action with Play in between, compact rows, existing conditional related content.
- Original Dynamic Island remains, with smaller header geometry on these pages; share uses system share sheet with existing title/artist text. The header's own title merge is preserved. No changes to global dock, player, Dynamic Island source, or artist page.

## Data boundaries and verification
No new metadata source. No invented editorial text, exact release date, language/lossless badge, copyright claim, artist portrait, or playlist saving mechanism. The category third action queues existing tracks, not saves the category as a library playlist. The Essentials image is the first available track cover, not a dedicated editorial artist portrait. Duration uses the existing Track values (the model can supply default durations, so source accuracy is not independently verified). The category theme uses its existing supplied or derived colour, and the hero intentionally always says Essentials. Related grids use only existing fetched items. The Essentials motion is an approximation of the observed artwork-to-type reveal, not the proprietary Apple animation. Other unrelated pages are not changed because the reference does not show enough of them for a faithful redesign.

Source delimiter checks passed; no Flutter or Dart SDK is available to compile. Real-device testing is required for exact visual matching, optical glass integration, frame times, and accessibility. Run `dart format lib/views/details/album_screen.dart lib/views/details/category_screen.dart lib/views/details/release_page_motion.dart`, then `flutter analyze` and `flutter run --profile` from mobile. Check scrolling, drag gestures, video aspect ratio, empty data, category introduction, release grids, mini-player compact mode and all existing actions.


## `mobile/lib/views/details/album_screen.dart`

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/interactive_artists_text.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/artist_ref.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/download_service.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../utils/media_normalizer.dart';
import 'artist_screen.dart';
import 'release_page_motion.dart';

/* ------------------------------------------------------------------ */
/*  Spring primitives                                                   */
/* ------------------------------------------------------------------ */
const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 36);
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
    _c.animateWith(SpringSimulation(_kPress, _c.value, v, 0));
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
  const _Reveal({
    required this.child,
    this.delay = Duration.zero,
    this.rise = 24,
  });
  final Widget child;
  final Duration delay;
  final double rise;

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
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context) ? widget.child : AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (_, child) => Opacity(
      opacity: _c.value.clamp(0.0, 1.0).toDouble(),
      child: Transform.translate(
        offset: Offset(0, (1 - _c.value) * widget.rise),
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
  });
  final String url;
  final double radius;
  final String? fallbackVideoId;
  final int targetSize;
  final bool widescreen;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: targetSize,
      isBanner: widescreen,
      fit: BoxFit.cover,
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
    padding: const EdgeInsets.fromLTRB(17, 25, 17, 10),
    child: _Press(onTap: onTap, scale: 0.98, child: Row(children: [
      Flexible(child: Text(title, style: const TextStyle(color: Colors.white,
        fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4))),
      if (onTap != null) ...[
        const SizedBox(width: 4),
        const Icon(CupertinoIcons.chevron_right, color: Colors.white54, size: 15),
      ],
    ])),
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
  Widget build(BuildContext context) => _Press(
    scale: 0.86,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: 41,
      height: 41,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: active ? 0.22 : 0.08),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: child,
    ),
  );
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
    final mu = widget.motionUrl;
    if (mu != null && mu.isNotEmpty) _initVideo(mu);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  /* ------------------------- living cover ------------------------ */
  Future<void> _initVideo(String url) async {
    try {
      final c = VideoPlayerController.networkUrl(
        Uri.parse(url),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _video = c;
      await c.initialize();
      if (!mounted || _video != c) return;
      await c.setLooping(true);
      await c.setVolume(0);
      if (!mounted || _video != c) return;
      setState(() => _videoReady = true);
      _syncMotion();
    } catch (_) {
      if (mounted) {
        final failed = _video;
        _video = null;
        if (failed != null) await failed.dispose();
      }
    }
  }

  void _onScroll() {
    final vis = _offset < _heroH * 0.8;
    if (vis != _heroVisible) {
      _heroVisible = vis;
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
    final canRun =
        !_reduceMotion && _routeActive && _heroVisible && _appResumed && !_scrolling;
    final v = _video;
    if (v != null && _videoReady) {
      if (canRun && !v.value.isPlaying) {
        v.play();
      } else if (!canRun && v.value.isPlaying) {
        v.pause();
      }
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LibraryStore.instance.removeListener(_onLibrary);
    _sc.removeListener(_onScroll);
    _video?.dispose();
    _sc.dispose();
    super.dispose();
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
          (bId.startsWith('VLPL') ||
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
        _youMightAlsoLike =
            extras.youMightAlsoLike.map(_Release.fromRef).toList();
        _featuredPlaylists =
            extras.featuredPlaylists.map(_Release.fromRef).toList();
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

  Future<ui.Image?> _loadImage(ImageProvider provider) async {
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      final done = Completer<ui.Image>();
      late ImageStreamListener l;
      l = ImageStreamListener(
        (info, _) {
          if (!done.isCompleted) done.complete(info.image.clone());
          stream.removeListener(l);
        },
        onError: (e, _) {
          if (!done.isCompleted) done.completeError(e);
          stream.removeListener(l);
        },
      );
      stream.addListener(l);
      return await done.future.timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Averages the cover into one colour (no extra packages needed).
  Future<void> _extractTint(String url) async {
    try {
      final img = await _loadImage(
        ResizeImage(CachedNetworkImageProvider(url), width: 16, height: 16),
      );
      if (img == null) return;
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      if (bd == null) return;

      double r = 0, g = 0, b = 0, w = 0;
      for (var i = 0; i + 3 < bd.lengthInBytes; i += 4) {
        final pr = bd.getUint8(i).toDouble(),
            pg = bd.getUint8(i + 1).toDouble(),
            pb = bd.getUint8(i + 2).toDouble();
        final mx = math.max(pr, math.max(pg, pb)),
            mn = math.min(pr, math.min(pg, pb));
        final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
        final weight = 0.2 + sat * 2.0;
        r += pr * weight;
        g += pg * weight;
        b += pb * weight;
        w += weight;
      }
      if (w == 0) return;
      final hsl = HSLColor.fromColor(
        Color.fromARGB(255, (r / w).round(), (g / w).round(), (b / w).round()),
      );
      final tuned = hsl
          .withSaturation(hsl.saturation.clamp(0.25, 0.7).toDouble())
          .withLightness(hsl.lightness.clamp(0.30, 0.46).toDouble())
          .toColor();
      if (mounted && _coverKey == url) setState(() => _tint = tuned);
    } catch (_) {
      /* keep neutral tint */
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
        !r.isPlaylist && (r.isSingle || AlbumResolver.isSingleReleaseTitle(r.title));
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
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ReleaseGridPage(
      title: title, items: List<_Release>.unmodifiable(items),
      onOpen: (ctx, item) => _openAlbum(item, from: ctx),
    )));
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

  void _showMore(bool saved, String cover) {
    HapticFeedback.selectionClick();
    final dl = DownloadService.instance;
    final allDownloaded =
        _tracks.isNotEmpty && _tracks.every((t) => dl.isDownloaded(t.id));
    final someDownloading = _tracks.any((t) => dl.isDownloading(t.id));

    ZenDropdown.show<void>(
      context: context,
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
    return _resolvedCover ??
        widget.coverUrl ??
        (_tracks.isNotEmpty ? _tracks.first.coverUrl : '');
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
    if (widget.isSingle && (_albumType == null || _tracks.length <= 1)) return 'Single';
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
    final activeId = context.select<PlayerState, String?>((p) => p.currentTrack?.id);
    final playing = context.select<PlayerState, bool>((p) => p.isPlaying);
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final isVideoRelease = _isVideoAlbum;
    final insetW = isVideoRelease
        ? math.min(width * 0.90, 520.0)
        : math.min(width * 0.68, 340.0);
    final insetH = isVideoRelease ? (insetW * 9 / 16) : insetW;
    final artTop = math.max(top + 68, 96.0);
    final heroH = artTop + insetH + 22;
    _heroH = heroH;
    final saved = LibraryStore.instance.isAlbumSaved(
      widget.albumTitle,
      widget.artistName,
    );
    final cover = _displayCoverUrl;

    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = TickerMode.valuesOf(context).enabled;
    if (reduce != _reduceMotion || active != _routeActive) {
      _reduceMotion = reduce;
      _routeActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
    }

    if (_coverKey != cover) {
      _coverKey = cover;
      if (cover.isNotEmpty) _extractTint(cover);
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
    final similar =
        _youMightAlsoLike.isNotEmpty ? _youMightAlsoLike : fallbackSimilar;

    final title = _displayAlbumTitle;
    final artists = _albumArtists.isNotEmpty
        ? _albumArtists
        : MediaNormalizer.splitArtistNames(_displayArtistName);
    final heroSpace = artTop + insetH + 18;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
            children: [
              _backdrop(Color.lerp(_tint, Colors.black, 0.20)!, heroH),
              _heroArt(artTop, heroH, insetW, insetH, cover),
              NotificationListener<ScrollNotification>(
                onNotification: _onScrollNote,
                child: CustomScrollView(
                  controller: _sc,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    // ---------------- Hero text + actions ----------------
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          SizedBox(height: heroSpace),
                          _Reveal(
                            delay: const Duration(milliseconds: 120),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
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
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.6,
                                          height: 1.12,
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
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.6,
                                        height: 1.12,
                                      ),
                                    ),
                                  const SizedBox(height: 5),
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
                                        fontSize: 16,
                                        fontWeight: FontWeight.w400,
                                        letterSpacing: -0.2,
                                      ),
                                      onTapArtist: (artist) =>
                                          _openArtist(artist),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 400),
                                    child: Text(
                                      _loading
                                          ? (_isVideoAlbum
                                                ? 'Music Video'
                                                : (widget.isSingle
                                                      ? 'Single'
                                                      : 'Album'))
                                          : _metaLine,
                                      key: ValueKey('$_loading-$_metaLine'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white.withValues(
                                          alpha: 0.6,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Shuffle · Play · Add
                          _Reveal(
                            delay: const Duration(milliseconds: 220),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _ActionCircle(
                                  onTap: () => _play(0, shuffle: true),
                                  child: const Icon(
                                    CupertinoIcons.shuffle,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 136,
                                  child: _Press(
                                    scale: 0.95,
                                    onTap: () => _play(0),
                                    child: Container(
                                      height: 41,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      alignment: Alignment.center,
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            CupertinoIcons.play_fill,
                                            color: Colors.black,
                                            size: 15,
                                          ),
                                          SizedBox(width: 7),
                                          Text(
                                            'Play',
                                            style: TextStyle(
                                              color: Colors.black,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                _ActionCircle(
                                  active: saved,
                                  onTap: () => _toggleSaved(cover),
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 450),
                                    switchInCurve: _spring,
                                    transitionBuilder: (c, a) =>
                                        ScaleTransition(scale: a, child: c),
                                    child: Icon(
                                      saved
                                          ? CupertinoIcons.checkmark
                                          : CupertinoIcons.plus,
                                      key: ValueKey(saved),
                                      size: 20,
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
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  18,
                                  20,
                                  0,
                                ),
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
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              style: TextStyle(
                                                color: Colors.white.withValues(
                                                  alpha: 0.75,
                                                ),
                                                fontSize: 14,
                                                height: 1.35,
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
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.75,
                                                        ),
                                                    fontSize: 14,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              const Text(
                                                'MORE',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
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
                    const SliverToBoxAdapter(child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 17),
                      child: Divider(height: 1, thickness: 0.5, color: Color(0x30FFFFFF)),
                    )),
                    if (_loading && _tracks.isEmpty)
                      const SliverToBoxAdapter(child: Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CupertinoActivityIndicator(color: Colors.white70)),
                      ))
                    else if (_tracks.isEmpty)
                      const SliverToBoxAdapter(child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text('No tracks found for this release.', style: TextStyle(color: Colors.white70))),
                      ))
                    else ...[
                      SliverList(delegate: SliverChildBuilderDelegate((context, i) {
                        final track = _tracks[i];
                        return Dismissible(
                                    key: ValueKey(
                                      'album_trk_${track.id}_$i',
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
                                      if (direction ==
                                          DismissDirection.startToEnd) {
                                        context.read<PlayerState>().enqueuePlayNextSequential(
                                          track,
                                        );
                                        return false;
                                      }
                                      return false;
                                    },
                                    child: _TrackRow(
                                      index: i,
                                      track: track,
                                      showArtist: !track.artist
                                          .toLowerCase()
                                          .contains(lower),
                                      current:
                                          activeId ==
                                          track.id,
                                      playing:
                                          activeId ==
                                              track.id &&
                                          playing,
                                      onTap: () => _play(i),
                                    ),
                        );
                      }, childCount: _tracks.length, addAutomaticKeepAlives: false)),
                      if (!_loading) SliverToBoxAdapter(child: _Footer(
                        songsCount: _tracks.length,
                        duration: _tracks.every((t) => t.durationSeconds > 0) ? _footerDuration : '',
                        year: _releaseYear,
                        label: _isVideoAlbum ? null : _recordLabel,
                        customCountLabel: _isVideoAlbum ? '${_tracks.length} music ${_tracks.length == 1 ? 'video' : 'videos'}' : null,
                      )),
                    ],
                    SliverList(delegate: SliverChildListDelegate([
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

                            if (_isVideoAlbum &&
                                _similarVideoPool.isNotEmpty) ...[
                              const _Reveal(
                                child: _SecHeader('You Might Also Like'),
                              ),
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
                                  height: 118,
                                  child: ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    physics: const BouncingScrollPhysics(),
                                    itemCount: artists.length,
                                    itemBuilder: (ctx, i) {
                                      final rawA = artists[i];
                                      final cleanA =
                                          MediaNormalizer.cleanArtistName(rawA);
                                      final dispA = cleanA.isNotEmpty
                                          ? cleanA
                                          : rawA;
                                      final avatar =
                                          _videoArtistImages[dispA
                                              .toLowerCase()] ??
                                          '';
                                      return Container(
                                        width: 92,
                                        margin: const EdgeInsets.only(
                                          right: 14,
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
                                                width: 76,
                                                height: 76,
                                                child: ClipOval(
                                                  child: avatar.isNotEmpty
                                                      ? _Img(avatar, radius: 0)
                                                      : DecoratedBox(
                                                          decoration:
                                                              BoxDecoration(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.1,
                                                                    ),
                                                                shape: BoxShape
                                                                    .circle,
                                                              ),
                                                          child: const Center(
                                                            child: Icon(
                                                              CupertinoIcons
                                                                  .person_fill,
                                                              color: Colors
                                                                  .white70,
                                                              size: 30,
                                                            ),
                                                          ),
                                                        ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                dispA,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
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
                                const _Reveal(
                                  child: _SecHeader('Music Videos'),
                                ),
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
                                  child: _SecHeader('Other Versions', onTap: () => _openReleaseGrid('Other Versions', _otherVersions)),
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
                                          AlbumResolver.isValidAlbumTitle(
                                            r.title,
                                          ) &&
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
                                      onTap: () => _openReleaseGrid('More by $_displayArtistName', cleanMoreBy),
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
                                  child: _SecHeader('Featured On', onTap: () => _openReleaseGrid('Featured On', _featuredPlaylists)),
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
                                          AlbumResolver.isValidAlbumTitle(
                                            r.title,
                                          ) &&
                                          !AlbumResolver.isVariantConflict(
                                            title,
                                            r.title,
                                          ),
                                    )
                                    .toList(),
                              ])
                                if (cleanSimilar.isNotEmpty) ...[
                                  _Reveal(
                                    child: _SecHeader('You Might Also Like', onTap: () => _openReleaseGrid('You Might Also Like', cleanSimilar)),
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
                                const _Reveal(
                                  child: _SecHeader('Artists'),
                                ),
                                _Reveal(
                                  child: SizedBox(
                                    height: 118,
                                    child: ListView.builder(
                                      scrollDirection: Axis.horizontal,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      physics: const BouncingScrollPhysics(),
                                      itemCount: _albumArtistRefs.length,
                                      itemBuilder: (ctx, i) {
                                        final ar = _albumArtistRefs[i];
                                        return Container(
                                          width: 92,
                                          margin: const EdgeInsets.only(right: 14),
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
                                                  width: 76,
                                                  height: 76,
                                                  child: ClipOval(
                                                    child: ar.imageUrl.isNotEmpty
                                                        ? _Img(ar.imageUrl, radius: 0)
                                                        : DecoratedBox(
                                                            decoration: BoxDecoration(
                                                              color: Colors.white.withValues(
                                                                alpha: 0.1,
                                                              ),
                                                              shape: BoxShape.circle,
                                                            ),
                                                            child: const Center(
                                                              child: Icon(
                                                                CupertinoIcons.person_fill,
                                                                color: Colors.white70,
                                                                size: 30,
                                                              ),
                                                            ),
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  ar.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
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
                              height:
                                  180 + MediaQuery.paddingOf(context).bottom,
                            ),
                          ], addAutomaticKeepAlives: false)),
                  ],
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
                  height: 36,
                  horizontalMargin: 9,
                  showProfile: false,
                  onBack: () => Navigator.pop(context),
                  onMore: () => _showMore(saved, cover),
                ),
              ),
              ReleaseShareButton(scroll: _sc, onTap: () => SharePlus.instance.share(
                ShareParams(text: '$title – $_displayArtistName'),
              )),
            ],
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  /// Tinted surface remains behind all scroll content.
  Widget _backdrop(Color base, double heroH) => Positioned.fill(
    child: TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: base), duration: const Duration(milliseconds: 420),
      builder: (_, color, __) => ReleasePageBackdrop(scroll: _sc, color: color ?? base, distance: heroH),
    ),
  );

  /// Cover media: still image, with the optional video loop fading in over it.
  Widget _cover(String url, double radius) {
    final v = _video;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Img(url, radius: radius, targetSize: 800, widescreen: _isVideoAlbum,
            fallbackVideoId: _isVideoAlbum ? _tracks.firstOrNull?.id : null),
          if (_videoReady && v != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 700),
              builder: (_, o, child) => Opacity(opacity: o, child: child),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: FittedBox(
                  fit: BoxFit.cover,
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

  /// Stable inset square or 16:9 artwork with scroll-driven collapse.
  Widget _heroArt(
    double artTop, double heroH, double insetW, double insetH, String url,
  ) => Positioned(
    top: 0, left: 0, right: 0, height: heroH,
    child: IgnorePointer(child: ClipRect(child: ReleaseScrollArt(
      scroll: _sc, distance: artTop + insetH, parallax: 0.78,
      child: Align(alignment: Alignment.topCenter, child: Padding(
        padding: EdgeInsets.only(top: artTop),
        child: SizedBox(width: insetW, height: insetH,
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(11),
              boxShadow: const [BoxShadow(color: Color(0x25000000), blurRadius: 18, offset: Offset(0, 8))]),
            child: ClipRRect(borderRadius: BorderRadius.circular(11),
              child: AnimatedSwitcher(duration: const Duration(milliseconds: 240),
                child: SizedBox.expand(key: ValueKey(url), child: _cover(url, 0))),
            ),
          ),
        ),
      )),
    ))),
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
      height: showArtist ? 53 : 43,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 17, right: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    switchInCurve: _spring,
                    transitionBuilder: (c, a) =>
                        ScaleTransition(scale: a, child: c),
                    child: current
                        ? Align(
                            key: const ValueKey('eq'),
                            alignment: Alignment.centerLeft,
                            child: _Eq(playing: playing),
                          )
                        : Align(
                            key: const ValueKey('n'),
                            alignment: Alignment.centerLeft,
                            child: track.isVideo
                                ? const Icon(
                                    CupertinoIcons.play_rectangle_fill,
                                    color: AppColors.textSecondary,
                                    size: 15,
                                  )
                                : Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      fontFamily: 'SF Pro',
                                      color: AppColors.textSecondary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w400,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                          ),
                  ),
                ),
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
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          letterSpacing: -0.2,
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
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              color: AppColors.textSecondary,
                              fontSize: 12,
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
                    child: Icon(
                      Icons.more_vert_rounded,
                      color: Colors.white.withValues(alpha: 0.6),
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 17,
            right: 17,
            bottom: 0,
            child: Container(height: 0.5, color: AppColors.hairline),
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
          if (hasLabel)
            Text(label!, style: style),
        ],
      ),
    );
  }
}

/// Horizontal 16:9 widescreen carousel for video songs on Album pages.
class _VideoShelf extends StatelessWidget {
  const _VideoShelf({
    required this.videos,
    required this.onTap,
  });

  final List<Track> videos;
  final void Function(Track) onTap;

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width * 0.72, 320.0);
    return SizedBox(
      height: (w * 9 / 16) + 54,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        physics: const BouncingScrollPhysics(),
        itemCount: videos.length,
        itemBuilder: (ctx, i) {
          final t = videos[i];
          return Container(
            width: w,
            margin: const EdgeInsets.only(right: 14),
            child: _AlbumVideoCard(
              track: t,
              onTap: () => onTap(t),
            ),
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
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _Img(
                  track.coverUrl,
                  radius: 0,
                  fallbackVideoId: track.id,
                  targetSize: 400,
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            MediaNormalizer.cleanVideoTitle(
              track.title,
              knownArtists: track.artist,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
            ),
          ),
          if (!MediaNormalizer.isDistributorOrLabel(track.artist) &&
              track.artist.trim().isNotEmpty &&
              track.artist.toLowerCase() != 'unknown artist') ...[
            const SizedBox(height: 2),
            Text(
              MediaNormalizer.formatArtists(track.artist),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.0,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Horizontal shelf                                                    */
/* ------------------------------------------------------------------ */
class _ReleaseShelf extends StatelessWidget {
  const _ReleaseShelf({required this.items, required this.onTap, this.showArtist = false, this.label});
  final List<_Release> items;
  final void Function(_Release) onTap;
  final bool showArtist;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = (w * 0.435).clamp(135.0, 210.0).toDouble() + 12;
    return SizedBox(height: ext + 43, child: ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 17),
      physics: const BouncingScrollPhysics(),
      itemExtent: ext, itemCount: items.length, addAutomaticKeepAlives: false,
      itemBuilder: (_, i) => Padding(padding: const EdgeInsets.only(right: 12),
        child: _ReleaseCard(item: items[i], showArtist: showArtist, label: label,
          onTap: () => onTap(items[i]))),
    ));
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({required this.item, required this.onTap, this.showArtist = true, this.label});
  final _Release item;
  final VoidCallback onTap;
  final bool showArtist;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final metadata = [
      if (showArtist && item.artist.trim().isNotEmpty) item.artist,
      if (item.isPlaylist || label == 'Playlist') 'Playlist' else if (item.isSingle) 'Single' else if (label == 'Album') 'Album',
      if (item.year != null && item.year! > 0) '${item.year}',
    ].join(' · ');
    return _Press(onTap: onTap, scale: 0.97, child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        AspectRatio(aspectRatio: 1, child: _Img(item.cover, radius: 7)),
        const SizedBox(height: 6),
        Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500, height: 1.15)),
        if (metadata.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(metadata, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
        ],
      ],
    ));
  }
}

/// More-by / Featured On / related releases collection, without fetching fake extras.
class _ReleaseGridPage extends StatefulWidget {
  const _ReleaseGridPage({required this.title, required this.items, required this.onOpen});
  final String title;
  final List<_Release> items;
  final void Function(BuildContext, _Release) onOpen;
  @override
  State<_ReleaseGridPage> createState() => _ReleaseGridPageState();
}
class _ReleaseGridPageState extends State<_ReleaseGridPage> {
  final _scroll = ScrollController();
  @override
  void dispose() { _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bg,
    body: Stack(children: [
      GridView.builder(controller: _scroll, physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(17, math.max(54.0, MediaQuery.paddingOf(context).top + 4) + 54, 17, 180 + MediaQuery.paddingOf(context).bottom),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 225,
          crossAxisSpacing: 13, mainAxisSpacing: 18, childAspectRatio: 0.69),
        itemCount: widget.items.length,
        itemBuilder: (ctx, i) => _ReleaseCard(item: widget.items[i], onTap: () => widget.onOpen(ctx, widget.items[i])),
      ),
      Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
        title: widget.title, showBack: true, showProfile: false, alwaysShowTitle: true,
        scrollController: _scroll, height: 36, horizontalMargin: 9,
        onBack: () => Navigator.maybePop(context),
      )),
    ]),
  );
}

```

## `mobile/lib/views/details/category_screen.dart`

```dart
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/artist_service.dart';
import '../../services/innertube_service.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../utils/media_normalizer.dart';
import 'album_screen.dart';
import 'artist_popup.dart';
import 'artist_screen.dart';
import 'release_page_motion.dart';

// ═════════════════════════════════════════════════════════════════════════════
// Primitives
// ═════════════════════════════════════════════════════════════════════════════

const _kPressSpring = SpringDescription(mass: 1, stiffness: 430, damping: 36);

TextStyle _display({
  double size = 20,
  FontWeight weight = FontWeight.w700,
  Color color = Colors.white,
  double spacing = -0.3,
}) => TextStyle(
  fontFamily: 'SF Pro Display',
  fontSize: size,
  fontWeight: weight,
  color: color,
  letterSpacing: spacing,
);

TextStyle _body({
  double size = 14,
  FontWeight weight = FontWeight.w500,
  Color color = AppColors.textSecondary,
}) => TextStyle(
  fontFamily: 'SF Pro',
  fontSize: size,
  fontWeight: weight,
  color: color,
  letterSpacing: -0.1,
);

/// Spring press feedback.
class _Press extends StatefulWidget {
  const _Press({required this.child, this.onTap, this.scale = 0.97});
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
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _c.animateWith(SpringSimulation(_kPressSpring, _c.value, v, 0));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _to(widget.scale),
      onTapUp: (_) => _to(1),
      onTapCancel: () => _to(1),
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (_, child) =>
            Transform.scale(scale: _c.value.clamp(0.5, 1.15), child: child),
      ),
    );
  }
}

class _Img extends StatelessWidget {
  const _Img(
    this.url, {
    this.radius = 6,
    this.circular = false,
    this.cacheWidth = 240,
  });
  final String url;
  final double radius;
  final bool circular;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: AppColors.surface2,
      alignment: Alignment.center,
      child: Icon(
        circular ? CupertinoIcons.person_fill : Icons.music_note_rounded,
        color: AppColors.textTertiary,
      ),
    );
    final img = ZenCachedArtwork(
      url: url,
      targetSize: cacheWidth,
      memCacheWidth: cacheWidth,
      isArtistAvatar: circular,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: Container(color: AppColors.surface2),
      errorWidget: placeholder,
    );
    if (circular) return ClipOval(child: img);
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: img);
  }
}

typedef _EqBars = EqualizerBars;

// ═════════════════════════════════════════════════════════════════════════════
// CategoryScreen
// ═════════════════════════════════════════════════════════════════════════════

class CategoryScreen extends StatefulWidget {
  const CategoryScreen({
    super.key,
    required this.title,
    this.query,
    this.initialTracks,
    this.heroLabel,
    this.subtitle = 'Curated by Zenify',
    this.description,
    this.colors,
  });

  final String title;
  final String? heroLabel;
  final String? query;
  final List<Track>? initialTracks;
  final String subtitle;
  final String? description;
  final List<Color>? colors;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  final _scroll = ScrollController();

  List<Track> _tracks = const [];
  List<Track> _videos = const [];
  List<Track> _relatedSongs = const [];
  List<({String title, String artist, String coverUrl, String? browseId})>
  _albums = const [];
  final Map<String, String> _artistAvatars = {};
  bool _loading = true;
  bool _expanded = false;
  int _loadToken = 0;
  late final Color _seedColor = _computeSeed();

  @override
  void initState() {
    super.initState();

    final init = widget.initialTracks;
    if (init != null && init.isNotEmpty) {
      _tracks = init;
      _loading = false;
      _resolveArtistAvatars(init);
      _loadExtras();
    } else {
      _load();
    }
  }

  void _resolveArtistAvatars(List<Track> tracks) {
    final seen = <String>{};
    for (final t in tracks) {
      for (final a in t.resolvedArtists) {
        final name = a.name.trim();
        final lower = name.toLowerCase();
        if (name.isEmpty || !seen.add(lower)) continue;
        final cached = ArtistService.getCachedAvatar(name);
        if (cached != null && cached.isNotEmpty) {
          _artistAvatars[lower] = cached;
        } else {
          ArtistService.resolveArtistAvatar(name).then((url) {
            if (!mounted || url.isEmpty) return;
            if (_artistAvatars[lower] != url) {
              setState(() => _artistAvatars[lower] = url);
            }
          });
        }
        if (seen.length >= 12) return;
      }
    }
  }

  Future<void> _loadExtras() async {
    final token = _loadToken;
    final effectiveQuery = (widget.query?.trim().isNotEmpty == true)
        ? widget.query!.trim()
        : widget.title.trim();
    if (effectiveQuery.isEmpty) return;

    try {
      final results = await Future.wait([
        InnerTubeService.instance
            .searchVideos('$effectiveQuery music video')
            .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
        InnerTubeService.instance
            .search('$effectiveQuery mix songs')
            .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
        InnerTubeService.instance
            .searchAlbumsNative('$effectiveQuery album')
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () => <Map<String, dynamic>>[],
            )
            .catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted || token != _loadToken) return;

      final vids = (results[0] as List<Track>)
          .map((v) => v.copyWith(isVideo: true))
          .take(10)
          .toList();

      final existingIds = _tracks.map((t) => t.id).toSet();
      final existingTitles = _tracks
          .map((t) => t.title.toLowerCase().trim())
          .toSet();
      final rel = (results[1] as List<Track>)
          .where(
            (t) =>
                !t.isVideo &&
                !existingIds.contains(t.id) &&
                !existingTitles.contains(t.title.toLowerCase().trim()),
          )
          .take(12)
          .toList();

      final rawAlbums = results[2] as List<Map<String, dynamic>>;
      final seenAlb = <String>{};
      final albs =
          <({String title, String artist, String coverUrl, String? browseId})>[];
      for (final it in rawAlbums) {
        final title = MediaNormalizer.cleanAlbumTitle(
          (it['title'] ?? '').toString(),
        );
        if (title.isEmpty) continue;
        final rawArtists = it['artists'] as List?;
        final artist = MediaNormalizer.formatArtists(
          rawArtists?.map((a) => a is Map ? a['name'] : a).toList(),
        );
        final cover = MediaNormalizer.upgradeArtworkUrl(
          (it['thumbnail'] ?? '').toString(),
        );
        final browseId = (it['browseId'] ?? it['id'])?.toString();
        final key = '${title.toLowerCase()}|${artist.toLowerCase()}';
        if (!seenAlb.add(key)) continue;
        albs.add((
          title: title,
          artist: artist.isNotEmpty ? artist : 'Album',
          coverUrl: cover,
          browseId: browseId,
        ));
        if (albs.length >= 10) break;
      }

      setState(() {
        _videos = vids;
        _relatedSongs = rel;
        _albums = albs;
      });
    } catch (_) {}
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final effectiveQuery = (widget.query?.trim().isNotEmpty == true)
        ? widget.query!.trim()
        : '${widget.title} songs';

    try {
      final r = await InnerTubeService.instance.search(effectiveQuery);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _tracks = r;
        _loading = false;
      });
      _resolveArtistAvatars(r);
      _loadExtras();
    } catch (_) {
      if (mounted && token == _loadToken) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Color _computeSeed() {
    if (widget.colors != null && widget.colors!.isNotEmpty) {
      return widget.colors!.first;
    }
    final t = widget.title.toLowerCase();
    if (t.contains('chill') || t.contains('relax') || t.contains('peace')) {
      return const Color(0xFF0EA5E9);
    }
    if (t.contains('romantic') || t.contains('romance') || t.contains('love')) {
      return const Color(0xFFF43F5E);
    }
    if (t.contains('party') || t.contains('dance') || t.contains('club')) {
      return const Color(0xFFA855F7);
    }
    if (t.contains('focus') || t.contains('study') || t.contains('calm')) {
      return const Color(0xFF3B82F6);
    }
    if (t.contains('workout') || t.contains('gym') || t.contains('energy')) {
      return const Color(0xFFEA580C);
    }
    if (t.contains('feel good') || t.contains('happy')) {
      return const Color(0xFFF59E0B);
    }
    if (t.contains('sad') || t.contains('heartbreak')) {
      return const Color(0xFF64748B);
    }
    if (t.contains('rock') || t.contains('metal')) {
      return const Color(0xFFE11D48);
    }
    if (t.contains('devotional') || t.contains('spiritual')) {
      return const Color(0xFFFB923C);
    }
    return HSLColor.fromAHSL(
      1,
      (widget.title.hashCode.abs() % 360).toDouble(),
      0.45,
      0.50,
    ).toColor();
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  void _play(int index, {bool shuffle = false}) {
    if (_tracks.isEmpty) return;
    HapticFeedback.mediumImpact();
    final i = index.clamp(0, _tracks.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.homeSection,
      id: 'category_${widget.title}',
      tracks: _tracks,
      startTrack: _tracks[i],
      title: widget.title,
    );
    context.read<PlayerState>().setQueue(
      _tracks,
      startIndex: shuffle ? 0 : i,
      shuffle: shuffle,
      context: ctx,
    );
  }

  void _queueAll() {
    if (_tracks.isEmpty) return;
    HapticFeedback.selectionClick();
    context.read<PlayerState>().playLastBatch(_tracks);
  }

  void _menu() {
    HapticFeedback.selectionClick();
    ZenDropdown.show<void>(
      context: context,
      title: widget.title,
      subtitle: widget.subtitle,
      items: [
        ZenDropdownItem(
          title: 'Play',
          icon: CupertinoIcons.play_fill,
          isSelected: false,
          onTap: () => _play(0),
        ),
        ZenDropdownItem(
          title: 'Shuffle',
          icon: CupertinoIcons.shuffle,
          isSelected: false,
          onTap: () => _play(0, shuffle: true),
        ),
        ZenDropdownItem(
          title: 'Add to Queue',
          icon: CupertinoIcons.text_badge_plus,
          isSelected: false,
          onTap: _queueAll,
        ),
      ],
    );
  }

  void _openAlbum(Track t) => MediaRouter.openForTrack(context, t);

  void _trackMenu(Track track) {
    HapticFeedback.mediumImpact();
    final player = context.read<PlayerState>();
    final artists = track.resolvedArtists;
    ZenDropdown.showTrackMenu(
      context: context,
      track: track,
      trackTitle: track.title,
      artistName: track.artist,
      albumName: track.album,
      coverUrl: track.coverUrl,
      onPlayNext: () => player.playNext(track),
      onPlayLater: () => player.playLast(track),
      onGoToArtist: () {
        if (artists.length > 1) {
          showArtistPopup(context, artists: artists);
        } else if (artists.isNotEmpty) {
          Navigator.push(
            context,
            ZenPageRoute(
              builder: (_) => ArtistScreen(
                artistName: artists.first.name,
                browseId: artists.first.id,
              ),
            ),
          );
        }
      },
      onGoToAlbum: track.album.isNotEmpty ? () => _openAlbum(track) : null,
    );
  }

  bool _isActive(Track t, String? id) {
    if (id == null || id.isEmpty) return false;
    return id == t.id || id == 'yt-${t.id}' || t.id == 'yt-$id';
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    final top = mq.padding.top;
    final art = (w * 0.86).clamp(230.0, 440.0);
    final base = Color.lerp(_seedColor, Colors.black, 0.67)!;

    final activeId = context.select<PlayerState, String?>(
      (p) => p.currentTrack?.id,
    );
    final playing = context.select<PlayerState, bool>((p) => p.isPlaying);

    return Scaffold(
      backgroundColor: base,
      body: Stack(
        children: [
          Positioned.fill(child: ReleasePageBackdrop(scroll: _scroll, color: base, distance: art + top)),
          // 1. Scroll content
          CustomScrollView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(child: _buildHead(w, top, art)),
              if (_loading)
                const SliverToBoxAdapter(child: _ListSkeleton())
              else if (_tracks.isEmpty)
                SliverToBoxAdapter(child: _buildEmpty())
              else ...[
                SliverFixedExtentList(
                  itemExtent: 52,
                  delegate: SliverChildBuilderDelegate((context, i) {
                    final t = _tracks[i];
                    final cur = _isActive(t, activeId);
                    final row = _Row(
                      track: t,
                      current: cur,
                      playing: cur && playing,
                      divider: i < _tracks.length - 1,
                      onTap: () => _play(i),
                      onMore: () => _trackMenu(t),
                    );
                    return row;
                  }, childCount: _tracks.length, addAutomaticKeepAlives: false),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Text(
                      '${_tracks.length} ${_tracks.length == 1 ? 'song' : 'songs'}',
                      style: _body(size: 12.5, weight: FontWeight.w400, color: Colors.white60),
                    ),
                  ),
                ),
                ..._buildFeatured(w),
                ..._buildVideoSection(w),
                ..._buildRelatedSongsSection(),
                ..._buildAlbumsSection(),
              ],
              SliverToBoxAdapter(
                child: SizedBox(height: 180 + mq.padding.bottom),
              ),
            ],
          ),

          // 3. Navigation header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: widget.title,
              subtitle: widget.subtitle,
              showBack: true,
              showProfile: false,
              scrollController: _scroll,
              revealOffset: top + art - 26,
              height: 36,
              horizontalMargin: 9,
              onBack: () => Navigator.maybePop(context),
              onMore: _menu,
            ),
          ),
          ReleaseShareButton(scroll: _scroll, onTap: () => SharePlus.instance.share(
            ShareParams(text: widget.title),
          )),
        ],
      ),
    );
  }

  /// Full-width Essentials treatment. The actual category title remains below.
  Widget _buildHead(double w, double top, double art) {
    final desc = widget.description?.trim();
    final base = Color.lerp(_seedColor, Colors.black, 0.67)!;
    final bright = Color.lerp(_seedColor, Colors.white, 0.57)!;
    final artwork = _tracks.map((t) => t.coverUrl.trim()).firstWhere(
      (url) => url.isNotEmpty, orElse: () => '',
    );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        height: top + art,
        width: double.infinity,
        child: ClipRect(child: ReleaseScrollArt(
          scroll: _scroll, distance: art, parallax: -0.20,
          child: Stack(fit: StackFit.expand, children: [
            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color.lerp(bright, base, 0.22)!, bright, bright, base],
              stops: const [0, 0.22, 0.68, 1],
            ))),
            Padding(padding: EdgeInsets.fromLTRB(30, top + 48, 30, art * 0.20),
              child: EssentialsArtwork(artworkUrl: artwork, color: bright)),
          ]),
        )),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 14), child: Column(
        children: [
          Text(widget.title, textAlign: TextAlign.center,
            style: _display(size: 17, weight: FontWeight.w600, spacing: -0.25)),
          if (widget.subtitle.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(widget.subtitle, textAlign: TextAlign.center,
              style: _body(size: 16, weight: FontWeight.w400, color: Colors.white)),
          ],
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _categoryAction(CupertinoIcons.shuffle, 'Shuffle', () => _play(0, shuffle: true)),
            const SizedBox(width: 13),
            _Press(onTap: _tracks.isEmpty ? null : () => _play(0), scale: 0.95,
              child: Container(width: 136, height: 41,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(CupertinoIcons.play_fill, size: 15, color: base),
                  const SizedBox(width: 7),
                  Text('Play', style: _body(size: 15, weight: FontWeight.w600, color: base)),
                ]),
              )),
            const SizedBox(width: 13),
            _categoryAction(CupertinoIcons.text_badge_plus, 'Add to Queue', _queueAll),
          ]),
          if (desc != null && desc.isNotEmpty) ...[
            const SizedBox(height: 14),
            AnimatedSize(duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Text(desc, maxLines: _expanded ? null : 2,
                  overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: _body(size: 13, weight: FontWeight.w400, color: Colors.white70))),
                const SizedBox(width: 8),
                _Press(onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(padding: const EdgeInsets.all(4), child: Text(_expanded ? 'LESS' : 'MORE',
                    style: _body(size: 11, weight: FontWeight.w700, color: Colors.white)))),
              ])),
          ],
        ],
      )),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 14), child: Divider(height: 1, thickness: 0.5, color: Color(0x30FFFFFF))),
    ]);
  }

  Widget _categoryAction(IconData icon, String label, VoidCallback action) => Tooltip(
    message: label, child: Semantics(button: true, label: label, child: _Press(
      onTap: _tracks.isEmpty ? null : action, scale: 0.94,
      child: Container(width: 41, height: 41, alignment: Alignment.center,
        decoration: const BoxDecoration(color: Color(0x18FFFFFF), shape: BoxShape.circle),
        child: Icon(icon, size: 17, color: Colors.white)),
    )),
  );

  List<Widget> _buildFeatured(double w) {
    final seen = <String>{};
    final artists = <({String name, String? id, String avatar})>[];
    for (final t in _tracks) {
      for (final a in t.resolvedArtists) {
        final name = a.name.trim();
        final lower = name.toLowerCase();
        if (name.isEmpty || !seen.add(lower)) continue;
        final resolved =
            _artistAvatars[lower] ?? ArtistService.getCachedAvatar(name) ?? '';
        artists.add((name: name, id: a.id, avatar: resolved));
        if (artists.length >= 12) break;
      }
      if (artists.length >= 12) break;
    }
    if (artists.length < 2) return const [];

    final size = (w * 0.42).clamp(150.0, 190.0);
    final itemExtent = size + 18.0;

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: _FeaturedTitle(),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: size + 62,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: artists.length,
            itemExtent: itemExtent,
            addAutomaticKeepAlives: false,
            itemBuilder: (context, i) {
              final a = artists[i];
              return Padding(
                padding: const EdgeInsets.only(right: 18),
                child: _Press(
                  scale: 0.95,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.push(
                      context,
                      ZenPageRoute(
                        builder: (_) => ArtistScreen(
                          artistName: a.name,
                          imageUrl: a.avatar,
                          browseId: a.id,
                        ),
                      ),
                    );
                  },
                  child: Column(
                    children: [
                      Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.30),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10),
                              width: 0.8,
                            ),
                          ),
                          child: a.avatar.isNotEmpty
                              ? _Img(a.avatar, circular: true, cacheWidth: 480)
                              : ClipOval(
                                  child: DecoratedBox(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0xFF2B2B32),
                                          Color(0xFF18181D),
                                        ],
                                      ),
                                    ),
                                    child: const Center(
                                      child: Icon(
                                        CupertinoIcons.person_fill,
                                        color: Colors.white38,
                                        size: 52,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: _display(
                          size: 15.5,
                          weight: FontWeight.w600,
                          spacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Artist',
                        style: _body(size: 13, color: AppColors.textTertiary),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }

  Widget _sectionHeader(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
    child: Text(
      title,
      style: _display(size: 21, weight: FontWeight.w700, spacing: -0.3),
    ),
  );

  List<Widget> _buildVideoSection(double w) {
    if (_videos.isEmpty) return const [];
    final cardW = (w * 0.62).clamp(200.0, 260.0);
    final cardH = cardW * 9 / 16;

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
      SliverToBoxAdapter(child: _sectionHeader('Music Videos')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: cardH + 54,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _videos.length,
            itemBuilder: (context, i) {
              final v = _videos[i];
              return Padding(
                padding: const EdgeInsets.only(right: 14),
                child: SizedBox(
                  width: cardW,
                  child: _Press(
                    scale: 0.96,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      final ctx = PlaybackContext(
                        type: PlaybackContextType.homeSection,
                        id: 'category_videos_${widget.title}',
                        tracks: _videos,
                        startTrack: v,
                        title: '${widget.title} Videos',
                      );
                      context.read<PlayerState>().setQueue(
                        _videos,
                        startIndex: i,
                        context: ctx,
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: cardW,
                          height: cardH,
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                                width: 0.75,
                              ),
                            ),
                            child: _Img(v.coverUrl, radius: 12, cacheWidth: 520),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          v.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _display(
                            size: 14.5,
                            weight: FontWeight.w600,
                            spacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          v.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(size: 12.5, color: AppColors.textTertiary),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildRelatedSongsSection() {
    if (_relatedSongs.isEmpty) return const [];
    const size = 148.0;

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
      SliverToBoxAdapter(child: _sectionHeader('More in ${widget.title}')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: size + 54,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _relatedSongs.length,
            itemBuilder: (context, i) {
              final t = _relatedSongs[i];
              return Padding(
                padding: const EdgeInsets.only(right: 14),
                child: SizedBox(
                  width: size,
                  child: _Press(
                    scale: 0.96,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      final ctx = PlaybackContext(
                        type: PlaybackContextType.homeSection,
                        id: 'category_related_${widget.title}',
                        tracks: _relatedSongs,
                        startTrack: t,
                        title: 'More in ${widget.title}',
                      );
                      context.read<PlayerState>().setQueue(
                        _relatedSongs,
                        startIndex: i,
                        context: ctx,
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: size,
                          height: size,
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                                width: 0.75,
                              ),
                            ),
                            child: _Img(t.coverUrl, radius: 10, cacheWidth: 420),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _display(
                            size: 14.5,
                            weight: FontWeight.w600,
                            spacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          t.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(size: 12.5, color: AppColors.textTertiary),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildAlbumsSection() {
    if (_albums.isEmpty) return const [];
    const size = 152.0;

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
      SliverToBoxAdapter(child: _sectionHeader('Related Albums')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: size + 54,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _albums.length,
            itemBuilder: (context, i) {
              final alb = _albums[i];
              return Padding(
                padding: const EdgeInsets.only(right: 14),
                child: SizedBox(
                  width: size,
                  child: _Press(
                    scale: 0.96,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.push(
                        context,
                        ZenPageRoute(
                          builder: (_) => AlbumScreen(
                            albumTitle: alb.title,
                            artistName: alb.artist,
                            coverUrl: alb.coverUrl,
                            browseId: alb.browseId,
                          ),
                        ),
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: size,
                          height: size,
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                                width: 0.75,
                              ),
                            ),
                            child: _Img(
                              alb.coverUrl,
                              radius: 10,
                              cacheWidth: 420,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          alb.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _display(
                            size: 14.5,
                            weight: FontWeight.w600,
                            spacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          alb.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(size: 12.5, color: AppColors.textTertiary),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ];
  }

  Widget _buildEmpty() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
      child: Column(
        children: [
          Text(
            'No songs found in ${widget.title}',
            style: _display(size: 19),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Check your connection and try again.',
            style: _body(size: 14),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          _Press(
            onTap: () {
              setState(() => _loading = true);
              _load();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Text(
                'Try Again',
                style: _body(
                  size: 14,
                  weight: FontWeight.w700,
                  color: Colors.black,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Sub-components
// ═════════════════════════════════════════════════════════════════════════════

class _FeaturedTitle extends StatelessWidget {
  const _FeaturedTitle();
  @override
  Widget build(BuildContext context) => Text(
    'Featured Artists',
    style: _display(size: 22, weight: FontWeight.w700, spacing: -0.6),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.track,
    required this.current,
    required this.playing,
    required this.divider,
    required this.onTap,
    required this.onMore,
  });
  final Track track;
  final bool current, playing, divider;
  final VoidCallback onTap, onMore;

  @override
  Widget build(BuildContext context) {
    return _Press(
      scale: 0.985,
      onTap: onTap,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Img(track.coverUrl, radius: 6),
                      if (current)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          alignment: Alignment.center,
                          child: _EqBars(playing: playing),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MediaNormalizer.cleanCompactTitle(track.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _display(
                          size: 14.5,
                          weight: FontWeight.w400,
                          spacing: -0.3,
                          color: current ? AppColors.accent : Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        MediaNormalizer.formatArtists(track.artist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _body(size: 11.5, weight: FontWeight.w400, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                _Press(
                  scale: 0.88,
                  onTap: onMore,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                    child: Icon(
                      CupertinoIcons.ellipsis_vertical,
                      color: AppColors.textSecondary,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (divider)
            Positioned(
              left: 64,
              right: 14,
              bottom: 0,
              child: Container(height: 0.5, color: AppColors.hairline),
            ),
        ],
      ),
    );
  }
}

class _ListSkeleton extends StatefulWidget {
  const _ListSkeleton();

  @override
  State<_ListSkeleton> createState() => _ListSkeletonState();
}

class _ListSkeletonState extends State<_ListSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  )..repeat(reverse: true);

  late final Animation<double> _opacity = Tween(
    begin: 0.45,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _bone(double w, double h, {double r = 6}) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(r),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Column(
          children: [
            for (var i = 0; i < 8; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    _bone(48, 48),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bone(170, 15),
                        const SizedBox(height: 7),
                        _bone(100, 12),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

```

## `mobile/lib/views/details/release_page_motion.dart`

```dart
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/services.dart';
import '../../design_system/widgets/apple_glass.dart';
import 'package:flutter/material.dart';
import '../../design_system/widgets/zen_cached_artwork.dart';

/// Scroll-dependent page surface. Never moves out of the viewport.
class ReleasePageBackdrop extends StatelessWidget {
  const ReleasePageBackdrop({super.key, required this.scroll,
    required this.color, required this.distance});
  final ScrollController scroll;
  final Color color;
  final double distance;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: scroll,
    builder: (_, __) {
      final offset = scroll.hasClients ? scroll.offset : 0.0;
      final p = (offset / distance).clamp(0.0, 1.0).toDouble();
      final e = Curves.easeInOut.transform(p);
      final top = Color.lerp(color, Colors.black, 0.11 + e * 0.16)!;
      final bottom = Color.lerp(color, Colors.black, 0.28 + e * 0.12)!;
      return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [top, color, bottom], stops: const [0, 0.35, 1],
      )));
    },
  );
}

/// Direct scroll interpolation: no independent timed scroll animations.
/// parallax is the visual displacement per unit of scroll in a fixed layer;
/// a negative value compensates for the movement of an in-scroll child.
class ReleaseScrollArt extends StatelessWidget {
  const ReleaseScrollArt({super.key, required this.scroll,
    required this.distance, required this.child, this.parallax = 0.78});
  final ScrollController scroll;
  final double distance, parallax;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(animation: scroll, child: RepaintBoundary(child: child),
      builder: (_, art) {
        final o = scroll.hasClients ? scroll.offset : 0.0;
        final p = (o / distance).clamp(0.0, 1.0).toDouble();
        final fade = Curves.easeInOut.transform(((p - 0.12) / 0.88).clamp(0.0, 1.0).toDouble());
        final blur = reduce ? 0.0 : 15.0 * fade;
        final stretch = reduce ? 1.0 : 1 + ((-o / distance).clamp(0.0, 0.18).toDouble() * 0.55);
        // Keep a stable element tree across blur thresholds; offstage art does
        // not paint or tick, so animated covers are not repeatedly recreated.
        return Offstage(offstage: p >= 1, child: TickerMode(enabled: p < 1,
          child: Opacity(opacity: 1 - fade, child: Transform.translate(
            offset: Offset(0, o > 0 ? -o * parallax : 0),
            child: Transform.scale(scale: stretch * (reduce ? 1 : 1 - p * 0.055),
              alignment: Alignment.topCenter, child: ImageFiltered(
                enabled: blur > 0.45, imageFilter: ui.ImageFilter.blur(
                  sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp), child: art!),
            ),
          )),
        ));
      },
    );
  }
}

/// A stable-size typographic hero. Uses an actual available track image as a
/// short introductory artwork panel, never invents an artist portrait.
class EssentialsArtwork extends StatefulWidget {
  const EssentialsArtwork({super.key, required this.artworkUrl, required this.color});
  final String artworkUrl;
  final Color color;
  @override
  State<EssentialsArtwork> createState() => _EssentialsArtworkState();
}

class _EssentialsArtworkState extends State<EssentialsArtwork> with SingleTickerProviderStateMixin {
  late final AnimationController _transition = AnimationController(vsync: this,
    duration: const Duration(milliseconds: 1250), value: 1);
  bool _played = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }
  @override
  void didUpdateWidget(covariant EssentialsArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeStart();
  }
  void _maybeStart() {
    if (_played || widget.artworkUrl.isEmpty || MediaQuery.disableAnimationsOf(context)) return;
    _played = true;
    _transition.forward(from: 0);
  }
  @override
  void dispose() { _transition.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final foreground = widget.color.computeLuminance() > 0.45 ? const Color(0xFF17120E) : Colors.white;
    return AnimatedBuilder(animation: _transition,
      child: widget.artworkUrl.isEmpty ? null : RepaintBoundary(child: ZenCachedArtwork(
        url: widget.artworkUrl, targetSize: 600, fit: BoxFit.cover,
        placeholder: const SizedBox.expand(), errorWidget: const SizedBox.expand(),
      )),
      builder: (_, image) {
        final t = _transition.value;
        final f = Curves.easeInOutCubic.transform(((t - 0.34) / 0.66).clamp(0.0, 1.0).toDouble());
        return Stack(fit: StackFit.expand, children: [
          if (image != null && f < 1) Opacity(opacity: 1 - f,
            child: Transform.scale(scale: 1 - f * 0.04,
              child: ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: f * 8, sigmaY: f * 8),
                child: image))),
          Center(child: Opacity(opacity: image == null ? 1 : f,
            child: Transform.translate(offset: Offset(0, (1 - f) * 9),
              child: Text('Essentials', textAlign: TextAlign.center,
                style: TextStyle(color: foreground, fontSize: 32,
                  fontWeight: FontWeight.w700, letterSpacing: -1.5))))),
        ]);
      },
    );
  }
}

/// Separate share circle, shown only while the main island is unmerged.
/// It uses the shared V4 optical material, not a separate glass implementation.
class ReleaseShareButton extends StatelessWidget {
  const ReleaseShareButton({super.key, required this.scroll, required this.onTap});
  final ScrollController scroll;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Positioned(
    right: 54, top: math.max(54.0, MediaQuery.paddingOf(context).top + 4),
    width: 36, height: 36,
    child: AnimatedBuilder(animation: scroll,
      child: Tooltip(message: 'Share', child: AppleGlass(
        borderRadius: BorderRadius.circular(18), interactive: true,
        onTap: () { HapticFeedback.selectionClick(); onTap(); },
        child: const Center(child: Icon(Icons.share_rounded, color: Colors.white, size: 18)),
      )),
      builder: (_, child) {
        final o = scroll.hasClients ? scroll.offset : 0.0;
        final p = (o / 72).clamp(0.0, 1.0).toDouble();
        if (p >= 1) return const SizedBox.shrink();
        return IgnorePointer(ignoring: p > 0.45, child: Opacity(opacity: 1 - p, child: child));
      },
    ),
  );
}

```
