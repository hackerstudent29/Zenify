import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/search/search_models.dart';
import 'package:mobile/views/search/search_ranker.dart';

void main() {
  test(
    'spaceless query "afterhours" surfaces canonical spaced "After Hours" on top',
    () {
      const obscureExact = SearchSongItem(
        id: 'yt-obscure1',
        title: 'Afterhours',
        subtitle: 'Unknown Artist',
        thumbnailUrl: 'https://example.com/1.jpg',
        thumbnailUrlHiRes: 'https://example.com/1.jpg',
        videoId: 'obscure1',
        durationSeconds: 180,
        playCount: 5000,
        providerRank: 5,
        sourceStream: 'general',
      );
      const canonicalSpaced = SearchSongItem(
        id: 'yt-weeknd1',
        title: 'After Hours',
        subtitle: 'The Weeknd',
        thumbnailUrl: 'https://example.com/2.jpg',
        thumbnailUrlHiRes: 'https://example.com/2.jpg',
        videoId: 'weeknd1',
        durationSeconds: 361,
        playCount: 950000000,
        providerRank: 0,
        sourceStream: 'expanded_general',
      );

      final items = <SearchItem>[obscureExact, canonicalSpaced];
      final intent = SearchIntentDetector.detectIntent(
        'afterhours',
        items,
        querySuggestions: const ['after hours', 'afterhours'],
      );
      final result = SearchRanker.rank(
        items: items,
        intent: intent,
        countryCode: 'US',
        querySuggestions: const ['after hours', 'afterhours'],
      );

      final songs = result.songs;
      expect(songs, isNotEmpty);
      expect(songs.first.title, 'After Hours');
      expect(result.topResult?.item.title, 'After Hours');
    },
  );
}
