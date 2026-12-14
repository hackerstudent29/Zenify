# Zenify Web — native lyrics motion port

Source: the Flutter implementation in this same project (`mobile/lib/views/lyrics/lyrics_engine/` and `mobile/lib/views/player/player_shell.dart`). Only frontend files are changed.

- `nativeLyricsMotion.ts`: Hermite scroll curve, 0.85 s anticipation, normal lift, sustained-word accents and mesh equations, sequential dot animation, concurrent vocal timing and lead anchoring.
- `LiquidLyricsLine.tsx`: feathered DOM mask, 2.2 px retained lift, 110 ms pre-bend, cached Canvas 2D raster strips for sustained Latin words, responsive fonts and existing Indic font stack, backing vocal styling and press feedback. Complex scripts remain shaped in DOM; they intentionally do not use the raster-strip wave. The web implementation approximates Flutter's glyph mesh and keeps stable row geometry rather than copying the native collapsible layout.
- `LyricsView.tsx`: one native scroll position, distance-adaptive travel, overlap-safe active set, 4-second instrumental threshold, manual return after 5 seconds, media-clock-driven fill, tap-to-seek, paused and reduced-motion handling. Existing lyrics provider/romanization logic retained.
- `PCFullScreenPlayer.tsx` and `fullscreen-player.css`: a single artwork/controls column moves between center and left, with sampled critical-damping timing and a separate lyrics reveal/exit. Width is constant across modes to avoid reflow. Normal column width now uses the lyrics-mode width. Existing backdrop port retained.
- `PremiumMobilePlayer.tsx`: single artwork element uses its existing 360/38 docking spring with carried velocity; lyrics body reveal follows docking progress, with quick exit and reduced-motion support. Existing portrait layout retained.

## Verification
From frontend, with Node 22:

```sh
node --experimental-strip-types --test tests/nativeLyricsMotion.test.mjs
npm ci
npm run type-check
npm run build
```

The eight standalone numerical regression tests passed; modified TypeScript/TSX was syntax-transpiled with TypeScript. npm dependencies were not cached and the registry was unreachable in the editing environment. Full type-check, production build, browser rendering, device FPS, and pixel-for-pixel parity were not verified. In particular Canvas 2D strip rendering and CSS masks differ from Flutter's `drawVertices` and `TextPainter`, and row collapse/translation UI are not full native replicas. Test rapid toggles, touch scrolling, sustained lyrics, overlapping backing vocals, Tamil lyrics, interludes, seeking, and reduced motion on real desktop/mobile browsers before deployment.
