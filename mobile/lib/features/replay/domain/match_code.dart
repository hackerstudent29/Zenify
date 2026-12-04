import 'dart:convert';
import 'dart:io';

/// Offline friend-matching without a server: a compact, validated share code.
///
/// A code is `ZM1.` + base64url(gzip(JSON)). Decoding is defensive: size caps,
/// shape checks and value clamping, so a malicious code can only ever produce a
/// harmless (possibly empty) snapshot or an error, never a crash or huge memory.
abstract final class MatchCode {
  static const prefix = 'ZM1.';
  static const int maxCodeChars = 6000;
  static const int maxJsonBytes = 16000;

  static String encode(Map<String, dynamic> snapshotJson) {
    final bytes = utf8.encode(jsonEncode(snapshotJson));
    return prefix + base64Url.encode(gzip.encode(bytes)).replaceAll('=', '');
  }

  /// Returns a sanitized snapshot map, or null if the code is invalid.
  static Map<String, dynamic>? decode(String raw) {
    final code = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (!code.startsWith(prefix) || code.length > maxCodeChars) return null;
    try {
      var b64 = code.substring(prefix.length);
      b64 += '=' * ((4 - b64.length % 4) % 4);
      final packed = base64Url.decode(b64);
      if (packed.length > maxCodeChars) return null;
      final bytes = gzip.decode(packed);
      if (bytes.length > maxJsonBytes) return null; // gzip-bomb guard
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map) return null;
      return _sanitize(Map<String, dynamic>.from(j));
    } catch (_) {
      return null;
    }
  }

  static String _str(Object? v, int max) {
    final s = (v?.toString() ?? '').replaceAll(RegExp(r'[\u0000-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069]'), '').trim();
    return s.length > max ? s.substring(0, max) : s;
  }

  static num _num(Object? v, num lo, num hi) => v is num && v.isFinite ? v.clamp(lo, hi) : 0;

  static Map<String, double> _weights(Object? v, {int maxKeys = 40}) {
    final out = <String, double>{};
    if (v is Map) {
      for (final e in v.entries) {
        if (out.length >= maxKeys) break;
        final k = _str(e.key, 60);
        if (k.isEmpty) continue;
        out[k] = _num(e.value, 0, 1).toDouble();
      }
    }
    return out;
  }

  static Map<String, dynamic> _sanitize(Map<String, dynamic> j) => {
        'userId': _str(j['userId'], 40),
        'displayName': _str(j['displayName'], 30).isEmpty ? 'Friend' : _str(j['displayName'], 30),
        'periodKey': _str(j['periodKey'], 30),
        'totalMinutes': _num(j['totalMinutes'], 0, 10000000).toInt(),
        'uniqueSongsCount': _num(j['uniqueSongsCount'], 0, 1000000).toInt(),
        'uniqueArtistsCount': _num(j['uniqueArtistsCount'], 0, 1000000).toInt(),
        'discoveryPct': _num(j['discoveryPct'], 0, 1).toDouble(),
        'topArtists': _weights(j['topArtists']),
        'topTracks': [
          if (j['topTracks'] is List)
            for (final t in (j['topTracks'] as List).take(60)) _str(t, 40),
        ],
        if (j['languageDistribution'] != null) 'languageDistribution': _weights(j['languageDistribution'], maxKeys: 12),
        if (j['genreDistribution'] != null) 'genreDistribution': _weights(j['genreDistribution'], maxKeys: 12),
        'daypartDistribution': _weights(j['daypartDistribution'], maxKeys: 4),
        if (j['topGenre'] != null) 'topGenre': _str(j['topGenre'], 30),
        if (j['topLanguage'] != null) 'topLanguage': _str(j['topLanguage'], 30),
      };
}
