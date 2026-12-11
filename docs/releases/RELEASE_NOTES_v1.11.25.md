# Zenify v1.11.25 (Stable — Build 2039)

**Release Date:** December 11, 2026  
**Stability:** Stable Release  
**Application ID:** `com.zenify.mobile`

---

## Downloads

| Package | Architecture | File Size | SHA-1 |
| --- | --- | --- | --- |
| `zenify-v1.11.25.apk` | ARM64 (`arm64-v8a`, recommended) | **101.9 MB** (`106,814,663 bytes`) | See GitHub Release asset |
| `zenify-v1.11.25-universal.apk` | Universal (Multi-ABI) | **142.5 MB** (`149,376,443 bytes`) | See GitHub Release asset |

---

## What's New in v1.11.25

### 1. Room Together V2 & Real LiveKit Hi-Fi Voice Chat
- **8-Screen Social Listening Suite:** Hub shelves, Create Room Presets, Discover & Join Preview, Live Room Stage, Social / Listening Now / Compatibility & Group Blend, Scheduled Parties, Pass the AUX & DJ Battle, Room Wrapped (`Save Session Mix`), History & Insights, and Party Display.
- **Hi-Fi Audio & Voice Mixing:** Exclusive room playback ownership (`enterRoomPlaybackOwnership` / `exitRoomPlaybackOwnership`), Android `RECORD_AUDIO` and `CAMERA` runtime permissions, Hi-Fi media routing (`AndroidAudioMode.normal`, `manageAudioFocus: false`) without telephone-style voice-call downsampling, Smart Voice Ducking, seekbar scrubbing, and NTP burst + post-buffer stream synchronization.

### 2. Optimized Synced Lyrics & Selectable Provider Picker
- **Lyrics Provider Picker:** Switch between `Auto`, `YouLy+`, `LRC.red`, `LRCLIB`, `SimpMusic`, `YouTube Music`, and `YouTube Subtitles` directly from the PlayerShell three-dot menu or **Settings → Playback** with instant live reload (`PlayerState.reloadLyricsWithProvider`).
- **Auto-Advance Mobile Data Fix:** Removed the metered-connection block in `_loadLyricsForTrack` so synced lyrics load automatically on track transitions over mobile data, and tightened duration/span timing validation (`isLyricsTimingCompatible`).

### 3. Home, Radio, Library, Liquid Glass & Cloud Settings Sync
- **Home & Library Polish:** Compact single-line Home greeting, reordered discovery sections, bottom dock/mini-player clearance spacer, and removal of the main Library root search bar while retaining sticky sub-page search fields.
- **Radio Cover Art Extraction:** Added 4-worker concurrent local thumbnail extraction and direct `Image.file` artwork rendering on the Radio device library screen.
- **Realme Liquid Glass & Cloud Sync:** Updated default Liquid Glass styling across dock, mini-player, headers, and dropdowns with a working live Glass Customizer preview, and synchronized mobile preferences (`UserPreferences.mobileSettings`) to your account across logins.
- **Fresh-Start Cache Reset:** Non-destructive `cache_schema = 11` migration automatically clears stale lyrics, song stream, artwork, and discovery caches on first launch while strictly preserving listening history, downloads, favorites, and playlists.
