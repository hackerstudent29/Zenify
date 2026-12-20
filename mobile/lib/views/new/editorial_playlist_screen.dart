import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../design_system/motion/zen_page_route.dart';
import '../../design_system/tokens/adaptive_palette.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/dynamic_island_header.dart'
    show DynamicIslandHeader;
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/media_card.dart';
import '../../design_system/widgets/zen_cached_artwork.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/artist_ref.dart';
import '../../services/apple_editorial_service.dart';
import '../../services/artist_service.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../details/artist_screen.dart';
import '../details/release_page_motion.dart';
import 'chart_artwork_tile.dart';

/// Full-bleed Apple Music-style chart & playlist detail screen for Top 100,
/// City Charts, and curated playlists on the New tab.
class EditorialPlaylistScreen extends StatefulWidget {
  const EditorialPlaylistScreen({super.key, required this.playlist});

  final AppleEditorialItem playlist;

  @override
  State<EditorialPlaylistScreen> createState() =>
      _EditorialPlaylistScreenState();
}

class _EditorialPlaylistScreenState extends State<EditorialPlaylistScreen> {
  final ScrollController _scroll = ScrollController();

  final Map<String, Future<String>> _avatarRequests = {};

  List<AppleEditorialItem> _tracks = const [];
  List<String> _chartArtists = const [];
  String _title = '';
  String _updatedText = '';
  String _description = '';
  String _artworkUrl = '';
  String _playlistSummary = '';
  String _heroVideoUrl = '';
  VideoPlayerController? _heroVideo;
  bool _heroVideoReady = false;
  Color _dominant = const Color(0xFF281217);
  bool _loading = true;

  bool get _isChart {
    final text = [
      _title,
      widget.playlist.title,
      widget.playlist.subtitle,
      widget.playlist.appleUrl,
    ].join(' ').toLowerCase();

    return ChartArtworkTile.isChartTitle(_title) ||
        ChartArtworkTile.isChartTitle(widget.playlist.title) ||
        RegExp(r'\btop\s+songs\s+of\s+\d{4}\b').hasMatch(text) ||
        text.contains('daily chart') ||
        text.contains('city chart') ||
        text.contains('top charts') ||
        text.contains('global songs') ||
        text.contains('top-100') ||
        text.contains('top-25');
  }

  @override
  void initState() {
    super.initState();
    _title = widget.playlist.title;
    _artworkUrl = widget.playlist.artworkUrl;
    _description = widget.playlist.description;
    unawaited(_load());
    unawaited(_extractPalette(_artworkUrl));
  }

  void _disposeHeroVideo() {
    final v = _heroVideo;
    _heroVideo = null;
    _heroVideoReady = false;
    v?.dispose();
  }

  Future<void> _startHeroVideo(String url) async {
    if (url.isEmpty || url == _heroVideoUrl || SettingsState.instance.reduceMotion) return;
    _heroVideoUrl = url;
    _disposeHeroVideo();
    try {
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(url),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await ctrl.initialize();
      if (!mounted || _heroVideoUrl != url) {
        await ctrl.dispose();
        return;
      }
      await ctrl.setVolume(0);
      await ctrl.setLooping(true);
      await ctrl.play();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _heroVideo = ctrl;
        _heroVideoReady = true;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposeHeroVideo();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _extractPalette(String url) async {
    if (url.isEmpty) return;
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(CachedNetworkImageProvider(url), width: 128),
        brightness: Brightness.dark,
      );
      final raw = scheme.primary;
      if (mounted && url == _artworkUrl) {
        final hsl = HSLColor.fromColor(raw);
        final isNeutral = hsl.saturation < 0.08;
        final toned = isNeutral
            ? const Color(0xFF141416)
            : hsl
                .withLightness(hsl.lightness.clamp(0.16, 0.20))
                .withSaturation(hsl.saturation.clamp(0.75, 1.0))
                .toColor();
        setState(() => _dominant = toned);
      }
    } catch (_) {}
  }

  String _formatPlaylistSummary(List<AppleEditorialItem> tracks) {
    final count = tracks.length;
    final label = '$count ${count == 1 ? 'song' : 'songs'}';
    if (tracks.isEmpty || tracks.any((t) => t.durationSeconds <= 0)) {
      return label;
    }
    final seconds = tracks.fold<int>(
      0,
      (sum, track) => sum + track.durationSeconds,
    );
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (hours == 0) {
      if (minutes == 0) return '$label, less than a minute';
      return '$label, $minutes ${minutes == 1 ? 'minute' : 'minutes'}';
    }
    final hourText = '$hours ${hours == 1 ? 'hour' : 'hours'}';
    if (minutes == 0) return '$label, $hourText';
    return '$label, $hourText $minutes ${minutes == 1 ? 'minute' : 'minutes'}';
  }

  Future<void> _load() async {
    final details = await AppleEditorialService.instance
        .fetchPlaylistDetails(widget.playlist.appleUrl);
    if (!mounted) return;
    final nextArt =
        details.artworkUrl.isNotEmpty ? details.artworkUrl : _artworkUrl;
    setState(() {
      if (details.title.isNotEmpty) _title = details.title;
      _updatedText = details.updatedText;
      if (details.description.isNotEmpty) _description = details.description;
      _artworkUrl = nextArt;
      _tracks = details.tracks;
      _playlistSummary = _formatPlaylistSummary(_tracks);
      _chartArtists = _collectChartArtists(details.tracks);
      _loading = false;
    });
    if (nextArt != widget.playlist.artworkUrl) {
      unawaited(_extractPalette(nextArt));
    }
    if (details.videoUrl.isNotEmpty) {
      unawaited(_startHeroVideo(details.videoUrl));
    }
  }

  void _playAll({bool shuffle = false, int startIndex = 0}) {
    if (_tracks.isEmpty) return;
    HapticFeedback.mediumImpact();
    final queue = _tracks.map((e) => e.toTrack()).toList();
    if (shuffle) queue.shuffle();
    unawaited(context.read<PlayerState>().setQueue(queue, startIndex: startIndex));
  }

  void _queueChart() {
    if (_tracks.isEmpty) return;
    HapticFeedback.selectionClick();
    context.read<PlayerState>().playLastBatch(
      _tracks.map((e) => e.toTrack()).toList(),
    );
  }


  void _chartMenu(Offset? anchor) {
    ZenDropdown.show<void>(
      context: context,
      anchor: anchor,
      items: [
        ZenDropdownItem(
          title: 'Play',
          icon: CupertinoIcons.play_fill,
          onTap: () => _playAll(),
        ),
        ZenDropdownItem(
          title: 'Shuffle',
          icon: CupertinoIcons.shuffle,
          onTap: () => _playAll(shuffle: true),
        ),
        ZenDropdownItem(
          title: 'Add to Queue',
          icon: CupertinoIcons.text_badge_plus,
          onTap: _queueChart,
        ),
      ],
    );
  }

  List<String> _collectChartArtists(List<AppleEditorialItem> tracks) {
    final seen = <String>{};
    final names = <String>[];

    for (final item in tracks) {
      final refs = ArtistRef.splitFromName(item.subtitle);
      for (final artist in refs) {
        final name = artist.name.trim();
        final lower = name.toLowerCase();
        if (name.isEmpty ||
            lower == 'unknown artist' ||
            lower == 'various artists' ||
            lower == 'zenify music' ||
            lower.startsWith('zenify music ') ||
            lower == 'apple music' ||
            lower.startsWith('apple music ')) {
          continue;
        }
        if (seen.add(lower)) {
          names.add(name);
        }
      }
    }
    return names;
  }

  Future<String> _chartAvatar(String name) {
    final key = name.trim().toLowerCase();
    final cached = ArtistService.getCachedAvatar(name);
    if (cached != null && cached.isNotEmpty) {
      return _avatarRequests.putIfAbsent(key, () => Future.value(cached));
    }
    return _avatarRequests.putIfAbsent(
      key,
      () => ArtistService.resolveArtistAvatar(name).catchError((_) => ''),
    );
  }

  void _openChartArtist(BuildContext ctx, String name, String avatar) {
    Navigator.push(
      ctx,
      ZenPageRoute(
        builder: (_) => ArtistScreen(
          artistName: name,
          imageUrl: avatar.isNotEmpty ? avatar : null,
        ),
      ),
    );
  }

  Widget _buildChartArtists() {
    if (_chartArtists.isEmpty) {
      return const SizedBox.shrink();
    }

    final width = MediaQuery.sizeOf(context).width;
    final size = (width * .26).clamp(88.0, 132.0).toDouble();
    const gap = 12.0;
    final extent = size + gap;
    final textRoom = MediaQuery.textScalerOf(context).scale(15) * 1.25 * 3;

    return ColoredBox(
      color: Color.lerp(_dominant, Colors.black, .10)!,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 16),
        child: Column(
          children: [
            ArtistSectionHeader(
              'Featured Artists',
          onSeeAll: _openAllChartArtists,
        ),
        SizedBox(
          height: size + textRoom + releaseUnit(context, 18),
          child: ListView.builder(
      // ignore: deprecated_member_use
      cacheExtent: 140,
            key: const PageStorageKey('chart-artists'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(
              left: 20,
              right: 8,
            ),
            physics: ReleaseSnapPhysics(
              parent: const BouncingScrollPhysics(),
              itemExtent: extent,
            ),
            itemExtent: extent,
            itemCount: _chartArtists.length,
            addAutomaticKeepAlives: false,
            itemBuilder: (ctx, i) {
              final name = _chartArtists[i];
              return Padding(
                padding: EdgeInsets.only(right: gap),
                child: FutureBuilder<String>(
                  future: _chartAvatar(name),
                  initialData: ArtistService.getCachedAvatar(name),
                  builder: (ctx, snapshot) {
                    final avatar = snapshot.data ?? '';
                    return MediaCard(
                      title: name,
                      imageUrl: avatar,
                      width: size,
                      isCircular: true,
                      twoLineTitle: false,
                      classicArtwork: true,
                      onTap: () => _openChartArtist(ctx, name, avatar),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
        ),
      ),
    );
  }

  void _openAllChartArtists() {
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (ctx) => ArtistSectionPage(
          title: 'Featured Artists',
          slivers: [
            SliverList.builder(
              itemCount: _chartArtists.length,
              itemBuilder: (ctx, i) {
                final name = _chartArtists[i];
                return FutureBuilder<String>(
                  future: _chartAvatar(name),
                  initialData: ArtistService.getCachedAvatar(name),
                  builder: (ctx, snapshot) {
                    final avatar = snapshot.data ?? '';
                    return Column(
                      children: [
                        InkWell(
                          onTap: () => _openChartArtist(ctx, name, avatar),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 17,
                              vertical: 8,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                ClipOval(
                                  child: ZenCachedArtwork(
                                    url: avatar,
                                    width: 56,
                                    height: 56,
                                    targetSize: 256,
                                    isArtistAvatar: true,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'SF Pro',
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: -0.25,
                                    ),
                                  ),
                                ),
                                const Icon(
                                  CupertinoIcons.chevron_forward,
                                  color: Colors.white38,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (i < _chartArtists.length - 1)
                          const Divider(
                            height: 1,
                            thickness: 0.5,
                            indent: 87,
                            endIndent: 17,
                            color: Color(0x1FFFFFFF),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChartHero(double art) {
    final width = MediaQuery.sizeOf(context).width;
    const artTop = 0.0;
    final mediaH = math.max(1.0, art);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: art,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: artTop,
                left: 0,
                right: 0,
                height: mediaH,
                child: RepaintBoundary(
                  child: ClipRect(
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: width,
                        height: mediaH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_artworkUrl.isNotEmpty)

                            ZenCachedArtwork(

                              url: _artworkUrl.replaceAllMapped(

                                RegExp(r'\d{2,4}x\d{2,4}(bb|cc)?'),

                                (m) => '1200x1200${m.group(1) ?? 'bb'}',

                              ),

                              width: width,

                              height: art,

                              targetSize: 1200,

                              fit: BoxFit.cover,

                            )

                          else if (_isChart)

                            ChartArtworkTile(

                              title: _title,

                              size: width,

                              radius: 0,

                            )

                          else

                            ColoredBox(color: _dominant),

                          if (_heroVideoReady && _heroVideo != null)

                            AnimatedOpacity(

                              opacity: 1,

                              duration: const Duration(milliseconds: 450),

                              child: FittedBox(

                                fit: BoxFit.cover,

                                clipBehavior: Clip.hardEdge,

                                child: SizedBox(

                                  width: _heroVideo!.value.size.width,

                                  height: _heroVideo!.value.size.height,

                                  child: VideoPlayer(_heroVideo!),

                                ),

                              ),

                            ),

                        ],

                      ),

                    ),

                  ),

                ),

              ),
              ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: .10),
                        Colors.transparent,
                        _dominant.withValues(alpha: .04),
                        _dominant.withValues(alpha: .32),
                        _dominant.withValues(alpha: .76),
                        _dominant,
                      ],
                      stops: const [0, .30, .64, .79, .92, 1],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            children: [
              Text(
                _title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'SF Pro Display',
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                  letterSpacing: -0.35,
                  height: 1.2,
                ),
              ),
              const Text(
                'Zenify Music',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'SF Pro Display',
                  fontSize: 20,
                  fontWeight: FontWeight.w400,
                  color: Colors.white,
                  letterSpacing: -0.25,
                  height: 1.2,
                ),
              ),
              if (_updatedText.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  _updatedText,
                  style: TextStyle(
                    fontFamily: 'SF Pro',
                    fontSize: releaseUnit(context, 11.5),
                    color: Colors.white60,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              ReleaseHeroActionRow(
                accentColor: _dominant,
                enabled: _tracks.isNotEmpty,
                onShuffle: () => _playAll(shuffle: true),
                onPlay: () => _playAll(),
                onAdd: _queueChart,
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final heroHeight = math.max(width * 0.96, topPad + 240.0);
    final chartArt = heroHeight;
    final pal = AdaptivePalette.fromBackground(_dominant);

    return Scaffold(
      backgroundColor: _dominant,
      body: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: _dominant)),
          CustomScrollView(
            // ignore: deprecated_member_use
            cacheExtent: 280,
            controller: _scroll,
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _buildChartHero(chartArt)),
              if (_description.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 22),
                    child: Text(
                      _description,
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        color: pal.secondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        height: 1.2,
                        letterSpacing: -.15,
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    _description.isEmpty ? 20 : 0,
                    16,
                    6,
                  ),
                  child: Divider(
                    height: 1,
                    thickness: 1 / MediaQuery.devicePixelRatioOf(context),
                    color: pal.divider.withValues(alpha: .18),
                  ),
                ),
              ),
              if (_loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppColors.accent,
                    ),
                  ),
                )
              else if (_tracks.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      'No tracks available for this chart right now.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = _tracks[index];
                      return Column(
                        children: [
                          InkWell(
                            onTap: () => _playAll(startIndex: index),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: 16,
                                right: 2,
                                top: 3.5,
                                bottom: 3.5,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    foregroundDecoration: BoxDecoration(
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: .12),
                                        width: .5,
                                      ),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(5),
                                      child: ZenCachedArtwork(
                                        url: item.artworkUrl,
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 34,
                                    height: 42,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            '${index + 1}',
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            style: const TextStyle(
                                              fontFamily: 'SF Pro',
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                              height: 1.2,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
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
                                                  fontSize: 17,
                                                  fontWeight: FontWeight.w400,
                                                  letterSpacing: -.28,
                                                  height: 1.18,
                                                ),
                                              ),
                                            ),
                                            if (item.isExplicit) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: pal.secondary
                                                      .withValues(alpha: 0.92),
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                ),
                                                child: Text(
                                                  'E',
                                                  style: TextStyle(
                                                    color: _dominant,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (item.subtitle.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            item.subtitle.replaceAll(', ', ' & '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'SF Pro',
                                              color: pal.secondary,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w400,
                                              letterSpacing: -0.15,
                                              height: 1.2,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Builder(
                                    builder: (btnCtx) => AdaptiveMoreDots(
                                      color: pal.secondary,
                                      dotSize: 3.2,
                                      dotSpacing: 2.5,
                                      onTap: () => ZenDropdown.showTrackMenu(
                                        context: btnCtx,
                                        track: item.toTrack(),
                                        anchor: ZenDropdown.anchorOf(btnCtx),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(
                            height: 1,
                            thickness: 1 / MediaQuery.devicePixelRatioOf(context),
                            indent: index == _tracks.length - 1 ? 16 : 76,
                            endIndent: 16,
                            color: pal.divider.withValues(alpha: .16),
                          ),
                        ],
                      );
                    },
                    childCount: _tracks.length,
                    addAutomaticKeepAlives: false,
                    addRepaintBoundaries: true,
                  ),
                ),
              if (!_loading && _tracks.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 22, 16, 32),
                    child: Text(
                      _playlistSummary,
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        color: pal.secondary,
                      ),
                    ),
                  ),
                ),
                if (_chartArtists.isNotEmpty)
                  SliverToBoxAdapter(
                    child: ColoredBox(
                      color: Color.lerp(_dominant, Colors.black, .10)!,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildChartArtists(),
                          SizedBox(
                            height: MediaQuery.paddingOf(context).bottom + 170,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 170,
                    ),
                  ),
              ],
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: _title,
              subtitle: _isChart ? 'Zenify Music' : '',
              showBack: true,
              showProfile: false,
              scrollController: _scroll,
              revealOffset: (_isChart ? chartArt : heroHeight) -
                  releaseUnit(context, 44),
              height: 38,
              horizontalMargin: 10,
              topPadding: topPad + 6,
              backIcon: Icons.arrow_back_rounded,
              backIconSize: 18,
              scrollBackdropTint: _dominant,
              onBack: () => Navigator.maybePop(context),
              trailingWidth: 44,
              trailing: MediaHeaderActions(
                scroll: _scroll,
                revealOffset: (_isChart ? chartArt : heroHeight) -
                    releaseUnit(context, 44),
                diameter: 38,
                gap: 12,
                glyphSize: 18,
                verticalMenu: true,
                onMoreAt: _chartMenu,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
