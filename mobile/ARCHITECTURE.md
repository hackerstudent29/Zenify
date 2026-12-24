# Zenify Mobile — Architecture Guide

> **Package:** `mobile` (`v1.11.24+2038`, Dart SDK `^3.12.2`)
> **Stack:** Flutter + Provider + Native Android Media3 ExoPlayer & InnerTube Extraction Engine

---

## 1. High-Level Overview

Zenify Mobile is a Flutter music and music-video streaming client backed by a native Android audio/extraction pipeline (`ZenAudioPlugin` + `YtEngine`) and on-device InnerTube/YouTube Music integration. It supports lossless-style high-bitrate streaming, gapless/crossfaded playback, Studio FX DSP processing, synced karaoke lyrics, offline device media playback, downloads, and shared listening rooms ("Room Together").

```
┌───────────────────────────────────────────────────────────────────────────┐
│                            Flutter UI Layer                               │
│  HomeScreen · LibraryScreen · DeviceScreen · SearchScreen · PlayerShell   │
│  ArtistScreen · AlbumScreen · CategoryScreen · ProfileScreen · Settings   │
└───────────────────────────────┬───────────────────────────────────────────┘
                                │ Provider / ValueListenable / ChangeNotifier
┌───────────────────────────────▼───────────────────────────────────────────┐
│                         Application Services                              │
│  PlayerState · QueueState · StreamResolverService · InnerTubeService      │
│  ArtistService · LibraryStore · DownloadService · LyricsService           │
│  DeviceMediaService · SmartQueueEngine · TogetherService · AuthState      │
└───────────────────────────────┬───────────────────────────────────────────┘
                                │ MethodChannel / EventChannel (ZenPlayer)
┌───────────────────────────────▼───────────────────────────────────────────┐
│                   Native Android Audio & Extraction                       │
│  ZenAudioPlugin (ExoPlayer + ZenFxProcessor / XfFxProcessor + Crossfade)  │
│  YtDataSource (SimpleCache 128MB + BoundedChunkHttpDataSource + Retry)    │
│  YtEngine (InnerTubeExtractor + StreamUrlCache + PoToken + ClientHealth)  │
│  ZenInnerTubePlugin · ZenLocalMediaPlugin · ZenNotificationPlugin         │
└───────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Directory Structure

```text
mobile/
├── lib/
│   ├── main.dart                  # App entry point & multi-provider bootstrap
│   ├── atlas/                     # Atlas metadata/source integration
│   ├── data/                      # Catalog data sources & local repositories
│   ├── design/                    # Legacy/base theme helpers
│   ├── design_system/             # Canonical UI tokens, Apple-style glass & widgets
│   │   ├── tokens/                # AppColors, AppTypography, spacing tokens
│   │   └── widgets/               # DynamicIslandHeader, AppleGlass, ScrubberSlider, etc.
│   ├── features/                  # Feature-scoped modules (e.g. story_sharing)
│   ├── models/                    # Track, ArtistRef, PlaybackContext, RoomModels
│   ├── services/                  # Core playback, streaming, caching, auth & sync logic
│   ├── utils/                     # MediaNormalizer (titles, artists, year, artwork URLs)
│   └── views/                     # Screens & sheets organized by domain
│       ├── auth/                  # Welcome, onboarding, email OTP sheets
│       ├── details/               # ArtistScreen, AlbumScreen, CategoryScreen, Credits
│       ├── device/                # Offline device media tab (DeviceScreen)
│       ├── home/                  # HomeScreen & editorial shelves
│       ├── insights/              # Listening stats & insights
│       ├── library/               # LibraryScreen, playlists, liked & downloaded pages
│       ├── lyrics/                # FullLyricsScreen, karaoke & phrase renderers
│       ├── player/                # PlayerShell, BleedArtwork, ArtMesh, StudioFX, Queue
│       ├── profile/               # ProfileScreen & edit sheets
│       ├── room_together/         # Real-time shared rooms, DJ, reactions, recap
│       ├── search/                # SearchScreen, parser, ranker & data service
│       ├── settings/              # SettingsScreen, Crossfade & Glass customizers
│       ├── splash/                # ZenifySplashScreen
│       └── shell_screen.dart      # Persistent dock & root navigation shell
├── android/
│   └── app/src/main/kotlin/com/
│       ├── metrolist/innertube/   # Embedded InnerTube models & page parsers
│       └── zenify/mobile/         # Native plugins & streaming/DSP engine
│           ├── audio/             # ZenAudioPlugin, ZenFxProcessor, XfFxProcessor
│           ├── yt/                # YtEngine, YtDataSource, Net, StreamHeaders, Cache
│           ├── innertube/         # ZenInnerTubePlugin
│           ├── device/            # ZenLocalMediaPlugin
│           ├── notification/      # ZenNotificationPlugin
│           └── story/             # StorySharePlugin
├── assets/                        # Brand logos, images, animations
├── shaders/                       # Custom GLSL fragment shaders
├── scripts/                       # Build & helper scripts
└── test/                          # Flutter widget & unit tests
```

---

## 3. Core Subsystems

### 3.1 Audio Playback & Streaming Pipeline
1. **Flutter Orchestration (`lib/services/player_state.dart`, `zen_player.dart`)**:
   - `PlayerState` manages queue progression, playback tokens (`_playToken`), crossfade scheduling, volume normalization (`loudnessDb`), and error recovery (`_recoverFromEngineError`).
   - Resolution order in `_playWithFallback`:
     1. Direct clean CDN URL (`track.streamUrl` — JioSaavn / Cloudflare R2).
     2. In-memory `StreamResolverService` cache (non-Android).
     3. **Native Android `ZenPlayer.playMedia(mediaId)`** (`zenify://media/$id` or `zenify://video/$id`), backed by `ExoPlayer` + `YtEngine`.
     4. On-device `StreamResolverService` (`youtube_explode_dart` + InnerTube search) fallback.
     5. Backend `/api/utils/stream-youtube` proxy as last resort.

2. **Native Android Engine (`android/.../com/zenify/mobile/`)**:
   - **`YtEngine.kt`**: Resolves YouTube stream URLs using `InnerTubeExtractor` with `ZenifyClientStrategy` (`ANDROID_VR_NO_AUTH`, `IOS`, `ANDROID_MUSIC`, `ANDROID`, `VISIONOS`, etc.), per-video client exclusion, `StreamUrlCache`, and `PoTokenGenerator`.
   - **`YtDataSource.kt`**: Chains `RefusedRetryDataSource` → `ResolvingDataSource` → `CacheDataSource` (`128 MB` LRU `SimpleCache`) → `DefaultDataSource` → `BoundedChunkHttpDataSource` (`512 KB` initial / `2 MB` subsequent chunks via `OkHttpDataSource`) to avoid GoogleVideo open-ended throttling while enabling fast startup and seeking.
   - **`ZenAudioPlugin.kt`**: Hosts `ExoPlayer` with tuned `DefaultLoadControl` (`50 ms` startup buffer, `150 ms` rebuffer resume, `15 s` back-buffer), `ZenFxProcessor` / `XfFxProcessor` for Studio FX & crossfading, and hardware media notification sync via `ZenifyAudioHandler`.

### 3.2 Metadata & Normalization (`lib/utils/media_normalizer.dart`, `lib/models/track.dart`)
- `MediaNormalizer` cleans YouTube/music titles (`cleanTitle`, `cleanCompactTitle`, `cleanVideoTitle`), strips distributor/label noise, formats multi-artist strings, upgrades artwork URLs (`upgradeArtworkUrl`), and extracts 4-digit release years (`cleanYear`) from raw ISO-8601 timestamps or release strings.
- `Track` normalizes `title`, `artist`, `album`, `isVideo`, `language`, and `year` at construction, JSON deserialization (`Track.fromJson`), and `copyWith`.

### 3.3 UI & Design System (`lib/design_system/`)
- **Root Navigation (`shell_screen.dart`)**: Persistent bottom dock switching between **Home**, **Offline** (`DeviceScreen`), **Library**, and **Search**, plus the floating mini-player that expands into `PlayerShell`.
- **Headers (`DynamicIslandHeader`)**:
  - `brandedRoot` mode powers **Home**, **Library**, and **Offline** with the Zenify brand mark on the left and clean right-side controls (Profile avatar on Home; action buttons + three-dot menu containing Profile on Library and Offline).
  - Detail pages (**Artist**, **Album**, **Category/Playlist**) use floating optical-glass (`AppleGlass`) back/share/more pills and scroll-reactive backdrops.
- **Category / Playlist Hero (`EssentialsArtwork`)**: Cycles through 5–10 track artworks in rotating batches with 4 distinct animations (Rising Deck, Diagonal Fan, Split Mosaic Collage, Depth Zoom) alternating with Apple Music-style kinetic typography slice animations of the card's title, pausing cleanly on scroll.
- **Lyrics & Player (`views/player/`, `views/lyrics/`)**: `ArtMeshBackground` / `BleedArtwork` dynamic color extraction, synced karaoke & phrase-level lyrics rendering, and real-time Studio FX sheet.

---

## 4. Build & Development

```powershell
# Analyze Dart code
cd mobile
flutter analyze --no-pub

# Compile Android Kotlin sources
cd mobile\android
.\gradlew.bat :app:compileDebugKotlin

# Run on connected Android device
cd mobile
flutter run
```
