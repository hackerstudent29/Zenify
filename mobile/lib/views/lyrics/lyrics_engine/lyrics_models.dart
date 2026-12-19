part of '../lyrics_sheet.dart';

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
    final durMs = (end - start).inMilliseconds;

    // Avoid guessing emphasis from line-only timings.
    if (!explicitWordTiming || durMs <= 0) {
      return 0.0;
    }

    // Respect explicitly disabled emphasis.
    if (accent != null && accent! < .18) {
      return 0.0;
    }

    final cleanText = text
        .replaceAll(RegExp(r'[\s.,!?;:…()]'), '')
        .trim();

    final length = cleanText.characters.length;

    if (length == 0) return 0.0;

    final longWord = length >= 7;
    final strongAccent = (accent ?? 0.0) >= .65;

    // Select the minimum singing duration.
    int threshold = 1100;

    if (longWord) {
      threshold = 950;
    }

    if (isLastWord) {
      threshold = math.min(threshold, 900);
    }

    if (strongAccent) {
      threshold = 750;
    }

    // Ordinary words use normal lift and filling.
    if (durMs < threshold) {
      return 0.0;
    }

    // Keep the provider's intensity on eligible sustained notes. If absent,
    // normalise the automatic ramp so a genuinely long note reaches its peak.
    if (accent != null && accent!.isFinite) {
      return accent!.clamp(.18, 1.0).toDouble();
    }
    // Gradually increase emphasis for held notes.
    final durationStrength =
        ((durMs - threshold) / 1800.0)
            .clamp(0.0, 1.0)
            .toDouble();

    final intensity =
        .30 +
        .65 * durationStrength +
        (isLastWord ? .06 : 0.0) +
        (longWord ? .04 : 0.0);

    return intensity.clamp(.30, 1.0).toDouble();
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
    this.alignment,
  });
  final Duration start;
  final Duration? end;
  final String text;
  final String? translation;
  final List<LyricWord>? words;
  final String? singer;
  final bool? isBacking;
  final Object? groupId;
  final String? alignment;
}

enum LyricsLang {
  original('Original'),
  english('Translation'),
  both('Both');

  const LyricsLang(this.label);
  final String label;
}

// ---------------------------------------------------------------------------
// Same-timing lines
// ---------------------------------------------------------------------------

/// Sort only; never redistribute authoritative simultaneous vocal timestamps.
List<LyricLine> _spreadSimultaneous(List<LyricLine> src) {
  final indexed = src.asMap().entries.toList()
    ..sort((a, b) {
      final byTime = a.value.start.compareTo(b.value.start);
      if (byTime != 0) return byTime;
      final ab = a.value.isBacking ?? _isBackingText(a.value.text);
      final bb = b.value.isBacking ?? _isBackingText(b.value.text);
      if (ab != bb) return ab ? 1 : -1;
      return a.key.compareTo(b.key);
    });
  return [for (final entry in indexed) entry.value];
}

