part of 'lyrics_service.dart';

/// Keeps timing, text and provider-supplied translations together while ranking.
@visibleForTesting
class LyricsResolution {
  static String _key(Object? value) =>
      value
          ?.toString()
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
          .trim() ??
      '';

  static String _text(Object? value) {
    final text = value is Map ? value['text'] : value;
    return text is String ? text.trim() : '';
  }

  static int? _start(Map line) {
    final value = line['timeMs'] ?? line['startMs'];
    return value is num && value.isFinite && value >= 0 ? value.toInt() : null;
  }

  static bool _backing(Map line) =>
      line['isBacking'] == true ||
      line['backing'] == true ||
      line['isBackground'] == true;

  static String _translation(Map? line) {
    final translation = _text(line?['translation']);
    return _key(translation) == _key(line?['text']) ? '' : translation;
  }

  static bool _wordTimed(LyricsResult result) => result.lines.any((line) {
    final words = line['words'];
    return words is List &&
        words.any((word) {
          if (word is! Map || _text(word['text'] ?? word['word']).isEmpty)
            return false;
          final start = _start(word);
          final end = word['endMs'];
          return start != null && end is num && end > start;
        });
  });

  static int _translated(LyricsResult result) => result.lines
      .where(
        (line) =>
            !_backing(line) &&
            _start(line) != null &&
            _translation(line).isNotEmpty,
      )
      .length;

  static int tier(LyricsResult result) {
    if (!result.synced) return 0;
    return (_translated(result) > 0 ? 3 : 1) + (_wordTimed(result) ? 1 : 0);
  }

  static LyricsResult? best(
    List<LyricsResult> results, {
    String language = '',
    String preferredProvider = 'auto',
  }) {
    LyricsResult? best;
    var score = -1;
    for (final result in results) {
      if (result.isEmpty) continue;
      final enriched = result.synced ? _enrich(result, results) : result;
      final text = enriched.lines.map((line) => _text(line['text'])).join('\n');
      final affinity = language.isEmpty
          ? 0
          : LyricsService.scoreLyricsLanguageMatch(
              text,
              language,
            ).clamp(-60, 60).toInt();
      final source = enriched.source;
      final quality = source.startsWith('youlyplus')
          ? 5
          : source.startsWith('lrc_red')
          ? 4
          : source.startsWith('lrclib')
          ? 3
          : source.startsWith('simpmusic')
          ? 2
          : source.startsWith('youtube_subtitle')
          ? 0
          : 1;
      final translated = _translated(enriched);
      final matchesPreferred = preferredProvider != 'auto' &&
          (preferredProvider == 'youtube'
              ? (source.startsWith('youtube') && !source.startsWith('youtube_subtitle'))
              : source.startsWith(preferredProvider));
      final candidateScore =
          (matchesPreferred ? 50000 : 0) +
          tier(enriched) * 10000 +
          (affinity + 60) * 50 +
          math.min(translated, 100) * 10 +
          quality;
      if (candidateScore > score) {
        score = candidateScore;
        best = enriched;
      }
    }
    return best;
  }

  static final RegExp _creditLineRe = RegExp(
    r'^(?:'
    r'written\s+by|writer[s]?|lyrics(?:\s+by)?|lyricist[s]?|'
    r'composed\s+by|composer[s]?|music(?:\s+by|\s+director|\s+producer|\s+arranged|\s+label)?|'
    r'produced\s+by|producer[s]?|arranged\s+by|arranger|'
    r'mixed(?:\s+&\s+mastered|\s+and\s+mastered)?(?:\s+by)?|mastered(?:\s+by)?|recorded(?:\s+by)?|'
    r'sung\s+by|singer[s]?|additional\s+vocals?|backing\s+vocals?|vocals?(?:\s+by)?|performed\s+by|artist[s]?|'
    r'guitar[s]?|bass|drums?|percussion|keys?|synth[s]?|flute|violin|trumpet|brass|saxophone|backing\s+track|'
    r'song(?:\s+name|\s+title)?|album|movie|film|label|starring|cast|banner|director|directed\s+by|'
    r'synced\s+by|lrc\s+by|timed\s+by|credit[s]?|source|subtitles?\s+by|'
    r'original\s+song|courtesy\s+of|copyright|©|℗'
    r')\s*[:\-–—]\s*(.+)$',
    caseSensitive: false,
  );

  static final RegExp _inlineCreditByRe = RegExp(
    r'^(?:written|composed|lyrics|music|produced|arranged|mixed|mastered|recorded|sung|performed|directed|synced|lrc|timed|subtitles?)\s+(?:and\s+(?:composed|arranged|produced|mastered|mixed)\s+)?by\s+(.+)$',
    caseSensitive: false,
  );

  /// Separates embedded artist/credits/metadata lines from actual lyric lines
  /// across ALL providers (LRCLIB, lrc.red, YouLyPlus, SimpMusic, YouTube, backend)
  /// so they render in the dedicated credits footer instead of as karaoke lines.
  static ({List<Map<String, dynamic>> lines, List<String> credits})
      cleanLinesAndCredits(
    List<Map<String, dynamic>> rawLines, {
    List<String> existingCredits = const [],
    String? title,
    String? artist,
  }) {
    if (rawLines.isEmpty) {
      return (lines: rawLines, credits: existingCredits);
    }
    final cleanedLines = <Map<String, dynamic>>[];
    final credits = <String>[...existingCredits];
    final seenCredits = <String>{
      for (final c in existingCredits) c.trim().toLowerCase(),
    };

    void addCredit(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final key = trimmed.toLowerCase();
      if (seenCredits.add(key)) {
        credits.add(trimmed);
      }
    }

    final normTitle = _key(title);
    final normArtist = _key(artist);

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i];
      final text = _text(line['text']);
      if (text.isEmpty) {
        cleanedLines.add(line);
        continue;
      }

      // Only inspect header/footer edges aggressively, or explicit credit labels anywhere
      final isEdge = i < 4 || i >= rawLines.length - 4;
      final mLabel = _creditLineRe.firstMatch(text);
      if (mLabel != null && (isEdge || mLabel.group(1)!.trim().length <= 90)) {
        addCredit(text);
        continue;
      }

      final mBy = _inlineCreditByRe.firstMatch(text);
      if (mBy != null && isEdge) {
        addCredit(text);
        continue;
      }

      // Drop pure "Artist - Title" / "Title - Artist" header lines at the very top
      if (i < 2 && (normTitle.isNotEmpty || normArtist.isNotEmpty)) {
        final normLine = _key(text);
        if (normLine.isNotEmpty &&
            ((normTitle.isNotEmpty && normLine == normTitle) ||
                (normArtist.isNotEmpty && normLine == normArtist) ||
                (normTitle.isNotEmpty &&
                    normArtist.isNotEmpty &&
                    (normLine == '$normArtist $normTitle' ||
                        normLine == '$normTitle $normArtist')))) {
          continue;
        }
      }

      cleanedLines.add(line);
    }

    // Never wipe out all lines if a song happens to be misclassified completely
    if (cleanedLines.isEmpty) {
      return (lines: rawLines, credits: existingCredits);
    }
    return (lines: cleanedLines, credits: credits);
  }

  static LyricsResult _enrich(
    LyricsResult result,
    List<LyricsResult> alternatives,
  ) {
    List<Map<String, dynamic>>? merged;
    final primary = result.lines;
    for (final donor in alternatives) {
      if (identical(donor, result) ||
          !donor.lines.any((line) => _translation(line).isNotEmpty))
        continue;
      final sameTextOrder =
          donor.lines.length == primary.length &&
          List.generate(primary.length, (i) => i).every(
            (i) =>
                _key(primary[i]['text']).isNotEmpty &&
                _key(primary[i]['text']) == _key(donor.lines[i]['text']),
          );
      if (!donor.synced && !sameTextOrder) continue;
      final byText = <String, List<Map<String, dynamic>>>{};
      if (donor.synced) {
        for (final line in donor.lines) {
          if (!_backing(line) &&
              _start(line) != null &&
              _translation(line).isNotEmpty) {
            (byText[_key(line['text'])] ??= []).add(line);
          }
        }
      }
      for (var i = 0; i < primary.length; i++) {
        final line = (merged ?? primary)[i];
        final start = _start(line);
        final text = _key(line['text']);
        if (start == null ||
            text.isEmpty ||
            _backing(line) ||
            _translation(line).isNotEmpty)
          continue;
        Map<String, dynamic>? match;
        if (!donor.synced) {
          match = donor.lines[i];
        } else {
          var distance = 901;
          for (final candidate in byText[text] ?? const []) {
            if (!sameTextOrder && text.length < 8) continue;
            final gap = (_start(candidate)! - start).abs();
            if (gap < distance) {
              match = candidate;
              distance = gap;
            }
          }
        }
        final translation = _translation(match);
        if (translation.isEmpty) continue;
        merged ??= List.of(primary);
        merged[i] = {...line, 'translation': translation};
      }
    }
    return merged == null
        ? result
        : LyricsResult(
            lines: merged,
            synced: true,
            source: result.source,
            rawLrc: result.rawLrc,
            credits: result.credits,
          );
  }

  /// Preserve provider spans instead of round-tripping through enhanced LRC.
  static LyricsResult? parseLyricsPlus(Map payload) {
    final body = payload['lyrics'];
    if (body is! List || body.isEmpty) return null;
    final explicitlyPlain =
        payload['type']?.toString().trim().toLowerCase() == 'none';
    final output = <Map<String, dynamic>>[];
    var timed = false;
    for (var index = 0; index < body.length; index++) {
      final row = body[index];
      if (row is! Map) continue;
      final start = _start({'timeMs': row['time']});
      final duration = row['duration'];
      final end =
          start != null && duration is num && duration.isFinite && duration > 0
          ? start + duration.toInt()
          : null;
      final element = row['element'];
      final singer = element is Map ? _text(element['singer']) : '';
      final oppositeAligned = (element is Map &&
              (element['isOppositeAligned'] == true ||
                  element['oppositeAligned'] == true)) ||
          row['isOppositeAligned'] == true ||
          row['oppositeAligned'] == true;
      final explicitAlign = (element is Map
              ? element['alignment']
              : null) ??
          row['alignment'];
      final translation = _text(row['translation']);
      final romanization = _text(row['transliteration']);
      final syllabus = row['syllabus'];
      final main = <Map<String, dynamic>>[];
      final background = <Map<String, dynamic>>[];
      if (!explicitlyPlain && syllabus is List) {
        for (final token in syllabus.whereType<Map>()) {
          final raw = token['text'];
          final time = _start({'timeMs': token['time']});
          final length = token['duration'];
          final tokenEnd =
              _start({'timeMs': token['end']}) ??
              (time != null && length is num && length.isFinite && length > 0
                  ? time + length.toInt()
                  : null);
          if (raw is! String ||
              raw.trim().isEmpty ||
              time == null ||
              tokenEnd == null ||
              tokenEnd <= time)
            continue;
          (token['isBackground'] == true ? background : main).add({
            'text': raw,
            'startMs': time,
            'endMs': tokenEnd,
          });
        }
      }
      void add(
        String text,
        List<Map<String, dynamic>> words, {
        bool backing = false,
      }) {
        if (text.isEmpty) return;
        final at = backing && words.isNotEmpty
            ? _start(words.first)
            : start ?? (words.isEmpty ? null : _start(words.first));
        if (!explicitlyPlain && at != null) timed = true;
        output.add({
          'text': text,
          if (!explicitlyPlain && at != null) 'timeMs': at,
          if (!explicitlyPlain && end != null && !backing) 'endMs': end,
          if (words.isNotEmpty) 'words': words,
          if (singer.isNotEmpty) 'singer': singer,
          if (oppositeAligned) 'oppositeAligned': true,
          if (explicitAlign is String && explicitAlign.trim().isNotEmpty)
            'alignment': explicitAlign.trim(),
          if (background.isNotEmpty) 'groupId': 'lyricsplus:$index',
          if (backing) 'isBacking': true,
          if (!backing && translation.isNotEmpty) 'translation': translation,
          if (!backing && romanization.isNotEmpty) 'romanization': romanization,
        });
      }

      final provided = _text(row['text']);
      final mainText = background.isEmpty && provided.isNotEmpty
          ? provided
          : main.map((word) => word['text']).join().trim();
      add(mainText, main);
      if (background.isNotEmpty)
        add(
          background.map((word) => word['text']).join().trim(),
          background,
          backing: true,
        );
    }
    if (output.isEmpty) return null;
    if (timed)
      output.sort((a, b) => (_start(a) ?? 0).compareTo(_start(b) ?? 0));
    final credits = <String>[];
    final metadata = payload['metadata'];
    if (metadata is Map) {
      final rawWriters = metadata['songWriters'] ?? metadata['writers'];
      if (rawWriters is List) {
        final writers = rawWriters
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (writers.isNotEmpty) {
          credits.add('Written by: ${writers.join(', ')}');
        }
      } else if (rawWriters is String && rawWriters.trim().isNotEmpty) {
        credits.add('Written by: ${rawWriters.trim()}');
      }
    }
    return LyricsResult(
      lines: output,
      synced: timed,
      source: timed ? 'youlyplus_synced' : 'youlyplus_plain',
      credits: credits,
    );
  }
}

class _LyricsLookup {
  late final Future<LyricsResult?> future;
  final listeners = <ValueChanged<LyricsResult>>[];
  LyricsResult? latest;

  void publish(LyricsResult result) {
    latest = result;
    for (final listener in List.of(listeners)) {
      listener(result);
    }
  }
}
