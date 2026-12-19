import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/track.dart';
import '../../services/api_service.dart';
import '../../services/country_service.dart';
import '../../services/download_service.dart';
import '../../services/innertube_service.dart';
import '../../services/user_preferences_service.dart';
import '../../utils/media_normalizer.dart';
import 'search_models.dart';
import 'search_parser.dart';
import 'search_ranker.dart';

typedef _SuggestionBundle = ({
  List<String> queries,
  List<SearchItem> recommendedItems,
});
typedef _ParseJob = ({Map<String, dynamic> raw, String query, String stream});
ParsedSearchPayload _parseSearchWorker(_ParseJob job) =>
    SearchParser.parse(job.raw, query: job.query, sourceStream: job.stream);

typedef _RankJob = ({
  String query,
  List<SearchItem> items,
  List<String> suggestions,
  String country,
  Set<String> affinity,
  List<String> languages,
  List<String> favourites,
  SearchTopResult? top,
  String? correction,
  String? continuation,
  Map<String, int> latencies,
});
SearchResult _rankSearchWorker(_RankJob job) => SearchRanker.rank(
  items: job.items,
  intent: SearchIntentDetector.detectIntent(
    job.query,
    job.items,
    querySuggestions: job.suggestions,
  ),
  countryCode: job.country,
  affinityKeys: job.affinity,
  preferredLanguages: job.languages,
  favoriteArtists: job.favourites,
  initialTopResult: job.top,
  didYouMean: job.correction,
  continuation: job.continuation,
  streamLatenciesMs: job.latencies,
  querySuggestions: job.suggestions,
);

ParsedSearchPayload _parseNativeSummaryWorker(
  ({List summaries, String query}) job,
) => SearchParser.parseNativeSummaries(job.summaries, query: job.query);

typedef _PageRankJob = ({
  SearchResult current,
  ParsedSearchPayload parsed,
  String country,
  Set<String> affinity,
  List<String> languages,
});
SearchResult _rankPageWorker(_PageRankJob job) {
  final current = job.current;
  return SearchRanker.rank(
    items: [
      if (current.topResult != null) current.topResult!.item,
      ...current.sections.values.expand((list) => list),
      ...job.parsed.items,
    ],
    intent: current.intent,
    countryCode: job.country,
    affinityKeys: job.affinity,
    preferredLanguages: job.languages,
    initialTopResult: current.topResult,
    didYouMean: current.correctedQuery,
    continuation: job.parsed.continuation,
    querySuggestions: current.suggestions,
  );
}

/// A display label is not an identity: clean/explicit songs and different
/// releases may have the same title. Legacy query rows retain their labels.
@immutable
class SearchRecentEntry {
  const SearchRecentEntry({required this.key, required this.label});
  final String key;
  final String label;

  static String queryKey(String label) => 'query:${label.trim().toLowerCase()}';
  static String mediaKey(String type, String id) =>
      'media:$type:${base64Url.encode(utf8.encode(id))}';
  static SearchRecentEntry legacy(String label) => SearchRecentEntry(
    key: 'legacy:${label.trim().toLowerCase()}',
    label: label,
  );
  bool get isLegacy => key.startsWith('legacy:');
  Map<String, String> toJson() => {'key': key, 'label': label};
  factory SearchRecentEntry.fromJson(Map<String, dynamic> json) =>
      SearchRecentEntry(
        key: json['key'] as String,
        label: json['label'] as String,
      );
}

/// Single source of truth for Zenify search data, autocomplete, caching, and ranking.
class SearchDataService {
  SearchDataService._();
  static final SearchDataService instance = SearchDataService._();

  static const String _recentPrefKey = 'zenify_recent_search_history_v2';
  static const String _recentEntriesPrefKey = 'zenify_recent_search_entries_v3';
  final ValueNotifier<List<SearchRecentEntry>> recentEntriesNotifier =
      ValueNotifier<List<SearchRecentEntry>>(const []);
  Future<void> _recentWrites = Future<void>.value();
  final ValueNotifier<List<String>> recentsNotifier =
      ValueNotifier<List<String>>([]);

  final SearchTrie _trie = SearchTrie();
  final SearchRawProviderCache _rawProviderCache = SearchRawProviderCache();
  final SearchLruCache _lruCache = SearchLruCache();
  final LinkedHashMap<String, ({SearchResult result, DateTime expires})>
  _prefixCache = LinkedHashMap();
  static const int _prefixCacheCapacity = 100;
  final Map<String, List<String>> _queryAffinity = {};
  final Map<String, ({_SuggestionBundle bundle, DateTime expires})>
  _suggestionCache = {};

  final Map<String, Future<_SuggestionBundle>> _suggestionInFlight = {};
  Future<void>? _recentsInit;

  void trimResults() {
    _rawProviderCache.clear();
    _lruCache.clear();
    _prefixCache.clear();
    _suggestionCache.clear();
  }

  /// Initializes recent searches and populates the Trie prefix tree.
  Future<void> initRecents() => _recentsInit ??= _loadRecents();

  Future<void> _loadRecents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<SearchRecentEntry>? entries;
      final raw = prefs.getString(_recentEntriesPrefKey);
      if (raw != null) {
        try {
          entries = (jsonDecode(raw) as List)
              .map(
                (item) => SearchRecentEntry.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ),
              )
              .where(
                (item) => item.key.isNotEmpty && item.label.trim().isNotEmpty,
              )
              .toList();
        } catch (_) {
          // Fall back to the v2 history if the new value is malformed.
        }
      }
      entries ??=
          (prefs.getStringList(_recentPrefKey) ??
                  prefs.getStringList('zenify_recent_search_history') ??
                  const <String>[])
              .where((item) => item.trim().isNotEmpty)
              .map(SearchRecentEntry.legacy)
              .toList();
      final seen = <String>{};
      _publishRecentEntries(
        entries
            .where((e) => seen.add(e.key))
            .take(SearchRankingConfig.kMaxRecentSearches)
            .toList(),
      );
      final saved = recentsNotifier.value;
      for (int i = 0; i < saved.length; i++) {
        final query = saved[i];
        final weight = math.max(1, 100 - (i * 4));
        _trie.insert(query, frequency: weight);
        ApiService.addRecentSearch(query);
      }

      final affStr = prefs.getString('zenify_search_query_affinities');
      if (affStr != null) {
        final rawMap = jsonDecode(affStr) as Map<String, dynamic>;
        for (final entry in rawMap.entries) {
          if (entry.value is List) {
            _queryAffinity[entry.key] = (entry.value as List)
                .map((e) => e.toString())
                .toList();
          }
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SearchDataService] initRecents error: $e');
    }
  }

  void _publishRecentEntries(List<SearchRecentEntry> entries) {
    recentEntriesNotifier.value = List<SearchRecentEntry>.unmodifiable(entries);
    final seen = <String>{};
    // Only real display labels reach autocomplete, the Trie or ApiService.
    recentsNotifier.value = List<String>.unmodifiable(
      entries
          .map((entry) => entry.label)
          .where((label) => seen.add(label.toLowerCase())),
    );
  }

  Future<void> _persistEntries(List<SearchRecentEntry> entries) {
    final payload = jsonEncode(entries.map((e) => e.toJson()).toList());
    _recentWrites = _recentWrites.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_recentEntriesPrefKey, payload);
      } catch (e) {
        if (kDebugMode) debugPrint('[SearchDataService] recent write: $e');
      }
    });
    return _recentWrites;
  }

  /// Preserve the existing label-based autocomplete API; use [entryKey]
  /// only when a concrete media entity was selected.
  Future<void> addRecent(String query, {String? entryKey}) async {
    final q = query.trim();
    if (q.isEmpty) return;
    await initRecents();
    final key = entryKey ?? SearchRecentEntry.queryKey(q);
    final current = recentEntriesNotifier.value
        .where(
          (entry) =>
              entry.key != key &&
              !(entry.isLegacy && entry.label.toLowerCase() == q.toLowerCase()),
        )
        .toList();
    current.insert(0, SearchRecentEntry(key: key, label: q));
    if (current.length > SearchRankingConfig.kMaxRecentSearches) {
      current.removeRange(
        SearchRankingConfig.kMaxRecentSearches,
        current.length,
      );
    }
    _publishRecentEntries(current);
    ApiService.addRecentSearch(q);
    _trie.insert(q, frequency: 100);
    await _persistEntries(current);
  }

  Future<void> removeRecentEntry(SearchRecentEntry entry) async {
    await initRecents();
    final current = recentEntriesNotifier.value
        .where((item) => item.key != entry.key)
        .toList();
    _publishRecentEntries(current);
    if (!current.any(
      (item) => item.label.toLowerCase() == entry.label.toLowerCase(),
    )) {
      ApiService.removeRecentSearch(entry.label);
    }
    await _persistEntries(current);
  }

  Future<void> removeRecent(String query) async {
    await initRecents();
    final current = recentEntriesNotifier.value
        .where((entry) => entry.label.toLowerCase() != query.toLowerCase())
        .toList();
    _publishRecentEntries(current);
    ApiService.removeRecentSearch(query);
    await _persistEntries(current);
  }

  Future<void> clearRecents() async {
    await initRecents();
    _publishRecentEntries(const []);
    ApiService.clearRecentSearches();
    // Persist an explicit empty list so old v2 history cannot reappear.
    await _persistEntries(const []);
  }

  /// Returns clicked entity keys (IDs and titles) associated with this query.
  Set<String> getAffinityKeys(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const {};
    final list = _queryAffinity[q];
    if (list == null || list.isEmpty) return const {};
    return list.toSet();
  }

  /// Records that when searching for [query], the user selected [item].
  /// Stores item title and ID so subsequent searches for this keyword
  /// prioritize this entity at the top of results.
  Future<void> recordQueryAffinity(String query, SearchItem item) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return;
    final keys = <String>{
      if (item.id.isNotEmpty) item.id.toLowerCase(),
      if (item.title.isNotEmpty) item.title.trim().toLowerCase(),
      if (item.subtitle.isNotEmpty) item.subtitle.trim().toLowerCase(),
    };
    if (keys.isEmpty) return;

    final list = _queryAffinity[q] ?? <String>[];
    for (final k in keys) {
      list.remove(k);
      list.insert(0, k);
    }
    if (list.length > 20) list.removeRange(20, list.length);
    _queryAffinity[q] = list;

    try {
      final prefs = await SharedPreferences.getInstance();
      final mapToSave = <String, List<String>>{};
      final entries = _queryAffinity.entries.take(50);
      for (final e in entries) {
        mapToSave[e.key] = e.value;
      }
      await prefs.setString(
        'zenify_search_query_affinities',
        jsonEncode(mapToSave),
      );
    } catch (_) {}
  }

  /// Instant local Trie autocomplete suggestions (synchronous, 0ms).
  List<String> getInstantLocalSuggestions(String query) {
    final q = query.trim();
    if (q.isEmpty) {
      return recentsNotifier.value.take(6).toList();
    }
    return _trie.searchPrefix(q, limit: 6);
  }

  /// BitChord-style prefix match: if the exact query misses, returns the longest
  /// cached prefix with the same [filter] so the UI never flashes a blank spinner.
  SearchResult? findPrefixCached(
    String query, {
    SearchFilter filter = SearchFilter.all,
  }) {
    final norm = query.trim().toLowerCase();
    if (norm.isEmpty) return null;
    final now = DateTime.now();
    _prefixCache.removeWhere((_, entry) => !now.isBefore(entry.expires));
    final scope = '${CountryService.instance.currentCode}|${filter.name}|';
    final exactKey = '$scope$norm';
    final exact = _prefixCache.remove(exactKey);
    if (exact != null) {
      _prefixCache[exactKey] = exact;
      return exact.result;
    }

    SearchResult? best;
    var bestLen = 0;
    final prefix = scope;
    for (final entry in _prefixCache.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final cachedQ = entry.key.substring(prefix.length);
      if (cachedQ.length > bestLen &&
          cachedQ.length < norm.length &&
          norm.startsWith(cachedQ)) {
        bestLen = cachedQ.length;
        best = entry.value.result;
      }
    }
    return best;
  }

  void _putPrefixCache(
    String query,
    SearchFilter filter,
    SearchResult result,
    String country,
  ) {
    if (result.isEmpty) return;
    final key = '$country|${filter.name}|${query.trim().toLowerCase()}';
    _prefixCache.remove(key);
    _prefixCache[key] = (
      result: result,
      expires: DateTime.now().add(SearchRankingConfig.kLruCacheTtl),
    );
    while (_prefixCache.length > _prefixCacheCapacity) {
      _prefixCache.remove(_prefixCache.keys.first);
    }
  }

  /// BitChord-style typeahead media: uses `music/get_search_suggestions`
  /// entity cards first, falling back to a lightweight first-page InnerTube
  /// search only when suggestions contain no entity cards.
  Future<List<SearchItem>> getTypeaheadMedia(
    String query, {
    int limit = 15,
    bool skipSuggestions = false,
    bool Function()? isCurrent,
  }) async {
    final q = query.trim();
    if (q.length < 2 || isCurrent?.call() == false) return const [];
    if (!skipSuggestions) {
      final bundle = await getSuggestionBundle(q);
      if (isCurrent?.call() == false) return const [];
      if (bundle.recommendedItems.isNotEmpty) {
        return bundle.recommendedItems.take(limit).toList();
      }
    }
    try {
      final raw = await InnerTubeService.instance
          .post(
            'search',
            {'query': q},
            countryCode: CountryService.instance.currentCode,
            ttl: SearchRankingConfig.kLruCacheTtl,
          )
          .timeout(const Duration(milliseconds: 2400));
      if (isCurrent?.call() == false) return const [];
      final parsed = await compute(_parseSearchWorker, (
        raw: raw,
        query: q,
        stream: 'typeahead',
      ));
      if (isCurrent?.call() == false) return const [];
      final seen = <String>{};
      return <SearchItem>[
            if (parsed.topResult != null) parsed.topResult!.item,
            ...parsed.items,
          ]
          .where(
            (item) =>
                (item is SearchSongItem ||
                    item is SearchArtistItem ||
                    item is SearchAlbumItem ||
                    item is SearchPlaylistItem ||
                    item is SearchVideoItem) &&
                seen.add('${item.type.name}|${item.id}'),
          )
          .take(limit)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Merged suggestions: instant local Trie predictions merged with online InnerTube
  /// autocomplete queries AND rich recommended entities (`contents[1]`).
  Future<({List<String> queries, List<SearchItem> recommendedItems})>
  getSuggestionBundle(String query) async {
    final q = query.trim();
    if (q.isEmpty)
      return (
        queries: recentsNotifier.value.take(6).toList(),
        recommendedItems: const <SearchItem>[],
      );
    final key = '${CountryService.instance.currentCode}|${q.toLowerCase()}';
    final cached = _suggestionCache.remove(key);
    if (cached != null && DateTime.now().isBefore(cached.expires)) {
      _suggestionCache[key] = cached;
      return cached.bundle;
    }
    final pending = _suggestionInFlight[key];
    if (pending != null) return pending;
    final request = _fetchSuggestionBundle(q, key);
    _suggestionInFlight[key] = request;
    try {
      return await request;
    } finally {
      if (identical(_suggestionInFlight[key], request))
        _suggestionInFlight.remove(key);
    }
  }

  Future<_SuggestionBundle> _fetchSuggestionBundle(
    String query,
    String sugKey,
  ) async {
    final q = query.trim();
    if (q.isEmpty) {
      return (
        queries: recentsNotifier.value.take(6).toList(),
        recommendedItems: const <SearchItem>[],
      );
    }

    final localMatches = getInstantLocalSuggestions(q);
    try {
      final raw = await InnerTubeService.instance
          .getSearchSuggestionsRaw(q)
          .timeout(const Duration(milliseconds: 850), onTimeout: () => null);
      if (raw != null) {
        final bundle = await compute(SearchParser.parseSuggestionBundle, raw);
        final seen = <String>{};
        final combined = <String>[];
        // Put online predictions first for query accuracy, then local recents
        for (final item in [...bundle.queries, ...localMatches]) {
          final norm = item.toLowerCase().trim();
          if (norm.isNotEmpty && seen.add(norm)) {
            combined.add(item);
            _trie.insert(item, frequency: 10);
          }
        }
        final res = (
          queries: combined.take(8).toList(),
          recommendedItems: bundle.recommendedItems,
        );
        if (_suggestionCache.length >= 64) {
          _suggestionCache.remove(_suggestionCache.keys.first);
        }
        _suggestionCache[sugKey] = (
          bundle: res,
          expires: DateTime.now().add(const Duration(minutes: 3)),
        );
        return res;
      }

      // The raw endpoint already attempted the same HTTP request; do not
      // immediately issue it a second time on a timeout.
      return (queries: localMatches, recommendedItems: const <SearchItem>[]);
    } catch (_) {
      return (queries: localMatches, recommendedItems: const <SearchItem>[]);
    }
  }

  /// Merged suggestions: instant local Trie predictions merged with online InnerTube suggestions.
  Future<List<String>> getSuggestions(String query) async {
    final bundle = await getSuggestionBundle(query);
    return bundle.queries;
  }

  /// Decides whether a short/partial/typo query should also fetch YouTube Music's
  /// top predicted query in parallel so obscure literal substring matches don't hide hits.
  String? _pickExpansionQuery(
    String rawQuery,
    List<String> sugQueries,
    List<SearchItem> recommendedItems,
  ) {
    final qNorm = QueryPreprocessor.normalize(rawQuery);
    if (qNorm.length < 2) return null;

    // Prefer exact entity title from YTM recommended entities when user typed a short prefix or typo
    if (recommendedItems.isNotEmpty && qNorm.length <= 7) {
      final firstRec = recommendedItems.first;
      final recTitleNorm = QueryPreprocessor.normalize(firstRec.title);
      if (recTitleNorm.isNotEmpty &&
          recTitleNorm != qNorm &&
          (recTitleNorm.contains(qNorm) || qNorm.length <= 4)) {
        return firstRec.title;
      }
    }

    for (final s in sugQueries) {
      final sNorm = QueryPreprocessor.normalize(s);
      if (sNorm.isEmpty || sNorm == qNorm) continue;
      final qCompact = qNorm.replaceAll(' ', '');
      final sCompact = sNorm.replaceAll(' ', '');
      // Spaced compound match (e.g. "afterhours" -> "after hours")
      if (!qNorm.contains(' ') && sNorm.contains(' ') && sCompact == qCompact) {
        return s;
      }
      // Short/partial query (e.g. "star" -> "starboy", "wee" -> "weeknd", "ari" -> "arijit singh", "kesa" -> "kesariya")
      if (qNorm.length <= 6 &&
          (sNorm.startsWith(qNorm) || !qNorm.contains(' '))) {
        return s;
      }
      // Clear completion for longer prefix without full words (e.g. "anirud" -> "anirudh ravichander")
      if (!qNorm.contains(' ') &&
          (sNorm.startsWith(qNorm) ||
              (qCompact.length >= 5 && sCompact.startsWith(qCompact)))) {
        return s;
      }
    }
    return null;
  }

  String? _pickSpacedExpansion(
    String qNorm,
    List<String> sugQueries,
    String? didYouMean,
  ) {
    if (qNorm.contains(' ') || qNorm.length < 5) return null;
    final qCompact = qNorm.replaceAll(' ', '');
    for (final s in sugQueries) {
      final sNorm = QueryPreprocessor.normalize(s);
      if (sNorm.contains(' ') && sNorm.replaceAll(' ', '') == qCompact) {
        return s;
      }
    }
    if (didYouMean != null && didYouMean.trim().isNotEmpty) {
      final dNorm = QueryPreprocessor.normalize(didYouMean);
      if (dNorm.contains(' ') && dNorm.replaceAll(' ', '') == qCompact) {
        return didYouMean.trim();
      }
    }
    return null;
  }

  /// Main search method with caching, ranking, cancellation, retries, and fallback.
  Future<SearchResult> search({
    required String query,
    SearchFilter filter = SearchFilter.all,
    SearchSource source = SearchSource.youtube,
    bool forceRefresh = false,
    void Function(SearchResult preliminary)? onPreliminary,
    bool Function()? isCurrent,
  }) async {
    final q = query.trim();
    bool active() => isCurrent?.call() != false;
    SearchResult obsolete() => SearchResult(
      originalQuery: q,
      intent: SearchIntent(
        originalQuery: q,
        normalizedQuery: q.toLowerCase(),
        entityText: q,
      ),
    );
    if (!active()) return obsolete();
    final country = CountryService.instance.currentCode;
    final userLanguages =
        UserPreferencesService.instance.currentPrefs.languages;
    final favArtists =
        UserPreferencesService.instance.currentPrefs.favoriteArtists;
    final favArtistNames = favArtists
        .map((a) => a.name)
        .where((n) => n.isNotEmpty)
        .toList();
    final language = userLanguages.isNotEmpty
        ? userLanguages.first.toLowerCase()
        : 'en';
    final profileHash =
        '${userLanguages.join(',')}:${favArtistNames.join(',')}';

    if (q.isEmpty) {
      return SearchResult(
        originalQuery: '',
        intent: const SearchIntent(
          originalQuery: '',
          normalizedQuery: '',
          entityText: '',
        ),
      );
    }

    // 1. Check Layer B: Personalized Ranked LRU Cache
    final cacheKey = SearchLruCache.buildKey(
      query: q,
      filter: filter,
      source: SearchSource.youtube,
      country: country,
      language: language,
      profileHash: profileHash,
    );

    if (!forceRefresh) {
      final cached = _lruCache.get(cacheKey);
      if (cached != null) return cached;
    }

    List<SearchItem> candidateItems = [];
    SearchTopResult? topResult;
    String? didYouMean;
    String? continuation;
    final latencies = <String, int>{};

    Future<SearchResult> buildRankedResult(
      List<SearchItem> items,
      List<String> suggestions,
    ) => compute(_rankSearchWorker, (
      query: q,
      items: List<SearchItem>.of(items),
      suggestions: List<String>.of(suggestions),
      country: country,
      affinity: getAffinityKeys(q),
      languages: List<String>.of(userLanguages),
      favourites: favArtistNames,
      top: topResult,
      correction: didYouMean,
      continuation: continuation,
      latencies: Map<String, int>.of(latencies),
    ));

    // Helper: Stream retrieval with Layer A Raw Provider Cache & independent timeout
    Future<ParsedSearchPayload> fetchStream({
      required String streamName,
      Map<String, dynamic> body = const {},
      Duration timeout = const Duration(milliseconds: 1400),
    }) async {
      if (!active()) return const ParsedSearchPayload();
      final queryParam = (body['query'] as String?)?.trim() ?? q;
      final rawKey = SearchRawProviderCache.buildKey(
        query: queryParam,
        stream: streamName,
        country: country,
        language: language,
      );

      if (!forceRefresh) {
        final cachedRaw = _rawProviderCache.get(rawKey);
        if (cachedRaw != null) {
          return compute(_parseSearchWorker, (
            raw: cachedRaw,
            query: queryParam,
            stream: streamName,
          ));
        }
      }

      final sw = Stopwatch()..start();
      try {
        final raw = await InnerTubeService.instance
            .post(
              'search',
              body,
              countryCode: country,
              ttl: SearchRankingConfig.kLruCacheTtl,
              forceRefresh: forceRefresh,
            )
            .timeout(timeout);
        sw.stop();
        latencies[streamName] = sw.elapsedMilliseconds;
        _rawProviderCache.put(rawKey, raw);
        if (!active()) return const ParsedSearchPayload();
        return await compute(_parseSearchWorker, (
          raw: raw,
          query: queryParam,
          stream: streamName,
        ));
      } catch (e) {
        sw.stop();
        latencies[streamName] = sw.elapsedMilliseconds;
        return const ParsedSearchPayload();
      }
    }

    // ── ADAPTIVE MULTI-QUERY YOUTUBE MUSIC SEARCH PIPELINE ───────────────────
    List<String> querySuggestions = [];
    List<SearchItem> suggestedEntities = [];

    try {
      // Dispatch suggestions in parallel with primary streams (zero sequential stall!)
      final sugFuture = q.length >= 2
          ? getSuggestionBundle(q).timeout(
              const Duration(milliseconds: 250),
              onTimeout: () => (
                queries: getInstantLocalSuggestions(q),
                recommendedItems: const <SearchItem>[],
              ),
            )
          : Future.value((
              queries: const <String>[],
              recommendedItems: const <SearchItem>[],
            ));

      if (filter == SearchFilter.all) {
        // EchoMusic / Metrolist pattern: 1 single unfiltered WEB_REMIX search
        // returns Top Result + Songs + Videos + Albums + Artists + Playlists.
        final res = await fetchStream(
          streamName: 'general',
          body: {'query': q},
          timeout: const Duration(milliseconds: 1400),
        );
        if (!active()) return obsolete();
        topResult ??= res.topResult;
        didYouMean ??= res.didYouMean;
        continuation ??= res.continuation;
        candidateItems.addAll(res.items);

        final bundle = await sugFuture;
        if (!active()) return obsolete();
        querySuggestions = bundle.queries;
        suggestedEntities = bundle.recommendedItems;

        // Inject YouTube Music recommended entities directly (high-popularity signal)
        candidateItems.addAll(suggestedEntities);

        if (active() &&
            onPreliminary != null &&
            candidateItems.isNotEmpty &&
            candidateItems.length < 6) {
          final prelim = await buildRankedResult(
            candidateItems,
            querySuggestions,
          );
          if (!active()) return obsolete();
          if (!prelim.isEmpty) onPreliminary(prelim);
        }
        // Run query expansion when primary results are sparse OR when a spaceless
        // query (e.g. "afterhours") has a spaced canonical form (e.g. "after hours").
        final qNorm = QueryPreprocessor.normalize(q);
        final spacedExpQ = _pickSpacedExpansion(
          qNorm,
          querySuggestions,
          didYouMean,
        );
        final expQ =
            spacedExpQ ??
            ((candidateItems.length < 6 && qNorm.length <= 5)
                ? _pickExpansionQuery(q, querySuggestions, suggestedEntities)
                : null);
        if (expQ != null) {
          final expandedResults = await Future.wait([
            fetchStream(
              streamName: 'expanded_general',
              body: {'query': expQ},
              timeout: const Duration(milliseconds: 900),
            ),
            fetchStream(
              streamName: 'expanded_songs',
              body: {'query': expQ, 'params': SearchFilter.songs.params},
              timeout: const Duration(milliseconds: 900),
            ),
          ]);
          if (!active()) return obsolete();
          for (final res in expandedResults) {
            candidateItems.addAll(res.items);
          }
        }

        // If YouTube Music explicitly suggested "Did you mean <corrected>?" and primary streams were sparse, fetch corrected too
        if (candidateItems.length < 6 &&
            didYouMean != null &&
            didYouMean.isNotEmpty &&
            QueryPreprocessor.normalize(didYouMean) !=
                QueryPreprocessor.normalize(q)) {
          final correctedPayloads = await Future.wait([
            fetchStream(
              streamName: 'expanded_general',
              body: {'query': didYouMean},
              timeout: const Duration(milliseconds: 1000),
            ),
            fetchStream(
              streamName: 'expanded_songs',
              body: {'query': didYouMean, 'params': SearchFilter.songs.params},
              timeout: const Duration(milliseconds: 1000),
            ),
          ]);
          if (!active()) return obsolete();
          for (final res in correctedPayloads) {
            if (res.topResult != null) topResult = res.topResult;
            candidateItems.addAll(res.items);
          }
        }
      } else {
        final futures = <Future<ParsedSearchPayload>>[];
        final body = <String, dynamic>{'query': q};
        if (filter.params != null) {
          body['params'] = filter.params;
        }
        futures.add(
          fetchStream(
            streamName: filter.name,
            body: body,
            timeout: const Duration(milliseconds: 1400),
          ),
        );

        // Playlists tab should include both official featured playlists and community playlists
        if (filter == SearchFilter.featuredPlaylists) {
          futures.add(
            fetchStream(
              streamName: 'communityPlaylists',
              body: {
                'query': q,
                'params': SearchFilter.communityPlaylists.params,
              },
              timeout: const Duration(milliseconds: 1200),
            ),
          );
        }

        final parsedList = await Future.wait(futures);
        if (!active()) return obsolete();
        for (final parsed in parsedList) {
          topResult ??= parsed.topResult;
          didYouMean ??= parsed.didYouMean;
          continuation ??= parsed.continuation;
          candidateItems.addAll(parsed.items);
        }

        if (onPreliminary != null &&
            candidateItems.isNotEmpty &&
            candidateItems.length < 6 &&
            QueryPreprocessor.normalize(q).length <= 5) {
          final prelim = await buildRankedResult(
            List<SearchItem>.of(candidateItems),
            getInstantLocalSuggestions(q),
          );
          if (!active()) return obsolete();
          if (!prelim.isEmpty) {
            onPreliminary(prelim);
          }
        }

        final bundle = await sugFuture;
        if (!active()) return obsolete();
        querySuggestions = bundle.queries;
        suggestedEntities = bundle.recommendedItems;
        final qNorm = QueryPreprocessor.normalize(q);
        if (candidateItems.length < 6 && qNorm.length <= 5) {
          final expQ = _pickExpansionQuery(
            q,
            bundle.queries,
            bundle.recommendedItems,
          );
          if (expQ != null) {
            final expandedParsed = await fetchStream(
              streamName: '${filter.name}_expanded',
              body: {
                'query': expQ,
                if (filter.params != null) 'params': filter.params,
              },
              timeout: const Duration(milliseconds: 900),
            );
            if (!active()) return obsolete();
            candidateItems.addAll(expandedParsed.items);
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SearchDataService] Direct HTTP search attempt failed: $e');
      }
    }

    if (!active()) return obsolete();
    // 2. SECONDARY FALLBACK: Native Metrolist search (Android) if HTTP returned empty
    if (candidateItems.isEmpty && InnerTubeService.instance.isNativeAvailable) {
      try {
        await InnerTubeService.instance
            .syncNativeLocale(country)
            .timeout(const Duration(milliseconds: 500), onTimeout: () {});
        if (!active()) return obsolete();
        if (filter == SearchFilter.all) {
          final nativeData = await InnerTubeService.instance
              .searchSummaryNative(q)
              .timeout(const Duration(seconds: 2), onTimeout: () => null);
          if (!active()) return obsolete();
          if (nativeData != null && nativeData['summaries'] is List) {
            final parsed = await compute(_parseNativeSummaryWorker, (
              summaries: nativeData['summaries'] as List,
              query: q,
            ));
            if (!active()) return obsolete();
            if (parsed.items.isNotEmpty) {
              candidateItems = parsed.items;
              topResult = parsed.topResult;
              didYouMean = parsed.didYouMean;
              continuation = parsed.continuation;
            }
          }
          if (!active()) return obsolete();
          if (candidateItems.isEmpty) {
            final nativeSongs = await InnerTubeService.instance
                .searchSongsNative(q)
                .timeout(
                  const Duration(milliseconds: 1500),
                  onTimeout: () => <Track>[],
                );
            if (nativeSongs.isNotEmpty) {
              candidateItems = nativeSongs.map(_trackToSearchSongItem).toList();
            }
          }
        } else if (filter == SearchFilter.songs) {
          final nativeSongs = await InnerTubeService.instance
              .searchSongsNative(q)
              .timeout(
                const Duration(milliseconds: 1500),
                onTimeout: () => <Track>[],
              );
          if (nativeSongs.isNotEmpty) {
            candidateItems = nativeSongs.map(_trackToSearchSongItem).toList();
          }
        } else if (filter == SearchFilter.artists) {
          final rawArtists = await InnerTubeService.instance
              .searchArtistsNative(q)
              .timeout(
                const Duration(milliseconds: 1500),
                onTimeout: () => const [],
              );
          if (rawArtists.isNotEmpty) {
            int rank = 0;
            candidateItems = rawArtists
                .map((m) => SearchParser.parseNativeItem(m, rawRank: rank++))
                .whereType<SearchItem>()
                .toList();
          }
        } else if (filter == SearchFilter.albums) {
          final rawAlbums = await InnerTubeService.instance
              .searchAlbumsNative(q)
              .timeout(
                const Duration(milliseconds: 1500),
                onTimeout: () => const [],
              );
          if (rawAlbums.isNotEmpty) {
            int rank = 0;
            candidateItems = rawAlbums
                .map((m) => SearchParser.parseNativeItem(m, rawRank: rank++))
                .whereType<SearchItem>()
                .toList();
          }
        } else if (filter == SearchFilter.featuredPlaylists ||
            filter == SearchFilter.communityPlaylists) {
          final rawPlaylists = await InnerTubeService.instance
              .searchPlaylistsNative(q)
              .timeout(
                const Duration(milliseconds: 1500),
                onTimeout: () => const [],
              );
          if (rawPlaylists.isNotEmpty) {
            int rank = 0;
            candidateItems = rawPlaylists
                .map((m) => SearchParser.parseNativeItem(m, rawRank: rank++))
                .whereType<SearchItem>()
                .toList();
          }
        } else if (filter == SearchFilter.videos) {
          final rawVideos = await InnerTubeService.instance
              .searchVideosNative(q)
              .timeout(
                const Duration(milliseconds: 1500),
                onTimeout: () => const [],
              );
          if (rawVideos.isNotEmpty) {
            int rank = 0;
            candidateItems = rawVideos
                .map((m) => SearchParser.parseNativeItem(m, rawRank: rank++))
                .whereType<SearchItem>()
                .toList();
          }
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[SearchDataService] native search fallback error: $e');
        }
      }
    }

    if (!active()) return obsolete();
    // Local catalog fallback only if network completely returned empty
    if (candidateItems.isEmpty) {
      candidateItems = await _fetchFallbackItems(
        q,
        filter,
        isCurrent: isCurrent,
      );
    }

    if (!active()) return obsolete();
    if (candidateItems.isEmpty) {
      // DO NOT cache empty results into _lruCache so subsequent retries aren't blocked!
      if (kDebugMode) {
        debugPrint('[SearchDataService] returning EMPTY SearchResult for "$q"');
      }
      return SearchResult(
        originalQuery: q,
        intent: SearchIntentDetector.detectIntent(q, const []),
      );
    }

    // 5-6. Detect Intent & Rank, Deduplicate, Fuse Streams (RRF), and Structure Shelves
    final rankedResult = await buildRankedResult(
      candidateItems,
      querySuggestions,
    );
    if (!active()) return obsolete();
    if (kDebugMode) {
      debugPrint(
        '[SearchDataService] rankedResult isEmpty=${rankedResult.isEmpty}, songs=${rankedResult.songs.length}, artists=${rankedResult.artists.length}, albums=${rankedResult.albums.length}',
      );
    }

    // 7. Store in Layer B: Personalized Ranked LRU Cache + 100-entry prefix index
    _lruCache.put(cacheKey, rankedResult);
    _putPrefixCache(q, filter, rankedResult, country);

    // 8. Prefetch top 5 song thumbnails in background for instant image loading
    _prefetchThumbnails(rankedResult.songs.take(5));

    return rankedResult;
  }

  /// Appends next page results using the continuation token.
  Future<SearchResult> loadMore({
    required SearchResult currentResult,
    required SearchFilter filter,
    bool Function()? isCurrent,
  }) async {
    final token = currentResult.continuation;
    if (token == null || token.isEmpty || isCurrent?.call() == false)
      return currentResult;

    final country = CountryService.instance.currentCode;
    final userLanguages =
        UserPreferencesService.instance.currentPrefs.languages;
    try {
      final res = await InnerTubeService.instance
          .post(
            'search',
            {'continuation': token},
            countryCode: country,
            ttl: SearchRankingConfig.kLruCacheTtl,
          )
          .timeout(const Duration(seconds: 4));

      if (isCurrent?.call() == false) return currentResult;
      final parsed = await compute(_parseSearchWorker, (
        raw: res,
        query: currentResult.originalQuery,
        stream: 'general',
      ));
      if (parsed.items.isEmpty || isCurrent?.call() == false)
        return currentResult;
      final ranked = await compute(_rankPageWorker, (
        current: currentResult,
        parsed: parsed,
        country: country,
        affinity: getAffinityKeys(currentResult.originalQuery),
        languages: List<String>.of(userLanguages),
      ));
      if (isCurrent?.call() == false) return currentResult;

      return ranked;
    } catch (e) {
      if (kDebugMode) debugPrint('[SearchDataService] loadMore error: $e');
      return currentResult;
    }
  }

  void _prefetchThumbnails(Iterable<SearchSongItem> songs) {
    for (final s in songs) {
      final url = s.thumbnailUrl;
      if (url.isNotEmpty && url.startsWith('http')) {
        MediaNormalizer.upgradeArtworkUrl(url);
      }
    }
  }

  SearchSongItem _trackToSearchSongItem(Track t) {
    return SearchSongItem(
      id: t.id,
      title: t.title,
      subtitle: t.artist,
      thumbnailUrl: t.coverUrl,
      thumbnailUrlHiRes: t.coverUrl,
      videoId: t.id.replaceAll('yt-', ''),
      artists: t.artists,
      albumName: t.album,
      durationSeconds: t.durationSeconds,
      durationText: t.formattedDuration,
    );
  }

  SearchVideoItem _trackToSearchVideoItem(Track t) {
    return SearchVideoItem(
      id: t.id,
      title: t.title,
      subtitle: t.artist,
      thumbnailUrl: t.coverUrl,
      thumbnailUrlHiRes: t.coverUrl,
      videoId: t.id.replaceAll('yt-', ''),
      channel: t.artist,
      durationText: t.formattedDuration,
    );
  }

  Future<List<SearchItem>> _fetchFallbackItems(
    String q,
    SearchFilter filter, {
    bool Function()? isCurrent,
  }) async {
    try {
      if (isCurrent?.call() == false) return const [];
      final qLower = q.toLowerCase();

      // 1. Offline downloaded songs matching query (always safe & user-owned)
      final offlineMatches = DownloadService.instance.downloadedTracks
          .where(
            (t) =>
                t.title.toLowerCase().contains(qLower) ||
                t.artist.toLowerCase().contains(qLower) ||
                t.album.toLowerCase().contains(qLower),
          )
          .take(15)
          .toList();
      if (offlineMatches.isNotEmpty && filter == SearchFilter.all) {
        // Only use offline as fallback if native & backend cloud also return empty
        if (InnerTubeService.instance.isNativeAvailable) {
          final tracks = await InnerTubeService.instance
              .searchSongsNative(q)
              .timeout(const Duration(seconds: 3), onTimeout: () => <Track>[]);
          if (isCurrent?.call() == false) return const [];
          if (tracks.isNotEmpty) {
            return tracks.map(_trackToSearchSongItem).toList();
          }
        }
        return offlineMatches.map(_trackToSearchSongItem).toList();
      }

      if (filter == SearchFilter.videos) {
        final videos = await InnerTubeService.instance
            .searchVideos(q)
            .timeout(const Duration(seconds: 3), onTimeout: () => <Track>[]);
        if (videos.isNotEmpty) {
          return videos.map(_trackToSearchVideoItem).toList();
        }
      } else if (filter == SearchFilter.artists) {
        final artists = await InnerTubeService.instance
            .searchArtists(q)
            .timeout(const Duration(seconds: 3), onTimeout: () => const []);
        if (artists.isNotEmpty) {
          return artists
              .map(
                (a) => SearchArtistItem(
                  id: a.id,
                  title: a.name,
                  subtitle: 'Artist',
                  thumbnailUrl: a.image,
                  thumbnailUrlHiRes: a.image,
                  browseId: a.id,
                ),
              )
              .toList();
        }
      }

      if (isCurrent?.call() == false) return const [];
      // 2. Fast native songs attempt
      if (InnerTubeService.instance.isNativeAvailable) {
        final tracks = await InnerTubeService.instance
            .searchSongsNative(q)
            .timeout(const Duration(seconds: 3), onTimeout: () => <Track>[]);
        if (tracks.isNotEmpty) {
          return tracks.map(_trackToSearchSongItem).toList();
        }
      }

      // 3. Offline downloaded tracks (if user has no connectivity)
      if (offlineMatches.isNotEmpty) {
        return offlineMatches.map(_trackToSearchSongItem).toList();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SearchDataService] fallback error: $e');
    }
    return const [];
  }

  /// Instant local fallback ONLY from offline downloaded music (never home-feed pollution).
  SearchResult getFallbackResult(String query, SearchFilter filter) {
    final q = query.trim();
    final qLower = q.toLowerCase();
    final tracks = DownloadService.instance.downloadedTracks
        .where(
          (t) =>
              t.title.toLowerCase().contains(qLower) ||
              t.artist.toLowerCase().contains(qLower) ||
              t.album.toLowerCase().contains(qLower),
        )
        .take(12)
        .map(_trackToSearchSongItem)
        .toList();

    final intent = SearchIntentDetector.detectIntent(q, tracks);
    return SearchRanker.rank(
      items: tracks,
      intent: intent,
      countryCode: CountryService.instance.currentCode,
      affinityKeys: getAffinityKeys(q),
    );
  }
}
