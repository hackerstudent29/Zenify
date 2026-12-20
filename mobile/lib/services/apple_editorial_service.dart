import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import 'country_service.dart';

enum AppleEditorialKind { hero, song, album, playlist, musicVideo, radio, exploreLink }

enum AppleEditorialSectionKind {
  hero,
  squareShelf,
  trackGrid,
  radioEpisodes,
  videoShelf,
  exploreLinks,
}

class AppleEditorialItem {
  const AppleEditorialItem({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.badge = '',
    this.description = '',
    this.artworkUrl = '',
    this.appleUrl = '',
    this.durationSeconds = 0,
    this.isExplicit = false,
  });

  final String id;
  final AppleEditorialKind kind;
  final String title;
  final String subtitle;
  final String badge;
  final String description;
  final String artworkUrl;
  final String appleUrl;
  final int durationSeconds;
  final bool isExplicit;

  Track toTrack() {
    final cleanArtist = normalizeCollectionSubtitle(subtitle, kind: kind);
    return Track(
      id: 'chart-apple-$id',
      title: title,
      artist: cleanArtist.isNotEmpty ? cleanArtist : 'Zenify Music',
      album: kind == AppleEditorialKind.album ? title : '',
      coverUrl: artworkUrl,
      durationSeconds: durationSeconds,
      source: 'apple_editorial',
      isVideo: kind == AppleEditorialKind.musicVideo,
    );
  }

  static String normalizeCollectionSubtitle(
    String raw, {
    AppleEditorialKind? kind,
  }) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    final isGeneric = trimmed.isEmpty ||
        lower == 'unknown artist' ||
        lower == 'various artists' ||
        lower == 'apple music' ||
        lower.startsWith('apple music ');
    if (isGeneric) return 'Zenify Music';
    return trimmed;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'subtitle': subtitle,
        'badge': badge,
        'description': description,
        'artworkUrl': artworkUrl,
        'appleUrl': appleUrl,
        'durationSeconds': durationSeconds,
        'isExplicit': isExplicit,
      };

  factory AppleEditorialItem.fromJson(Map<String, dynamic> j) {
    final kindName = j['kind']?.toString() ?? 'song';
    final kind = AppleEditorialKind.values
        .where((e) => e.name == kindName)
        .firstOrNull ??
        AppleEditorialKind.song;
    return AppleEditorialItem(
      id: j['id']?.toString() ?? '',
      kind: kind,
      title: j['title']?.toString() ?? '',
      subtitle: j['subtitle']?.toString() ?? '',
      badge: j['badge']?.toString() ?? '',
      description: j['description']?.toString() ?? '',
      artworkUrl: j['artworkUrl']?.toString() ?? '',
      appleUrl: j['appleUrl']?.toString() ?? '',
      durationSeconds: (j['durationSeconds'] as num?)?.toInt() ?? 0,
      isExplicit: j['isExplicit'] == true,
    );
  }
}

class AppleEditorialSection {
  const AppleEditorialSection({
    required this.id,
    required this.title,
    required this.items,
    this.isHero = false,
    this.sectionKind = AppleEditorialSectionKind.squareShelf,
  });

  final String id;
  final String title;
  final List<AppleEditorialItem> items;
  final bool isHero;
  final AppleEditorialSectionKind sectionKind;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'isHero': isHero,
        'sectionKind': sectionKind.name,
        'items': [for (final i in items) i.toJson()],
      };

  factory AppleEditorialSection.fromJson(Map<String, dynamic> j) {
    final skName = j['sectionKind']?.toString() ?? '';
    final isHero = j['isHero'] == true;
    final sectionKind = AppleEditorialSectionKind.values
        .where((e) => e.name == skName)
        .firstOrNull ??
        (isHero ? AppleEditorialSectionKind.hero : AppleEditorialSectionKind.squareShelf);
    return AppleEditorialSection(
      id: j['id']?.toString() ?? '',
      title: j['title']?.toString() ?? '',
      isHero: isHero,
      sectionKind: sectionKind,
      items: (j['items'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => AppleEditorialItem.fromJson(Map<String, dynamic>.from(m)))
          .where((it) => it.title.isNotEmpty)
          .toList(),
    );
  }
}

class AppleEditorialPage {
  const AppleEditorialPage({
    required this.countryCode,
    required this.sections,
    required this.fetchedAt,
  });

  final String countryCode;
  final List<AppleEditorialSection> sections;
  final DateTime fetchedAt;

  bool get isEmpty => sections.isEmpty;
}

/// Parses Apple Music's public web pages (`<script id="serialized-server-data">`)
/// without requiring MusicKit keys or authentication.
class AppleCatalogPageParser {
  static final RegExp _scriptRe = RegExp(
    r'<script[^>]*\bid=["\x27]serialized-server-data["\x27][^>]*>([\s\S]*?)<\/script>',
    caseSensitive: false,
  );

  static String formatArtworkUrl(
    dynamic artwork, {
    bool isHero = false,
    bool isVideo = false,
  }) {
    if (artwork is String) return artwork;
    if (artwork is! Map) return '';
    final dict = artwork['dictionary'] is Map ? artwork['dictionary'] as Map : artwork;
    final tpl = (dict['template'] ?? dict['url'] ?? artwork['template'] ?? artwork['url'] ?? '')
        .toString()
        .trim();
    if (tpl.isEmpty) return '';
    final crop = (dict['defaultCropCode'] ?? 'bb').toString().trim();
    final w = isHero ? '1200' : (isVideo ? '960' : '1000');
    final h = isHero ? '675' : (isVideo ? '540' : '1000');
    return tpl
        .replaceAll('{w}', w)
        .replaceAll('{h}', h)
        .replaceAll('{f}', 'jpg')
        .replaceAll('{c}', crop.isEmpty ? 'bb' : crop);
  }

  static AppleEditorialSectionKind _resolveSectionKind(
    String itemKind,
    String id,
  ) {
    if (id.toLowerCase().contains('hero') ||
        itemKind.contains('flowcase') ||
        itemKind.contains('hero')) {
      return AppleEditorialSectionKind.hero;
    }
    if (itemKind == 'tracklockup') return AppleEditorialSectionKind.trackGrid;
    if (itemKind == 'horizontallockup') {
      return AppleEditorialSectionKind.radioEpisodes;
    }
    if (itemKind == 'verticalvideolockup') {
      return AppleEditorialSectionKind.videoShelf;
    }
    if (itemKind == 'linkcomponentmodel') {
      return AppleEditorialSectionKind.exploreLinks;
    }
    return AppleEditorialSectionKind.squareShelf;
  }

  static bool _isExcludedSectionTitle(String title) {
    final t = title.toLowerCase().replaceAll('’', "'").trim();
    return t.contains('dj mixes') ||
        t == 'only on apple music' ||
        t.startsWith("everyone's listening to");
  }

  static List<AppleEditorialSection> parseSections(String html) {
    final match = _scriptRe.firstMatch(html);
    if (match == null) return const [];
    final rawJson = match.group(1)?.trim() ?? '';
    if (rawJson.isEmpty) return const [];

    dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      return const [];
    }

    final sections = <AppleEditorialSection>[];
    final seenKeys = <String>{};

    void walkSections(dynamic node) {
      if (node is List) {
        for (final el in node) {
          walkSections(el);
        }
        return;
      }
      if (node is! Map) return;

      final itemsList = node['items'];
      final itemKind = (node['itemKind'] ?? '').toString().toLowerCase();
      if (itemsList is List &&
          itemsList.isNotEmpty &&
          itemKind != 'headercomponentmodel' &&
          itemKind != 'spacer' &&
          itemKind != 'bubblelockup' &&
          itemKind != 'containerdetailheaderlockup' &&
          itemKind != 'containerdetailtracklistfooterlockup') {
        final header = node['header'];
        final headerItem = header is Map ? header['item'] : null;
        final rawTitle = (node['title'] ??
                (headerItem is Map
                    ? (headerItem['titleLink'] is Map
                        ? headerItem['titleLink']['title']
                        : headerItem['title'])
                    : null) ??
                (header is Map ? header['title'] : null) ??
                '')
            .toString()
            .trim();
        final id = (node['id'] ?? rawTitle).toString().trim();
        final sectionKind = _resolveSectionKind(itemKind, id);
        final sectionIsHero = sectionKind == AppleEditorialSectionKind.hero;

        final parsedItems = <AppleEditorialItem>[];
        final seenItemIds = <String>{};

        for (final rawItem in itemsList) {
          final parsed = _parseItem(
            rawItem,
            forceHero: sectionIsHero,
            sectionKind: sectionKind,
          );
          if (parsed != null &&
              seenItemIds.add('${parsed.kind.name}:${parsed.id}:${parsed.title}')) {
            parsedItems.add(parsed);
          }
        }

        if (parsedItems.isNotEmpty) {
          final isHero =
              sectionIsHero || parsedItems.every((e) => e.kind == AppleEditorialKind.hero);
          final title = rawTitle.isNotEmpty
              ? rawTitle
              : (isHero ? 'Featured' : 'Highlights');
          final dedupeKey = rawTitle.isNotEmpty
              ? 'title:${title.toLowerCase()}'
              : 'id:${id.isNotEmpty ? id : '$itemKind:${sections.length}'}';
          if (!_isExcludedSectionTitle(title) && seenKeys.add(dedupeKey)) {
            sections.add(
              AppleEditorialSection(
                id: id.isEmpty ? dedupeKey : id,
                title: title,
                items: parsedItems,
                isHero: isHero,
                sectionKind: sectionKind,
              ),
            );
          }
        }
      }

      for (final val in node.values) {
        if (val is Map || val is List) {
          walkSections(val);
        }
      }
    }

    walkSections(decoded);
    return sections;
  }

  static ({
    String title,
    String curator,
    String updatedText,
    String description,
    String artworkUrl,
    String videoUrl,
    List<AppleEditorialItem> tracks,
  }) parsePlaylistDetails(String html) {
    final match = _scriptRe.firstMatch(html);
    if (match == null) {
      return (
        title: '',
        curator: 'Zenify Music',
        updatedText: '',
        description: '',
        artworkUrl: '',
        videoUrl: '',
        tracks: const [],
      );
    }
    final rawJson = match.group(1)?.trim() ?? '';
    if (rawJson.isEmpty) {
      return (
        title: '',
        curator: 'Zenify Music',
        updatedText: '',
        description: '',
        artworkUrl: '',
        videoUrl: '',
        tracks: const [],
      );
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      return (
        title: '',
        curator: 'Zenify Music',
        updatedText: '',
        description: '',
        artworkUrl: '',
        videoUrl: '',
        tracks: const [],
      );
    }

    var plTitle = '';
    var plUpdated = '';
    var plDesc = '';
    var plArt = '';
    var plVideo = '';

    String pickVideoUrl(dynamic node) {
      if (node is! Map) return '';
      for (final key in const [
        'motionDetailTall',
        'motionTallVideo3x4',
        'motionDetailSquare',
        'motionSquareVideo1x1',
        'motionDetailWide',
      ]) {
        final v = node[key];
        if (v is Map) {
          final u = (v['video'] ?? v['url'] ?? '').toString().trim();
          if (u.startsWith('https://') && u.contains('.m3u8')) return u;
        }
      }
      final direct = (node['video'] ?? '').toString().trim();
      if (direct.startsWith('https://') && direct.contains('.m3u8')) {
        return direct;
      }
      return '';
    }

    void findHeader(dynamic node) {
      if (node is List) {
        for (final e in node) {
          findHeader(e);
        }
        return;
      }
      if (node is! Map) return;
      final itemKind = (node['itemKind'] ?? '').toString().toLowerCase();
      if (itemKind == 'containerdetailheaderlockup' &&
          node['items'] is List &&
          (node['items'] as List).isNotEmpty) {
        final h = (node['items'] as List).first;
        if (h is Map) {
          plTitle = (h['title'] ?? plTitle).toString().trim();
          plUpdated = (h['quaternaryTitle'] ?? plUpdated).toString().trim();
          final art = formatArtworkUrl(
            h['tallArtwork'] ?? h['artwork'],
            isHero: true,
          );
          if (art.isNotEmpty) plArt = art;
          if (plVideo.isEmpty) {
            final ev = h['editorialVideo'] ?? h['motionArtwork'];
            plVideo = pickVideoUrl(ev);
          }
          if (plVideo.isEmpty) {
            plVideo = pickVideoUrl(h);
          }
        }
      }
      if (itemKind == 'containerdetailtracklistfooterlockup' &&
          node['items'] is List &&
          (node['items'] as List).isNotEmpty) {
        final f = (node['items'] as List).first;
        if (f is Map) {
          final d = f['description'];
          final desc = (d is String
                  ? d
                  : d is Map
                      ? (d['standard'] ?? d['short'] ?? '')
                      : '')
              .toString()
              .trim();
          if (desc.isNotEmpty) plDesc = desc;
        }
      }
      for (final v in node.values) {
        if (v is Map || v is List) findHeader(v);
      }
    }

    findHeader(decoded);
    final tracks = parsePlaylistTracks(html);
    return (
      title: plTitle,
      curator: 'Zenify Music',
      updatedText: plUpdated,
      description: plDesc,
      artworkUrl: plArt,
      videoUrl: plVideo,
      tracks: tracks,
    );
  }

  static List<AppleEditorialItem> parsePlaylistTracks(String html) {
    final sections = parseSections(html);
    final tracks = <AppleEditorialItem>[];
    final seen = <String>{};
    for (final s in sections) {
      for (final it in s.items) {
        if ((it.kind == AppleEditorialKind.song ||
                it.kind == AppleEditorialKind.musicVideo) &&
            seen.add('${it.title.toLowerCase()}|${it.subtitle.toLowerCase()}')) {
          tracks.add(it);
        }
      }
    }
    return tracks;
  }

  static AppleEditorialItem? _parseItem(
    dynamic raw, {
    bool forceHero = false,
    AppleEditorialSectionKind sectionKind = AppleEditorialSectionKind.squareShelf,
  }) {
    if (raw is! Map) return null;
    final content = raw['contentDescriptor'] is Map
        ? raw['contentDescriptor'] as Map
        : raw;
    final identifiers = content['identifiers'] is Map
        ? content['identifiers'] as Map
        : null;
    final id = (identifiers?['storeAdamID'] ??
            content['id'] ??
            raw['id'] ??
            '')
        .toString()
        .trim();

    final segueDesc = raw['segue'] is Map && raw['segue']['destination'] is Map
        ? raw['segue']['destination']['contentDescriptor']
        : null;
    final url = (content['url'] ??
            raw['url'] ??
            (segueDesc is Map ? segueDesc['url'] : null) ??
            raw['action']?['url'] ??
            '')
        .toString()
        .trim();

    var title = (raw['title'] ??
            raw['headline'] ??
            raw['name'] ??
            raw['primaryTitle'] ??
            '')
        .toString()
        .trim();
    if (title.isEmpty && raw['titleLinks'] is List) {
      final tLinks = raw['titleLinks'] as List;
      for (final link in tLinks) {
        if (link is Map) {
          final t = (link['title'] ?? '').toString().trim();
          if (t.isNotEmpty) {
            title = t;
            break;
          }
        }
      }
    }
    if (title.isEmpty) return null;

    var subtitle = '';
    final subLinks = raw['subtitleLinks'];
    if (subLinks is List && subLinks.isNotEmpty) {
      subtitle = subLinks
          .whereType<Map>()
          .map((e) => (e['title'] ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .join(', ');
    }
    if (subtitle.isEmpty) {
      subtitle = (raw['subtitle'] ??
              raw['artistName'] ??
              raw['curatorName'] ??
              raw['secondaryTitle'] ??
              '')
          .toString()
          .trim();
    }

    final badge = (raw['heading'] ??
            raw['overline'] ??
            raw['badge'] ??
            raw['editorialNotes']?['short'] ??
            '')
        .toString()
        .trim();

    final rawDesc = raw['description'];
    final description = (rawDesc is String
            ? rawDesc
            : rawDesc is Map
                ? (rawDesc['standard'] ?? rawDesc['short'] ?? '')
                : '')
        .toString()
        .trim();

    final rawKind = (content['kind'] ?? raw['kind'] ?? raw['itemKind'] ?? '')
        .toString()
        .toLowerCase();
    if (rawKind == 'artist' || url.contains('/artist/')) {
      return null;
    }

    final isHero = forceHero ||
        raw['heroArtwork'] != null ||
        rawKind.contains('hero') ||
        rawKind.contains('flowcase');

    final isVideoShelf = sectionKind == AppleEditorialSectionKind.videoShelf;
    final artwork = formatArtworkUrl(
      raw['artwork'] ?? raw['heroArtwork'] ?? raw['image'],
      isHero: isHero,
      isVideo: isVideoShelf,
    );
    if (artwork.isEmpty &&
        sectionKind != AppleEditorialSectionKind.exploreLinks) {
      return null;
    }

    final AppleEditorialKind kind;
    if (sectionKind == AppleEditorialSectionKind.exploreLinks) {
      kind = AppleEditorialKind.exploreLink;
    } else if (isHero) {
      kind = AppleEditorialKind.hero;
    } else if (rawKind.contains('radio') || url.contains('/station/')) {
      kind = AppleEditorialKind.radio;
    } else if (rawKind.contains('video') || url.contains('/music-video/')) {
      kind = AppleEditorialKind.musicVideo;
    } else if (rawKind.contains('playlist') || url.contains('/playlist/')) {
      kind = AppleEditorialKind.playlist;
    } else if (rawKind.contains('album') ||
        (url.contains('/album/') && !url.contains('?i='))) {
      kind = AppleEditorialKind.album;
    } else {
      kind = AppleEditorialKind.song;
    }

    final rawDurInMillis = (raw['durationInMillis'] as num?)?.toInt();
    final rawDur = (raw['duration'] as num?)?.toInt() ?? 0;
    final durationMs = rawDurInMillis ?? (rawDur > 3600 ? rawDur : rawDur * 1000);

    final isCollection = kind == AppleEditorialKind.playlist ||
        kind == AppleEditorialKind.hero ||
        kind == AppleEditorialKind.radio;
    final cleanSubtitle = isCollection ||
            subtitle.isEmpty ||
            subtitle.toLowerCase() == 'unknown artist' ||
            subtitle.toLowerCase() == 'various artists'
        ? AppleEditorialItem.normalizeCollectionSubtitle(subtitle, kind: kind)
        : subtitle;

    return AppleEditorialItem(
      id: id.isEmpty ? title.hashCode.toString() : id,
      kind: kind,
      title: title,
      subtitle: cleanSubtitle,
      badge: badge,
      description: description,
      artworkUrl: artwork,
      appleUrl: url,
      durationSeconds: durationMs > 0 ? (durationMs / 1000).round() : 0,
      isExplicit: raw['isExplicit'] == true ||
          raw['showExplicitBadge'] == true ||
          raw['contentRating']?.toString().toLowerCase() == 'explicit',
    );
  }
}

/// Levyra-style Apple Music editorial & charts repository with:
/// - 6 hour fresh cache
/// - 7 day stale cache fallback
/// - 6 MiB response cap
/// - Request deduplication & HTTP 429 backoff
class AppleEditorialService {
  AppleEditorialService._();
  static final AppleEditorialService instance = AppleEditorialService._();

  static const Duration _freshTtl = Duration(hours: 6);
  static const Duration _staleTtl = Duration(days: 7);
  static const int _maxBytes = 6 * 1024 * 1024;
  static const String _prefsPrefix = 'zenify_apple_editorial_v5_';

  final Map<String, AppleEditorialPage> _memCache = {};
  final Map<String, Future<AppleEditorialPage?>> _inFlight = {};
  final Map<String, List<AppleEditorialItem>> _playlistMemCache = {};
  DateTime? _backoffUntil;

  void clearMemoryCache() {
    _memCache.clear();
    _playlistMemCache.clear();
  }

  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  /// Well-known public Apple Music daily chart playlists (used as quick-access
  /// pills alongside dynamically parsed editorial sections).
  static List<AppleEditorialItem> defaultChartPlaylists(String countryCode) {
    final cc = countryCode.toLowerCase();
    return [
      const AppleEditorialItem(
        id: 'pl.d25f5d1181894928af76c85c967f8f31',
        kind: AppleEditorialKind.playlist,
        title: 'Top 100: Global',
        subtitle: 'Zenify Music · Daily Chart',
        artworkUrl:
            'https://is1-ssl.mzstatic.com/image/thumb/Features126/v4/54/04/a2/5404a2b6-9c25-937e-f8d2-a40a7c148b78/mza_11367387148528426707.png/1000x1000bb.jpg',
        appleUrl:
            'https://music.apple.com/us/playlist/top-100-global/pl.d25f5d1181894928af76c85c967f8f31',
      ),
      if (cc == 'in') ...[
        const AppleEditorialItem(
          id: 'pl.c0e98d2423e54c39b3df955c24df3cc5',
          kind: AppleEditorialKind.playlist,
          title: 'Top 100: India',
          subtitle: 'Zenify Music · Daily Chart',
          artworkUrl:
              'https://is1-ssl.mzstatic.com/image/thumb/Features126/v4/7b/56/94/7b56947c-1a2c-a6bb-3672-4a2b761b1cf6/mza_5652796601980425803.png/1000x1000bb.jpg',
          appleUrl:
              'https://music.apple.com/in/playlist/top-100-india/pl.c0e98d2423e54c39b3df955c24df3cc5',
        ),
        const AppleEditorialItem(
          id: 'pl.db537759ae3341eaa600bc5482209f7c',
          kind: AppleEditorialKind.playlist,
          title: 'Top 25: Mumbai',
          subtitle: 'Zenify Music · City Chart',
          artworkUrl:
              'https://is1-ssl.mzstatic.com/image/thumb/Features116/v4/19/1a/b4/191ab4c5-5802-3669-279e-9c74746aa1db/mza_6220144969738712990.png/1000x1000bb.jpg',
          appleUrl:
              'https://music.apple.com/in/playlist/top-25-mumbai/pl.db537759ae3341eaa600bc5482209f7c',
        ),
        const AppleEditorialItem(
          id: 'pl.8f35027eb4f5434691799f18390d885f',
          kind: AppleEditorialKind.playlist,
          title: 'Top 25: Delhi',
          subtitle: 'Zenify Music · City Chart',
          appleUrl:
              'https://music.apple.com/in/playlist/top-25-delhi/pl.8f35027eb4f5434691799f18390d885f',
        ),
        const AppleEditorialItem(
          id: 'pl.d77516976c03485186561deba65ef931',
          kind: AppleEditorialKind.playlist,
          title: 'Top 25: Bengaluru',
          subtitle: 'Zenify Music · City Chart',
          appleUrl:
              'https://music.apple.com/in/playlist/top-25-bengaluru/pl.d77516976c03485186561deba65ef931',
        ),
      ],
    ];
  }

  Future<AppleEditorialPage?> fetchNewPage({bool forceRefresh = false}) {
    final cc = CountryService.instance.currentCode.trim().toLowerCase();
    final country = cc.length == 2 ? cc : 'in';

    if (!forceRefresh) {
      final mem = _memCache[country];
      if (mem != null && DateTime.now().difference(mem.fetchedAt) < _freshTtl) {
        return Future.value(mem);
      }
    }

    if (_inFlight.containsKey(country)) {
      return _inFlight[country]!;
    }

    final future = _loadEditorialPage(country, forceRefresh: forceRefresh);
    _inFlight[country] = future;
    return future.whenComplete(() => _inFlight.remove(country));
  }

  Future<AppleEditorialPage?> _loadEditorialPage(
    String country, {
    required bool forceRefresh,
  }) async {
    AppleEditorialPage? staleDisk;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsPrefix$country');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final ts = (decoded['fetchedAt'] as num?)?.toInt() ?? 0;
          final fetchedAt = DateTime.fromMillisecondsSinceEpoch(ts);
          final age = DateTime.now().difference(fetchedAt);
          final sections = (decoded['sections'] as List? ?? const [])
              .whereType<Map>()
              .map((m) => AppleEditorialSection.fromJson(Map<String, dynamic>.from(m)))
              .where((s) => s.items.isNotEmpty)
              .toList();
          if (sections.isNotEmpty && age < _staleTtl) {
            staleDisk = AppleEditorialPage(
              countryCode: country,
              sections: sections,
              fetchedAt: fetchedAt,
            );
            if (!forceRefresh && age < _freshTtl) {
              _memCache[country] = staleDisk;
              return staleDisk;
            }
          }
        }
      }
    } catch (_) {}

    if (_backoffUntil != null && DateTime.now().isBefore(_backoffUntil!)) {
      return staleDisk;
    }

    try {
      final htmlResults = await Future.wait([
        _fetchHtml('https://music.apple.com/$country/new'),
        _fetchHtml('https://music.apple.com/$country/new/top-charts'),
      ]);

      final combined = <AppleEditorialSection>[];
      final seenTitles = <String>{};
      for (final html in htmlResults) {
        if (html == null) continue;
        final parsed = await compute(AppleCatalogPageParser.parseSections, html);
        for (final sec in parsed) {
          if (seenTitles.add(sec.title.toLowerCase())) {
            combined.add(sec);
          }
        }
      }

      if (combined.isNotEmpty) {
        final page = AppleEditorialPage(
          countryCode: country,
          sections: combined,
          fetchedAt: DateTime.now(),
        );
        _memCache[country] = page;
        unawaited(
          SharedPreferences.getInstance()
              .then((prefs) => prefs.setString(
                    '$_prefsPrefix$country',
                    jsonEncode({
                      'fetchedAt': page.fetchedAt.millisecondsSinceEpoch,
                      'sections': [for (final s in combined) s.toJson()],
                    }),
                  ))
              .catchError((_) => false),
        );
        return page;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AppleEditorialService] fetch failed: $e');
      }
    }

    return staleDisk;
  }

  Future<({
    String title,
    String curator,
    String updatedText,
    String description,
    String artworkUrl,
    String videoUrl,
    List<AppleEditorialItem> tracks,
  })> fetchPlaylistDetails(String appleUrl) async {
    final cleanUrl = appleUrl.trim();
    if (cleanUrl.isEmpty) {
      return (
        title: '',
        curator: 'Zenify Music',
        updatedText: '',
        description: '',
        artworkUrl: '',
        videoUrl: '',
        tracks: const <AppleEditorialItem>[],
      );
    }
    final html = await _fetchHtml(cleanUrl);
    if (html == null) {
      return (
        title: '',
        curator: 'Zenify Music',
        updatedText: '',
        description: '',
        artworkUrl: '',
        videoUrl: '',
        tracks: const <AppleEditorialItem>[],
      );
    }
    return compute(AppleCatalogPageParser.parsePlaylistDetails, html);
  }

  Future<List<AppleEditorialItem>> fetchPlaylistTracks(String appleUrl) async {
    final cleanUrl = appleUrl.trim();
    if (cleanUrl.isEmpty) return const [];
    final cached = _playlistMemCache[cleanUrl];
    if (cached != null && cached.isNotEmpty) return cached;

    final html = await _fetchHtml(cleanUrl);
    if (html == null) return const [];
    final parsed = await compute(AppleCatalogPageParser.parsePlaylistTracks, html);
    if (parsed.isNotEmpty) {
      _playlistMemCache[cleanUrl] = parsed;
    }
    return parsed;
  }

  Future<String?> _fetchHtml(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.isScheme('https') || !uri.host.endsWith('apple.com')) {
      return null;
    }
    try {
      final res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 429) {
        _backoffUntil = DateTime.now().add(const Duration(minutes: 10));
        return null;
      }
      if (res.statusCode != 200 || res.bodyBytes.length > _maxBytes) {
        return null;
      }
      return utf8.decode(res.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }
}
