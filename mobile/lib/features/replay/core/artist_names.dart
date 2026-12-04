/// Splits a raw artist credit ("A, B & C feat. D") into individual names.
///
/// Pure Dart, no Flutter dependency. Replaces the host app's
/// `MediaNormalizer.splitArtistNames` for Replay so the engine and the
/// all-time index always agree on artist keys, and so indivisible names such
/// as "Tyler, The Creator" or "AC/DC" are preserved.
class ArtistNames {
  const ArtistNames._();

  /// Names that must never be split. Compared case-insensitively.
  static const Set<String> indivisible = {
    'tyler, the creator',
    'ac/dc',
    'simon & garfunkel',
    'earth, wind & fire',
    'crosby, stills, nash & young',
    'crosby, stills & nash',
    'hall & oates',
    'florence + the machine',
    'sachin-jigar',
    'vishal-shekhar',
    'shankar-ehsaan-loy',
    'salim-sulaiman',
    'jatin-lalit',
    'nadeem-shravan',
  };

  static final RegExp _featParen = RegExp(
    r'[\(\[]\s*(?:feat\.?|ft\.?|featuring|with)\s+([^\)\]]+)[\)\]]',
    caseSensitive: false,
  );
  static final RegExp _separators = RegExp(
    r'\s*(?:,|&|\band\b|\bx\b|\bfeat\.?|\bft\.?|\bfeaturing\b|;)\s*',
    caseSensitive: false,
  );

  /// Returns de-duplicated, trimmed artist names in credit order.
  static List<String> split(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return const [];

    final lower = text.toLowerCase();
    if (indivisible.contains(lower)) return [text];

    // Protect indivisible names that appear inside a longer credit.
    final protectedNames = <String, String>{};
    var i = 0;
    for (final name in indivisible) {
      final idx = text.toLowerCase().indexOf(name);
      if (idx >= 0) {
        final token = '\u0000P${i++}\u0000';
        protectedNames[token] = text.substring(idx, idx + name.length);
        text = text.replaceRange(idx, idx + name.length, token);
      }
    }

    // "(feat. B)" -> ", B"
    text = text.replaceAllMapped(_featParen, (m) => ', ${m.group(1)}');

    final seen = <String>{};
    final out = <String>[];
    for (final part in text.split(_separators)) {
      var p = part.trim();
      protectedNames.forEach((t, original) => p = p.replaceAll(t, original));
      if (p.isEmpty) continue;
      if (seen.add(p.toLowerCase())) out.add(p);
    }
    return out;
  }
}
