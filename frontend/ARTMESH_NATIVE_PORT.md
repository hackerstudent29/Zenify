# Native Flutter ArtMesh port — web

Base: Zenify_Project_v1.11.25_Web_Lyrics_Updated.zip. Android/backend and the previous lyrics port are unchanged. The earlier mini-player redesign supplied in chat was not applied to that archive.

## Source of truth

The active Android PlayerShell does not use the legacy spring mesh or the unused 48px ArtMeshPainter as its backdrop. `mobile/lib/views/player/player_shell.dart` mounts one `BleedBackdrop`, which delegates to `PlayerArtworkBackdropPainter` in `player_artwork_backdrop.dart`. Release ArtMesh uses the same painter through `release_page_motion.dart`.

The replacement `ArtworkMeshBackground.tsx` uses the native 96px centered artwork crop (symmetric black bar detection), 1.3x overscan, 1/8 resolution, three cover layers with the original offsets and 120/90/70-second rotations, 2.5x saturation matrix, 8.5 Gaussian sigma, 77/255 black and 26/255 white overlays. It retains an opaque field with clamped edges. Flow updates at the native 50ms interval; cover fades repaint at display cadence, using Flutter's easeInOutCubic curve (720ms artwork, 420ms palette). Interrupted fades retain up to six prior weighted layers. The former web spring blobs, pointer parallax, audio intensity and permanent gradient veil have been removed. `NativePlayerBackdrop.tsx` is a compatibility re-export, not a second renderer.

## Integration

- Desktop and mobile full player: same instance for normal/lyrics, 42% black dim outside lyrics, zero in lyrics, 350ms easeOutCubic. Playback pause no longer freezes flow (matching Android). No mode-based phase reset.
- Global lyrics sidebar: existing Other Panels & Lyrics preference.
- Track, album, playlist, favourites and artist pages: existing reactive-background switches; artist retains its default disabled setting. Login uses the logo as artwork as before. Browsing page canvas is bounded to one viewport and fades into the existing page theme to avoid allocating a giant raster for long lists. Explicit static mode is retained.
- Caches 32 small artwork textures, deduplicates requests, ignores stale loads, falls back to provided palette or neutral if cover fails, retries via the existing image proxy when a direct CDN does not support CORS. Hidden/offscreen canvases and reduced-motion stop the frame loop. Fallback for browsers without Canvas filter uses the native saturation matrix and a three-box approximation to Gaussian blur.

## Verification and limitations

- 9 new math regression tests plus 8 prior lyrics regression tests passed using Node 22: `node --experimental-strip-types --test tests/nativeArtMeshMath.test.mjs tests/nativeLyricsMotion.test.mjs`.
- Isolated Chromium smoke test executed the compiled renderer on synthetic artwork with a minimal React lifecycle shim, at 390x844 and 1440x900. Verified actual canvas sizes, opaque output, variation over time and stopped movement with reduced motion.
- Browser/Flutter rasterization and image resampling can differ by pixels; very large non-square sources are downsampled to at most 2048px for crop analysis. No Android-to-browser visual comparison with identical live songs was performed. Web audio has no Flutter CrossfadeController session/progress, so the renderer retains the native standard 720ms visual fade rather than DJ-style session-driven transitions. Full Vite production build and live CDN/browser integration were not verified; project dependencies are not installed in the environment.
