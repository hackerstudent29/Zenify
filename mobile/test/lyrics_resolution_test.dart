import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/services/lyrics_service.dart';

LyricsResult entry(
  String text, {
  int? start,
  String? translated,
  bool word = false,
}) => LyricsResult(
  synced: start != null,
  source: 'test',
  lines: [
    {
      'text': text,
      'timeMs': ?start,
      'translation': ?translated,
      if (word)
        'words': [
          {'text': text, 'startMs': start, 'endMs': start! + 350},
        ],
    },
  ],
);

void main() {
  test('translation ranks ahead of original-only karaoke, with plain last', () {
    final translated = entry(
      'வணக்கம் நண்பா',
      start: 1000,
      translated: 'Hello, friend',
    );
    final original = entry('another line', start: 1000, word: true);
    final plain = entry('plain');
    expect(
      LyricsResolution.best([plain, original, translated]),
      same(translated),
    );
    expect(LyricsResolution.best([plain, original]), same(original));
    expect(LyricsResolution.best([plain]), same(plain));
  });

  test(
    'shares a translation with word timings only for matching text and cue',
    () {
      final words = entry('வணக்கம் நண்பா', start: 1000, word: true);
      final wrongVerse = entry(
        'வணக்கம் நண்பா',
        start: 8000,
        translated: 'Other verse',
      );
      final right = entry(
        'வணக்கம் நண்பா',
        start: 1200,
        translated: 'Hello, friend',
      );
      final separate = LyricsResolution.best([words, wrongVerse])!;
      expect(separate, same(wrongVerse));
      final merged = LyricsResolution.best([words, wrongVerse, right])!;
      expect(merged.lines.single['translation'], 'Hello, friend');
      expect(merged.lines.single['words'], same(words.lines.single['words']));
      expect(words.lines.single.containsKey('translation'), isFalse);
    },
  );

  test('LyricsPlus preserves syllable durations and both subtitle fields', () {
    final result = LyricsResolution.parseLyricsPlus({
      'type': 'Word',
      'lyrics': [
        {
          'text': 'வணக்கம்',
          'time': 1000,
          'duration': 850,
          'translation': {'text': 'Hello'},
          'transliteration': {'text': 'Vanakkam'},
          'syllabus': [
            {'text': 'வண', 'time': 1000, 'duration': 200},
            {'text': 'க்கம்', 'time': 1225, 'duration': 590},
          ],
        },
      ],
    })!;
    final line = result.lines.single;
    expect(result.synced, isTrue);
    expect(line['text'], 'வணக்கம்');
    expect(line['translation'], 'Hello');
    expect(line['romanization'], 'Vanakkam');
    expect(line['endMs'], 1850);
    expect((line['words'] as List).map((word) => word['endMs']), [1200, 1815]);
    final plain = LyricsResolution.parseLyricsPlus({
      'type': 'None',
      'lyrics': [
        {'text': 'Untimed', 'time': 0},
      ],
    })!;
    expect(plain.synced, isFalse);
    expect(plain.lines.single.containsKey('timeMs'), isFalse);
  });
}
