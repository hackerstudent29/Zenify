import 'package:flutter/widgets.dart';
import '../views/player/bleed_artwork.dart';
import 'apple_editorial_service.dart';
import 'lyrics_service.dart';
import 'api_service.dart';
import 'artist_service.dart';
import 'settings_service.dart';
import '../views/search/search_data_service.dart';

/// Only evict disposable visual resources. Audio, downloads and queue state
/// have independent lifetimes, including during screen-off playback.
class ArtworkMemory with WidgetsBindingObserver {
  static final instance = ArtworkMemory._();
  ArtworkMemory._();

  /// Respects the user's selected artwork quality in Settings:
  /// high -> 1200px HD | medium -> 720px standard | low -> 320px compact.
  static int get coverWidth => switch (SettingsState.instance.imageQuality) {
    'high' => 1200,
    'low' => 320,
    _ => 720,
  };

  static int get foregroundBytes => switch (SettingsState.instance.imageQuality) {
    'high' => 24 * 1024 * 1024,
    'low' => 8 * 1024 * 1024,
    _ => 12 * 1024 * 1024,
  };

  void install() {
    WidgetsBinding.instance.addObserver(this);
    didChangeAppLifecycleState(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    final visible = state == AppLifecycleState.resumed;
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSize = visible ? 28 : 4;
    cache.maximumSizeBytes = visible ? foregroundBytes : 1 * 1024 * 1024;
    if (!visible) _trimArtwork();
  }

  @override
  void didHaveMemoryPressure() {
    _trimArtwork();
    // Only explicit OS memory pressure should discard the extra query data.
    // Neither active requests nor downloaded tracks belong to these caches.
    ArtistService.trimProfiles();
    SearchDataService.instance.trimResults();
    ApiService.clearCache();
  }

  void _trimArtwork() {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    BleedArtworkService.instance.clearCache();
    LyricsService.instance.clearMemoryCache();
    AppleEditorialService.instance.clearMemoryCache();
  }
}
