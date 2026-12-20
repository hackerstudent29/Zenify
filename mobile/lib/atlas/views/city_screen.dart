import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../design_system/motion/zen_page_route.dart';
import '../../design_system/widgets/zen_cached_artwork.dart';
import '../../views/details/album_screen.dart';
import '../../views/details/artist_screen.dart';
import '../core/atlas_tokens.dart';
import '../widgets/atlas_art.dart';
import '../widgets/atlas_press.dart';
import '../core/haptics.dart';
import '../data/atlas_music_source.dart';
import '../data/atlas_repository.dart';
import '../models/atlas_models.dart';
import '../services/passport_store.dart';
import '../widgets/atlas_components.dart';

class CityScreen extends StatefulWidget {
  const CityScreen({super.key, required this.city});
  final AtlasCity city;

  @override
  State<CityScreen> createState() => _CityScreenState();
}

class _CityScreenState extends State<CityScreen> {
  late final Future<AtlasCityPlaylist> _playlist;
  String _era = 'all';

  static const _eras = [
    ('all', 'All'),
    ('current', 'Current'),
    ('2000s', '2000s'),
    ('90s', '90s'),
    ('80s', '80s'),
  ];

  @override
  void initState() {
    super.initState();
    _playlist = AtlasMusicSource.instance.getCityPlaylist(widget.city);
  }

  void _stampCity() {
    PassportStore.instance.stampCity(widget.city);
  }

  void _playAll(List<AtlasSong> s, {bool shuffle = false}) {
    if (s.isEmpty) return;
    H.select();
    _stampCity();
    AtlasMusicSource.instance.playAll(s, shuffle: shuffle);
  }

  @override
  Widget build(BuildContext context) {
    final city = widget.city;
    final cat = AtlasRepository.instance.data?.cityCatalog(city.id);
    final artists = (cat != null && cat.artists.isNotEmpty)
        ? cat.artists
        : city.artists;
    final albums = cat?.albums ?? const <AtlasCountryAlbum>[];
    final eraSongs = cat?.eras[_era] ?? const <AtlasSong>[];
    return CupertinoPageScaffold(
      backgroundColor: AtlasColors.bg,
      child: Material(
        type: MaterialType.transparency,
        child: CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: 0,
        physics: const BouncingScrollPhysics(),
        slivers: [
          AtlasSliverNav(city.name),
          AtlasBanner(city),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AtlasCountryCode(city.iso, size: 46, fontSize: 16),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              city.country,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AtlasText.sub,
                            ),
                            if (city.region.isNotEmpty)
                              Text(
                                city.region,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AtlasText.footnote,
                              ),
                          ],
                        ),
                      ),
                      AnimatedBuilder(
                        animation: PassportStore.instance,
                        builder: (_, _) =>
                            PassportStore.instance.isStamped(city.id)
                            ? const AtlasBadge(
                                'Stamped',
                                icon: CupertinoIcons.checkmark_seal_fill,
                                accent: true,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FutureBuilder<AtlasCityPlaylist>(
                    future: _playlist,
                    builder: (_, snap) {
                      final t = _era != 'all'
                          ? eraSongs
                          : (eraSongs.isNotEmpty
                                ? eraSongs
                                : (snap.data?.tracks ?? const <AtlasSong>[]));
                      return AtlasPlayRow(
                        enabled: t.isNotEmpty,
                        onPlay: () => _playAll(t),
                        onShuffle: () => _playAll(t, shuffle: true),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          if (artists.isNotEmpty) ...[
            const SliverToBoxAdapter(
              child: AtlasSectionHeader('Featured Artists'),
            ),
            SliverToBoxAdapter(
              child: AtlasShelf(
                height: 124,
                gap: 16,
                count: artists.length,
                itemBuilder: (_, i) => AtlasPress(
                  scale: 0.96,
                  onTap: () => Navigator.of(context).push(
                    ZenPageRoute(
                      builder: (_) => ArtistScreen(artistName: artists[i]),
                    ),
                  ),
                  child: AtlasArtistItem(name: artists[i]),
                ),
              ),
            ),
          ],
          if (cat != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
                child: CupertinoSlidingSegmentedControl<String>(
                  groupValue: _era,
                  backgroundColor: const Color(0x1FFFFFFF),
                  thumbColor: const Color(0x3DFFFFFF),
                  onValueChanged: (v) {
                    if (v != null) {
                      H.select();
                      setState(() => _era = v);
                    }
                  },
                  children: {
                    for (final (id, label) in _eras)
                      id: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          label == 'Current' ? 'Now' : label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 13,
                            fontWeight: _era == id
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _era == id
                                ? CupertinoColors.white
                                : AtlasColors.textSecondary,
                          ),
                        ),
                      ),
                  },
                ),
              ),
            ),
          FutureBuilder<AtlasCityPlaylist>(
            future: _playlist,
            builder: (context, snap) {
              if (_era == 'all' &&
                  eraSongs.isEmpty &&
                  snap.connectionState != ConnectionState.done) {
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(child: CupertinoActivityIndicator()),
                  ),
                );
              }
              final songs = _era != 'all'
                  ? eraSongs
                  : (eraSongs.isNotEmpty
                        ? eraSongs
                        : (snap.data?.tracks ?? const <AtlasSong>[]));
              if (songs.isEmpty) {
                if (_era != 'all') {
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 20,
                      ),
                      child: Text(
                        'No $_era songs cataloged for ${city.name} yet.',
                        style: AtlasText.sub,
                      ),
                    ),
                  );
                }
                return const SliverToBoxAdapter(child: SizedBox.shrink());
              }
              final title = _era == 'all'
                  ? (snap.data?.playlistTitle ?? '${city.name} Mix')
                  : '${city.name} · ${_eras.firstWhere((e) => e.$1 == _era).$2}';
              return SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(child: AtlasSectionHeader(title)),
                  SliverList.builder(
                    itemCount: songs.length,
                    itemBuilder: (_, i) => AtlasSongRow(
                      song: songs[i],
                      rank: i + 1,
                      onTap: () {
                        _stampCity();
                        AtlasMusicSource.instance.playQueue(
                          songs,
                          startIndex: i,
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          if (albums.isNotEmpty) ...[
            const SliverToBoxAdapter(child: AtlasSectionHeader('Albums')),
            SliverToBoxAdapter(
              child: AtlasShelf(
                height: 218,
                count: albums.length,
                itemBuilder: (context, i) {
                  final alb = albums[i];
                  final rel = alb.releaseDate ?? alb.year ?? '';
                  return AtlasTile(
                    width: 148,
                    onTap: () => Navigator.of(context).push(
                      ZenPageRoute(
                        builder: (_) => AlbumScreen(
                          albumTitle: alb.title,
                          artistName: alb.artist,
                          coverUrl: alb.coverUrl,
                          browseId: alb.browseId,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 128,
                            height: 128,
                            child: ZenCachedArtwork(
                              url: alb.coverUrl,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          alb.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.headline.copyWith(fontSize: 13),
                        ),
                        Text(
                          alb.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.caption,
                        ),
                        if (rel.isNotEmpty)
                          Text(
                            rel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AtlasText.caption.copyWith(
                              fontSize: 10,
                              color: AtlasColors.textTertiary,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
          if (city.genres.isNotEmpty) ...[
            const SliverToBoxAdapter(
              child: AtlasSectionHeader('Musical Identity'),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in city.genres)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AtlasColors.surfaceHigh,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          g,
                          style: AtlasText.sub.copyWith(
                            fontSize: 14,
                            color: AtlasColors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: SizedBox(height: 180 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
        ),
      ),
    );
  }
}
