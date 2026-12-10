import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/widgets/album_playlist_cards.dart';
import '../../data/datasources/catalog_datasource.dart';
import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/media_card.dart';
import '../../design_system/widgets/monogram_avatar.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/section_header.dart';
import '../../design_system/widgets/spring_kit.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_search_field.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/zen.dart';
import '../../models/artist_ref.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/country_service.dart';
import '../../services/innertube_transport.dart';
import '../../services/library_store.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../services/search_nav.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';
import '../details/album_screen.dart';
import '../details/artist_screen.dart';
import '../details/category_screen.dart';
import '../player/player_shell.dart';
import '../profile/profile_screen.dart';
import 'search_data_service.dart';
import 'search_models.dart';
import 'search_ranker.dart';

// ── Apple-Music style tokens ─────────────────────────────────────────────────

const Color _kBlue = Color(0xFF0A84FF);
const Color _kRed = Color(0xFFFF453A);

/// Grey text appended after the typed query, e.g. "anirudh in Zenify".
const double _kSearchFieldHeight = ZenSearchField.height;
const double _kResultArt = 56.0;
const double _kResultRow = 75.0;
const double _kResultTitle = 17.0;
const double _kResultSubtitle = 13.5;

const double _kTabsH = 48.0; // pinned tab strip height

// ── Typography ───────────────────────────────────────────────────────────────

TextStyle _displayStyle({
  double fontSize = 20,
  FontWeight fontWeight = FontWeight.w700,
  Color color = AppColors.textPrimary,
  double? letterSpacing,
  double? height,
}) {
  return TextStyle(
    fontFamily: 'SF Pro',
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing ?? 0,
    height: height,
  );
}

const String _kMetaKey = 'search_recent_meta_v1';

class _RecentMeta {
  const _RecentMeta({
    required this.kind,
    required this.title,
    required this.sub,
    required this.rawSub,
    required this.image,
    this.browseId,
    this.id,
    this.durationSeconds,
  });
  final String kind, title, sub, rawSub, image;
  final String? browseId;
  final String? id;
  final int? durationSeconds;

  Map<String, dynamic> toJson() => {
    'k': kind,
    't': title,
    's': sub,
    'r': rawSub,
    'i': image,
    'b': browseId,
    if (id != null) 'id': id,
    if (durationSeconds != null) 'd': durationSeconds,
  };

  factory _RecentMeta.fromJson(Map<String, dynamic> j) => _RecentMeta(
    kind: j['k'] as String? ?? '',
    title: j['t'] as String? ?? '',
    sub: j['s'] as String? ?? '',
    rawSub: j['r'] as String? ?? '',
    image: j['i'] as String? ?? '',
    browseId: j['b'] as String?,
    id: j['id'] as String?,
    durationSeconds: j['d'] as int?,
  );

  static _RecentMeta? from(SearchItem it, String sub, String image) {
    final kind = switch (it) {
      SearchSongItem _ => 'song',
      SearchArtistItem _ => 'artist',
      SearchAlbumItem _ => 'album',
      SearchPlaylistItem _ => 'playlist',
      SearchVideoItem _ => 'video',
      _ => '',
    };
    if (kind.isEmpty) return null;
    final String? browseId = switch (it) {
      SearchArtistItem a => a.browseId,
      SearchAlbumItem a => a.browseId,
      SearchPlaylistItem p => p.browseId,
      _ => null,
    };
    final String? id = switch (it) {
      SearchSongItem s => s.id,
      SearchVideoItem v => v.videoId,
      _ => null,
    };
    final int? duration = switch (it) {
      SearchSongItem s => s.durationSeconds,
      SearchVideoItem v => v.toTrack().durationSeconds,
      _ => null,
    };
    return _RecentMeta(
      kind: kind,
      title: it.title,
      sub: sub,
      rawSub: it.subtitle,
      image: image,
      browseId: browseId,
      id: id,
      durationSeconds: duration,
    );
  }
}

TextStyle _bodyStyle({
  double fontSize = 14,
  FontWeight fontWeight = FontWeight.w500,
  Color color = AppColors.textSecondary,
  double? letterSpacing,
  double? height,
}) {
  return TextStyle(
    fontFamily: 'SF Pro',
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing ?? -0.1,
    height: height,
  );
}

// ── Helpers ──────────────────────────────────────────────────────────────────

SearchResult _emptyResult() => SearchResult(
  originalQuery: '',
  intent: const SearchIntent(
    originalQuery: '',
    normalizedQuery: '',
    entityText: '',
  ),
);

/// Removes filler such as "Unknown artist", "Artist", "Song", "Single".
String _cleanSub(String? s) {
  if (s == null || s.trim().isEmpty) return '';
  const bad = {
    'unknown artist',
    'unknown',
    'artist',
    'artists',
    'song',
    'songs',
    'video',
    'videos',
    'single',
    'album',
    'playlist',
    'ep',
  };
  final parts = s
      .split(RegExp(r'\s*[·•|]\s*'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty && !bad.contains(e.toLowerCase()))
      .toList();
  return parts.join(' · ');
}

String _albumSub(SearchAlbumItem a) {
  final parts = <String>[
    if (_cleanSub(a.subtitle).isNotEmpty) _cleanSub(a.subtitle),
    if (a.year != null) '${a.year}',
  ];
  return parts.join(' · ');
}

String _playlistSub(SearchPlaylistItem p) {
  final author = p.author;
  if (author != null && author.isNotEmpty) return author;
  final sub = _cleanSub(p.subtitle);
  if (sub.isNotEmpty) return sub;
  return p.songCountText ?? '';
}

String _videoMeta(SearchVideoItem v) {
  final channel = v.channel;
  final views = v.viewCountText;
  return [
    if (channel != null && channel.isNotEmpty) channel,
    if (views != null && views.isNotEmpty) views,
  ].join(' · ');
}

String _typeLabel(SearchItem it) => switch (it) {
  SearchSongItem _ => 'Song',
  SearchArtistItem _ => 'Artist',
  SearchAlbumItem a =>
    (a.albumType.toLowerCase() == 'single' ||
            AlbumResolver.isSingleReleaseTitle(a.title))
        ? 'Single'
        : (a.albumType.toLowerCase() == 'ep' ? 'EP' : 'Album'),
  SearchPlaylistItem _ => 'Playlist',
  SearchVideoItem _ => 'Music Video',
  _ => '',
};

/// "Song • Anirudh Ravichander", "Artist", "Album • Name • 2024" …
String _typeSub(SearchItem it) {
  final sub = switch (it) {
    SearchSongItem s => _cleanSub(s.subtitle),
    SearchArtistItem _ => '',
    SearchAlbumItem a => _albumSub(a),
    SearchPlaylistItem p => _playlistSub(p),
    SearchVideoItem v => _videoMeta(v),
    _ => _cleanSub(it.subtitle),
  };
  final label = _typeLabel(it);
  if (label.isEmpty) return sub;
  return sub.isEmpty ? label : '$label • $sub';
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// 0..1 confidence that [title] (+ [secondary]) is what [q] is looking for.
double _matchScore(String q, String title, String secondary) {
  final t = _norm(title);
  if (q.isEmpty || t.isEmpty) return 0;
  if (t == q) return 1.0;
  double best = 0;
  if (t.startsWith(q)) {
    best = 0.78 + 0.18 * (q.length / t.length);
  } else if (t.length >= 3 && q.startsWith(t)) {
    best = 0.74;
  } else if (t.contains(q)) {
    best = 0.58;
  }
  final qTokens = q.split(' ');
  final hay = '$t ${_norm(secondary)}'.split(' ').toSet();
  final hit = qTokens
      .where(
        (w) =>
            hay.contains(w) ||
            (w.length >= 3 && hay.any((h) => h.startsWith(w))),
      )
      .length;
  final cov = hit / qTokens.length;
  final tTokens = t.split(' ');
  final titleHit = tTokens.where(qTokens.contains).length / tTokens.length;
  if (cov >= 1) {
    best = math.max(best, 0.5 + 0.3 * titleHit);
  } else {
    best = math.max(best, cov * 0.45);
  }
  return best.clamp(0.0, 1.0);
}

class _TopCand {
  const _TopCand(this.item, this.score);
  final SearchItem item;
  final double score;
}

// ── Text controller that renders a grey " in Zenify" after the query ─────────

class _SuffixController extends TextEditingController {
  String suffix = '';
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = super.buildTextSpan(
      context: context,
      style: style,
      withComposing: withComposing,
    );
    final composing = value.composing;
    if (suffix.isEmpty ||
        text.isEmpty ||
        (composing.isValid && !composing.isCollapsed)) {
      return base;
    }
    return TextSpan(
      style: style,
      children: [
        base,
        TextSpan(
          text: suffix,
          style: style?.copyWith(color: AppColors.textTertiary),
        ),
      ],
    );
  }
}

// ── Spring curve ─────────────────────────────────────────────────────────────

class _SpringCurve extends Curve {
  const _SpringCurve([this.spring = Springs.smooth]);
  final SpringDescription spring;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    final sim = SpringSimulation(spring, 0.0, 1.0, 0.0);
    return sim.x(t * 0.55).clamp(0.0, 1.06);
  }
}

// ── Horizontal snap physics ──────────────────────────────────────────────────

class _SearchSnapPhysics extends ScrollPhysics {
  const _SearchSnapPhysics({required this.itemExtent, super.parent});

  final double itemExtent;

  @override
  _SearchSnapPhysics applyTo(ScrollPhysics? ancestor) {
    return _SearchSnapPhysics(
      itemExtent: itemExtent,
      parent: buildParent(ancestor),
    );
  }

  double _targetPixels(
    ScrollMetrics position,
    Tolerance tolerance,
    double velocity,
  ) {
    double page = position.pixels / itemExtent;
    if (velocity < -tolerance.velocity) {
      page -= 0.45;
    } else if (velocity > tolerance.velocity) {
      page += 0.45;
    }
    final target = page.roundToDouble() * itemExtent;
    return target.clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final target = _targetPixels(position, tolerance, velocity);
    if ((target - position.pixels).abs() < 0.5 && velocity.abs() < 50) {
      return null;
    }
    return ScrollSpringSimulation(
      Springs.snappy,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

// ── Category / trending specs ────────────────────────────────────────────────

/// mesh   = animated mesh gradient with floating covers (original cards)
/// poster = flat colour + duotone photo (Apple Music style)
/// bars   = olive "Charts" equalizer wall
/// sing   = spotlight + microphone
enum _TileKind { mesh, poster, bars, sing }

class _SearchCategorySpec {
  const _SearchCategorySpec({
    required this.title,
    required this.query,
    required this.colors,
    required this.icon,
    this.kind = _TileKind.poster,
    this.artist,
  });

  final String title;
  final String query;
  final List<Color> colors;
  final IconData icon;
  final _TileKind kind;
  final String? artist;
}

const List<_SearchCategorySpec> _kSearchCategories = [
  // ── Apple Music style tiles ──
  _SearchCategorySpec(
    title: 'Radio',
    query: 'Top radio hits',
    colors: [Color(0xFFFF0A3C), Color(0xFF9B0A24)],
    icon: CupertinoIcons.dot_radiowaves_left_right,
    kind: _TileKind.poster,
    artist: 'The Weeknd',
  ),
  _SearchCategorySpec(
    title: 'Bollywood',
    query: 'Bollywood hits',
    colors: [Color(0xFFA77CF0), Color(0xFF5B3A9E)],
    icon: CupertinoIcons.music_note_2,
    kind: _TileKind.poster,
    artist: 'Arijit Singh',
  ),
  _SearchCategorySpec(
    title: 'Tamil',
    query: 'Tamil songs latest',
    colors: [Color(0xFF8E5BB5), Color(0xFF4A2A6B)],
    icon: CupertinoIcons.music_mic,
    kind: _TileKind.poster,
    artist: 'Anirudh Ravichander',
  ),
  _SearchCategorySpec(
    title: 'Punjabi',
    query: 'Punjabi hits',
    colors: [Color(0xFF8E5BB5), Color(0xFF4A2A6B)],
    icon: CupertinoIcons.music_note,
    kind: _TileKind.poster,
    artist: 'Diljit Dosanjh',
  ),
  _SearchCategorySpec(
    title: 'Pop',
    query: 'Pop hits',
    colors: [Color(0xFFFA233B), Color(0xFFA61224)],
    icon: CupertinoIcons.music_note_2,
    kind: _TileKind.poster,
    artist: 'Taylor Swift',
  ),
  _SearchCategorySpec(
    title: 'Telugu',
    query: 'Telugu hits',
    colors: [Color(0xFFA77CF0), Color(0xFF5B3A9E)],
    icon: CupertinoIcons.music_note_list,
    kind: _TileKind.poster,
    artist: 'Sid Sriram',
  ),
  _SearchCategorySpec(
    title: 'Charts',
    query: 'Top charts hits',
    colors: [Color(0xFF7A7A12), Color(0xFF2E2E06)],
    icon: CupertinoIcons.chart_bar_alt_fill,
    kind: _TileKind.bars,
  ),
  _SearchCategorySpec(
    title: 'Sing',
    query: 'Karaoke sing along hits',
    colors: [Color(0xFFFF4D5E), Color(0xFFD62A45)],
    icon: CupertinoIcons.mic_fill,
    kind: _TileKind.sing,
  ),
  _SearchCategorySpec(
    title: 'Spatial Audio',
    query: 'Dolby Atmos spatial audio',
    colors: [Color(0xFFFF0A3C), Color(0xFF9B0A24)],
    icon: CupertinoIcons.waveform,
    kind: _TileKind.poster,
    artist: 'Billie Eilish',
  ),
  _SearchCategorySpec(
    title: 'Indian Independent',
    query: 'Indian indie music',
    colors: [Color(0xFF14C8A0), Color(0xFF0A6B58)],
    icon: CupertinoIcons.guitars,
    kind: _TileKind.poster,
    artist: 'Prateek Kuhad',
  ),
  _SearchCategorySpec(
    title: 'DJ Mixes',
    query: 'DJ mix',
    colors: [Color(0xFF1FD36B), Color(0xFF0B7A3C)],
    icon: CupertinoIcons.headphones,
    kind: _TileKind.poster,
    artist: 'Calvin Harris',
  ),
  _SearchCategorySpec(
    title: 'Malayalam',
    query: 'Malayalam hits',
    colors: [Color(0xFF8E5BB5), Color(0xFF4A2A6B)],
    icon: CupertinoIcons.music_note_2,
    kind: _TileKind.poster,
    artist: 'Vineeth Sreenivasan',
  ),
  // ── Original cards ──
  _SearchCategorySpec(
    title: 'Hip-Hop',
    query: 'Hip-Hop rap hits',
    colors: [Color(0xFFD97706), Color(0xFF78350F)],
    icon: CupertinoIcons.headphones,
    kind: _TileKind.poster,
    artist: 'Kendrick Lamar',
  ),
  _SearchCategorySpec(
    title: 'Tamil Hits',
    query: 'Anirudh Tamil hits',
    colors: [Color(0xFF0D9488), Color(0xFF115E59)],
    icon: CupertinoIcons.sparkles,
    kind: _TileKind.poster,
    artist: 'A.R. Rahman',
  ),
  _SearchCategorySpec(
    title: 'Romantic',
    query: 'Romantic love songs',
    colors: [Color(0xFFDB2777), Color(0xFF831843)],
    icon: CupertinoIcons.heart_fill,
    kind: _TileKind.poster,
    artist: 'Shreya Ghoshal',
  ),
  _SearchCategorySpec(
    title: 'Chill',
    query: 'Chill acoustic mix',
    colors: [Color(0xFF2563EB), Color(0xFF1E3A8A)],
    icon: CupertinoIcons.moon_stars_fill,
    kind: _TileKind.poster,
    artist: 'Lana Del Rey',
  ),
  _SearchCategorySpec(
    title: 'Workout',
    query: 'High energy workout music',
    colors: [Color(0xFFE11D48), Color(0xFF881337)],
    icon: CupertinoIcons.flame_fill,
    kind: _TileKind.poster,
    artist: 'Eminem',
  ),
  _SearchCategorySpec(
    title: 'Indie',
    query: 'Indie alternative',
    colors: [Color(0xFF7C3AED), Color(0xFF4C1D95)],
    icon: CupertinoIcons.guitars,
    kind: _TileKind.poster,
    artist: 'Arctic Monkeys',
  ),
  _SearchCategorySpec(
    title: 'Lo-Fi Beats',
    query: 'Lo-fi chillhop beats',
    colors: [Color(0xFF4F46E5), Color(0xFF312E81)],
    icon: CupertinoIcons.waveform_path,
    kind: _TileKind.poster,
    artist: 'Joji',
  ),
  _SearchCategorySpec(
    title: 'Electronic',
    query: 'Electronic dance hits',
    colors: [Color(0xFF0284C7), Color(0xFF0C4A6E)],
    icon: CupertinoIcons.bolt_fill,
    kind: _TileKind.poster,
    artist: 'Daft Punk',
  ),
  _SearchCategorySpec(
    title: '90s Retro',
    query: '90s classic hits',
    colors: [Color(0xFFB45309), Color(0xFF713F12)],
    icon: CupertinoIcons.music_albums_fill,
    kind: _TileKind.poster,
    artist: 'Ilaiyaraaja',
  ),
];

const List<({SearchFilter filter, String label})> _kResultFilters = [
  (filter: SearchFilter.all, label: 'Top Results'),
  (filter: SearchFilter.artists, label: 'Artists'),
  (filter: SearchFilter.albums, label: 'Albums'),
  (filter: SearchFilter.songs, label: 'Songs'),
  (filter: SearchFilter.featuredPlaylists, label: 'Playlists'),
  (filter: SearchFilter.videos, label: 'Music Videos'),
];

enum _SearchViewPhase {
  landing,
  recents,
  suggestions,
  loading,
  results,
  category,
}

const double _kEdge = 18.0;
const double _kGap = 14.0;

// ═════════════════════════════════════════════════════════════════════════════
// SearchScreen
// ═════════════════════════════════════════════════════════════════════════════

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  static final Map<String, SearchItem> _recentItems = {};
  static final Map<String, _RecentMeta> _recentMeta = {};
  Timer? _saveTimer;

  void _stash(String key, SearchItem item) {
    if (key.isEmpty) return;
    if (_recentItems.length > 200) _recentItems.clear();
    _recentItems[key] = item;
    final m = _RecentMeta.from(item, _typeSub(item), _hiResUrl(item));
    if (m != null) {
      _recentMeta[key] = m;
      _saveMeta();
    }
  }

  void _saveMeta() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () async {
      try {
        final keep = _dataService.recentsNotifier.value.map(_norm).toSet();
        final out = {
          for (final e in _recentMeta.entries)
            if (keep.contains(e.key)) e.key: e.value.toJson(),
        };
        final p = await SharedPreferences.getInstance();
        await p.setString(_kMetaKey, jsonEncode(out));
      } catch (_) {}
    });
  }

  Future<void> _loadMeta() async {
    if (_recentMeta.isNotEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kMetaKey);
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      map.forEach(
        (k, v) =>
            _recentMeta[k] = _RecentMeta.fromJson(v as Map<String, dynamic>),
      );
      if (mounted) setState(() {});
    } catch (_) {}
  }

  void _dismissKeyboard() {
    _focusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _openMeta(_RecentMeta m, String q) {
    _dismissKeyboard();
    HapticFeedback.lightImpact();
    if ((m.kind == 'song' || m.kind == 'video') && m.id != null) {
      final local = LibraryStore.instance.allLibraryTracks
          .where((t) => t.id == m.id)
          .firstOrNull;
      if (local != null) {
        _playSong([local], 0);
        if (local.isVideo) PlayerShell.requestOpen();
        return;
      }
    }
    switch (m.kind) {
      case 'artist':
        Navigator.push(
          context,
          ZenPageRoute(
            builder: (_) => ArtistScreen(
              artistName: m.title,
              imageUrl: m.image,
              browseId: m.browseId,
            ),
          ),
        );
        return;
      case 'album':
        final cleanAlbArt = _cleanSub(m.rawSub);
        final isSingMeta =
            m.rawSub.toLowerCase().contains('single') ||
            AlbumResolver.isSingleReleaseTitle(m.title);
        MediaRouter.openRelease(
          context,
          albumTitle: m.title,
          artistName: cleanAlbArt.isNotEmpty ? cleanAlbArt : 'Artist',
          coverUrl: m.image,
          browseId: m.browseId,
          isSingle: isSingMeta,
        );
        return;
      case 'local_playlist':
        final playlist = LibraryStore.instance.playlists
            .where((p) => p.id == m.id)
            .firstOrNull;
        if (playlist != null) _openLibraryPlaylist(playlist);
        return;
      case 'playlist':
        Navigator.push(
          context,
          ZenPageRoute(
            builder: (_) => AlbumScreen(
              albumTitle: m.title,
              artistName: m.rawSub.isNotEmpty ? m.rawSub : 'Playlist',
              coverUrl: m.image,
              browseId: m.browseId,
            ),
          ),
        );
        return;
      case 'song':
        final track = Track(
          id: (m.id != null && m.id!.isNotEmpty)
              ? m.id!
              : 'yt-${_norm(m.title)}',
          title: m.title,
          artist: _cleanSub(m.rawSub).split(' · ').first,
          album: 'Single',
          coverUrl: m.image,
          durationSeconds: m.durationSeconds ?? 210,
          isVideo: false,
        );
        _playSong([track], 0);
        return;
      case 'video':
        final rawVidId = (m.id != null && m.id!.isNotEmpty)
            ? m.id!
            : _norm(m.title);
        final vidId = rawVidId.startsWith('yt-')
            ? rawVidId.substring(3)
            : rawVidId;
        final track = Track(
          id: 'yt-$vidId',
          title: m.title,
          artist: _cleanSub(m.rawSub).split(' · ').first,
          album: 'Music Video',
          coverUrl: m.image,
          durationSeconds: m.durationSeconds ?? 210,
          isVideo: true,
        );
        _playSong([track], 0);
        PlayerShell.requestOpen();
        return;
      default:
        final artist = _cleanSub(m.rawSub).split(' · ').first;
        _submitSearch('${m.title} $artist'.trim());
    }
  }

  final _SuffixController _textCtrl = _SuffixController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final SearchDataService _dataService = SearchDataService.instance;

  // Suggestions
  Timer? _suggestTimer;
  int _suggestId = 0;
  int _searchRequestId = 0;
  String _lastTyped = '';
  List<String> _liveSuggestions = [];
  List<SearchItem> _liveSuggestedEntities = [];
  String _liveMediaQuery = '';
  bool _liveMediaLoading = false;
  bool _tabActive = false;
  List<Track>? _coverSource;
  List<String> _cachedCovers = const [];
  SearchResult? _overviewSource;
  String _overviewQuery = '';
  List<SearchItem> _overviewCache = const [];
  final Map<String, ({List<SearchItem> items, DateTime expires})> _liveCache =
      {};
  List<SearchItem>? _readLiveCache(String query) {
    final key = '${CountryService.instance.currentCode}|${query.toLowerCase()}';
    final entry = _liveCache.remove(key);
    if (entry == null || !DateTime.now().isBefore(entry.expires)) return null;
    _liveCache[key] = entry;
    return entry.items;
  }

  bool get _reduceSearchMotion =>
      SettingsState.instance.reduceMotion ||
      MediaQuery.disableAnimationsOf(context);

  void _invalidateLive() {
    _suggestTimer?.cancel();
    _suggestId++;
    _liveMediaLoading = false;
  }

  bool _validLive(int id, String query) =>
      mounted &&
      _tabActive &&
      id == _suggestId &&
      !_libraryScope &&
      _submittedQuery.isEmpty &&
      _textCtrl.text.trim() == query;

  void _rememberLive(String query, List<SearchItem> items) {
    if (items.isEmpty) return;
    final key = '${CountryService.instance.currentCode}|${query.toLowerCase()}';
    _liveCache.remove(key);
    _liveCache[key] = (
      items: items,
      expires: DateTime.now().add(const Duration(minutes: 3)),
    );
    if (_liveCache.length > 32) _liveCache.remove(_liveCache.keys.first);
    _liveMediaQuery = query;
    _liveSuggestedEntities = items;
  }

  // Search results (keyed by query+filter so stale/duplicate requests are safe)
  String _submittedQuery = '';
  String _wantedKey = '';
  String _resultsKey = '';
  final Map<String, ({SearchResult result, DateTime expires})> _tabResultCache =
      {};
  SearchResult? _readTabCache(String key) {
    final entry = _tabResultCache.remove(key);
    if (entry == null || !DateTime.now().isBefore(entry.expires)) return null;
    _tabResultCache[key] = entry;
    return entry.result;
  }

  void _writeTabCache(String key, SearchResult result) {
    _tabResultCache.remove(key);
    _tabResultCache[key] = (
      result: result,
      expires: DateTime.now().add(const Duration(minutes: 5)),
    );
    if (_tabResultCache.length > 40)
      _tabResultCache.remove(_tabResultCache.keys.first);
  }

  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _lastPageAttempt;
  int? _pendingResultId;
  bool _ignorePhaseClear = false;
  SearchResult _searchResults = _emptyResult();
  SearchFilter _selectedFilter = SearchFilter.all;
  bool _libraryScope = false;
  bool _pinLanding = false;
  int _tabDir = 1; // 1 = moving right, -1 = moving left

  // Category page
  _SearchCategorySpec? _activeCategory;
  bool _catLoading = false;
  bool _catSongsExpanded = false;
  final List<SearchSongItem> _catSongs = const [];
  final List<SearchAlbumItem> _catAlbums = const [];
  final List<SearchArtistItem> _catArtists = const [];
  final List<SearchPlaylistItem> _catPlaylists = const [];
  final List<SearchVideoItem> _catVideos = const [];

  @override
  void initState() {
    super.initState();
    // The shell keeps this tab mounted even when it is not visible.
    // Defer search-specific startup until its first visible frame.
    _textCtrl.addListener(_onTextChanged);
    _focusNode.addListener(_onFocusChanged);
    _scrollCtrl.addListener(_onScroll);
    SearchNav.phase.addListener(_onPhase);
    LibraryStore.instance.addListener(_invalidateLibraryIndex);
  }

  bool _startedSearch = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = DockActiveTabScope.isActiveOf(context);
    if (_tabActive && !active) {
      _invalidateLive();
      _invalidateLibraryIndex();
      _searchRequestId++;
      // An already-submitted search has phase=off; the shell cannot emit
      // another phase notification when leaving it. Clear after this build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _tabActive) return;
        if (_textCtrl.text.isNotEmpty || _submittedQuery.isNotEmpty)
          _clearSearch();
      });
    }
    _tabActive = active;
    if (!active || _startedSearch) return;
    _startedSearch = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      InnerTubeTransport.instance.prewarm();
      _dataService.initRecents();
      _loadMeta();
      // The existing catalog owner already initialises the shared catalog.
      // Only use its notifier here; do not start another catalog fetch.
    });
  }

  List<String> _landingCovers(List<Track> catalog) {
    final source = catalog.isNotEmpty ? catalog : CatalogDataSource.allTracks;
    if (!identical(_coverSource, source)) {
      _coverSource = source;
      _cachedCovers = _catalogCovers(source);
    }
    return _cachedCovers;
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _saveTimer?.cancel();
    _textCtrl.removeListener(_onTextChanged);
    _focusNode.removeListener(_onFocusChanged);
    _scrollCtrl.removeListener(_onScroll);
    SearchNav.phase.removeListener(_onPhase);
    LibraryStore.instance.removeListener(_invalidateLibraryIndex);
    _textCtrl.dispose();
    _focusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  // ── Listeners ──────────────────────────────────────────────────────────────

  void _onFocusChanged() {
    if (_focusNode.hasFocus && _submittedQuery.isNotEmpty) {
      _submittedQuery = '';
      _textCtrl.suffix = '';
      _lastTyped = '';
      _selectedFilter = SearchFilter.all;
      final previous = _searchResults;
      if (!previous.isEmpty) {
        final items = _overviewItems(previous).take(15).toList();
        _rememberLive(_textCtrl.text.trim(), items);
      }
      _isLoading = false;
      _onTextChanged();
      _scrollTop();
    }
    if (!_focusNode.hasFocus && mounted) {
      if (SearchNav.phase.value == SearchPhase.typing &&
          _textCtrl.text.trim().isEmpty &&
          _submittedQuery.isEmpty) {
        SearchNav.phase.value = SearchPhase.off;
      }
    }
    if (mounted) setState(() {});
  }

  void _onPhase() {
    if (!mounted) return;
    final p = SearchNav.phase.value;
    if (p == SearchPhase.typing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _tabActive &&
            SearchNav.phase.value == SearchPhase.typing)
          _focusNode.requestFocus();
      });
    } else {
      _focusNode.unfocus();
      if (!_ignorePhaseClear) {
        if (_submittedQuery.isNotEmpty || _textCtrl.text.isNotEmpty) {
          _clearSearch();
        }
        if (_activeCategory != null) {
          _closeCategory();
        }
      }
    }
    setState(() {});
  }

  void _onScroll() {
    final landing =
        _activeCategory == null &&
        !_isTyping &&
        _textCtrl.text.trim().isEmpty &&
        _submittedQuery.isEmpty;
    final pin = landing && _scrollCtrl.hasClients && _scrollCtrl.offset >= 58;
    if (pin != _pinLanding && mounted) setState(() => _pinLanding = pin);
    if (_libraryScope || _submittedQuery.isEmpty || !_tabActive) return;
    if (_selectedFilter == SearchFilter.all) return;
    if (_isLoading ||
        _isLoadingMore ||
        _pendingResultId == _searchRequestId ||
        _resultsKey != _wantedKey)
      return;
    final token = _searchResults.continuation;
    if (token == null || token.isEmpty) return;
    if (!_scrollCtrl.hasClients) return;
    final attempt = '$_wantedKey|$token';
    if (_scrollCtrl.position.pixels <
        _scrollCtrl.position.maxScrollExtent - 380) {
      _lastPageAttempt = null;
      return;
    }
    if (_lastPageAttempt == attempt) return;
    _lastPageAttempt = attempt;
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore) return;
    final key = _wantedKey;
    final requestId = _searchRequestId;
    setState(() => _isLoadingMore = true);
    try {
      final updated = await _dataService.loadMore(
        currentResult: _searchResults,
        filter: _selectedFilter,
        isCurrent: () =>
            mounted &&
            _tabActive &&
            requestId == _searchRequestId &&
            key == _wantedKey,
      );
      if (mounted && requestId == _searchRequestId && key == _wantedKey) {
        setState(() {
          _searchResults = updated;
          if (!updated.isEmpty) _writeTabCache(key, updated);
          _isLoadingMore = false;
        });
      }
    } catch (_) {
      if (mounted && requestId == _searchRequestId && key == _wantedKey) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  // ── Typing / suggestions ───────────────────────────────────────────────────

  void _onTextChanged() {
    final q = _textCtrl.text.trim();
    if (q == _lastTyped) return;
    _lastTyped = q;
    _invalidateLive();
    final suggestId = _suggestId;
    ++_searchRequestId;
    _textCtrl.suffix = '';
    final cached = _readLiveCache(q);
    setState(() {
      _submittedQuery = '';
      _selectedFilter = SearchFilter.all;
      _wantedKey = '';
      _resultsKey = '';
      _searchResults = _emptyResult();
      _isLoading = false;
      _isLoadingMore = false;
      _liveSuggestions = q.isEmpty || _libraryScope
          ? []
          : _dataService.getInstantLocalSuggestions(q);
      if (q.isEmpty || _libraryScope) {
        _liveMediaQuery = '';
        _liveSuggestedEntities = [];
      } else if (cached != null && cached.isNotEmpty) {
        _liveMediaQuery = q;
        _liveSuggestedEntities = cached;
      } else {
        // Retain only relevant preview cards while a related query is edited.
        // An empty suggestions response must not remove useful media.
        final lower = q.toLowerCase();
        final previous = _liveMediaQuery.toLowerCase();
        if (previous.isEmpty ||
            !(lower.startsWith(previous) || previous.startsWith(lower))) {
          _liveSuggestedEntities = [];
          _liveMediaQuery = '';
        } else {
          _liveSuggestedEntities = _liveSuggestedEntities
              .where(
                (item) => '${item.title} ${item.subtitle}'
                    .toLowerCase()
                    .contains(lower),
              )
              .toList();
        }
        _liveMediaLoading = q.length >= 2;
      }
    });
    if (q.isEmpty || _libraryScope || !_tabActive) return;

    // Autocomplete and media have independent outputs. Give rich suggestions
    // a short head start, then hedge with media only if still needed.
    _suggestTimer = Timer(const Duration(milliseconds: 220), () async {
      if (!_validLive(suggestId, q)) return;
      var richArrived = false;
      var mediaArrived = false;
      final suggestions = () async {
        try {
          final bundle = await _dataService.getSuggestionBundle(q);
          if (!_validLive(suggestId, q)) return;
          final recommended = bundle.recommendedItems
              .where(_isSupportedMedia)
              .take(15)
              .toList();
          richArrived = recommended.isNotEmpty;
          if (bundle.queries.isEmpty && !richArrived) return;
          setState(() {
            if (bundle.queries.isNotEmpty) _liveSuggestions = bundle.queries;
            // A late autocomplete reply must not replace full media results.
            if (richArrived && !mediaArrived && cached == null) {
              _rememberLive(q, recommended);
              _liveMediaLoading = false;
            }
          });
        } catch (_) {
          /* Keep the current preview on network errors. */
        }
      }();
      final media = () async {
        if (q.length < 2 || cached != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 140));
        if (!_validLive(suggestId, q) || richArrived) return;
        try {
          final cards = await _dataService.getTypeaheadMedia(
            q,
            limit: 15,
            skipSuggestions: true,
            isCurrent: () => _validLive(suggestId, q),
          );
          if (!_validLive(suggestId, q) || cards.isEmpty) return;
          mediaArrived = true;
          setState(() {
            _rememberLive(q, cards);
            _liveMediaLoading = false;
          });
        } catch (_) {
          /* Keep the current preview. */
        }
      }();
      await Future.wait<void>([suggestions, media]);
      if (_validLive(suggestId, q) && _liveMediaLoading) {
        setState(() => _liveMediaLoading = false);
      }
    });
  }

  // ── Search execution ───────────────────────────────────────────────────────

  String _keyOf(String q, SearchFilter f) =>
      '${CountryService.instance.currentCode}|${f.name}|${q.toLowerCase()}';

  Future<void> _executeSearch(
    String query,
    int id, {
    SearchFilter filter = SearchFilter.all,
  }) async {
    final key = _keyOf(query, filter);
    if (!mounted || id != _searchRequestId || !_tabActive) return;
    _wantedKey = key;

    final cachedTab = _readTabCache(key);
    if (cachedTab != null && !cachedTab.isEmpty) {
      if (mounted) {
        setState(() {
          _searchResults = cachedTab;
          _resultsKey = key;
          _submittedQuery = query;
          _isLoading = false;
        });
      }
      return;
    }

    // BitChord-style prefixMatch: show closest cached prefix immediately
    // while the exact query fetches in the background.
    final prefixHit = _dataService.findPrefixCached(query, filter: filter);
    if (prefixHit != null && !prefixHit.isEmpty) {
      if (mounted) {
        setState(() {
          _searchResults = prefixHit;
          _resultsKey = '';
          _submittedQuery = query;
          _isLoading = false;
        });
      }
    } else if (!_isLoading) {
      setState(() => _isLoading = true);
    }

    _pendingResultId = id;
    try {
      bool isCurrent() =>
          mounted &&
          _tabActive &&
          id == _searchRequestId &&
          _wantedKey == key &&
          !_libraryScope;
      void applySearchResults(
        SearchResult results, {
        bool finalResult = false,
      }) {
        if (!isCurrent()) return;
        // Only completed, non-empty results are cached. Preliminary results
        // should not prevent later refreshes from retrieving the full set.
        if (finalResult && !results.isEmpty) _writeTabCache(key, results);
        if (results.isEmpty && !_searchResults.isEmpty) {
          if (_isLoading) setState(() => _isLoading = false);
          return;
        }
        if (identical(_searchResults, results) &&
            !_isLoading &&
            (!finalResult || _resultsKey == key))
          return;
        setState(() {
          _searchResults = results;
          _resultsKey = finalResult ? key : '';
          _submittedQuery = query;
          _isLoading = false;
        });
      }

      // The service bounds individual network stages. Do not truncate a
      // legitimate native/offline fallback with an unrelated UI deadline.
      final results = await _dataService.search(
        query: query,
        filter: filter,
        isCurrent: isCurrent,
        onPreliminary: (result) => applySearchResults(result),
      );
      applySearchResults(results, finalResult: true);
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint(
          '[SearchScreen] ERROR in _executeSearch for "$query": $e\n$st',
        );
      }
      if (mounted && id == _searchRequestId) {
        setState(() => _isLoading = false);
      }
    } finally {
      if (_pendingResultId == id) _pendingResultId = null;
      if (mounted && id == _searchRequestId && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _submitSearch(String query, {SearchFilter filter = SearchFilter.all}) {
    final clean = query.trim();
    if (clean.isEmpty) return;
    _invalidateLive();
    _dismissKeyboard();
    if (SearchNav.phase.value == SearchPhase.typing) {
      _ignorePhaseClear = true;
      SearchNav.phase.value = SearchPhase.off;
      _ignorePhaseClear = false;
    }
    _lastTyped = clean;
    if (_textCtrl.text.trim() != clean) {
      _textCtrl.value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
    }
    _dataService.addRecent(clean);
    _textCtrl.suffix = _libraryScope ? ' in Your Library' : ' in Zenify Music';
    if (_libraryScope) {
      setState(() {
        _submittedQuery = clean;
        _selectedFilter = filter;
        _activeCategory = null;
        _isLoading = false;
        _isLoadingMore = false;
      });
      _scrollTop();
      return;
    }

    final key = _keyOf(clean, filter);
    final cached =
        _resultsKey == key &&
        _readTabCache(key) != null &&
        !_searchResults.isEmpty;
    final id = ++_searchRequestId;
    _lastPageAttempt = null;
    setState(() {
      _submittedQuery = clean;
      _wantedKey = key;
      _activeCategory = null;
      _liveSuggestions = [];
      _selectedFilter = filter;
      _isLoadingMore = false;
      _isLoading = !cached;
      if (!cached) {
        _searchResults = _emptyResult();
        _resultsKey = '';
      }
    });
    _scrollTop();
    if (!cached) {
      _executeSearch(clean, id, filter: filter);
    }
  }

  void _onFilterSelected(SearchFilter filter) {
    final currentQ = _submittedQuery.isNotEmpty
        ? _submittedQuery
        : _textCtrl.text.trim();
    if (_selectedFilter == filter || currentQ.isEmpty) return;
    HapticFeedback.selectionClick();
    if (_libraryScope) {
      setState(() {
        _tabDir = _filterIndex(filter) >= _filterIndex(_selectedFilter)
            ? 1
            : -1;
        _selectedFilter = filter;
      });
      _scrollTop();
      return;
    }
    final key = _keyOf(currentQ, filter);
    final cachedTab = _readTabCache(key);
    final hasCachedForFilter = cachedTab != null && !cachedTab.isEmpty;
    final oldIdx = _filterIndex(_selectedFilter);
    final newIdx = _filterIndex(filter);
    final id = ++_searchRequestId;
    _lastPageAttempt = null;
    setState(() {
      _tabDir = newIdx >= oldIdx ? 1 : -1;
      _selectedFilter = filter;
      _wantedKey = key;
      _isLoadingMore = false;
      if (hasCachedForFilter) {
        _searchResults = cachedTab;
        _resultsKey = key;
        _isLoading = false;
      } else {
        _searchResults = _emptyResult();
        _resultsKey = '';
        _isLoading = true;
      }
    });
    _scrollTop();
    if (!hasCachedForFilter) {
      _executeSearch(currentQ, id, filter: filter);
    }
  }

  int _filterIndex(SearchFilter f) {
    final i = _kResultFilters.indexWhere((e) => e.filter == f);
    return i < 0 ? 0 : i;
  }

  void _swipeTab(int delta) {
    final next = _filterIndex(_selectedFilter) + delta;
    if (next < 0 || next >= _kResultFilters.length) return;
    _onFilterSelected(_kResultFilters[next].filter);
  }

  void _clearSearch() {
    _suggestTimer?.cancel();
    _suggestId++;
    _searchRequestId++;
    _lastPageAttempt = null;
    _liveMediaLoading = false;
    _liveMediaQuery = '';
    _wantedKey = '';
    _resultsKey = '';
    _submittedQuery = '';
    _textCtrl.suffix = '';
    _lastTyped = '';
    _textCtrl.clear();
    setState(() {
      _liveSuggestions = [];
      _liveSuggestedEntities = [];
      _searchResults = _emptyResult();
      _isLoading = false;
      _isLoadingMore = false;
      _selectedFilter = SearchFilter.all;
    });
  }

  void _cancelSearch() {
    _suggestTimer?.cancel();
    _dismissKeyboard();
    SearchNav.phase.value = SearchPhase.off;
    if (_textCtrl.text.isNotEmpty || _submittedQuery.isNotEmpty) _clearSearch();
    setState(() => _libraryScope = false);
    _scrollTop();
  }

  bool get _isTyping =>
      SearchNav.phase.value == SearchPhase.typing || _focusNode.hasFocus;

  void _goBack() {
    if (_isTyping) {
      _cancelSearch();
    } else if (_submittedQuery.isNotEmpty || _textCtrl.text.trim().isNotEmpty) {
      _clearSearch();
      _scrollTop();
    } else if (_activeCategory != null) {
      _closeCategory();
    } else {
      widget.onBack?.call();
    }
  }

  /// Tapping the big search bar on the landing page.
  void _activateSearch() {
    HapticFeedback.selectionClick();
    _scrollTop();
    if (SearchNav.phase.value == SearchPhase.typing) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _tabActive &&
            SearchNav.phase.value == SearchPhase.typing)
          _focusNode.requestFocus();
      });
    } else {
      SearchNav.phase.value = SearchPhase.typing;
    }
  }

  void _scrollTop() {
    if (_scrollCtrl.hasClients && _scrollCtrl.offset > 0) {
      _scrollCtrl.jumpTo(0);
    }
  }

  void _rememberItem(SearchItem item) {
    if (item.title.trim().isEmpty) return;
    _dataService.addRecent(item.title);
    _stash(_norm(item.title), item);
  }

  void _rememberLibraryTrack(Track track) {
    final key = _norm(track.title);
    if (key.isEmpty) return;
    _recentItems.remove(key);
    _recentMeta[key] = _RecentMeta(
      kind: track.isVideo ? 'video' : 'song',
      title: track.title,
      sub: '${track.isVideo ? 'Music Video' : 'Song'} · ${track.artist}',
      rawSub: track.artist,
      image: track.coverUrl,
      id: track.id,
      durationSeconds: track.durationSeconds,
    );
    _dataService.addRecent(track.title);
    _saveMeta();
  }

  void _openLibraryPlaylist(UserPlaylist playlist) {
    final tracks = LibraryStore.instance.playlistTracks(playlist);
    final key = _norm(playlist.name);
    _recentItems.remove(key);
    _recentMeta[key] = _RecentMeta(
      kind: 'local_playlist',
      title: playlist.name,
      sub: 'Playlist · ${tracks.length} songs',
      rawSub: '',
      image: tracks.isEmpty ? '' : tracks.first.coverUrl,
      id: playlist.id,
    );
    _dataService.addRecent(playlist.name);
    _saveMeta();
    _dismissKeyboard();
    Navigator.of(context).push(
      ZenPageRoute(
        builder: (routeContext) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(playlist.name),
          ),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 180),
              children: [
                for (var i = 0; i < tracks.length; i++)
                  _searchRow(
                    title: tracks[i].title,
                    subtitle: tracks[i].artist,
                    image: tracks[i].coverUrl,
                    video: tracks[i].isVideo,
                    onTap: () {
                      _rememberLibraryTrack(tracks[i]);
                      _playSong(tracks, i, title: playlist.name);
                      if (tracks[i].isVideo) PlayerShell.requestOpen();
                    },
                    onMore: (anchor) => ZenDropdown.showTrackMenu(
                      context: routeContext,
                      track: tracks[i],
                      anchor: anchor,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _removeRecent(String q) {
    _dataService.removeRecent(q);
    _recentItems.remove(_norm(q));
    _recentMeta.remove(_norm(q));
    _saveMeta();
  }

  // ── Category page ──────────────────────────────────────────────────────────

  void _openCategory(_SearchCategorySpec spec) {
    HapticFeedback.lightImpact();
    _dismissKeyboard();
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (_) => CategoryScreen(
          title: spec.title,
          query: spec.query,
          colors: spec.colors,
        ),
      ),
    );
  }

  void _closeCategory() {
    setState(() {
      _activeCategory = null;
      _catLoading = false;
    });
  }

  // ── Playback / navigation ──────────────────────────────────────────────────

  void _playSong(List<Track> list, int index, {String? title}) {
    _dismissKeyboard();
    if (list.isEmpty) return;
    final startIdx = index.clamp(0, list.length - 1);
    final label =
        title ?? (_submittedQuery.isNotEmpty ? _submittedQuery : 'search');
    final ctx = PlaybackContext(
      type: PlaybackContextType.search,
      id: label,
      tracks: list,
      startTrack: list[startIdx],
      title: label,
    );
    context.read<PlayerState>().setQueue(
      list,
      startIndex: startIdx,
      context: ctx,
    );
  }

  List<Track> _tracksForAlbum(SearchAlbumItem a) => _searchResults.songs
      .map((s) => s.toTrack())
      .where((t) => t.album.toLowerCase() == a.title.toLowerCase())
      .toList();

  List<Track> _tracksForArtist(String name) => _searchResults.songs
      .map((s) => s.toTrack())
      .where((t) => t.artist.toLowerCase().contains(name.toLowerCase()))
      .toList();

  void _playCollection(SearchItem item, {bool shuffle = false}) {
    _dismissKeyboard();
    final activeQ = _textCtrl.text.trim().isNotEmpty
        ? _textCtrl.text.trim()
        : _submittedQuery;
    if (activeQ.isNotEmpty) {
      _dataService.recordQueryAffinity(activeQ, item);
    }
    List<Track> tracks = switch (item) {
      SearchAlbumItem a => _tracksForAlbum(a),
      SearchArtistItem a => _tracksForArtist(a.title),
      _ => const <Track>[],
    };
    if (tracks.isEmpty) {
      _handleItemTap(item);
      return;
    }
    tracks = [...tracks];
    if (shuffle) tracks.shuffle();
    HapticFeedback.mediumImpact();
    _playSong(tracks, 0, title: item.title);
  }

  void _handleItemTap(SearchItem item) {
    HapticFeedback.lightImpact();
    _dismissKeyboard();
    _rememberItem(item);
    final activeQ = _textCtrl.text.trim().isNotEmpty
        ? _textCtrl.text.trim()
        : _submittedQuery;
    if (activeQ.isNotEmpty) {
      _dataService.recordQueryAffinity(activeQ, item);
    }
    final hiRes = _hiResUrl(item);

    if (item is SearchSongItem) {
      // Seed with the chosen song so Smart Queue builds around it.
      _playSong([item.toTrack()], 0);
      return;
    }
    if (item is SearchArtistItem) {
      Navigator.push(
        context,
        ZenPageRoute(
          builder: (_) => ArtistScreen(
            artistName: item.title,
            imageUrl: hiRes,
            browseId: item.browseId,
          ),
        ),
      );
      return;
    }
    if (item is SearchAlbumItem) {
      final isSing =
          item.albumType.toLowerCase() == 'single' ||
          item.albumType.toLowerCase() == 'ep' ||
          AlbumResolver.isSingleReleaseTitle(item.title);
      final cleanArtist = item.artists.isNotEmpty
          ? ArtistRef.formatList(item.artists)
          : _cleanSub(item.subtitle);
      MediaRouter.openRelease(
        context,
        albumTitle: item.title,
        artistName: cleanArtist.isNotEmpty ? cleanArtist : item.subtitle,
        coverUrl: hiRes,
        browseId: item.browseId,
        isSingle: isSing,
      );
      return;
    }
    if (item is SearchPlaylistItem) {
      Navigator.push(
        context,
        ZenPageRoute(
          builder: (_) => AlbumScreen(
            albumTitle: item.title,
            artistName: _playlistSub(item).isNotEmpty
                ? _playlistSub(item)
                : 'Playlist',
            coverUrl: hiRes,
            browseId: item.browseId,
          ),
        ),
      );
      return;
    }
    if (item is SearchVideoItem) {
      _playSong([item.toTrack()], 0);
      PlayerShell.requestOpen();
    }
  }

  String _hiResUrl(SearchItem item) => item.thumbnailUrlHiRes.isNotEmpty
      ? item.thumbnailUrlHiRes
      : item.thumbnailUrl;

  bool _isTrackActive(Track track, String? activeTrackId) {
    if (activeTrackId == null || activeTrackId.isEmpty) return false;
    return activeTrackId == track.id ||
        activeTrackId == 'yt-${track.id}' ||
        track.id == 'yt-$activeTrackId';
  }

  void _showMore(SearchItem item, {Offset? anchor}) {
    HapticFeedback.mediumImpact();
    if (item is SearchSongItem) {
      ZenDropdown.showTrackMenu(
        context: context,
        track: item.toTrack(),
        anchor: anchor,
      );
      return;
    }
    if (item is SearchVideoItem) {
      ZenDropdown.showTrackMenu(
        context: context,
        track: item.toTrack(),
        anchor: anchor,
      );
      return;
    }
    final store = LibraryStore.instance;
    final img = _hiResUrl(item);
    final items = <ZenDropdownItem>[
      ZenDropdownItem(
        title: 'Play',
        icon: CupertinoIcons.play_fill,
        onTap: () => _playCollection(item),
      ),
      ZenDropdownItem(
        title: 'Shuffle',
        icon: CupertinoIcons.shuffle,
        onTap: () => _playCollection(item, shuffle: true),
      ),
      if (item is SearchArtistItem)
        ZenDropdownItem(
          title: store.isFollowing(item.title)
              ? 'Unfollow Artist'
              : 'Follow Artist',
          icon: store.isFollowing(item.title)
              ? CupertinoIcons.star_fill
              : CupertinoIcons.star,
          onTap: () => store.toggleFollow(item.title, img),
        ),
      if (item is SearchAlbumItem)
        ZenDropdownItem(
          title: store.isAlbumSaved(item.title, item.subtitle)
              ? 'Remove from Library'
              : 'Add to Library',
          icon: store.isAlbumSaved(item.title, item.subtitle)
              ? CupertinoIcons.checkmark_circle_fill
              : CupertinoIcons.plus_circle,
          onTap: () => store.toggleAlbum(item.title, item.subtitle, img),
        ),
      ZenDropdownItem(
        title: 'View Details',
        icon: CupertinoIcons.arrow_up_right_circle,
        onTap: () => _handleItemTap(item),
      ),
    ];
    final sub = _cleanSub(item.subtitle);
    final shareKind = item is SearchArtistItem ? 'artist' : 'album';
    ZenDropdown.show(
      context: context,
      anchor: anchor,
      title: item.title,
      subtitle: sub.isNotEmpty ? sub : null,
      coverUrl: img,
      isCircularCover: item is SearchArtistItem,
      shareText: sub.isNotEmpty ? '${item.title} – $sub' : item.title,
      shareUrl:
          'https://zenify.app/$shareKind/${Uri.encodeComponent(item.title)}',
      items: items,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Build
  // ═══════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final topPad = MediaQuery.paddingOf(context).top;
    final typing = _isTyping;
    final text = _textCtrl.text.trim();
    final effectiveQuery = text.isNotEmpty ? text : _submittedQuery;
    final hasQuery = effectiveQuery.isNotEmpty;
    final category = _activeCategory;

    final _SearchViewPhase phase;
    if (category != null) {
      phase = _SearchViewPhase.category;
    } else if (_submittedQuery.isNotEmpty) {
      phase = _isLoading && _searchResults.isEmpty && !_libraryScope
          ? _SearchViewPhase.loading
          : _SearchViewPhase.results;
    } else if (hasQuery) {
      phase = _SearchViewPhase.suggestions;
    } else if (typing) {
      phase = _SearchViewPhase.recents;
    } else {
      phase = _SearchViewPhase.landing;
    }

    final showBack = typing || hasQuery || category != null;
    final useSearchBar = typing || hasQuery;
    final showTabs =
        phase == _SearchViewPhase.results || phase == _SearchViewPhase.loading;
    final showScope = phase == _SearchViewPhase.suggestions;
    final barBlock = topPad + 8 + _kSearchFieldHeight + 6;

    final double spacer = switch (phase) {
      _SearchViewPhase.landing => topPad + 10,
      _SearchViewPhase.category => 0,
      _SearchViewPhase.recents => barBlock + 6,
      _SearchViewPhase.suggestions => barBlock + _kTabsH + 4,
      _SearchViewPhase.loading ||
      _SearchViewPhase.results => barBlock + _kTabsH + 4,
    };

    return PopScope(
      canPop: widget.onBack == null && !showBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _goBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            GestureDetector(
              onHorizontalDragEnd: showTabs && !_libraryScope
                  ? (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v < -450) _swipeTab(1);
                      if (v > 450) _swipeTab(-1);
                    }
                  : null,
              child: CustomScrollView(
                controller: _scrollCtrl,
                key: const PageStorageKey<String>('search_scroll_view'),
                keyboardDismissBehavior: hasQuery
                    ? ScrollViewKeyboardDismissBehavior.onDrag
                    : ScrollViewKeyboardDismissBehavior.manual,
                physics: const ClampingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: spacer)),
                  ..._phaseSlivers(phase, category, topPad, barBlock),
                  if (_isLoadingMore)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: CupertinoActivityIndicator(radius: 12),
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(child: SizedBox(height: 180 + bottomPad)),
                ],
              ),
            ),

            // Pinned tab strip (Top Results · Artists · Albums · Songs …)
            Positioned(
              top: barBlock,
              left: 0,
              right: 0,
              child: AnimatedSwitcher(
                duration: _reduceSearchMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 210),
                reverseDuration: _reduceSearchMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: anim.drive(
                      Tween<Offset>(
                        begin: const Offset(0, -0.3),
                        end: Offset.zero,
                      ).chain(CurveTween(curve: Curves.easeOutCubic)),
                    ),
                    child: child,
                  ),
                ),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    for (final old in previous) IgnorePointer(child: old),
                    ?current,
                  ],
                ),
                child: (showTabs || showScope)
                    ? ColoredBox(
                        key: ValueKey(showScope ? 'scope_on' : 'tabs_on'),
                        color: const Color(0xFF101012),
                        child: showScope
                            ? _scopeBar()
                            : _SearchFilterBar(
                                selectedFilter: _selectedFilter,
                                onSelected: _onFilterSelected,
                              ),
                      )
                    : const SizedBox.shrink(key: ValueKey('tabs_off')),
              ),
            ),

            // Top overlay: island header on landing/category, search bar
            // while typing / showing results.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedSwitcher(
                duration: _reduceSearchMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                reverseDuration: _reduceSearchMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: anim.drive(
                      Tween<Offset>(
                        begin: const Offset(0, -0.12),
                        end: Offset.zero,
                      ).chain(CurveTween(curve: Curves.easeOutCubic)),
                    ),
                    child: child,
                  ),
                ),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    for (final old in previous) IgnorePointer(child: old),
                    ?current,
                  ],
                ),
                child: useSearchBar
                    ? KeyedSubtree(
                        key: const ValueKey('top_search_bar'),
                        child: _buildTopBar(topPad),
                      )
                    : (phase == _SearchViewPhase.landing && _pinLanding
                          ? KeyedSubtree(
                              key: const ValueKey('pinned_landing'),
                              child: _buildTopBar(topPad, launcher: true),
                            )
                          : category != null
                          ? KeyedSubtree(
                              key: const ValueKey('top_header_cat'),
                              child: DynamicIslandHeader(
                                title: category.title,
                                showBack: true,
                                isDockPage: false,
                                scrollController: _scrollCtrl,
                                revealOffset: 120.0,
                                showProfile: false,
                                topPadding: topPad + 4,
                                onBack: _goBack,
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('no_island_on_landing'),
                            )),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Apple Music style field: ← [ query in Zenify        ✕ ]
  Widget _buildTopBar(double topPad, {bool launcher = false}) {
    return Container(
      color: const Color(0xFF101012),
      padding: EdgeInsets.fromLTRB(_kEdge, topPad + 8, _kEdge, 6),
      child: _searchField(launcher: launcher),
    );
  }

  Widget _searchField({bool launcher = false}) {
    if (launcher) {
      return ZenSearchField.launcher(onActivate: _activateSearch);
    }
    return ZenSearchField(
      controller: _textCtrl,
      focusNode: _focusNode,
      onSubmitted: _submitSearch,
      onBack: _goBack,
      onClear: () {
        _clearSearch();
        _activateSearch();
      },
    );
  }

  void _setScope(bool library) {
    if (_libraryScope == library) return;
    _suggestTimer?.cancel();
    ++_suggestId;
    ++_searchRequestId;
    setState(() {
      _libraryScope = library;
      _lastTyped = '';
      _submittedQuery = '';
      _wantedKey = '';
      _selectedFilter = SearchFilter.all;
      _searchResults = _emptyResult();
      _liveSuggestions = [];
      _liveSuggestedEntities = [];
      _liveMediaQuery = '';
      _liveMediaLoading = false;
      _isLoading = false;
      _isLoadingMore = false;
    });
    _onTextChanged();
    _scrollTop();
  }

  Widget _scopeBar() => LayoutBuilder(
    builder: (context, constraints) {
      final half = constraints.maxWidth / 2;
      return SizedBox(
        height: _kTabsH,
        child: Stack(
          children: [
            Positioned.fill(
              child: Row(
                children: [
                  for (final library in [false, true])
                    Expanded(
                      child: InkWell(
                        onTap: () => _setScope(library),
                        child: Center(
                          child: Text(
                            library ? 'YOUR LIBRARY' : 'ZENIFY MUSIC',
                            style: _bodyStyle(
                              fontSize: 13,
                              color: _libraryScope == library
                                  ? _kBlue
                                  : const Color(0xFF8E8E93),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Divider(height: 1, color: Color(0xFF292929)),
            ),
            AnimatedPositioned(
              duration: _reduceSearchMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              bottom: 0,
              left: _libraryScope ? half : 0,
              width: half,
              height: 2,
              child: const ColoredBox(color: _kBlue),
            ),
          ],
        ),
      );
    },
  );

  List<String> _catalogCovers(List<Track> src) {
    final seen = <String>{};
    final out = <String>[];
    for (final t in src) {
      final u = t.coverUrl;
      if (u.isNotEmpty && seen.add(u)) out.add(u);
      if (out.length >= 60) break;
    }
    return out;
  }

  // ── Small shared builders ──────────────────────────────────────────────────

  Widget _sectionHeader(
    String title, {
    String? actionTitle,
    VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SectionHeader(
        title: title,
        actionTitle: actionTitle,
        onActionTap: onTap,
      ),
    );
  }

  Widget _divider(double indent) => Divider(
    height: 1,
    indent: indent,
    endIndent: _kEdge,
    color: Colors.white.withValues(alpha: 0.06),
  );

  Widget _carousel({
    required String title,
    required double height,
    required double extent,
    required int count,
    required Widget Function(int i) item,
    VoidCallback? onSeeAll,
    double gap = _kGap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title,
          actionTitle: onSeeAll == null ? null : 'See All',
          onTap: onSeeAll,
        ),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: _SearchSnapPhysics(itemExtent: extent + gap),
            padding: const EdgeInsets.symmetric(horizontal: _kEdge),
            itemCount: count,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, i) =>
                SpringIn(delayMs: (i % 5) * 32, rise: 18, child: item(i)),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _albumsCarousel(
    List<SearchAlbumItem> albums, {
    String title = 'Albums',
    VoidCallback? seeAll,
  }) {
    final w = MediaQuery.sizeOf(context).width;
    final classic = AlbumPlaylistCards.classic(context);
    final cw = classic ? AlbumPlaylistCards.square(w) : (w - 20) / 2.18 - 14;
    return _carousel(
      title: title,
      height: cw + 78,
      extent: cw,
      gap: classic ? AlbumPlaylistCards.gap : _kGap,
      count: albums.length,
      onSeeAll: seeAll,
      item: (i) {
        final a = albums[i];
        return MediaCard(
          width: cw,
          classicArtwork: classic,
          twoLineTitle: true,
          title: a.title,
          subtitle: _albumSub(a),
          imageUrl: _hiResUrl(a),
          onTap: () => _handleItemTap(a),
        );
      },
    );
  }

  Widget _playlistsCarousel(
    List<SearchPlaylistItem> playlists, {
    VoidCallback? seeAll,
  }) {
    final w = MediaQuery.sizeOf(context).width;
    final classic = AlbumPlaylistCards.classic(context);
    final cw = classic ? AlbumPlaylistCards.square(w) : (w - 20) / 2.18 - 14;
    return _carousel(
      title: 'Playlists',
      height: cw + 78,
      extent: cw,
      gap: classic ? AlbumPlaylistCards.gap : _kGap,
      count: playlists.length,
      onSeeAll: seeAll,
      item: (i) {
        final p = playlists[i];
        return MediaCard(
          width: cw,
          classicArtwork: classic,
          twoLineTitle: true,
          title: p.title,
          subtitle: _playlistSub(p),
          imageUrl: _hiResUrl(p),
          onTap: () => _handleItemTap(p),
        );
      },
    );
  }

  Widget _artistsCarousel(
    List<SearchArtistItem> artists, {
    VoidCallback? seeAll,
  }) {
    return _carousel(
      title: 'Artists',
      height: 198,
      extent: 130,
      count: artists.length,
      onSeeAll: seeAll,
      item: (i) {
        final a = artists[i];
        return PressableScale(
          scale: 0.96,
          onTap: () => _handleItemTap(a),
          child: SizedBox(
            width: 130,
            child: Column(
              children: [
                _Artwork(
                  url: _hiResUrl(a),
                  title: a.title,
                  size: 130,
                  circle: true,
                ),
                const SizedBox(height: 9),
                Text(
                  a.title,
                  style: _displayStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _videosCarousel(List<SearchVideoItem> videos, {VoidCallback? seeAll}) {
    return _carousel(
      title: 'Videos',
      height: 214,
      extent: 256,
      count: videos.length,
      onSeeAll: seeAll,
      item: (i) {
        final v = videos[i];
        final meta = _videoMeta(v);
        return PressableScale(
          scale: 0.96,
          onTap: () => _handleItemTap(v),
          child: SizedBox(
            width: 256,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _VideoThumb(video: v, imageUrl: _hiResUrl(v)),
                const SizedBox(height: 8),
                Text(
                  v.title,
                  style: _displayStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: _bodyStyle(fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// Song rows: artwork, title, artist, vertical three-dot menu.
  /// [typeLabel] adds an Apple-style "Song • " prefix to the subtitle.
  Widget _songRows(
    List<SearchSongItem> songs, {
    bool ranked = false,
    String? typeLabel,
  }) {
    return Selector<PlayerState, ({String? id, bool playing})>(
      selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
      builder: (context, active, _) {
        return Column(
          children: List.generate(songs.length, (i) {
            final s = songs[i];
            final track = s.toTrack();
            final isActive = _isTrackActive(track, active.id);
            return Column(
              children: [
                _SongRow(
                  item: s,
                  rank: ranked ? i + 1 : null,
                  typeLabel: typeLabel,
                  isActive: isActive,
                  isPlaying: isActive && active.playing,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _rememberItem(s);
                    final activeQ = _textCtrl.text.trim().isNotEmpty
                        ? _textCtrl.text.trim()
                        : _submittedQuery;
                    if (activeQ.isNotEmpty) {
                      _dataService.recordQueryAffinity(activeQ, s);
                    }
                    _playSong([track], 0);
                  },
                  onMore: (anchor) => _showMore(s, anchor: anchor),
                ),
                if (i < songs.length - 1) _divider(ranked ? 117 : 87),
              ],
            );
          }),
        );
      },
    );
  }

  Widget _moreButton(ValueChanged<Offset?> onTap) {
    return Builder(
      builder: (context) => PressableScale(
        scale: 0.88,
        onTap: () => onTap(ZenDropdown.anchorOf(context)),
        child: const Padding(
          padding: EdgeInsets.all(8),
          child: Icon(
            Icons.more_vert_rounded,
            size: 22,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Phase: Landing  (search bar · category grid)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildProfileAvatar(BuildContext context) {
    return Builder(
      builder: (buttonContext) => Tooltip(
        message: 'Search options',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            final selection = await ZenDropdown.showCompact<String>(
              context: buttonContext,
              anchor: ZenDropdown.anchorOf(buttonContext),
              options: const [(value: 'profile', label: 'Profile')],
            );
            if (selection == 'profile' && context.mounted) {
              Navigator.of(context, rootNavigator: true).push(
                CupertinoPageRoute<void>(builder: (_) => const ProfileScreen()),
              );
            }
          },
          child: AppleGlass(
            borderRadius: BorderRadius.circular(17),
            shadow: false,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Center(
                child: ListenableBuilder(
                  listenable: LiquidGlassController.instance,
                  builder: (_, _) => Icon(
                    Icons.more_vert_rounded,
                    size: 21,
                    color: LiquidGlassController.instance.headerForeground,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _phaseSlivers(
    _SearchViewPhase phase,
    _SearchCategorySpec? category,
    double topPad,
    double barBlock,
  ) {
    switch (phase) {
      case _SearchViewPhase.landing:
        return [
          SliverToBoxAdapter(child: _landingHeader()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(_kEdge, 0, _kEdge, 26),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 12,
                childAspectRatio: 16 / 9,
              ),
              delegate: SliverChildBuilderDelegate((context, i) {
                final cat = _kSearchCategories[i];
                return ValueListenableBuilder<List<Track>>(
                  valueListenable: CatalogDataSource.tracksNotifier,
                  builder: (_, catalog, _) => _LazyBrowseTile(
                    key: ValueKey(cat.title),
                    spec: cat,
                    index: i,
                    covers: _landingCovers(catalog),
                    onTap: () => _openCategory(cat),
                  ),
                );
              }, childCount: _kSearchCategories.length),
            ),
          ),
        ];
      case _SearchViewPhase.recents:
        return [SliverToBoxAdapter(child: _buildRecents())];
      case _SearchViewPhase.suggestions:
        if (_libraryScope) return [_buildLibraryResults(submitted: false)];
        final typed = _textCtrl.text.trim();
        final suggestions = <String>{
          ..._liveSuggestions,
          if (typed.isNotEmpty) typed,
        }.take(4).toList();
        final media = _liveSuggestedEntities.where(_isSupportedMedia).toList();
        return [
          SliverList(
            delegate: SliverChildBuilderDelegate((context, i) {
              final suggestion = suggestions[i];
              return Column(
                children: [
                  InkWell(
                    onTap: () => _submitSearch(suggestion),
                    child: SizedBox(
                      height: 46,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: _kEdge),
                        child: Row(
                          children: [
                            const Icon(
                              CupertinoIcons.search,
                              size: 19,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _highlighted(
                                suggestion,
                                typed.toLowerCase(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _divider(_kEdge),
                ],
              );
            }, childCount: suggestions.length),
          ),
          _mediaSliver(media, mixed: true, animationKey: 'live'),
          if (_liveMediaLoading && media.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CupertinoActivityIndicator(radius: 10)),
              ),
            ),
        ];
      case _SearchViewPhase.loading:
        return [
          SliverToBoxAdapter(
            child: SizedBox(
              height: math.max(
                120.0,
                (MediaQuery.sizeOf(context).height - barBlock - _kTabsH - 180) *
                    .65,
              ),
              child: const Center(
                child: CupertinoActivityIndicator(radius: 12),
              ),
            ),
          ),
        ];
      case _SearchViewPhase.results:
        if (_libraryScope) return [_buildLibraryResults(submitted: true)];
        final r = _searchResults;
        final items = switch (_selectedFilter) {
          SearchFilter.all => _overviewItems(r),
          SearchFilter.songs => r.songs,
          SearchFilter.artists => r.artists,
          SearchFilter.albums => r.albums,
          SearchFilter.featuredPlaylists ||
          SearchFilter.communityPlaylists => r.playlists,
          SearchFilter.videos => r.videos,
        };
        return [
          if (r.correctedQuery?.isNotEmpty ?? false)
            SliverToBoxAdapter(child: _buildDidYouMean(r.correctedQuery!)),
          if (items.isEmpty)
            SliverToBoxAdapter(child: _buildEmptyResults())
          else
            _mediaSliver(
              items,
              mixed: _selectedFilter == SearchFilter.all,
              animationKey: '${_selectedFilter.name}|$_submittedQuery',
            ),
        ];
      case _SearchViewPhase.category:
        return [
          SliverToBoxAdapter(
            child: _buildCategoryPage(
              category!,
              topPad,
              key: ValueKey('phase_category_${category.title}'),
            ),
          ),
        ];
    }
  }

  bool _isSupportedMedia(SearchItem item) =>
      item is SearchSongItem ||
      item is SearchArtistItem ||
      item is SearchAlbumItem ||
      item is SearchPlaylistItem ||
      item is SearchVideoItem;

  Widget _mediaSliver(
    List<SearchItem> items, {
    required bool mixed,
    required String animationKey,
  }) {
    // A single bounded entrance for the visible rows; never animate the full list.
    final reduce = _reduceSearchMotion;
    final direction = _tabDir;
    return SliverList(
      key: ValueKey('media_$animationKey'),
      delegate: SliverChildBuilderDelegate((context, i) {
        final item = items[i];
        final row = _compactRow(item, mixed: mixed);
        if (reduce || animationKey == 'live' || i >= 6)
          return KeyedSubtree(
            key: ValueKey('${item.type.name}|${item.id}'),
            child: row,
          );
        return TweenAnimationBuilder<double>(
          key: ValueKey('${item.type.name}|${item.id}'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: row,
          builder: (_, t, child) => Transform.translate(
            offset: Offset((1 - t) * 8 * direction, 0),
            child: child,
          ),
        );
      }, childCount: items.length),
    );
  }

  Widget _landingHeader() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(_kEdge, 4, _kEdge, 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Search',
              style: _displayStyle(fontSize: 32, fontWeight: FontWeight.w700),
            ),
            _buildProfileAvatar(context),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: _kEdge),
        child: _searchField(launcher: true),
      ),
      const SizedBox(height: 14),
    ],
  );

  // ═══════════════════════════════════════════════════════════════════════════
  // Phase: Recents  ("Recently Searched" – field focused, nothing typed)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildRecents({Key? key}) {
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ValueListenableBuilder<List<String>>(
          valueListenable: _dataService.recentsNotifier,
          builder: (context, recents, _) {
            if (recents.isEmpty) return const SizedBox.shrink();
            final seen = <String>{};
            final visible = recents
                .where((q) {
                  final m = _recentMeta[_norm(q)];
                  return seen.add(
                    m == null
                        ? 'q|${_norm(q)}'
                        : '${m.kind}|${_norm(m.title)}|${_norm(m.sub)}',
                  );
                })
                .take(12)
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _recentsHeader(),
                ...List.generate(
                  visible.length,
                  (i) => _recentRow(visible[i], i),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _recentsHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_kEdge, 10, _kEdge, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Recently Searched',
              style: _displayStyle(fontSize: 20, letterSpacing: -0.2),
            ),
          ),
          PressableScale(
            scale: 0.92,
            onTap: () {
              HapticFeedback.lightImpact();
              _dataService.clearRecents();
              _recentItems.clear();
              _recentMeta.clear();
              _saveMeta();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                'Clear',
                style: _bodyStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: _kRed,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recentRow(String q, int i) {
    final key = _norm(q);
    final live = _recentItems[key];
    final meta = _recentMeta[key];
    final isArtist = meta?.kind == 'artist' || live is SearchArtistItem;
    final isVideo = meta?.kind == 'video' || live is SearchVideoItem;
    final isPlayable =
        live is SearchSongItem ||
        live is SearchVideoItem ||
        meta?.kind == 'song' ||
        meta?.kind == 'video';

    final String artUrl = meta?.image ?? (live != null ? _hiResUrl(live) : '');
    final String artTitle = meta?.title ?? (live?.title ?? q);

    final Widget leading = (artUrl.isNotEmpty || meta != null || live != null)
        ? (isVideo
              ? _Artwork(
                  url: artUrl,
                  title: artTitle,
                  size: _kResultArt,
                  width: _kResultArt * 16 / 9,
                  radius: 4,
                )
              : _Artwork(
                  url: artUrl,
                  title: artTitle,
                  size: _kResultArt,
                  circle: isArtist,
                  radius: 4,
                ))
        : Container(
            width: _kResultArt,
            height: _kResultArt,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              CupertinoIcons.search,
              size: 20,
              color: AppColors.textSecondary,
            ),
          );

    return Dismissible(
      key: ValueKey('recent_$q'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) {
        HapticFeedback.selectionClick();
        _removeRecent(q);
      },
      background: Container(
        color: _kRed,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 26),
        child: const Icon(CupertinoIcons.delete, color: Colors.white),
      ),
      child: Material(
        color: Colors.black,
        child: Column(
          children: [
            InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                if (live != null) {
                  _handleItemTap(live);
                } else if (meta != null) {
                  _openMeta(meta, q);
                } else {
                  _submitSearch(q);
                }
              },
              child: Padding(
                padding: const EdgeInsets.only(
                  left: 3,
                  right: 8,
                  top: 8,
                  bottom: 8,
                ),
                child: Row(
                  children: [
                    AnimatedBuilder(
                      animation: LibraryStore.instance,
                      builder: (context, _) {
                        final store = LibraryStore.instance;
                        final id = meta?.id ?? live?.id;
                        final favourite = isArtist
                            ? store.isFollowing(artTitle)
                            : isPlayable && store.isLikedId(id);
                        return SizedBox(
                          width: 14,
                          child: favourite
                              ? const Icon(
                                  CupertinoIcons.star_fill,
                                  color: Color(0xFFFFD60A),
                                  size: 10,
                                )
                              : null,
                        );
                      },
                    ),
                    leading,
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meta?.title ?? (live?.title ?? q),
                            style: _bodyStyle(
                              fontSize: _kResultTitle,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if ((meta != null && meta.sub.isNotEmpty) ||
                              (live != null && _typeSub(live).isNotEmpty)) ...[
                            const SizedBox(height: 2),
                            Text(
                              meta?.sub ?? (live != null ? _typeSub(live) : ''),
                              style: _bodyStyle(
                                fontSize: _kResultSubtitle,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF8E8E93),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (isPlayable)
                      _moreButton((anchor) {
                        if (live != null) {
                          _showMore(live, anchor: anchor);
                        } else if (meta != null) {
                          final rawId = (meta.id != null && meta.id!.isNotEmpty)
                              ? meta.id!
                              : 'yt-${_norm(meta.title)}';
                          final isVid = meta.kind == 'video';
                          final stored = LibraryStore.instance.allLibraryTracks
                              .where((t) => t.id == rawId)
                              .firstOrNull;
                          final track =
                              stored ??
                              Track(
                                id: isVid && !rawId.startsWith('yt-')
                                    ? 'yt-$rawId'
                                    : rawId,
                                title: meta.title,
                                artist: _cleanSub(
                                  meta.rawSub,
                                ).split(' · ').first,
                                album: isVid ? 'Music Video' : 'Single',
                                coverUrl: meta.image,
                                durationSeconds: meta.durationSeconds ?? 210,
                                isVideo: isVid,
                              );
                          ZenDropdown.showTrackMenu(
                            context: context,
                            track: track,
                            anchor: anchor,
                          );
                        }
                      })
                    else if (meta == null && live == null)
                      PressableScale(
                        scale: 0.88,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _removeRecent(q);
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            CupertinoIcons.xmark,
                            size: 15,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            _divider(_kEdge),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Phase: Suggestions
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _highlighted(String text, String queryLower) {
    final idx = queryLower.isEmpty
        ? -1
        : text.toLowerCase().indexOf(queryLower);
    final style = _bodyStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      color: const Color(0xFF8E8E93),
    );
    if (idx < 0 || idx + queryLower.length > text.length)
      return Text(
        text,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    final end = idx + queryLower.length;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: text.substring(0, idx)),
          TextSpan(
            text: text.substring(idx, end),
            style: const TextStyle(color: Colors.white),
          ),
          TextSpan(text: text.substring(end)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  List<({Track track, String searchable})>? _libraryTrackIndex;
  String? _libraryRowsKey;
  List<Widget Function(BuildContext)> _libraryRows = const [];

  void _invalidateLibraryIndex() {
    _libraryTrackIndex = null;
    _libraryRowsKey = null;
    _libraryRows = const [];
  }

  Widget _buildLibraryResults({required bool submitted}) {
    final store = LibraryStore.instance;
    final q = _textCtrl.text.trim().toLowerCase();
    bool matches(String value) => value.toLowerCase().contains(q);
    final filter = submitted ? _selectedFilter : SearchFilter.all;
    final mixed = filter == SearchFilter.all;
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final cacheKey = '${filter.name}|$q';
        if (_libraryRowsKey != cacheKey) {
          final rows = <Widget Function(BuildContext)>[];
          if (mixed ||
              filter == SearchFilter.songs ||
              filter == SearchFilter.videos) {
            final index = _libraryTrackIndex ??= store.allLibraryTracks
                .map(
                  (track) => (
                    track: track,
                    searchable: '${track.title} ${track.artist} ${track.album}'
                        .toLowerCase(),
                  ),
                )
                .toList(growable: false);
            for (final entry in index) {
              final track = entry.track;
              if (!(mixed ||
                  (track.isVideo
                      ? filter == SearchFilter.videos
                      : filter == SearchFilter.songs)))
                continue;
              if (!entry.searchable.contains(q)) continue;
              rows.add(
                (context) => _searchRow(
                  title: track.title,
                  subtitle: mixed
                      ? '${track.isVideo ? 'Music Video' : 'Song'} · ${track.artist}'
                      : track.artist,
                  image: track.coverUrl,
                  video: track.isVideo,
                  favourite: store.isLiked(track),
                  onTap: () {
                    _rememberLibraryTrack(track);
                    _playSong([track], 0);
                    if (track.isVideo) PlayerShell.requestOpen();
                  },
                  onMore: (anchor) => ZenDropdown.showTrackMenu(
                    context: context,
                    track: track,
                    anchor: anchor,
                  ),
                ),
              );
            }
          }
          if (mixed || filter == SearchFilter.artists) {
            for (final artist in store.followedArtists) {
              if (!matches(artist.name)) continue;
              rows.add(
                (context) => _compactRow(
                  SearchArtistItem(
                    id: artist.name,
                    title: artist.name,
                    subtitle: 'Artist',
                    thumbnailUrl: artist.cover,
                    thumbnailUrlHiRes: artist.cover,
                  ),
                  mixed: mixed,
                ),
              );
            }
          }
          if (mixed || filter == SearchFilter.albums) {
            for (final album in store.savedAlbums) {
              if (!matches('${album.title} ${album.artist}')) continue;
              rows.add(
                (context) => _compactRow(
                  SearchAlbumItem(
                    id: '${album.title}|${album.artist}',
                    title: album.title,
                    subtitle: album.artist,
                    thumbnailUrl: album.cover,
                    thumbnailUrlHiRes: album.cover,
                  ),
                  mixed: mixed,
                ),
              );
            }
          }
          if (mixed ||
              filter == SearchFilter.featuredPlaylists ||
              filter == SearchFilter.communityPlaylists) {
            for (final playlist in store.playlists) {
              if (!matches(playlist.name)) continue;
              final tracks = store.playlistTracks(playlist);
              rows.add(
                (context) => _searchRow(
                  title: playlist.name,
                  subtitle:
                      '${mixed ? 'Playlist · ' : ''}${tracks.length} songs',
                  image: tracks.isEmpty ? '' : tracks.first.coverUrl,
                  onTap: () => _openLibraryPlaylist(playlist),
                ),
              );
            }
          }
          _libraryRows = rows;
          _libraryRowsKey = cacheKey;
        }
        final visibleRows = _libraryRows;
        return visibleRows.isEmpty
            ? SliverToBoxAdapter(
                child: _buildEmptyNotice('No results in Your Library.'),
              )
            : SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => visibleRows[i](context),
                  childCount: visibleRows.length,
                ),
              );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Phase: Category page (own layout: hero + browse sections)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildCategoryPage(
    _SearchCategorySpec spec,
    double topPad, {
    Key? key,
  }) {
    final songs = _catSongs;
    final visibleSongs = _catSongsExpanded || songs.length <= 10
        ? songs
        : songs.take(10).toList();
    final catIndex = _kSearchCategories.indexOf(spec);
    final loaded = <String>[
      for (final s in _catSongs)
        if (s.thumbnailUrl.isNotEmpty) s.thumbnailUrl,
      for (final a in _catAlbums)
        if (_hiResUrl(a).isNotEmpty) _hiResUrl(a),
    ];
    final covers = loaded.isNotEmpty
        ? loaded
        : _catalogCovers(CatalogDataSource.allTracks);
    final nothing =
        !_catLoading &&
        songs.isEmpty &&
        _catAlbums.isEmpty &&
        _catArtists.isEmpty &&
        _catPlaylists.isEmpty &&
        _catVideos.isEmpty;

    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CategoryHero(
          spec: spec,
          index: catIndex < 0 ? 0 : catIndex,
          covers: covers,
          topPad: topPad,
          onPlay: () {
            if (songs.isEmpty) return;
            HapticFeedback.mediumImpact();
            _playSong(
              songs.map((s) => s.toTrack()).toList(),
              0,
              title: spec.title,
            );
          },
          onShuffle: () {
            if (songs.isEmpty) return;
            HapticFeedback.mediumImpact();
            final t = songs.map((s) => s.toTrack()).toList()..shuffle();
            _playSong(t, 0, title: spec.title);
          },
        ),
        if (_catLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CupertinoActivityIndicator(radius: 13)),
          ),
        if (nothing) _buildEmptyNotice('Nothing found in ${spec.title}.'),
        if (songs.isNotEmpty) ...[
          _sectionHeader(
            'Top Songs',
            actionTitle: songs.length > 10
                ? (_catSongsExpanded ? 'Show Less' : 'Show All')
                : null,
            onTap: () => setState(() => _catSongsExpanded = !_catSongsExpanded),
          ),
          _songRows(visibleSongs, ranked: true),
          const SizedBox(height: 18),
        ],
        if (_catAlbums.isNotEmpty) _albumsCarousel(_catAlbums),
        if (_catArtists.isNotEmpty) _artistsCarousel(_catArtists),
        if (_catPlaylists.isNotEmpty) _playlistsCarousel(_catPlaylists),
        if (_catVideos.isNotEmpty) _videosCarousel(_catVideos),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Phase: Results
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildDidYouMean(String correction) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_kEdge, 10, _kEdge, 4),
      child: PressableScale(
        scale: 0.97,
        onTap: () => _submitSearch(correction, filter: _selectedFilter),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(26),
          ),
          child: RichText(
            text: TextSpan(
              style: _bodyStyle(fontSize: 13.5),
              children: [
                const TextSpan(text: 'Did you mean '),
                TextSpan(
                  text: correction,
                  style: _bodyStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _kBlue,
                  ),
                ),
                const TextSpan(text: '?'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyResults() {
    final displayQuery = _submittedQuery.isNotEmpty
        ? _submittedQuery
        : _textCtrl.text.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 68, 32, 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No Results for "$displayQuery"',
              style: _displayStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Check the spelling or try a new search.',
              style: _bodyStyle(fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyNotice(String text) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CupertinoActivityIndicator(radius: 12)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Center(
        child: Text(
          text,
          style: _bodyStyle(fontSize: 15),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  // ── Overview ("Top Results" tab) ───────────────────────────────────────────

  List<SearchItem> _overviewItems(SearchResult r) {
    if (identical(_overviewSource, r) && _overviewQuery == _submittedQuery)
      return _overviewCache;
    final queries = <String>{
      _norm(_submittedQuery),
      _norm(r.originalQuery),
      if (r.correctedQuery != null) _norm(r.correctedQuery!),
    }..removeWhere((q) => q.isEmpty);
    final ranked = _rankTopResults(r, queries.toList());
    final items = <SearchItem>[
      ...ranked.map((e) => e.item),
      if (r.topResult != null) r.topResult!.item,
      ...r.sections.values.expand((items) => items),
    ];
    final seen = <String>{};
    final visible = items
        .where(
          (item) =>
              (item is SearchSongItem ||
                  item is SearchArtistItem ||
                  item is SearchAlbumItem ||
                  item is SearchPlaylistItem ||
                  item is SearchVideoItem) &&
              seen.add('${item.type.name}|${item.id}'),
        )
        .toList();
    _overviewSource = r;
    _overviewQuery = _submittedQuery;
    return _overviewCache = visible;
  }

  // ── Top-result ranking ─────────────────────────────────────────────────────
  // The data service's own "top result" is only a hint (small boost). The
  // winner is whatever actually matches the query best, so searching a song
  // or album title no longer forces the artist profile to the top.

  double _scoreItem(SearchItem item, List<String> queries, SearchLayoutMode m) {
    final secondary = item is SearchArtistItem ? '' : item.subtitle;
    final normTitle = _norm(item.title);

    double directTitleScore = 0.0;
    for (final q in queries) {
      final nq = _norm(q);
      if (nq.isEmpty) continue;
      if (normTitle == nq) {
        directTitleScore = math.max(directTitleScore, 1.0);
      } else if (normTitle.startsWith(nq) && nq.length >= 3) {
        directTitleScore = math.max(
          directTitleScore,
          0.90 + 0.10 * (nq.length / normTitle.length).clamp(0.0, 1.0),
        );
      } else if (nq.startsWith(normTitle) && normTitle.length >= 3) {
        directTitleScore = math.max(directTitleScore, 0.88);
      } else if (normTitle.contains(nq)) {
        directTitleScore = math.max(directTitleScore, 0.72);
      }
    }

    var s = directTitleScore;
    for (final q in queries) {
      s = math.max(s, _matchScore(q, item.title, secondary));
    }

    final isDirectTitleMatch = directTitleScore >= 0.72;

    final w = switch (item) {
      SearchArtistItem _ => switch (m) {
        SearchLayoutMode.exactArtist => 1.45,
        SearchLayoutMode.artistType => 1.30,
        SearchLayoutMode.songTitle => 0.65,
        SearchLayoutMode.albumOrPlaylist => 0.65,
        _ => isDirectTitleMatch ? 1.35 : 0.60,
      },
      SearchAlbumItem _ => switch (m) {
        SearchLayoutMode.albumOrPlaylist => 1.45,
        SearchLayoutMode.exactArtist => 0.90,
        SearchLayoutMode.songTitle => 0.85,
        _ => isDirectTitleMatch ? 1.35 : 0.70,
      },
      SearchPlaylistItem _ => switch (m) {
        SearchLayoutMode.albumOrPlaylist => 1.45,
        SearchLayoutMode.exactArtist => 0.80,
        SearchLayoutMode.songTitle => 0.80,
        _ => isDirectTitleMatch ? 1.30 : 0.70,
      },
      SearchSongItem _ => switch (m) {
        SearchLayoutMode.songTitle => 1.40,
        SearchLayoutMode.exactArtist => isDirectTitleMatch ? 1.25 : 0.85,
        SearchLayoutMode.albumOrPlaylist => isDirectTitleMatch ? 1.20 : 0.85,
        _ => isDirectTitleMatch ? 1.35 : 0.85,
      },
      SearchVideoItem _ => 0.80,
      _ => 0.75,
    };

    // Popularity bonuses based on streams, views, followers, and official credentials
    double popBonus = 0.0;
    if (item is SearchArtistItem) {
      final subs =
          item.subscriberCount ??
          QueryPreprocessor.parseCountString(item.subscriberText);
      if (subs > 0) {
        // Logarithmic scale: 20M+ followers -> +0.14, 1M+ -> +0.10, 100K+ -> +0.06
        popBonus += (math.log(1.0 + subs) / math.ln10 / 7.5).clamp(0.0, 0.14);
      }
      if (item.isVerified) popBonus += 0.06;
    } else if (item is SearchSongItem) {
      if (item.isOfficialAudio) popBonus += 0.06;
      if (item.durationSeconds >= 60 && item.durationSeconds <= 450) {
        popBonus += 0.03;
      }
      final rankBonus =
          (1.0 / (1.0 + (item.rawRank < 0 ? 10 : item.rawRank))) * 0.08;
      popBonus += rankBonus;
    } else if (item is SearchAlbumItem) {
      if (item.albumType.toLowerCase() == 'album') popBonus += 0.06;
      final rankBonus =
          (1.0 / (1.0 + (item.rawRank < 0 ? 10 : item.rawRank))) * 0.06;
      popBonus += rankBonus;
    } else if (item is SearchPlaylistItem) {
      if (item.isOfficial) popBonus += 0.08;
      final rankBonus =
          (1.0 / (1.0 + (item.rawRank < 0 ? 10 : item.rawRank))) * 0.05;
      popBonus += rankBonus;
    } else if (item is SearchVideoItem) {
      final views = item.views > 0
          ? item.views
          : QueryPreprocessor.parseCountString(item.viewCountText);
      if (views > 0) {
        if (views < 5000) {
          popBonus -= 0.12;
        } else {
          if (views >= 100000000) {
            popBonus += 0.14;
          } else if (views >= 10000000) {
            popBonus += 0.10;
          } else if (views >= 1000000) {
            popBonus += 0.06;
          }
          popBonus += (math.log(1.0 + views) / math.ln10 / 8.5).clamp(
            0.0,
            0.08,
          );
        }
      }
    }

    return (s * w) + popBonus;
  }

  List<_TopCand> _rankTopResults(SearchResult r, List<String> queries) {
    final mode = r.intent.layoutMode;
    final cands = <String, _TopCand>{};

    String keyOf(SearchItem i) =>
        '${i.runtimeType}|${_norm(i.title)}|${_norm(i.subtitle)}';

    final serviceTop = r.topResult?.item;
    final serviceKey = serviceTop == null ? null : keyOf(serviceTop);
    final isVideoIntent =
        r.intent.intentType == SearchItemType.video ||
        _selectedFilter == SearchFilter.videos;

    void add(SearchItem item) {
      if (item is SearchVideoItem) {
        final k = keyOf(item);
        // Keep videos out of audio overview UNLESS explicitly a verified Top Card or video query
        if (!isVideoIntent && k != serviceKey) {
          return;
        }
        if (!MusicVideoFilter.isLegitMusicVideo(
          title: item.title,
          subtitle: item.subtitle,
          channel: item.channel,
          durationText: item.durationText,
        )) {
          return;
        }
      }
      if (item is SearchSongItem &&
          item.durationSeconds < 25 &&
          item.durationSeconds > 0) {
        return;
      }

      final k = keyOf(item);
      if (cands.containsKey(k)) return;

      final uiScore = _scoreItem(item, queries, mode);
      var score = item.finalScore > 0
          ? (item.finalScore * 0.65) + (uiScore * 0.35)
          : uiScore;
      if (k == serviceKey && score >= 0.35) {
        score += 0.08;
      }
      cands[k] = _TopCand(item, score);
    }

    if (serviceTop != null) add(serviceTop);
    r.songs.take(25).forEach(add);
    r.albums.take(25).forEach(add);
    r.artists.take(20).forEach(add);
    r.playlists.take(25).forEach(add);
    r.videos.take(20).forEach(add);

    final sorted = cands.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    if (sorted.isEmpty) {
      if (serviceTop != null) return [_TopCand(serviceTop, 1.0)];
      return const [];
    }

    // Strict layout mode top result priority: only promote matching type if competitive in relevance.
    final bestOverall = sorted.first.score;
    if (mode == SearchLayoutMode.exactArtist) {
      final bestArtist = sorted
          .where((c) => c.item is SearchArtistItem)
          .firstOrNull;
      if (bestArtist != null &&
          bestArtist != sorted.first &&
          bestArtist.score >= bestOverall - 0.15) {
        sorted.remove(bestArtist);
        sorted.insert(0, bestArtist);
      }
    } else if (mode == SearchLayoutMode.albumOrPlaylist) {
      final bestAlbumOrPl = sorted
          .where(
            (c) => c.item is SearchAlbumItem || c.item is SearchPlaylistItem,
          )
          .firstOrNull;
      if (bestAlbumOrPl != null &&
          bestAlbumOrPl != sorted.first &&
          bestAlbumOrPl.score >= bestOverall - 0.15) {
        sorted.remove(bestAlbumOrPl);
        sorted.insert(0, bestAlbumOrPl);
      }
    } else if (mode == SearchLayoutMode.songTitle) {
      final bestSong = sorted
          .where((c) => c.item is SearchSongItem)
          .firstOrNull;
      if (bestSong != null &&
          bestSong != sorted.first &&
          bestSong.score >= bestOverall - 0.12) {
        sorted.remove(bestSong);
        sorted.insert(0, bestSong);
      }
    }

    if (sorted.first.score < 0.32) {
      if (serviceTop != null) return [_TopCand(serviceTop, 1.0)];
      if (r.songs.isNotEmpty) return [_TopCand(r.songs.first, 1.0)];
      return const [];
    }

    final out = <_TopCand>[sorted.first];
    for (final c in sorted.skip(1)) {
      if (out.length >= 4) break;
      if (c.score >= 0.42) out.add(c);
    }
    return out;
  }

  /// Secondary top results: Apple Music rows → "Song • Artist", "Album • …"
  Widget _searchRow({
    required String title,
    required String subtitle,
    required String image,
    bool artist = false,
    bool video = false,
    bool favourite = false,
    bool active = false,
    bool playing = false,
    required VoidCallback onTap,
    ValueChanged<Offset?>? onMore,
  }) {
    return Material(
      color: Colors.black,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            SizedBox(
              height: _kResultRow,
              child: Padding(
                padding: const EdgeInsets.only(left: 3, right: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      child: favourite
                          ? const Icon(
                              CupertinoIcons.star_fill,
                              size: 10,
                              color: Color(0xFFFFD60A),
                            )
                          : null,
                    ),
                    _Artwork(
                      url: image,
                      title: title,
                      size: _kResultArt,
                      width: video ? _kResultArt * 16 / 9 : _kResultArt,
                      radius: 4,
                      circle: artist,
                      active: active,
                      playing: playing,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _bodyStyle(
                              fontSize: _kResultTitle,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              letterSpacing: 0,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _bodyStyle(
                                fontSize: _kResultSubtitle,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF8E8E93),
                                letterSpacing: 0,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (onMore != null) _moreButton(onMore),
                  ],
                ),
              ),
            ),
            const Divider(
              height: 1,
              thickness: .5,
              indent: 17,
              color: Color(0xFF292929),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactRow(SearchItem item, {bool mixed = true}) {
    final track = switch (item) {
      SearchSongItem s => s.toTrack(),
      SearchVideoItem v => v.toTrack(),
      _ => null,
    };
    final sub = switch (item) {
      SearchSongItem s =>
        s.artists.isNotEmpty
            ? ArtistRef.formatList(s.artists)
            : _cleanSub(s.subtitle),
      SearchArtistItem _ => '',
      SearchAlbumItem a => _albumSub(a),
      SearchPlaylistItem p => _playlistSub(p),
      SearchVideoItem v => v.channel ?? _cleanSub(v.subtitle),
      _ => _cleanSub(item.subtitle),
    };
    final label = _typeLabel(item);
    final subtitle = mixed && label.isNotEmpty
        ? (sub.isEmpty ? label : '$label · $sub')
        : sub;
    final store = LibraryStore.instance;
    return Selector<PlayerState, ({bool active, bool playing})>(
      selector: (_, p) {
        final active =
            track != null && _isTrackActive(track, p.currentTrack?.id);
        return (active: active, playing: active && p.isPlaying);
      },
      builder: (context, playback, _) => AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final active = playback.active;
          return _searchRow(
            title: item.title,
            subtitle: subtitle,
            image: _hiResUrl(item),
            artist: item is SearchArtistItem,
            video: item is SearchVideoItem,
            active: active,
            playing: active && playback.playing,
            favourite: track != null
                ? store.isLiked(track)
                : item is SearchArtistItem && store.isFollowing(item.title),
            onTap: () => _handleItemTap(item),
            onMore: track == null
                ? null
                : (anchor) => _showMore(item, anchor: anchor),
          );
        },
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Reusable rows / artwork
// ═════════════════════════════════════════════════════════════════════════════

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.url,
    required this.title,
    required this.size,
    this.width,
    this.radius = 6.0,
    this.circle = false,
    this.active = false,
    this.playing = false,
  });

  final String url;
  final String title;
  final double size;
  final double? width;
  final double radius;
  final bool circle;
  final bool active;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final w = width ?? size;
    final br = BorderRadius.circular(circle ? size / 2 : radius);
    final fallback = MonogramAvatar(name: title, size: size, isCircle: circle);
    final decodeWidth = (w * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(96, 480)
        .toInt();
    return SizedBox(
      width: w,
      height: size,
      child: ClipRRect(
        borderRadius: br,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ZenCachedArtwork(
              url: url,
              targetSize: decodeWidth,
              memCacheWidth: decodeWidth,
              fadeInDuration: const Duration(milliseconds: 100),
              isArtistAvatar: circle,
              fit: BoxFit.cover,
              errorWidget: fallback,
            ),
            if (active)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.46),
                child: Center(
                  child: EqualizerBars(
                    color: Colors.white,
                    size: size > 70 ? 30 : 16,
                    isPlaying: playing,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.item,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
    required this.onMore,
    this.rank,
    this.typeLabel,
  });

  final SearchSongItem item;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;
  final ValueChanged<Offset?> onMore;
  final int? rank;
  final String? typeLabel;

  @override
  Widget build(BuildContext context) {
    final cleaned = _cleanSub(item.subtitle);
    final sub = typeLabel == null
        ? cleaned
        : (cleaned.isEmpty ? typeLabel! : '$typeLabel • $cleaned');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _kEdge, vertical: 8),
        child: Row(
          children: [
            if (rank != null)
              SizedBox(
                width: 30,
                child: Text(
                  '$rank',
                  style: _displayStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            _Artwork(
              url: item.thumbnailUrl.isNotEmpty
                  ? item.thumbnailUrl
                  : item.thumbnailUrlHiRes,
              title: item.title,
              size: 54,
              radius: 8,
              active: isActive,
              playing: isPlaying,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: _displayStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: isActive
                          ? AppColors.accent
                          : AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (sub.isNotEmpty || item.isExplicit) ...[
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (item.isExplicit) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              'E',
                              style: _bodyStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (sub.isNotEmpty)
                          Flexible(
                            child: Text(
                              sub,
                              style: _bodyStyle(fontSize: 13.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Builder(
              builder: (context) => PressableScale(
                scale: 0.88,
                onTap: () => onMore(ZenDropdown.anchorOf(context)),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 22,
                    color: AppColors.textSecondary,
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

/// Full 16:9 video thumbnail (never cropped to 1:1).
class _VideoThumb extends StatelessWidget {
  const _VideoThumb({required this.video, required this.imageUrl});

  final SearchVideoItem video;
  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    final clean = (video.videoId != null && video.videoId!.isNotEmpty)
        ? video.videoId!
        : video.id.replaceFirst('yt-', '');
    final prefixed = clean.startsWith('yt-') ? clean : 'yt-$clean';

    return Selector<PlayerState, ({String? id, bool playing})>(
      selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
      builder: (context, active, _) {
        final isActive = active.id == clean || active.id == prefixed;
        return AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ZenCachedArtwork(
                  url: imageUrl,
                  fallbackVideoId: clean,
                  targetSize: 400,
                  memCacheWidth: 480,
                  fit: BoxFit.cover,
                  errorWidget: const ColoredBox(color: AppColors.surface),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0x55000000)],
                    ),
                  ),
                ),
                if (isActive)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Center(
                      child: EqualizerBars(
                        color: Colors.white,
                        size: 30,
                        isPlaying: active.playing,
                      ),
                    ),
                  ),
                if (video.durationText.isNotEmpty)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        video.durationText,
                        style: _bodyStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Category hero + tiles
// ═════════════════════════════════════════════════════════════════════════════

Color _hue(Color c, double deg, {double l = 0}) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withHue((hsl.hue + deg + 360) % 360)
      .withLightness((hsl.lightness + l).clamp(0.0, 1.0))
      .toColor();
}

/// Animated mesh gradient: drifting soft colour blobs on a dark base.
class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.t, required this.pal, required this.seed});

  final double t;
  final List<Color> pal;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = pal[0]);
    const fx = [1, 1, 2, 1];
    const fy = [1, 2, 1, 2];
    final r = math.max(size.width, size.height) * 0.8;
    for (var i = 0; i < 4; i++) {
      final ph = seed * 1.7 + i * 1.57;
      final c = Offset(
        size.width * (0.5 + 0.55 * math.sin(2 * math.pi * t * fx[i] + ph)),
        size.height *
            (0.5 + 0.55 * math.cos(2 * math.pi * t * fy[i] + ph * 1.3)),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  pal[i + 1].withValues(alpha: 0.95),
                  pal[i + 1].withValues(alpha: 0.0),
                ],
              ).createShader(
                Rect.fromCircle(center: c, radius: r * (0.7 + 0.1 * i)),
              ),
      );
    }
    // Legibility shade (bottom-left) for the title.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Colors.black.withValues(alpha: 0.40), Colors.transparent],
          stops: const [0.0, 0.62],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _MeshPainter old) =>
      old.t != t || old.seed != seed;
}

/// Small artwork card used inside category art (cover image or gradient+icon).
class _MiniCard extends StatelessWidget {
  const _MiniCard({
    required this.url,
    required this.size,
    required this.pal,
    required this.icon,
    this.circle = false,
  });

  final String url;
  final double size;
  final List<Color> pal;
  final IconData icon;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(circle ? size / 2 : size * 0.18);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: br,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [pal[2], pal[3]],
                ),
              ),
              child: Icon(
                icon,
                size: size * 0.4,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
            if (url.isNotEmpty)
              CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: (size * 3).round().clamp(96, 360).toInt(),
                fadeInDuration: const Duration(milliseconds: 140),
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            if (circle)
              Center(
                child: Container(
                  width: size * 0.16,
                  height: size * 0.16,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C0C0F),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.45),
                      width: 1,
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

/// Mesh background + floating cover cards. Each category gets its own palette
/// and one of 4 layouts: fan · cascade · spinning vinyl · diagonal trio.
class _CategoryArt extends StatefulWidget {
  const _CategoryArt({
    required this.spec,
    required this.index,
    required this.covers,
    this.areaFrac = 0.82,
    this.topInset = 0,
    this.animate = true,
  });

  final _SearchCategorySpec spec;
  final int index;
  final List<String> covers;
  final double areaFrac;
  final double topInset;
  final bool animate;

  @override
  State<_CategoryArt> createState() => _CategoryArtState();
}

class _CategoryArtState extends State<_CategoryArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final List<Color> _pal;

  @override
  void initState() {
    super.initState();
    final a = widget.spec.colors[0];
    final b = widget.spec.colors[1];
    _pal = [
      b,
      a,
      _hue(a, 40, l: 0.04),
      _hue(a, -35, l: 0.08),
      _hue(b, 28, l: 0.10),
    ];
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(seconds: 10 + (widget.index % 3) * 3),
    )..value = (widget.index * 0.17) % 1.0;
    if (widget.animate) _ctrl.repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<Widget> _cards(double aw, double top, double ah, double t) {
    final cs = math.min(aw * 0.34, ah * 0.58);
    double fl(double ph) => math.sin(2 * math.pi * t + ph) * 3.5;

    Widget card(
      int k,
      double cx,
      double cy,
      double size,
      double rot, {
      double ph = 0,
      bool circle = false,
      double spin = 0,
    }) {
      final c = widget.covers;
      final url = c.isEmpty ? '' : c[(widget.index * 3 + k) % c.length];
      Widget child = _MiniCard(
        url: url,
        size: size,
        pal: _pal,
        icon: widget.spec.icon,
        circle: circle,
      );
      if (spin != 0) child = Transform.rotate(angle: spin, child: child);
      return Positioned(
        left: cx - size / 2,
        top: cy - size / 2 + fl(ph),
        child: Transform.rotate(angle: rot, child: child),
      );
    }

    switch (widget.index % 4) {
      case 0: // fan
        final cx = aw * 0.70;
        final cy = top + ah * 0.52;
        return [
          card(0, cx - cs * 0.46, cy + cs * 0.04, cs * 0.86, -0.24),
          card(1, cx + cs * 0.46, cy + cs * 0.06, cs * 0.86, 0.20, ph: 1.5),
          card(2, cx, cy - cs * 0.06, cs * 1.06, -0.03, ph: 3),
        ];
      case 1: // cascade
        return [
          card(0, aw * 0.62, top + ah * 0.30, cs * 0.92, 0.14),
          card(1, aw * 0.80, top + ah * 0.68, cs * 0.92, -0.12, ph: 2),
        ];
      case 2: // vinyl
        return [
          card(1, aw * 0.54, top + ah * 0.30, cs * 0.6, -0.2, ph: 1),
          card(
            0,
            aw * 0.80,
            top + ah * 0.60,
            cs * 1.3,
            0,
            circle: true,
            spin: 2 * math.pi * t,
          ),
        ];
      default: // trio
        return [
          card(0, aw * 0.58, top + ah * 0.26, cs * 0.62, 0.10),
          card(1, aw * 0.76, top + ah * 0.52, cs * 0.72, -0.08, ph: 1),
          card(2, aw * 0.92, top + ah * 0.78, cs * 0.82, 0.12, ph: 2),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          final h = c.maxHeight;
          final top = widget.topInset;
          final ah = h * widget.areaFrac - top;
          return AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final t = _ctrl.value;
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _MeshPainter(
                        t: t,
                        pal: _pal,
                        seed: widget.index,
                      ),
                    ),
                  ),
                  ..._cards(w, top, ah, t),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _CategoryHero extends StatelessWidget {
  const _CategoryHero({
    required this.spec,
    required this.index,
    required this.covers,
    required this.topPad,
    required this.onPlay,
    required this.onShuffle,
  });

  final _SearchCategorySpec spec;
  final int index;
  final List<String> covers;
  final double topPad;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: topPad + 330,
      child: Stack(
        children: [
          Positioned.fill(
            child: _CategoryArt(
              spec: spec,
              index: index,
              covers: covers,
              areaFrac: 0.80,
              topInset: topPad + 52,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, AppColors.bg],
                    stops: const [0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: _kEdge,
            right: _kEdge,
            bottom: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  spec.title,
                  style: _displayStyle(
                    fontSize: 36,
                    color: Colors.white,
                    letterSpacing: -0.9,
                    height: 1.05,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ZenPlayButton(
                        height: 44,
                        fontSize: 15,
                        iconSize: 18,
                        isPlaying: false,
                        label: 'Play',
                        expanded: true,
                        onTap: onPlay,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ZenShuffleButton(
                        height: 44,
                        fontSize: 15,
                        iconSize: 17,
                        expanded: true,
                        label: 'Shuffle',
                        onTap: onShuffle,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Browse grid tile. Dispatches to the original animated mesh card or one of
/// the Apple Music style poster tiles.
class _LazyBrowseTile extends StatefulWidget {
  const _LazyBrowseTile({
    super.key,
    required this.spec,
    required this.index,
    required this.covers,
    required this.onTap,
  });
  final _SearchCategorySpec spec;
  final int index;
  final List<String> covers;
  final VoidCallback onTap;
  @override
  State<_LazyBrowseTile> createState() => _LazyBrowseTileState();
}

class _LazyBrowseTileState extends State<_LazyBrowseTile> {
  String? _cover;
  Timer? _timer;
  bool _requested = false;
  bool _active = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = DockActiveTabScope.isActiveOf(context);
    if (!_active) {
      _timer?.cancel();
      return;
    }
    final artist = widget.spec.artist;
    if (artist == null || artist.isEmpty || _requested) return;
    _cover = ArtistService.getCachedAvatar(artist);
    if (_cover?.isNotEmpty ?? false) {
      _requested = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(
      Duration(milliseconds: 240 + (widget.index % 6) * 100),
      () async {
        if (!mounted || !_active) return;
        _requested = true;
        try {
          final url = await ArtistService.resolveArtistAvatar(artist);
          if (mounted && url.isNotEmpty) setState(() => _cover = url);
        } catch (_) {}
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BrowseCategoryTile(
    spec: widget.spec,
    index: widget.index,
    covers: widget.covers,
    coverOverride: _cover,
    onTap: widget.onTap,
  );
}

class _BrowseCategoryTile extends StatelessWidget {
  const _BrowseCategoryTile({
    required this.spec,
    required this.index,
    required this.covers,
    required this.onTap,
    this.coverOverride,
  });

  final _SearchCategorySpec spec;
  final int index;
  final List<String> covers;
  final VoidCallback onTap;
  final String? coverOverride;

  Widget _title() => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    child: Container(
      padding: const EdgeInsets.fromLTRB(9, 16, 9, 9),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.38)],
        ),
      ),
      child: Text(
        spec.title,
        style:
            _displayStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: -0.3,
              height: 1.12,
            ).copyWith(
              shadows: [
                Shadow(
                  color: Colors.black.withValues(alpha: 0.40),
                  blurRadius: 8,
                ),
              ],
            ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );

  Widget _border(double r) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: Colors.transparent, width: 0),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const radius = 6.0;
    if (spec.kind == _TileKind.mesh) {
      return PressableScale(
        scale: 0.96,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _CategoryArt(
                spec: spec,
                index: index,
                covers: covers,
                animate: false,
              ),
              _border(radius),
              _title(),
            ],
          ),
        ),
      );
    }

    final base = spec.colors[0];
    final cover = (coverOverride != null && coverOverride!.isNotEmpty)
        ? coverOverride!
        : (covers.isEmpty ? '' : covers[(index * 5 + 2) % covers.length]);

    Widget art;
    switch (spec.kind) {
      case _TileKind.bars:
        art = CustomPaint(painter: _BarsPainter(base: base));
      case _TileKind.sing:
        art = _SingArt(colors: spec.colors, icon: spec.icon);
      default:
        art = Stack(
          fit: StackFit.expand,
          children: [
            if (cover.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: 0.74,
                  heightFactor: 1,
                  child: ColorFiltered(
                    colorFilter: ColorFilter.mode(base, BlendMode.multiply),
                    child: ColorFiltered(
                      colorFilter: const ColorFilter.matrix(<double>[
                        0.50, 0.85, 0.17, 0, 24, //
                        0.50, 0.85, 0.17, 0, 24,
                        0.50, 0.85, 0.17, 0, 24,
                        0, 0, 0, 1, 0,
                      ]),
                      child: CachedNetworkImage(
                        imageUrl: cover,
                        memCacheWidth: 420,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        fadeInDuration: const Duration(milliseconds: 260),
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              )
            else
              Align(
                alignment: const Alignment(0.7, 0),
                child: Icon(
                  spec.icon,
                  size: 54,
                  color: Colors.white.withValues(alpha: 0.28),
                ),
              ),
            // blend the photo into the flat colour on the left
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [base, base.withValues(alpha: 0)],
                  stops: const [0.18, 0.62],
                ),
              ),
            ),
          ],
        );
    }

    return PressableScale(
      scale: 0.96,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: base),
            art,
            _border(radius),
            _title(),
          ],
        ),
      ),
    );
  }
}

/// "Charts" tile: wall of olive vertical bars.
class _BarsPainter extends CustomPainter {
  _BarsPainter({required this.base});

  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_hue(base, 6, l: 0.10), _hue(base, 0, l: -0.10)],
        ).createShader(rect),
    );
    const n = 46;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final f =
          0.35 +
          0.6 * ((math.sin(i * 1.7) + math.sin(i * 0.63 + 1.2)) / 4 + 0.5);
      final h = size.height * f;
      final bar = Rect.fromLTWH(i * w + 0.6, size.height - h, w - 1.2, h);
      canvas.drawRect(
        bar,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _hue(base, 8, l: 0.22).withValues(alpha: 0.95),
              base.withValues(alpha: 0.15),
            ],
          ).createShader(bar),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) => old.base != base;
}

/// "Sing" tile: red gradient, spotlight cone, microphone and sparkles.
class _SingArt extends StatelessWidget {
  const _SingArt({required this.colors, required this.icon});

  final List<Color> colors;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
          ),
        ),
        CustomPaint(painter: _ConePainter()),
        Align(
          alignment: const Alignment(0.0, -0.25),
          child: Icon(icon, size: 40, color: Colors.white),
        ),
        Align(
          alignment: const Alignment(0.34, -0.55),
          child: Icon(
            CupertinoIcons.sparkles,
            size: 20,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        Align(
          alignment: const Alignment(-0.34, -0.5),
          child: Icon(
            CupertinoIcons.star_fill,
            size: 12,
            color: Colors.white.withValues(alpha: 0.85),
          ),
        ),
      ],
    );
  }
}

class _ConePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.5, 0)
      ..lineTo(size.width * 0.95, size.height)
      ..lineTo(size.width * 0.05, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.30),
            Colors.white.withValues(alpha: 0.02),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

// ═════════════════════════════════════════════════════════════════════════════
// Apple Music style tab strip: TOP RESULTS · ARTISTS · ALBUMS · SONGS …
// Spring-animated underline that slides + stretches between tabs.
// ═════════════════════════════════════════════════════════════════════════════

class _SearchFilterBar extends StatefulWidget {
  const _SearchFilterBar({
    required this.selectedFilter,
    required this.onSelected,
  });

  final SearchFilter selectedFilter;
  final ValueChanged<SearchFilter> onSelected;

  @override
  State<_SearchFilterBar> createState() => _SearchFilterBarState();
}

class _SearchFilterBarState extends State<_SearchFilterBar>
    with SingleTickerProviderStateMixin {
  final GlobalKey _rowKey = GlobalKey();
  late final List<GlobalKey> _pillKeys;
  late final AnimationController _slideCtrl;

  Rect? _fromRect;
  Rect? _toRect;
  Rect? _currentRect;

  @override
  void initState() {
    super.initState();
    _pillKeys = List.generate(_kResultFilters.length, (_) => GlobalKey());
    _slideCtrl = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted || _fromRect == null || _toRect == null) return;
        setState(() {
          _currentRect = Rect.lerp(
            _fromRect,
            _toRect,
            _slideCtrl.value.clamp(0.0, 1.0).toDouble(),
          );
        });
      });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _measureAndAnimate(snap: true),
    );
  }

  @override
  void didUpdateWidget(covariant _SearchFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedFilter != widget.selectedFilter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollSelectedIntoView();
        _measureAndAnimate(snap: false);
      });
    }
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    super.dispose();
  }

  int get _selectedIndex {
    final idx = _kResultFilters.indexWhere(
      (f) => f.filter == widget.selectedFilter,
    );
    return idx < 0 ? 0 : idx;
  }

  void _scrollSelectedIntoView() {
    final ctx = _pillKeys[_selectedIndex].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.35,
      duration: const Duration(milliseconds: 300),
      curve: const _SpringCurve(Springs.smooth),
    );
  }

  void _measureAndAnimate({required bool snap}) {
    if (!mounted) return;
    final rowBox = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final pillBox =
        _pillKeys[_selectedIndex].currentContext?.findRenderObject()
            as RenderBox?;
    if (rowBox == null ||
        pillBox == null ||
        !rowBox.hasSize ||
        !pillBox.hasSize) {
      return;
    }
    final origin = pillBox.localToGlobal(Offset.zero, ancestor: rowBox);
    final nextRect = origin & pillBox.size;

    if (snap ||
        _currentRect == null ||
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _fromRect = nextRect;
        _toRect = nextRect;
        _currentRect = nextRect;
      });
      return;
    }
    _fromRect = _currentRect;
    _toRect = nextRect;
    _slideCtrl.value = 0.0;
    _slideCtrl.animateWith(SpringSimulation(Springs.snappy, 0.0, 1.0, 0.0));
  }

  @override
  Widget build(BuildContext context) {
    final indicator = _currentRect;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _kTabsH - 0.5,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Stack(
              key: _rowKey,
              children: [
                Row(
                  children: List.generate(_kResultFilters.length, (i) {
                    final entry = _kResultFilters[i];
                    final selected = entry.filter == widget.selectedFilter;
                    final fallbackUnderline = selected && indicator == null;

                    return PressableScale(
                      scale: 0.94,
                      onTap: () => widget.onSelected(entry.filter),
                      child: Container(
                        key: _pillKeys[i],
                        height: _kTabsH - 0.5,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        decoration: fallbackUnderline
                            ? const BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: _kBlue, width: 2),
                                ),
                              )
                            : null,
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: _bodyStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                            color: selected ? _kBlue : AppColors.textSecondary,
                          ),
                          child: Text(entry.label.toUpperCase()),
                        ),
                      ),
                    );
                  }),
                ),
                if (indicator != null)
                  Positioned(
                    left: indicator.left,
                    top: indicator.bottom - 2,
                    width: indicator.width,
                    height: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _kBlue,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Container(height: 0.5, color: Colors.white.withValues(alpha: 0.10)),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Shimmer skeleton
// ═════════════════════════════════════════════════════════════════════════════

class _SearchShimmerView extends StatefulWidget {
  const _SearchShimmerView();

  @override
  State<_SearchShimmerView> createState() => _SearchShimmerViewState();
}

class _SearchShimmerViewState extends State<_SearchShimmerView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Widget _bone(
    Color c,
    double w,
    double h, {
    double r = 6,
    bool circle = false,
  }) {
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(r),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final bone = Colors.white.withValues(alpha: 0.05 + _ctrl.value * 0.06);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _bone(bone, 112, 22),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  _bone(bone, 108, 108, r: 12),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bone(bone, 170, 22),
                        const SizedBox(height: 10),
                        _bone(bone, 120, 15),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(child: _bone(bone, double.infinity, 44, r: 26)),
                  const SizedBox(width: 10),
                  _bone(bone, 44, 44, circle: true),
                ],
              ),
            ),
            const SizedBox(height: 26),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _bone(bone, 84, 22),
            ),
            const SizedBox(height: 10),
            ...List.generate(
              4,
              (_) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    _bone(bone, 54, 54, r: 8),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _bone(bone, 185, 15, r: 5),
                          const SizedBox(height: 7),
                          _bone(bone, 120, 13, r: 5),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
