import 'package:flutter/foundation.dart';

import '../atlas/atlas.dart';
import '../models/track.dart';
import 'artist_service.dart';
import 'innertube_service.dart';
import 'player_state.dart';

class ZenifyAtlasSource implements AtlasMusicSource {
  ZenifyAtlasSource(this.player) {
    _now.value = player.currentTrack?.id;
    player.addListener(_syncNowPlaying);
  }

  final PlayerState player;
  final ValueNotifier<String?> _now = ValueNotifier<String?>(null);

  final Map<String, AtlasCountryCharts> _chartsCache = {};
  final Map<String, List<AtlasSong>> _newReleasesCache = {};
  final Map<String, List<AtlasCountryAlbum>> _albumsCache = {};
  final Map<String, AtlasCityPlaylist> _cityPlaylistsCache = {};

  void _syncNowPlaying() {
    _now.value = player.currentTrack?.id;
  }

  @override
  ValueListenable<String?> get nowPlayingId => _now;

  @override
  Future<List<AtlasSong>> topSongs(String artist, {int limit = 3}) async {
    try {
      final results = await InnerTubeService.instance.search(artist);
      return [
        for (final t in results.take(limit))
          AtlasSong(
            id: t.id,
            title: t.title,
            artist: t.artist,
            thumbnail: t.coverUrl.isNotEmpty ? t.coverUrl : null,
            album: t.album,
            durationSeconds: t.durationSeconds,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<String?> artistImage(String artist) async {
    try {
      final apple = await ArtistService.instance.resolveArtistImage(artist);
      if (apple != null && apple.isNotEmpty) {
        return apple;
      }
      final searchRes = await InnerTubeService.instance.searchArtists(artist);
      if (searchRes.isNotEmpty && searchRes.first.image.isNotEmpty) {
        return searchRes.first.image;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<AtlasCountryCharts> getCountryCharts(
    String countryIso, {
    String? countryName,
  }) async {
    final code = countryIso.toUpperCase();
    if (_chartsCache.containsKey(code)) {
      return _chartsCache[code]!;
    }
    final localCat = AtlasRepository.instance.data?.countryCatalog(code);
    if (localCat != null &&
        (localCat.eras['all']?.isNotEmpty == true ||
            localCat.artists.isNotEmpty)) {
      final res = AtlasCountryCharts(
        tracks: localCat.eras['all'] ?? const [],
        artists: [
          for (final name in localCat.artists)
            AtlasChartArtist(name: name, subs: '', image: ''),
        ],
      );
      _chartsCache[code] = res;
      return res;
    }
    var atlasTracks = <AtlasSong>[];
    var chartArtists = <AtlasChartArtist>[];
    try {
      final result = await InnerTubeService.instance
          .getCharts(countryCode: code)
          .timeout(const Duration(seconds: 6));
      atlasTracks = [
        for (final t in result.tracks)
          AtlasSong(
            id: t.id,
            title: t.title,
            artist: t.artist,
            thumbnail: t.coverUrl.isNotEmpty ? t.coverUrl : null,
            album: t.album,
            durationSeconds: t.durationSeconds,
          ),
      ];
      chartArtists = [
        for (final a in result.artists)
          AtlasChartArtist(name: a.name, subs: a.subs, image: a.image),
      ];
    } catch (_) {}

    final label = (countryName != null && countryName.trim().isNotEmpty)
        ? countryName.trim()
        : code;
    if (atlasTracks.isEmpty || chartArtists.isEmpty) {
      await Future.wait([
        if (atlasTracks.isEmpty)
          InnerTubeService.instance
              .search('$label top hits songs')
              .timeout(const Duration(seconds: 6))
              .then((fallback) {
                atlasTracks = [
                  for (final t in fallback.take(15))
                    AtlasSong(
                      id: t.id,
                      title: t.title,
                      artist: t.artist,
                      thumbnail: t.coverUrl.isNotEmpty ? t.coverUrl : null,
                      album: t.album,
                      durationSeconds: t.durationSeconds,
                    ),
                ];
              })
              .catchError((_) {}),
        if (chartArtists.isEmpty)
          InnerTubeService.instance
              .searchArtists('$label music')
              .timeout(const Duration(seconds: 6))
              .then((fallbackArtists) {
                chartArtists = [
                  for (final a in fallbackArtists.take(10))
                    AtlasChartArtist(name: a.name, subs: '', image: a.image),
                ];
              })
              .catchError((_) {}),
      ]);
    }

    final res = AtlasCountryCharts(tracks: atlasTracks, artists: chartArtists);
    if (atlasTracks.isNotEmpty || chartArtists.isNotEmpty) {
      _chartsCache[code] = res;
    }
    return res;
  }

  @override
  Future<List<AtlasSong>> getCountryNewReleases(
    String countryIso, {
    String? countryName,
  }) async {
    final code = countryIso.toUpperCase();
    if (_newReleasesCache.containsKey(code)) {
      return _newReleasesCache[code]!;
    }
    var atlasSongs = <AtlasSong>[];
    try {
      final result = await InnerTubeService.instance.getNewReleases(
        countryCode: code,
      );
      atlasSongs = [
        for (final t in result)
          AtlasSong(
            id: t.id,
            title: t.title,
            artist: t.artist,
            thumbnail: t.coverUrl.isNotEmpty ? t.coverUrl : null,
            album: t.album,
            durationSeconds: t.durationSeconds,
          ),
      ];
    } catch (_) {}

    if (atlasSongs.isEmpty) {
      try {
        final label = (countryName != null && countryName.trim().isNotEmpty)
            ? countryName.trim()
            : code;
        final fallback = await InnerTubeService.instance.search(
          '$label new music releases',
        );
        atlasSongs = [
          for (final t in fallback.take(12))
            AtlasSong(
              id: t.id,
              title: t.title,
              artist: t.artist,
              thumbnail: t.coverUrl.isNotEmpty ? t.coverUrl : null,
              album: t.album,
              durationSeconds: t.durationSeconds,
            ),
        ];
      } catch (_) {}
    }
    if (atlasSongs.isNotEmpty) {
      _newReleasesCache[code] = atlasSongs;
    }
    return atlasSongs;
  }

  @override
  Future<List<AtlasCountryAlbum>> getCountryAlbums(
    String countryIso, {
    String? countryName,
  }) async {
    final code = countryIso.toUpperCase();
    if (_albumsCache.containsKey(code)) {
      return _albumsCache[code]!;
    }
    final localCat = AtlasRepository.instance.data?.countryCatalog(code);
    if (localCat != null && localCat.albums.isNotEmpty) {
      _albumsCache[code] = localCat.albums;
      return localCat.albums;
    }
    final label = (countryName != null && countryName.trim().isNotEmpty)
        ? countryName.trim()
        : code;
    try {
      final raw = await InnerTubeService.instance.searchAlbumsNative(
        '$label top albums',
      );
      final albums = <AtlasCountryAlbum>[
        for (final a in raw.take(16))
          AtlasCountryAlbum(
            title: (a['title'] ?? 'Album').toString(),
            artist: (a['artist'] ?? label).toString(),
            coverUrl: (a['coverUrl'] ?? a['thumbnail'] ?? '').toString(),
            browseId: (a['browseId'] ?? a['id'])?.toString(),
            year: a['year']?.toString(),
          ),
      ];
      if (albums.isNotEmpty) {
        _albumsCache[code] = albums;
      }
      return albums;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<AtlasCityPlaylist> getCityPlaylist(AtlasCity city) async {
    if (_cityPlaylistsCache.containsKey(city.id)) {
      return _cityPlaylistsCache[city.id]!;
    }
    final localCat = AtlasRepository.instance.data?.cityCatalog(city.id);
    final localSongs = localCat?.eras['all'] ?? const <AtlasSong>[];
    if (localSongs.isNotEmpty) {
      final res = AtlasCityPlaylist(
        tracks: localSongs,
        playlistTitle: '${city.name} Essentials',
        isVerified: true,
      );
      _cityPlaylistsCache[city.id] = res;
      return res;
    }

    // 1. Try to search for official playlist
    final query = city.playlistQuery ?? 'Top 25: ${city.name}';
    try {
      final playlists = await InnerTubeService.instance.searchPlaylistsNative(
        query,
      );
      for (final p in playlists) {
        final title = (p['title'] as String?) ?? '';
        final id = (p['id'] as String?) ?? '';
        final isMatch =
            title.toLowerCase().contains(city.name.toLowerCase()) ||
            (title.toLowerCase().contains('top 25') &&
                title.toLowerCase().contains(city.name.toLowerCase()));
        if (isMatch && id.isNotEmpty) {
          final res = await InnerTubeService.instance.getPlaylist(id);
          if (res != null && res.tracks.isNotEmpty) {
            final verified = AtlasCityPlaylist(
              tracks: [
                for (final t in res.tracks)
                  AtlasSong(
                    id: t.id,
                    title: t.title,
                    artist: t.artist,
                    thumbnail: t.coverUrl.isNotEmpty ? t.coverUrl : null,
                    album: t.album,
                    durationSeconds: t.durationSeconds,
                  ),
              ],
              playlistTitle: res.title.isNotEmpty ? res.title : query,
              isVerified: true,
            );
            _cityPlaylistsCache[city.id] = verified;
            return verified;
          }
        }
      }
    } catch (_) {}

    // 2. Honest Fallback: Build curated local city mix from city's verified artists
    try {
      final mix = await AtlasContent.instance.cityMix(city);
      final fallback = AtlasCityPlaylist(
        tracks: mix,
        playlistTitle: '${city.name} Sound Mix',
        isVerified: false,
      );
      if (mix.isNotEmpty) {
        _cityPlaylistsCache[city.id] = fallback;
      }
      return fallback;
    } catch (_) {
      return AtlasCityPlaylist(
        tracks: const <AtlasSong>[],
        playlistTitle: '${city.name} Music',
        isVerified: false,
      );
    }
  }

  @override
  Future<void> playQueue(List<AtlasSong> songs, {int startIndex = 0}) async {
    if (songs.isEmpty) return;
    final tracks = [
      for (final s in songs)
        Track(
          id: s.id,
          title: s.title,
          artist: s.artist,
          album: s.album,
          coverUrl: s.thumbnail ?? '',
          durationSeconds: s.durationSeconds,
        ),
    ];
    await player.setQueue(tracks, startIndex: startIndex);
  }

  @override
  Future<void> playAll(List<AtlasSong> songs, {bool shuffle = false}) async {
    if (songs.isEmpty) return;
    final list = List<AtlasSong>.from(songs);
    if (shuffle) list.shuffle();
    await playQueue(list, startIndex: 0);
  }
}
