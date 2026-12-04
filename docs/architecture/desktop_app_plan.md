# Zenify Desktop App (Windows & macOS) — Development Plan

## Goal
Ship Zenify as a native **Windows** and **macOS** desktop application from the existing `mobile/` Flutter codebase so it runs on **each user's own IP address** using the exact same architecture as Zenify Android (zero backend stream/search proxy load).

---

## 1. Architecture & Language Decision
* **Stack:** Keep **Dart / Flutter** (`mobile/`).
* **Already Present in Repo:**
  * `mobile/windows/` (`CMakeLists.txt`, `runner/`) desktop scaffolding already exists.
  * `mobile/lib/services/innertube_transport.dart` (`InnerTubeTransport`) runs pure-Dart HTTPS calls directly to `music.youtube.com` from the user's IP (zero CORS limits) whenever `_useNative` in `mobile/lib/services/innertube_service.dart` is `false` (non-Android).
  * `mobile/lib/services/stream_resolver_service.dart` (`StreamResolverService`) uses pure-Dart `youtube_explode_dart` to resolve direct `googlevideo.com` audio/video streams on the user's IP.
  * `mobile/lib/services/lyrics_service.dart` (`LyricsService`), `mobile/lib/views/search/search_ranker.dart` (`SearchRanker`), `MediaNormalizer`, and `PlayerState` are already pure Dart.

*(Alternative note: A web wrapper around `frontend/` via Electron/Tauri routes YouTube/InnerTube through the backend unless custom local Node/Rust extraction is built separately, so Flutter Desktop is the natural fit for Zenify's direct-IP model.)*

---

## 2. Local Prerequisites & Development Preview

### Windows Setup
1. Run `flutter doctor` inside `mobile/` to check Windows toolchain status.
2. Install **Visual Studio 2022 Community** with the **"Desktop development with C++"** workload (currently `flutter devices` only shows Android/Chrome/Edge until C++ desktop build tools are available).
3. Verify `Windows (desktop)` appears under `flutter devices`.

### macOS Setup (when building for Mac)
1. Run `flutter create --platforms=macos .` inside `mobile/` to generate `mobile/macos/` (note: compiling macOS `.app`/`.dmg` binaries requires macOS + Xcode or a `macos-latest` GitHub Actions runner).

### Live Preview While Developing
Inside `mobile/`:
```powershell
flutter run -d windows
```
* Opens a native desktop window with Hot Reload (`r`) and Hot Restart (`R`).
* On a Mac, run `flutter run -d macos`.

---

## 3. Required Engineering Tasks

### Phase 1: Desktop Audio & Video Playback (`mobile/lib/services/zen_player.dart`)
* Currently `ZenPlayer` routes playback over `MethodChannel('zenify/audio')` to native Android ExoPlayer (`ZenAudioPlugin.kt`).
* Add a desktop playback adapter selected when `!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)`:
  * Integrate `media_kit` + `media_kit_video` (or `audioplayers`, already in `mobile/pubspec.yaml`, for audio + a desktop video backend) supporting audio playback, synchronized Music Video playback, volume/crossfade transitions, position/duration streams, and clean disposal.
  * Guard Android-specific ExoPlayer calls (`setAudioQuality`, `setVideoQuality`, `clearAllCaches`, `releaseVideoSurface`, `getVideoTextureId`) cleanly when running on Desktop.

### Phase 2: Pure-Dart InnerTube Counterpart Parity (`mobile/lib/services/innertube_service.dart`)
* Currently `_useNative` (Android Kotlin `ZenInnerTubePlugin.kt`) handles `getCounterpart`, `getMediaInfoBatch`, `getArtistVideos`, and `searchVideosNative`.
* Port these lightweight endpoints to pure Dart inside `InnerTubeService` (using `InnerTubeTransport` / `http` when `!_useNative`) so Desktop gets the exact same:
  * Song ↔ Video `next` counterpart resolution (`MUSIC_VIDEO_TYPE_OMV` / `ATV`).
  * Views, likes, description, publisher channel author, subscriber count (`>= 50K`), and verified badge checks.
  * Artist YouTube channel `Videos` shelf fetching.

### Phase 3: Platform Guards for Android-Only Plugins & Services
Audit and add `!Platform.isAndroid` guards or desktop replacements for:
* `AudioFxNative` (`com.zenify.mobile/audio_fx`) — gracefully bypass/disable unsupported Android-only DSP effects or map basic software EQ where available.
* `SystemNotificationService` (`com.zenify.mobile/notifications`) — integrate Windows SMTC / macOS Now Playing media controls instead of Android notifications.
* `PermissionService` (`com.zenify.mobile/app`) — already returns `true` when `!Platform.isAndroid`.
* `UpdateService` (`com.zenify.mobile/app`) — route desktop updates to GitHub Releases installer/DMG URLs.
* Plugins in `mobile/pubspec.yaml`: guard or provide desktop paths for `google_sign_in` (browser OAuth + localhost callback / token flow on Desktop), `audio_service`, `gal`, `sensors_plus`, and `flutter_secure_storage`.

### Phase 4: Desktop UI & Ergonomics
* Add a responsive wide-screen desktop layout (persistent left navigation rail, resizable window minimum bounds, mouse wheel scrolling, hover states, right-side lyrics/queue drawer).
* Add desktop keyboard shortcuts:
  * `Space`: Play / Pause
  * `Left` / `Right`: Seek backward / forward
  * `Ctrl+Left` / `Ctrl+Right`: Previous / Next track
  * `Ctrl+K` or `/`: Focus Search
  * `L` / `Q` / `F`: Toggle Lyrics, Queue, Fullscreen/Landscape Video mode

---

## 4. Packaging, Distribution & OS Security Behavior

### CI / Release Automation (`.github/workflows/release.yml`)
* Add `windows-latest` job:
  * `flutter build windows --release`
  * Package release output with **Inno Setup** (`zenify-windows-setup.exe`) + portable `.zip`.
* Add `macos-latest` job:
  * `flutter build macos --release`
  * Package `.app` into `zenify-macos.dmg` (universal or arm64/x64).
* Upload both to GitHub Releases alongside `zenify.apk` and link from the Zenify website.

### Will Windows & macOS Allow Users to Run Downloaded Installers?
* **Direct Website / GitHub Download:** **Yes**, with code-signing considerations:
  * **Windows:** Unsigned `.exe` installers trigger **Microsoft Defender SmartScreen** (*"Windows protected your PC"* -> click **More info -> Run anyway**). Signing with a trusted Windows code-signing certificate eliminates SmartScreen warnings once reputation is established.
  * **macOS:** Unsigned `.app`/`.dmg` files trigger **Apple Gatekeeper** (*"cannot be opened because the developer cannot be verified"*). Signing + notarizing with an **Apple Developer ID (\$99/year)** lets macOS open the app cleanly; otherwise users must allow it via **System Settings -> Privacy & Security -> Open Anyway**.
* **Microsoft Store / Mac App Store:** **No** — official app stores do not allow apps streaming third-party YouTube music/video content, so direct distribution via GitHub Releases and the Zenify website (same as `zenify.apk`) is required.
