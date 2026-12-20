import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Material, MaterialType;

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
import 'city_screen.dart';

class CountryScreen extends StatefulWidget {
  const CountryScreen({super.key, required this.country});
  final AtlasCountry country;

  @override
  State<CountryScreen> createState() => _CountryScreenState();
}

class _CountryScreenState extends State<CountryScreen> {
  late final Future<AtlasCountryCharts> _charts;
  late final Future<List<AtlasSong>> _releases;
  late final Future<List<AtlasCountryAlbum>> _albums;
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
    _charts = AtlasMusicSource.instance.getCountryCharts(
      widget.country.iso,
      countryName: widget.country.name,
    );
    _releases = AtlasMusicSource.instance.getCountryNewReleases(
      widget.country.iso,
      countryName: widget.country.name,
    );
    _albums = AtlasMusicSource.instance.getCountryAlbums(
      widget.country.iso,
      countryName: widget.country.name,
    );
  }

  void _stampCountry() {
    final cities = AtlasRepository.instance.citiesInCountry(widget.country.iso);
    if (cities.isEmpty ||
        cities.every((c) => PassportStore.instance.isStamped(c.id))) {
      PassportStore.instance.stamp(stampId(widget.country));
    }
  }

  void _playAll(List<AtlasSong> s, {bool shuffle = false}) {
    if (s.isEmpty) return;
    H.select();
    _stampCountry();
    AtlasMusicSource.instance.playAll(s, shuffle: shuffle);
  }

  @override
  Widget build(BuildContext context) {
    final country = widget.country;
    final cities = AtlasRepository.instance.citiesInCountry(country.iso);
    final cat = AtlasRepository.instance.data?.countryCatalog(country.iso);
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
          AtlasSliverNav(country.name),
          AtlasBanner(country),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AtlasCountryCode(country.iso, size: 46, fontSize: 16),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(country.continent, style: AtlasText.sub),
                            const SizedBox(height: 4),
                            AtlasBadge(
                              country.hasCharts
                                  ? 'Official Charts'
                                  : 'Localized Music · ${country.iso}',
                              icon: country.hasCharts
                                  ? CupertinoIcons.checkmark_seal_fill
                                  : CupertinoIcons.globe,
                              accent: country.hasCharts,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FutureBuilder<AtlasCountryCharts>(
                    future: _charts,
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
          if (cities.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: AtlasSectionHeader(
                'Music Cities',
                subtitle: '${cities.length} in ${country.name}',
              ),
            ),
            SliverToBoxAdapter(
              child: AtlasShelf(
                height: 192,
                count: cities.length,
                itemBuilder: (context, i) {
                  final c = cities[i];
                  return AtlasTile(
                    width: 196,
                    onTap: () => Navigator.of(
                      context,
                    ).push(ZenPageRoute(builder: (_) => CityScreen(city: c))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: AtlasArt(c, kind: ArtKind.wide, radius: 12),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.headline.copyWith(fontSize: 15),
                        ),
                        Text(
                          c.region.isNotEmpty ? c.region : c.country,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.caption,
                        ),
                        const Spacer(),
                        Text(
                          c.genres.isNotEmpty ? c.genres.first : 'Local Music',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AtlasText.caption.copyWith(
                            color: AtlasColors.accent,
                          ),
                        ),
                      ],
                    ),
                  );
                },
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
          FutureBuilder<AtlasCountryCharts>(
            future: _charts,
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
              final tracks = _era != 'all'
                  ? eraSongs
                  : (eraSongs.isNotEmpty
                        ? eraSongs
                        : (snap.data?.tracks ?? const <AtlasSong>[]));
              final artists = snap.data?.artists ?? const <AtlasChartArtist>[];
              return SliverMainAxisGroup(
                slivers: [
                  if (artists.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: AtlasSectionHeader('Top Artists'),
                    ),
                    SliverToBoxAdapter(
                      child: AtlasShelf(
                        height: 128,
                        gap: 16,
                        count: artists.length,
                        itemBuilder: (_, i) => AtlasPress(
                          scale: 0.96,
                          onTap: () => Navigator.of(context).push(
                            ZenPageRoute(
                              builder: (_) => ArtistScreen(
                                artistName: artists[i].name,
                                imageUrl: artists[i].image,
                              ),
                            ),
                          ),
                          child: AtlasArtistItem(
                            name: artists[i].name,
                            imageUrl: artists[i].image,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (tracks.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: AtlasSectionHeader(
                        country.hasCharts
                            ? 'Top Songs'
                            : 'Popular in ${country.name}',
                      ),
                    ),
                    SliverList.builder(
                      itemCount: tracks.length,
                      itemBuilder: (_, i) => AtlasSongRow(
                        song: tracks[i],
                        rank: i + 1,
                        onTap: () {
                          _stampCountry();
                          AtlasMusicSource.instance.playQueue(
                            tracks,
                            startIndex: i,
                          );
                        },
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          FutureBuilder<List<AtlasSong>>(
            future: _releases,
            builder: (context, snap) {
              final r = (snap.data ?? const <AtlasSong>[]).take(8).toList();
              if (r.isEmpty) {
                return const SliverToBoxAdapter(child: SizedBox.shrink());
              }
              return SliverMainAxisGroup(
                slivers: [
                  const SliverToBoxAdapter(
                    child: AtlasSectionHeader('New Releases'),
                  ),
                  SliverList.builder(
                    itemCount: r.length,
                    itemBuilder: (_, i) => AtlasSongRow(
                      song: r[i],
                      onTap: () {
                        _stampCountry();
                        AtlasMusicSource.instance.playQueue(r, startIndex: i);
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          FutureBuilder<List<AtlasCountryAlbum>>(
            future: _albums,
            builder: (context, snap) {
              final albums = (snap.data ?? const <AtlasCountryAlbum>[])
                  .take(12)
                  .toList();
              if (albums.isEmpty) {
                return const SliverToBoxAdapter(child: SizedBox.shrink());
              }
              return SliverMainAxisGroup(
                slivers: [
                  const SliverToBoxAdapter(
                    child: AtlasSectionHeader('Albums'),
                  ),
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
              );
            },
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: 180 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    ),
    );
  }
}
