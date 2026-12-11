export type ScreenshotCategory =
  | "All"
  | "Player & Lyrics"
  | "Video & Landscape"
  | "Sound Atlas & FX"
  | "Room Together";

export interface AppScreenshot {
  id: string;
  src: string;
  title: string;
  caption: string;
  category: Exclude<ScreenshotCategory, "All">;
  featured?: boolean;
}

export interface AppUpdatePost {
  id: string;
  version: string;
  build?: string;
  date: string;
  tag: string;
  isLatest?: boolean;
  title: string;
  summary: string;
  arm64Size?: string;
  universalSize?: string;
  apkUrl: string;
  universalApkUrl?: string;
  releaseUrl: string;
  highlights: string[];
  fixes: string[];
  screenshots?: string[];
}

export const APP_SCREENSHOTS: AppScreenshot[] = [
  {
    id: "hero-player",
    src: "/images/app/hero_player.jpg",
    title: "Now Playing (Hi-Res)",
    caption: "320kbps Clean CDN audio, dynamic artwork bleed, and instant Song ↔ Music Video toggle.",
    category: "Player & Lyrics",
    featured: true,
  },
  {
    id: "hero-lyrics",
    src: "/images/app/hero_lyrics.jpg",
    title: "Syllable-Synced Lyrics",
    caption: "Sub-second karaoke lyrics in 50+ languages with Catamaran Tamil & SF Pro typography.",
    category: "Player & Lyrics",
    featured: true,
  },
  {
    id: "hero-video",
    src: "/images/app/hero_video.jpg",
    title: "16:9 Music Video Theater",
    caption: "Seamless portrait-to-video switching with background playback and offline .mp4 saving.",
    category: "Video & Landscape",
    featured: true,
  },
  {
    id: "feature-landscape-lyrics",
    src: "/images/app/feature_landscape_lyrics.jpg",
    title: "Landscape Video Lyrics & Syncer",
    caption: "Full-screen landscape video with frosted-glass - 0.0s + live timing syncer.",
    category: "Video & Landscape",
  },
  {
    id: "feature-landscape-player",
    src: "/images/app/feature_landscape_player.jpg",
    title: "Immersive Landscape Player",
    caption: "System-bar-free 90° rotation with swipe-to-skip gestures, ±10s seek, and fit/fill zoom.",
    category: "Video & Landscape",
  },
  {
    id: "feature-video-fullscreen",
    src: "/images/app/feature_video_fullscreen.jpg",
    title: "4K Video Fullscreen",
    caption: "Hardware SurfaceTexture rendering up to 4K 60fps with zero ads.",
    category: "Video & Landscape",
  },
  {
    id: "feature-liquid-glass",
    src: "/images/app/feature_liquid_glass.jpg",
    title: "Liquid Glass Interface",
    caption: "Frosted translucent sheets, floating dock, and responsive spring physics.",
    category: "Player & Lyrics",
  },
  {
    id: "feature-bleed-artwork",
    src: "/images/app/feature_bleed_artwork.jpg",
    title: "Dynamic Bleed Artwork",
    caption: "Custom artmesh.frag shader adapting ambient colors from every album cover.",
    category: "Player & Lyrics",
  },
  {
    id: "hero-album",
    src: "/images/app/hero_album.jpg",
    title: "Album & Soundtrack View",
    caption: "Accurate movie soundtrack metadata, Song Credits, and persistent MiniPlayer.",
    category: "Player & Lyrics",
  },
  {
    id: "feature-sound-atlas",
    src: "/images/app/feature_sound_atlas.jpg",
    title: "Sound Atlas (177 Countries)",
    caption: "Explore regional charts, 76 global music cities, and local scenes on an interactive globe.",
    category: "Sound Atlas & FX",
    featured: true,
  },
  {
    id: "feature-studio-fx",
    src: "/images/app/feature_studio_fx.jpg",
    title: "Native Studio FX DSP",
    caption: "Hardware-accelerated 16-bit PCM 3-band EQ, 8D spatial panning, and reverb.",
    category: "Sound Atlas & FX",
  },
  {
    id: "feature-crossfade",
    src: "/images/app/feature_crossfade.jpg",
    title: "20 DJ Crossfade Styles",
    caption: "Dual-buffer gapless transitions from 1s to 12s powered by Media3 ExoPlayer 1.9.2.",
    category: "Sound Atlas & FX",
  },
  {
    id: "feature-downloads",
    src: "/images/app/feature_downloads.jpg",
    title: "Offline Audio & Video",
    caption: "Save full-length tracks and .mp4 music videos locally for offline listening.",
    category: "Sound Atlas & FX",
  },
  {
    id: "feature-room-hub",
    src: "/images/app/feature_room_hub.jpg",
    title: "Room Together Hub",
    caption: "Host or join synchronized listening rooms for up to 100 listeners via 6-char codes.",
    category: "Room Together",
  },
  {
    id: "feature-room-live",
    src: "/images/app/feature_room_live.jpg",
    title: "Live Synced Room",
    caption: "Collaborative queue, floating reactions, live chat, and timestamped Story Moments.",
    category: "Room Together",
  },
  {
    id: "feature-artist-page",
    src: "/images/app/feature_artist_page.jpg",
    title: "Verified Artist Profiles",
    caption: "Complete discographies, singles, albums, and top tracks with instant playback.",
    category: "Player & Lyrics",
  },
];

export const APP_UPDATE_POSTS: AppUpdatePost[] = [
  {
    id: "v1.11.25",
    version: "v1.11.25",
    build: "Build 2039",
    date: "December 11, 2026",
    tag: "Stable Release",
    isLatest: true,
    title: "Room Together V2, Live Voice Chat, Animated Artist Banners & Redesigned Pages",
    summary:
      "Our biggest Stable release yet: enjoy Room Together V2 with crystal-clear live voice chat, animated Apple Music motion video banners on Artist pages, redesigned Home, Charts, Library, Radio, and Playlists, selectable synced lyrics sources, Ambient Color default backgrounds, Cloud Settings Sync, and a much lighter 28.9 MB download.",
    arm64Size: "28.9 MB",
    universalSize: "56.3 MB",
    apkUrl: "https://github.com/hackerstudent29/Zenify/releases/download/v1.11.25/zenify-v1.11.25.apk",
    universalApkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.11.25/zenify-v1.11.25-universal.apk",
    releaseUrl: "https://github.com/hackerstudent29/Zenify/releases/tag/v1.11.25",
    highlights: [
      "Room Together V2 & Live Voice Chat: Brand-new 8-screen social experience with Room Presets, Live Stage, Friends & Music Compatibility, Group Blend, Scheduled Parties, Pass the AUX, DJ Battle, Room Wrapped, and crystal-clear voice chat that keeps music sounding rich.",
      "Animated Artist Video Banners & Charts: Artist pages now connect to Apple Music animated motion video banners with smooth scrolling fade, accurate Featured On and Playlists sections, and redesigned Global & City Charts with Music Videos and Featured Artists.",
      "Redesigned Home, Search, Library, Radio & Playlists: Shorter Home greeting, sticky search bars inside Library sub-pages, automatic cover art for local phone songs on Radio, and a cleaner Playlist page.",
      "Selectable Synced Lyrics Sources: Switch between 7 lyrics sources right from the player menu or Settings with instant reload.",
      "Liquid Glass, Ambient Color Default & Cloud Sync: Smoother floating dock animations, custom dropdown glass & colors, Ambient Color default backgrounds on Artist/Album/Singles/Playlist pages, and automatic Cloud Settings Sync across logins.",
      "Fresh Start & Lighter Download: Automatically clears old cached lyrics and song streams on update (while keeping your history, downloads, and favorites safe) in a compact 28.9 MB package.",
    ],
    fixes: [
      "Fixed lyrics not loading automatically when the next song starts playing on mobile data.",
      "Fixed local phone songs and videos missing cover art on the Radio tab.",
      "Fixed voice chat dropping music quality to a telephone-call sound and improved seekbar syncing in Room Together.",
      "Fixed Tamil and Arabic lyrics spacing and readability.",
    ],
  },
  {
    id: "v1.11.24",
    version: "v1.11.24",
    build: "Build 2038",
    date: "December 5, 2026",
    tag: "Previous Release",
    isLatest: false,
    title: "Live InnerTube Personalization, Offline Tab, Adaptive Crossfade & Smooth Lyrics",
    summary:
      "Home and Smart Queue now personalize live from InnerTube using your languages, region, genres, artists, and listening history; enjoy lag-free word-by-word lyrics with fixed tap-to-seek, fluid last-6s crossfade title/artist animations, isolated Offline Favorites, and Profile GitHub & Updates links.",
    arm64Size: "16.9 MB",
    universalSize: "38.7 MB",
    apkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.11.24/zenify-v1.11.24.apk",
    universalApkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.11.24/zenify-v1.11.24-universal.apk",
    releaseUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.11.24",
    highlights: [
      "Live InnerTube Home Personalization & Card Auto-Scroll: Home songs, albums, singles, and artists fetch directly from your selected languages, region, genres, favorite artists, and listening history, and reordered Home cards smoothly scroll into view.",
      "Smarter Queue via YT Music Related Tab: Added WatchNext Related-tab radio matching alongside strict language, vibe inference, and BGM/hero-entry exclusion.",
      "Fluid Crossfade Typewriter & 22+ Adaptive Curves: Outgoing track titles and artists erase backwards and write forward smoothly over the last 6 seconds across MiniPlayer, Header, PlayerShell, and QueuePanel.",
      "Offline Tab, Favorites & Zero-Internet Isolation: Scan local phone audio & video via MediaStore with isolated Offline Favorites, Three-Dot Menu, and local file:// artwork.",
      "Lag-Free Lyrics Engine & Profile Links: Memoized lyric rows for zero FPS drops on dense songs, fixed tap-to-seek on passed lines, crossfade next-song lyrics continuation, and GitHub / listenzenify.vercel.app/updates links on Profile.",
    ],
    fixes: [
      "Fixed Home shelves showing generic feeds instead of user preferences/listening history and replaced static curated artist lists with live InnerTube queries.",
      "Fixed Smart Queue playing wrong languages or BGM/hero-entry tracks after calm/romantic songs.",
      "Fixed dense word-by-word lyrics lag, skipped going-up climb animations, tap-to-seek on passed lines, and multi-artist cross-language lyrics mismatches.",
      "Applied storage & battery optimizations across audio, video, and artwork caches, plus fixed modal sheet layering and Crossfade settings overflows.",
    ],
    screenshots: [
      "/images/app/feature_crossfade.jpg",
      "/images/app/hero_lyrics.jpg",
      "/images/app/feature_bleed_artwork.jpg",
    ],
  },
  {
    id: "v1.11.23",
    version: "v1.11.23",
    build: "Build 2037",
    date: "December 4, 2026",
    tag: "Previous Release",
    isLatest: false,
    title: "Instant Song ↔ Video Switching, Liquid Glass Replay v2 & Sleep Timer",
    summary:
      "Seamless audio/video mode switching in portrait and landscape, a full iOS 26 Liquid Glass Replay & Insights v2 overhaul with a dedicated Video Songs section and real artist/album artwork, a 10m–6h Sleep Timer, and unified 50+ language lyrics typography.",
    arm64Size: "16.8 MB",
    universalSize: "38.3 MB",
    apkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.11.23/zenify-v1.11.23.apk",
    universalApkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.11.23/zenify-v1.11.23-universal.apk",
    releaseUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.11.23",
    highlights: [
      "Instant Song ↔ Music Video switching in portrait, landscape audio, and full-screen landscape video modes.",
      "Replay & Insights (v2) Liquid Glass redesign with parallax blurred-art hero, bento stats, snapping carousels, dedicated Video Songs page, and real artist/album/composer portraits.",
      "Sleep Timer (10m–6h, End of track, +10m extend, 4s fade-out), Suggest Less, and Report Issue controls.",
      "Immersive full-screen landscape player with swipe-to-skip gestures, system-bar auto-hide, and frosted-glass - 0.0s + lyrics timing syncer.",
      "Unified bold lyrics typography (Catamaran for Tamil on Android, SF Pro for Latin scripts) and dynamic artmesh.frag bleed shader.",
    ],
    fixes: [
      "Fixed Replay modal sheets bleeding background content, separated Video Songs from real multi-track Albums, and resolved country/loved-song layout overflows.",
      "Fixed Song ↔ Video counterpart matching for Tamil, regional, and label-uploaded tracks.",
      "Added strict language compatibility checks so dubbed or wrong-language lyrics are never cached.",
      "Fixed false OTA update prompt on current Build 2037 and added Star Repo on GitHub button to the update sheet.",
    ],
    screenshots: [
      "/images/app/hero_player.jpg",
      "/images/app/feature_landscape_lyrics.jpg",
      "/images/app/feature_bleed_artwork.jpg",
    ],
  },
  {
    id: "v1.1.22",
    version: "v1.1.22",
    build: "Build 2036",
    date: "November 25, 2026",
    tag: "Stable Version 1",
    title: "Stable Version 1 Milestone, Song Credits & Offline Video Downloads",
    summary:
      "Official first stable Android release introducing the white-and-rose Zendrum app icon, dedicated Song Credits, static distraction-free View Lyrics, offline .mp4 video downloads, and 90° portrait/landscape PlayerShell rotation.",
    arm64Size: "16.2 MB",
    universalSize: "36.8 MB",
    apkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.1.22/zenify-v1.1.22.apk",
    universalApkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/download/v1.1.22/zenify-v1.1.22-universal.apk",
    releaseUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.1.22",
    highlights: [
      "New white and rose Zendrum app icon and refreshed brand marks across the app.",
      "Dedicated Song Credits page (cast, composers, lyricists, production roles) and static View Lyrics screen.",
      "Smart Single, Album, and Video routing with soundtrack album resolution and offline .mp4 video downloads.",
      "Landscape video controls with ±10s skip, double-tap seeking, and fit/fill zoom toggle.",
    ],
    fixes: [
      "Resolved Media3 ExoPlayer 1.9.2 audio focus and LoadControl startup playback errors.",
      "Kept Dock & MiniPlayer persistent across Credits, View Lyrics, Artist, and Album pages with unified bottom scroll clearance.",
    ],
    screenshots: [
      "/images/app/hero_album.jpg",
      "/images/app/feature_downloads.jpg",
    ],
  },
  {
    id: "v1.1.21",
    version: "v1.1.21",
    date: "November 24, 2026",
    tag: "Search & Lyrics",
    title: "Strict YouTube Music Search Parity & Sub-300ms Lyrics Engine",
    summary:
      "Unrestricted search results across songs, video songs, official albums, verified artists, and playlists, paired with 16:9 video thumbnails in queues and sub-300ms multi-provider synced lyrics.",
    apkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.1.21",
    releaseUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.1.21",
    highlights: [
      "Strict YouTube Music search parity for songs, video songs, albums, artists, and public playlists.",
      "Native 16:9 landscape video thumbnails in Search History, QueuePanel, and Room Together.",
      "Sub-300ms parallel lyrics resolver (lrc.red + lrclib.net) with automatic video bypass.",
    ],
    fixes: [
      "Instant tap-to-play from Search History without triggering redundant re-searches.",
    ],
    screenshots: ["/images/app/feature_queue.jpg"],
  },
  {
    id: "v1.1.20",
    version: "v1.1.20",
    date: "November 23, 2026",
    tag: "Replay & Streaming",
    title: "Replay & Insights Engine (27 Metrics) & Multi-Client Streaming",
    summary:
      "Launched the full Replay & Insights telemetry engine with 27 analytics cards, Quiz & Match features, multi-client YouTube fallback streaming, and syllable-synchronized lyrics.",
    apkUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.1.20",
    releaseUrl:
      "https://github.com/hackerstudent29/Zenify/releases/tag/v1.1.20",
    highlights: [
      "27 interactive Replay & Insights metrics including Listener Personality, Heatmap Calendar, and Trophy Room.",
      "Replay Quiz, Replay Match compatibility, and Dedicate a Song social sharing.",
      "Multi-client fallback streaming with adaptive PoToken and StreamUrlCache.",
    ],
    fixes: [
      "Eliminated playback stalls across regional and live streams.",
    ],
    screenshots: [
      "/images/app/feature_sound_atlas.jpg",
      "/images/app/feature_room_live.jpg",
    ],
  },
];
