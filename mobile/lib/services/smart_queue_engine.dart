// lib/services/smart_queue_engine.dart
//
// Intelligent Queue Builder & Radio Mix / Autoplay Recommendation Engine
// Applies strict hard filters (Audio vs Video parity, De-duplication by ID and
// normalized signature, Strict same-language enforcement, Vibe/Mood compatibility,
// Suggest Less & Theme/BGM exclusion) followed by soft ranking (Mood/vibe/genre
// match, era & artist affinity, optional randomized freshness jitter, artist
// variety capping, and smooth energy progression).

import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../data/datasources/catalog_datasource.dart';
import '../models/track.dart';
import '../utils/media_normalizer.dart';
import 'api_service.dart';
import 'artist_service.dart';
import 'innertube_service.dart';
import 'recommendation_engine.dart';
import 'suggest_less_service.dart';
import 'tidal_service.dart';
import 'user_preferences_service.dart';

/// Mood/vibe classification used for compatible Radio Mix selection.
enum SmartVibe {
  romantic,
  sad,
  party,
  chill,
  hiphop,
  devotional,
  retro,
  energetic,
  balanced,
}

/// Configurable weights and constants for the Smart Queue Ranking Engine.
class SmartQueueWeights {
  static const double moodVibeWeight = 40.0; // Primary: must match the same vibe
  static const double tempoEnergyWeight = 20.0; // Tempo proximity
  static const double artistAffinityWeight = 15.0;
  static const double albumAffinityWeight = 10.0;
  static const double recEngineRankWeight = 15.0;
  static const double genreMatchBonus = 14.0;
  static const double vibeMatchBonus = 22.0;

  /// Maximum consecutive songs permitted from the same artist in the autoplay queue.
  static const int maxConsecutiveArtist = 2;

  /// Ideal number of autoplay / upcoming songs maintained in Playing Next.
  static const int targetQueueSize = 12;

  /// Trigger threshold to fetch new candidates when Playing Next runs low.
  static const int refillThreshold = 3;

  /// Maximum number of recent history tracks screened for duplicate prevention.
  static const int duplicateHistoryWindow = 100;
}

class SmartQueueEngine {
  /// Authoritative check for whether [track] represents a Music Video vs audio track.
  static bool isVideoTrack(Track track) =>
      track.isVideo ||
      Track.detectIsVideo(
        track.title,
        track.album,
        coverUrl: track.coverUrl,
      ) ||
      track.album.toLowerCase().trim() == 'music video';

  /// Normalizes track title and artist into a clean signature to block remixes,
  /// re-uploads, and feature variants from slipping in as duplicates.
  static String normalizeSignature(String title, String artist) {
    String cleanTitle = MediaNormalizer.cleanCompactTitle(title).toLowerCase();
    // Strip common movie/album parentheticals like (From "Leo"), [Official Video], (Tamil)
    cleanTitle = cleanTitle
        .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
        .replaceAll(RegExp(r'^.*?\s+-\s+'), '')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    String cleanArtist = artist.toLowerCase();
    cleanArtist = cleanArtist
        .replaceAll(RegExp(r'(\b(feat|ft|and|with)\b|&).*'), '')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return '$cleanTitle|$cleanArtist';
  }

  /// Detects the language of a track through metadata, Romanized artist/composer
  /// heuristics, Unicode script ranges, and clean Western/English cues.
  static String detectLanguage(Track track) {
    if (track.language.isNotEmpty && track.language != 'unknown') {
      return track.language.toLowerCase().trim();
    }

    // 1. Authoritative metadata & Romanized composer/artist/keyword heuristics
    final detected = Track.detectLanguage(track.title, track.artist, track.album);
    if (detected != null && detected.isNotEmpty) {
      return detected.toLowerCase();
    }

    final fullText = '${track.title} ${track.artist} ${track.album}';

    // 2. Unicode Script Range Detection
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(fullText)) return 'tamil';
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(fullText)) return 'telugu';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(fullText)) return 'hindi';
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(fullText)) return 'malayalam';
    if (RegExp(r'[\u0C80-\u0CFF]').hasMatch(fullText)) return 'kannada';
    if (RegExp(r'[\u0A00-\u0A7F]').hasMatch(fullText)) return 'punjabi';
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(fullText)) return 'bengali';
    if (RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]').hasMatch(fullText)) return 'korean';
    if (RegExp(r'[\u3040-\u30FF]').hasMatch(fullText)) return 'japanese';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(fullText)) return 'arabic';

    // 3. Conservative English prose detection ONLY when pure Latin ASCII and zero Indic/foreign cues exist
    if (_looksStrictlyEnglish(fullText)) {
      return 'english';
    }

    return '';
  }

  static bool _looksStrictlyEnglish(String raw) {
    // Reject non-ASCII (e.g. accented Spanish/French/Portuguese or Indic/CJK scripts)
    if (RegExp(r'[^\x00-\x7F]').hasMatch(raw)) return false;
    final lower = raw.toLowerCase();

    // Must not match any known non-English marker or South Asian connector/token
    if (RegExp(
      r'\b(tamil|tamizh|telugu|hindi|malayalam|kannada|punjabi|bengali|marathi|kollywood|tollywood|bollywood|mollywood|kpop|k-pop|jpop|j-pop|spanish|espanol|ost|anime|kuthu|qawwali|sufi|bhajan)\b',
    ).hasMatch(lower)) {
      return false;
    }

    final englishCueMatches = RegExp(
      r'\b(the|with|without|you|your|forever|someone|somebody|tonight|love|heart|miss|hold|stay|when|falling|until|broken|midnight|dreams|memories|nothing|everything|beautiful|story|arms|baby|darling|tears)\b',
    ).allMatches(lower).length;
    return englishCueMatches >= 2;
  }

  /// Detects primary vibe/mood bucket for [track] (optionally informed by [contextHint]).
  static SmartVibe detectVibe(Track track, {String? contextHint}) {
    final lower =
        '${track.title} ${track.album} ${track.artist} ${contextHint ?? ''}'
            .toLowerCase();

    const partyKw = [
      'party', 'dance', 'club', 'dj', 'remix', 'kuthu', 'dappan', 'mass',
      'banger', 'anthem', 'blast', 'fire', 'naatu', 'verithanam', 'vaathi',
      'aluma', 'rowdy', 'chilla', 'hukum', 'badass', 'disco', 'edm', 'festival',
      'dippam', 'jalabulajangu', 'arabic kuthu', 'marana', 'local', 'trap',
      'workout', 'gym', 'hype',
    ];
    const sadKw = [
      'sad', 'heartbreak', 'breakup', 'lonely', 'alone', 'tears', 'cry',
      'broken', 'farewell', 'pathos', 'sogam', 'kanneer', 'pirivu', 'bewafa',
      'judai', 'alvida', 'tadap', 'dard', 'tanha', 'tholvi', 'viraham',
      'bekhayali', 'channa mereya', 'khairiyat', 'agar tum', 'yaad', 'pain',
      'missing you',
    ];
    const devotionalKw = [
      'devotional', 'bhajan', 'mantra', 'aarti', 'sufi', 'qawwali', 'worship',
      'gospel', 'prayer', 'amman', 'murugan', 'shiva', 'krishna', 'khwaja',
      'stotram', 'spiritual',
    ];
    const hiphopKw = [
      'rap', 'hip hop', 'hip-hop', 'drill', 'cypher', 'freestyle', 'bars',
      'diss',
    ];
    const romanticKw = [
      'love', 'romance', 'romantic', 'valentine', 'crush', 'forever', 'kiss',
      'duet', 'couple', 'kadhal', 'kadhale', 'kadhalae', 'kaadhal', 'anbe',
      'uyire', 'uyirae', 'ennavale', 'vaseegara', 'munbe', 'unakkenna',
      'malare', 'pranayam', 'pranayame', 'prema', 'priyatama', 'ishq', 'pyar',
      'pyaar', 'mohabbat', 'sanam', 'aashiqui', 'kesariya', 'raataan',
      'humdard', 'tum hi', 'tera hone', 'preeti', 'preethiya', 'sohneya',
      'mahiya', 'melody', 'maruvaarthai', 'ennodu', 'venmegam', 'poongatre',
      'thendral', 'kanave', 'vizhi', 'neeyum', 'idhayame', 'nenjame',
      'parayuvaan', 'in love', 'beloved', 'sweetheart',
    ];
    const chillKw = [
      'chill', 'lofi', 'lo-fi', 'acoustic', 'unplugged', 'slowed', 'reverb',
      'sleep', 'rain', 'midnight', 'ambient', 'peaceful', 'soft', 'slow',
      'lullaby', 'piano', 'breeze', 'mazhai', 'baarishein', 'nilavu',
    ];
    const retroKw = [
      'retro', 'classic', 'evergreen', 'oldies', 'golden', '90s', '80s', '70s',
      'vintage',
    ];

    int countHits(List<String> list) {
      var n = 0;
      for (final kw in list) {
        if (lower.contains(kw)) n++;
      }
      return n;
    }

    final partyHits = countHits(partyKw);
    final sadHits = countHits(sadKw);
    final devHits = countHits(devotionalKw);
    final hhHits = countHits(hiphopKw);
    final romHits = countHits(romanticKw);
    final chillHits = countHits(chillKw);
    final retroHits = countHits(retroKw);

    if (devHits > 0 && partyHits == 0) return SmartVibe.devotional;
    if (sadHits > 0 && partyHits == 0) return SmartVibe.sad;
    if (romHits > 0 && partyHits == 0) return SmartVibe.romantic;
    if (chillHits > 0 && partyHits == 0 && hhHits == 0) return SmartVibe.chill;
    if (partyHits > 0 && romHits == 0 && sadHits == 0) return SmartVibe.party;
    if (hhHits > 0 && romHits == 0) return SmartVibe.hiphop;
    if (retroHits > 0) return SmartVibe.retro;

    final parsedYear = int.tryParse(track.year?.trim() ?? '');
    if (parsedYear != null && parsedYear > 1950 && parsedYear <= 2010 && partyHits == 0) {
      return SmartVibe.retro;
    }

    if (partyHits > romHits) return SmartVibe.energetic;
    if (romHits > partyHits) return SmartVibe.romantic;
    return SmartVibe.balanced;
  }

  /// Detects broad genre tag for search & affinity matching.
  static String detectGenre(Track track, {String? contextHint}) {
    final lower =
        '${track.title} ${track.album} ${track.artist} ${contextHint ?? ''}'
            .toLowerCase();
    if (RegExp(r'\b(lofi|lo-fi|slowed|reverb)\b').hasMatch(lower)) return 'lofi';
    if (RegExp(r'\b(acoustic|unplugged)\b').hasMatch(lower)) return 'acoustic';
    if (RegExp(r'\b(rap|hip hop|hip-hop|trap|drill)\b').hasMatch(lower)) return 'hiphop';
    if (RegExp(r'\b(edm|remix|club|dj|house|techno)\b').hasMatch(lower)) return 'electronic';
    if (RegExp(r'\b(rock|metal|grunge|punk)\b').hasMatch(lower)) return 'rock';
    if (RegExp(r'\b(indie)\b').hasMatch(lower)) return 'indie';
    if (RegExp(r'\b(sufi|qawwali|devotional|bhajan|gospel)\b').hasMatch(lower)) return 'devotional';
    if (RegExp(r'\b(r&b|rnb|soul)\b').hasMatch(lower)) return 'rnb';
    if (RegExp(r'\b(classical|carnatic|hindustani)\b').hasMatch(lower)) return 'classical';
    final vibe = detectVibe(track, contextHint: contextHint);
    if (vibe == SmartVibe.romantic) return 'romance';
    if (vibe == SmartVibe.party) return 'dance';
    if (vibe == SmartVibe.sad) return 'melancholy';
    return '';
  }

  /// Strict compatibility check preventing jarring mood jumps (e.g. party/kuthu
  /// dropped into a love song queue, or sad ballads inside a party mix).
  static bool areVibesCompatible(SmartVibe seedVibe, SmartVibe candVibe) {
    if (seedVibe == SmartVibe.balanced || candVibe == SmartVibe.balanced) {
      return true;
    }
    if (seedVibe == candVibe) return true;
    return switch (seedVibe) {
      SmartVibe.romantic => candVibe == SmartVibe.chill ||
          candVibe == SmartVibe.sad ||
          candVibe == SmartVibe.retro,
      SmartVibe.sad => candVibe == SmartVibe.romantic ||
          candVibe == SmartVibe.chill ||
          candVibe == SmartVibe.retro,
      SmartVibe.chill => candVibe == SmartVibe.romantic ||
          candVibe == SmartVibe.sad ||
          candVibe == SmartVibe.retro,
      SmartVibe.party || SmartVibe.energetic =>
        candVibe == SmartVibe.party ||
            candVibe == SmartVibe.energetic ||
            candVibe == SmartVibe.hiphop,
      SmartVibe.hiphop =>
        candVibe == SmartVibe.party || candVibe == SmartVibe.energetic,
      SmartVibe.devotional => candVibe == SmartVibe.chill,
      SmartVibe.retro => candVibe != SmartVibe.hiphop,
      SmartVibe.balanced => true,
    };
  }

  /// Estimates the energy/mood score of a track on a 0.0 (calm/slow/sad/acoustic)
  /// to 1.0 (party/high-energy/mass/kuthu) scale.
  static double estimateEnergy(Track track) {
    final lower = '${track.title} ${track.artist} ${track.album}'.toLowerCase();

    const lowKeywords = [
      'acoustic', 'unplugged', 'melody', 'love', 'romantic', 'sad', 'slow',
      'lullaby', 'piano', 'lofi', 'lo-fi', 'chill', 'heartbreak', 'rain',
      'peaceful', 'kadhalae', 'kadhale', 'kadhal', 'kaadhal', 'kanave',
      'uyire', 'uyirae', 'maruvaarthai', 'maruvarthai', 'poonkathe', 'poongatre',
      'thendral', 'neeyum', 'anbe', 'vizhi', 'thalli', 'malare', 'ennodu',
      'venmegam', 'kaatru', 'yaen', 'unakkul', 'idhayame', 'nenjame',
      'parayuvaan', 'pranayam', 'ishq', 'pyar', 'pyaar', 'mohabbat',
      'aashiqui', 'kesariya', 'raataan', 'humdard', 'khairiyat', 'channa',
      'prema', 'priyatama', 'preeti', 'ennavale', 'vaseegara', 'munbe',
    ];

    const highKeywords = [
      'remix', 'party', 'dance', 'mass', 'beat', 'club', 'bass', 'kuthu',
      'folk', 'dappan', 'energy', 'anthem', 'trap', 'rap', 'hip hop', 'hip-hop',
      'verithanam', 'vaathi', 'aluma', 'naatu', 'thalaivar', 'dhamaka',
      'rowdy', 'jalabulajangu', 'dippam', 'chilla', 'badass', 'hukum',
      'jawan', 'arabic kuthu', 'marana', 'local', 'blast', 'fire', 'banger',
      'edm', 'disco', 'workout', 'gym',
    ];

    int lowHits = 0;
    for (final kw in lowKeywords) {
      if (lower.contains(kw)) lowHits++;
    }

    int highHits = 0;
    for (final kw in highKeywords) {
      if (lower.contains(kw)) highHits++;
    }

    if (highHits > 0 && lowHits == 0) {
      return math.min(1.0, 0.70 + (highHits * 0.10));
    }
    if (lowHits > 0 && highHits == 0) {
      return math.max(0.10, 0.35 - (lowHits * 0.08));
    }

    return 0.50;
  }

  /// Soft ranking score calculation combining mood vibe, genre, era, artist affinity,
  /// album affinity, and native recommendation engine ranking.
  static double calculateScore({
    required Track candidate,
    required Track seed,
    required int originalRank,
    required double seedEnergy,
    SmartVibe? seedVibe,
    String? seedGenre,
    SmartVibe? candidateVibe,
    double? candidateEnergy,
  }) {
    final sVibe = seedVibe ?? detectVibe(seed);
    final cVibe = candidateVibe ?? detectVibe(candidate);
    final sGenre = seedGenre ?? detectGenre(seed);
    final cGenre = detectGenre(candidate);

    // 1. Mood / Vibe Match (40%) + exact vibe bucket bonus
    final candEnergy = candidateEnergy ?? estimateEnergy(candidate);
    final energyDelta = (candEnergy - seedEnergy).abs();
    final moodScore =
        (1.0 - energyDelta.clamp(0.0, 1.0)) * SmartQueueWeights.moodVibeWeight;

    double vibeBonus = 0.0;
    if (sVibe != SmartVibe.balanced) {
      if (cVibe == sVibe) {
        vibeBonus = SmartQueueWeights.vibeMatchBonus;
      } else if (areVibesCompatible(sVibe, cVibe) && cVibe != SmartVibe.balanced) {
        vibeBonus = SmartQueueWeights.vibeMatchBonus * 0.45;
      }
    }

    double genreBonus = 0.0;
    if (sGenre.isNotEmpty && cGenre == sGenre) {
      genreBonus = SmartQueueWeights.genreMatchBonus;
    }

    // 2. Artist Affinity (15%)
    double artistScore = 0.0;
    final candPrimary = candidate.artist.toLowerCase();
    final seedPrimary = seed.artist.toLowerCase();
    if (candPrimary == seedPrimary ||
        candidate.artistNames.any((a) => seed.artistNames.contains(a))) {
      artistScore = SmartQueueWeights.artistAffinityWeight;
    }

    // 3. Album / Soundtrack Affinity (10%)
    double albumScore = 0.0;
    if (candidate.album.isNotEmpty &&
        candidate.album != 'Single' &&
        candidate.album.toLowerCase() == seed.album.toLowerCase()) {
      albumScore = SmartQueueWeights.albumAffinityWeight;
    }

    // 4. Release Year / Era Proximity (small tie-breaker when years available)
    double eraBonus = 0.0;
    final sYear = int.tryParse(seed.year ?? '');
    final cYear = int.tryParse(candidate.year ?? '');
    if (sYear != null && cYear != null) {
      final diff = (sYear - cYear).abs();
      if (diff <= 5) {
        eraBonus = 6.0;
      } else if (diff <= 10) {
        eraBonus = 2.5;
      }
    }

    // 5. Recommendation Engine Base Rank (15%)
    final recRankScore = ((30 - originalRank.clamp(0, 30)) / 30.0) *
        SmartQueueWeights.recEngineRankWeight;

    // 6. Tempo / Energy Proximity (20%)
    final tempoScore = (1.0 - (energyDelta * 0.8).clamp(0.0, 1.0)) *
        SmartQueueWeights.tempoEnergyWeight;

    return moodScore +
        vibeBonus +
        genreBonus +
        artistScore +
        albumScore +
        eraBonus +
        recRankScore +
        tempoScore;
  }

  /// Detects whether a track is a background score, theme music, dialogue, teaser snippet,
  /// or short instrumental cue.
  static bool isThemeOrBgm(Track track) {
    final title = track.title.toLowerCase();
    final album = track.album.toLowerCase();

    if (track.durationSeconds > 0 && track.durationSeconds < 90) {
      return true;
    }

    const bgmKeywords = [
      'bgm', 'theme', 'original score', 'background score', 'ost',
      'soundtrack version', 'theme music', 'motion poster', 'teaser',
      'trailer', 'dialogue', 'punch dialogue', 'ringtone', 'title card',
      'interval bgm', 'climax bgm', 'entry bgm', 'intro bgm', 'outro bgm',
      'interval theme', 'climax theme', 'entry theme', 'intro theme',
      'outro theme', 'whistle theme', 'score theme', 'theme song',
      'mass theme', 'theme track', 'theme instrumental', 'bgm score',
      'theme bit', 'theme music track', 'promo cut', 'theme cut',
      'hero entry', 'hero theme', 'mass bgm', 'elevation', 'bgm version',
      'background music', 'instrumental', 'original motion picture',
      'orchestral', 'title track', 'action theme', 'villain theme',
      'kuthu bgm', 'reprise',
    ];

    for (final kw in bgmKeywords) {
      final reg = RegExp(
        r'(^|[^\w])' + RegExp.escape(kw) + r'([^\w]|$)',
        caseSensitive: false,
      );
      if (reg.hasMatch(title) || reg.hasMatch(album)) {
        return true;
      }
    }
    return false;
  }

  /// Checks if a track contains script characters, tags, artists, or Romanized
  /// indicators belonging to languages other than [expectedLang].
  static bool _hasOtherLanguageIndicators(Track track, String expectedLang) {
    final raw = '${track.title} ${track.artist} ${track.album}'.toLowerCase();

    for (final rune in raw.runes) {
      if (expectedLang != 'tamil' && rune >= 0x0B80 && rune <= 0x0BFF) return true;
      if (expectedLang != 'telugu' && rune >= 0x0C00 && rune <= 0x0C7F) return true;
      if (expectedLang != 'hindi' && rune >= 0x0900 && rune <= 0x097F) return true;
      if (expectedLang != 'malayalam' && rune >= 0x0D00 && rune <= 0x0D7F) return true;
      if (expectedLang != 'kannada' && rune >= 0x0C80 && rune <= 0x0CF2) return true;
      if (expectedLang != 'punjabi' && rune >= 0x0A00 && rune <= 0x0A7F) return true;
      if (expectedLang != 'bengali' && rune >= 0x0980 && rune <= 0x09FF) return true;
      if (expectedLang != 'korean' && rune >= 0xAC00 && rune <= 0xD7AF) return true;
      if (expectedLang != 'japanese' && rune >= 0x3040 && rune <= 0x30FF) return true;
      if (expectedLang != 'arabic' && rune >= 0x0600 && rune <= 0x06FF) return true;
    }

    const allLangs = [
      'tamil', 'telugu', 'hindi', 'malayalam', 'kannada', 'punjabi',
      'bengali', 'marathi', 'english', 'korean', 'japanese', 'spanish', 'arabic',
    ];
    for (final l in allLangs) {
      if (l != expectedLang) {
        final reg = RegExp(
          r'[\(\[]\s*' +
              RegExp.escape(l) +
              r'\s*[\)\]]|\bfrom\s+"?[^"]+"?\s+-\s+' +
              RegExp.escape(l) +
              r'\b|\b' +
              RegExp.escape(l) +
              r'\s+(version|dub|song|hits)\b',
          caseSensitive: false,
        );
        if (reg.hasMatch(raw)) return true;
      }
    }

    final tracked = Track.detectLanguage(track.title, track.artist, track.album);
    if (tracked != null && tracked.isNotEmpty && tracked != expectedLang) {
      return true;
    }

    return false;
  }

  static bool hasOtherLanguageIndicators(Track track, String expectedLang) =>
      _hasOtherLanguageIndicators(track, expectedLang);

  /// Returns true if [track] explicitly carries script runes or tags of a language
  /// that is NOT in [allowedLangs].
  static bool hasConflictingLanguageForAllowed(
    Track track,
    Set<String> allowedLangs,
  ) {
    if (allowedLangs.isEmpty) return false;
    final raw = '${track.title} ${track.artist} ${track.album}'.toLowerCase();

    for (final rune in raw.runes) {
      if (!allowedLangs.contains('tamil') && rune >= 0x0B80 && rune <= 0x0BFF) return true;
      if (!allowedLangs.contains('telugu') && rune >= 0x0C00 && rune <= 0x0C7F) return true;
      if (!allowedLangs.contains('hindi') && rune >= 0x0900 && rune <= 0x097F) return true;
      if (!allowedLangs.contains('malayalam') && rune >= 0x0D00 && rune <= 0x0D7F) return true;
      if (!allowedLangs.contains('kannada') && rune >= 0x0C80 && rune <= 0x0CF2) return true;
      if (!allowedLangs.contains('punjabi') && rune >= 0x0A00 && rune <= 0x0A7F) return true;
      if (!allowedLangs.contains('bengali') && rune >= 0x0980 && rune <= 0x09FF) return true;
      if (!allowedLangs.contains('korean') && rune >= 0xAC00 && rune <= 0xD7AF) return true;
      if (!allowedLangs.contains('japanese') && rune >= 0x3040 && rune <= 0x30FF) return true;
      if (!allowedLangs.contains('arabic') && rune >= 0x0600 && rune <= 0x06FF) return true;
    }

    const allLangs = [
      'tamil', 'telugu', 'hindi', 'malayalam', 'kannada', 'punjabi',
      'bengali', 'marathi', 'english', 'korean', 'japanese', 'spanish', 'arabic',
    ];
    for (final l in allLangs) {
      if (!allowedLangs.contains(l)) {
        final reg = RegExp(
          r'[\(\[]\s*' +
              RegExp.escape(l) +
              r'\s*[\)\]]|\bfrom\s+"?[^"]+"?\s+-\s+' +
              RegExp.escape(l) +
              r'\b|\b' +
              RegExp.escape(l) +
              r'\s+(version|dub|song|hits)\b',
          caseSensitive: false,
        );
        if (reg.hasMatch(raw)) return true;
      }
    }

    final tracked = Track.detectLanguage(track.title, track.artist, track.album);
    if (tracked != null &&
        tracked.isNotEmpty &&
        !allowedLangs.contains(tracked.toLowerCase().trim())) {
      return true;
    }

    return false;
  }

  static bool _sharesArtist(Track a, Track b) {
    final aNames = a.artistNames.map((s) => s.toLowerCase().trim()).toSet();
    final bNames = b.artistNames.map((s) => s.toLowerCase().trim()).toSet();
    if (aNames.any((n) => n.isNotEmpty && bNames.contains(n))) return true;
    final aLead = a.artist.split(',').first.trim().toLowerCase();
    final bLead = b.artist.split(',').first.trim().toLowerCase();
    return aLead.length >= 3 &&
        (b.artist.toLowerCase().contains(aLead) ||
            a.artist.toLowerCase().contains(bLead));
  }

  /// Filters candidates using hard rules and sorts them using soft ranking.
  /// Strict filters guarantee audio/video parity, language consistency, vibe match,
  /// and theme/BGM exclusion.
  static List<Track> filterAndRank({
    required List<Track> candidates,
    required Track seed,
    required Set<String> existingIds,
    required Set<String> existingSignatures,
    int count = SmartQueueWeights.targetQueueSize,
    bool Function(Track)? isSuppressed,
    bool randomize = false,
    String? contextHint,
    math.Random? random,
    String? targetLanguage,
    Set<String>? allowedLanguages,
    SmartVibe? overrideSeedVibe,
    double? overrideSeedEnergy,
  }) {
    final detectedSeedLang = detectLanguage(seed).toLowerCase().trim();
    final seedLanguage = (targetLanguage != null && targetLanguage.trim().isNotEmpty)
        ? targetLanguage.toLowerCase().trim()
        : detectedSeedLang;
    final allowedLower = allowedLanguages
        ?.map((l) => l.toLowerCase().trim())
        .where((l) => l.isNotEmpty)
        .toSet();
    final seedEnergy = overrideSeedEnergy ?? estimateEnergy(seed);
    final seedVibe = overrideSeedVibe ?? detectVibe(seed, contextHint: contextHint);
    final seedGenre = detectGenre(seed, contextHint: contextHint);
    final seedIsTheme = isThemeOrBgm(seed);
    final seedIsVideo = isVideoTrack(seed);
    final suppressedCheck = isSuppressed ?? SuggestLessService.instance.isSuppressed;
    final rng = randomize ? (random ?? math.Random()) : null;

    // --- Hard Filter 0 & 1: Audio/Video parity, Deduplication, Suggest Less & Theme Exclusion ---
    final deduped = <Track>[];
    final seenIds = Set<String>.from(existingIds);
    final seenSignatures = Set<String>.from(existingSignatures);

    for (int i = 0; i < candidates.length; i++) {
      final t = candidates[i];
      if (suppressedCheck(t)) continue;

      // Strict Audio vs Video separation: audio queues NEVER get videos and vice versa!
      if (isVideoTrack(t) != seedIsVideo) continue;

      final cleanId = t.id.replaceFirst('yt-', '').trim();
      final sig = normalizeSignature(t.title, t.artist);

      if (seenIds.contains(t.id) || (cleanId.isNotEmpty && seenIds.contains(cleanId))) {
        continue;
      }
      if (sig.isNotEmpty && seenSignatures.contains(sig)) continue;

      // Filter Themes/BGMs: Do NOT merge short themes / BGMs into regular lengthy song queues
      if (!seedIsTheme && isThemeOrBgm(t)) continue;

      // Filter out overly short tracks if the seed is a full song (>= 120s)
      if (!seedIsTheme &&
          seed.durationSeconds >= 120 &&
          t.durationSeconds > 0 &&
          t.durationSeconds < 90) {
        continue;
      }

      seenIds.add(t.id);
      if (cleanId.isNotEmpty) seenIds.add(cleanId);
      if (sig.isNotEmpty) seenSignatures.add(sig);
      deduped.add(t);
    }

    if (deduped.isEmpty) return const [];

    // --- Hard Filter 2: Same Language Filter (STRICT: NEVER switch language!) ---
    List<Track> languageFiltered = deduped;
    if (seedLanguage.isNotEmpty || (allowedLower != null && allowedLower.isNotEmpty)) {
      final verifiedSameLang = <Track>[];
      final sameArtistUnknown = <Track>[];
      final unverifiedNeutral = <Track>[];

      for (final t in deduped) {
        final tLang = detectLanguage(t).toLowerCase().trim();
        if (seedLanguage.isNotEmpty) {
          if (tLang.isNotEmpty) {
            if (tLang == seedLanguage && !_hasOtherLanguageIndicators(t, seedLanguage)) {
              verifiedSameLang.add(t);
            }
            continue; // Known different language is ALWAYS rejected
          }
          if (_hasOtherLanguageIndicators(t, seedLanguage)) continue;
        }
        if (allowedLower != null && allowedLower.isNotEmpty) {
          if (tLang.isNotEmpty) {
            if (allowedLower.contains(tLang) &&
                !hasConflictingLanguageForAllowed(t, allowedLower)) {
              verifiedSameLang.add(t);
            }
            continue;
          }
          if (hasConflictingLanguageForAllowed(t, allowedLower)) continue;
        }
        if (_sharesArtist(seed, t)) {
          sameArtistUnknown.add(t);
        } else {
          unverifiedNeutral.add(t);
        }
      }

      if (verifiedSameLang.isNotEmpty || sameArtistUnknown.isNotEmpty) {
        // Strictly keep ONLY verified same-language tracks (plus same-artist non-conflicting fallback if scarce)
        languageFiltered = verifiedSameLang.length >= math.min(count, 4)
            ? verifiedSameLang
            : [...verifiedSameLang, ...sameArtistUnknown];
      } else {
        languageFiltered = unverifiedNeutral;
      }
    }

    if (languageFiltered.isEmpty) return const [];

    // --- Hard Filter 3: Vibe & Energy Consistency ---
    // 3a. Reject explicitly conflicting vibes (e.g. party/kuthu in romantic or vice versa)
    final vibes = <Track, SmartVibe>{};
    final energies = <Track, double>{};
    SmartVibe vibeFor(Track track) => vibes.putIfAbsent(track, () => detectVibe(track));
    double energyFor(Track track) => energies.putIfAbsent(track, () => estimateEnergy(track));

    final isCalmSeed =
        seedVibe == SmartVibe.romantic ||
        seedVibe == SmartVibe.sad ||
        seedVibe == SmartVibe.chill ||
        seedVibe == SmartVibe.devotional ||
        seedEnergy <= 0.48;
    final maxEnergyDelta = isCalmSeed ? 0.28 : 0.40;

    final compatibleVibePool = languageFiltered.where((t) {
      final cVibe = vibeFor(t);
      if (isCalmSeed &&
          (cVibe == SmartVibe.party || cVibe == SmartVibe.energetic)) {
        return false;
      }
      if (!areVibesCompatible(seedVibe, cVibe)) return false;
      final candEnergy = energyFor(t);
      return (candEnergy - seedEnergy).abs() <= maxEnergyDelta;
    }).toList();

    List<Track> poolToRank;
    if (compatibleVibePool.isNotEmpty) {
      if (seedVibe != SmartVibe.balanced) {
        final exactVibePool = compatibleVibePool
            .where((t) => vibeFor(t) == seedVibe)
            .toList();
        poolToRank = exactVibePool.length >= math.min(count, 4)
            ? exactVibePool
            : compatibleVibePool;
      } else {
        poolToRank = compatibleVibePool;
      }
    } else {
      // Soft fallback inside the SAME language (still respects audio/video parity!)
      final looseEnergy = languageFiltered
          .where((t) => (energyFor(t) - seedEnergy).abs() <= 0.45)
          .toList();
      poolToRank = looseEnergy.isNotEmpty ? looseEnergy : languageFiltered;
    }

    // --- Soft Ranking: Score Candidates (with optional freshness randomization) ---
    final scored = <(Track track, double score, int rank)>[];
    for (int i = 0; i < poolToRank.length; i++) {
      final t = poolToRank[i];
      var score = calculateScore(
        candidate: t,
        seed: seed,
        originalRank: i,
        seedEnergy: seedEnergy,
        seedVibe: seedVibe,
        seedGenre: seedGenre,
        candidateVibe: vibeFor(t),
        candidateEnergy: energyFor(t),
      );
      if (rng != null) {
        // Freshness jitter keeps every Start Radio Mix / refresh lively within the matching pool
        score += rng.nextDouble() * 14.0;
      }
      scored.add((t, score, i));
    }

    scored.sort((a, b) {
      final scoreOrder = b.$2.compareTo(a.$2);
      return scoreOrder == 0 ? a.$3.compareTo(b.$3) : scoreOrder;
    });

    // --- Artist Variety Capping (Max 2 consecutive & avoid single-artist monopoly when varied artists exist) ---
    final rankedTracks = <Track>[];
    final pool = scored.map((e) => e.$1).toList();
    final artistCounts = <String, int>{};

    while (pool.isNotEmpty && rankedTracks.length < count) {
      int pickIndex = 0;

      String? blockedConsecutive;
      if (rankedTracks.length >= SmartQueueWeights.maxConsecutiveArtist) {
        final last1 = rankedTracks[rankedTracks.length - 1].artist.toLowerCase();
        final last2 = rankedTracks[rankedTracks.length - 2].artist.toLowerCase();
        if (last1 == last2) blockedConsecutive = last1;
      }

      if (blockedConsecutive != null) {
        final altIdx = pool.indexWhere(
          (t) => t.artist.toLowerCase() != blockedConsecutive,
        );
        if (altIdx >= 0) pickIndex = altIdx;
      } else if (rng != null && count >= 6) {
        // In Radio Mix mode, avoid picking >3 tracks from one artist if others remain
        final lead = pool[0].artist.split(',').first.trim().toLowerCase();
        if ((artistCounts[lead] ?? 0) >= 3) {
          final diverseIdx = pool.indexWhere((t) {
            final a = t.artist.split(',').first.trim().toLowerCase();
            return (artistCounts[a] ?? 0) < 3;
          });
          if (diverseIdx >= 0) pickIndex = diverseIdx;
        }
      }

      final chosen = pool.removeAt(pickIndex);
      final chosenLead = chosen.artist.split(',').first.trim().toLowerCase();
      artistCounts[chosenLead] = (artistCounts[chosenLead] ?? 0) + 1;
      rankedTracks.add(chosen);
    }

    // --- Gradual Energy Progression ---
    if (rankedTracks.length >= 4 && !randomize) {
      _smoothEnergyTransitions(rankedTracks, seedEnergy, energyFor);
    }

    return rankedTracks;
  }

  /// Rearranges candidates so the transition in energy between consecutive tracks
  /// changes gradually rather than making jarring leaps.
  static void _smoothEnergyTransitions(
    List<Track> tracks, double initialEnergy, double Function(Track) energyFor,
  ) {
    double current = initialEnergy;
    for (int i = 0; i < tracks.length - 1; i++) {
      int bestIdx = i;
      double minDelta = double.infinity;

      for (int j = i; j < tracks.length; j++) {
        final delta = (energyFor(tracks[j]) - current).abs();
        if (delta < minDelta) {
          minDelta = delta;
          bestIdx = j;
        }
      }

      if (bestIdx != i) {
        final temp = tracks[i];
        tracks[i] = tracks[bestIdx];
        tracks[bestIdx] = temp;
      }
      current = energyFor(tracks[i]);
    }
  }

  static String _vibeSearchQuery(SmartVibe vibe, String language) {
    switch (vibe) {
      case SmartVibe.romantic:
        return 'romantic love melody';
      case SmartVibe.sad:
        return 'sad heartbreak melody';
      case SmartVibe.party:
      case SmartVibe.energetic:
        return (language == 'tamil' || language == 'telugu')
            ? 'party kuthu dance hits'
            : 'party dance hits';
      case SmartVibe.chill:
        return 'chill acoustic lofi';
      case SmartVibe.hiphop:
        return 'hip hop rap';
      case SmartVibe.devotional:
        return 'devotional spiritual';
      case SmartVibe.retro:
        return 'evergreen retro classic hits';
      case SmartVibe.balanced:
        return 'hit';
    }
  }

  /// High-level fetch and rank provider for QueueState & Start Radio Mix.
  static Future<List<Track>> fetchAndRank({
    required Track seed,
    required Set<String> existingIds,
    required Set<String> existingSignatures,
    int count = SmartQueueWeights.targetQueueSize,
    bool randomize = true,
    String? contextHint,
    math.Random? random,
  }) async {
    try {
      var seedLanguage = detectLanguage(seed).toLowerCase().trim();
      final tasteProfile = RecommendationEngine.instance.buildTasteProfile();
      final allowedUserLanguages = tasteProfile.recommendedLanguages
          .map((l) => l.toLowerCase().trim())
          .where((l) => l.isNotEmpty)
          .toSet();
      final cleanArtist = seed.artist.split(',').first.trim();

      if (seedLanguage.isEmpty && allowedUserLanguages.isNotEmpty) {
        final lowerArtist = cleanArtist.toLowerCase();
        for (final lang in tasteProfile.recommendedLanguages) {
          final curated = UserPreferencesService.curatedArtistsForLanguages([lang]);
          if (curated.any((a) => a.toLowerCase() == lowerArtist || lowerArtist.contains(a.toLowerCase()))) {
            seedLanguage = lang.toLowerCase().trim();
            break;
          }
        }
        if (seedLanguage.isEmpty && tasteProfile.primaryLanguage.trim().isNotEmpty) {
          seedLanguage = tasteProfile.primaryLanguage.toLowerCase().trim();
        }
      }

      final seedEnergy = estimateEnergy(seed);
      final seedVibe = detectVibe(seed, contextHint: contextHint);
      final seedGenre = detectGenre(seed, contextHint: contextHint);
      final seedIsVideo = isVideoTrack(seed);
      final cleanId = seed.id.replaceFirst('yt-', '').trim();
      final cleanTitle = MediaNormalizer.cleanTitle(seed.title);
      final rng = randomize ? (random ?? math.Random()) : null;

      bool isLangSafe(Track t) {
        final tLang = detectLanguage(t).toLowerCase().trim();
        if (seedLanguage.isNotEmpty) {
          if (tLang.isNotEmpty && tLang != seedLanguage) return false;
          if (_hasOtherLanguageIndicators(t, seedLanguage)) return false;
        }
        if (allowedUserLanguages.isNotEmpty) {
          if (tLang.isNotEmpty && !allowedUserLanguages.contains(tLang)) return false;
          if (hasConflictingLanguageForAllowed(t, allowedUserLanguages)) return false;
        }
        return true;
      }

      final hasValidYtId =
          cleanId.length == 11 && !cleanId.contains(' ') && !cleanId.startsWith('trk_');

      final List<Track> candidates = [];
      final List<String> similarArtistNames = [];

      // 0. Fetch Seed Artist Page + Similar Same-Language Artists' Top Songs in parallel
      final artistPageFuture = cleanArtist.isNotEmpty
          ? ArtistService.instance
                .getArtist(cleanArtist)
                .timeout(const Duration(milliseconds: 3500), onTimeout: () => null)
                .catchError((_) => null)
          : Future<ArtistProfile?>.value(null);

      final nextQueueFuture = hasValidYtId
          ? InnerTubeService.instance
                .getNextQueue(cleanId)
                .timeout(const Duration(milliseconds: 3500), onTimeout: () => <Track>[])
                .catchError((_) => <Track>[])
          : Future<List<Track>>.value(<Track>[]);

      final watchRelatedFuture = hasValidYtId
          ? InnerTubeService.instance
                .getWatchNextRelated(cleanId)
                .timeout(const Duration(milliseconds: 3500), onTimeout: () => <Track>[])
                .catchError((_) => <Track>[])
          : Future<List<Track>>.value(<Track>[]);

      final relatedFuture = cleanArtist.isNotEmpty
          ? InnerTubeService.instance
                .fetchRelated(
                  seed,
                  targetLanguage: seedLanguage.isNotEmpty ? seedLanguage : null,
                )
                .timeout(const Duration(milliseconds: 3500), onTimeout: () => <Track>[])
                .catchError((_) => <Track>[])
          : Future<List<Track>>.value(<Track>[]);

      final tidalRecsFuture = !seedIsVideo && seed.title.trim().isNotEmpty
          ? TidalService.instance
                .fetchRecommendations(seed, limit: 12)
                .timeout(const Duration(milliseconds: 2500), onTimeout: () => <Track>[])
                .catchError((_) => <Track>[])
          : Future<List<Track>>.value(<Track>[]);

      final wave0 = await Future.wait([
        artistPageFuture,
        nextQueueFuture,
        watchRelatedFuture,
        relatedFuture,
        tidalRecsFuture,
      ]);
      final seedArtistProfile = wave0[0] as ArtistProfile?;
      final nextQueue = wave0[1] as List<Track>;
      final watchRelated = wave0[2] as List<Track>;
      final related = wave0[3] as List<Track>;
      final tidalRecs = wave0[4] as List<Track>;

      // Prioritize YT Music's own song-matched queue & Related tab first,
      // then blend in TIDAL similarTracks / radio recommendations.
      for (final t in [...nextQueue, ...watchRelated, ...related, ...tidalRecs]) {
        if (isVideoTrack(t) == seedIsVideo && isLangSafe(t)) {
          candidates.add(t);
        }
      }

      // Infer effective vibe/energy from YT Music's own song-matched tracks when seed title lacks mood keywords
      var effectiveSeedVibe = seedVibe;
      var effectiveSeedEnergy = seedEnergy;
      final ytSample = [...nextQueue, ...watchRelated]
          .where((t) => isVideoTrack(t) == seedIsVideo && !isThemeOrBgm(t))
          .take(6)
          .toList();
      if (seedVibe == SmartVibe.balanced && ytSample.length >= 2) {
        final vibeCounts = <SmartVibe, int>{};
        final sampleEnergies = <double>[];
        for (final t in ytSample) {
          final v = detectVibe(t);
          if (v != SmartVibe.balanced) {
            vibeCounts[v] = (vibeCounts[v] ?? 0) + 1;
          }
          sampleEnergies.add(estimateEnergy(t));
        }
        if (vibeCounts.isNotEmpty) {
          final topVibe = vibeCounts.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          if (topVibe.first.value >= 2) {
            effectiveSeedVibe = topVibe.first.key;
          }
        }
        sampleEnergies.sort();
        effectiveSeedEnergy = sampleEnergies[sampleEnergies.length ~/ 2];
      }

      final seedIsTheme = isThemeOrBgm(seed);
      if (seedArtistProfile != null) {
        final artistPool = seedIsVideo
            ? seedArtistProfile.musicVideos
            : seedArtistProfile.topSongs;
        for (final t in artistPool) {
          if (isVideoTrack(t) != seedIsVideo || !isLangSafe(t)) continue;
          if (!seedIsTheme && isThemeOrBgm(t)) continue;
          if (!areVibesCompatible(effectiveSeedVibe, detectVibe(t))) continue;
          final tLang = detectLanguage(t).toLowerCase().trim();
          if (seedLanguage.isEmpty ||
              tLang == seedLanguage ||
              candidates.length < count) {
            candidates.add(t);
          }
        }

        // Pick up to 3 similar artists from the same artist page and fetch their songs
        final relArtists = seedArtistProfile.relatedArtists
            .where((ra) {
              if (ra.name.trim().isEmpty) return false;
              if (seedLanguage.isNotEmpty) {
                final dummy = Track(
                  id: '',
                  title: ra.name,
                  artist: ra.name,
                  album: '',
                  coverUrl: '',
                  durationSeconds: 0,
                );
                if (_hasOtherLanguageIndicators(dummy, seedLanguage)) return false;
              }
              return true;
            })
            .take(3)
            .toList();

        if (relArtists.isNotEmpty) {
          similarArtistNames.addAll(relArtists.map((e) => e.name));
          final simProfiles = await Future.wait(
            relArtists.map(
              (ra) => ArtistService.instance
                  .getArtist(ra.name, browseId: ra.browseId)
                  .timeout(const Duration(milliseconds: 3000), onTimeout: () => null)
                  .catchError((_) => null),
            ),
          );
          for (final sp in simProfiles) {
            if (sp == null) continue;
            final pool = seedIsVideo ? sp.musicVideos : sp.topSongs;
            for (final t in pool) {
              if (isVideoTrack(t) != seedIsVideo || !isLangSafe(t)) continue;
              if (!seedIsTheme && isThemeOrBgm(t)) continue;
              if (!areVibesCompatible(effectiveSeedVibe, detectVibe(t))) continue;
              final tLang = detectLanguage(t).toLowerCase().trim();
              if (seedLanguage.isEmpty ||
                  tLang == seedLanguage ||
                  candidates.length < count) {
                candidates.add(t);
              }
            }
          }
        }
      }

      // 2. Targeted language + vibe + genre + similar-artist searches
      final vibePhrase = _vibeSearchQuery(seedVibe, seedLanguage);
      final mediaWord = seedIsVideo ? 'music video' : 'songs';
      final genreToken = seedGenre.isNotEmpty && !vibePhrase.contains(seedGenre)
          ? ' $seedGenre'
          : '';
      final eraToken = (seed.year != null &&
              int.tryParse(seed.year!) != null &&
              int.parse(seed.year!) <= 2015)
          ? '${seed.year!.substring(0, 3)}0s '
          : '';

      final searchQueries = <String>[
        if (seedLanguage.isNotEmpty)
          '$seedLanguage $eraToken$vibePhrase$genreToken $mediaWord'.trim(),
        if (cleanArtist.isNotEmpty)
          '$cleanArtist ${seedLanguage.isNotEmpty ? "$seedLanguage " : ""}$vibePhrase $mediaWord'
              .trim(),
        for (final simName in similarArtistNames.take(2))
          '$simName ${seedLanguage.isNotEmpty ? "$seedLanguage " : ""}$vibePhrase$genreToken $mediaWord'
              .trim(),
        if (seedVibe == SmartVibe.romantic && seedLanguage.isNotEmpty)
          '$seedLanguage love duet melody $mediaWord',
        if (cleanTitle.isNotEmpty)
          '$cleanTitle ${seedLanguage.isNotEmpty ? "$seedLanguage " : ""}$vibePhrase $mediaWord'
              .trim(),
      ];

      if (rng != null && searchQueries.length > 1) {
        searchQueries.shuffle(rng);
      }

      for (final q in searchQueries.take(3)) {
        try {
          final hits = seedIsVideo
              ? await InnerTubeService.instance.searchVideos(q)
              : await InnerTubeService.instance.search(q);
          for (final h in hits) {
            if (isVideoTrack(h) != seedIsVideo || !isLangSafe(h)) continue;
            candidates.add(h);
          }
        } catch (_) {}
      }

      // 3. Fallback search via ApiService if audio candidates still sparse
      if (!seedIsVideo && candidates.length < 20 && cleanTitle.isNotEmpty) {
        try {
          final query = seedLanguage.isNotEmpty
              ? '$cleanTitle $seedLanguage $vibePhrase songs'
              : '$cleanTitle $vibePhrase radio mix';
          final apiHits = await ApiService.search(query);
          for (final h in apiHits) {
            if (!isVideoTrack(h) && isLangSafe(h)) candidates.add(h);
          }
        } catch (_) {}
      }

      // 4. Local catalog pool (strictly offline fallback only when InnerTube yielded nothing)
      if (candidates.isEmpty) {
        final catalogMatches = CatalogDataSource.allTracks.where((t) {
          if (isVideoTrack(t) != seedIsVideo || !isLangSafe(t)) return false;
          if (seedLanguage.isNotEmpty) {
            return detectLanguage(t).toLowerCase().trim() == seedLanguage;
          }
          return true;
        }).toList();
        if (catalogMatches.isNotEmpty) {
          if (rng != null) catalogMatches.shuffle(rng);
          candidates.addAll(catalogMatches);
        }
      }

      final ranked = filterAndRank(
        candidates: candidates,
        seed: seed,
        existingIds: existingIds,
        existingSignatures: existingSignatures,
        count: count,
        randomize: randomize,
        contextHint: contextHint,
        random: rng,
        targetLanguage: seedLanguage.isNotEmpty ? seedLanguage : null,
        allowedLanguages: allowedUserLanguages.isNotEmpty ? allowedUserLanguages : null,
        overrideSeedVibe: effectiveSeedVibe,
        overrideSeedEnergy: effectiveSeedEnergy,
      );

      if (ranked.isNotEmpty) return ranked;

      // Safety net: still strictly preserves audio/video parity, language, & vibe
      final fallback = candidates.where((t) {
        if (SuggestLessService.instance.isSuppressed(t)) return false;
        if (isVideoTrack(t) != seedIsVideo) return false;
        if (t.id == seed.id || existingIds.contains(t.id)) return false;
        if (!isThemeOrBgm(seed) && isThemeOrBgm(t)) return false;
        if (seedLanguage.isNotEmpty) {
          final tLang = detectLanguage(t).toLowerCase().trim();
          if (tLang.isNotEmpty && tLang != seedLanguage) return false;
          if (tLang.isEmpty && _hasOtherLanguageIndicators(t, seedLanguage)) {
            return false;
          }
        }
        if (!areVibesCompatible(seedVibe, detectVibe(t))) return false;
        return (estimateEnergy(t) - seedEnergy).abs() <= 0.45;
      }).toList();
      if (rng != null) fallback.shuffle(rng);
      return fallback.take(count).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SmartQueueEngine] Error fetching candidates: $e');
      }
      return const [];
    }
  }
}
