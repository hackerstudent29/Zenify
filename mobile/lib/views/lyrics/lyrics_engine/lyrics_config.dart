part of '../lyrics_sheet.dart';

// ---------------------------------------------------------------------------
// Tunables
// ---------------------------------------------------------------------------

/// Instrumental gaps shorter than this get NO dots.
const double kInterludeMinSeconds = 4.0;
const double _kInterludeMin = kInterludeMinSeconds;

/// Close start times may indicate simultaneous voices; never retime provider data.
const double _kSameStartEps = 0.035;
// Begin positioning the upcoming phrase before
// its first word starts illuminating.
const double _kScrollLead = .405;
const int kLyricTravelMs = 530;
const Color _warmInk = Color(0xFFFFD798);

/// Karaoke glyph-fill subtle scale peak (1.0 to ~1.03-1.05 max).
const double kKaraokeGlyphScalePeak = 1.035;

/// Single lyric weight used for EVERY lyric line (SF Pro Display Bold / ExtraBold).
const FontWeight _kLyricWeight = FontWeight.w800;

/// Three-dot interlude tunables. (Kept public so existing imports do not break.)
const double kDotPopInOvershoot = 1.25;
const double kDotPulseScaleMin = 1.0;
const double kDotPulseScaleMax = 1.4;
const double kDotClosingDuration = 0.30;
const int kDotStaggerMs = 130;

/// Typography (Apple Music / SF Pro style).
const double _kWordGap = 0.24; // space between words, x font size
const double _kLineHeight = 1.2;

/// Fixed uniform typography sizes:
/// Stable sizes for main and backing lyrics.
const double kNormalLyricFontSize = 28.0;
const double _kPhraseMainFontSize = 34.0;
const double _kIndicMainFontSize = 30.0;
const double _kIndicBackingFontSize = 18.0;
const double _kReadyAlpha = .37;
const double _kBackingReadyAlpha = .36;
// Slightly cool white is Zenify's own neutral lyric ink.
const Color _kLyricInk = Color(0xFFF8F6FF);
const Color _kBackingInk = Color(0xFFE0DDEA);
const double _kIdleAlpha = .38;
const double _kBackingIdleAlpha = .36;
const double kBracketedLyricFontSize = 18.0;

/// Weight boost for variable fallback fonts (700 = Bold, 800 = ExtraBold).
/// Together with FontWeight.w800 this gives slightly bolder display strokes
/// without blurring diacritics or Indic vowel signs.
const double _kLyricWeightAxis = 760;
const double kLyricWeightAxis = _kLyricWeightAxis;

/// Universal fallback fonts for Indic, Asian, Arabic, Hebrew and Emoji scripts.
/// Prioritizes Tamil Sangam MN (Bold) for Tamil lyrics.
const List<String> _kFontFamilyFallback = [
  'SF Pro',
  'SF Pro Display',
  'Tamil Sangam MN',
  'Noto Sans Devanagari',
  'Noto Sans Telugu',
  'Noto Sans Malayalam',
  'Noto Sans Kannada',
  'Noto Sans Bengali',
  'Noto Sans Gurmukhi',
  'Noto Sans Gujarati',
  'Noto Sans Oriya',
  'Noto Sans Hebrew',
  'SF Arabic',
  'Noto Sans Arabic',
  'Noto Sans JP',
  'Noto Sans KR',
  'Nirmala UI',
  'Kohinoor Devanagari',
  'Kohinoor Telugu',
  'Kohinoor Bangla',
  'Apple Color Emoji',
  'Noto Color Emoji',
  'Roboto',
  'sans-serif',
];
const List<String> kLyricFontFamilyFallback = _kFontFamilyFallback;

/// Scripts / sequences where tall line-height is needed for diacritics / combining marks.
final RegExp _complexScriptRe = RegExp(
  r'[\u0300-\u036F\u0590-\u06FF\u0750-\u077F\u08A0-\u08FF\u0900-\u0DFF\u0E00-\u0E7F\u0E80-\u0EFF\u0F00-\u0FFF\u1000-\u109F\u1100-\u11FF\u1780-\u17FF\u200C\u200D\uFE00-\uFE0F\u{1F000}-\u{1FAFF}]',
  unicode: true,
);

bool _hasComplexScript(String s) => _complexScriptRe.hasMatch(s);

final RegExp _indicScriptRe = RegExp(r'[\u0900-\u0DFF]');

/// Indic scripts (Tamil, Hindi, Telugu, Malayalam, etc.) use native shaping
/// and taller line boxes for vowel signs and diacritics.
bool _hasIndicScript(String s) => _indicScriptRe.hasMatch(s);

final RegExp _tamilScript = RegExp(r'[\u0B80-\u0BFF]');

/// Preserve the original UTF-16 offsets used by the timed mask. Never
/// split a Tamil base, vowel sign or joiner inside a grapheme.
TextSpan lyricScriptSpan(String text, TextStyle style, {bool backing = false}) {
  final latin = style.copyWith(fontFamily: _kTextFont,
      fontFamilyFallback: _kFontFamilyFallback);
  if (!_tamilScript.hasMatch(text)) return TextSpan(text: text, style: latin);
  final size = style.fontSize ?? kNormalLyricFontSize;
  final tamilSize = backing ? size : size * 1.07;
  final tamil = latin.copyWith(
    fontFamily: 'Tamil Sangam MN',
    fontWeight: FontWeight.w700,
    fontVariations: const <FontVariation>[],
    fontSize: tamilSize,
    height: backing ? 1.38 : 50.0 / tamilSize,
    letterSpacing: 0,
  );
  final spans = <InlineSpan>[];
  var start = 0;
  var offset = 0;
  var isTamil = false;
  void emit() {
    if (offset > start) {
      spans.add(TextSpan(text: text.substring(start, offset),
          style: isTamil ? tamil : latin));
    }
    start = offset;
  }
  for (final cluster in text.characters) {
    final next = _tamilScript.hasMatch(cluster);
    if (next != isTamil) {
      emit();
      isTamil = next;
    }
    offset += cluster.length;
  }
  emit();
  return TextSpan(style: latin, children: spans);
}

Text lyricLabel(String text, {required TextStyle style, TextAlign? textAlign,
    TextDirection? textDirection, bool backing = false, Key? key,
    int? maxLines, TextOverflow? overflow}) {
  if (!_tamilScript.hasMatch(text)) {
    return Text(text, key: key, style: style.copyWith(fontFamily: _kTextFont,
        fontFamilyFallback: _kFontFamilyFallback), textAlign: textAlign,
        textDirection: textDirection, maxLines: maxLines, overflow: overflow);
  }
  return Text.rich(lyricScriptSpan(text, style, backing: backing),
      key: key, textAlign: textAlign, textDirection: textDirection,
      maxLines: maxLines, overflow: overflow);
}

/// Regular expression to match instrumental line tags, dots, or solo markers.
final RegExp _instrumentalOrDotsRe = RegExp(
  r'^(\.{2,}|•\s*•\s*•|\[(instrumental|solo|music|guitar solo|intro|outro|bridge|interlude)\]|\((instrumental|solo|music|guitar solo|intro|outro|bridge|interlude)\)|instrumental|solo|music|bridge)$',
  caseSensitive: false,
);

bool _isInstrumentalOrDots(String text) {
  final clean = text.trim();
  if (clean.isEmpty) return true;
  return _instrumentalOrDotsRe.hasMatch(clean);
}

/// Controls auto-hide after this much time without touching the screen.
const Duration _kIdleHide = Duration(seconds: 3);

const String _kDisplayFont = 'SF Pro';
const String _kTextFont = 'SF Pro';

/// THE one lyric text style. Every lyric (main, backing, translation) is built
/// from this, so no font family, italic, weight or decoration coming from the
/// lyric data / ambient theme can ever leak in (`inherit: false`).
TextStyle _sfStyle({
  required double size,
  required Color color,
  FontWeight weight = _kLyricWeight,
  double? height,
  double letterSpacing = 0.6,
  List<Shadow>? shadows,
}) {
  return TextStyle(
    inherit: false,
    fontFamily: _kTextFont,
    fontFamilyFallback: _kFontFamilyFallback,
    fontSize: size,
    fontWeight: weight,
    fontVariations: weight == _kLyricWeight
        ? const [FontVariation('wght', _kLyricWeightAxis)]
        : null,
    fontStyle: FontStyle.normal,
    decoration: TextDecoration.none,
    height: height ?? _kLineHeight,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: letterSpacing,
    color: color,
    shadows: shadows,
  );
}

/// Singers that mean "everyone" / group chorus (centered alignment).
const _kGroupSingers = {
  'both',
  'all',
  'group',
  'together',
  'duet',
  'v1000',
  'chorus',
  'choir',
  'ensemble',
  'everyone',
  'crowd',
};

final _tagRe = RegExp(r'<[^>]+>');

/// Detects a fully bracketed backing vocal, not an inline parenthetical main lyric.
bool _isBackingText(String t) {
  final s = t.replaceAll(_tagRe, ' ').trim();
  if (s.isEmpty) return false;
  if (_isInstrumentalOrDots(s)) return false;
  if ((s.startsWith('(') && s.endsWith(')')) ||
      (s.startsWith('[') && s.endsWith(']'))) {
    return true;
  }
  return false;
}

/// Detects short vocal hooks, chants, crowd refrains, and musical interjections
/// that sit best center-stage.
bool _isCenterHook(String text) {
  final clean = text
      .replaceAll(_tagRe, ' ')
      .replaceAll(RegExp(r'[\(\)\[\]\{\}]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
  if (clean.isEmpty) return false;

  final words = clean.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.length > 3) return false;

  const hooks = {
    'yeah',
    'oh yeah',
    'yeah yeah',
    'yeah yeah yeah',
    'ooh',
    'ooh yeah',
    'woah',
    'whoa',
    'hey',
    'hey hey',
    'alright',
    'all right',
    'baby',
    'woo',
    'uh-huh',
    'uh huh',
    'ha ha',
    'la la',
    'la la la',
    'na na',
    'na na na',
    'da da',
    'oh oh',
    'oh oh oh',
    'let\'s go',
    'come on',
    'amen',
    'hallelujah',
    'aye',
    'ay',
    'yo',
  };

  final stripped = clean.replaceAll(RegExp(r'[^\w\s]'), '').trim();
  if (hooks.contains(clean) || hooks.contains(stripped)) {
    return true;
  }

  final syllableRe = RegExp(
    r'^(la|na|da|oh|ah|ooh|woah|whoa|yeah|hey|ay|yo)(\s*[-,\s!.]\s*(la|na|da|oh|ah|ooh|woah|whoa|yeah|hey|ay|yo))*[!?,.]*$',
  );
  return syllableRe.hasMatch(clean);
}

/// Clean and format lyric casing according to standard English grammar:
/// - Strips brackets '()' and '[]' from display text.
/// - If text is all-uppercase, converts to lowercase before formatting.
/// - Capitalizes first letter of line and sentences.
/// - Capitalizes English pronoun 'I' and contractions ('I'm', 'I've', 'I'll', 'I'd', 'I'mma').
String _formatLyricCasing(String input) {
  var s = input
      .replaceAll(_tagRe, ' ')
      .replaceAll(RegExp(r'[\(\)\[\]\{\}]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (s.isEmpty) return '';

  final hasAlpha = s.contains(RegExp(r'[a-zA-Z]'));
  if (!hasAlpha) return s;

  final lettersOnly = s.replaceAll(RegExp(r'[^a-zA-Z]'), '');
  final isAllUpper =
      lettersOnly.isNotEmpty && lettersOnly == lettersOnly.toUpperCase();

  if (isAllUpper) {
    s = s.toLowerCase();
  }

  s = s.replaceFirstMapped(RegExp(r'^([^a-zA-Z]*)([a-z])'), (m) {
    return '${m[1]}${m[2]!.toUpperCase()}';
  });

  s = s.replaceAllMapped(RegExp(r'([.?!]\s+)([a-z])'), (m) {
    return '${m[1]}${m[2]!.toUpperCase()}';
  });

  s = s.replaceAllMapped(
    RegExp(r"(^|[^\w])i([’'](?:m|ve|ll|d|mma)\b|\b)", caseSensitive: true),
    (m) => '${m[1]}I${m[2]}',
  );

  s = s.replaceAllMapped(RegExp(r'\bok\b', caseSensitive: false), (m) => 'OK');
  s = s.replaceAllMapped(RegExp(r'\btv\b', caseSensitive: false), (m) => 'TV');

  return s;
}

/// Strong script direction for a single word token, or `null` if neutral.
bool? _strongTokenDirection(String s) {
  var rtl = 0;
  var ltr = 0;
  for (final r in s.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) {
      rtl++;
    } else if ((r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        (r >= 0x00C0 && r <= 0x02AF) ||
        (r >= 0x0900 && r <= 0x1FFF) ||
        (r >= 0x3040 && r <= 0xD7FF)) {
      ltr++;
    }
  }
  if (rtl == 0 && ltr == 0) return null;
  if (rtl > 0 && rtl >= ltr) return true;
  return false;
}

/// True when the line's base reading/layout direction is right-to-left
/// (Hebrew, Arabic, Syriac, Thaana, Persian/Urdu), handling mixed BiDi lines
/// such as an LTR loan word leading an otherwise Arabic line.
bool _isRtl(String s) {
  bool? firstStrong;
  var rtlCount = 0;
  var ltrCount = 0;
  for (final r in s.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) {
      firstStrong ??= true;
      rtlCount++;
    } else if ((r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        (r >= 0x00C0 && r <= 0x02AF) ||
        (r >= 0x0900 && r <= 0x1FFF) ||
        (r >= 0x3040 && r <= 0xD7FF)) {
      firstStrong ??= false;
      ltrCount++;
    }
  }
  if (rtlCount == 0) return false;
  if (firstStrong == true) return rtlCount * 2 >= ltrCount;
  return rtlCount > ltrCount * 3;
}

String? _normSinger(String? s) {
  final v = s?.trim().toLowerCase();
  return (v == null || v.isEmpty) ? null : v;
}

double _unitClamp(double x) => x.clamp(0.0, 1.0).toDouble();
double _mixDouble(double a, double b, double p) => a + (b - a) * p;
double _smoothUnit(double x) {
  final p = _unitClamp(x);
  return p * p * (3.0 - 2.0 * p);
}

