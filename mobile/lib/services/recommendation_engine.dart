// lib/services/recommendation_engine.dart
//
// ZENIFY GLOBAL PERSONALIZED MUSIC RECOMMENDATION ENGINE
//
// Implements an evolving user taste profile, behavioural preference learning,
// anti-repetition controls, strict language eligibility (never over-indexing
// on isolated 1-song plays), and personalized shelf generation.

import 'dart:math' as math;

import '../models/track.dart';
import 'album_resolver.dart';
import 'artist_service.dart';
import 'country_service.dart';
import 'innertube_service.dart';
import 'library_store.dart';
import 'listening_history_service.dart';
import 'smart_queue_engine.dart';
import 'suggest_less_service.dart';
import 'user_preferences_service.dart';

/// Weights for composite ranking score (Normalized to 100.0)
class RecommendationWeights {
  static const double historySimilarity = 30.0;
  static const double artistAffinity = 20.0;
  static const double genreAffinity = 15.0;
  static const double behaviouralScore = 15.0;
  static const double audioEnergySimilarity = 10.0;
  static const double discoveryFreshness = 10.0;

  /// Anti-repetition limits
  static const int maxConsecutiveArtist = 1;
  static const int maxTracksPerArtist = 2;
  static const Duration antiRepetitionWindow = Duration(hours: 24);
  static const Duration weekCooldownWindow = Duration(days: 7);
}

/// Snapshot of the listener's evolving musical preferences and behavioral signals.
class UserTasteProfile {
  final List<String> selectedLanguages;
  final List<String> qualifiedListenedLanguages;
  final List<String> recommendedLanguages;
  final List<String> favoriteArtists;
  final List<String> topListenedArtists;
  final List<String> preferredGenres;
  final Set<String> recentTrackIds24h;
  final Set<String> recentTrackSignatures24h;
  final Set<String> weekTrackIds;
  final Set<String> likedTrackIds;
  final Set<String> skippedTrackSignatures;
  final Set<String> suppressedTrackIds;
  final Set<String> suppressedTrackSignatures;
  final String primaryLanguage;
  final String primaryGenre;

  const UserTasteProfile({
    required this.selectedLanguages,
    required this.qualifiedListenedLanguages,
    required this.recommendedLanguages,
    required this.favoriteArtists,
    required this.topListenedArtists,
    required this.preferredGenres,
    required this.recentTrackIds24h,
    required this.recentTrackSignatures24h,
    required this.weekTrackIds,
    required this.likedTrackIds,
    required this.skippedTrackSignatures,
    this.suppressedTrackIds = const {},
    this.suppressedTrackSignatures = const {},
    required this.primaryLanguage,
    required this.primaryGenre,
  });

  bool get isColdStart =>
      qualifiedListenedLanguages.isEmpty &&
      topListenedArtists.isEmpty &&
      recentTrackIds24h.isEmpty;
}

class RecommendationEngine {
  RecommendationEngine._();
  static final RecommendationEngine instance = RecommendationEngine._();

  /// Builds a live, reactive UserTasteProfile combining explicit preferences
  /// with validated listening telemetry.
  UserTasteProfile buildTasteProfile() {
    final prefs = UserPreferencesService.instance.currentPrefs;
    final history = ListeningHistoryService.instance;

    // 1. Explicitly selected languages (always top tier)
    final selectedLangs = prefs.languages
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    // 2. Qualified history languages (>= 3 plays and >= 15% ratio)
    final qualifiedLangs = history.qualifiedListenedLanguages;

    // 3. Recommended Languages = Selected + Qualified Listened
    final seenLangs = <String>{};
    final recLangs = <String>[];
    for (final l in [...selectedLangs, ...qualifiedLangs]) {
      final clean = l.trim();
      if (clean.isNotEmpty && seenLangs.add(clean.toLowerCase())) {
        recLangs.add(clean);
      }
    }

    // 4. Artists
    final favArtists = prefs.favoriteArtists
        .map((a) => a.name.trim())
        .where((a) => a.isNotEmpty)
        .toList();
    final topArtists = history.topListenedArtistNames;

    // 5. Genres (explicit preferences + qualified genres inferred from listening history)
    final seenGenres = <String>{};
    final genres = <String>[];
    for (final g in prefs.genres) {
      final clean = g.trim();
      if (clean.isNotEmpty && seenGenres.add(clean.toLowerCase())) {
        genres.add(clean);
      }
    }
    final allHistory = history.recentTracks;
    if (allHistory.isNotEmpty) {
      final histGenreCounts = <String, int>{};
      for (final t in allHistory) {
        final g = SmartQueueEngine.detectGenre(t).trim().toLowerCase();
        if (g.isNotEmpty) {
          histGenreCounts[g] = (histGenreCounts[g] ?? 0) + 1;
        }
      }
      final sortedGenres = histGenreCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final e in sortedGenres) {
        if (e.value >= 2 && seenGenres.add(e.key)) {
          genres.add(e.key);
        }
      }
    }

    // 6. Anti-repetition sets from recent history
    final recent24hIds = <String>{};
    final recent24hSigs = <String>{};
    final weekIds = <String>{};

    for (final t in allHistory) {
      final id = t.id.replaceFirst('yt-', '').trim();
      final sig = SmartQueueEngine.normalizeSignature(t.title, t.artist);
      recent24hIds.add(t.id);
      recent24hIds.add(id);
      if (sig.isNotEmpty) recent24hSigs.add(sig);
      weekIds.add(t.id);
      weekIds.add(id);
    }

    // 7. Liked songs from LibraryStore
    final likedIds = <String>{};
    for (final t in LibraryStore.instance.likedTracks) {
      likedIds.add(t.id);
      likedIds.add(t.id.replaceFirst('yt-', '').trim());
    }

    // 8. Skips from sessions
    final skippedSigs = <String>{};
    for (final s in history.getLocalSessions()) {
      if (s['isSkip'] == true) {
        final title = s['trackTitle']?.toString() ?? '';
        final artist = s['artistName']?.toString() ?? '';
        final sig = SmartQueueEngine.normalizeSignature(title, artist);
        if (sig.isNotEmpty) skippedSigs.add(sig);
      }
    }

    final primaryLang = recLangs.isNotEmpty
        ? recLangs.first
        : (prefs.primaryLanguage ?? '');
    final primaryGenre = genres.isNotEmpty ? genres.first : '';

    return UserTasteProfile(
      selectedLanguages: selectedLangs,
      qualifiedListenedLanguages: qualifiedLangs,
      recommendedLanguages: recLangs,
      favoriteArtists: favArtists,
      topListenedArtists: topArtists,
      preferredGenres: genres,
      recentTrackIds24h: recent24hIds,
      recentTrackSignatures24h: recent24hSigs,
      weekTrackIds: weekIds,
      likedTrackIds: likedIds,
      skippedTrackSignatures: skippedSigs,
      suppressedTrackIds: SuggestLessService.instance.suppressedTrackIds,
      suppressedTrackSignatures: SuggestLessService.instance.suppressedSignatures,
      primaryLanguage: primaryLang,
      primaryGenre: primaryGenre,
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Hard Eligibility Filtering & Composite Scoring
  // ───────────────────────────────────────────────────────────────────────────

  bool _isSuppressedTrack(Track track, UserTasteProfile profile) {
    if (SuggestLessService.instance.isSuppressed(track)) return true;
    final cleanId = SuggestLessService.canonicalTrackKey(track.id);
    if (profile.suppressedTrackIds.contains(track.id) ||
        (cleanId.isNotEmpty && profile.suppressedTrackIds.contains(cleanId))) {
      return true;
    }
    final sig = SmartQueueEngine.normalizeSignature(track.title, track.artist);
    if (sig.isNotEmpty && profile.suppressedTrackSignatures.contains(sig)) {
      return true;
    }
    return false;
  }

  /// Checks if a candidate track is eligible under the user's taste profile.
  bool isEligible(
    Track track,
    UserTasteProfile profile, {
    bool allowRecent = false,
  }) {
    // 1. Playability & Suggest Less check (strict no-suggestion enforcement)
    if (track.id.isEmpty || track.title.trim().isEmpty) return false;
    if (_isSuppressedTrack(track, profile)) return false;

    final cleanId = track.id.replaceFirst('yt-', '').trim();
    final sig = SmartQueueEngine.normalizeSignature(track.title, track.artist);

    // 2. Anti-repetition: exclude tracks played in last 24 hours
    if (!allowRecent) {
      if (profile.recentTrackIds24h.contains(track.id) ||
          profile.recentTrackIds24h.contains(cleanId)) {
        return false;
      }
      if (sig.isNotEmpty && profile.recentTrackSignatures24h.contains(sig)) {
        return false;
      }
    }

    // 3. Language Eligibility:
    // If user has recommended languages (selected or qualified listened),
    // candidate's language must match or be undetermined AND carry zero conflicting language indicators.
    if (profile.recommendedLanguages.isNotEmpty) {
      final recLangsLower = profile.recommendedLanguages
          .map((l) => l.toLowerCase().trim())
          .where((l) => l.isNotEmpty)
          .toSet();
      final candLang = SmartQueueEngine.detectLanguage(
        track,
      ).toLowerCase().trim();
      if (candLang.isNotEmpty && !recLangsLower.contains(candLang)) {
        return false;
      }
      if (SmartQueueEngine.hasConflictingLanguageForAllowed(track, recLangsLower)) {
        return false;
      }
    }

    return true;
  }

  static String _canonicalGenreTag(String raw) {
    final g = raw.toLowerCase().trim();
    if (g.isEmpty) return '';
    if (g.contains('lofi') || g.contains('lo-fi') || g.contains('chill')) return 'lofi';
    if (g.contains('acoustic') || g.contains('unplugged')) return 'acoustic';
    if (g.contains('hip') || g.contains('rap') || g.contains('trap') || g.contains('drill')) return 'hiphop';
    if (g.contains('edm') || g.contains('electro') || g.contains('dance') || g.contains('party') || g.contains('club')) return 'electronic';
    if (g.contains('rock') || g.contains('metal') || g.contains('punk')) return 'rock';
    if (g.contains('indie')) return 'indie';
    if (g.contains('devotional') || g.contains('sufi') || g.contains('bhajan') || g.contains('qawwali') || g.contains('gospel')) return 'devotional';
    if (g.contains('r&b') || g.contains('rnb') || g.contains('soul')) return 'rnb';
    if (g.contains('classical') || g.contains('carnatic') || g.contains('hindustani')) return 'classical';
    if (g.contains('roman') || g.contains('melody') || g.contains('love') || g.contains('pop')) return 'romance';
    if (g.contains('sad') || g.contains('melancholy') || g.contains('heartbreak')) return 'melancholy';
    return g;
  }

  static double _genreAffinityScore(Track candidate, UserTasteProfile profile) {
    if (profile.preferredGenres.isEmpty) return 0.0;
    final prefTags = profile.preferredGenres
        .map(_canonicalGenreTag)
        .where((g) => g.isNotEmpty)
        .toSet();
    if (prefTags.isEmpty) return 0.0;

    final detected = SmartQueueEngine.detectGenre(candidate);
    final candTag = _canonicalGenreTag(detected);
    final rawText = '${candidate.title} ${candidate.album} ${candidate.artist}'.toLowerCase();

    if (candTag.isNotEmpty && prefTags.contains(candTag)) {
      return RecommendationWeights.genreAffinity;
    }
    for (final p in profile.preferredGenres) {
      final token = p.toLowerCase().trim();
      if (token.isNotEmpty && rawText.contains(token)) {
        return RecommendationWeights.genreAffinity;
      }
    }
    if (candTag.isNotEmpty && !prefTags.contains(candTag)) {
      // Gentle penalty for explicit contrasting genre when user has clear genre tastes
      return -6.0;
    }
    return 0.0;
  }

  /// Calculates composite score for a candidate track based on the user's profile.
  double calculateScore({
    required Track candidate,
    required UserTasteProfile profile,
    double targetEnergy = 0.50,
  }) {
    double score = 0.0;
    final candArtist = candidate.artist.toLowerCase().trim();
    final candSig = SmartQueueEngine.normalizeSignature(
      candidate.title,
      candidate.artist,
    );

    // A. Language Affinity (25%)
    final candLang = SmartQueueEngine.detectLanguage(
      candidate,
    ).toLowerCase().trim();
    if (candLang.isNotEmpty) {
      final recLangsLower = profile.recommendedLanguages
          .map((l) => l.toLowerCase().trim())
          .toList();
      final idx = recLangsLower.indexOf(candLang);
      if (idx == 0) {
        score += 25.0; // Primary language match
      } else if (idx > 0) {
        score += 18.0; // Secondary qualified language match
      } else if (recLangsLower.isNotEmpty) {
        score -= 30.0; // Explicit language mismatch penalty
      }
    } else {
      score += 8.0; // Neutral for instrumental/unclassified
    }

    // B. Artist Affinity (20%)
    final favArtistsLower = profile.favoriteArtists
        .map((a) => a.toLowerCase().trim())
        .toList();
    final topArtistsLower = profile.topListenedArtists
        .map((a) => a.toLowerCase().trim())
        .toList();

    if (favArtistsLower.contains(candArtist) ||
        candidate.artistNames.any(
          (a) => favArtistsLower.contains(a.toLowerCase().trim()),
        )) {
      score += RecommendationWeights.artistAffinity;
    } else if (topArtistsLower.contains(candArtist) ||
        candidate.artistNames.any(
          (a) => topArtistsLower.contains(a.toLowerCase().trim()),
        )) {
      score += RecommendationWeights.artistAffinity * 0.85;
    }

    // C. Genre Affinity (15%)
    score += _genreAffinityScore(candidate, profile);

    // D. Behavioural Feedback (15%)
    if (profile.likedTrackIds.contains(candidate.id) ||
        profile.likedTrackIds.contains(
          candidate.id.replaceFirst('yt-', '').trim(),
        )) {
      score += RecommendationWeights.behaviouralScore; // Loved song bonus
    }
    if (profile.skippedTrackSignatures.contains(candSig)) {
      score -= RecommendationWeights.behaviouralScore; // Repeated skip penalty
    }

    // E. Audio Energy Match (10%)
    final candEnergy = SmartQueueEngine.estimateEnergy(candidate);
    final energyDelta = (candEnergy - targetEnergy).abs();
    score +=
        (1.0 - energyDelta.clamp(0.0, 1.0)) *
        RecommendationWeights.audioEnergySimilarity;

    // F. 7-Day Cooldown Penalty
    if (profile.weekTrackIds.contains(candidate.id) ||
        profile.weekTrackIds.contains(
          candidate.id.replaceFirst('yt-', '').trim(),
        )) {
      score -= 8.0;
    }

    // G. Freshness / Discovery (+10%)
    if (!profile.weekTrackIds.contains(candidate.id)) {
      score += RecommendationWeights.discoveryFreshness;
    }

    return score;
  }

  /// Universal candidate filter and ranker honoring language eligibility,
  /// artist capping, and anti-repetition.
  List<Track> filterAndRankCandidates({
    required List<Track> candidates,
    required UserTasteProfile profile,
    int limit = 12,
    double targetEnergy = 0.50,
    bool allowRecent = false,
    bool forceShuffle = false,
  }) {
    if (candidates.isEmpty) return const [];

    // 1. Deduplicate candidates by ID and normalized signature, strictly removing suppressed tracks
    final deduped = <Track>[];
    final seenIds = <String>{};
    final seenSigs = <String>{};

    for (final t in candidates) {
      if (_isSuppressedTrack(t, profile)) continue;
      final cleanId = t.id.replaceFirst('yt-', '').trim();
      final sig = SmartQueueEngine.normalizeSignature(t.title, t.artist);
      if (seenIds.add(t.id) && seenIds.add(cleanId)) {
        if (sig.isEmpty || seenSigs.add(sig)) {
          deduped.add(t);
        }
      }
    }
    if (deduped.isEmpty) return const [];

    // 2. Filter by eligibility (language compatibility & 24h anti-repetition)
    var eligible = deduped
        .where((t) => isEligible(t, profile, allowRecent: allowRecent))
        .toList();

    // If strict 24h anti-repetition left no tracks, allow recent tracks while STILL
    // strictly enforcing language compatibility and suppression!
    if (eligible.isEmpty && !allowRecent) {
      eligible = deduped
          .where((t) => isEligible(t, profile, allowRecent: true))
          .toList();
    }

    final pool = eligible.isNotEmpty
        ? eligible
        : (profile.recommendedLanguages.isEmpty ? deduped : const <Track>[]);
    if (pool.isEmpty) return const [];

    // 3. Score all candidates (with exploration jitter on manual refresh)
    final rng = forceShuffle ? math.Random() : null;
    final scored = pool.map((t) {
      final baseScore = calculateScore(
        candidate: t,
        profile: profile,
        targetEnergy: targetEnergy,
      );
      final s = rng != null
          ? baseScore + (rng.nextDouble() * 18.0 - 9.0)
          : baseScore;
      return (track: t, score: s);
    }).toList();

    // Sort descending by score
    scored.sort((a, b) => b.score.compareTo(a.score));

    // 4. Variety Capping: Max 2 tracks per artist, no consecutive same artist
    final result = <Track>[];
    final artistCounts = <String, int>{};
    final candidatesList = scored.map((e) => e.track).toList();

    while (candidatesList.isNotEmpty && result.length < limit) {
      int pickIdx = -1;

      for (int i = 0; i < candidatesList.length; i++) {
        final t = candidatesList[i];
        final aLower = t.artist.toLowerCase().trim();
        final currentCount = artistCounts[aLower] ?? 0;

        // Skip if artist hit cap (max 2 per shelf)
        if (currentCount >= RecommendationWeights.maxTracksPerArtist &&
            candidatesList.length > limit) {
          continue;
        }

        // Skip if consecutive same artist
        if (result.isNotEmpty &&
            result.last.artist.toLowerCase().trim() == aLower) {
          continue;
        }

        pickIdx = i;
        break;
      }

      // If strict variety couldn't find a track, relax consecutive check
      if (pickIdx == -1) {
        pickIdx = 0;
      }

      final chosen = candidatesList.removeAt(pickIdx);
      final aLower = chosen.artist.toLowerCase().trim();
      artistCounts[aLower] = (artistCounts[aLower] ?? 0) + 1;
      result.add(chosen);
    }

    return result;
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Surface Generators for Home Screen & Discovery
  // ───────────────────────────────────────────────────────────────────────────

  /// Generates truly personalized "Made for You / Quick Picks".
  /// Blends related tracks to loved songs, radio for favorite artists,
  /// and top hits in the user's primary languages.
  Future<List<Track>> getPersonalizedQuickPicks({
    int limit = 16,
    bool forceRefresh = false,
  }) async {
    final profile = buildTasteProfile();
    final futures = <Future<List<Track>>>[];

    // 1. Related to most recent non-skipped track (or liked song if history empty)
    final recentHistory = ListeningHistoryService.instance.getRecentTracks();
    final likedTracks = LibraryStore.instance.likedTracks;
    final seedTrack = recentHistory.isNotEmpty
        ? recentHistory.first
        : (likedTracks.isNotEmpty ? likedTracks.first : null);
    if (seedTrack != null) {
      futures.add(
        InnerTubeService.instance
            .fetchRelated(
              seedTrack,
              targetLanguage: profile.primaryLanguage.isNotEmpty
                  ? profile.primaryLanguage
                  : null,
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    // 2. Favorite / Top Listened Artist Page + Similar Same-Language Artists
    final primaryArtist = profile.favoriteArtists.isNotEmpty
        ? profile.favoriteArtists.first
        : (profile.topListenedArtists.isNotEmpty
              ? profile.topListenedArtists.first
              : null);
    final recLangSet = profile.recommendedLanguages
        .map((l) => l.toLowerCase().trim())
        .where((l) => l.isNotEmpty)
        .toSet();

    if (primaryArtist != null && primaryArtist.isNotEmpty) {
      futures.add(
        (() async {
          final artistTracks = <Track>[];
          final artistProfile = await ArtistService.instance
              .getArtist(primaryArtist)
              .timeout(const Duration(milliseconds: 3500), onTimeout: () => null)
              .catchError((_) => null);
          if (artistProfile != null) {
            artistTracks.addAll(artistProfile.topSongs);
            final simArtists = artistProfile.relatedArtists
                .where((ra) {
                  if (ra.name.trim().isEmpty) return false;
                  if (recLangSet.isEmpty) return true;
                  final dummy = Track(
                    id: '',
                    title: ra.name,
                    artist: ra.name,
                    album: '',
                    coverUrl: '',
                    durationSeconds: 0,
                  );
                  return !SmartQueueEngine.hasConflictingLanguageForAllowed(
                    dummy,
                    recLangSet,
                  );
                })
                .take(2)
                .toList();
            if (simArtists.isNotEmpty) {
              final simProfiles = await Future.wait(
                simArtists.map(
                  (ra) => ArtistService.instance
                      .getArtist(ra.name, browseId: ra.browseId)
                      .timeout(const Duration(milliseconds: 2500), onTimeout: () => null)
                      .catchError((_) => null),
                ),
              );
              for (final sp in simProfiles) {
                if (sp != null) artistTracks.addAll(sp.topSongs);
              }
            }
          }
          if (artistTracks.isEmpty) {
            return InnerTubeService.instance
                .search(
                  '$primaryArtist ${forceRefresh ? "best songs" : "radio"}',
                  forceRefresh: forceRefresh,
                )
                .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
                .catchError((_) => <Track>[]);
          }
          return artistTracks;
        })(),
      );
    }

    // 3. Second Favorite or Top Listened Artist (distinct from primaryArtist)
    final secondArtistCandidate = <String>[
      ...profile.favoriteArtists,
      ...profile.topListenedArtists,
    ].firstWhere(
      (a) =>
          a.trim().isNotEmpty &&
          a.trim().toLowerCase() != (primaryArtist ?? '').trim().toLowerCase(),
      orElse: () => '',
    );
    final secondArtist =
        secondArtistCandidate.isNotEmpty ? secondArtistCandidate : null;
    if (secondArtist != null && secondArtist.isNotEmpty) {
      futures.add(
        InnerTubeService.instance
            .search(
              '$secondArtist ${forceRefresh ? "top tracks" : "hits"}',
              forceRefresh: forceRefresh,
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    // 4. Recommended languages + preferred genre hits (up to 2 languages)
    final queryLangs = profile.recommendedLanguages.take(2).toList();
    if (queryLangs.isNotEmpty) {
      for (int i = 0; i < queryLangs.length; i++) {
        final lang = queryLangs[i];
        final genrePart = (i < profile.preferredGenres.length)
            ? profile.preferredGenres[i]
            : profile.primaryGenre;
        final q = genrePart.isNotEmpty
            ? '$lang $genrePart ${forceRefresh ? "popular" : "top"} hits'
            : '$lang ${forceRefresh ? "popular" : "trending"} hits';
        futures.add(
          InnerTubeService.instance
              .search(q, forceRefresh: forceRefresh)
              .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
              .catchError((_) => <Track>[]),
        );
      }
    } else if (profile.primaryGenre.isNotEmpty) {
      futures.add(
        InnerTubeService.instance
            .search(
              '${profile.primaryGenre} ${forceRefresh ? "popular" : "top"} songs',
              forceRefresh: forceRefresh,
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    // 5. Fallback if new user has no preferences
    if (futures.isEmpty) {
      final country = CountryService.instance.currentCountry;
      futures.add(
        InnerTubeService.instance
            .getHomeFeed(countryCode: country.code, forceRefresh: forceRefresh)
            .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    try {
      final lists = await Future.wait(futures);
      final combined = <Track>[];
      for (final l in lists) {
        combined.addAll(l);
      }
      return filterAndRankCandidates(
        candidates: combined,
        profile: profile,
        limit: limit,
        forceShuffle: forceRefresh,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Generates New Releases strictly matching user's qualified languages & artists.
  Future<List<Track>> getRecommendedNewReleases({
    int limit = 12,
    bool forceRefresh = false,
  }) async {
    final profile = buildTasteProfile();
    final futures = <Future<List<Track>>>[];

    // 1. New releases in user's qualified languages & genres (max 2)
    for (final l in profile.recommendedLanguages.take(2)) {
      final genrePart = profile.primaryGenre.isNotEmpty
          ? ' ${profile.primaryGenre}'
          : '';
      futures.add(
        InnerTubeService.instance
            .search('latest $l$genrePart songs 2026', forceRefresh: forceRefresh)
            .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    // 2. Favorite or top listened artist new song
    final newRelArtist = profile.favoriteArtists.isNotEmpty
        ? profile.favoriteArtists.first
        : (profile.topListenedArtists.isNotEmpty
              ? profile.topListenedArtists.first
              : null);
    if (newRelArtist != null && newRelArtist.isNotEmpty) {
      futures.add(
        InnerTubeService.instance
            .search(
              'new song $newRelArtist',
              forceRefresh: forceRefresh,
            )
            .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    // 2b. Genre-only fallback when no language is selected
    if (profile.recommendedLanguages.isEmpty &&
        profile.primaryGenre.isNotEmpty) {
      futures.add(
        InnerTubeService.instance
            .search(
              'latest ${profile.primaryGenre} ${CountryService.instance.currentCountry.name} songs',
              forceRefresh: forceRefresh,
            )
            .timeout(const Duration(seconds: 5), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    // 3. Fallback regional releases
    if (futures.isEmpty) {
      final country = CountryService.instance.currentCountry;
      futures.add(
        InnerTubeService.instance
            .getNewReleases(
              countryCode: country.code,
              forceRefresh: forceRefresh,
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
            .catchError((_) => <Track>[]),
      );
    }

    try {
      final lists = await Future.wait(futures);
      final combined = <Track>[];
      for (final l in lists) {
        combined.addAll(l);
      }
      return filterAndRankCandidates(
        candidates: combined,
        profile: profile,
        limit: limit,
        allowRecent: true, // New releases can be newly discovered
        forceShuffle: forceRefresh,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Context-aware Time of Day recommendations strictly matching user's language & mood.
  Future<List<Track>> getTimeOfDayRecommendations({
    int limit = 12,
    bool forceRefresh = false,
  }) async {
    final profile = buildTasteProfile();
    final timeCtx = ListeningHistoryService.getTimeOfDayContext(
      profile.primaryLanguage,
    );

    final countryName = CountryService.instance.currentCountry.name;
    final timeQuery = profile.primaryLanguage.isNotEmpty
        ? '${profile.primaryLanguage} ${profile.primaryGenre.isNotEmpty ? "${profile.primaryGenre} " : ""}${timeCtx.defaultSearchTerm}'
        : (profile.primaryGenre.isNotEmpty
              ? '$countryName ${profile.primaryGenre} ${timeCtx.defaultSearchTerm}'
              : '$countryName ${timeCtx.defaultSearchTerm}');

    try {
      final tracks = await InnerTubeService.instance
          .search(timeQuery, forceRefresh: forceRefresh)
          .timeout(const Duration(seconds: 6), onTimeout: () => <Track>[])
          .catchError((_) => <Track>[]);

      final hour = DateTime.now().hour;
      final targetEnergy = (hour >= 5 && hour < 12)
          ? 0.40
          : (hour >= 12 && hour < 17)
          ? 0.55
          : (hour >= 17 && hour < 22)
          ? 0.65
          : 0.30;
      return filterAndRankCandidates(
        candidates: tracks,
        profile: profile,
        limit: limit,
        targetEnergy: targetEnergy,
        forceShuffle: forceRefresh,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Spotlight songs for a favorite artist.
  Future<List<Track>> getFavoriteArtistTracks(
    String artistName, {
    int limit = 8,
    bool forceRefresh = false,
  }) async {
    final profile = buildTasteProfile();
    try {
      final tracks = await InnerTubeService.instance
          .search('$artistName hits', forceRefresh: forceRefresh)
          .timeout(const Duration(seconds: 4), onTimeout: () => <Track>[])
          .catchError((_) => <Track>[]);

      return filterAndRankCandidates(
        candidates: tracks,
        profile: profile,
        limit: limit,
        allowRecent: true, // Artist spotlight allows familiar favorite tracks
        forceShuffle: forceRefresh,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Returns personalized and ranked artist cards based on user's taste.
  Future<List<({String image, String name, String subs})>>
  getPersonalizedArtists({int limit = 10}) async {
    final profile = buildTasteProfile();
    final prefs = UserPreferencesService.instance.currentPrefs;
    final history = ListeningHistoryService.instance;

    final result = <({String image, String name, String subs})>[];
    final seen = <String>{};

    // 1. Explicit user favorite artists
    for (final fa in prefs.favoriteArtists) {
      final lower = fa.name.trim().toLowerCase();
      if (lower.isNotEmpty && seen.add(lower)) {
        result.add((name: fa.name, subs: 'Favorite Artist', image: fa.image));
      }
    }

    // 2. Most played history artists
    final topHistory = history.getTopArtists(limit: 6);
    for (final h in topHistory) {
      final lower = h.name.trim().toLowerCase();
      if (lower.isNotEmpty && lower != 'unknown artist' && seen.add(lower)) {
        final cached = ArtistService.getCachedAvatar(h.name) ?? '';
        result.add((
          name: h.name,
          subs: '${h.plays} plays • Top Artist',
          image: cached,
        ));
      }
    }

    // 3. Related artists & language/genre/region artists fetched live from InnerTube
    final seedArtist = result.isNotEmpty ? result.first.name : '';
    final futures = <Future<void>>[];

    if (seedArtist.isNotEmpty) {
      futures.add(
        ArtistService.instance
            .getArtist(seedArtist)
            .timeout(const Duration(seconds: 4), onTimeout: () => null)
            .then((ap) {
              if (ap == null) return;
              for (final ra in ap.relatedArtists) {
                final lower = ra.name.trim().toLowerCase();
                if (lower.isEmpty || !seen.add(lower)) continue;
                final cached = ArtistService.getCachedAvatar(ra.name) ?? '';
                result.add((
                  name: ra.name,
                  subs: 'Similar to $seedArtist',
                  image: ra.imageUrl.isNotEmpty ? ra.imageUrl : cached,
                ));
              }
            })
            .catchError((_) {}),
      );
    }

    if (result.length < limit) {
      final langPart = profile.primaryLanguage;
      final genrePart = profile.primaryGenre;
      final countryName = CountryService.instance.currentCountry.name;
      final artistQuery = [
        if (langPart.isNotEmpty) langPart,
        if (genrePart.isNotEmpty) genrePart,
        if (langPart.isEmpty && genrePart.isEmpty) countryName,
        'music artists',
      ].join(' ');
      futures.add(
        InnerTubeService.instance
            .searchArtistsNative(artistQuery)
            .timeout(const Duration(seconds: 4), onTimeout: () => const [])
            .then((list) {
              for (final it in list) {
                final name = (it['name'] ?? it['title'] ?? '').toString().trim();
                final lower = name.toLowerCase();
                if (lower.isEmpty || !seen.add(lower)) continue;
                final img = (it['thumbnail'] ?? '').toString();
                result.add((
                  name: name,
                  subs: langPart.isNotEmpty
                      ? 'Top Artist • $langPart'
                      : 'Top Artist • $countryName',
                  image: img.isNotEmpty
                      ? img
                      : (ArtistService.getCachedAvatar(name) ?? ''),
                ));
              }
            })
            .catchError((_) {}),
      );
    }

    if (futures.isNotEmpty) {
      await Future.wait(futures);
    }

    // 4. Background avatar pre-resolution
    for (final a in result) {
      if (a.image.isEmpty) {
        ArtistService.resolveArtistAvatar(a.name);
      }
    }

    return result.take(limit).toList();
  }

  /// Filters and ranks Album / Single releases strictly by user's language,
  /// favorite/listened artists, history albums, and preferred genres.
  List<ReleaseSummary> filterAndRankReleases(
    List<ReleaseSummary> releases, {
    UserTasteProfile? profile,
    int limit = 15,
  }) {
    if (releases.isEmpty) return const [];
    final p = profile ?? buildTasteProfile();

    final recLangsLower = p.recommendedLanguages
        .map((l) => l.toLowerCase().trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final favArtistsLower = p.favoriteArtists
        .map((a) => a.toLowerCase().trim())
        .where((a) => a.isNotEmpty)
        .toSet();
    final topArtistsLower = p.topListenedArtists
        .map((a) => a.toLowerCase().trim())
        .where((a) => a.isNotEmpty)
        .toSet();
    final prefGenresLower = p.preferredGenres
        .map(_canonicalGenreTag)
        .where((g) => g.isNotEmpty)
        .toSet();

    // Albums & artists from listening history / liked tracks
    final historyAlbums = <String>{};
    for (final t in ListeningHistoryService.instance.recentTracks) {
      final alb = t.album.trim().toLowerCase();
      if (alb.isNotEmpty && alb != 'single' && alb != 'unknown album') {
        historyAlbums.add(alb);
      }
    }
    for (final t in LibraryStore.instance.likedTracks) {
      final alb = t.album.trim().toLowerCase();
      if (alb.isNotEmpty && alb != 'single' && alb != 'unknown album') {
        historyAlbums.add(alb);
      }
    }

    final scored = <({ReleaseSummary release, double score, bool langMatched, bool artistMatched})>[];
    final seenIds = <String>{};

    for (final r in releases) {
      final id = (r.browseId ?? '').trim().isNotEmpty
          ? r.browseId!.trim()
          : '${r.title.toLowerCase().trim()}|${r.artist.toLowerCase().trim()}';
      if (!seenIds.add(id)) continue;
      final dummy = Track(
        id: id,
        title: r.title,
        artist: r.artist,
        album: r.title,
        coverUrl: r.coverUrl,
        durationSeconds: 0,
      );
      final lang = SmartQueueEngine.detectLanguage(dummy).toLowerCase().trim();
      final artistLower = r.artist.toLowerCase().trim();
      final titleLower = r.title.toLowerCase().trim();

      final isFavArtist = favArtistsLower.any(
        (a) => artistLower.contains(a) || a.contains(artistLower),
      );
      final isTopArtist = topArtistsLower.any(
        (a) => artistLower.contains(a) || a.contains(artistLower),
      );
      final isHistAlbum = historyAlbums.contains(titleLower);
      final artistMatched = isFavArtist || isTopArtist || isHistAlbum;

      // Reject explicit conflicting language unless it's a directly favored artist/album
      if (recLangsLower.isNotEmpty && !artistMatched) {
        if (lang.isNotEmpty && !recLangsLower.contains(lang)) {
          continue;
        }
        if (SmartQueueEngine.hasConflictingLanguageForAllowed(
          dummy,
          recLangsLower.toSet(),
        )) {
          continue;
        }
      }

      double score = 0.0;
      bool langMatched = false;
      if (lang.isNotEmpty && recLangsLower.isNotEmpty) {
        final idx = recLangsLower.indexOf(lang);
        if (idx == 0) {
          score += 30.0;
          langMatched = true;
        } else if (idx > 0) {
          score += 22.0;
          langMatched = true;
        }
      }

      if (isFavArtist) score += 28.0;
      if (isTopArtist) score += 20.0;
      if (isHistAlbum) score += 16.0;

      if (prefGenresLower.isNotEmpty) {
        final gTag = _canonicalGenreTag(SmartQueueEngine.detectGenre(dummy));
        if (gTag.isNotEmpty && prefGenresLower.contains(gTag)) {
          score += 12.0;
        }
      }

      scored.add((
        release: r,
        score: score,
        langMatched: langMatched,
        artistMatched: artistMatched,
      ));
    }

    if (scored.isEmpty) {
      return recLangsLower.isNotEmpty ? const [] : releases.take(limit).toList();
    }
    scored.sort((a, b) => b.score.compareTo(a.score));

    // Prefer releases that actually match user's language or artist taste when available
    final matched = scored.where((e) => e.langMatched || e.artistMatched).toList();
    final pool = matched.length >= 4 ? matched : scored;
    return pool.take(limit).map((e) => e.release).toList();
  }
}
