<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/brand-kit/lockup/svg/zenify-lockup-white.svg">
  <source media="(prefers-color-scheme: light)" srcset="assets/brand-kit/lockup/svg/zenify-lockup-color.svg">
  <img src="assets/brand-kit/lockup/svg/zenify-lockup-color.svg" alt="Zenify" width="220">
</picture>

### Free, Ad-Free Music & 4K Music Videos — Built for Listeners Everywhere

Stream 320kbps full-length tracks, sing along with 50+ language synced lyrics, play your phone's offline music & videos, and listen live with friends — **zero ads, zero subscriptions, and no account required to start**.

<p>
  <a href="https://github.com/hackerstudent29/Zenify/releases/latest">
    <img src="assets/badges/badge_release.svg" alt="Zenify v1.11.24 Release" height="26">
  </a>
  <img src="assets/badges/badge_ads.svg" alt="Zero Ads" height="26">
  <img src="assets/badges/badge_audio.svg" alt="320kbps Audio" height="26">
  <img src="assets/badges/badge_lyrics.svg" alt="50+ Languages Synced Lyrics" height="26">
  <img src="assets/badges/badge_rooms.svg" alt="Room Together" height="26">
  <a href="LICENSE">
    <img src="assets/badges/badge_license.svg" alt="MIT License" height="26">
  </a>
</p>

<p>
  <a href="https://listenzenify.vercel.app/download">
    <img src="assets/buttons/btn_download_android.svg" alt="Download for Android" height="44">
  </a>
  &nbsp;&nbsp;
  <a href="https://github.com/hackerstudent29/Zenify/releases/latest">
    <img src="assets/buttons/btn_github_releases.svg" alt="View on GitHub Releases" height="44">
  </a>
</p>

[Download Page](https://listenzenify.vercel.app/download) · [Updates & Screenshots](https://listenzenify.vercel.app/updates) · [FAQ](docs/FAQ.md) · [Changelog](CHANGELOG.md) · [Developer Guide](mobile/README.md)

<br>

<img src="assets/screenshots/hero_showcase.png" alt="Zenify for Android — Now Playing, Album View, 4K Music Video, and Synced Lyrics" width="760">

</div>

---

> **Help Zenify Reach a Global Audience:** If you enjoy ad-free music on Zenify, please **star this repository** and **share the app with your friends, family, and music communities** around the world.

---

## Designed for Every Listener

| Experience | What You Get |
| --- | --- |
| **Pristine Audio & 4K Video** | Full-length **320kbps** audio with instant **Song ↔ Music Video** switching in portrait and 16:9 full-screen landscape, plus offline downloads. |
| **50+ Language Synced Lyrics** | Karaoke word-by-word highlighting, full plain lyrics, romanization for regional & global scripts, and persistent per-track timing sync (`- 0.0s +`). |
| **Offline Local Media** | Dedicated **Offline** tab to scan and play songs & videos stored on your phone via Android `MediaStore` — completely isolated with **zero internet usage**. |
| **Adaptive Auto-Crossfade & Studio FX** | **22+ DJ & production transitions** (Bass Swap, R&B Glide, Vinyl Brake, Tape Stop, Echo Out, Frequency Bloom) with live curve previews, 3-band EQ, 8D audio & Sleep Timer. |
| **Sound Atlas** | Interactive global music map across **177 countries and 76 cities**, tucked cleanly under **Profile → Your Music**. |
| **Room Together & Replay** | Host or join live synchronized listening rooms with shared queues, voice chat & reactions, and revisit your stats with **Replay & Insights** story cards. |

---

## What's New in `v1.11.24`

- **Offline Tab (`DeviceScreen`)**: Play local phone audio and video files directly in Zenify with zero online lookups, zero telemetry, and zero background data usage.
- **Adaptive Auto-Crossfade & Visual Preview**: Pair-aware transition selection based on tempo, energy, and genre, paired with animated dual-curve previews in Settings.
- **Upgraded Lyrics Engine & Player Backdrop**: Smoother tap-to-seek highlight timing, playback from pause on lyric tap, `ArtMeshBackground`, and Bluetooth pause control support.

Read the full breakdown in [CHANGELOG.md](CHANGELOG.md) and [RELEASE_NOTES_v1.11.24.md](docs/releases/RELEASE_NOTES_v1.11.24.md).

---

## Install on Android

1. **Choose your APK** from the [Download Page](https://listenzenify.vercel.app/download) or [GitHub Releases](https://github.com/hackerstudent29/Zenify/releases/latest):
   - **ARM64 APK (`zenify.apk`)** — recommended for most modern Android phones (smaller download).
   - **Universal APK (`zenify-universal.apk`)** — works on all Android CPU architectures.
2. **Open the APK** from your browser downloads or file manager and allow **Install unknown apps** if prompted.
3. **Start listening** immediately as a guest, or sign in to sync your library, playlists, and Replay across devices.

---

## Architecture & Developer Docs

Zenify is open source and organized into three focused workspaces:

| Workspace | Stack | Guide |
| --- | --- | --- |
| **`mobile/`** | Flutter, Dart 3.12+, Kotlin, AndroidX Media3 ExoPlayer 1.9.2 | [mobile/README.md](mobile/README.md) |
| **`backend/`** | Fastify 5, TypeScript, Prisma, Redis, WebSockets | [backend/package.json](backend/package.json) |
| **`frontend/`** | Next.js / React, TypeScript, Tailwind CSS | [frontend/package.json](frontend/package.json) |

For common questions, troubleshooting, and setup tips, see [docs/FAQ.md](docs/FAQ.md).

---

## License

Zenify is released under the [MIT License](LICENSE).
