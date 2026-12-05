# Zenify v1.11.24 — Release Notes

- **Version / Build:** `v1.11.24` (Build `2038`)
- **Release Date:** December 5, 2026
- **GitHub Release:** [v1.11.24](https://github.com/hackerstudent29/Zenify/releases/tag/v1.11.24) *(APK packaging & GitHub push pending)*

## Highlights

### 1. Offline Tab (Local Phone Songs & Videos)
- Replaced the Sound Atlas dock slot with **Offline** (`DeviceScreen` + `ZenLocalMediaPlugin.kt`) and moved **Sound Atlas** into **Profile → Your Music**.
- Scans local device audio and video files via Android `MediaStore` (`READ_MEDIA_AUDIO` / `READ_MEDIA_VIDEO`) with thumbnail caching, sorting, and scoped search.
- Completely isolated from online services: zero internet usage, no lyrics/metadata/counterpart lookups, no prefetching, and no listening history or autoplay mixing.

### 2. Adaptive Auto-Crossfade & Visual Preview
- Pair-aware `AutoCrossfade` engine selecting from 22+ transition curves (Bass Swap, R&B Glide, Vinyl Brake, Tape Stop, Echo Out, Frequency Bloom, Soft Landing, and more) with native DSP processing in `XfFxProcessor.kt`.
- Redesigned Settings Crossfade UI (`CrossfadeStyleSection`) with a live animated dual-curve preview, mini curve thumbnails, rose (`AM.rose`) switches, and frosted glass bottom sheets.

### 3. Lyrics Engine, Per-Track Sync & Player Polish
- Upgraded lyrics rendering (`lyrics_engine/`), added `LyricsSyncService` per-track offset sync, enabled playback from pause on lyric tap, and refined tap-highlight timing.
- Replaced `artmesh.frag` with `ArtMeshBackground`, refined `BleedArtwork`, `PlayerShell`, and Bluetooth pause control visibility.

---

> 🌍 **Help Zenify Reach a Global Audience!**
> If you enjoy Zenify, please share the app with your friends, family, and music communities so listeners everywhere can enjoy ad-free music and synced lyrics.
