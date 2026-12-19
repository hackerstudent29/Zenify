import 'dart:math' as math;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../design_system/widgets/album_playlist_cards.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/apple_editorial_service.dart';
import '../../services/artist_service.dart';
import '../../services/innertube_service.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../utils/media_normalizer.dart';
import '../new/editorial_playlist_screen.dart';
import '../search/search_collection.dart';
import 'album_screen.dart';
import 'artist_popup.dart';
import 'artist_screen.dart';
import 'release_page_motion.dart';

// ═════════════════════════════════════════════════════════════════════════════
// Primitives
// ═════════════════════════════════════════════════════════════════════════════

const _kPressSpring = SpringDescription(mass: 1, stiffness: 430, damping: 38);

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
  height: 1.25,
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
  height: 1.25,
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
    _c.animateWith(SpringSimulation(_kPressSpring, _c.value, v, _c.velocity));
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
    this.widescreen = false,
    this.videoId,
  });
  final String url;
  final double radius;
  final bool circular;
  final int cacheWidth;
  final bool widescreen;
  final String? videoId;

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
      fallbackVideoId: videoId,
      isBanner: widescreen,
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
    this.discoveryKey,
    this.discoveryArtwork,
    this.subtitle = 'Curated by Zenify',
    this.description,
    this.colors,
  });

  final String title;
  final String? heroLabel;
  final String? discoveryKey;
  final String? discoveryArtwork;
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

  SearchCollection? _discovery;
  String get _subtitle =>
      _discovery?.collections.first.title ?? widget.subtitle;
  List<Track> _tracks = const [];
  List<Track> _videos = const [];
  List<Track> _relatedSongs = const [];
  List<({String title, String artist, String coverUrl, String? browseId})>
  _albums = const [];
  final Map<String, String> _artistAvatars = {};
  bool _loading = true;
  bool _expanded = false;
  int _loadToken = 0;
  Color _artColor = const Color(0xFF252527);
  String? _paletteKey;

  String get _heroArtwork => _tracks
      .map((t) => t.coverUrl.trim())
      .firstWhere((url) => url.isNotEmpty, orElse: () => '');

  List<String> get _heroArtworks {
    final seen = <String>{};
    final out = <String>[];
    for (final t in _tracks) {
      final url = t.coverUrl.trim();
      if (url.isNotEmpty && seen.add(url)) {
        out.add(url);
        if (out.length >= 10) break;
      }
    }
    return out;
  }

  Future<void> _refreshPalette() async {
    if (widget.colors != null && widget.colors!.isNotEmpty) return;
    final url = _heroArtwork;
    if (_paletteKey == url) return;
    _paletteKey = url;
    if (url.isEmpty) return;
    final color = await ReleaseArtworkPalette.load(url);
    if (mounted && _paletteKey == url && color != null) {
      setState(() => _artColor = ReleaseArtworkPalette.categoryBody(color));
    }
  }

  @override
  void initState() {
    super.initState();
    final colors = widget.colors;
    if (colors != null && colors.isNotEmpty) {
      _artColor = ReleaseArtworkPalette.categoryBody(colors.first);
    }

    final init = widget.initialTracks;
    if (init != null && init.isNotEmpty) {
      _tracks = init;
      _loading = false;
      _refreshPalette();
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
          <
            ({String title, String artist, String coverUrl, String? browseId})
          >[];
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
      final slug = widget.discoveryKey;
      SearchCollection? collection;
      if (slug != null) {
        try {
          collection = await SearchCollection.load(slug);
        } on Object {
          // A missing asset must still leave the category searchable.
        }
      }
      if (!mounted || token != _loadToken) return;
      final r = collection == null
          ? await InnerTubeService.instance.search(effectiveQuery)
          : collection.songs.map((song) => song.toTrack()).toList();
      if (!mounted || token != _loadToken) return;
      setState(() {
        _discovery = collection;
        _tracks = r;
        _loading = false;
      });
      _refreshPalette();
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
      showHeader: false,
      autoFloating: true,
      title: widget.title,
      subtitle: _subtitle,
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
    final art = math.max(
      top + releaseUnit(context, 300),
      releaseUnit(context, 342),
    );
    final base = _artColor;

    final activeId = context.select<PlayerState, String?>(
      (p) => p.currentTrack?.id,
    );
    final playing = context.select<PlayerState, bool>((p) => p.isPlaying);

    return Scaffold(
      backgroundColor: base,
      body: Stack(
        children: [
          Positioned.fill(
            child: ReleasePageBackdrop(
              scroll: _scroll,
              color: base,
              distance: art,
            ),
          ),
          _essentialsSurface(art),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: art,
            child: IgnorePointer(
              child: ClipRect(
                child: ReleaseScrollArt(
                  scroll: _scroll,
                  distance: art,
                  child: _buildHeroArtwork(top, art),
                ),
              ),
            ),
          ),
          // 1. Scroll content
          CustomScrollView(
            controller: _scroll,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(child: _buildHead(art)),
              if (_loading)
                const SliverToBoxAdapter(child: _ListSkeleton())
              else if (_tracks.isEmpty)
                SliverToBoxAdapter(child: _buildEmpty())
              else ...[
                if (_discovery != null)
                  SliverToBoxAdapter(child: _discoveryHeading(_discovery!)),
                SliverFixedExtentList(
                  itemExtent: math.max(
                    releaseUnit(context, 52),
                    releaseTextRoom(context, 14, 1) +
                        releaseTextRoom(context, 11.5, 1) +
                        8,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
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
                    },
                    childCount: _tracks.length,
                    addAutomaticKeepAlives: false,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Text(
                      '${_tracks.length} ${_tracks.length == 1 ? 'song' : 'songs'}',
                      style: _body(
                        size: 12.5,
                        weight: FontWeight.w400,
                        color: Colors.white60,
                      ),
                    ),
                  ),
                ),
                if (_discovery != null) ..._discoveryShelf(_discovery!),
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
              subtitle: _subtitle,
              showBack: true,
              showProfile: false,
              scrollController: _scroll,
              revealOffset: art - releaseUnit(context, 44),
              height: releaseUnit(context, 32),
              horizontalMargin: releaseUnit(context, 8.5),
              topPadding: math.max(top + 4, releaseUnit(context, 51)),
              backIcon: Icons.arrow_back_rounded,
              backIconSize: releaseUnit(context, 17),
              scrollBackdropTint: base,
              onBack: () => Navigator.maybePop(context),
              trailingWidth: releaseUnit(context, 32),
              trailing: MediaHeaderActions(
                scroll: _scroll,
                revealOffset: art - releaseUnit(context, 44),
                diameter: releaseUnit(context, 32),
                gap: releaseUnit(context, 10),
                glyphSize: releaseUnit(context, 17),
                verticalMenu: true,
                onMore: _menu,
                onShare: () =>
                    SharePlus.instance.share(ShareParams(text: widget.title)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The warm gradient ends beneath the controls, not at the portrait edge.
  /// Scroll it with the content; the portrait has its own delayed blur layer.
  Widget _essentialsSurface(double art) {
    final height = art + releaseUnit(context, 136);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: height,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _scroll,
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: _artColor),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 360),
            builder: (_, tint, _) {
              final base = tint ?? _artColor;
              final bright = ReleaseArtworkPalette.hero(base);
              return DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(bright, base, .20)!,
                      bright,
                      bright,
                      base,
                    ],
                    stops: const [0, .20, .60, 1],
                  ),
                ),
              );
            },
          ),
          builder: (_, surface) {
            final offset = _scroll.hasClients
                ? math.max(0.0, _scroll.offset)
                : 0.0;
            if (offset >= height) return const SizedBox.shrink();
            final fade = ((offset - art * .45) / (art * .37))
                .clamp(0.0, 1.0)
                .toDouble();
            return Transform.translate(
              offset: Offset(0, -offset),
              child: Opacity(
                opacity: 1 - Curves.easeInOut.transform(fade),
                child: surface,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeroArtwork(double top, double art) {
    final asset = widget.discoveryArtwork;
    if (asset != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.only(top: top, left: 18, right: 18),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(asset, fit: BoxFit.cover,
                excludeFromSemantics: true),
            ),
          ),
        ),
      );
    }
    final artwork = _heroArtwork;
    final artworks = _heroArtworks;
    final heroTitle = (widget.heroLabel?.trim().isNotEmpty == true)
        ? widget.heroLabel!.trim()
        : widget.title;
    final artTop = math.max(
      top + releaseUnit(context, 41),
      releaseUnit(context, 81),
    );
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: _artColor),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      builder: (_, tint, _) => Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: artTop,
            left: releaseUnit(context, 31),
            right: releaseUnit(context, 31),
            height: math.max(0.0, art - artTop - releaseUnit(context, 42)),
            child: EssentialsArtwork(
              key: ValueKey(heroTitle),
              title: heroTitle,
              artworkUrl: artwork,
              artworkUrls: artworks,
              scrollController: _scroll,
              color: ReleaseArtworkPalette.hero(tint ?? _artColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHead(double art) {
    final desc = widget.description?.trim();
    final base = _artColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: art),
        Padding(
          padding: EdgeInsets.fromLTRB(
            releaseUnit(context, 14),
            releaseUnit(context, 4),
            releaseUnit(context, 14),
            releaseUnit(context, 14),
          ),
          child: Column(
            children: [
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: _display(
                  size: releaseUnit(context, 16),
                  weight: FontWeight.w500,
                  spacing: -0.15,
                ),
              ),
              if (_subtitle.trim().isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  _subtitle,
                  textAlign: TextAlign.center,
                  style: _body(
                    size: releaseUnit(context, 16),
                    weight: FontWeight.w400,
                    color: Colors.white,
                  ),
                ),
              ],
              SizedBox(height: releaseUnit(context, 16)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _categoryAction(
                    CupertinoIcons.shuffle,
                    'Shuffle',
                    () => _play(0, shuffle: true),
                  ),
                  SizedBox(width: releaseUnit(context, 10.5)),
                  _Press(
                    onTap: _tracks.isEmpty ? null : () => _play(0),
                    scale: 0.95,
                    child: AppleGlass(
                      borderRadius: BorderRadius.circular(
                        releaseUnit(context, 21),
                      ),
                      shadow: false,
                      overrideBaseColor: 'white',
                      child: Container(
                        width: releaseUnit(context, 136),
                        height: releaseUnit(context, 41),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .9),
                          borderRadius: BorderRadius.circular(
                            releaseUnit(context, 21),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              CupertinoIcons.play_fill,
                              size: releaseUnit(context, 14),
                              color: base,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Play',
                              style: _body(
                                size: releaseUnit(context, 14),
                                weight: FontWeight.w600,
                                color: base,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: releaseUnit(context, 10.5)),
                  _categoryAction(
                    CupertinoIcons.plus,
                    'Add to Queue',
                    _queueAll,
                  ),
                ],
              ),
              if (desc != null && desc.isNotEmpty) ...[
                const SizedBox(height: 14),
                AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          desc,
                          maxLines: _expanded ? null : 2,
                          overflow: _expanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: _body(
                            size: 13,
                            weight: FontWeight.w400,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _Press(
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text(
                            _expanded ? 'LESS' : 'MORE',
                            style: _body(
                              size: 11,
                              weight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14),
          child: Divider(height: 1, thickness: 0.5, color: Color(0x30FFFFFF)),
        ),
      ],
    );
  }

  Widget _categoryAction(IconData icon, String label, VoidCallback action) {
    final d = releaseUnit(context, 41);
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: _Press(
          onTap: _tracks.isEmpty ? null : action,
          scale: .95,
          child: SizedBox.square(
            dimension: math.max(44.0, d),
            child: Center(
              child: ReleaseHeroGlassCircle(
                diameter: d,
                child: Icon(
                  icon,
                  size: releaseUnit(context, 17),
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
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

    final size = releaseUnit(context, 94);
    final itemExtent = size + releaseUnit(context, 10);

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
      SliverToBoxAdapter(child: _sectionHeader('Featured Artists')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: releaseShelfHeight(context, size, people: true),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: ReleaseSnapPhysics(
              parent: const BouncingScrollPhysics(),
              itemExtent: itemExtent,
            ),
            padding: EdgeInsets.only(
              left: releaseUnit(context, 17),
              right: releaseUnit(context, 7),
            ),
            itemCount: artists.length,
            itemExtent: itemExtent,
            addAutomaticKeepAlives: false,
            itemBuilder: (context, i) {
              final a = artists[i];
              return Padding(
                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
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
                        decoration: const BoxDecoration(shape: BoxShape.circle),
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
                              ? _Img(a.avatar, circular: true, cacheWidth: 256)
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
                      SizedBox(height: releaseUnit(context, 6)),
                      Text(
                        a.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: _display(
                          size: releaseUnit(context, 12),
                          weight: FontWeight.w400,
                          spacing: -0.2,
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
    ];
  }

  void _openCollection(AppleEditorialItem item) {
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (_) => item.kind == AppleEditorialKind.album
            ? AlbumScreen(
                albumTitle: item.title,
                artistName: item.subtitle,
                coverUrl: item.artworkUrl,
                initialTracks: item.id == _discovery?.collections.first.id
                    ? _tracks
                    : null,
              )
            : EditorialPlaylistScreen(playlist: item),
      ),
    );
  }

  Widget _discoveryHeading(SearchCollection collection) => Padding(
    padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
    child: Row(
      children: [
        Expanded(
          child: Text('Songs', style: _display(size: releaseUnit(context, 20))),
        ),
        TextButton(
          onPressed: () => _openCollection(collection.collections.first),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          child: const Text('See All'),
        ),
      ],
    ),
  );

  List<Widget> _discoveryShelf(SearchCollection collection) {
    final mixes = collection.collections.first.kind == AppleEditorialKind.album;
    final side = releaseUnit(context, 144);
    final gap = releaseUnit(context, 12);
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 26)),
      SliverToBoxAdapter(
        child: _sectionHeader(mixes ? 'Featured Mixes' : 'Featured Playlists'),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: side + releaseTextRoom(context, 13, 2) + 12,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: releaseUnit(context, 17)),
            physics: ReleaseSnapPhysics(
              parent: const BouncingScrollPhysics(),
              itemExtent: side + gap,
            ),
            itemCount: collection.collections.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (_, index) {
              final item = collection.collections[index];
              return SizedBox(
                width: side,
                child: _Press(
                  onTap: () => _openCollection(item),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox.square(
                        dimension: side,
                        child: _Img(item.artworkUrl, radius: 8, cacheWidth: 480),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _display(
                          size: releaseUnit(context, 13),
                          weight: FontWeight.w500,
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
    ];
  }

  Widget _sectionHeader(String title) => Padding(
    padding: EdgeInsets.fromLTRB(
      releaseUnit(context, 17),
      0,
      releaseUnit(context, 17),
      releaseUnit(context, 12),
    ),
    child: Text(
      title,
      style: _display(
        size: releaseUnit(context, 20),
        weight: FontWeight.w700,
        spacing: -0.4,
      ),
    ),
  );

  List<Widget> _buildVideoSection(double w) {
    if (_videos.isEmpty) return const [];
    final cardW = releaseUnit(context, 302);
    final cardH = cardW * 9 / 16;

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
      SliverToBoxAdapter(child: _sectionHeader('Music Videos')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: releaseShelfHeight(context, cardH),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: ReleaseSnapPhysics(
              parent: const BouncingScrollPhysics(),
              itemExtent: cardW + releaseUnit(context, 10),
            ),
            padding: EdgeInsets.only(
              left: releaseUnit(context, 17),
              right: releaseUnit(context, 7),
            ),
            itemCount: _videos.length,
            itemExtent: cardW + releaseUnit(context, 10),
            itemBuilder: (context, i) {
              final v = _videos[i];
              return Padding(
                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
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
                              borderRadius: BorderRadius.circular(
                                releaseUnit(context, 4),
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                                width: 0.75,
                              ),
                            ),
                            child: _Img(
                              v.coverUrl,
                              radius: releaseUnit(context, 4),
                              cacheWidth: 720,
                              widescreen: true,
                              videoId: v.id,
                            ),
                          ),
                        ),
                        SizedBox(height: releaseUnit(context, 5)),
                        Text(
                          v.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _display(
                            size: releaseUnit(context, 12.5),
                            weight: FontWeight.w400,
                            spacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          v.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(
                            size: releaseUnit(context, 11.5),
                            weight: FontWeight.w400,
                            color: Colors.white70,
                          ),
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
    final size = releaseUnit(context, 146);

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
      SliverToBoxAdapter(child: _sectionHeader('More in ${widget.title}')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: releaseShelfHeight(context, size),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: ReleaseSnapPhysics(
              parent: const BouncingScrollPhysics(),
              itemExtent: size + releaseUnit(context, 10),
            ),
            padding: EdgeInsets.only(
              left: releaseUnit(context, 17),
              right: releaseUnit(context, 7),
            ),
            itemCount: _relatedSongs.length,
            itemExtent: size + releaseUnit(context, 10),
            itemBuilder: (context, i) {
              final t = _relatedSongs[i];
              return Padding(
                padding: EdgeInsets.only(right: releaseUnit(context, 10)),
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
                              borderRadius: BorderRadius.circular(
                                releaseUnit(context, 4),
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                                width: 0.75,
                              ),
                            ),
                            child: _Img(
                              t.coverUrl,
                              radius: releaseUnit(context, 4),
                              cacheWidth: 400,
                            ),
                          ),
                        ),
                        SizedBox(height: releaseUnit(context, 5)),
                        Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _display(
                            size: releaseUnit(context, 12.5),
                            weight: FontWeight.w400,
                            spacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          t.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(
                            size: releaseUnit(context, 11.5),
                            weight: FontWeight.w400,
                            color: Colors.white70,
                          ),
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
    final classic = AlbumPlaylistCards.classic(context);
    final size = classic
        ? AlbumPlaylistCards.square(MediaQuery.sizeOf(context).width)
        : releaseUnit(context, 146);
    final gap = classic ? AlbumPlaylistCards.gap : releaseUnit(context, 10);
    final radius = classic ? AlbumPlaylistCards.radius : releaseUnit(context, 4);

    return [
      const SliverToBoxAdapter(child: SizedBox(height: 28)),
      SliverToBoxAdapter(child: _sectionHeader('Related Albums')),
      SliverToBoxAdapter(
        child: SizedBox(
          height: releaseShelfHeight(context, size),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: ReleaseSnapPhysics(
              parent: const BouncingScrollPhysics(),
              itemExtent: size + gap,
            ),
            padding: EdgeInsets.only(
              left: classic ? AlbumPlaylistCards.gutter : releaseUnit(context, 17),
              right: classic ? AlbumPlaylistCards.gutter - gap : releaseUnit(context, 7),
            ),
            itemCount: _albums.length,
            itemExtent: size + gap,
            itemBuilder: (context, i) {
              final alb = _albums[i];
              return Padding(
                padding: EdgeInsets.only(right: gap),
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
                              borderRadius: BorderRadius.circular(radius),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                                width: classic ? .5 : .75,
                              ),
                            ),
                            child: _Img(
                              alb.coverUrl,
                              radius: radius,
                              cacheWidth: 400,
                            ),
                          ),
                        ),
                        SizedBox(height: releaseUnit(context, 5)),
                        Text(
                          alb.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _display(
                            size: releaseUnit(context, 12.5),
                            weight: FontWeight.w400,
                            spacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          alb.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(
                            size: releaseUnit(context, 11.5),
                            weight: FontWeight.w400,
                            color: Colors.white70,
                          ),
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
            padding: EdgeInsets.only(
              left: releaseUnit(context, 17),
              right: releaseUnit(context, 8),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: releaseUnit(context, 40),
                  height: releaseUnit(context, 40),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Img(
                        track.coverUrl,
                        radius: releaseUnit(context, 4),
                        cacheWidth: 160,
                      ),
                      if (current)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(
                              releaseUnit(context, 4),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: _EqBars(playing: playing),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: releaseUnit(context, 10.5)),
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
                          size: releaseUnit(context, 14),
                          weight: FontWeight.w600,
                          spacing: -0.3,
                          color: current ? AppColors.accent : Colors.white,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        MediaNormalizer.formatArtists(track.artist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _body(
                          size: releaseUnit(context, 11.5),
                          weight: FontWeight.w400,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                _Press(
                  scale: 0.88,
                  onTap: onMore,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      CupertinoIcons.ellipsis_vertical,
                      color: AppColors.textSecondary,
                      size: releaseUnit(context, 16),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (divider)
            Positioned(
              left: releaseUnit(context, 67.5),
              right: releaseUnit(context, 17),
              bottom: 0,
              child: Container(
                height: 0.5,
                color: Colors.white.withValues(alpha: .13),
              ),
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
