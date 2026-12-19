import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import '../utils/media_normalizer.dart';
import 'album_resolver.dart';
import 'innertube_service.dart';
import 'user_preferences_service.dart';

typedef YTArtistCard = ({
  String name,
  String? browseId,
  String? audience,
  String? thumb,
});

class ArtistReleaseItem {
  const ArtistReleaseItem({
    required this.title,
    required this.year,
    required this.type,
    required this.coverUrl,
    this.browseId,
  });

  final String title;
  final String year;
  final String type; // 'Album', 'Single', 'EP'
  final String coverUrl;
  final String? browseId;
}

class ArtistPlaylistItem {
  const ArtistPlaylistItem({
    required this.title,
    required this.coverUrl,
    this.subtitle,
    this.browseId,
  });

  final String title;
  final String coverUrl;
  final String? subtitle;
  final String? browseId;
}

class RelatedArtistItem {
  const RelatedArtistItem({
    required this.name,
    required this.imageUrl,
    this.subs,
    this.browseId,
  });

  final String name;
  final String imageUrl;
  final String? subs;
  final String? browseId;
}

class ArtistProfile {
  const ArtistProfile({
    required this.name,
    required this.imageUrl,
    required this.coverUrl,
    required this.bio,
    required this.subscriberCount,
    required this.monthlyAudience,
    required this.isVerified,
    required this.topSongs,
    required this.albums,
    required this.singles,
    required this.featuredPlaylists,
    required this.relatedArtists,
    this.musicVideos = const [],
    this.artistPlaylists = const [],
    this.liveReleases = const [],
    this.liveVideos = const [],
    this.appearsOn = const [],
    this.podcasts = const [],
    this.genre,
    this.sectionEndpoints = const {},
  });

  final String name;
  final String imageUrl;
  final String coverUrl;
  final String bio;
  final String subscriberCount;
  final String? monthlyAudience;
  final bool isVerified;
  final List<Track> topSongs;
  final List<ArtistReleaseItem> albums;
  final List<ArtistReleaseItem> singles;
  final List<ArtistPlaylistItem> featuredPlaylists;
  final List<RelatedArtistItem> relatedArtists;
  final List<Track> musicVideos;
  final List<ArtistPlaylistItem> artistPlaylists;
  final List<ArtistReleaseItem> liveReleases;
  final List<Track> liveVideos;
  final List<ArtistReleaseItem> appearsOn;
  final List<ArtistPlaylistItem> podcasts;
  final String? genre;
  final Map<String, ({String browseId, String? params})> sectionEndpoints;

  ArtistProfile copyWith({
    String? name,
    String? imageUrl,
    String? coverUrl,
    String? bio,
    String? subscriberCount,
    String? monthlyAudience,
    bool? isVerified,
    List<Track>? topSongs,
    List<ArtistReleaseItem>? albums,
    List<ArtistReleaseItem>? singles,
    List<ArtistPlaylistItem>? featuredPlaylists,
    List<RelatedArtistItem>? relatedArtists,
    List<Track>? musicVideos,
    List<ArtistPlaylistItem>? artistPlaylists,
    List<ArtistReleaseItem>? liveReleases,
    List<Track>? liveVideos,
    List<ArtistReleaseItem>? appearsOn,
    List<ArtistPlaylistItem>? podcasts,
    String? genre,
    Map<String, ({String browseId, String? params})>? sectionEndpoints,
  }) {
    return ArtistProfile(
      name: name ?? this.name,
      imageUrl: imageUrl ?? this.imageUrl,
      coverUrl: coverUrl ?? this.coverUrl,
      bio: bio ?? this.bio,
      subscriberCount: subscriberCount ?? this.subscriberCount,
      monthlyAudience: monthlyAudience ?? this.monthlyAudience,
      isVerified: isVerified ?? this.isVerified,
      topSongs: topSongs ?? this.topSongs,
      albums: albums ?? this.albums,
      singles: singles ?? this.singles,
      featuredPlaylists: featuredPlaylists ?? this.featuredPlaylists,
      relatedArtists: relatedArtists ?? this.relatedArtists,
      musicVideos: musicVideos ?? this.musicVideos,
      artistPlaylists: artistPlaylists ?? this.artistPlaylists,
      liveReleases: liveReleases ?? this.liveReleases,
      liveVideos: liveVideos ?? this.liveVideos,
      appearsOn: appearsOn ?? this.appearsOn,
      podcasts: podcasts ?? this.podcasts,
      genre: genre ?? this.genre,
      sectionEndpoints: sectionEndpoints ?? this.sectionEndpoints,
    );
  }
}

class ArtistService {
  ArtistService._();
  static final ArtistService instance = ArtistService._();

  static const String _avatarCachePrefKey =
      'zenify_persisted_artist_avatars_v1';
  static const String _appleHeroCachePrefKey =
      'zenify_persisted_apple_heroes_v1';
  static const String _appleArtistVideoCachePrefKey =
      'zenify_persisted_apple_artist_videos_v2';
  static const String _appleAlbumVideoCachePrefKey =
      'zenify_persisted_apple_album_videos_v2';
  static const String _appleDetailsCachePrefKey =
      'zenify_persisted_apple_artist_details_v1';
  static bool _avatarsLoaded = false;
  static Timer? _avatarSaveTimer;
  static Timer? _appleHeroSaveTimer;
  static Timer? _appleVideoSaveTimer;
  static Timer? _appleDetailsSaveTimer;
  static final http.Client _httpClient = http.Client();

  static final Map<String, ({ArtistProfile profile, DateTime expires})> _cache =
      {};
  static final Map<String, Future<ArtistProfile?>> _inFlight = {};
  static final Map<String, String?> _appleHeroCache = {};
  static final Map<String, Future<String?>> _appleHeroInFlight = {};
  static final Map<String, String?> _appleArtistVideoCache = {};
  static final Map<String, Future<String?>> _appleArtistVideoInFlight = {};
  static final Map<String, String?> _appleAlbumVideoCache = {};
  static final Map<String, Future<String?>> _appleAlbumVideoInFlight = {};
  static final Map<String, String?> _appleBioCache = {};
  static final Map<String, String?> _appleGenreCache = {};
  static final Map<String, Future<({String? bio, String? genre})>>
  _appleDetailsInFlight = {};
  static final Map<String, String> _avatarCache = {};
  static final Map<String, Future<String>> _inFlightAvatars = {};

  Future<void> init() async {
    await ensureAvatarsLoaded();
  }

  static Future<void> ensureAvatarsLoaded() async {
    if (_avatarsLoaded) return;
    _avatarsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_avatarCachePrefKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map?;
        if (decoded != null) {
          decoded.forEach((k, v) {
            if (v is String && v.isNotEmpty) {
              _avatarCache[k.toString().toLowerCase()] = v;
            }
          });
        }
      }
      final rawHeroes = prefs.getString(_appleHeroCachePrefKey);
      if (rawHeroes != null && rawHeroes.isNotEmpty) {
        final decodedHeroes = jsonDecode(rawHeroes) as Map?;
        if (decodedHeroes != null) {
          decodedHeroes.forEach((k, v) {
            if (v is String && v.isNotEmpty) {
              _appleHeroCache[k.toString().toLowerCase()] = v;
            }
          });
        }
      }
      final rawArtistVids = prefs.getString(_appleArtistVideoCachePrefKey);
      if (rawArtistVids != null && rawArtistVids.isNotEmpty) {
        final decoded = jsonDecode(rawArtistVids) as Map?;
        decoded?.forEach((k, v) {
          if (v is String && v.isNotEmpty) {
            _appleArtistVideoCache[k.toString().toLowerCase()] = v;
          }
        });
      }
      final rawAlbumVids = prefs.getString(_appleAlbumVideoCachePrefKey);
      if (rawAlbumVids != null && rawAlbumVids.isNotEmpty) {
        final decoded = jsonDecode(rawAlbumVids) as Map?;
        decoded?.forEach((k, v) {
          if (v is String && v.isNotEmpty) {
            _appleAlbumVideoCache[k.toString().toLowerCase()] = v;
          }
        });
      }
      final rawDetails = prefs.getString(_appleDetailsCachePrefKey);
      if (rawDetails != null && rawDetails.isNotEmpty) {
        final decoded = jsonDecode(rawDetails) as Map?;
        decoded?.forEach((k, v) {
          if (v is Map) {
            final key = k.toString().toLowerCase();
            final bio = v['bio']?.toString();
            final genre = v['genre']?.toString();
            if (bio != null && bio.isNotEmpty) {
              _rememberArtwork(_appleBioCache, key, bio);
            }
            if (genre != null && genre.isNotEmpty) {
              _rememberArtwork(_appleGenreCache, key, genre);
            }
          }
        });
      }
    } catch (_) {}
  }

  static void _persistAvatarsDebounced() {
    _avatarSaveTimer?.cancel();
    _avatarSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_avatarCachePrefKey, jsonEncode(_avatarCache));
      } catch (_) {}
    });
  }

  static void _persistAppleHeroesDebounced() {
    _appleHeroSaveTimer?.cancel();
    _appleHeroSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final serializable = <String, String>{};
        _appleHeroCache.forEach((k, v) {
          if (v != null && v.isNotEmpty) serializable[k] = v;
        });
        await prefs.setString(_appleHeroCachePrefKey, jsonEncode(serializable));
      } catch (_) {}
    });
  }

  static void _persistAppleVideosDebounced() {
    _appleVideoSaveTimer?.cancel();
    _appleVideoSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final artistSer = <String, String>{};
        _appleArtistVideoCache.forEach((k, v) {
          if (v != null && v.isNotEmpty) artistSer[k] = v;
        });
        await prefs.setString(
          _appleArtistVideoCachePrefKey,
          jsonEncode(artistSer),
        );
        final albumSer = <String, String>{};
        _appleAlbumVideoCache.forEach((k, v) {
          if (v != null && v.isNotEmpty) albumSer[k] = v;
        });
        await prefs.setString(
          _appleAlbumVideoCachePrefKey,
          jsonEncode(albumSer),
        );
      } catch (_) {}
    });
  }

  static void _persistAppleDetailsDebounced() {
    _appleDetailsSaveTimer?.cancel();
    _appleDetailsSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final out = <String, Map<String, String>>{};
        final keys = <String>{..._appleBioCache.keys, ..._appleGenreCache.keys};
        for (final k in keys) {
          final b = _appleBioCache[k];
          final g = _appleGenreCache[k];
          if ((b != null && b.isNotEmpty) || (g != null && g.isNotEmpty)) {
            out[k] = {
              if (b != null && b.isNotEmpty) 'bio': b,
              if (g != null && g.isNotEmpty) 'genre': g,
            };
          }
        }
        await prefs.setString(_appleDetailsCachePrefKey, jsonEncode(out));
      } catch (_) {}
    });
  }

  static void trimProfiles() {
    _cache.clear();
    _imageCache.clear();
  }

  static void clearCache({bool keepAvatars = true}) {
    trimProfiles();
    _inFlight.clear();
    if (!keepAvatars) {
      _avatarCache.clear();
      SharedPreferences.getInstance()
          .then((p) => p.remove(_avatarCachePrefKey))
          .catchError((_) => false);
    }
    _inFlightAvatars.clear();
  }

  static Future<void> clearPersistedArtworkCache() async {
    clearCache(keepAvatars: false);
    _avatarSaveTimer?.cancel();
    _appleHeroSaveTimer?.cancel();
    _appleVideoSaveTimer?.cancel();
    _appleDetailsSaveTimer?.cancel();
    _appleHeroCache.clear();
    _appleArtistVideoCache.clear();
    _appleAlbumVideoCache.clear();
    _appleBioCache.clear();
    _appleGenreCache.clear();
    final prefs = await SharedPreferences.getInstance();
    for (final key in [
      _avatarCachePrefKey,
      _appleHeroCachePrefKey,
      _appleArtistVideoCachePrefKey,
      _appleAlbumVideoCachePrefKey,
      _appleDetailsCachePrefKey,
    ]) {
      await prefs.remove(key);
    }
  }

  static void _rememberArtwork<T>(Map<String, T> cache, String key, T value) {
    cache.remove(key);
    cache[key] = value;
    while (cache.length > 128) {
      cache.remove(cache.keys.first);
    }
  }

  static String? getCachedAppleHero(String artistName) {
    final key = artistName.trim().toLowerCase();
    final v = _appleHeroCache[key];
    return (v != null && v.isNotEmpty) ? v : null;
  }

  static String? getCachedAppleArtistVideo(String artistName) {
    final key = artistName.trim().toLowerCase();
    final v = _appleArtistVideoCache[key];
    return (v != null && v.isNotEmpty) ? v : null;
  }

  static String? getCachedAppleBio(String artistName) {
    final key = artistName.trim().toLowerCase();
    final v = _appleBioCache[key];
    return (v != null && v.isNotEmpty) ? v : null;
  }

  static String? getCachedAppleGenre(String artistName) {
    final key = artistName.trim().toLowerCase();
    final v = _appleGenreCache[key];
    return (v != null && v.isNotEmpty) ? v : null;
  }

  static String? getCachedAlbumMotionVideo(String title, {String? artist}) {
    final cleanTitle = MediaNormalizer.cleanCompactTitle(
      title,
    ).trim().toLowerCase();
    final cleanArtist = MediaNormalizer.formatArtists(
      artist ?? '',
    ).trim().toLowerCase();
    final key = '$cleanTitle|$cleanArtist';
    final v = _appleAlbumVideoCache[key];
    return (v != null && v.isNotEmpty) ? v : null;
  }

  static String? getCachedAvatar(String artistName) {
    final key = artistName.trim().toLowerCase();
    final apple = _appleHeroCache[key];
    if (apple != null && apple.isNotEmpty) return apple;
    return _avatarCache[key];
  }

  static void cacheAvatar(String artistName, String avatarUrl) {
    final key = artistName.trim().toLowerCase();
    if (key.isEmpty || avatarUrl.isEmpty) return;
    _avatarCache[key] = avatarUrl;
    _persistAvatarsDebounced();
  }

  static Future<String> resolveArtistAvatar(String artistName) async {
    final clean = MediaNormalizer.cleanTitle(artistName).trim();
    final key = clean.toLowerCase();
    if (key.isEmpty || key == 'unknown artist') return '';
    await ensureAvatarsLoaded();

    final cachedApple = _appleHeroCache[key];
    if (cachedApple != null && cachedApple.isNotEmpty) {
      return cachedApple;
    }

    if (_avatarCache.containsKey(key) && _avatarCache[key]!.isNotEmpty) {
      // Upgrade cached YT avatar to Apple Music portrait in the background
      unawaited(instance.fetchAppleMusicHeroBanner(clean));
      return _avatarCache[key]!;
    }

    if (_inFlightAvatars.containsKey(key)) {
      return _inFlightAvatars[key]!;
    }

    // Race Apple Music artist portrait in parallel with InnerTube
    final appleFut = instance
        .fetchAppleMusicHeroBanner(clean)
        .timeout(const Duration(milliseconds: 1600), onTimeout: () => null);

    // 1. Check user favorite artists from preferences
    for (final fa
        in UserPreferencesService.instance.currentPrefs.favoriteArtists) {
      if (fa.name.trim().toLowerCase() == key && fa.image.isNotEmpty) {
        final apple = await appleFut;
        final best = (apple != null && apple.isNotEmpty) ? apple : fa.image;
        cacheAvatar(clean, best);
        return best;
      }
    }

    // 2. Fetch authentic artist profile / avatar from InnerTube with multi-strategy fallbacks
    final future = () async {
      try {
        final appleEarly = await appleFut;
        if (appleEarly != null && appleEarly.isNotEmpty) {
          cacheAvatar(clean, appleEarly);
          return appleEarly;
        }
        // Strategy A: Native InnerTube searchArtists (returns official artist circular avatar directly)
        final artists = await InnerTubeService.instance.searchArtists(
          clean,
          limit: 3,
        );
        if (artists.isNotEmpty) {
          for (final a in artists) {
            if (a.name.toLowerCase() == key ||
                a.name.toLowerCase().contains(key) ||
                key.contains(a.name.toLowerCase())) {
              if (a.image.isNotEmpty) {
                cacheAvatar(clean, a.image);
                return a.image;
              }
            }
          }
          final first = artists.first;
          if (first.image.isNotEmpty) {
            cacheAvatar(clean, first.image);
            return first.image;
          }
        }

        // Strategy B: searchArtist (musicCardShelf / artistChannel hit)
        final hit = await InnerTubeService.instance.searchArtist(clean);
        if (hit != null && hit.thumb != null && hit.thumb!.isNotEmpty) {
          final upgraded = MediaNormalizer.upgradeArtworkUrl(
            hit.thumb!,
            isArtistAvatar: true,
          );
          cacheAvatar(clean, upgraded);
          return upgraded;
        }

        // Strategy C: Search artist songs and extract artist avatar from credits
        final songHits = await InnerTubeService.instance.search('$clean songs');
        if (songHits.isNotEmpty) {
          for (final song in songHits) {
            for (final ar in song.resolvedArtists) {
              if (ar.name.toLowerCase() == key &&
                  ar.imageUrl != null &&
                  ar.imageUrl!.isNotEmpty) {
                final upgraded = MediaNormalizer.upgradeArtworkUrl(
                  ar.imageUrl!,
                  isArtistAvatar: true,
                );
                cacheAvatar(clean, upgraded);
                return upgraded;
              }
            }
          }
          final first = songHits.first;
          if (first.coverUrl.isNotEmpty) {
            final upgraded = MediaNormalizer.upgradeArtworkUrl(
              first.coverUrl,
              isArtistAvatar: true,
            );
            cacheAvatar(clean, upgraded);
            return upgraded;
          }
        }
      } catch (_) {}
      return '';
    }();

    _inFlightAvatars[key] = future;
    try {
      return await future;
    } finally {
      _inFlightAvatars.remove(key);
    }
  }

  static String resolveHeroCoverUrl(String? url) {
    if (url == null || url.trim().isEmpty) return '';
    var u = url.trim();
    if (u.contains('googleusercontent.com') || u.contains('ggpht.com')) {
      final base = u.replaceAll(
        RegExp(
          r'=(?:w\d+-h\d+|s\d+|w\d+)(?:-[a-z0-9_-]+)*$',
          caseSensitive: false,
        ),
        '',
      );
      return '$base=w720-l85-rj';
    }
    return MediaNormalizer.upgradeBannerUrl(u);
  }

  /// Fetches the official Apple Music artist hero portrait/banner for popular
  /// & verified artists (e.g. The Weeknd, Anirudh Ravichander, Ed Sheeran)
  /// via iTunes artist lookup + streamed Apple Music `<head>` `og:image`.
  /// Uses a persistent keep-alive HTTP client and persists hits to disk.
  Future<String?> fetchAppleMusicHeroBanner(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return null;
    final key = clean.toLowerCase();
    await ensureAvatarsLoaded();
    if (_appleHeroCache.containsKey(key)) return _appleHeroCache[key];
    final existing = _appleHeroInFlight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final lookupUri = Uri.https('itunes.apple.com', '/search', {
          'term': clean,
          'entity': 'musicArtist',
          'limit': '5',
        });
        final lookupRes = await _httpClient
            .get(lookupUri, headers: const {'Accept': 'application/json'})
            .timeout(const Duration(milliseconds: 2200));
        if (lookupRes.statusCode != 200) return null;

        final decoded = jsonDecode(lookupRes.body);
        final results = (decoded is Map ? decoded['results'] : null) as List?;
        if (results == null || results.isEmpty) {
          _rememberArtwork(_appleHeroCache, key, null);
          return null;
        }

        String? artistLinkUrl;
        for (final item in results) {
          if (item is! Map) continue;
          final candidateName = (item['artistName'] ?? '').toString().trim();
          if (candidateName.toLowerCase() == key) {
            artistLinkUrl = item['artistLinkUrl']?.toString();
            break;
          }
        }
        artistLinkUrl ??= (results.first is Map)
            ? (results.first as Map)['artistLinkUrl']?.toString()
            : null;
        if (artistLinkUrl == null || artistLinkUrl.isEmpty) {
          _rememberArtwork(_appleHeroCache, key, null);
          return null;
        }

        final req = http.Request('GET', Uri.parse(artistLinkUrl))
          ..headers.addAll(const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            'Accept': 'text/html,application/xhtml+xml',
          });
        final streamed = await _httpClient
            .send(req)
            .timeout(const Duration(milliseconds: 2500));
        if (streamed.statusCode != 200) {
          await streamed.stream.drain<void>();
          return null;
        }

        // Stream only the <head> (~15 KB) and stop immediately once og:image is found
        final buf = StringBuffer();
        String imgUrl = '';
        final ogRe1 = RegExp(
          r'<meta[^>]+property=["\x27]og:image["\x27][^>]+content=["\x27]([^"\x27]+)["\x27]',
          caseSensitive: false,
        );
        final ogRe2 = RegExp(
          r'<meta[^>]+content=["\x27]([^"\x27]+)["\x27][^>]+property=["\x27]og:image["\x27]',
          caseSensitive: false,
        );
        final sub = streamed.stream
            .transform(utf8.decoder)
            .timeout(const Duration(milliseconds: 2200));
        await for (final chunk in sub) {
          buf.write(chunk);
          final text = buf.toString();
          final m = ogRe1.firstMatch(text) ?? ogRe2.firstMatch(text);
          if (m != null) {
            imgUrl = m.group(1)?.trim() ?? '';
            break;
          }
          if (text.contains('</head>') || buf.length > 32768) {
            break;
          }
        }

        if (imgUrl.isEmpty ||
            !imgUrl.contains('mzstatic.com/image/thumb/') ||
            (!imgUrl.contains('AMCArtistImages') &&
                !imgUrl.contains('Features') &&
                !imgUrl.contains('ami-identity') &&
                !imgUrl.contains('_cropped'))) {
          _rememberArtwork(_appleHeroCache, key, null);
          return null;
        }

        // Upgrade cropped 1200x630 og:image to full-resolution 1200x1200 portrait
        imgUrl = imgUrl.replaceAll(
          RegExp(r'/\d+x\d+cw\.(png|jpg|webp)$', caseSensitive: false),
          '/1200x1200cc.jpg',
        );
        _rememberArtwork(_appleHeroCache, key, imgUrl);
        _avatarCache[key] = imgUrl;
        _persistAppleHeroesDebounced();
        _persistAvatarsDebounced();
        return imgUrl;
      } catch (_) {
        return null;
      }
    }();

    _appleHeroInFlight[key] = future;
    try {
      return await future;
    } finally {
      _appleHeroInFlight.remove(key);
    }
  }

  static final RegExp _appleMvodM3u8Re = RegExp(
    r'https://mvod\.itunes\.apple\.com/[^\s"\x27<>\\]+\.m3u8',
    caseSensitive: false,
  );

  Future<String?> _extractMvodM3u8FromApplePage(String pageUrl) async {
    final page = Uri.tryParse(pageUrl);
    if (page == null ||
        page.scheme != 'https' ||
        (page.host != 'music.apple.com' && page.host != 'itunes.apple.com')) {
      return null;
    }
    final req = http.Request('GET', Uri.parse(pageUrl))
      ..headers.addAll(const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'Accept': 'text/html,application/xhtml+xml',
      });
    final streamed = await _httpClient
        .send(req)
        .timeout(const Duration(milliseconds: 4000));
    if (streamed.statusCode != 200) {
      await streamed.stream.drain<void>();
      return null;
    }
    var tail = '';
    var totalBytes = 0;
    final sub = streamed.stream
        .transform(utf8.decoder)
        .timeout(const Duration(milliseconds: 4500));
    await for (final chunk in sub) {
      totalBytes += chunk.length;
      final window = tail + chunk;
      final m = _appleMvodM3u8Re.firstMatch(window);
      if (m != null) {
        return m.group(0);
      }
      tail = window.length > 320
          ? window.substring(window.length - 320)
          : window;
      if (totalBytes > 1572864) break;
    }
    return null;
  }

  Future<({String? bio, String? genre})> fetchAppleMusicArtistDetails(
    String artistName,
  ) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return (bio: null, genre: null);
    final key = clean.toLowerCase();
    await ensureAvatarsLoaded();
    if (_appleBioCache.containsKey(key) && _appleGenreCache.containsKey(key)) {
      return (bio: _appleBioCache[key], genre: _appleGenreCache[key]);
    }
    final existing = _appleDetailsInFlight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final lookupUri = Uri.https('itunes.apple.com', '/search', {
          'term': clean,
          'entity': 'musicArtist',
          'limit': '5',
        });
        final lookupRes = await _httpClient
            .get(lookupUri, headers: const {'Accept': 'application/json'})
            .timeout(const Duration(milliseconds: 2500));
        if (lookupRes.statusCode != 200) return (bio: null, genre: null);
        final decoded = jsonDecode(lookupRes.body);
        final results = (decoded is Map ? decoded['results'] : null) as List?;
        if (results == null || results.isEmpty) {
          _rememberArtwork(_appleBioCache, key, null);
          _rememberArtwork(_appleGenreCache, key, null);
          return (bio: null, genre: null);
        }

        Map? matched;
        for (final item in results) {
          if (item is! Map) continue;
          if ((item['artistName'] ?? '').toString().trim().toLowerCase() ==
              key) {
            matched = item;
            break;
          }
        }
        matched ??= results.first is Map ? results.first as Map : null;
        final artistLinkUrl = matched?['artistLinkUrl']?.toString();
        final genre = matched?['primaryGenreName']?.toString().trim();
        if (genre != null && genre.isNotEmpty) {
          _rememberArtwork(_appleGenreCache, key, genre);
        }
        if (artistLinkUrl == null || artistLinkUrl.isEmpty) {
          _rememberArtwork(_appleBioCache, key, null);
          if (genre != null && genre.isNotEmpty)
            _persistAppleDetailsDebounced();
          return (bio: null, genre: genre);
        }

        final req = http.Request('GET', Uri.parse(artistLinkUrl))
          ..headers.addAll(const {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            'Accept': 'text/html,application/xhtml+xml',
          });
        final streamed = await _httpClient
            .send(req)
            .timeout(const Duration(milliseconds: 4000));
        if (streamed.statusCode != 200) {
          await streamed.stream.drain<void>();
          return (bio: null, genre: genre);
        }

        final bioRe = RegExp(r'"bio":"((?:[^"\\]|\\.)+)"');
        var tail = '';
        var totalBytes = 0;
        String? bio;
        final sub = streamed.stream
            .transform(utf8.decoder)
            .timeout(const Duration(milliseconds: 4500));
        await for (final chunk in sub) {
          totalBytes += chunk.length;
          final window = tail + chunk;
          if (bio == null) {
            final bm = bioRe.firstMatch(window);
            if (bm != null) {
              try {
                final decodedBio = jsonDecode('"${bm.group(1)}"')?.toString();
                if (decodedBio != null && decodedBio.trim().length > 20) {
                  bio = decodedBio.trim();
                }
              } catch (_) {}
            }
          }
          if (bio != null) break;
          tail = window.length > 4096
              ? window.substring(window.length - 4096)
              : window;
          if (totalBytes > 1572864) break;
        }

        _rememberArtwork(_appleBioCache, key, bio);
        if ((bio != null && bio.isNotEmpty) ||
            (genre != null && genre.isNotEmpty)) {
          _persistAppleDetailsDebounced();
        }
        return (bio: bio, genre: genre);
      } catch (_) {
        return (bio: null, genre: null);
      }
    }();

    _appleDetailsInFlight[key] = future;
    try {
      return await future;
    } finally {
      _appleDetailsInFlight.remove(key);
    }
  }

  /// Fetches the looping Apple Music editorial hero video (.m3u8) for artists
  /// like Ed Sheeran, The Weeknd, etc.
  Future<String?> fetchAppleMusicArtistMotionVideo(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return null;
    final key = clean.toLowerCase();
    await ensureAvatarsLoaded();
    if (_appleArtistVideoCache.containsKey(key)) {
      return _appleArtistVideoCache[key];
    }
    final existing = _appleArtistVideoInFlight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final lookupUri = Uri.https('itunes.apple.com', '/search', {
          'term': clean,
          'entity': 'musicArtist',
          'limit': '5',
        });
        final lookupRes = await _httpClient
            .get(lookupUri, headers: const {'Accept': 'application/json'})
            .timeout(const Duration(milliseconds: 2500));
        if (lookupRes.statusCode != 200) return null;
        final decoded = jsonDecode(lookupRes.body);
        final results = (decoded is Map ? decoded['results'] : null) as List?;
        if (results == null || results.isEmpty) {
          _rememberArtwork(_appleArtistVideoCache, key, null);
          return null;
        }
        String? artistLinkUrl;
        String? fallbackLinkUrl;
        for (final item in results) {
          if (item is! Map) continue;
          final link = item['artistLinkUrl']?.toString();
          if (link == null || link.isEmpty) continue;
          fallbackLinkUrl ??= link;
          if ((item['artistName'] ?? '').toString().trim().toLowerCase() ==
              key) {
            artistLinkUrl = link;
            break;
          }
        }
        artistLinkUrl ??= fallbackLinkUrl;
        if (artistLinkUrl == null || artistLinkUrl.isEmpty) {
          _rememberArtwork(_appleArtistVideoCache, key, null);
          return null;
        }

        final m3u8 = await _extractMvodM3u8FromApplePage(artistLinkUrl);
        _rememberArtwork(_appleArtistVideoCache, key, m3u8);
        if (m3u8 != null && m3u8.isNotEmpty) {
          _persistAppleVideosDebounced();
        }
        return m3u8;
      } catch (_) {
        return null;
      }
    }();

    _appleArtistVideoInFlight[key] = future;
    try {
      return await future;
    } finally {
      _appleArtistVideoInFlight.remove(key);
    }
  }

  /// Fetches ONLY the looping Apple Music animated cover video (.m3u8) for
  /// albums and singles (e.g. Hurry Up Tomorrow, After Hours, Peaches).
  /// Normal static cover images always come from InnerTube.
  Future<String?> fetchAppleMusicAlbumMotionVideo(
    String title, {
    String? artist,
  }) async {
    final cleanTitle = MediaNormalizer.cleanCompactTitle(title).trim();
    if (cleanTitle.isEmpty || cleanTitle == 'Unknown Title') return null;
    final cleanArtist = MediaNormalizer.formatArtists(artist ?? '').trim();
    final key = '${cleanTitle.toLowerCase()}|${cleanArtist.toLowerCase()}';
    await ensureAvatarsLoaded();
    if (_appleAlbumVideoCache.containsKey(key)) {
      return _appleAlbumVideoCache[key];
    }
    final existing = _appleAlbumVideoInFlight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final q =
            cleanArtist.isNotEmpty &&
                cleanArtist.toLowerCase() != 'unknown artist'
            ? '$cleanTitle $cleanArtist'
            : cleanTitle;
        final lookupUri = Uri.https('itunes.apple.com', '/search', {
          'term': q,
          'entity': 'album',
          'limit': '4',
        });
        final lookupRes = await _httpClient
            .get(lookupUri, headers: const {'Accept': 'application/json'})
            .timeout(const Duration(milliseconds: 2500));
        if (lookupRes.statusCode != 200) return null;
        final decoded = jsonDecode(lookupRes.body);
        final results = decoded is Map ? decoded['results'] : null;
        final candidates = <dynamic>[if (results is List) ...results];
        var collectionUrl = _matchingAppleMotionRelease(
          candidates, cleanTitle, cleanArtist,
        );
        if (collectionUrl == null) {
          final songUri = Uri.https('itunes.apple.com', '/search', {
            'term': q,
            'entity': 'song',
            'limit': '4',
          });
          final songRes = await _httpClient
              .get(songUri, headers: const {'Accept': 'application/json'})
              .timeout(const Duration(milliseconds: 2500));
          if (songRes.statusCode == 200) {
            final songDec = jsonDecode(songRes.body);
            final songs = songDec is Map ? songDec['results'] : null;
            if (songs is List) {
              collectionUrl = _matchingAppleMotionRelease(songs, cleanTitle, cleanArtist);
            }
          }
        }
        if (collectionUrl == null || collectionUrl.isEmpty) {
          _rememberArtwork(_appleAlbumVideoCache, key, null);
          return null;
        }

        final m3u8 = await _extractMvodM3u8FromApplePage(collectionUrl);
        _rememberArtwork(_appleAlbumVideoCache, key, m3u8);
        if (m3u8 != null && m3u8.isNotEmpty) {
          _persistAppleVideosDebounced();
        }
        return m3u8;
      } catch (_) {
        return null;
      }
    }();

    _appleAlbumVideoInFlight[key] = future;
    try {
      return await future;
    } finally {
      _appleAlbumVideoInFlight.remove(key);
    }
  }

  String? _matchingAppleMotionRelease(
    List<dynamic> candidates,
    String title,
    String artist,
  ) {
    String normalize(String value) => value
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'\s+-\s+(single|ep)$'), '');
    final name = normalize(title);
    final credit = normalize(artist);
    if (credit.isEmpty || credit == 'unknown artist') return null;

    for (final item in candidates.whereType<Map>()) {
      final owner = normalize(item['artistName']?.toString() ?? '');
      if (owner != credit) continue;
      final collection = normalize(item['collectionName']?.toString() ?? '');
      final track = normalize(item['trackName']?.toString() ?? '');
      if (collection != name && track != name) continue;
      final link = item['collectionViewUrl']?.toString();
      if (link != null && link.isNotEmpty) return link;
    }
    return null;
  }

  /// Synchronous 0ms cache lookup for immediate rendering on navigation.
  static final Map<String, String> _imageCache = {};

  /// Fast synchronous lookup for any previously resolved artist image (Apple Music or InnerTube).
  String? getCachedImage(String artistName) {
    final key = artistName.trim().toLowerCase();
    if (key.isEmpty) return null;
    final direct = _imageCache[key];
    if (direct != null && direct.isNotEmpty) return direct;
    final cached = getCached(artistName);
    if (cached != null) {
      if (cached.imageUrl.isNotEmpty) return cached.imageUrl;
      if (cached.coverUrl.isNotEmpty) return cached.coverUrl;
    }
    return null;
  }

  /// Resolves an artist's image, preferring Apple Music hero artwork when available.
  Future<String?> resolveArtistImage(String artistName) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return null;
    final cached = getCachedImage(clean);
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final apple = await fetchAppleMusicHeroBanner(clean)
          .timeout(const Duration(milliseconds: 1800), onTimeout: () => null);
      if (apple != null && apple.isNotEmpty) {
        _rememberArtwork(_imageCache, clean.toLowerCase(), apple);
        return apple;
      }
    } catch (_) {}
    final profile = await getArtist(clean);
    final url = profile?.imageUrl.isNotEmpty == true
        ? profile!.imageUrl
        : profile?.coverUrl;
    if (url != null && url.isNotEmpty) {
      _rememberArtwork(_imageCache, clean.toLowerCase(), url);
      return url;
    }
    return null;
  }

  ArtistProfile? getCached(String artistName, {String? browseId}) {
    ArtistProfile? lookup(String key) {
      final entry = _cache.remove(key);
      if (entry == null || !DateTime.now().isBefore(entry.expires)) return null;
      _cache[key] = entry;
      return entry.profile;
    }

    if (browseId != null && browseId.isNotEmpty) {
      final profile = lookup(browseId.toLowerCase());
      if (profile != null) return profile;
    }
    final clean = artistName.trim().toLowerCase();
    return clean.isEmpty ? null : lookup(clean);
  }

  Future<ArtistProfile?> getArtist(
    String artistName, {
    String? browseId,
    bool forceRefresh = false,
  }) async {
    final cleanName = artistName.trim();
    if (cleanName.isEmpty) return null;

    final cacheKey = (browseId != null && browseId.isNotEmpty)
        ? browseId.toLowerCase()
        : cleanName.toLowerCase();
    if (!forceRefresh) {
      final cached = getCached(cleanName, browseId: browseId);
      if (cached != null) return cached;
    }

    if (_inFlight.containsKey(cacheKey)) {
      return _inFlight[cacheKey]!;
    }

    final future = _loadArtistInternal(cleanName, browseId: browseId);
    _inFlight[cacheKey] = future;
    try {
      final res = await future;
      return res;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  Future<ArtistProfile?> _loadArtistInternal(
    String cleanName, {
    String? browseId,
  }) async {
    void storeCache(ArtistProfile profile, Duration ttl) {
      final now = DateTime.now();
      _cache.removeWhere((_, entry) => !now.isBefore(entry.expires));
      final entry = (profile: profile, expires: now.add(ttl));
      for (final alias in {
        cleanName.toLowerCase(),
        if (browseId != null && browseId.isNotEmpty) browseId.toLowerCase(),
        if (profile.name.isNotEmpty) profile.name.toLowerCase(),
      }) {
        _cache.remove(alias);
        _cache[alias] = entry;
      }
      // Bound aliases, including alternate browse IDs. Avatars persist separately.
      while (_cache.length > 96) {
        _cache.remove(_cache.keys.first);
      }
    }

    try {
      final isValidYtBrowseId =
          browseId != null &&
          (browseId.startsWith('UC') ||
              browseId.startsWith('FEmusic_') ||
              browseId.startsWith('MPREb_'));
      final targetBrowseId = isValidYtBrowseId ? browseId : '';

      // 1. Resolve artist channel via native InnerTube + Apple Music hero in parallel
      final appleHeroFuture = fetchAppleMusicHeroBanner(
        cleanName,
      ).timeout(const Duration(milliseconds: 1800), onTimeout: () => null);
      final appleDetailsFuture = fetchAppleMusicArtistDetails(cleanName)
          .timeout(
            const Duration(milliseconds: 2200),
            onTimeout: () => (bio: null, genre: null),
          );
      final ytChannel = await InnerTubeService.instance.getArtistChannel(
        targetBrowseId,
        artistName: cleanName,
      );
      final appleHero = await appleHeroFuture;
      final appleDetails = await appleDetailsFuture;

      final topSongs = <Track>[];
      final albums = <ArtistReleaseItem>[];
      final singles = <ArtistReleaseItem>[];
      final playlists = <ArtistPlaylistItem>[];
      final featuredPlaylists = <ArtistPlaylistItem>[];
      final liveReleases = <ArtistReleaseItem>[];
      final liveVideos = <Track>[];
      final appearsOn = <ArtistReleaseItem>[];
      final podcasts = <ArtistPlaylistItem>[];
      final related = <RelatedArtistItem>[];
      final musicVideos = <Track>[];
      var sectionEndpoints = <String, ({String browseId, String? params})>{};

      String name = cleanName;
      String imageUrl = '';
      String coverUrl = '';
      String bio = '';
      String subscriberCount = 'Verified Artist';
      String? monthlyAudience;

      if (ytChannel != null) {
        final rawEps = ytChannel['sectionEndpoints'];
        if (rawEps is Map) {
          sectionEndpoints = {
            for (final e in rawEps.entries)
              if (e.value is ({String browseId, String? params}))
                e.key.toString(): e.value as ({String browseId, String? params}),
          };
        }
        name = (ytChannel['name'] as String?)?.isNotEmpty == true
            ? ytChannel['name']
            : cleanName;
        final rawThumb =
            (ytChannel['thumb'] ?? ytChannel['imageUrl']) as String?;
        final rawBanner =
            (ytChannel['banner'] ?? ytChannel['coverUrl'] ?? rawThumb)
                as String?;

        imageUrl = rawThumb != null && rawThumb.isNotEmpty
            ? MediaNormalizer.upgradeArtworkUrl(rawThumb, isArtistAvatar: true)
            : '';
        coverUrl = (appleHero != null && appleHero.isNotEmpty)
            ? appleHero
            : (rawBanner != null && rawBanner.isNotEmpty
                  ? resolveHeroCoverUrl(rawBanner)
                  : imageUrl);
        if (imageUrl.isNotEmpty) {
          cacheAvatar(name, imageUrl);
        }

        bio = (appleDetails.bio != null && appleDetails.bio!.isNotEmpty)
            ? appleDetails.bio!
            : ((ytChannel['bio'] as String?)?.trim() ?? '');
        final subs = (ytChannel['subscriberCount'] as String?)?.trim();
        final monthly = (ytChannel['monthlyListenerCount'] as String?)?.trim();

        if (monthly != null && monthly.isNotEmpty) {
          monthlyAudience = monthly;
          subscriberCount = monthly;
        } else if (subs != null && subs.isNotEmpty) {
          subscriberCount = subs;
        }

        if (ytChannel['topSongs'] is List) {
          topSongs.addAll((ytChannel['topSongs'] as List).whereType<Track>());
        }

        if (ytChannel['albums'] is List) {
          for (final item in (ytChannel['albums'] as List)) {
            if (item is Map) {
              final rawTitle = MediaNormalizer.cleanTitle(
                item['title'] as String?,
              );
              final rawType = (item['albumType'] ?? '').toString().trim();
              final isSingleFlag =
                  item['isSingle'] == true ||
                  rawType.toLowerCase() == 'single' ||
                  rawTitle.toLowerCase().endsWith('- single');
              final targetList = isSingleFlag ? singles : albums;
              targetList.add(
                ArtistReleaseItem(
                  title: rawTitle.isNotEmpty
                      ? rawTitle
                      : (isSingleFlag ? 'Single' : 'Album'),
                  year: (item['year'] ?? '').toString(),
                  type: isSingleFlag
                      ? 'Single'
                      : (rawType.toLowerCase() == 'ep' ? 'EP' : 'Album'),
                  coverUrl: item['coverUrl'] ?? '',
                  browseId: item['browseId']?.toString(),
                ),
              );
            }
          }
        }

        if (ytChannel['singles'] is List) {
          for (final item in (ytChannel['singles'] as List)) {
            if (item is Map) {
              final rawTitle = MediaNormalizer.cleanTitle(
                item['title'] as String?,
              );
              final rawType = (item['albumType'] ?? '').toString().trim();
              singles.add(
                ArtistReleaseItem(
                  title: rawTitle.isNotEmpty ? rawTitle : 'Single',
                  year: (item['year'] ?? '').toString(),
                  type: rawType.toLowerCase() == 'ep' ? 'EP' : 'Single',
                  coverUrl: item['coverUrl'] ?? '',
                  browseId: item['browseId']?.toString(),
                ),
              );
            }
          }
        }

        if (ytChannel['featuredOn'] is List) {
          for (final item in (ytChannel['featuredOn'] as List)) {
            if (item is Map) {
              featuredPlaylists.add(
                ArtistPlaylistItem(
                  title: item['title'] ?? 'Playlist',
                  coverUrl: item['coverUrl'] ?? '',
                  subtitle: item['subtitle']?.toString(),
                  browseId: item['browseId']?.toString(),
                ),
              );
            }
          }
        }

        if (ytChannel['playlists'] is List) {
          for (final item in (ytChannel['playlists'] as List)) {
            if (item is Map) {
              playlists.add(
                ArtistPlaylistItem(
                  title: item['title'] ?? 'Playlist',
                  coverUrl: item['coverUrl'] ?? '',
                  subtitle: item['subtitle']?.toString(),
                  browseId: item['browseId']?.toString(),
                ),
              );
            }
          }
        }

        for (final pair in [
          ('liveReleases', liveReleases, 'Live'),
          ('appearsOn', appearsOn, 'Appears On'),
        ]) {
          final rawList = ytChannel[pair.$1];
          if (rawList is List) {
            for (final item in rawList) {
              if (item is Map) {
                final rawTitle = MediaNormalizer.cleanTitle(
                  item['title'] as String?,
                );
                pair.$2.add(
                  ArtistReleaseItem(
                    title: rawTitle.isNotEmpty ? rawTitle : pair.$3,
                    year: (item['year'] ?? '').toString(),
                    type: (item['albumType'] ?? pair.$3).toString(),
                    coverUrl: item['coverUrl'] ?? '',
                    browseId: item['browseId']?.toString(),
                  ),
                );
              }
            }
          }
        }

        if (ytChannel['liveVideos'] is List) {
          liveVideos.addAll(
            (ytChannel['liveVideos'] as List).whereType<Track>(),
          );
        }

        if (ytChannel['podcasts'] is List) {
          for (final item in (ytChannel['podcasts'] as List)) {
            if (item is Map) {
              podcasts.add(
                ArtistPlaylistItem(
                  title: item['title'] ?? 'Podcast',
                  coverUrl: item['coverUrl'] ?? '',
                  subtitle: item['subtitle']?.toString(),
                  browseId: item['browseId']?.toString(),
                ),
              );
            }
          }
        }

        if (ytChannel['related'] is List) {
          for (final item in (ytChannel['related'] as List)) {
            if (item is Map) {
              related.add(
                RelatedArtistItem(
                  name: item['name'] ?? 'Artist',
                  imageUrl: item['imageUrl'] ?? '',
                  subs: item['subs']?.toString(),
                  browseId: item['browseId']?.toString(),
                ),
              );
            }
          }
        }

        if (ytChannel['videos'] is List) {
          for (final item in (ytChannel['videos'] as List).whereType<Track>()) {
            var vidArtist = item.artist;
            if (vidArtist.isEmpty ||
                vidArtist.toLowerCase() == 'unknown artist' ||
                MediaNormalizer.isDistributorOrLabel(vidArtist) ||
                MediaNormalizer.isNonArtistCreditSegment(vidArtist)) {
              vidArtist = MediaNormalizer.extractArtistsFromVideoTitle(
                item.title,
                defaultArtist: cleanName,
              );
            }
            if (vidArtist.isEmpty) vidArtist = cleanName;
            final cleanVidTitle = MediaNormalizer.cleanVideoTitle(
              item.title,
              knownArtists: vidArtist,
            );
            musicVideos.add(
              item.copyWith(
                title: cleanVidTitle,
                artist: vidArtist,
                isVideo: true,
              ),
            );
          }
        }
      }

      // If musicVideos is empty, supplement by searching official videos
      if (musicVideos.isEmpty) {
        try {
          final searchedVids = await InnerTubeService.instance.searchVideos(
            '$cleanName official video',
          );
          for (final v in searchedVids) {
            var vidArtist = v.artist;
            if (vidArtist.isEmpty ||
                vidArtist.toLowerCase() == 'unknown artist' ||
                MediaNormalizer.isDistributorOrLabel(vidArtist) ||
                MediaNormalizer.isNonArtistCreditSegment(vidArtist)) {
              vidArtist = MediaNormalizer.extractArtistsFromVideoTitle(
                v.title,
                defaultArtist: cleanName,
              );
            }
            if (vidArtist.isEmpty) vidArtist = cleanName;
            final cleanVidTitle = MediaNormalizer.cleanVideoTitle(
              v.title,
              knownArtists: vidArtist,
            );
            musicVideos.add(
              v.copyWith(
                title: cleanVidTitle,
                artist: vidArtist,
                isVideo: true,
              ),
            );
            if (musicVideos.length >= 10) break;
          }
        } catch (_) {}
      }

      // Video upload years and description credits are resolved lazily in ArtistScreen._resolveVideosMetadata
      // so the artist hero, songs, and discography render without blocking for 3+ seconds.

      // If topSongs is empty, fetch via InnerTube search directly
      if (topSongs.isEmpty) {
        try {
          final searchedSongs = await InnerTubeService.instance.search(
            '$cleanName songs',
          );
          final lower = cleanName.toLowerCase();
          for (final s in searchedSongs) {
            if (s.artist.toLowerCase().contains(lower) || topSongs.length < 5) {
              topSongs.add(s);
            }
            if (topSongs.length >= 25) break;
          }
        } catch (_) {}
      }

      // If albums are empty, search albums via InnerTube
      if (albums.isEmpty && singles.isEmpty) {
        try {
          final searchedAlbums = await InnerTubeService.instance
              .searchAlbumsNative(cleanName);
          for (final alb in searchedAlbums) {
            final title = MediaNormalizer.cleanTitle(alb['title']?.toString());
            final rawType = (alb['albumType'] ?? '').toString().trim();
            final isSingleFlag =
                alb['isSingle'] == true ||
                rawType.toLowerCase() == 'single' ||
                title.toLowerCase().endsWith('- single');
            final list = isSingleFlag ? singles : albums;
            list.add(
              ArtistReleaseItem(
                title: title.isNotEmpty
                    ? title
                    : (isSingleFlag ? 'Single' : 'Album'),
                year: alb['year']?.toString() ?? '',
                type: isSingleFlag
                    ? 'Single'
                    : (rawType.toLowerCase() == 'ep' ? 'EP' : 'Album'),
                coverUrl:
                    (alb['coverUrl'] ?? alb['thumbnail'])?.toString() ?? '',
                browseId: (alb['browseId'] ?? alb['id'])?.toString(),
              ),
            );
          }
        } catch (_) {}
      }

      if (bio.isEmpty) {
        bio =
            'Official verified artist profile for $name on Zenify. Explore top popular tracks, complete discography, albums, singles, and video songs.';
      }

      if (topSongs.isNotEmpty ||
          albums.isNotEmpty ||
          singles.isNotEmpty ||
          musicVideos.isNotEmpty ||
          ytChannel != null ||
          appleHero != null) {
        final profile = ArtistProfile(
          name: name,
          imageUrl: imageUrl.isNotEmpty
              ? imageUrl
              : (topSongs.isNotEmpty ? topSongs.first.coverUrl : ''),
          coverUrl: coverUrl.isNotEmpty
              ? coverUrl
              : (topSongs.isNotEmpty ? topSongs.first.coverUrl : ''),
          bio: bio,
          subscriberCount: subscriberCount,
          monthlyAudience: monthlyAudience,
          isVerified: true,
          topSongs: topSongs,
          albums: albums,
          singles: singles,
          featuredPlaylists: featuredPlaylists,
          relatedArtists: related,
          musicVideos: musicVideos,
          artistPlaylists: playlists,
          liveReleases: liveReleases,
          liveVideos: liveVideos,
          appearsOn: appearsOn,
          podcasts: podcasts,
          genre: appleDetails.genre ?? getCachedAppleGenre(name),
          sectionEndpoints: sectionEndpoints,
        );

        storeCache(profile, const Duration(minutes: 15));
        return profile;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[ArtistService] Error loading artist: $e');
    }
    return null;
  }

  Future<({List<Track> items, String? continuation})> loadSectionSongs({
    String? browseId,
    String? params,
    String? continuation,
    required String artistName,
    bool isVideo = false,
  }) async {
    final res = await InnerTubeService.instance.getArtistSectionPage(
      browseId: browseId,
      params: params,
      continuation: continuation,
    );
    final tracks = <Track>[];
    for (final it in res.items) {
      if (it['track'] is Track) {
        tracks.add(it['track'] as Track);
        continue;
      }
      final id = it['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final rawTitle = (it['title'] ?? (isVideo ? 'Video' : 'Track')).toString();
      final rawArtists = (it['artists'] as List?)
          ?.map((a) => a is Map ? a['name'] : a)
          .toList();
      var artist = MediaNormalizer.formatArtists(rawArtists);
      if (artist.isEmpty || artist.toLowerCase() == 'unknown artist') {
        artist = isVideo
            ? MediaNormalizer.extractArtistsFromVideoTitle(
                rawTitle,
                defaultArtist: artistName,
              )
            : artistName;
      }
      final albumMap = it['album'];
      final albName = albumMap is Map
          ? MediaNormalizer.cleanTitle(albumMap['name']?.toString())
          : (isVideo ? 'Music Video' : 'Single');
      final albId = albumMap is Map
          ? AlbumResolver.sanitizeAlbumBrowseId(albumMap['id']?.toString())
          : null;
      tracks.add(
        Track(
          id: id.startsWith('yt-') ? id : 'yt-$id',
          title: isVideo
              ? MediaNormalizer.cleanVideoTitle(rawTitle, knownArtists: artist)
              : MediaNormalizer.cleanTitle(rawTitle),
          artist: artist.isNotEmpty ? artist : artistName,
          album: albName.isNotEmpty
              ? albName
              : (isVideo ? 'Music Video' : 'Single'),
          albumBrowseId: isVideo ? null : albId,
          coverUrl: MediaNormalizer.upgradeArtworkUrl(
            it['thumbnail']?.toString(),
            videoId: id.replaceFirst('yt-', ''),
          ),
          durationSeconds:
              (it['duration'] as num?)?.toInt() ?? (isVideo ? 240 : 210),
          source: 'youtube',
          isVideo: isVideo,
          year: it['year']?.toString(),
        ),
      );
    }
    return (items: tracks, continuation: res.continuation);
  }

  Future<({List<ArtistReleaseItem> items, String? continuation})>
  loadSectionReleases({
    String? browseId,
    String? params,
    String? continuation,
    String defaultType = 'Album',
  }) async {
    final res = await InnerTubeService.instance.getArtistSectionPage(
      browseId: browseId,
      params: params,
      continuation: continuation,
    );
    final items = <ArtistReleaseItem>[];
    for (final it in res.items) {
      final rawTitle = MediaNormalizer.cleanTitle(it['title']?.toString());
      final rawType = (it['albumType'] ?? '').toString().trim();
      final isSingleFlag =
          defaultType == 'Single' ||
          it['isSingle'] == true ||
          rawType.toLowerCase() == 'single' ||
          rawTitle.toLowerCase().endsWith('- single');
      items.add(
        ArtistReleaseItem(
          title: rawTitle.isNotEmpty ? rawTitle : defaultType,
          year: (it['year'] ?? it['subtitle'] ?? '').toString(),
          type: isSingleFlag
              ? 'Single'
              : (rawType.toLowerCase() == 'ep' ? 'EP' : defaultType),
          coverUrl: MediaNormalizer.upgradeArtworkUrl(
            it['thumbnail']?.toString(),
          ),
          browseId: (it['browseId'] ?? it['id'])?.toString(),
        ),
      );
    }
    return (items: items, continuation: res.continuation);
  }

  Future<({List<ArtistPlaylistItem> items, String? continuation})>
  loadSectionPlaylists({
    String? browseId,
    String? params,
    String? continuation,
    String defaultSubtitle = 'Playlist',
  }) async {
    final res = await InnerTubeService.instance.getArtistSectionPage(
      browseId: browseId,
      params: params,
      continuation: continuation,
    );
    final items = <ArtistPlaylistItem>[];
    for (final it in res.items) {
      final authorName = it['author'] is Map
          ? it['author']['name']?.toString()
          : null;
      items.add(
        ArtistPlaylistItem(
          title: MediaNormalizer.cleanTitle(it['title']?.toString()),
          coverUrl: MediaNormalizer.upgradeArtworkUrl(
            it['thumbnail']?.toString(),
          ),
          subtitle:
              it['subtitle']?.toString() ?? authorName ?? defaultSubtitle,
          browseId: (it['browseId'] ?? it['id'])?.toString(),
        ),
      );
    }
    return (items: items, continuation: res.continuation);
  }
}
