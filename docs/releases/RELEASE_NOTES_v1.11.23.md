# Zenify v1.11.23 — Release Notes

- **Version / Build:** `v1.11.23` (Build `2037`)
- **Release Date:** December 4, 2026
- **ARM64 Split APK (`zenify-v1.11.23.apk`):** `16.8 MB` (`17,604,819` bytes)
- **Universal APK (`zenify-v1.11.23-universal.apk`):** `38.3 MB` (`40,200,504` bytes)
- **GitHub Release:** [v1.11.23](https://github.com/hackerstudent29/Zenify/releases/tag/v1.11.23)

## Updates & New Features
* **Instant Song ↔ Music Video Switching**:
  * Switch seamlessly between a track’s studio audio version (with its official album artwork) and its official music video directly inside the player—available in portrait mode, landscape audio mode, and full-screen landscape video mode.
  * The switch button appears automatically only when a verified matching video or audio version is available, filtering out fan edits, lyric videos, and mismatched uploads.
  * When watching in Video mode, skipping to the next track automatically continues in Video mode, while going back to a previous track restores whichever mode (video or audio) you actually listened to.
* **Sleep Timer**:
  * Added a full-featured Sleep Timer accessible from both any song’s three-dot menu and **Settings → Playback**.
  * Set any duration from **10 minutes up to 6 hours** via a custom slider or quick presets, or choose **End of current song/video**.
  * Includes live countdown tracking, a quick **+10m** extend option, and a **Fade out audio** toggle for a gentle 4-second fade before playback stops.
* **Replay & Listening Insights (v2) Overhaul**:
  * Redesigned Replay with an iOS 26 "Liquid Glass" aesthetic—featuring a blurred top-artist parallax hero (tap to cycle minutes → hours → plays), bento stats, snapping artist carousels, coverflow/podium layouts, week capsules, genre bubbles, and sliding glass tab switchers.
  * Dedicated Explore pages for **Top Artists**, **Top Songs**, **Albums**, **Video Songs**, **Time**, **Taste**, **Moments**, **History**, and **Trophy Room**, plus Match & Quiz features.
  * Added a dedicated **Video Songs** section (`VideosPage` and hub row) that surfaces only watched music videos, completely separated from audio tracks.
* **Playback, Personalization & Profile**:
  * Added **Suggest Less** and **Report Issue** options so you can refine recommendations and flag playback or metadata issues directly from the app.
  * Expanded **Achievements**, **Playlists**, and **Profile** experiences with a unified Zen design system, new badges, and refreshed layouts.
* **Landscape Video Lyrics Syncer**:
  * Added a top-center frosted-glass timing syncer (`- 0.0s +` with 0.5s steps and tap-to-reset) in full-screen landscape video mode whenever synced lyrics are turned on, shifting captions and word-by-word highlights in real time.

## Improvements
* **Immersive Full-Screen Landscape Player**:
  * Entering landscape mode in the player (for both music videos and audio songs) now automatically hides the top status bar (time, battery, notifications) and bottom navigation gesture bar for a distraction-free experience.
* **Fluid Gestures & Morph Animations**:
  * Added smooth, responsive left/right swipe gestures on full-screen landscape videos to skip to the next or previous song with fluid motion.
  * Improved the transition when switching between square/bleed album art and 16:9 video so the player morphs smoothly in place.
* **Unified Lyrics Typography Across All Languages**:
  * Standardized bold lyrics typography and sizing across English, Tamil, Telugu, Hindi, and other regional scripts across the player, full-screen lyrics, landscape video captions, story sharing cards, and Room Together lyrics views.
  * Configured Tamil lyrics to render in **Catamaran** on Android (and **Tamil Sangam MN** on Apple platforms) for clean, modern sans-serif legibility while keeping English/Latin lyrics in **SF Pro**.
* **Dynamic Bleed Artwork Shader**:
  * Upgraded the player's full-bleed backdrop with a custom `artmesh.frag` shader and balanced highlight/scrim luminance roll-off so bright album covers stay rich and readable behind lyrics.
* **Cleaner Crossfade Styles**:
  * Refined crossfade transitions by removing the echo/delay crossfade option for smoother, more natural blends between tracks.
* **Original Replay Artwork & Artist Portrait Enrichment**:
  * Upgraded Replay & Insights metadata resolution to fetch and cache original song covers, album art, and artist/composer/singer profile pictures instead of placeholder icons.
* **Accurate Albums vs. Videos Separation**:
  * Filtered Replay's Albums section to display only genuine multi-track albums (excluding `Music Video`, `Single`, and standalone song titles).

## Bug Fixes
* **Landscape Lyrics First-Tap Fix**:
  * Fixed an issue where tapping the Lyrics button in landscape mode did not display lyrics on the first click.
* **Automatic Exit From Unavailable Lyrics**:
  * When playing or skipping to a track that has no lyrics while in Lyrics mode, the player now automatically returns to the normal artwork view.
* **Audio/Video Switch & Playback Stability**:
  * Fixed stalls, muted audio, and slow stream recovery when switching between audio and video or starting tracks over slower connections.
  * Fixed Song ↔ Video counterpart matching for Tamil, regional, and label-uploaded tracks (such as *Takkaru Takkaru* and *Sirukki Vaasam*) by preventing `Official Music Video` title segments from being misclassified as label names, enriching label-channel metadata before scoring, supporting verified major label channels, and falling back to full YouTube video search when needed.
* **Language-Accurate Lyrics Fetching**:
  * Added strict pre-fetch and post-fetch language compatibility checks and refreshed lyrics cache versioning to prevent dubbed or wrong-language lyrics (e.g., Telugu lyrics for Tamil songs) from being matched or cached.
* **Lyrics Wrapping & Backing Vocal Timing**:
  * Fixed long hyphenated or unspaced active lyric lines (such as *Raga of Revenge*) overflowing off-screen, improved single-line backing vocal reveal/hide timing, and smoothed the top lyrics fade boundary.
* **Replay Modal Sheets & Layout Overflows**:
  * Fixed modal sheets over Replay pages appearing translucent and letting underlying page content bleed through.
  * Fixed layout overflow issues in Replay country cards and loved song rows.
