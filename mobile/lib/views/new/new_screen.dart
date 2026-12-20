import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/motion/zen_page_route.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/album_playlist_cards.dart';
import '../../design_system/widgets/viewport_lazy.dart';
import '../../design_system/widgets/dynamic_island_header.dart'
    show DynamicIslandHeader, brandedRootHeaderTop, rootPageUnit;
import '../../design_system/widgets/media_card.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/zen_cached_artwork.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/track.dart';
import '../../services/apple_editorial_service.dart';
import '../../services/country_service.dart';
import '../../services/innertube_service.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../services/stream_resolver_service.dart';
import '../../utils/media_normalizer.dart';
import '../details/artist_screen.dart' show ArtistSectionPage;
import 'chart_artwork_tile.dart';
import 'editorial_playlist_screen.dart';
import 'uhd_motion_cover.dart';

/// Apple Music-style "New" editorial & charts page powered by public
/// `music.apple.com/{country}/new` + `/new/top-charts` serialized data,
/// playing audio & videos through Zenify's InnerTube resolver while keeping
/// Apple Music's artwork and motion covers.
class NewScreen extends StatefulWidget {
  const NewScreen({super.key});

  @override
  State<NewScreen> createState() => _NewScreenState();
}

class _NewScreenState extends State<NewScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  AppleEditorialPage? _page;
  List<Track> _fallbackReleases = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    CountryService.instance.countryNotifier.addListener(_onCountryChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    CountryService.instance.countryNotifier.removeListener(_onCountryChanged);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onCountryChanged() {
    unawaited(_load(forceRefresh: true));
  }

  int _generation = 0;
  Future<void> _load({bool forceRefresh = false}) async {
    final request = ++_generation;
    if (mounted) setState(() => _loading = true);
    final page = await AppleEditorialService.instance.fetchNewPage(
      forceRefresh: forceRefresh,
    );

    if (!mounted || request != _generation) return;
    List<Track> fallbackReleases = const [];
    if (page == null || page.isEmpty) {
      try {
        final cc = CountryService.instance.currentCode;
        fallbackReleases = await InnerTubeService.instance
            .getNewReleases(countryCode: cc)
            .timeout(const Duration(seconds: 6), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]);
      } catch (_) {}
    }

    if (!mounted || request != _generation) return;
    setState(() {
      _page = page;
      _fallbackReleases = fallbackReleases;
      _loading = false;
    });
    _warmed = false;
  }

  bool _warmed = false;

  void _warmWhenNear() {
    final page = _page;
    if (_warmed || _loading || page == null) return;
    _warmed = true;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      if (!TickerMode.getValuesNotifier(context).value.enabled) {
        _warmed = false;
        return;
      }
      unawaited(_prewarmTopTracks(page, generation));
    });
  }

  Future<void> _prewarmTopTracks(
    AppleEditorialPage page,
    int generation,
  ) async {
    try {
      final targets = <AppleEditorialItem>[];
      for (final section in page.sections) {
        if (section.sectionKind != AppleEditorialSectionKind.trackGrid) {
          continue;
        }
        for (final item in section.items) {
          if (item.title.trim().isEmpty) continue;
          targets.add(item);
          if (targets.length >= 3) break;
        }
        if (targets.length >= 3) break;
      }
      if (targets.isEmpty) return;
      final results = await Future.wait(
        targets.map((item) {
          final query = '${item.title} ${item.subtitle}'.trim();
          return InnerTubeService.instance
              .searchSongsNative(query)
              .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
              .catchError((_) => <Track>[]);
        }),
      );
      final ids = <String>[];
      for (final list in results) {
        if (list.isNotEmpty && list.first.id.trim().isNotEmpty) {
          ids.add(list.first.id);
        }
      }
      if (mounted &&
          generation == _generation &&
          TickerMode.getValuesNotifier(context).value.enabled &&
          ids.isNotEmpty) {
        StreamResolverService.instance.prewarmTrackIds(ids, limit: 3);
      }
    } catch (_) {}
  }

  static bool _isExcludedSection(AppleEditorialSection s) {
    if (s.sectionKind == AppleEditorialSectionKind.videoShelf) return true;
    final t = s.title.toLowerCase().replaceAll('’', "'").trim();
    return t.contains('dj mixes') ||
        t.contains('music video') ||
        t == 'only on apple music' ||
        t.startsWith("everyone's listening to");
  }

  void _openSectionPage(AppleEditorialSection section) {
    if (section.items.isEmpty) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (ctx) {
          final viewport = MediaQuery.sizeOf(ctx).width;
          final isRadio =
              section.sectionKind == AppleEditorialSectionKind.radioEpisodes;
          final videos =
              section.sectionKind == AppleEditorialSectionKind.videoShelf ||
              section.items.every(
                (item) => item.kind == AppleEditorialKind.musicVideo,
              );
          final classic = !videos && AlbumPlaylistCards.classic(ctx);
          final grid = AlbumPlaylistCards.grid(viewport);
          final columns = classic ? grid.columns : 2;
          final inset = classic ? grid.inset : rootPageUnit(ctx, 17);
          final gap = classic ? AlbumPlaylistCards.gap : rootPageUnit(ctx, 10);
          final cardWidth =
              (viewport - 2 * inset - (columns - 1) * gap) / columns;
          final radius = classic
              ? AlbumPlaylistCards.radius
              : rootPageUnit(ctx, 4);
          final scaler = MediaQuery.textScalerOf(ctx);
          final labels =
              scaler.scale(rootPageUnit(ctx, 12.5)) * 1.25 +
              scaler.scale(rootPageUnit(ctx, 11.5)) * 1.25 +
              rootPageUnit(ctx, 18);

          return ArtistSectionPage(
            title: section.title,
            slivers: [
              if (isRadio)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverList.separated(
                    itemCount: section.items.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      indent: 90,
                      color: Colors.white.withValues(alpha: .08),
                    ),
                    itemBuilder: (_, i) => _RadioEpisodeRow(
                      item: section.items[i],
                      onTap: () =>
                          _handleItemTap(section.items[i], section.items),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: gap,
                      mainAxisSpacing: rootPageUnit(ctx, 14),
                      mainAxisExtent:
                          cardWidth * (videos ? 9 / 16 : 1) + labels,
                    ),
                    itemCount: section.items.length,
                    itemBuilder: (_, i) {
                      final item = section.items[i];
                      final video =
                          videos || item.kind == AppleEditorialKind.musicVideo;
                      final sub =
                          AppleEditorialItem.normalizeCollectionSubtitle(
                            item.subtitle,
                            kind: item.kind,
                          );
                      return PressableScale(
                        scale: .98,
                        onTap: () => _handleItemTap(item, section.items),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AspectRatio(
                              aspectRatio: video ? 16 / 9 : 1,
                              child:
                                  !video &&
                                      UhdMotionCover.assetIdForTitle(
                                            item.title,
                                          ) !=
                                          null
                                  ? UhdMotionCover(
                                      assetId: UhdMotionCover.assetIdForTitle(
                                        item.title,
                                      )!,
                                      size: cardWidth,
                                      radius: radius,
                                    )
                                  : !video &&
                                        ChartArtworkTile.isChartTitle(
                                          item.title,
                                        )
                                  ? ChartArtworkTile(
                                      title: item.title,
                                      size: cardWidth,
                                      radius: radius,
                                    )
                                  : ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        radius,
                                      ),
                                      child: ZenCachedArtwork(
                                        url: item.artworkUrl,
                                        targetSize: video ? 720 : 400,
                                        width: double.infinity,
                                        height: double.infinity,
                                        fit: BoxFit.cover,
                                        fadeInDuration: const Duration(
                                          milliseconds: 160,
                                        ),
                                      ),
                                    ),
                            ),
                            SizedBox(height: rootPageUnit(ctx, 5)),
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'SF Pro',
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                letterSpacing: -0.23,
                                height: 1.25,
                              ),
                            ),
                            if (sub.isNotEmpty)
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  color: Color(0xFF8E8E93),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: -0.23,
                                  height: 1.25,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  void _handleItemTap(
    AppleEditorialItem item,
    List<AppleEditorialItem> shelfItems,
  ) {
    HapticFeedback.selectionClick();
    final player = context.read<PlayerState>();
    switch (item.kind) {
      case AppleEditorialKind.playlist:
        Navigator.push(
          context,
          ZenPageRoute(builder: (_) => EditorialPlaylistScreen(playlist: item)),
        );
        return;
      case AppleEditorialKind.album:
        MediaRouter.openRelease(
          context,
          albumTitle: item.title,
          artistName: item.subtitle,
          coverUrl: item.artworkUrl,
          isSingle: item.title.toLowerCase().contains('- single'),
          useShellTab: true,
        );
        return;
      case AppleEditorialKind.hero:
        if (item.appleUrl.contains('/playlist/')) {
          Navigator.push(
            context,
            ZenPageRoute(
              builder: (_) => EditorialPlaylistScreen(playlist: item),
            ),
          );
        } else if (item.appleUrl.contains('/album/') &&
            !item.appleUrl.contains('?i=')) {
          MediaRouter.openRelease(
            context,
            albumTitle: item.title,
            artistName: item.subtitle,
            coverUrl: item.artworkUrl,
            isSingle: item.title.toLowerCase().contains('- single'),
            useShellTab: true,
          );
        } else {
          unawaited(player.playTrack(item.toTrack()));
        }
        return;
      case AppleEditorialKind.radio:
        unawaited(player.playTrack(item.toTrack()));
        return;
      case AppleEditorialKind.exploreLink:
        if (item.appleUrl.contains('/playlist/')) {
          Navigator.push(
            context,
            ZenPageRoute(
              builder: (_) => EditorialPlaylistScreen(playlist: item),
            ),
          );
        } else {
          final fallbackChart = AppleEditorialService.defaultChartPlaylists(
            CountryService.instance.currentCode,
          ).first;
          Navigator.push(
            context,
            ZenPageRoute(
              builder: (_) => EditorialPlaylistScreen(playlist: fallbackChart),
            ),
          );
        }
        return;
      case AppleEditorialKind.song:
      case AppleEditorialKind.musicVideo:
        final playable = shelfItems
            .where(
              (e) =>
                  e.kind == AppleEditorialKind.song ||
                  e.kind == AppleEditorialKind.musicVideo,
            )
            .map((e) => e.toTrack())
            .toList();
        final idx = playable.indexWhere(
          (t) => t.id == 'chart-apple-${item.id}',
        );
        if (playable.isNotEmpty && idx >= 0) {
          unawaited(player.setQueue(playable, startIndex: idx));
        } else {
          unawaited(player.playTrack(item.toTrack()));
        }
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final country = CountryService.instance.currentCode;
    final sections = (_page?.sections ?? const <AppleEditorialSection>[])
        .where((s) => !_isExcludedSection(s))
        .toList();
    final heroSections = sections.where((s) => s.isHero).toList();
    final allRegular = sections.where((s) => !s.isHero).toList();
    final exploreIdx = allRegular.indexWhere(
      (s) => s.sectionKind == AppleEditorialSectionKind.exploreLinks,
    );
    // Stop rendering after "More to Explore".
    final regularSections = exploreIdx >= 0
        ? allRegular.sublist(0, exploreIdx + 1)
        : allRegular;
    final defaultCharts = AppleEditorialService.defaultChartPlaylists(country);
    final hasChartsSection = regularSections.any(
      (s) =>
          s.title.toLowerCase().contains('top 100') ||
          s.title.toLowerCase().contains('chart'),
    );
    final gutter = AlbumPlaylistCards.classic(context)
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    final headerHeight = rootPageUnit(context, 32);
    final headerTop = brandedRootHeaderTop(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          RefreshIndicator(
            color: AppColors.accent,
            backgroundColor: AppColors.surface2,
            onRefresh: () => _load(forceRefresh: true),
            child: CustomScrollView(
              controller: _scrollCtrl,
              // ignore: deprecated_member_use
              cacheExtent: 0,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height:
                        headerTop + headerHeight + rootPageUnit(context, 10),
                  ),
                ),
                if (_loading && sections.isEmpty && _fallbackReleases.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  )
                else
                  Builder(
                    builder: (_) {
                      final totalCount = heroSections.length +
                          (!hasChartsSection && defaultCharts.isNotEmpty ? 1 : 0) +
                          regularSections.length +
                          (sections.isEmpty && _fallbackReleases.isNotEmpty ? 1 : 0);
                      return SliverList.builder(
                        addAutomaticKeepAlives: false,
                        itemCount: totalCount,
                        itemBuilder: (rowContext, index) {
                          var cursor = index;
                          if (cursor < heroSections.length) {
                            final hero = heroSections[cursor];
                            return KeyedSubtree(
                              key: PageStorageKey('new-hero-$cursor-${hero.id}'),
                              child: ViewportLazy(
                                height: 280,
                                placeholderColor: Colors.transparent,
                                builder: (_) => _EditorialHeroShelf(
                                  items: hero.items,
                                  gutter: gutter,
                                  onTap: (item) => _handleItemTap(item, hero.items),
                                ),
                              ),
                            );
                          }
                          cursor -= heroSections.length;

                          if (!hasChartsSection && defaultCharts.isNotEmpty) {
                            if (cursor == 0) {
                              return KeyedSubtree(
                                key: const PageStorageKey('new-default-charts'),
                                child: ViewportLazy(
                                  height: 220,
                                  placeholderColor: Colors.transparent,
                                  builder: (_) => _EditorialSquareShelf(
                                    title: 'Daily Top 100 & City Charts',
                                    items: defaultCharts,
                                    onTap: (item) =>
                                        _handleItemTap(item, defaultCharts),
                                    onMore: () => _openSectionPage(
                                      AppleEditorialSection(
                                        id: 'default-charts',
                                        title: 'Daily Top 100 & City Charts',
                                        items: defaultCharts,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }
                            cursor -= 1;
                          }

                          if (cursor < regularSections.length) {
                            final section = regularSections[cursor];
                            return KeyedSubtree(
                              key: PageStorageKey('new-section-$cursor-${section.id}'),
                              child: ViewportLazy(
                                height: 240,
                                placeholderColor: Colors.transparent,
                                onFirstVisible: section.sectionKind ==
                                        AppleEditorialSectionKind.trackGrid
                                    ? _warmWhenNear
                                    : null,
                                builder: (lazyCtx) => _buildSection(section, lazyCtx),
                              ),
                            );
                          }

                          return KeyedSubtree(
                            key: const PageStorageKey('new-fallback'),
                            child: ViewportLazy(
                              height: 220,
                              placeholderColor: Colors.transparent,
                              builder: (_) => _TrackFallbackShelf(
                                title: 'New Releases',
                                tracks: _fallbackReleases,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.paddingOf(context).bottom + 140,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: 'New',
              brandedRoot: true,
              showRootMenu: true,
              showBack: false,
              isDockPage: true,
              height: headerHeight,
              topPadding: headerTop,
              horizontalMargin: rootPageUnit(context, 17),
              scrollController: _scrollCtrl,
              showProfile: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(AppleEditorialSection section, BuildContext context) {
    final gutter = AlbumPlaylistCards.classic(context)
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    switch (section.sectionKind) {
      case AppleEditorialSectionKind.hero:
        return _EditorialHeroShelf(
          items: section.items,
          gutter: gutter,
          onTap: (item) => _handleItemTap(item, section.items),
        );
      case AppleEditorialSectionKind.trackGrid:
        return _EditorialTrackGrid(
          title: section.title,
          items: section.items,
          onTap: (item) => _handleItemTap(item, section.items),
          onMore: () => _openSectionPage(section),
        );
      case AppleEditorialSectionKind.radioEpisodes:
        return _EditorialRadioGrid(
          title: section.title,
          items: section.items,
          onTap: (item) => _handleItemTap(item, section.items),
          onMore: () => _openSectionPage(section),
        );
      case AppleEditorialSectionKind.videoShelf:
        return _EditorialVideoShelf(
          title: section.title,
          items: section.items,
          onTap: (item) => _handleItemTap(item, section.items),
          onMore: () => _openSectionPage(section),
        );
      case AppleEditorialSectionKind.exploreLinks:
        return _EditorialExploreLinks(
          title: section.title,
          items: section.items,
          onTap: (item) => _handleItemTap(item, section.items),
        );
      case AppleEditorialSectionKind.squareShelf:
        return _EditorialSquareShelf(
          title: section.title,
          items: section.items,
          onTap: (item) => _handleItemTap(item, section.items),
          onMore: () => _openSectionPage(section),
        );
    }
  }
}

class _SnapScrollPhysics extends ScrollPhysics {
  const _SnapScrollPhysics({required this.itemExtent, super.parent});

  final double itemExtent;

  @override
  _SnapScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapScrollPhysics(itemExtent: itemExtent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final step = itemExtent;
    final currentPage = position.pixels / step;
    final double targetPage;
    if (velocity.abs() > 350) {
      targetPage = velocity > 0
          ? currentPage.ceilToDouble()
          : currentPage.floorToDouble();
    } else {
      targetPage = currentPage.roundToDouble();
    }
    final target = (targetPage * step)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((target - position.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

class _NewSectionHeader extends StatelessWidget {
  const _NewSectionHeader({
    required this.title,
    required this.gutter,
    this.onMore,
  });

  final String title;
  final double gutter;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        rootPageUnit(context, 22),
        gutter,
        rootPageUnit(context, 10),
      ),
      child: PressableScale(
        scale: 0.985,
        onTap: onMore,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'SF Pro Display',
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.45,
                ),
              ),
            ),
            if (onMore != null) ...[
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_right,
                color: AppColors.textSecondary,
                size: rootPageUnit(context, 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditorialHeroShelf extends StatelessWidget {
  const _EditorialHeroShelf({
    required this.items,
    required this.gutter,
    required this.onTap,
  });

  final List<AppleEditorialItem> items;
  final double gutter;
  final ValueChanged<AppleEditorialItem> onTap;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cardWidth = math.min(w * 0.85, 340.0);
    final imageHeight = cardWidth * 0.58;
    final gap = rootPageUnit(context, 12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: imageHeight + rootPageUnit(context, 64),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          // ignore: deprecated_member_use
          cacheExtent: 0,
          addAutomaticKeepAlives: false,
          physics: _SnapScrollPhysics(itemExtent: cardWidth + gap),
          padding: EdgeInsets.symmetric(horizontal: gutter),
          itemCount: items.length,
          separatorBuilder: (_, _) => SizedBox(width: gap),
          itemBuilder: (context, index) {
            final item = items[index];
            return ViewportLazy(
              key: ValueKey('new-hero-item-${item.id}-$index'),
              width: cardWidth,
              height: imageHeight + rootPageUnit(context, 64),
              imageUrl: item.artworkUrl,
              borderRadius: 12,
              builder: (_) => PressableScale(
              onTap: () => onTap(item),
              child: SizedBox(
                width: cardWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.badge.isNotEmpty)
                      Text(
                        item.badge.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          color: AppColors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.23,
                        height: 1.25,
                      ),
                    ),
                    if (item.subtitle.isNotEmpty)
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          color: Color(0xFF8E8E93),
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          letterSpacing: -0.23,
                          height: 1.25,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ZenCachedArtwork(
                              url: item.artworkUrl,
                              fit: BoxFit.cover,
                              width: cardWidth,
                              height: imageHeight,
                            ),
                            if (item.description.isNotEmpty) ...[
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Colors.transparent,
                                      Color(0xC8000000),
                                    ],
                                    stops: [0.0, 0.45, 1.0],
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 12,
                                right: 12,
                                bottom: 10,
                                child: Text(
                                  item.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro',
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    height: 1.25,
                                  ),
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
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EditorialSquareShelf extends StatelessWidget {
  const _EditorialSquareShelf({
    required this.title,
    required this.items,
    required this.onTap,
    this.onMore,
  });

  final String title;
  final List<AppleEditorialItem> items;
  final ValueChanged<AppleEditorialItem> onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final classic = AlbumPlaylistCards.classic(context);
    final cardWidth = classic
        ? AlbumPlaylistCards.square(w)
        : rootPageUnit(context, 146);
    final gap = classic ? AlbumPlaylistCards.gap : rootPageUnit(context, 10);
    final gutter = classic
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    final radius = classic
        ? AlbumPlaylistCards.radius
        : rootPageUnit(context, 4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NewSectionHeader(title: title, gutter: gutter, onMore: onMore),
        SizedBox(
          height: cardWidth + 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // ignore: deprecated_member_use
            cacheExtent: 0,
            addAutomaticKeepAlives: false,
            physics: _SnapScrollPhysics(itemExtent: cardWidth + gap),
            padding: EdgeInsets.symmetric(horizontal: gutter),
            itemCount: items.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, index) {
              final item = items[index];
              final subtitle = AppleEditorialItem.normalizeCollectionSubtitle(
                item.subtitle,
                kind: item.kind,
              );
              final uhdAssetId = UhdMotionCover.assetIdForTitle(item.title);
              if (uhdAssetId != null ||
                  ChartArtworkTile.isChartTitle(item.title)) {
                return PressableScale(
                  onTap: () => onTap(item),
                  child: SizedBox(
                    width: cardWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (uhdAssetId != null)
                          UhdMotionCover(
                            assetId: uhdAssetId,
                            size: cardWidth,
                            radius: radius,
                          )
                        else
                          ChartArtworkTile(
                            title: item.title,
                            size: cardWidth,
                            radius: radius,
                          ),
                        const SizedBox(height: 6),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.23,
                            height: 1.25,
                            color: Colors.white,
                          ),
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w400,
                              letterSpacing: -0.23,
                              height: 1.25,
                              color: Color(0xFF8E8E93),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }
              return MediaCard(
                width: cardWidth,
                title: item.title,
                subtitle: subtitle,
                imageUrl: item.artworkUrl,
                borderRadius: radius,
                classicArtwork: classic,
                formatSubtitleAsArtist: false,
                onTap: () => onTap(item),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EditorialTrackGrid extends StatelessWidget {
  const _EditorialTrackGrid({
    required this.title,
    required this.items,
    required this.onTap,
    this.onMore,
  });

  final String title;
  final List<AppleEditorialItem> items;
  final ValueChanged<AppleEditorialItem> onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final classic = AlbumPlaylistCards.classic(context);
    final gutter = classic
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    final colWidth = math.max(240.0, w - gutter * 2 - 22);
    const colGap = 14.0;
    final colCount = (items.length / 4).ceil();
    final artRadius = classic ? 8.0 : 6.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NewSectionHeader(title: title, gutter: gutter, onMore: onMore),
        SizedBox(
          height: 256,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // ignore: deprecated_member_use
            cacheExtent: 0,
            addAutomaticKeepAlives: false,
            physics: _SnapScrollPhysics(itemExtent: colWidth + colGap),
            padding: EdgeInsets.symmetric(horizontal: gutter),
            itemCount: colCount,
            separatorBuilder: (_, _) => const SizedBox(width: colGap),
            itemBuilder: (context, colIndex) {
              final start = colIndex * 4;
              final end = math.min(start + 4, items.length);
              final colItems = items.sublist(start, end);
              return SizedBox(
                width: colWidth,
                child: Column(
                  children: [
                    for (var r = 0; r < colItems.length; r++) ...[
                      _TrackGridRow(
                        item: colItems[r],
                        artRadius: artRadius,
                        onTap: () => onTap(colItems[r]),
                      ),
                      if (r < colItems.length - 1)
                        Divider(
                          height: 1,
                          indent: 60,
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TrackGridRow extends StatelessWidget {
  const _TrackGridRow({
    required this.item,
    required this.artRadius,
    required this.onTap,
  });

  final AppleEditorialItem item;
  final double artRadius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(artRadius),
              child: SizedBox(
                width: 48,
                height: 48,
                child: ZenCachedArtwork(
                  url: item.artworkUrl,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.23,
                            height: 1.25,
                          ),
                        ),
                      ),
                      if (item.isExplicit) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Text(
                            'E',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (item.subtitle.isNotEmpty)
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        color: Color(0xFF8E8E93),
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        letterSpacing: -0.23,
                        height: 1.25,
                      ),
                    ),
                ],
              ),
            ),
            Builder(
              builder: (btnCtx) => IconPressRipple(
                child: IconButton(
                  style: IconButton.styleFrom(overlayColor: Colors.transparent),
                  icon: Icon(
                    CupertinoIcons.ellipsis_vertical,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: () => ZenDropdown.showTrackMenu(
                    context: btnCtx,
                    track: item.toTrack(),
                    anchor: ZenDropdown.anchorOf(btnCtx),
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

class _EditorialRadioGrid extends StatelessWidget {
  const _EditorialRadioGrid({
    required this.title,
    required this.items,
    required this.onTap,
    this.onMore,
  });

  final String title;
  final List<AppleEditorialItem> items;
  final ValueChanged<AppleEditorialItem> onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final classic = AlbumPlaylistCards.classic(context);
    final gutter = classic
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    final colWidth = math.max(250.0, w - gutter * 2 - 22);
    const colGap = 14.0;
    final colCount = (items.length / 3).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NewSectionHeader(title: title, gutter: gutter, onMore: onMore),
        SizedBox(
          height: 294,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // ignore: deprecated_member_use
            cacheExtent: 0,
            addAutomaticKeepAlives: false,
            physics: _SnapScrollPhysics(itemExtent: colWidth + colGap),
            padding: EdgeInsets.symmetric(horizontal: gutter),
            itemCount: colCount,
            separatorBuilder: (_, _) => const SizedBox(width: colGap),
            itemBuilder: (context, colIndex) {
              final start = colIndex * 3;
              final end = math.min(start + 3, items.length);
              final colItems = items.sublist(start, end);
              return SizedBox(
                width: colWidth,
                child: Column(
                  children: [
                    for (var r = 0; r < colItems.length; r++) ...[
                      _RadioEpisodeRow(
                        item: colItems[r],
                        onTap: () => onTap(colItems[r]),
                      ),
                      if (r < colItems.length - 1)
                        Divider(
                          height: 1,
                          indent: 90,
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _RadioEpisodeRow extends StatelessWidget {
  const _RadioEpisodeRow({required this.item, required this.onTap});

  final AppleEditorialItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final showName = item.badge.isNotEmpty ? item.badge : item.subtitle;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 94,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 78,
                height: 78,
                child: ZenCachedArtwork(
                  url: item.artworkUrl,
                  width: 78,
                  height: 78,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showName.isNotEmpty)
                    Text(
                      showName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        color: Color(0xFF8E8E93),
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.23,
                      height: 1.25,
                    ),
                  ),
                  if (item.description.isNotEmpty)
                    Text(
                      item.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        color: Color(0xFF8E8E93),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w400,
                        height: 1.25,
                      ),
                    ),
                ],
              ),
            ),
            Builder(
              builder: (btnCtx) => IconPressRipple(
                child: IconButton(
                  style: IconButton.styleFrom(overlayColor: Colors.transparent),
                  icon: Icon(
                    CupertinoIcons.ellipsis_vertical,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: () => ZenDropdown.showTrackMenu(
                    context: btnCtx,
                    track: item.toTrack(),
                    anchor: ZenDropdown.anchorOf(btnCtx),
                    autoFloating: true,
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

class _EditorialVideoShelf extends StatelessWidget {
  const _EditorialVideoShelf({
    required this.title,
    required this.items,
    required this.onTap,
    this.onMore,
  });

  final String title;
  final List<AppleEditorialItem> items;
  final ValueChanged<AppleEditorialItem> onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final classic = AlbumPlaylistCards.classic(context);
    final gutter = classic
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    final gap = classic ? AlbumPlaylistCards.gap : rootPageUnit(context, 10);
    final cardWidth = rootPageUnit(context, 224);
    final cardHeight = cardWidth * 9 / 16;
    final radius = classic
        ? AlbumPlaylistCards.radius
        : rootPageUnit(context, 8);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NewSectionHeader(title: title, gutter: gutter, onMore: onMore),
        SizedBox(
          height: cardHeight + rootPageUnit(context, 50),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // ignore: deprecated_member_use
            cacheExtent: 0,
            addAutomaticKeepAlives: false,
            physics: _SnapScrollPhysics(itemExtent: cardWidth + gap),
            padding: EdgeInsets.symmetric(horizontal: gutter),
            itemCount: items.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, index) {
              final item = items[index];
              return PressableScale(
                onTap: () => onTap(item),
                child: SizedBox(
                  width: cardWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: SizedBox(
                          width: cardWidth,
                          height: cardHeight,
                          child: ZenCachedArtwork(
                            url: item.artworkUrl,
                            width: cardWidth,
                            height: cardHeight,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.23,
                          height: 1.25,
                        ),
                      ),
                      if (item.subtitle.isNotEmpty)
                        Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            color: Color(0xFF8E8E93),
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                            letterSpacing: -0.23,
                            height: 1.25,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EditorialExploreLinks extends StatelessWidget {
  const _EditorialExploreLinks({
    required this.title,
    required this.items,
    required this.onTap,
  });

  final String title;
  final List<AppleEditorialItem> items;
  final ValueChanged<AppleEditorialItem> onTap;

  @override
  Widget build(BuildContext context) {
    final classic = AlbumPlaylistCards.classic(context);
    final gutter = classic
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NewSectionHeader(title: title, gutter: gutter),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                InkWell(
                  onTap: () => onTap(items[i]),
                  child: SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        items[i].title,
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.23,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.12)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TrackFallbackShelf extends StatelessWidget {
  const _TrackFallbackShelf({required this.title, required this.tracks});

  final String title;
  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final classic = AlbumPlaylistCards.classic(context);
    final cardWidth = classic
        ? AlbumPlaylistCards.square(w)
        : rootPageUnit(context, 146);
    final gap = classic ? AlbumPlaylistCards.gap : rootPageUnit(context, 10);
    final gutter = classic
        ? AlbumPlaylistCards.gutter
        : rootPageUnit(context, 17);
    final radius = classic
        ? AlbumPlaylistCards.radius
        : rootPageUnit(context, 4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _NewSectionHeader(title: title, gutter: gutter),
        SizedBox(
          height: cardWidth + rootPageUnit(context, 48),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // ignore: deprecated_member_use
            cacheExtent: 0,
            addAutomaticKeepAlives: false,
            physics: _SnapScrollPhysics(itemExtent: cardWidth + gap),
            padding: EdgeInsets.symmetric(horizontal: gutter),
            itemCount: tracks.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, index) {
              final t = tracks[index];
              return MediaCard(
                width: cardWidth,
                title: MediaNormalizer.cleanCompactTitle(t.title),
                subtitle: MediaNormalizer.formatArtists(t.artist),
                imageUrl: t.coverUrl,
                borderRadius: radius,
                classicArtwork: classic,
                onTap: () => context.read<PlayerState>().setQueue(
                  tracks,
                  startIndex: index,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
