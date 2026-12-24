import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/zen_cached_artwork.dart';
import 'package:mobile/utils/media_normalizer.dart';

void main() {
  group('MediaNormalizer.formatExactDuration', () {
    test('formats exact minutes and seconds instead of rounding to whole minutes', () {
      expect(MediaNormalizer.formatExactDuration(203), '3 min 23 sec');
      expect(MediaNormalizer.formatExactDuration(120), '2 min');
      expect(MediaNormalizer.formatExactDuration(45), '45 sec');
      expect(MediaNormalizer.formatExactDuration(3725), '1 hr 2 min 5 sec');
      expect(MediaNormalizer.formatExactDuration(3600), '1 hr');
      expect(MediaNormalizer.formatExactDuration(0), '');
    });
  });

  group('MediaNormalizer.upgradeArtworkUrl targetSize & ZenCachedArtwork candidates', () {
    test('uses fast lightweight ytimg variants for compact tiles and cards', () {
      expect(
        MediaNormalizer.upgradeArtworkUrl(
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
          targetSize: 160,
          qualityOverride: 'high',
        ),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
      );
      expect(
        MediaNormalizer.upgradeArtworkUrl(
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
          targetSize: 400,
          qualityOverride: 'high',
        ),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
    });

    test('builds complete ytimg fallback chain and derives cover from fallbackVideoId when url is blank', () {
      final candidates = ZenCachedArtwork.buildCandidates(
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
        fallbackVideoId: 'yt-dQw4w9WgXcQ',
        targetSize: 800,
      );
      expect(candidates, contains('https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg'));
      expect(candidates, contains('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'));
      expect(candidates, contains('https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg'));

      final blankFallback = ZenCachedArtwork.buildCandidates(
        '',
        fallbackVideoId: 'yt-dQw4w9WgXcQ',
        targetSize: 400,
      );
      expect(blankFallback.first, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
    });
  });
}
