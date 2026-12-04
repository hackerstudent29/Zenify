import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui show Gradient;
import 'dart:ui' show FontFeature, FontVariation, ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderProxyBox, ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/track.dart';
import '../../services/crossfade_controller.dart';
import '../../services/lyrics_service.dart';
import '../../services/player_state.dart';

// ---------------------------------------------------------------------------
// Tunables
// ---------------------------------------------------------------------------

/// Instrumental gaps shorter than this get NO dots.
const double kInterludeMinSeconds = 4.0;
const double _kInterludeMin = kInterludeMinSeconds;

/// Lines whose start times are within this many seconds of each other are
/// treated as "same timing" and get played one after another.
const double _kSameStartEps = 0.35;

/// Karaoke glyph-fill subtle scale peak (1.0 to ~1.03-1.05 max).
const double kKaraokeGlyphScalePeak = 1.04;

/// Single lyric weight used for EVERY lyric line (SF Pro Display Bold / ExtraBold).
const FontWeight _kLyricWeight = FontWeight.w800;

/// Three-dot interlude tunables. (Kept public so existing imports do not break.)
const double kDotPopInOvershoot = 1.25;
const double kDotPulseScaleMin = 1.0;
const double kDotPulseScaleMax = 1.4;
const double kDotClosingDuration = 0.30;
const int kDotStaggerMs = 130;

/// Apple-style "waterfall": every line below the active one starts its glide
/// 32ms later than the one above it (capped at 5 rows below focus).
const int _kGlideStaggerMs = 32;
const int _kGlideMaxLines = 5;
const int _kGlideRange = 14;
const int _kGlideDurationMs = 790;
const int _kGlideFirstDurationMs = 550;

/// Where the TOP of the active line sits in the viewport (0..1).
const double _kAnchor = 0.15;

/// Typography (Apple Music / SF Pro style).
const double _kWordGap = 0.24; // space between words, x font size
const double _kLineHeight = 1.2;

/// Fixed uniform typography sizes:
/// Exactly ONE size for normal lyrics, and exactly ONE size for () bracketed backing lyrics.
const double kNormalLyricFontSize = 28.0;
const double kBracketedLyricFontSize = 21.0;

/// Weight boost for variable fallback fonts (700 = Bold, 800 = ExtraBold).
/// Together with FontWeight.w800 this gives slightly bolder display strokes
/// without blurring diacritics or Indic vowel signs.
const double _kLyricWeightAxis = 780;
const double kLyricWeightAxis = _kLyricWeightAxis;

/// Universal fallback fonts for Indic, Asian, Arabic, Hebrew and Emoji scripts.
/// Tamil uses Apple's native Tamil Sangam MN on Apple platforms and bundled
/// Catamaran (clean geometric Tamil sans) on Android, while English/Latin stays SF Pro.
const List<String> _kFontFamilyFallback = [
  'Tamil Sangam MN',
  'Catamaran',
  'Noto Sans Tamil',
  'Noto Sans Devanagari',
  'Noto Sans Telugu',
  'Noto Sans Malayalam',
  'Noto Sans Kannada',
  'Noto Sans Bengali',
  'Noto Sans Gurmukhi',
  'Noto Sans Gujarati',
  'Noto Sans Oriya',
  'Noto Sans Hebrew',
  'Noto Sans Arabic',
  'Noto Sans JP',
  'Noto Sans KR',
  'Nirmala UI',
  'Tamil Sangam MN',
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

/// Detects if text represents backing vocals / ad-libs (wrapped or containing
/// parentheses '()' or brackets '[]').
bool _isBackingText(String t) {
  final s = t.replaceAll(_tagRe, ' ').trim();
  if (s.isEmpty) return false;
  if (_isInstrumentalOrDots(s)) return false;
  if ((s.startsWith('(') && s.endsWith(')')) ||
      (s.startsWith('[') && s.endsWith(']'))) {
    return true;
  }
  if (s.contains('(') && s.contains(')')) {
    return true;
  }
  if (s.contains('[') && s.contains(']')) {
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

/// Cursive connecting scripts (Arabic, Syriac, Thaana) where mid-word clipping
/// would sever glyph ligatures. Indic/Latin/CJK cluster slicing stays enabled.
bool _hasCursiveScript(String s) {
  for (final r in s.runes) {
    if ((r >= 0x0600 && r <= 0x077F) ||
        (r >= 0x08A0 && r <= 0x08FF) ||
        (r >= 0xFB50 && r <= 0xFDFF) ||
        (r >= 0xFE70 && r <= 0xFEFF)) {
      return true;
    }
  }
  return false;
}

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class LyricWord {
  const LyricWord({
    required this.text,
    required this.start,
    required this.end,
    this.accent,
    this.newLine = false,
  });

  final String text;
  final Duration start;
  final Duration end;

  /// Optional sustained-syllable intensity in `0..1`. When omitted, resolved
  /// automatically from the word's held duration during playback.
  final double? accent;
  final bool newLine;

  double resolveAccent({
    required bool explicitWordTiming,
    required int wordCount,
    required bool isLastWord,
  }) {
    if (accent != null) {
      return accent!.clamp(0.0, 1.0).toDouble();
    }
    final durMs = (end - start).inMilliseconds;
    if (durMs <= 0) return 0.0;
    if (explicitWordTiming) {
      if (durMs < 660) return 0.0;
      final charBonus = text.characters.length <= 5 ? 1.15 : 1.0;
      return (((durMs - 620) / 1550.0) * charBonus).clamp(0.22, 1.0).toDouble();
    }
    if ((wordCount <= 2 && durMs >= 1050) ||
        (isLastWord && wordCount <= 4 && durMs >= 1450)) {
      return ((durMs - 900) / 1600.0).clamp(0.22, 0.90).toDouble();
    }
    return 0.0;
  }
}

class LyricLine {
  const LyricLine({
    required this.start,
    required this.text,
    this.translation,
    this.end,
    this.words,
    this.singer,
    this.isBacking,
    this.groupId,
  });
  final Duration start;
  final Duration? end;
  final String text;
  final String? translation;
  final List<LyricWord>? words;
  final String? singer;
  final bool? isBacking;
  final Object? groupId;
}

enum LyricsLang {
  original('Original'),
  english('English'),
  both('Both');

  const LyricsLang(this.label);
  final String label;
}

// ---------------------------------------------------------------------------
// Same-timing lines
// ---------------------------------------------------------------------------

List<LyricLine> _spreadSimultaneous(List<LyricLine> src) {
  if (src.length < 2) return src;
  double sec(Duration d) => d.inMicroseconds / 1e6;
  Duration dur(double v) => Duration(microseconds: (v * 1e6).round());

  double? knownEnd(LyricLine l) {
    if (l.end != null) return sec(l.end!);
    final w = l.words;
    if (w != null && w.isNotEmpty) return sec(w.last.end);
    return null;
  }

  LyricLine retime(LyricLine l, double ns, double ne) {
    final w = l.words;
    List<LyricWord>? nw;
    if (w != null && w.isNotEmpty) {
      final ws = sec(w.first.start);
      final we = math.max(ws + 0.05, sec(w.last.end));
      final k = (ne - ns) / (we - ws);
      nw = [
        for (final x in w)
          LyricWord(
            text: x.text,
            start: dur(ns + (sec(x.start) - ws) * k),
            end: dur(ns + (sec(x.end) - ws) * k),
            accent: x.accent,
            newLine: x.newLine,
          ),
      ];
    }
    return LyricLine(
      start: dur(ns),
      end: dur(ne),
      text: l.text,
      translation: l.translation,
      words: nw,
      singer: l.singer,
      isBacking: l.isBacking,
      groupId: l.groupId,
    );
  }

  final out = <LyricLine>[];
  var i = 0;
  while (i < src.length) {
    var j = i + 1;
    while (j < src.length &&
        sec(src[j].start) - sec(src[i].start) < _kSameStartEps) {
      j++;
    }
    if (j - i == 1) {
      out.add(src[i]);
      i = j;
      continue;
    }

    final group = src.sublist(i, j);
    final gs = sec(group.first.start);
    final nextStart = j < src.length ? sec(src[j].start) : null;

    final durs = <double>[
      for (final l in group)
        () {
          final ke = knownEnd(l);
          final d = ke != null ? ke - sec(l.start) : 0.0;
          return d > 0.3 ? d : math.max(1.2, l.text.characters.length * 0.075);
        }(),
    ];
    final sum = durs.fold<double>(0, (a, b) => a + b);
    final avail = nextStart != null ? nextStart - gs : sum;
    final scale = (sum > avail && avail > 0) ? avail / sum : 1.0;

    var cursor = gs;
    for (var k = 0; k < group.length; k++) {
      final d = durs[k] * scale;
      out.add(retime(group[k], cursor, cursor + d));
      cursor += d;
    }
    i = j;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Connected sheet
// ---------------------------------------------------------------------------

class LyricsSheet extends StatefulWidget {
  const LyricsSheet({
    super.key,
    this.onImmersiveChanged,
    this.immersiveListenable,
    this.open = true,
    this.revealAnimation,
    this.lockTrackId,
  });

  final ValueChanged<bool>? onImmersiveChanged;
  final ValueListenable<bool>? immersiveListenable;
  final bool open;
  final Animation<double>? revealAnimation;
  final String? lockTrackId;

  static Duration _ms(dynamic v) =>
      Duration(milliseconds: (v is num ? v : 0).toInt());

  static List<LyricLine> parseLines(List<Map<String, dynamic>> raw) {
    return raw.map((m) {
      final rawWords = m['words'];
      List<LyricWord>? words;
      if (rawWords is List && rawWords.isNotEmpty) {
        words = [];
        for (var idx = 0; idx < rawWords.length; idx++) {
          final w = rawWords[idx];
          if (w is Map) {
            final wordText = (w['word'] ?? w['text'] ?? '').toString();
            final start = LyricsSheet._ms(w['timeMs'] ?? w['startMs']);
            Duration end;
            final rawEnd = w['endMs'];
            if (rawEnd is num &&
                rawEnd > ((w['timeMs'] ?? w['startMs'] ?? 0) as num)) {
              end = Duration(milliseconds: rawEnd.toInt());
            } else if (idx + 1 < rawWords.length && rawWords[idx + 1] is Map) {
              final nextW = rawWords[idx + 1] as Map;
              final nextStart = LyricsSheet._ms(
                nextW['timeMs'] ?? nextW['startMs'],
              );
              end = nextStart > start
                  ? nextStart
                  : start + const Duration(milliseconds: 320);
            } else {
              end = start + const Duration(milliseconds: 320);
            }
            final rawAcc = w['accent'];
            final double? acc = (rawAcc is num)
                ? rawAcc.toDouble().clamp(0.0, 1.0).toDouble()
                : null;
            final newLine = w['newLine'] == true;
            words.add(
              LyricWord(
                text: wordText,
                start: start,
                end: end,
                accent: acc,
                newLine: newLine,
              ),
            );
          }
        }
      }
      final rawEnd = m['endMs'] ?? m['endTimeMs'] ?? m['end'];
      final derivedEnd = (rawEnd is num)
          ? LyricsSheet._ms(rawEnd)
          : (words != null && words.isNotEmpty ? words.last.end : null);
      final rawBacking = m['backing'] ?? m['isBacking'];
      return LyricLine(
        start: LyricsSheet._ms(m['timeMs'] ?? m['startMs']),
        end: derivedEnd,
        text: (m['text'] ?? '').toString(),
        translation: m['translation']?.toString(),
        words: words,
        singer: (m['singer'] ?? m['agent'] ?? m['voice'] ?? m['speaker'])
            ?.toString(),
        isBacking: rawBacking is bool ? rawBacking : null,
        groupId: m['groupId'] ?? m['blockId'],
      );
    }).toList();
  }

  @override
  State<LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<LyricsSheet> {
  Track? _frozenTrack;
  List<Map<String, dynamic>>? _frozenRawLines;
  List<LyricLine>? _frozenLines;
  bool _frozenSynced = false;
  bool _frozenLoading = false;
  bool _frozenPlaying = false;
  ValueListenable<Duration>? _frozenPosition;

  static List<LyricLine> _parseLines(List<Map<String, dynamic>> raw) =>
      LyricsSheet.parseLines(raw);

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerState>();
    return ValueListenableBuilder<XfadeSession?>(
      valueListenable: CrossfadeController.instance.session,
      builder: (context, xfSession, _) {
        final ownerId = player.lyricsTrackId;
        final exitingOldTrack =
            widget.lockTrackId != null &&
            ownerId != null &&
            ownerId != widget.lockTrackId &&
            _frozenRawLines != null;

        final Track? track = exitingOldTrack
            ? _frozenTrack
            : (xfSession?.from ?? player.currentTrack);
        final bool isLoading = exitingOldTrack
            ? _frozenLoading
            : player.isLoadingLyrics;
        final bool isSynced = exitingOldTrack
            ? _frozenSynced
            : player.lyricsSynced;
        final List<Map<String, dynamic>> rawLines = exitingOldTrack
            ? _frozenRawLines!
            : player.lyricsLines;
        final bool hasLyrics = rawLines.isNotEmpty;
        final ValueListenable<Duration> posListenable = exitingOldTrack
            ? (_frozenPosition ?? player.position)
            : (xfSession != null
                  ? CrossfadeController.instance.outPosition
                  : player.position);
        final bool isPlaying = exitingOldTrack ? false : player.isPlaying;

        if (!exitingOldTrack) {
          if (widget.open && !hasLyrics && !isLoading && xfSession == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              player.requestLyricsNow();
            });
          }
          _frozenTrack = track;
          _frozenLoading = isLoading;
          _frozenSynced = isSynced;
          _frozenPlaying = isPlaying;
          _frozenPosition = posListenable;
          if (!identical(_frozenRawLines, rawLines)) {
            _frozenRawLines = rawLines;
            _frozenLines = _parseLines(rawLines);
          }
        }

        if (isLoading && !hasLyrics) {
          return Center(
            child: Padding(
              // Lift the spinner up so it sits in the visual centre of the screen.
              padding: EdgeInsets.only(
                bottom: MediaQuery.sizeOf(context).height * 0.16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Loading lyrics...',
                    style: TextStyle(
                      fontFamily: _kTextFont,
                      fontFamilyFallback: _kFontFamilyFallback,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.65),
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (!hasLyrics) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lyrics_outlined,
                    size: 52,
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Lyrics Not Available',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: _kDisplayFont,
                      fontFamilyFallback: _kFontFamilyFallback,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track != null
                        ? 'Synchronized lyrics aren\'t available for "${track.title}".'
                        : 'No lyrics available for this track.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: _kTextFont,
                      fontFamilyFallback: _kFontFamilyFallback,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.55),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final lines = exitingOldTrack
            ? (_frozenLines ?? _parseLines(rawLines))
            : (_frozenLines ??= _parseLines(rawLines));

        void openShareLyrics() {
          final t = track ?? player.currentTrack;
          if (t == null) return;
          final lyricsRes = hasLyrics
              ? LyricsResult(
                  lines: rawLines,
                  synced: isSynced,
                  source: 'current',
                )
              : null;
          Navigator.of(context).push(
            CupertinoPageRoute(
              builder: (_) =>
                  LyricsSelectionScreen(track: t, lyrics: lyricsRes),
            ),
          );
        }

        return LyricsView(
          lines: lines,
          position: posListenable,
          isPlaying: _frozenPlaying && !exitingOldTrack,
          onSeek: player.seek,
          isSynced: isSynced,
          onImmersiveChanged: widget.onImmersiveChanged,
          immersiveListenable: widget.immersiveListenable,
          onShareLyrics: openShareLyrics,
          open: widget.open,
          revealAnimation: widget.revealAnimation,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Depth curve
// ---------------------------------------------------------------------------

class _Depth {
  const _Depth(this.o, this.b, this.s);
  final double o, b, s;

  static _Depth lerp(_Depth a, _Depth b, double t) => _Depth(
    a.o + (b.o - a.o) * t,
    a.b + (b.b - a.b) * t,
    a.s + (b.s - a.s) * t,
  );

  @override
  bool operator ==(Object other) =>
      other is _Depth && other.o == o && other.b == b && other.s == s;
  @override
  int get hashCode => Object.hash(o, b, s);
}

// Opacity, blur sigma, scale. The further from the active line, the fainter
// and blurrier (Apple Music gradual depth-of-field blur).
const _after = [
  _Depth(
    0.95,
    0.8,
    0.98,
  ), // next line: clearly readable with subtle blur (sing-ahead)
  _Depth(0.58, 2.4, 0.96), // +2: smooth gradual blur
  _Depth(0.38, 4.4, 0.93), // +3: deeper blur
  _Depth(0.22, 6.6, 0.90), // +4: heavy blur
  _Depth(0.12, 9.0, 0.87), // +5+: deep background blur
];
const _before = [
  _Depth(0.48, 2.2, 0.96), // just passed: dim + soft blur
  _Depth(0.28, 4.4, 0.93), // -2: more blur
  _Depth(0.15, 6.8, 0.90), // -3: heavy blur
  _Depth(0.08, 9.2, 0.87), // past lines
];

_Depth _depthFor(
  int dist,
  bool current,
  bool manual,
  bool unsynced,
  bool reduce,
) {
  if (current || unsynced) return const _Depth(1, 0, 1);
  if (manual) return const _Depth(0.86, 0, 0.97);
  final d = dist > 0
      ? _after[math.min(dist, _after.length) - 1]
      : _before[math.min(-dist, _before.length) - 1];
  return reduce ? _Depth(d.o, 0, 1) : d;
}

/// A real damped spring sampled as a Curve.
class _SpringCurve extends Curve {
  _SpringCurve({
    double stiffness = 170,
    double ratio = 0.82,
    this._settle = 0.85,
  }) : _sim = SpringSimulation(
         SpringDescription.withDampingRatio(
           mass: 1,
           stiffness: stiffness,
           ratio: ratio,
         ),
         0,
         1,
         0,
       );
  final SpringSimulation _sim;
  final double _settle;
  @override
  double transformInternal(double t) => t >= 1 ? 1 : _sim.x(t * _settle);
}

/// Monotone cubic Hermite scroll curve matched to the measured upward lyric
/// travel (fast middle around 41% at ~180 ms, 82% at ~330 ms, quiet landing).
class _TravelCurve extends Curve {
  const _TravelCurve();

  static const _times = [0.0, .08, .16, .22, .28, .35, .44, .60, .78, 1.0];
  static const _values = [0.0, .025, .15, .39, .62, .76, .85, .94, .983, 1.0];

  static double _slope(int i) {
    if (i == 0 || i == _times.length - 1) return 0.0;
    final left = (_values[i] - _values[i - 1]) / (_times[i] - _times[i - 1]);
    final right = (_values[i + 1] - _values[i]) / (_times[i + 1] - _times[i]);
    if (left + right == 0) return 0.0;
    return 2.0 * left * right / (left + right);
  }

  @override
  double transformInternal(double t) {
    final p = t.clamp(0.0, 1.0).toDouble();
    var i = 0;
    while (i < _times.length - 2 && p > _times[i + 1]) {
      i++;
    }
    final span = _times[i + 1] - _times[i];
    final u = (p - _times[i]) / span;
    final u2 = u * u;
    final u3 = u2 * u;
    return (2 * u3 - 3 * u2 + 1) * _values[i] +
        (u3 - 2 * u2 + u) * span * _slope(i) +
        (3 * u2 - 2 * u3) * _values[i + 1] +
        (u3 - u2) * span * _slope(i + 1);
  }
}

const Curve _glideTravel = _TravelCurve();

@visibleForTesting
double lyricsScrollTravelCurveAt(double t) =>
    _glideTravel.transform(t.clamp(0.0, 1.0).toDouble());
final Curve _revealSpring = _SpringCurve(
  stiffness: 150,
  ratio: 0.74,
  settle: 0.7,
);
final Curve _popSpring = _SpringCurve(stiffness: 240, ratio: 0.58, settle: 0.5);
final Curve _thumbSpring = _SpringCurve(
  stiffness: 220,
  ratio: 0.7,
  settle: 0.6,
);

/// Main line glide (scroll travel), critically damped so it lands smoothly without jumping.
final Curve _glideSpring = _SpringCurve(
  stiffness: 175,
  ratio: 0.98,
  settle: 0.85,
);

/// Backing vocals / dots opening: a small, lively overshoot.
final Curve _openSpring = _SpringCurve(
  stiffness: 210,
  ratio: 0.78,
  settle: 0.6,
);

/// Backing vocals / dots closing: critically damped, no bounce.
final Curve _closeSpring = _SpringCurve(
  stiffness: 170,
  ratio: 1.0,
  settle: 0.55,
);

/// Glow trail lifetime after a word finishes (seconds).
const double _kGlowTailSec = 0.24;

final Curve _controlsSpring = _SpringCurve(
  stiffness: 180,
  ratio: 0.78,
  settle: 0.75,
);

// ---- Spring physics (real SpringSimulation, velocity is carried over) ----

/// Depth fade/scale between active, upcoming and past lines.
final SpringDescription _kDepthSpring =
    SpringDescription.withDampingRatio(mass: 1, stiffness: 150, ratio: 0.86);

/// A line becoming the active line rises into place.
final SpringDescription _kArriveSpring =
    SpringDescription.withDampingRatio(mass: 1, stiffness: 200, ratio: 0.58);

double _dotBackOut(double x, [double overshoot = 1.25]) {
  final t = _unitClamp(x) - 1.0;
  final s = 1.70158 * overshoot;
  return t * t * ((s + 1) * t + s) + 1;
}

/// One "layout moved" event. Every tile turns it into its own travel glide
/// that starts from where the tile used to be on screen.
class _Glide {
  const _Glide(
    this.id,
    this.active,
    this.pivot,
    this.before,
    this.after, {
    this.durationMs = _kGlideDurationMs,
    this.maxGapMs = 1200,
  });
  final int id;
  final int active;
  final int pivot;
  final double before;
  final double after;
  final int durationMs;
  final int maxGapMs;
}

// ---------------------------------------------------------------------------
// Display items (lines + interludes)
// ---------------------------------------------------------------------------

class _Item {
  const _Item.line(
    this.start,
    this.end,
    this.line, {
    this.right = false,
    this.center = false,
    this.backing = false,
    this.grouped = false,
    this.scrollAnchor,
  }) : interlude = false;
  const _Item.gap(this.start, this.end, {this.scrollAnchor})
    : interlude = true,
      line = null,
      right = false,
      center = true,
      backing = false,
      grouped = false;
  final bool interlude;
  final double start; // seconds
  final double end; // seconds
  final LyricLine? line;
  final bool right;
  final bool center;
  final bool backing;

  /// Part of a run of 2+ bracketed lines: shown like normal lyrics (always
  /// visible, no reveal / hide animation).
  final bool grouped;

  /// Scroll focus index of the parent lyric group so backing vocals / grouped
  /// phrases stay anchored without scrolling the lead line off-screen.
  final int? scrollAnchor;

  /// Only a SINGLE bracketed line (or the dots) opens / closes with animation.
  bool get collapsible => interlude || (backing && !grouped);
}

// ---------------------------------------------------------------------------
// LyricsView
// ---------------------------------------------------------------------------

class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.lines,
    required this.position,
    this.isPlaying = true,
    this.onSeek,
    this.initialOffsetMs = 0,
    this.onOffsetChanged,
    this.initialLang = LyricsLang.original,
    this.isSynced = true,
    this.onImmersiveChanged,
    this.immersiveListenable,
    this.onShareLyrics,
    this.open = true,
    this.revealAnimation,
  });

  final List<LyricLine> lines;
  final ValueListenable<Duration> position;
  final bool isPlaying;
  final ValueChanged<Duration>? onSeek;
  final int initialOffsetMs;
  final ValueChanged<int>? onOffsetChanged;
  final LyricsLang initialLang;
  final bool isSynced;
  final ValueChanged<bool>? onImmersiveChanged;
  final ValueListenable<bool>? immersiveListenable;
  final VoidCallback? onShareLyrics;
  final bool open;
  final Animation<double>? revealAnimation;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _step = kLyricsSyncStepMs;
  static const _maxOffset = kLyricsSyncMaxOffsetMs;

  final _scroll = ScrollController();
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_onFrame);

  /// Smoothed scroll velocity (-1..1) while the user drags / flings. Tiles use
  /// it for a soft elastic "stretch + trail" effect that relaxes on its own.
  final _scrollFx = ValueNotifier<double>(0);
  late final Ticker _fxTicker = createTicker(_onFxFrame);
  Duration _fxLast = Duration.zero;

  late final AnimationController _revealCtl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
    reverseDuration: const Duration(milliseconds: 520),
  );
  Animation<double> get _reveal => widget.revealAnimation ?? _revealCtl;

  final _glide = ValueNotifier<_Glide?>(null);
  int _glideId = 0;

  late List<_Item> _items;
  late List<GlobalKey> _keys;
  late String _sig;

  List<int> _dists = const [];

  late int _offsetMs = widget.initialOffsetMs;
  late LyricsLang _lang = widget.initialLang;

  int _active = -1;
  Set<int> _activeIndices = const {};
  bool _manual = false;
  bool _isAutoScrolling = false;
  Timer? _resume;

  late bool _immersive = widget.immersiveListenable?.value ?? false;
  Timer? _idle;
  int _pointers = 0;

  double _clockSampleSec = 0;
  final Stopwatch _clockWatch = Stopwatch();
  double _clockCorrectionSec = 0;

  bool _didFirstFollow = false;
  bool _appActive = true;

  bool get _hasTranslation =>
      widget.lines.any((l) => (l.translation ?? '').trim().isNotEmpty);

  static String _signature(List<LyricLine> l) => l.isEmpty
      ? '0'
      : '${l.length}|${l.first.start.inMilliseconds}|${l.first.text}|${l.last.text}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sig = _signature(widget.lines);
    _rebuildItems();
    widget.immersiveListenable?.addListener(_onExternalImmersive);
    if (widget.isSynced) {
      widget.position.addListener(_onPosition);
      _syncClockSample(
        _posSeconds(),
        advancing: widget.isPlaying,
        discontinuity: true,
      );
      _publish(_posSeconds());
      _syncTicker();
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    }
    if (widget.immersiveListenable == null) _armIdle();

    if (widget.revealAnimation == null && widget.open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealCtl.forward();
      });
    }
  }

  @override
  void didUpdateWidget(covariant LyricsView old) {
    super.didUpdateWidget(old);
    if (old.immersiveListenable != widget.immersiveListenable) {
      old.immersiveListenable?.removeListener(_onExternalImmersive);
      widget.immersiveListenable?.addListener(_onExternalImmersive);
      if (widget.immersiveListenable != null) {
        _idle?.cancel();
        _onExternalImmersive();
      } else {
        _armIdle();
      }
    }
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      if (widget.isSynced) widget.position.addListener(_onPosition);
    }
    final sig = _signature(widget.lines);
    if (sig != _sig || old.isSynced != widget.isSynced) {
      _sig = sig;
      _rebuildItems();
      _manual = false;
      _didFirstFollow = false;
      _syncClockSample(
        _posSeconds(),
        advancing: widget.isPlaying,
        discontinuity: true,
      );
      _publish(_posSeconds());
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    }
    if (old.isPlaying != widget.isPlaying) _syncTicker();

    if (old.open != widget.open && widget.revealAnimation == null) {
      widget.open ? _revealCtl.forward() : _revealCtl.reverse();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appActive == active) return;
    _appActive = active;
    if (!active && _fxTicker.isActive) {
      _fxTicker.stop();
    }
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.immersiveListenable?.removeListener(_onExternalImmersive);
    widget.position.removeListener(_onPosition);
    _clockWatch.stop();
    _ticker.dispose();
    _fxTicker.dispose();
    _revealCtl.dispose();
    _resume?.cancel();
    _idle?.cancel();
    _scroll.dispose();
    _clock.dispose();
    _scrollFx.dispose();
    _glide.dispose();
    super.dispose();
  }

  void _onExternalImmersive() {
    final v = widget.immersiveListenable?.value ?? false;
    _setImmersive(v);
  }

  // ----- scroll velocity effect -----

  // ignore: unused_element
  void _kickFx(double delta) {
    final v = (_scrollFx.value * 0.55 + (delta / 38) * 0.45)
        .clamp(-1.0, 1.0)
        .toDouble();
    _scrollFx.value = v;
    if (!_fxTicker.isActive) {
      _fxLast = Duration.zero;
      _fxTicker.start();
    }
  }

  void _onFxFrame(Duration e) {
    final dt = ((e - _fxLast).inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
    _fxLast = e;
    var v = _scrollFx.value * math.exp(-dt * 6.5);
    if (v.abs() < 0.004) {
      v = 0;
      _fxTicker.stop();
    }
    _scrollFx.value = v;
  }

  // ----- idle (hide controls after 3s without touch) -----

  void _setImmersive(bool v) {
    if (_immersive == v || !mounted) return;
    setState(() => _immersive = v);
    widget.onImmersiveChanged?.call(v);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow();
    });
  }

  void _armIdle() {
    if (widget.immersiveListenable != null) return;
    _idle?.cancel();
    _idle = Timer(_kIdleHide, () {
      if (mounted && _pointers == 0) _setImmersive(true);
    });
  }

  void _pointerDown() {
    _pointers++;
    _idle?.cancel();
    if (widget.immersiveListenable == null) _setImmersive(false);
  }

  void _pointerUp() {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers == 0) _armIdle();
  }

  // ----- items -----

  void _rebuildItems() {
    _active = -1;
    _activeIndices = const {};
    final L = widget.isSynced
        ? _spreadSimultaneous(widget.lines)
        : widget.lines;
    _keys = [];
    _items = [];
    if (!widget.isSynced) {
      for (final l in L) {
        final backing = _isBackingText(l.text);
        final center = _isCenterHook(l.text);
        _items.add(
          _Item.line(
            0,
            0,
            l,
            right: backing || _isRtl(l.text),
            center: center,
            backing: backing,
          ),
        );
      }
      _keys = List.generate(_items.length, (_) => GlobalKey());
      _computeDists();
      return;
    }
    double s(Duration d) => d.inMicroseconds / 1e6;

    double? knownEnd(LyricLine l) {
      if (l.end != null) return s(l.end!);
      final w = l.words;
      if (w != null && w.isNotEmpty) return s(w.last.end);
      return null;
    }

    final singers = <String>[];
    for (final l in L) {
      final sg = _normSinger(l.singer);
      if (sg != null && !_kGroupSingers.contains(sg) && !singers.contains(sg)) {
        singers.add(sg);
      }
    }
    final duet = singers.length >= 2;
    var lastRight = false;
    final flags = [
      for (final l in L) (l.isBacking == true) || _isBackingText(l.text),
    ];
    bool isGrouped(int i) =>
        flags[i] &&
        ((i > 0 && flags[i - 1]) || (i + 1 < flags.length && flags[i + 1]));

    int? lastLeadItemIdx;
    Object? lastGroupId;

    if (L.isNotEmpty && s(L.first.start) >= _kInterludeMin) {
      _items.add(_Item.gap(0, s(L.first.start), scrollAnchor: 0));
    }
    for (var i = 0; i < L.length; i++) {
      final start = s(L[i].start);
      final hasNext = i + 1 < L.length;
      final nextStart = hasNext ? s(L[i + 1].start) : start + 4;
      final known = knownEnd(L[i]);
      final end = known ?? math.min(nextStart, start + 7).toDouble();

      if (_isInstrumentalOrDots(L[i].text)) {
        final idx = _items.length;
        _items.add(
          _Item.gap(
            start,
            hasNext ? nextStart : math.max(start + 4.0, end),
            scrollAnchor: idx,
          ),
        );
        lastLeadItemIdx = null;
        lastGroupId = null;
        continue;
      }

      final backing = flags[i];
      final grouped = isGrouped(i);
      final sg = _normSinger(L[i].singer);
      bool center = false;
      bool right = false;

      if (backing) {
        right = true;
      } else if (_isCenterHook(L[i].text) ||
          (sg != null && _kGroupSingers.contains(sg))) {
        center = true;
      } else if (!duet) {
        right = _isRtl(L[i].text);
      } else if (sg == null) {
        right = lastRight;
      } else {
        right = singers.indexOf(sg) > 0;
      }
      if (duet && !backing && !center) lastRight = right;

      final thisIdx = _items.length;
      int scrollAnchor = thisIdx;
      if (backing && !grouped && lastLeadItemIdx != null) {
        final parent = _items[lastLeadItemIdx];
        if ((start - parent.end) <= 2.4) {
          scrollAnchor = parent.scrollAnchor ?? lastLeadItemIdx;
        }
      } else if (L[i].groupId != null &&
          L[i].groupId == lastGroupId &&
          lastLeadItemIdx != null) {
        scrollAnchor = _items[lastLeadItemIdx].scrollAnchor ?? lastLeadItemIdx;
      }
      if (!backing) {
        lastLeadItemIdx = thisIdx;
        lastGroupId = L[i].groupId;
      }

      _items.add(
        _Item.line(
          start,
          end,
          L[i],
          right: right,
          center: center,
          backing: backing,
          grouped: grouped,
          scrollAnchor: scrollAnchor,
        ),
      );

      if (known != null && hasNext && nextStart - known >= _kInterludeMin) {
        final gapIdx = _items.length;
        _items.add(_Item.gap(known, nextStart, scrollAnchor: gapIdx));
        lastLeadItemIdx = null;
        lastGroupId = null;
      }
    }
    _keys = List.generate(_items.length, (_) => GlobalKey());
    _computeDists();
  }

  // ----- smooth clock (PlaybackClock interpolation) -----

  double _posSeconds() => widget.position.value.inMicroseconds / 1e6;

  double _raw() {
    final elapsed = _clockWatch.elapsedMicroseconds / 1e6;
    final advancing = _ticker.isActive;
    return math.max(
      0.0,
      _clockSampleSec +
          (advancing ? elapsed : 0.0) +
          _clockCorrectionSec * (1.0 - _smoothUnit(elapsed / 0.160)),
    );
  }

  void _syncClockSample(
    double actualSec, {
    required bool advancing,
    bool discontinuity = false,
  }) {
    final delta = _raw() - actualSec;
    _clockCorrectionSec =
        (!discontinuity && advancing && _ticker.isActive && delta.abs() < 0.100)
        ? delta
        : 0.0;
    _clockSampleSec = math.max(0.0, actualSec);
    _clockWatch.reset();
    if (advancing) {
      _clockWatch.start();
    } else {
      _clockWatch.stop();
    }
  }

  void _syncTicker() {
    if (!widget.isSynced) return;
    final want = _appActive && widget.isPlaying;
    if (want && !_ticker.isActive) {
      _syncClockSample(_posSeconds(), advancing: true, discontinuity: true);
      _ticker.start();
    } else if (!want && _ticker.isActive) {
      _ticker.stop();
      _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
      _publish(_posSeconds());
    }
  }

  void _onPosition() {
    final pos = _posSeconds();
    if (_ticker.isActive) {
      _syncClockSample(pos, advancing: true, discontinuity: false);
    } else {
      _syncClockSample(pos, advancing: false, discontinuity: true);
      _publish(pos);
    }
  }

  void _onFrame(Duration elapsed) {
    _publish(_raw());
  }

  static bool _setEquals(Set<int> a, Set<int> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final v in a) {
      if (!b.contains(v)) return false;
    }
    return true;
  }

  Set<int> _computeActiveSet(double eff, int primaryActive) {
    if (!widget.isSynced || primaryActive < 0) return const {};
    final primaryItem = _items[primaryActive];
    final singleBackingFinished =
        primaryItem.backing &&
        !primaryItem.grouped &&
        primaryItem.end > primaryItem.start &&
        eff >= primaryItem.end - 0.001;
    final set = singleBackingFinished ? <int>{} : <int>{primaryActive};
    // Any non-interlude line whose [start, end) time span still contains `eff`
    // stays active so overlapping lines continue filling to their own end time
    // while the next line starts filling from its own start time.
    for (var k = 0; k < _items.length; k++) {
      final item = _items[k];
      if (item.interlude) continue;
      if (item.start <= eff && eff < item.end - 0.001) {
        set.add(k);
      }
    }
    return set;
  }

  void _publish(double raw) {
    final eff = raw + _offsetMs / 1000;
    _clock.value = eff;
    final i = _indexFor(eff);
    final nextSet = _computeActiveSet(eff, i);
    if (i != _active || !_setEquals(_activeIndices, nextSet)) {
      final activeMoved = i != _active;
      setState(() {
        _active = i;
        _activeIndices = nextSet;
        _computeDists();
      });
      if (activeMoved) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
      }
    }
  }

  int _indexFor(double eff) {
    if (!widget.isSynced) return -1;
    final n = _items.length;
    if (_active >= 0 &&
        _active < n &&
        _items[_active].start <= eff &&
        (_active + 1 >= n || _items[_active + 1].start > eff)) {
      return _active;
    }
    for (var i = n - 1; i >= 0; i--) {
      if (_items[i].start <= eff) return i;
    }
    return -1;
  }

  void _computeDists() {
    final n = _items.length;
    final d = List<int>.filled(n, 0);
    if (widget.isSynced) {
      var c = 0;
      for (var i = _active + 1; i < n; i++) {
        d[i] = 1 + c;
        if (!_items[i].collapsible) c++;
      }
      c = 0;
      for (var i = math.min(_active, n) - 1; i >= 0; i--) {
        d[i] = -(1 + c);
        if (!_items[i].collapsible) c++;
      }
    }
    _dists = d;
  }

  bool _isTileRevealed(int i) {
    final item = _items[i];
    if (!widget.isSynced || !item.collapsible) return true;
    if (_activeIndices.contains(i)) return true;
    if (item.backing && !item.grouped && i > 0) {
      if (_active == i - 1 || _activeIndices.contains(i - 1)) {
        return true;
      }
    }
    return false;
  }

  // ----- scrolling -----

  void _follow({bool forceAnimated = false}) {
    if (!widget.isSynced || !mounted || _manual || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final focusIdx = _active < 0
        ? -1
        : (_items[_active].scrollAnchor ?? _active).clamp(0, _items.length - 1);
    double target;
    if (focusIdx < 0) {
      target = 0;
    } else {
      final ro = _keys[focusIdx].currentContext?.findRenderObject();
      if (ro == null) return;
      final top = RenderAbstractViewport.of(
        ro,
      ).getOffsetToReveal(ro, 0.0).offset;
      target = top - pos.viewportDimension * _kAnchor;
    }
    target = target.clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
    final delta = target - pos.pixels;
    if (delta.abs() < 0.5) return;

    final reduce = MediaQuery.disableAnimationsOf(context);
    if ((!_didFirstFollow && !forceAnimated) || reduce) {
      _isAutoScrolling = true;
      _scroll.jumpTo(target);
      _didFirstFollow = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _isAutoScrolling = false;
      });
      return;
    }
    _didFirstFollow = true;

    var maxGapMs = 1200;
    if (_active >= 0) {
      final curStart = _items[_active].start;
      for (var k = _active + 1; k < _items.length; k++) {
        if (_items[k].interlude) continue;
        if ((_items[k].scrollAnchor ?? k) != focusIdx) {
          maxGapMs = ((_items[k].start - curStart) * 1000).round().clamp(
            240,
            2000,
          );
          break;
        }
      }
    }
    final durationMs = focusIdx <= 0 && !forceAnimated
        ? math.min(_kGlideFirstDurationMs, maxGapMs)
        : math.min(_kGlideDurationMs, maxGapMs);

    final vh = math.max(1.0, pos.viewportDimension);
    final shown = delta.clamp(-vh * 1.1, vh * 1.1).toDouble();
    _isAutoScrolling = true;
    _scroll.jumpTo(target);
    _glide.value = _Glide(
      ++_glideId,
      focusIdx,
      -1,
      shown,
      shown,
      durationMs: durationMs,
      maxGapMs: maxGapMs,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isAutoScrolling = false;
    });
  }

  /// Scroll anchoring. A bracket-line / dots tile that sits ABOVE the reading
  /// position grows or shrinks smoothly; every frame its size change is
  /// cancelled out by a matching scroll correction (applied during layout, so
  /// it lands in the very same frame). The line being read therefore never
  /// moves, and nothing ever jumps.
  void _onTileResize(int index, double delta, RenderBox box) {
    if (!_scroll.hasClients || !mounted || delta == 0) return;
    final pos = _scroll.position;

    var above = index < _active;
    if (_manual) {
      final vp = RenderAbstractViewport.maybeOf(box);
      above =
          vp != null &&
          box.attached &&
          vp.getOffsetToReveal(box, 0.0).offset <
              pos.pixels + pos.viewportDimension * _kAnchor;
    }
    if (!above) return;

    final np = math.max(pos.minScrollExtent, pos.pixels + delta);
    final corr = np - pos.pixels;
    if (corr != 0) pos.correctBy(corr);
  }

  // ----- offset / language -----

  void _changeOffset(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _offsetMs = (_offsetMs + delta).clamp(-_maxOffset, _maxOffset).toInt();
    });
    widget.onOffsetChanged?.call(_offsetMs);
    _publish(_raw());
  }

  void _resetOffset() {
    HapticFeedback.lightImpact();
    setState(() => _offsetMs = 0);
    widget.onOffsetChanged?.call(0);
    _publish(_raw());
  }

  void _onUserScrollEnd() {
    _resume?.cancel();
    _resume = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _manual = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow(forceAnimated: true);
      });
    });
  }

  String get _offsetLabel => formatLyricsOffsetLabel(_offsetMs);

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final showControls = _hasTranslation || widget.isSynced;

    return Material(
      type: MaterialType.transparency,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _pointerDown(),
        onPointerUp: (_) => _pointerUp(),
        onPointerCancel: (_) => _pointerUp(),
        child: Column(
          children: [
            if (showControls)
              AnimatedBuilder(
                animation: _reveal,
                builder: (context, child) {
                  final v = Curves.easeOut.transform(
                    _reveal.value.clamp(0.0, 1.0),
                  );
                  return Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(0, (v - 1) * 12),
                      child: child,
                    ),
                  );
                },
                child: ClipRect(
                  child: AnimatedAlign(
                    alignment: Alignment.topCenter,
                    heightFactor: _immersive ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 560),
                    curve: _immersive ? Curves.easeInOutCubic : _controlsSpring,
                    child: AnimatedOpacity(
                      opacity: _immersive ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      child: IgnorePointer(
                        ignoring: _immersive,
                        child: _Controls(
                          lang: _lang,
                          showLang: _hasTranslation,
                          showOffset: widget.isSynced,
                          offsetLabel: _offsetLabel,
                          offsetIsZero: _offsetMs == 0,
                          onLang: (l) {
                            HapticFeedback.selectionClick();
                            setState(() => _lang = l);
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => _follow(forceAnimated: true),
                            );
                          },
                          onMinus: () => _changeOffset(-_step),
                          onPlus: () => _changeOffset(_step),
                          onReset: _resetOffset,
                          onShareLyrics: widget.onShareLyrics,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x00000000),
                    Color(0xFF000000),
                    Color(0xFF000000),
                    Color(0x00000000),
                  ],
                  stops: [0, 0.025, 0.92, 1],
                ).createShader(r),
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (_isAutoScrolling) return false;

                    final isUserDrag =
                        (n is ScrollStartNotification &&
                            n.dragDetails != null) ||
                        (n is ScrollUpdateNotification &&
                            n.dragDetails != null) ||
                        (n is UserScrollNotification &&
                            n.direction != ScrollDirection.idle);

                    if (isUserDrag) {
                      _resume?.cancel();
                      if (!_manual) setState(() => _manual = true);
                    } else if (n is ScrollEndNotification &&
                        _manual &&
                        n.dragDetails == null) {
                      _onUserScrollEnd();
                    }
                    return false;
                  },
                  child: SingleChildScrollView(
                    controller: _scroll,
                    physics: const BouncingScrollPhysics(
                      decelerationRate: ScrollDecelerationRate.fast,
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    padding: EdgeInsets.only(top: 28, bottom: h * 0.45),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _items.length; i++)
                          _LineTile(
                            key: _keys[i],
                            item: _items[i],
                            index: i,
                            lang: _lang,
                            clock: _clock,
                            reveal: _reveal,
                            glide: _glide,
                            scrollFx: _scrollFx,
                            synced: widget.isSynced,
                            current:
                                widget.isSynced && _activeIndices.contains(i),
                            revealed: _isTileRevealed(i),
                            past:
                                widget.isSynced &&
                                !_activeIndices.contains(i) &&
                                i < _active,
                            dist: _dists[i],
                            manual: _manual,
                            onResize: _onTileResize,
                            onTap: () {
                              final line = _items[i].line;
                              if (!widget.isSynced || line == null) return;
                              HapticFeedback.selectionClick();
                              _resume?.cancel();
                              final seekMs = math.max(
                                0,
                                line.start.inMilliseconds - _offsetMs,
                              );
                              _syncClockSample(
                                seekMs / 1000.0,
                                advancing: widget.isPlaying,
                                discontinuity: true,
                              );
                              final effSeek = line.start.inMicroseconds / 1e6;
                              _clock.value = effSeek;
                              setState(() {
                                _manual = false;
                                _active = i;
                                _activeIndices = _computeActiveSet(effSeek, i);
                                _computeDists();
                              });
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _follow(forceAnimated: true);
                              });
                              widget.onSeek?.call(
                                Duration(milliseconds: seekMs),
                              );
                            },
                          ),
                      ],
                    ),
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

// ---------------------------------------------------------------------------
// Line tile
// ---------------------------------------------------------------------------

class _LineTile extends StatefulWidget {
  const _LineTile({
    super.key,
    required this.item,
    required this.index,
    required this.lang,
    required this.clock,
    required this.reveal,
    required this.glide,
    required this.scrollFx,
    required this.synced,
    required this.current,
    required this.revealed,
    required this.past,
    required this.dist,
    required this.manual,
    required this.onTap,
    required this.onResize,
  });

  final _Item item;
  final int index;
  final LyricsLang lang;
  final ValueListenable<double> clock;
  final Animation<double> reveal;
  final ValueListenable<_Glide?> glide;
  final ValueListenable<double> scrollFx;
  final bool synced, current, revealed, past, manual;
  final int dist;
  final VoidCallback onTap;
  final void Function(int index, double delta, RenderBox box) onResize;

  @override
  State<_LineTile> createState() => _LineTileState();
}

class _LineTileState extends State<_LineTile> with TickerProviderStateMixin {
  late final AnimationController _d; // depth spring 0 -> 1
  late final AnimationController _pop; // collapsible pop in/out
  late final AnimationController _g; // waterfall glide
  late final AnimationController _sz; // collapsible height 0..1
  late final AnimationController _arrive; // line becomes active
  late final CurvedAnimation _popCurve;
  late final CurvedAnimation _szCurve;

  late _Depth _from, _to;
  bool _ready = false;
  bool _pressed = false;
  double _gFrom = 0;
  Timer? _dt, _glideT, _pressT;

  @override
  void initState() {
    super.initState();
    _d = AnimationController.unbounded(vsync: this, value: 1);
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      reverseDuration: const Duration(milliseconds: 480),
    );
    _popCurve = CurvedAnimation(
      parent: _pop,
      curve: _openSpring,
      reverseCurve: _closeSpring.flipped,
    );
    _sz = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      reverseDuration: const Duration(milliseconds: 520),
    );
    _szCurve = CurvedAnimation(
      parent: _sz,
      curve: _openSpring,
      reverseCurve: _closeSpring.flipped,
    );
    _g = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _kGlideDurationMs),
      value: 1,
    );
    _arrive = AnimationController.unbounded(vsync: this, value: 1);
    widget.glide.addListener(_onGlide);
  }

  bool get _collapsible => widget.synced && widget.item.collapsible;

  _Depth get _cur => _Depth.lerp(_from, _to, _d.value);

  bool get _reduce => MediaQuery.disableAnimationsOf(context);

  /// Spring `c` to `to`, keeping whatever velocity it currently has.
  void _spring(AnimationController c, SpringDescription s, double to) {
    if (_reduce) {
      c.stop();
      c.value = to;
      return;
    }
    final v = c.isAnimating ? c.velocity : 0.0;
    c.animateWith(SpringSimulation(s, c.value, to, v));
  }

  _Depth _target() => (_collapsible && !widget.revealed)
      ? const _Depth(1, 0, 1)
      : _depthFor(
          widget.dist,
          widget.current,
          widget.manual,
          !widget.synced,
          _reduce,
        );

  int get _waterfall => (!widget.current && widget.dist > 0 && !widget.manual)
      ? math.min(widget.dist, _kGlideMaxLines) * _kGlideStaggerMs
      : 0;

  double get _glideY =>
      _gFrom * (1 - _glideSpring.transform(_g.value.clamp(0.0, 1.0)));

  double _revealP() {
    final v = widget.reveal.value;
    if (v >= 1.0) return 1.0;
    if (v <= 0.0) return 0.0;
    if (_reduce) return v;
    final rank = widget.synced
        ? (widget.dist + 3).clamp(0, 11)
        : math.min(widget.index, 11);
    final begin = rank / 11 * 0.45;
    final local = ((v - begin) / 0.55).clamp(0.0, 1.0).toDouble();
    return widget.reveal.status == AnimationStatus.reverse
        ? Curves.easeInOutCubic.transform(local)
        : _revealSpring.transform(local);
  }

  void _onGlide() {
    final g = widget.glide.value;
    if (g == null || !mounted) return;
    if (widget.index == g.pivot) return;
    final rel = widget.index - g.active;
    if (rel.abs() > _kGlideRange) return;
    final d = widget.index < g.pivot ? g.before : g.after;
    if (d.abs() < 0.5) return;
    _gFrom = _glideY + d;
    _g.value = 0;
    _glideT?.cancel();
    final rawLag = rel > 0
        ? math.min(rel, _kGlideMaxLines) * _kGlideStaggerMs
        : 0;
    final lag = _reduce ? 0 : math.min(rawLag, (g.maxGapMs * 0.18).round());
    final spanMs = _reduce
        ? 0
        : math.max(180, math.min(g.durationMs, g.maxGapMs - lag));
    _g.duration = Duration(milliseconds: spanMs);
    if (lag == 0) {
      _g.forward(from: 0);
    } else {
      _glideT = Timer(Duration(milliseconds: lag), () {
        if (mounted) _g.forward(from: 0);
      });
    }
  }

  void _setPressed(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  void _releasePressed() {
    _pressT?.cancel();
    _pressT = Timer(const Duration(milliseconds: 160), () {
      if (mounted) _setPressed(false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      _from = _to = _target();
      _d.value = 1;
      final show = !_collapsible || widget.revealed;
      _pop.value = show ? 1 : 0;
      _sz.value = show ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant _LineTile old) {
    super.didUpdateWidget(old);

    // A line becoming the active line springs up into place.
    if (!widget.item.interlude && widget.current && !old.current) {
      _arrive.stop();
      _arrive.value = 0;
      _spring(_arrive, _kArriveSpring, 1);
    }

    if (_collapsible) {
      if (widget.revealed && !old.revealed) {
        _pop.forward();
        _sz.forward();
      } else if (!widget.revealed && old.revealed) {
        _pop.reverse();
        _sz.reverse(); // parent keeps the scroll anchored
      }
    }

    final nt = _target();
    if (nt != _to) {
      _from = _cur;
      _to = nt;
      _d.stop();
      _d.value = 0;
      _dt?.cancel();
      if (widget.manual) {
        _d.animateTo(
          1,
          duration: Duration(milliseconds: _reduce ? 0 : 260),
          curve: Curves.easeOutCubic,
        );
      } else if (_waterfall == 0) {
        _spring(_d, _kDepthSpring, 1);
      } else {
        _dt = Timer(Duration(milliseconds: _reduce ? 0 : _waterfall), () {
          if (mounted) _spring(_d, _kDepthSpring, 1);
        });
      }
    }
  }

  @override
  void dispose() {
    widget.glide.removeListener(_onGlide);
    _dt?.cancel();
    _glideT?.cancel();
    _pressT?.cancel();
    _d.dispose();
    _popCurve.dispose();
    _szCurve.dispose();
    _pop.dispose();
    _sz.dispose();
    _g.dispose();
    _arrive.dispose();
    super.dispose();
  }

  /// Lightweight pass-through: avoids expensive render-tree traversal during scroll.
  Widget _scrollFxWrap(Widget child, Alignment alignment) {
    return child;
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final line = it.line;
    final backing = it.backing;

    String main = '';
    String? sub;
    var words = line?.words;
    if (line != null) {
      final tr = (line.translation ?? '').trim();
      switch (widget.lang) {
        case LyricsLang.original:
          main = line.text;
        case LyricsLang.english:
          main = tr.isNotEmpty ? tr : line.text;
          words = null;
        case LyricsLang.both:
          main = line.text;
          sub = tr.isNotEmpty ? tr : null;
      }
    }
    main = _formatLyricCasing(main);
    if (sub != null) {
      sub = _formatLyricCasing(sub);
    }

    if (words != null && words.isNotEmpty) {
      final cleanedWords = <LyricWord>[];
      for (final w in words) {
        final cleanText = w.text
            .replaceAll(_tagRe, '')
            .replaceAll(RegExp(r'[\(\)\[\]\{\}]'), '')
            .trim();
        if (cleanText.isNotEmpty) {
          cleanedWords.add(
            LyricWord(text: cleanText, start: w.start, end: w.end),
          );
        }
      }
      words = cleanedWords;
    }

    final isCenter = it.interlude || it.center || _isInstrumentalOrDots(main);
    final right = it.right && !isCenter;
    Widget content;
    if (it.interlude) {
      content = Center(
        child: _Dots(clock: widget.clock, start: it.start, end: it.end),
      );
    } else {
      content = Column(
        crossAxisAlignment: isCenter
            ? CrossAxisAlignment.center
            : (right ? CrossAxisAlignment.end : CrossAxisAlignment.start),
        children: [
          _WordLine(
            text: main,
            words: words,
            start: it.start,
            end: it.end,
            clock: widget.clock,
            current: widget.current,
            past: widget.past,
            plain: !widget.synced,
            maxLines: sub != null ? 1 : 2,
            backing: backing,
            right: right,
            center: isCenter,
          ),
          if (sub != null) ...[
            const SizedBox(height: 5),
            Align(
              alignment: isCenter
                  ? Alignment.center
                  : (right ? Alignment.centerRight : Alignment.centerLeft),
              child: Text(
                sub,
                textDirection: _isRtl(sub)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                textAlign: isCenter
                    ? TextAlign.center
                    : (right ? TextAlign.right : TextAlign.left),
                style: _sfStyle(
                  size: 18,
                  weight: FontWeight.w700,
                  height: _hasComplexScript(sub) ? 1.32 : 1.2,
                  letterSpacing: _isRtl(sub)
                      ? 0.0
                      : (_hasComplexScript(sub) ? 0.35 : 0.55),
                  color: Colors.white.withValues(
                    alpha: widget.current ? 0.85 : 0.6,
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    }

    final alignment = isCenter
        ? Alignment.center
        : (right ? Alignment.centerRight : Alignment.centerLeft);
    final interactive = widget.synced && widget.item.line != null;

    final inner = RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_d, _pop, _arrive]),
        child: content,
        builder: (context, child) {
          final dp = _cur;
          final isBackingTile = _collapsible && !it.interlude;
          final pv = _collapsible ? _popCurve.value : 1.0;
          final popScale = isBackingTile ? 0.88 + 0.12 * pv : 1.0;
          final popOpacity = _collapsible ? pv.clamp(0.0, 1.0) : 1.0;
          final popSlide = isBackingTile ? (1.0 - pv) * 12.0 : 0.0;

          // Line becoming active: subtle scale settle without vertical jump.
          final ar = it.interlude ? 1.0 : _arrive.value.clamp(0.0, 1.0);
          final arriveScale = 0.985 + 0.015 * ar;

          final Widget w = Opacity(
            opacity: (dp.o * popOpacity).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, popSlide),
              child: Transform.scale(
                scale: dp.s * popScale * arriveScale,
                alignment: alignment,
                child: child,
              ),
            ),
          );

          // Align lyrics left edge with the docked top-left artwork (24px = 12px margin + 12px padding).
          const outerH = 12.0;
          final tile = AnimatedScale(
            scale: _pressed ? 0.975 : 1.0,
            duration: Duration(milliseconds: _pressed ? 120 : 460),
            curve: _pressed ? Curves.easeOutCubic : _popSpring,
            alignment: alignment,
            child: AnimatedContainer(
              duration: Duration(milliseconds: _pressed ? 90 : 320),
              curve: Curves.easeOutCubic,
              margin: EdgeInsets.symmetric(horizontal: outerH, vertical: 7),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: _pressed ? 0.14 : 0.0),
                borderRadius: BorderRadius.circular(18),
              ),
              child: w,
            ),
          );

          if (!interactive) return tile;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) {
              _pressT?.cancel();
              _setPressed(true);
            },
            onTapUp: (_) => _releasePressed(),
            onTapCancel: () => _setPressed(false),
            onTap: widget.onTap,
            child: tile,
          );
        },
      ),
    );

    final body = AnimatedBuilder(
      animation: Listenable.merge([_g, widget.reveal]),
      child: inner,
      builder: (context, child) {
        final p = _revealP();
        return Opacity(
          opacity: p.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, _glideY + (1 - p) * 56),
            child: Transform.scale(
              scale: 0.94 + 0.06 * p,
              alignment: alignment,
              child: child,
            ),
          ),
        );
      },
    );

    if (!_collapsible) return _scrollFxWrap(body, alignment);

    return _scrollFxWrap(
      _SizeProbe(
        onChange: (box, delta) => widget.onResize(widget.index, delta, box),
        child: AnimatedBuilder(
          animation: _szCurve,
          child: body,
          builder: (context, child) {
            final f = _szCurve.value.clamp(0.0, 1.0).toDouble();
            // Fully closed and not revealed: take no space and build nothing.
            if (f <= 0.001 && !widget.revealed) {
              return const SizedBox(width: double.infinity, height: 0);
            }
            return ClipRect(
              clipBehavior: f < 0.999 ? Clip.hardEdge : Clip.none,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: f,
                child: child,
              ),
            );
          },
        ),
      ),
      alignment,
    );
  }
}

/// Reports height changes of its child right after layout (same frame), so the
/// list can cancel them with a scroll correction.
class _SizeProbe extends SingleChildRenderObjectWidget {
  const _SizeProbe({required this.onChange, super.child});
  final void Function(RenderBox box, double delta) onChange;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeProbe(onChange);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSizeProbe renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _RenderSizeProbe extends RenderProxyBox {
  _RenderSizeProbe(this.onChange);
  void Function(RenderBox box, double delta) onChange;
  double? _old;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    final o = _old;
    _old = h;
    if (o != null && (h - o).abs() > 0.01) onChange(this, h - o);
  }
}

// ---------------------------------------------------------------------------
// Word-by-word highlight + held-syllable wave/pop/glow renderer
// ---------------------------------------------------------------------------

class _CharSlice {
  const _CharSlice(this.left, this.right, this.fraction);
  final double left;
  final double right;
  final double fraction;
}

class _WordShape {
  _WordShape({
    required this.text,
    required this.em,
    required this.accent,
    required this.rtl,
    required this.ink,
    required this.idleActive,
    required this.idlePast,
    required this.sung,
  }) : width = ink.width,
       height = ink.height {
    // Pre-slice held non-cursive words along grapheme cluster bounds (keeping
    // Indic vowel signs attached cleanly to their base consonant).
    // Limit wave effect to <= 5 letters for English, <= 4 letters for other languages.
    final letterCount = text.characters
        .where((c) => !RegExp(r'^[\s\p{P}\p{S}]+$', unicode: true).hasMatch(c))
        .length;
    final isOtherLang = text.runes.any((r) => r > 0x7F);
    final maxWaveLetters = isOtherLang ? 4 : 5;
    if (accent > 0 &&
        letterCount <= maxWaveLetters &&
        !_hasCursiveScript(text)) {
      final raw = <({int idx, double l, double r})>[];
      var idx = 0;
      var offset = 0;
      for (final cluster in text.characters) {
        final end = offset + cluster.length;
        final boxes = ink.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: end),
        );
        if (boxes.isNotEmpty) {
          final l = boxes.map((b) => b.left).reduce(math.min);
          final r = boxes.map((b) => b.right).reduce(math.max);
          if (r > l + 0.05) {
            raw.add((idx: idx, l: l.clamp(0.0, width), r: r.clamp(0.0, width)));
          }
        }
        offset = end;
        idx++;
      }
      if (raw.length > 1) {
        // Compute tight, non-overlapping visual slices while keeping singing
        // order (logical grapheme index) for staggered wave timing.
        final sorted = [...raw]..sort((a, b) => a.l.compareTo(b.l));
        final denom = math.max(1, idx - 1);
        for (var k = 0; k < sorted.length; k++) {
          final cur = sorted[k];
          final clipL = k == 0 ? 0.0 : (sorted[k - 1].r + cur.l) * 0.5;
          final clipR = k == sorted.length - 1
              ? width
              : (cur.r + sorted[k + 1].l) * 0.5;
          pieces.add(
            _CharSlice(clipL, math.max(clipL + 0.5, clipR), cur.idx / denom),
          );
        }
      }
    }
  }

  final String text;
  final double em;
  final double accent;
  final bool rtl;
  final TextPainter ink;
  final TextPainter idleActive;
  final TextPainter idlePast;
  final TextPainter sung;
  final double width;
  final double height;
  final List<_CharSlice> pieces = [];

  void dispose() {
    ink.dispose();
    idleActive.dispose();
    idlePast.dispose();
    sung.dispose();
  }
}

class _Layout {
  _Layout(
    this.fs,
    this.tokens,
    this.s,
    this.e,
    this.accents,
    this.newLines,
    this.wordRtl,
    this.runs,
    this.shapes,
  );
  final double fs;
  final List<String> tokens;
  final List<double> s;
  final List<double> e;
  final List<double> accents;
  final List<bool> newLines;
  final List<bool> wordRtl;
  final List<({bool rtl, bool joined, List<int> indices})> runs;
  final List<_WordShape> shapes;

  void dispose() {
    for (final sh in shapes) {
      sh.dispose();
    }
  }
}

class _WordLine extends StatefulWidget {
  const _WordLine({
    required this.text,
    required this.words,
    required this.start,
    required this.end,
    required this.clock,
    required this.current,
    required this.past,
    required this.plain,
    required this.maxLines,
    required this.backing,
    required this.right,
    this.center = false,
    this.fontSizeOverride,
    this.singleRow = false,
  });

  final String text;
  final List<LyricWord>? words;
  final double start, end;
  final ValueListenable<double> clock;
  final bool current, past, plain, backing, right, center;
  final int maxLines;
  final double? fontSizeOverride;
  final bool singleRow;

  @override
  State<_WordLine> createState() => _WordLineState();
}

class _WordLineState extends State<_WordLine>
    with SingleTickerProviderStateMixin {
  _Layout? _lay;
  double _layW = -1;
  String _layText = '';
  int _layLines = 0;
  double? _layFs;
  bool _laySingleRow = false;
  TextScaler _layScaler = TextScaler.noScaling;

  late final AnimationController _settle;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
      value: 0,
    );
  }

  /// SF Pro only. Slightly bolder display weight with comfortable letter
  /// spacing (disabled for RTL cursive scripts so Arabic glyphs stay joined).
  TextStyle _style(double fs, Color c, List<Shadow>? shadows) {
    final complex = _hasComplexScript(widget.text);
    return _sfStyle(
      size: fs,
      color: c,
      weight: _kLyricWeight,
      height: complex ? 1.3 : _kLineHeight,
      letterSpacing: 0.0,
      shadows: shadows,
    );
  }

  _Layout _layout(double maxW, TextScaler scaler) {
    if (_lay != null &&
        _layW == maxW &&
        _layText == widget.text &&
        _layLines == widget.maxLines &&
        _layFs == widget.fontSizeOverride &&
        _laySingleRow == widget.singleRow &&
        _layScaler == scaler) {
      return _lay!;
    }
    _lay?.dispose();
    _lay = null;
    _layFs = widget.fontSizeOverride;
    _laySingleRow = widget.singleRow;

    final rawTokens =
        widget.text.split(' ').where((t) => t.isNotEmpty).toList();
    final rawN = rawTokens.length;

    // Strict uniform sizing: exactly ONE size for normal lyrics,
    // and exactly ONE size for () bracketed lyrics (unless caption override is set).
    final double fs =
        widget.fontSizeOverride ??
        (widget.backing ? kBracketedLyricFontSize : kNormalLyricFontSize);

    // ---- word timings: ALWAYS ordered first word -> last word ----
    final rawS = List<double>.filled(rawN, 0);
    final rawE = List<double>.filled(rawN, 0);
    final rawAccents = List<double>.filled(rawN, 0);
    final rawNewLines = List<bool>.filled(rawN, false);
    final lineStart = widget.start;
    final lineEnd = widget.end;
    final rawChars = rawTokens.fold<int>(0, (a, t) => a + t.characters.length);

    void proportional(double a, double b) {
      var acc = 0;
      for (var i = 0; i < rawN; i++) {
        rawS[i] = a + (acc / math.max(1, rawChars)) * (b - a);
        acc += rawTokens[i].characters.length;
        rawE[i] = a + (acc / math.max(1, rawChars)) * (b - a);
      }
    }

    var done = false;
    var hasExactWordCount = false;
    final ws = widget.words;
    if (ws != null && ws.isNotEmpty && rawN > 0) {
      final w0 = ws.first.start.inMicroseconds / 1e6;
      final w1 = math.max(w0 + 0.5, ws.last.end.inMicroseconds / 1e6);
      // Word times must sit near the line (guards against relative / zero
      // timestamps that would make every word fill at the same moment).
      if ((w0 - lineStart).abs() <= 3.0) {
        if (ws.length == rawN) {
          var ok = true;
          for (var i = 0; i < rawN; i++) {
            rawS[i] = ws[i].start.inMicroseconds / 1e6;
            rawE[i] = math.max(
              rawS[i] + 0.05,
              ws[i].end.inMicroseconds / 1e6,
            );
            rawNewLines[i] = ws[i].newLine;
            if (i > 0 && rawS[i] < rawS[i - 1] - 0.001) ok = false;
          }
          // Degenerate timings (all words at ~the same time) are rejected.
          if (rawN > 1 && (rawS[rawN - 1] - rawS[0]) < 0.05 * (rawN - 1)) {
            ok = false;
          }
          done = ok;
          hasExactWordCount = ok;
        } else {
          proportional(w0, w1);
          done = true;
        }
      }
    }
    if (!done) {
      final b = (lineEnd - lineStart >= 0.5)
          ? lineEnd
          : lineStart + math.max(1.2, rawChars * 0.075);
      proportional(lineStart, b);
    }

    for (var i = 0; i < rawN; i++) {
      if (hasExactWordCount && ws != null) {
        rawAccents[i] = ws[i].resolveAccent(
          explicitWordTiming: true,
          wordCount: rawN,
          isLastWord: i == rawN - 1,
        );
      } else {
        rawAccents[i] = LyricWord(
          text: rawTokens[i],
          start: Duration(microseconds: (rawS[i] * 1e6).round()),
          end: Duration(microseconds: (rawE[i] * 1e6).round()),
        ).resolveAccent(
          explicitWordTiming: false,
          wordCount: rawN,
          isLastWord: i == rawN - 1,
        );
      }
    }

    // Wrap long hyphenated or unspaced tokens (e.g. "நி-சா-நி-சா-...") cleanly
    // so they never extend outside the viewport width when active.
    final lineRtl = _isRtl(widget.text);
    double measureWidth(String tok) {
      final wRtl = _strongTokenDirection(tok) ?? lineRtl;
      final tp = TextPainter(
        text: TextSpan(text: tok, style: _style(fs, Colors.white, null)),
        textDirection: wRtl ? TextDirection.rtl : TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final w = tp.width;
      tp.dispose();
      return w;
    }

    final tokens = <String>[];
    final s = <double>[];
    final e = <double>[];
    final accents = <double>[];
    final newLines = <bool>[];
    final joinPrev = <bool>[];

    final maxTokenW =
        (!widget.singleRow && maxW.isFinite && maxW > 24.0)
        ? maxW * 0.94
        : double.infinity;

    for (var idx = 0; idx < rawN; idx++) {
      final tok = rawTokens[idx];
      if (!maxTokenW.isFinite || measureWidth(tok) <= maxTokenW) {
        tokens.add(tok);
        s.add(rawS[idx]);
        e.add(rawE[idx]);
        accents.add(rawAccents[idx]);
        newLines.add(rawNewLines[idx]);
        joinPrev.add(false);
        continue;
      }

      // Split at hyphens/slashes first keeping separator attached to left piece.
      final sepMatches = RegExp(r'[^\-–—/|]+[\-–—/|]*').allMatches(tok);
      final rawPieces = <String>[
        for (final m in sepMatches)
          if (m.group(0)!.isNotEmpty) m.group(0)!,
      ];
      if (rawPieces.isEmpty) rawPieces.add(tok);

      final pieces = <String>[];
      for (final p in rawPieces) {
        if (measureWidth(p) <= maxTokenW) {
          pieces.add(p);
        } else {
          // Break single mega-long unhyphenated token at grapheme boundaries.
          final charsIt = p.characters.toList();
          var buf = '';
          for (final ch in charsIt) {
            final cand = '$buf$ch';
            if (buf.isNotEmpty && measureWidth(cand) > maxTokenW) {
              pieces.add(buf);
              buf = ch;
            } else {
              buf = cand;
            }
          }
          if (buf.isNotEmpty) pieces.add(buf);
        }
      }

      final totalLen = math.max(
        1,
        pieces.fold<int>(0, (sum, p) => sum + p.characters.length),
      );
      final t0 = rawS[idx];
      final span = math.max(0.05, rawE[idx] - t0);
      var accLen = 0;
      for (var pIdx = 0; pIdx < pieces.length; pIdx++) {
        final piece = pieces[pIdx];
        final pLen = piece.characters.length;
        final ps = t0 + (accLen / totalLen) * span;
        accLen += pLen;
        final pe = math.max(ps + 0.03, t0 + (accLen / totalLen) * span);
        tokens.add(piece);
        s.add(ps);
        e.add(pe);
        accents.add(pIdx == pieces.length - 1 ? rawAccents[idx] : 0.0);
        newLines.add(pIdx == 0 ? rawNewLines[idx] : false);
        joinPrev.add(pIdx > 0);
      }
    }

    final n = tokens.length;

    // Measure and cache shaped TextPainters per token + BiDi / joined runs.
    final wordRtl = <bool>[];
    final tokenWidths = <double>[];
    final shapes = <_WordShape>[];
    final gapW = fs * _kWordGap;
    final sungColor = widget.backing ? const Color(0xEBFFFFFF) : Colors.white;
    for (var i = 0; i < n; i++) {
      final token = tokens[i];
      final wRtl = _strongTokenDirection(token) ?? lineRtl;
      final dir = wRtl ? TextDirection.rtl : TextDirection.ltr;
      wordRtl.add(wRtl);

      TextPainter makeTp(Color c) => TextPainter(
        text: TextSpan(text: token, style: _style(fs, c, null)),
        textDirection: dir,
        textScaler: scaler,
      )..layout();

      final ink = makeTp(Colors.white);
      final idleActive = makeTp(_Word._dimActive);
      final idlePast = makeTp(_Word._dim);
      final sung = makeTp(sungColor);
      tokenWidths.add(ink.width);
      shapes.add(
        _WordShape(
          text: token,
          em: fs,
          accent: accents[i],
          rtl: wRtl,
          ink: ink,
          idleActive: idleActive,
          idlePast: idlePast,
          sung: sung,
        ),
      );
    }

    final runs = <({bool rtl, bool joined, List<int> indices})>[];
    var i = 0;
    while (i < n) {
      final wRtl = wordRtl[i];
      if (wRtl == lineRtl) {
        if (i + 1 < n && joinPrev[i + 1] && wordRtl[i + 1] == wRtl && !newLines[i + 1]) {
          final group = <int>[i];
          var widthAcc = tokenWidths[i];
          var j = i + 1;
          while (j < n && joinPrev[j] && wordRtl[j] == wRtl && !newLines[j]) {
            final nextWidth = widthAcc + tokenWidths[j];
            if (maxW.isFinite && maxW > 0 && nextWidth > maxW * 0.96) break;
            group.add(j);
            widthAcc = nextWidth;
            j++;
          }
          runs.add((rtl: wRtl, joined: true, indices: group));
          i = j;
        } else {
          runs.add((rtl: wRtl, joined: false, indices: [i]));
          i++;
        }
      } else {
        final group = <int>[i];
        var widthAcc = tokenWidths[i];
        var j = i + 1;
        while (j < n && wordRtl[j] == wRtl && !newLines[j]) {
          final spacing = joinPrev[j] ? 0.0 : gapW;
          final nextWidth = widthAcc + spacing + tokenWidths[j];
          if (maxW.isFinite && maxW > 0 && nextWidth > maxW * 0.92) break;
          group.add(j);
          widthAcc = nextWidth;
          j++;
        }
        runs.add((rtl: wRtl, joined: false, indices: group));
        i = j;
      }
    }

    _layW = maxW;
    _layText = widget.text;
    _layLines = widget.maxLines;
    _layScaler = scaler;
    return _lay = _Layout(
      fs,
      tokens,
      s,
      e,
      accents,
      newLines,
      wordRtl,
      runs,
      shapes,
    );
  }

  @override
  void didUpdateWidget(covariant _WordLine old) {
    super.didUpdateWidget(old);
    if (old.start != widget.start ||
        old.end != widget.end ||
        old.words != widget.words ||
        old.backing != widget.backing ||
        old.text != widget.text) {
      _lay?.dispose();
      _lay = null;
    }
    if (old.current && !widget.current && widget.past && !widget.plain) {
      _settle.value = 1;
      _settle.reverse();
    } else if (widget.current) {
      _settle.value = 0;
    }
  }

  @override
  void dispose() {
    _lay?.dispose();
    _lay = null;
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final lineRtl = _isRtl(widget.text);
    return LayoutBuilder(
      builder: (context, cons) {
        final lay = _layout(cons.maxWidth, scaler);
        Widget wrap(double? t, double settle) {
          final children = <Widget>[];
          final maxChildW =
              (!widget.singleRow && cons.maxWidth.isFinite && cons.maxWidth > 0)
              ? cons.maxWidth
              : double.infinity;
          Widget clampWidth(Widget child) {
            if (!maxChildW.isFinite) return child;
            return ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxChildW),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: widget.center
                    ? Alignment.center
                    : ((widget.right != lineRtl)
                          ? Alignment.centerRight
                          : Alignment.centerLeft),
                child: child,
              ),
            );
          }

          for (final run in lay.runs) {
            final firstIdx = run.indices.first;
            if (!widget.singleRow && firstIdx > 0 && lay.newLines[firstIdx]) {
              children.add(const SizedBox(width: double.infinity, height: 0));
            }
            if (run.indices.length == 1) {
              children.add(
                clampWidth(_buildWord(lay, firstIdx, t, reduce, settle)),
              );
            } else {
              children.add(
                clampWidth(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    textDirection: run.rtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var r = 0; r < run.indices.length; r++) ...[
                        if (r > 0 && !run.joined)
                          SizedBox(width: lay.fs * _kWordGap),
                        _buildWord(lay, run.indices[r], t, reduce, settle),
                      ],
                    ],
                  ),
                ),
              );
            }
          }
          if (widget.singleRow) {
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: lineRtl ? TextDirection.rtl : TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var k = 0; k < children.length; k++) ...[
                    if (k > 0) SizedBox(width: lay.fs * _kWordGap),
                    children[k],
                  ],
                ],
              ),
            );
          }
          return Wrap(
            textDirection: lineRtl ? TextDirection.rtl : TextDirection.ltr,
            verticalDirection: VerticalDirection.down,
            alignment: widget.center
                ? WrapAlignment.center
                : ((widget.right != lineRtl)
                      ? WrapAlignment.end
                      : WrapAlignment.start),
            spacing: lay.fs * _kWordGap,
            runSpacing: lay.fs * 0.04,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: children,
          );
        }

        if (widget.current && !widget.plain) {
          return ValueListenableBuilder<double>(
            valueListenable: widget.clock,
            builder: (_, t, _) => wrap(t, 1),
          );
        }
        if (widget.past && !widget.plain) {
          if (_settle.isDismissed) return wrap(null, 0);
          return AnimatedBuilder(
            animation: _settle,
            builder: (context, _) => wrap(null, _settle.value),
          );
        }
        return wrap(null, 1);
      },
    );
  }

  Widget _buildWord(_Layout lay, int i, double? t, bool reduce, double settle) {
    final start = lay.s[i];
    final end = lay.e[i];
    final duration = math.max(0.05, end - start);
    final accent = lay.accents[i];

    final double raw;
    final double age;
    if (widget.plain) {
      raw = 2.0;
      age = duration;
    } else if (t == null) {
      raw = -1.0;
      age = 0.0;
    } else if (t < start) {
      raw = (t - start) / duration; // < 0
      age = 0.0;
    } else if (t >= end) {
      raw = 1.0 + (t - end) * 2.2;
      age = t - start;
    } else {
      age = t - start;
      raw = age / duration;
    }

    final hold = (widget.past && !widget.plain)
        ? Curves.easeOut.transform(settle.clamp(0.0, 1.0))
        : 0.0;

    // Leading-head glow + smoothly decaying tail across filled words so tests
    // and static semantics reflect glow intensity while CustomPaint renders Blur.
    var glow = 0.0;
    var tailGlow = 0.0;
    if (!widget.plain && !reduce) {
      if (widget.current && t != null) {
        final cp = raw.clamp(0.0, 1.0).toDouble();
        if (raw >= -0.05 && raw <= 1.05) {
          final entry = ((raw + 0.05) / 0.20).clamp(0.0, 1.0).toDouble();
          final frontCurve = math.sin(
            math.pi * ((raw + 0.05) / 1.10).clamp(0.0, 1.0),
          );
          glow = math.max(0.78 * entry * (0.45 + 0.55 * frontCurve), 0.50 * cp);
          tailGlow = (glow * 0.38).clamp(0.0, 1.0).toDouble();
        } else if (raw > 1.05) {
          final tailDist = raw - 1.05;
          glow = (0.58 * math.exp(-tailDist * 0.70)).clamp(0.0, 1.0).toDouble();
          tailGlow = (glow * 0.72).clamp(0.0, 1.0).toDouble();
        }
      } else if (widget.past) {
        glow = 0.14 * hold;
        tailGlow = glow * 0.6;
      }
    }

    return _Word(
      text: lay.tokens[i],
      fs: lay.fs,
      style: _style,
      shape: lay.shapes[i],
      p: raw.clamp(0.0, 1.0).toDouble(),
      age: age,
      duration: duration,
      accent: accent,
      rtl: lay.wordRtl[i],
      hold: hold,
      bright: widget.current && !widget.plain,
      past: widget.past && !widget.plain,
      plain: widget.plain,
      backing: widget.backing,
      reduce: reduce,
      glow: glow.clamp(0.0, 1.0).toDouble(),
      tailGlow: tailGlow.clamp(0.0, 1.0).toDouble(),
    );
  }
}

/// One word: dim base, exact-timed soft-edged horizontal highlight (capable of
/// pausing mid-letter), subtle vertical rise, and per-character wave/pop/scale
/// with a blurred glow halo underneath sharp letters for held syllables.
class _Word extends StatelessWidget {
  const _Word({
    required this.text,
    required this.fs,
    required this.style,
    required this.shape,
    required this.p,
    required this.age,
    required this.duration,
    required this.accent,
    this.glow = 0,
    this.tailGlow = 0,
    this.hold = 0,
    this.bright = false,
    this.past = false,
    this.plain = false,
    this.backing = false,
    this.reduce = false,
    this.rtl = false,
  });

  final String text;
  final double fs, p, age, duration, accent, glow, tailGlow, hold;
  final bool rtl, bright, past, plain, backing, reduce;
  final _WordShape shape;
  final TextStyle Function(double, Color, List<Shadow>?) style;

  static const _dim = Color(0x6BFFFFFF); // white 42%
  static const _dimActive = Color(
    0x99FFFFFF,
  ); // white 60% (unsung, active line)

  @override
  Widget build(BuildContext context) {
    final dir = rtl ? TextDirection.rtl : TextDirection.ltr;
    final dim = bright ? _dimActive : _dim;
    Widget t(Color c, {List<Shadow>? shadows}) =>
        Text(text, textDirection: dir, style: style(fs, c, shadows));

    final List<Shadow>? glowShadows;
    if (glow > 0.03) {
      final g = glow.clamp(0.0, 1.0);
      glowShadows = [
        Shadow(
          color: Colors.white.withValues(alpha: 0.36 * g),
          blurRadius: 6.0 + 6.0 * g,
        ),
        Shadow(
          color: Colors.white.withValues(alpha: 0.17 * g),
          blurRadius: 15.0 + 9.0 * g,
        ),
      ];
    } else {
      glowShadows = null;
    }

    if (plain || (!bright && (!past || hold <= 0.001))) {
      return t(plain ? Colors.white : dim, shadows: glowShadows);
    }

    final Color litColor = past
        ? Color.lerp(
            dim,
            backing ? const Color(0xEBFFFFFF) : Colors.white,
            hold,
          )!
        : (backing ? const Color(0xEBFFFFFF) : Colors.white);

    final Color labelColor;
    if (past) {
      labelColor = hold > 0.001 ? Color.lerp(dim, Colors.white, hold)! : dim;
    } else if (p <= 0.0) {
      labelColor = dim;
    } else {
      labelColor = Colors.white;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Opacity(
          opacity: 0.0,
          alwaysIncludeSemantics: true,
          child: t(labelColor),
        ),
        Positioned.fill(
          child: CustomPaint(
            painter: _WordWavePainter(
              shape: shape,
              dimColor: dim,
              litColor: litColor,
              p: p,
              age: age,
              duration: duration,
              accent: reduce ? 0.0 : accent,
              cooldown: past ? hold : 1.0,
              rtl: rtl,
              reduce: reduce,
              bright: bright,
              past: past,
              glow: glow,
            ),
          ),
        ),
      ],
    );
  }
}

class _WordWavePainter extends CustomPainter {
  const _WordWavePainter({
    required this.shape,
    required this.dimColor,
    required this.litColor,
    required this.p,
    required this.age,
    required this.duration,
    required this.accent,
    required this.cooldown,
    required this.rtl,
    required this.reduce,
    required this.bright,
    required this.past,
    required this.glow,
  });

  final _WordShape shape;
  final Color dimColor;
  final Color litColor;
  final double p;
  final double age;
  final double duration;
  final double accent;
  final double cooldown;
  final bool rtl;
  final bool reduce;
  final bool bright;
  final bool past;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final em = shape.em;
    final baseRise = reduce ? 0.0 : em * 0.057;
    final settle = math.min(1.0, duration * 0.38);
    final pad = em * 0.50;
    final area = Rect.fromLTWH(
      -pad,
      -pad,
      shape.width + 2 * pad,
      shape.height + 2 * pad,
    );

    if (past) {
      final rise = reduce ? 0.0 : baseRise * cooldown;
      if (cooldown <= 0.01) {
        shape.idlePast.paint(canvas, Offset.zero);
        return;
      }
      canvas.saveLayer(area, Paint());
      shape.ink.paint(canvas, Offset(0, -rise));
      canvas.drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..color = litColor,
      );
      canvas.restore();
      return;
    }

    if (p <= 0.0) {
      (bright ? shape.idleActive : shape.idlePast).paint(canvas, Offset.zero);
      return;
    }

    final hold = reduce ? 0.0 : accent;
    final glowLife = (reduce || !bright) ? 0.0 : _kGlowTailSec;
    if (age >= duration + (hold > 0 ? settle : 0) + glowLife) {
      shape.sung.paint(canvas, Offset(0, -baseRise));
      return;
    }

    final feather = math.min(shape.width * 0.32, em * (hold > 0 ? 0.48 : 0.27));
    final unitP = _unitClamp(p);
    final double front;
    final Offset gradStart;
    final Offset gradEnd;
    if (rtl) {
      front = _mixDouble(shape.width + feather, -feather, unitP);
      gradStart = Offset(front + feather, 0);
      gradEnd = Offset(front - feather, 0);
    } else {
      front = _mixDouble(-feather, shape.width + feather, unitP);
      gradStart = Offset(front - feather, 0);
      gradEnd = Offset(front + feather, 0);
    }

    final fillShader = ui.Gradient.linear(gradStart, gradEnd, [
      litColor,
      dimColor,
    ]);

    void drawSilhouette({bool lightOnly = false}) {
      if (hold <= 0 || shape.pieces.isEmpty) {
        final landing = _smoothUnit(age / math.min(0.20, duration));
        shape.ink.paint(canvas, Offset(0, -baseRise * landing));
        return;
      }
      final pieces = shape.pieces;
      final count = pieces.length;
      final baseline = shape.height * 0.76;
      for (var i = 0; i < count; i++) {
        final part = pieces[i];
        final delay = duration * 0.32 * part.fraction;
        final local = age - delay;
        final attack = _smoothUnit(local / (0.42 * duration));
        final relDenom = math.max(
          0.05,
          duration * (0.43 - 0.32 * part.fraction) + settle,
        );
        final release =
            1.0 -
            _smoothUnit(
              (age - duration * (0.57 + 0.32 * part.fraction)) / relDenom,
            );
        final crest = attack * release * hold;
        final landing = _smoothUnit(local / math.min(duration * 0.32, 0.42));
        if (lightOnly && crest < 0.008) continue;
        final pivot = (part.left + part.right) * 0.5;
        final rise = baseRise * landing + 0.037 * em * crest;
        canvas.save();
        canvas.translate(
          pivot + (pivot - shape.width * 0.5) * 0.055 * crest,
          baseline - rise,
        );
        canvas.scale(1.0 + 0.10 * crest);
        canvas.translate(-pivot, -baseline);
        canvas.clipRect(
          Rect.fromLTRB(
            i == 0 ? -pad : part.left,
            -pad,
            i == count - 1 ? shape.width + pad : part.right,
            shape.height + pad,
          ),
          doAntiAlias: false,
        );
        shape.ink.paint(canvas, Offset.zero);
        canvas.restore();
      }
    }

    // Glow band. The head sits at the fill front, then it decays quickly toward
    // the tail. It spans about 2 em (several letters), not one letter, and keeps
    // sliding off the word after it ends so it carries into the next word.
    if (!reduce && bright) {
      final tailT = math.max(0.0, age - duration);
      final fade = 1.0 - _smoothUnit(tailT / _kGlowTailSec);
      final lead = _smoothUnit(p / 0.18);
      final amt = fade * lead * (hold > 0 ? 1.0 : 0.85);
      if (amt > 0.05) {
        final span = em * 1.9;
        final ahead = em * 0.22;
        final slide = em * 3.4 * tailT;
        final headX = rtl ? front - slide : front + slide;
        final from = Offset(rtl ? headX - ahead : headX + ahead, 0);
        final to = Offset(rtl ? headX + span : headX - span, 0);
        final headStop = ahead / (ahead + span);
        final blur = em * 0.11;

        canvas.saveLayer(
          area,
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, 0.62 * amt)
            ..imageFilter = ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        );
        drawSilhouette();
        canvas.drawRect(
          area,
          Paint()
            ..blendMode = BlendMode.srcIn
            ..shader = ui.Gradient.linear(
              from,
              to,
              const [
                Color(0x00FFEFC7),
                Color(0xFFFFEFC7), // head: warm cream, almost white
                Color(0x66FFF6E0), // fast drop
                Color(0x00FFFFFF), // tail
              ],
              [0.0, headStop, 0.34, 1.0],
            ),
        );
        canvas.restore();
      }
    }

    // Sharp letters on top masked with the soft-edged horizontal fill.
    canvas.saveLayer(area, Paint());
    drawSilhouette();
    canvas.drawRect(
      area,
      Paint()
        ..blendMode = BlendMode.srcIn
        ..shader = fillShader,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WordWavePainter old) =>
      old.shape != shape ||
      old.p != p ||
      old.age != age ||
      old.duration != duration ||
      old.accent != accent ||
      old.cooldown != cooldown ||
      old.dimColor != dimColor ||
      old.litColor != litColor ||
      old.rtl != rtl ||
      old.reduce != reduce ||
      old.bright != bright ||
      old.past != past ||
      old.glow != glow;
}

// ---------------------------------------------------------------------------
// Interlude dots (level left-to-right fill, inward shrink & shared exit)
// ---------------------------------------------------------------------------

class _Dots extends StatelessWidget {
  const _Dots({required this.clock, required this.start, required this.end});

  final ValueListenable<double> clock;
  final double start, end;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: ValueListenableBuilder<double>(
        valueListenable: clock,
        builder: (_, t, _) => CustomPaint(
          size: const Size(74, 16),
          painter: _DotsPainter(t: t, start: start, end: end, reduced: reduce),
        ),
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter({
    required this.t,
    required this.start,
    required this.end,
    required this.reduced,
  });

  final double t;
  final double start;
  final double end;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    if (t < start - 0.05 || t > end + 0.05) return;
    final span = math.max(0.6, end - start);
    final closeDur = math.min(kDotClosingDuration, span * 0.34);
    final fillSpan = math.max(0.3, span - closeDur);
    final firstFull = start + fillSpan * 0.33;
    final secondFull = start + fillSpan * 0.66;
    final thirdFull = end - closeDur;

    final age = math.max(0.0, t - start);
    final enter = reduced ? 1.0 : _smoothUnit(age / 0.55);
    final exit = reduced
        ? 1.0
        : 1.0 - _smoothUnit((t - (end - closeDur)) / closeDur);
    final exitP = 1.0 - exit;

    final breath = reduced
        ? 1.0
        : 0.94 + 0.095 * math.cos((age - 1.65) * 2.0 * math.pi / 4.67);
    final lastBloom = reduced
        ? 0.0
        : _smoothUnit((t - thirdFull + 0.48) / 0.62);

    // swell a little, then collapse inward
    final anticipation =
        reduced ? 0.0 : math.sin(math.pi * _unitClamp(exitP * 1.6)) * 0.10;
    final converge = 1.0 - 0.70 * exitP * exitP * exitP;

    final groupScale =
        _mixDouble(breath, 1.025, lastBloom) *
        _mixDouble(0.66, 1.0, enter) *
        _mixDouble(0.30, 1.0, exit) *
        (1.0 + anticipation);

    final centre = Offset(size.width * 0.5, size.height * 0.5);
    const em = kNormalLyricFontSize;
    final starts = [start, firstFull, secondFull];
    final ends = [firstFull, secondFull, thirdFull];
    const stagger = kDotStaggerMs / 1000.0;

    for (var i = 0; i < 3; i++) {
      final dotSpan = math.max(0.05, ends[i] - starts[i]);
      final q = _unitClamp((t - starts[i]) / dotSpan);

      final local = age - i * stagger;
      final enterI = reduced ? 1.0 : _smoothUnit(local / 0.35);
      final pop =
          reduced ? 1.0 : _dotBackOut(local / 0.50, kDotPopInOvershoot);

      final alpha =
          (enterI * exit * _mixDouble(0.21, 1.0, q)).clamp(0.0, 1.0);
      if (alpha <= 0.005) continue;

      final wave = reduced
          ? 0.0
          : math.sin(age * 2.0 * math.pi / 1.6 - i * 0.9) *
              em * 0.05 * exit * enter;

      final pos = centre.translate(
        (i - 1) * em * 0.62 * groupScale * converge,
        wave,
      );
      final radius = em * 0.195 * groupScale * pop.clamp(0.0, 1.3);

      if (q > 0.15 && !reduced) {
        canvas.drawCircle(
          pos,
          radius * 1.45,
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, alpha * 0.26 * q)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, em * 0.12),
        );
      }

      canvas.drawCircle(
        pos,
        radius,
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DotsPainter old) =>
      old.t != t ||
      old.start != start ||
      old.end != end ||
      old.reduced != reduced;
}

// ---------------------------------------------------------------------------
// Controls: language + sync offset
// ---------------------------------------------------------------------------

class _StepButton extends StatefulWidget {
  const _StepButton({required this.icon, required this.onStep});
  final IconData icon;
  final VoidCallback onStep;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  bool _down = false;
  Timer? _rep;

  void _start() {
    setState(() => _down = true);
    widget.onStep();
    _rep?.cancel();
    _rep = Timer(const Duration(milliseconds: 450), () {
      _rep = Timer.periodic(
        const Duration(milliseconds: 140),
        (_) => widget.onStep(),
      );
    });
  }

  void _stop() {
    _rep?.cancel();
    _rep = null;
    if (mounted && _down) setState(() => _down = false);
  }

  @override
  void dispose() {
    _rep?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _start(),
      onTapUp: (_) => _stop(),
      onTapCancel: _stop,
      child: AnimatedScale(
        scale: _down ? 0.84 : 1,
        duration: Duration(milliseconds: _down ? 120 : 380),
        curve: _down ? Curves.easeOut : _popSpring,
        child: SizedBox(
          width: 44,
          height: 38,
          child: Icon(widget.icon, size: 20, color: Colors.white),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.lang,
    required this.showLang,
    required this.showOffset,
    required this.offsetLabel,
    required this.offsetIsZero,
    required this.onLang,
    required this.onMinus,
    required this.onPlus,
    required this.onReset,
    this.onShareLyrics,
  });

  final LyricsLang lang;
  final bool showLang;
  final bool showOffset;
  final String offsetLabel;
  final bool offsetIsZero;
  final ValueChanged<LyricsLang> onLang;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onReset;
  final VoidCallback? onShareLyrics;

  @override
  Widget build(BuildContext context) {
    final values = LyricsLang.values;
    final n = values.length;
    final idx = values.indexOf(lang);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 8),
      child: Row(
        children: [
          if (showLang)
            Expanded(
              child: Container(
                height: 38,
                padding: const EdgeInsets.all(3),
                decoration: const ShapeDecoration(
                  shape: StadiumBorder(),
                  color: Color(0x1FFFFFFF),
                ),
                child: Stack(
                  children: [
                    AnimatedAlign(
                      alignment: Alignment(-1 + 2 * idx / (n - 1), 0),
                      duration: const Duration(milliseconds: 520),
                      curve: _thumbSpring,
                      child: FractionallySizedBox(
                        widthFactor: 1 / n,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (final l in values)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onLang(l),
                              child: Center(
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeOutCubic,
                                  style: TextStyle(
                                    fontFamily: _kTextFont,
                                    fontFamilyFallback: _kFontFamilyFallback,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: l == lang
                                        ? Colors.white
                                        : Colors.white60,
                                  ),
                                  child: Text(l.label),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            const Spacer(),
          if (showOffset) ...[
            const SizedBox(width: 12),
            Container(
              height: 38,
              decoration: const ShapeDecoration(
                shape: StadiumBorder(),
                color: Color(0x1FFFFFFF),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StepButton(icon: Icons.remove_rounded, onStep: onMinus),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onReset,
                    child: SizedBox(
                      width: 52,
                      height: 38,
                      child: Center(
                        child: Text(
                          offsetLabel,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: _kTextFont,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: offsetIsZero
                                ? Colors.white60
                                : AppColors.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _StepButton(icon: Icons.add_rounded, onStep: onPlus),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Default step size (ms) and clamp limit for lyrics timing sync adjustments.
const int kLyricsSyncStepMs = 500;
const int kLyricsSyncMaxOffsetMs = 15000;

/// Formats a millisecond lyrics timing offset cleanly (e.g. `+0.5s`, `-1.0s`, `0.0s`).
String formatLyricsOffsetLabel(int offsetMs) {
  final s = offsetMs / 1000.0;
  return '${s > 0 ? '+' : ''}${s.toStringAsFixed(1)}s';
}

/// Compact frosted-glass timing syncer pill used at the top of landscape video mode.
class VideoLyricsSyncBar extends StatelessWidget {
  const VideoLyricsSyncBar({
    super.key,
    required this.offsetMs,
    required this.onStep,
    required this.onReset,
    this.stepMs = kLyricsSyncStepMs,
  });

  final int offsetMs;
  final ValueChanged<int> onStep;
  final VoidCallback onReset;
  final int stepMs;

  @override
  Widget build(BuildContext context) {
    final isZero = offsetMs == 0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: Colors.black.withValues(alpha: 0.42),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.20),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepButton(
                icon: Icons.remove_rounded,
                onStep: () => onStep(-stepMs),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onReset,
                child: SizedBox(
                  width: 54,
                  height: 44,
                  child: Center(
                    child: Text(
                      formatLyricsOffsetLabel(offsetMs),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: _kTextFont,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isZero ? Colors.white70 : AppColors.accent,
                      ),
                    ),
                  ),
                ),
              ),
              _StepButton(
                icon: Icons.add_rounded,
                onStep: () => onStep(stepMs),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Frosted-glass single-row caption for landscape fullscreen video using
/// Zenify's exact word-by-word shimmer/wave/glow animation (`_WordLine`) and
/// 60fps interpolated position clock.
class VideoLyricsGlassCaption extends StatefulWidget {
  const VideoLyricsGlassCaption({
    super.key,
    required this.rawLines,
    required this.isSynced,
    required this.position,
    required this.isPlaying,
    required this.visible,
    this.offsetMs = 0,
    this.fontSize = 18.5,
  });

  final List<Map<String, dynamic>> rawLines;
  final bool isSynced;
  final ValueListenable<Duration> position;
  final bool isPlaying;
  final bool visible;
  final int offsetMs;
  final double fontSize;

  @override
  State<VideoLyricsGlassCaption> createState() =>
      _VideoLyricsGlassCaptionState();
}

class _VideoLyricsGlassCaptionState extends State<VideoLyricsGlassCaption>
    with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onFrame);
  final ValueNotifier<double> _clock = ValueNotifier<double>(0.0);
  final Stopwatch _clockWatch = Stopwatch();
  double _clockSampleSec = 0.0;
  double _clockCorrectionSec = 0.0;

  List<Map<String, dynamic>>? _cachedRaw;
  List<LyricLine> _lines = const [];
  int _activeIdx = -1;

  static double _smoothUnit(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  double _posSeconds() => widget.position.value.inMicroseconds / 1e6;

  double _raw() {
    final elapsed = _clockWatch.elapsedMicroseconds / 1e6;
    final advancing = _ticker.isActive;
    return math.max(
      0.0,
      _clockSampleSec +
          (advancing ? elapsed : 0.0) +
          _clockCorrectionSec * (1.0 - _smoothUnit(elapsed / 0.160)),
    );
  }

  void _syncClockSample(
    double actualSec, {
    required bool advancing,
    bool discontinuity = false,
  }) {
    final delta = _raw() - actualSec;
    _clockCorrectionSec =
        (!discontinuity && advancing && _ticker.isActive && delta.abs() < 0.100)
        ? delta
        : 0.0;
    _clockSampleSec = math.max(0.0, actualSec);
    _clockWatch.reset();
    if (advancing) {
      _clockWatch.start();
    } else {
      _clockWatch.stop();
    }
  }

  void _syncLines() {
    if (!identical(_cachedRaw, widget.rawLines)) {
      _cachedRaw = widget.rawLines;
      _lines = LyricsSheet.parseLines(widget.rawLines);
      _activeIdx = -1;
    }
  }

  void _syncTicker() {
    if (!widget.visible || !widget.isSynced || _lines.isEmpty) {
      if (_ticker.isActive) {
        _ticker.stop();
        _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
      }
      return;
    }
    if (widget.isPlaying && !_ticker.isActive) {
      _syncClockSample(_posSeconds(), advancing: true, discontinuity: true);
      _ticker.start();
    } else if (!widget.isPlaying && _ticker.isActive) {
      _ticker.stop();
      _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
      _publish(_posSeconds());
    }
  }

  void _onPosition() {
    final pos = _posSeconds();
    if (_ticker.isActive) {
      _syncClockSample(pos, advancing: true, discontinuity: false);
    } else {
      _syncClockSample(pos, advancing: false, discontinuity: true);
      _publish(pos);
    }
  }

  void _onFrame(Duration _) {
    _publish(_raw());
  }

  int _computeActive(double eff) {
    if (!widget.isSynced || _lines.isEmpty) return -1;
    var idx = -1;
    for (var i = 0; i < _lines.length; i++) {
      final start = _lines[i].start.inMicroseconds / 1e6;
      if (eff >= start) {
        idx = i;
      } else {
        break;
      }
    }
    if (idx < 0) return -1;
    final line = _lines[idx];
    final explicitEnd = line.end != null ? line.end!.inMicroseconds / 1e6 : null;
    if (explicitEnd != null && eff > explicitEnd + 0.9) {
      return -1;
    }
    final clean = line.text.trim();
    if (clean.isEmpty || clean == '♪' || clean == '•••' || clean == '• • •') {
      return -1;
    }
    return idx;
  }

  double get _offsetSec => widget.offsetMs / 1000.0;

  void _publish(double raw) {
    final eff = raw + _offsetSec;
    _clock.value = eff;
    final nextIdx = _computeActive(eff);
    if (nextIdx != _activeIdx && mounted) {
      setState(() => _activeIdx = nextIdx);
    }
  }

  @override
  void initState() {
    super.initState();
    _syncLines();
    widget.position.addListener(_onPosition);
    _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
    final eff = _posSeconds() + _offsetSec;
    _activeIdx = _computeActive(eff);
    _clock.value = eff;
    _syncTicker();
  }

  @override
  void didUpdateWidget(VideoLyricsGlassCaption old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
      _syncClockSample(_posSeconds(), advancing: false, discontinuity: true);
    }
    _syncLines();
    final eff = _raw() + _offsetSec;
    _clock.value = eff;
    _activeIdx = _computeActive(eff);
    _syncTicker();
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idx = _activeIdx;
    final show =
        widget.visible &&
        widget.isSynced &&
        idx >= 0 &&
        idx < _lines.length &&
        _lines[idx].text.trim().isNotEmpty;

    LyricLine? activeLine;
    double startSec = 0.0;
    double endSec = 0.0;
    if (show) {
      activeLine = _lines[idx];
      startSec = activeLine.start.inMicroseconds / 1e6;
      if (activeLine.end != null) {
        endSec = activeLine.end!.inMicroseconds / 1e6;
      } else if (idx + 1 < _lines.length) {
        endSec = _lines[idx + 1].start.inMicroseconds / 1e6;
      } else {
        endSec = startSec + 4.0;
      }
      if (endSec <= startSec) endSec = startSec + 2.0;
    }

    return AnimatedOpacity(
      opacity: show ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: show ? 1.0 : 0.94,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        child: !show || activeLine == null
            ? const SizedBox.shrink()
            : ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 720),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: Colors.black.withValues(alpha: 0.42),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      switchInCurve: _revealSpring,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (currentChild, previousChildren) => Stack(
                        alignment: Alignment.center,
                        children: [...previousChildren, ?currentChild],
                      ),
                      transitionBuilder: (child, anim) {
                        final slide = Tween<Offset>(
                          begin: const Offset(0, 0.24),
                          end: Offset.zero,
                        ).animate(anim);
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: slide,
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey('cap-$idx-${activeLine.text}'),
                        child: _WordLine(
                          text: activeLine.text.trim(),
                          words: activeLine.words,
                          start: startSec,
                          end: endSec,
                          clock: _clock,
                          current: true,
                          past: false,
                          plain: false,
                          maxLines: 1,
                          backing: false,
                          right: false,
                          center: true,
                          fontSizeOverride: widget.fontSize,
                          singleRow: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
