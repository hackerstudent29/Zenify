import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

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

// ═════════════════════════════════════════════════════════════════════════════
// Primitives
// ═════════════════════════════════════════════════════════════════════════════

const _kPressSpring = SpringDescription(mass: 1, stiffness: 430, damping: 21);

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

double _interval(
  double t,
  double begin,
  double end, [
  Curve c = Curves.easeOutCubic,
]) {
  if (end <= begin) return t >= end ? 1 : 0;
  return c.transform(((t - begin) / (end - begin)).clamp(0.0, 1.0));
}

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
    if (!mounted) return;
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

class _CategoryScreenState extends State<CategoryScreen>
    with TickerProviderStateMixin {
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);

  List<Track> _tracks = const [];
  List<Track> _videos = const [];
  List<Track> _relatedSongs = const [];
  List<({String title, String artist, String coverUrl, String? browseId})>
  _albums = const [];
  final Map<String, String> _artistAvatars = {};
  bool _loading = true;
  bool _expanded = false;
  int _loadToken = 0;
  Timer? _revealTimer;

  late final Color _seedColor = _computeSeed();

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  late final AnimationController _listIn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _entrance.forward();

    final init = widget.initialTracks;
    if (init != null && init.isNotEmpty) {
      _tracks = init;
      _loading = false;
      _resolveArtistAvatars(init);
      _loadExtras();
      _revealList(delay: const Duration(milliseconds: 320));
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

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _offset.value = _scroll.offset;
  }

  void _revealList({Duration delay = Duration.zero}) {
    _revealTimer?.cancel();
    if (delay == Duration.zero) {
      if (mounted) _listIn.forward(from: 0);
    } else {
      _revealTimer = Timer(delay, () {
        if (mounted) _listIn.forward(from: 0);
      });
    }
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
      _revealList();
    } catch (_) {
      if (mounted && token == _loadToken) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    _scroll.removeListener(_onScroll);
    _entrance.dispose();
    _listIn.dispose();
    _offset.dispose();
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
    final art = (w * 0.60).clamp(190.0, 260.0);

    final activeId = context.select<PlayerState, String?>(
      (p) => p.currentTrack?.id,
    );
    final playing = context.select<PlayerState, bool>((p) => p.isPlaying);

    return Scaffold(
      backgroundColor: Zen.bg,
      body: Stack(
        children: [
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
                  itemExtent: 64,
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
                    return _Stagger(controller: _listIn, index: i, child: row);
                  }, childCount: _tracks.length),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Text(
                      '${_tracks.length} ${_tracks.length == 1 ? 'song' : 'songs'}',
                      style: _body(size: 14, color: AppColors.textTertiary),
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
              revealOffset: top + 56 + art + 40,
              onBack: () => Navigator.maybePop(context),
              onMore: _menu,
            ),
          ),
        ],
      ),
    );
  }

  /// Apple Music style hero: artwork, title, curator, Play / Shuffle, blurb.
  Widget _buildHead(double w, double top, double art) {
    final desc = widget.description;
    final label = widget.heroLabel ?? widget.title;
    final mosaicCovers = <String>[];
    for (final t in _tracks) {
      final u = t.coverUrl.trim();
      if (u.isNotEmpty && !mosaicCovers.contains(u)) {
        mosaicCovers.add(u);
        if (mosaicCovers.length == 4) break;
      }
    }
    final coverUrl = mosaicCovers.isNotEmpty ? mosaicCovers.first : '';

    final content = Padding(
      padding: EdgeInsets.fromLTRB(24, top + 56, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Artwork
          _Reveal(
            controller: _entrance,
            begin: 0.0,
            end: 0.6,
            dy: 20,
            child: ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (context, off, child) {
                final s = off < 0
                    ? 1 + (-off / (art * 2)).clamp(0.0, 0.25)
                    : 1 - (off / art * 0.15).clamp(0.0, 0.15);
                return Transform.scale(
                  scale: s,
                  alignment: Alignment.bottomCenter,
                  child: child,
                );
              },
              child: Container(
                width: art,
                height: art,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 36,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (mosaicCovers.length >= 4)
                        Column(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _Img(
                                      mosaicCovers[0],
                                      radius: 0,
                                      cacheWidth: 420,
                                    ),
                                  ),
                                  const SizedBox(width: 1.5),
                                  Expanded(
                                    child: _Img(
                                      mosaicCovers[1],
                                      radius: 0,
                                      cacheWidth: 420,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 1.5),
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _Img(
                                      mosaicCovers[2],
                                      radius: 0,
                                      cacheWidth: 420,
                                    ),
                                  ),
                                  const SizedBox(width: 1.5),
                                  Expanded(
                                    child: _Img(
                                      mosaicCovers[3],
                                      radius: 0,
                                      cacheWidth: 420,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (coverUrl.isNotEmpty)
                        _Img(coverUrl, radius: 16, cacheWidth: 800)
                      else
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(_seedColor, Colors.white, 0.25)!,
                                _seedColor,
                                Color.lerp(_seedColor, Colors.black, 0.52)!,
                              ],
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.22),
                                ),
                              ),
                              child: const Icon(
                                CupertinoIcons.music_note_2,
                                color: Colors.white,
                                size: 40,
                              ),
                            ),
                          ),
                        ),
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                              width: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),

          // Title
          _Reveal(
            controller: _entrance,
            begin: 0.12,
            end: 0.68,
            dy: 14,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _display(
                size: 28,
                weight: FontWeight.w700,
                spacing: -0.6,
              ).copyWith(height: 1.12),
            ),
          ),
          const SizedBox(height: 4),

          // Curator / subtitle in accent colour
          _Reveal(
            controller: _entrance,
            begin: 0.20,
            end: 0.74,
            dy: 12,
            child: Text(
              widget.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _body(
                size: 17,
                weight: FontWeight.w500,
                color: AppColors.accent,
              ),
            ),
          ),
          const SizedBox(height: 22),

          // Play · Shuffle
          _Reveal(
            controller: _entrance,
            begin: 0.30,
            end: 0.84,
            dy: 16,
            child: Row(
              children: [
                Expanded(
                  child: _PillBtn(
                    icon: CupertinoIcons.play_fill,
                    label: 'Play',
                    onTap: () => _play(0),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _PillBtn(
                    icon: CupertinoIcons.shuffle,
                    label: 'Shuffle',
                    onTap: () => _play(0, shuffle: true),
                  ),
                ),
              ],
            ),
          ),

          // Description
          if (desc != null && desc.trim().isNotEmpty) ...[
            const SizedBox(height: 18),
            _Reveal(
              controller: _entrance,
              begin: 0.42,
              end: 0.95,
              dy: 12,
              child: AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: desc,
                            style: _body(
                              size: 14.5,
                              color: Colors.white.withValues(alpha: 0.70),
                            ),
                          ),
                          TextSpan(
                            text: _expanded ? '  LESS' : '  MORE',
                            style: _body(
                              size: 13,
                              weight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      maxLines: _expanded ? null : 3,
                      overflow: _expanded
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    // Only the opacity depends on scroll; the heavy subtree is built once.
    return ValueListenableBuilder<double>(
      valueListenable: _offset,
      child: content,
      builder: (context, off, child) {
        final collapse = (off / (art + 60)).clamp(0.0, 1.0);
        return Opacity(
          opacity: (1.0 - collapse * 1.25).clamp(0.0, 1.0),
          child: child,
        );
      },
    );
  }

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

/// Fade + rise driven by a window of a shared controller.
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.controller,
    required this.begin,
    required this.end,
    required this.child,
    this.dy = 18,
  });
  final Animation<double> controller;
  final double begin, end, dy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (_, c) {
        final v = _interval(controller.value, begin, end);
        if (v >= 1) return c!;
        return Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, (1 - v) * dy), child: c),
        );
      },
    );
  }
}

/// Row entrance. Once the controller completes, rows are static, so recycled
/// rows never replay the animation while scrolling.
class _Stagger extends StatelessWidget {
  const _Stagger({
    required this.controller,
    required this.index,
    required this.child,
  });
  final AnimationController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (controller.isCompleted) return child;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (_, c) {
        final s = (index.clamp(0, 10)) * 0.045;
        final v = _interval(controller.value, s, s + 0.45);
        return Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, (1 - v) * 16), child: c),
        );
      },
    );
  }
}

class _FeaturedTitle extends StatelessWidget {
  const _FeaturedTitle();
  @override
  Widget build(BuildContext context) => Text(
    'Featured Artists',
    style: _display(size: 22, weight: FontWeight.w700, spacing: -0.6),
  );
}

/// Apple Music style translucent action button with accent-coloured content.
class _PillBtn extends StatelessWidget {
  const _PillBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Press(
      scale: 0.96,
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: AppColors.accent),
            const SizedBox(width: 8),
            Text(
              label,
              style: _body(
                size: 17,
                weight: FontWeight.w600,
                color: AppColors.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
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
            padding: const EdgeInsets.only(left: 20),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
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
                const SizedBox(width: 12),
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
                          size: 16.5,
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
                        style: _body(size: 13.5),
                      ),
                    ],
                  ),
                ),
                _Press(
                  scale: 0.88,
                  onTap: onMore,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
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
              left: 80,
              right: 0,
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
    duration: const Duration(milliseconds: 900),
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
