part of 'lyrics_service.dart';

class _LyricsLookup {
  late Future<LyricsResult?> future;
  LyricsResult? latest;
  final listeners = <ValueChanged<LyricsResult>>[];
  void publish(LyricsResult result) {
    latest = result;
    for (final listener in List<ValueChanged<LyricsResult>>.of(listeners)) {
      try { listener(result); } catch (_) {}
    }
  }
}

class LyricsResolution {
  static bool hasWords(LyricsResult result) => result.synced &&
      result.lines.any((line) => line['words'] is List && (line['words'] as List).isNotEmpty);
  static LyricsResult? best(Iterable<LyricsResult> candidates, {String language = ''}) {
    LyricsResult? winner;
    var highest = -1;
    for (final candidate in candidates) {
      if (candidate.isEmpty) continue;
      if (language.isNotEmpty && !LyricsService.isLanguageCompatible(
          candidate.lines.map((line) => line['text'] ?? '').join('\n'), language)) continue;
      final score = hasWords(candidate) ? 3 : candidate.synced ? 2 : 1;
      if (score > highest) { highest = score; winner = candidate; }
    }
    return winner;
  }

  static LyricsResult? parseLyricsPlus(Map<dynamic, dynamic> payload) {
    final nested = payload['data'];
    if (nested is Map) {
      final result = parseLyricsPlus(nested);
      if (result != null) return result;
    }
    for (final key in ['richSyncLyrics', 'syncedLyrics', 'lrc', 'lyrics', 'plainLyrics']) {
      final value = payload[key];
      if (value is String && value.trim().isNotEmpty) {
        final parsed = LrcParser.parse(value);
        if (parsed.lines.isNotEmpty) return LyricsResult(lines: parsed.lines,
            synced: parsed.synced, source: 'youlyplus', rawLrc: value);
      }
    }
    final data = payload['lyrics'] ?? payload['lines'];
    if (data is! List) return null;
    final lines = <Map<String, dynamic>>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final text = raw['text'] ?? raw['content'];
      final start = raw['startMs'] ?? raw['timeMs'] ?? raw['time'];
      if (text is! String || text.trim().isEmpty || start is! num) continue;
      final end = raw['endMs'] ?? raw['endTime'];
      final words = <Map<String, dynamic>>[];
      final syllables = raw['words'] ?? raw['syllables'];
      if (syllables is List) {
        for (final word in syllables) {
          if (word is! Map) continue;
          final t = word['text'] ?? word['content'];
          final s = word['startMs'] ?? word['timeMs'] ?? word['time'];
          final e = word['endMs'] ?? word['endTime'];
          if (t is String && s is num && e is num && e >= s) {
            words.add({'text': t, 'startMs': s.toInt(), 'endMs': e.toInt()});
          }
        }
      }
      lines.add({'text': text, 'timeMs': start.toInt(), 'startMs': start.toInt(),
        if (end is num && end >= start) 'endMs': end.toInt(),
        if (words.isNotEmpty) 'words': words});
    }
    return lines.isEmpty ? null : LyricsResult(lines: lines, synced: true, source: 'youlyplus');
  }
}
