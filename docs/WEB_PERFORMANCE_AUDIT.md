# Zenify website performance audit

15 December 2026 | Local production builds | Desktop and mobile web

## Results

Each pair gives the original build followed by the final build. These are individual samples from headless Chromium on the same host. Mobile used touch emulation at 390 x 844 and desktop used 1440 x 900. The backend used a separate test database and live catalog and audio requests.

| Metric | Desktop before / after | Mobile before / after |
| --- | ---: | ---: |
| Cold Home transfer, decimal kB | 4975 / 3310 | 4435 / 3063 |
| Home font bytes | 1576892 / 560844 | 1576892 / 567072 |
| Home through pause, observed kB | 15513 / 4898 | 14782 / 4587 |
| Playback script time, ms | 3577 / 126 | 2684 / 168 |
| Playback JS heap, MB | 45 / 12 | 36 / 12 |
| Playback storage writes | 33 / 0 | 31 / 1 |
| Playback layout count | 103 / 37 | 11 / 19 |
| Playback animation frame requests | 98 / 235 | 124 / 234 |

Workbox reported 11473.28 KiB in the old install list and 727.05 KiB in the new one. This is a separate build metric. Lazy routes and fonts are cached on demand, so an unvisited route may require a connection.

## How to repeat

1. Build and preview the frontend in production mode. Use a fresh browser context for each viewport. Open Home with a test account and allow the feed to settle.
2. Record Chromium Performance metrics over four seconds each on Home, during playback of Blinding Lights from /album/saavn-album-22440947, and after pausing. Collect garbage before each window. Compare script duration deltas and end-of-window JS heap. Count localStorage writes, animation frame requests and 2D canvas drawImage calls using instrumentation installed before navigation.
3. Track completed network transfers across the flow. Repeat separately on mobile with the full player open and again with lyrics visible. Check audio context state after closing, pausing, resuming and advancing.
4. Cycle Library, album, Search and Home after warm-up. Watch for increasing retained listener counts and heap.

The paired viewport runs shared host resources. Network totals depend on feed data, caching, stream completion and worker traffic. JS heap excludes decoded media, native buffers and GPU allocations. Faster execution allowed more animation callbacks during playback. Mobile layouts also increased in this sample. Frame requests are not rendered frames.

## Findings and fixes

- The production bundle included development React work. Corrected Vite environment handling, reduced broad player subscriptions and skipped repeated persistence of unchanged state.
- The audio engine stayed awake while paused. Removed the keepalive and suspended the context after both audio elements pause. Cleaned up listeners, timers and stale polling. Home and paused samples recorded no frame callbacks, storage writes or network requests in either layout.
- Playback scheduled a second complete song download. Removed it and limited next-track loading on constrained connections. Automatic offline replay of newly streamed songs is no longer guaranteed. Existing offline cache entries remain available.
- Converted fonts to WOFF2, bounded the artwork colour cache and added smaller artwork candidates. Some provider images still arrive at full size.
- Reduced background mesh redraws and switched seek progress to transforms. Mobile full-player drawImage calls fell from 2142 to 616 over four seconds. With lyrics they fell from 1694 to 1317. These counts indicate canvas work only. Power draw, GPU utilization and total RAM require physical device testing.

## Checks

Production build, both TypeScript checks and 20 frontend tests passed. Mobile touch seeking at 52% reached about 105 seconds of a 200-second song. Pause suspended the audio context, resume continued playback and Next advanced to the remix. Four navigation cycles on the intermediate optimized build showed stable listener counts after warm-up. Longer sessions and physical phones remain untested.
