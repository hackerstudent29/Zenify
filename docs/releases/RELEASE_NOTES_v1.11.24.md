# Zenify v1.11.24 — Release Notes

- **Version / Build:** `v1.11.24` (Build `2038`)
- **Release Date:** December 5, 2026
- **ARM64 Split APK (`zenify-v1.11.24.apk`):** `17,713,152` bytes (`16.9 MiB`)
- **Universal APK (`zenify-v1.11.24-universal.apk`):** `40,540,270` bytes (`38.7 MiB`)
- **GitHub Release:** [v1.11.24](https://github.com/hackerstudent29/Zenify/releases/tag/v1.11.24)

## Highlights

### 1. Live InnerTube Home & Smart Queue Personalization
- Home songs, albums, singles, and artists now fetch directly from InnerTube using your selected languages, region, genres, favorite artists, and listening history — replacing static curated lists and generic feeds.
- Reordered Home history/rediscover shelves smoothly scroll back to the first-card slot when tapped.
- Added YouTube Music WatchNext `Related` tab (`MPTRt...`) queue matching alongside strict language, vibe inference, and BGM/hero-entry exclusion in `SmartQueueEngine`.

### 2. Smooth Lyrics Engine, Tap-to-Seek & Crossfade Continuation
- Memoized unchanged `_LineTile` rows, clamped offscreen `dist` updates, restricted `ImageFilter.blur` to the 2 visible past lines, and stabilized climb durations — fixing FPS drops, skipped climb animations, and tap-to-seek on passed lines.
- Added live-timed crossfade next-song lyrics continuation, overlapping-line hold, and LRCLIB multi-artist / cross-language accuracy guards.

### 3. Offline Tab, Adaptive Crossfade, Profile Links & Efficiency
- Added isolated Offline Favorites, Offline Three-Dot Menu, and `file://` artwork support in **Offline** (`DeviceScreen` + `ZenLocalMediaPlugin.kt`), with zero online lookups or telemetry.
- Added fluid last-6-seconds backwards-erase / forward-write title & artist crossfade animations across MiniPlayer, Header, PlayerShell, and QueuePanel, plus 22+ adaptive crossfade curves.
- Added **GitHub** (`Star the repo`) and **Zenify Updates** (`listenzenify.vercel.app/updates`) links on Profile, plus storage and battery optimizations.

---

> 🌍 **Help Zenify Reach a Global Audience!**
> If you enjoy Zenify, please share the app with your friends, family, and music communities so listeners everywhere can enjoy ad-free music and synced lyrics.
