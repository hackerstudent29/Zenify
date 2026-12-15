import * as React from "react"
import { clsx, type ClassValue } from "clsx"
import { twMerge } from "tailwind-merge"

export function cn(...inputs: ClassValue[]) {
 return twMerge(clsx(inputs))
}

export function formatDuration(seconds: number): string {
  if (!seconds || isNaN(seconds) || seconds < 0) return "0:00";
  const mins = Math.floor(seconds / 60);
  const secs = Math.floor(seconds % 60);
  return `${mins}:${secs < 10 ? '0' : ''}${secs}`;
}

export function formatBytes(bytes: number): string {
  if (!bytes || isNaN(bytes) || bytes <= 0) return "0 B";
  const k = 1024;
  const sizes = ["B", "KB", "MB", "GB"];
  const i = Math.floor(Math.log(bytes) / Math.log(k));
  return `${parseFloat((bytes / Math.pow(k, i)).toFixed(1))} ${sizes[i]}`;
}

export function calculateCompressedCloudSize(durationSec: number): number {
  if (!durationSec || durationSec <= 0) return 0;
  // High-fidelity 128kbps AAC/MP3 audio payload = 16 KB/sec
  return Math.round(durationSec * 16 * 1024);
}

export function getApiBaseUrl() {
  // In local dev, use the Vite proxy path (/api) so requests go through the
  // dev server proxy (vite.config.ts: /api -> http://localhost:3000).
  if (typeof window !== 'undefined' && (window.location.hostname === 'localhost' || window.location.hostname === '127.0.0.1')) {
    return '/api';
  }
 let envUrl = '';
 try {
 envUrl = (import.meta.env?.VITE_API_URL || import.meta.env?.NEXT_PUBLIC_API_URL || '') as string;
 } catch {}
 if (!envUrl && typeof process !== 'undefined' && process.env) {
 envUrl = (process.env.VITE_API_URL || process.env.NEXT_PUBLIC_API_URL || '') as string;
 }
 let rawUrl = envUrl.trim() || 'https://zenify-78e257420386.herokuapp.com/api';
 if (rawUrl.includes('railway.app') || rawUrl.includes('zenify-production')) {
   rawUrl = 'https://zenify-78e257420386.herokuapp.com/api';
 }
 // If it's a relative path (proxy mode), keep it as-is
 if (rawUrl.startsWith('/')) {
   return rawUrl;
 }
 if (rawUrl && !rawUrl.startsWith('http://') && !rawUrl.startsWith('https://')) {
 rawUrl = `https://${rawUrl}`;
 }
 return rawUrl;
}

let jioSaavnCorsPassed: boolean | null = null;

export function getJioSaavnCorsStatus(): boolean | null {
  return jioSaavnCorsPassed;
}

export async function testJioSaavnCorsStartup(): Promise<boolean> {
  if (typeof window === 'undefined') return true;
  if (jioSaavnCorsPassed !== null) return jioSaavnCorsPassed;

  try {
    const testUrl = 'https://aac.saavncdn.com/312/9faaf9ef4a0f3596b15adfbf3b9cc273_160.mp4';
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 3500);

    const res = await fetch(testUrl, {
      method: 'HEAD',
      mode: 'cors',
      signal: controller.signal
    });
    clearTimeout(timer);

    jioSaavnCorsPassed = res.ok || res.status === 206 || res.status === 200;
    console.log('[Startup] JioSaavn CDN CORS test:', jioSaavnCorsPassed ? 'PASSED (Direct Streaming)' : 'FAILED (Proxy Streaming)');
    return jioSaavnCorsPassed;
  } catch (err: any) {
    console.warn('[Startup] JioSaavn CDN CORS test notice (' + err.message + '). Enabling direct streaming.');
    jioSaavnCorsPassed = true;
    return true;
  }
}

if (typeof window !== 'undefined') {
  testJioSaavnCorsStartup().catch(() => {});
}

export function getMediaUrl(
  path?: string | null, 
  type?: 'image' | 'audio',
  trackContext?: { id?: string; title?: string; artist?: string; album?: string; language?: string }
): string | undefined {
  if (!path || typeof path !== 'string') return undefined;
  let trimmedPath = path.trim();
  if (!trimmedPath || trimmedPath === '/' || trimmedPath === '#' || trimmedPath === 'undefined' || trimmedPath === 'null') {
    return type === 'image' ? '/logo.png' : undefined;
  }

  const API_BASE = getApiBaseUrl();
  const BASE_ORIGIN = API_BASE.replace(/\/api$/, '');

  // Strip Vercel domain if an API endpoint was incorrectly resolved relative to window.location (Vercel has no backend!)
  if (trimmedPath.includes('listenzenify.vercel.app')) {
    trimmedPath = trimmedPath.replace(/https?:\/\/listenzenify\.vercel\.app/, BASE_ORIGIN);
  } else if (trimmedPath.includes('localhost:3000') && !API_BASE.includes('localhost')) {
    trimmedPath = trimmedPath.replace(/http:\/\/localhost:3000/, BASE_ORIGIN);
  }

  // Blob & Data URLs — use directly
  if (trimmedPath.startsWith('blob:') || trimmedPath.startsWith('data:')) {
    return trimmedPath;
  }

  // Local static assets — use directly
  if (trimmedPath === '/logo.png' || trimmedPath === 'logo.png' || trimmedPath.endsWith('/logo.png')) {
    return '/logo.png';
  }

  if (trimmedPath.startsWith(artworkEndpoint()) || trimmedPath.startsWith(portraitEndpoint())) return trimmedPath;

  // Already-proxied or API backend URLs — ensure correct BASE_ORIGIN and return directly
  if (trimmedPath.includes('/proxy-audio') || trimmedPath.includes('/stream-youtube') || trimmedPath.includes('/proxy-image') || trimmedPath.includes('/tracks/stream')) {
    let finalUrl = trimmedPath;
    if (!trimmedPath.startsWith('http://') && !trimmedPath.startsWith('https://')) {
      const cleanRelative = trimmedPath.startsWith('/') ? trimmedPath : `/${trimmedPath}`;
      finalUrl = `${BASE_ORIGIN}${cleanRelative}`;
    }
    if (trackContext && finalUrl.includes('/stream-youtube')) {
      try {
        const u = new URL(finalUrl);
        if (!u.searchParams.has('trackId') && trackContext.id) u.searchParams.set('trackId', trackContext.id);
        if (!u.searchParams.has('title') && trackContext.title) u.searchParams.set('title', trackContext.title);
        if (!u.searchParams.has('artist') && trackContext.artist) u.searchParams.set('artist', trackContext.artist);
        if (!u.searchParams.has('album') && trackContext.album) u.searchParams.set('album', trackContext.album);
        if (!u.searchParams.has('language') && trackContext.language) u.searchParams.set('language', trackContext.language);
        finalUrl = u.toString();
      } catch {}
    }
    return finalUrl;
  }

  // Direct uploaded files
  if (trimmedPath.startsWith('/uploads/') || trimmedPath.startsWith('uploads/')) {
    const cleanRelative = trimmedPath.startsWith('/') ? trimmedPath : `/${trimmedPath}`;
    return `${BASE_ORIGIN}${cleanRelative}`;
  }

  // Audio: Search queries (no protocol, no slash, no audio extension) route directly to stream-youtube
  if (type === 'audio' && !trimmedPath.startsWith('http') && !trimmedPath.startsWith('/') && !trimmedPath.match(/\.(mp3|m4a|wav|aac|ogg|flac|webm)(\?.*)?$/i)) {
    const params = new URLSearchParams({ url: trimmedPath });
    if (trackContext?.id) params.set('trackId', trackContext.id);
    if (trackContext?.title) params.set('title', trackContext.title);
    if (trackContext?.artist) params.set('artist', trackContext.artist);
    if (trackContext?.album) params.set('album', trackContext.album);
    if (trackContext?.language) params.set('language', trackContext.language);
    return `${API_BASE}/utils/stream-youtube?${params.toString()}`;
  }

  // Direct iTunes/Apple Music custom schemes
  if (trimmedPath.startsWith('itunes:')) {
    return `${API_BASE}/utils/stream-youtube?url=${encodeURIComponent(trimmedPath)}`;
  }

  // External URLs (http/https)
  if (trimmedPath.startsWith('http://') || trimmedPath.startsWith('https://')) {
    const isMediaPage = trimmedPath.includes('music.apple.com') || 
                        trimmedPath.includes('spotify.com') || 
                        trimmedPath.includes('youtube.com') || 
                        trimmedPath.includes('youtu.be') ||
                        trimmedPath.includes('music.youtube.com');

    // YouTube URLs stream through stream-youtube
    if (trimmedPath.includes('youtube.com') || trimmedPath.includes('youtu.be')) {
      const params = new URLSearchParams({ url: trimmedPath });
      if (trackContext?.id) params.set('trackId', trackContext.id);
      if (trackContext?.title) params.set('title', trackContext.title);
      if (trackContext?.artist) params.set('artist', trackContext.artist);
      if (trackContext?.album) params.set('album', trackContext.album);
      if (trackContext?.language) params.set('language', trackContext.language);
      return `${API_BASE}/utils/stream-youtube?${params.toString()}`;
    }

    // Strict ban on 30s preview URLs: reroute directly to full audio streaming
    if (type === 'audio' && (trimmedPath.includes('audio-ssl') || trimmedPath.includes('mzstatic.com') || trimmedPath.includes('itunes.apple.com'))) {
      const query = `${trackContext?.artist || ''} - ${trackContext?.title || ''}`.trim() || trimmedPath;
      const params = new URLSearchParams({ url: query });
      if (trackContext?.id) params.set('trackId', trackContext.id);
      if (trackContext?.title) params.set('title', trackContext.title);
      if (trackContext?.artist) params.set('artist', trackContext.artist);
      if (trackContext?.album) params.set('album', trackContext.album);
      if (trackContext?.language) params.set('language', trackContext.language);
      return `${API_BASE}/utils/stream-youtube?${params.toString()}`;
    }

    // Direct CDN audio streams with CORS support (JioSaavn Akamai, Cloudinary, Supabase, R2)
    if (trimmedPath.includes('saavncdn.com') || trimmedPath.includes('jiosaavn.com') ||
        trimmedPath.includes('r2.dev') || trimmedPath.includes('res.cloudinary.com') ||
        trimmedPath.includes('supabase.co')) {
      return trimmedPath;
    }

    if (type === 'audio') {
      return `${API_BASE}/utils/proxy-audio?url=${encodeURIComponent(trimmedPath)}`;
    }

    // Skip proxy for trusted image CDNs
    if (!isMediaPage && (
      trimmedPath.includes('unsplash.com') || 
      trimmedPath.includes('ui-avatars.com') || 
      trimmedPath.includes('res.cloudinary.com') ||
      trimmedPath.includes('scdn.co') ||
      trimmedPath.includes('dzcdn.net') ||
      trimmedPath.includes('gettyimages.com') ||
      trimmedPath.includes('r2.dev') ||
      trimmedPath.includes('cloudflarestorage.com') ||
      trimmedPath.includes('mzstatic.com') || 
      trimmedPath.includes('saavncdn.com') ||
      trimmedPath.includes('jiosaavn.com') ||
      (trimmedPath.includes('apple.com') && !trimmedPath.includes('music.apple.com'))
    )) {
      return trimmedPath;
    }

    // Automatic salvage of Bing/Google Image search links!
    if (trimmedPath.includes('bing.com/images/search') || trimmedPath.includes('google.com/search') || trimmedPath.includes('google.co.')) {
      try {
        const urlObj = new URL(trimmedPath);
        const extractedUrl = urlObj.searchParams.get('mediaurl') || urlObj.searchParams.get('imgurl') || urlObj.searchParams.get('imgres');
        if (extractedUrl) {
          return `${API_BASE}/utils/proxy-image?url=${encodeURIComponent(extractedUrl)}`;
        }
      } catch (e) {}
    }

    const IMG_EXTS = /\.(jpg|jpeg|png|webp|gif|avif)(\?.*)?$/i;
    const isImageUrl = type === 'image' || IMG_EXTS.test(trimmedPath) || isMediaPage;
    if (isImageUrl) {
      return `${API_BASE}/utils/proxy-image?url=${encodeURIComponent(trimmedPath)}`;
    }

    return trimmedPath;
  }

  // Relative paths — prepend API base origin
  const normalizedPath = trimmedPath.startsWith('/') ? trimmedPath : `/${trimmedPath}`;
  if (normalizedPath === '/' || normalizedPath === '') {
    return type === 'image' ? '/logo.png' : undefined;
  }
  if (type === 'audio' && !normalizedPath.match(/\.(mp3|m4a|wav|aac|ogg|flac|webm)/i)) {
    return undefined;
  }
  return encodeURI(`${BASE_ORIGIN}${normalizedPath}`);
}

function artworkEndpoint() {
  return getApiBaseUrl().replace(/\/+$/, "").replace(/\/api$/, "") + "/api/albums/artwork?";
}

// Resolve only the image. No provider IDs, audio URLs or queue items are rewritten.
export function getTrackCover(track: any, kind?: "album" | "song"): string {
  if (!track) return "/logo.png";
  if (track.isArtist || track.type === "artist") return getArtistProfileImage(track);
  const playlist = track.isPlaylist || track.type === "playlist" || track.isMood ||
    (track.user && !kind && !track.isAlbum && !track.audioUrl && !track.artist);
  const album = kind ? kind === "album" : track.isAlbum || track.type === "album" || (track.type === "single" && Array.isArray(track.tracks));
  // Older API builds treat /albums/artwork as an album ID and respond with JSON.
  // Never replace a real catalogue image with a speculative lookup.
  const images = [track.coverUrl, track.artwork, track.imageUrl, track.image, track.cover,
    track.artworkUrl100, track.album?.coverUrl, track.album?.imageUrl, track.album?.image];
  const sources = images.map(value => Array.isArray(value) ? value.at(-1) : value)
    .map(value => typeof value === "string" ? value.trim() : value?.url || value?.link)
    .filter((src): src is string => typeof src === "string" && !!src && !/logo\.png|^gradient:|\/albums\/artwork\?/i.test(src));
  const apple = sources.find(src => /^https:\/\/is\d+-ssl\.mzstatic\.com\/image\/thumb\//i.test(src));
  if (apple && !playlist) return apple.replace(/\/100x100bb\.jpg$/, "/800x800bb.jpg");
  if (sources.length) return getMediaUrl(sources[0], "image") || "/logo.png";
  if (playlist) {
    const first = track.tracks?.[0];
    return first ? getTrackCover(first.track || first, "song") : "/logo.png";
  }
  const title = String(track.title || track.name || track.song || "").trim().slice(0,240);
  if (!title) return "/logo.png";
  const credit = track.artist?.name || (typeof track.artist === "string" && track.artist) ||
    track.artistName || track.artist_name || track.artists?.[0]?.name || track.album?.artist?.name || track.by ||
    (album && track.tracks?.[0]?.artist?.name) || "";
  const params = new URLSearchParams({kind:album ? "album" : "song", title});
  const artist = String(credit).trim();
  if (artist && !/^(unknown( artist)?|various artists|artist)$/i.test(artist)) params.set("artist",artist.slice(0,240));
  const release = track.album?.title || track.albumTitle || (typeof track.album === "string" && track.album);
  if (!album && release && !/^(single|unknown album)$/i.test(release)) params.set("album",String(release).slice(0,240));
  const id = String(track.id || "").match(album ? /^itunes-album-(\d+)$/ : /^itunes-(?:track-)?(\d+)$/);
  if (id) params.set("id",id[1]);
  return artworkEndpoint() + params;
}

// Let lazy images use their measured layout width and the device pixel ratio.
// Keep direct CDN URLs and user-provided artwork untouched.
export function coverCandidates(src: string) {
  if (!src.startsWith(artworkEndpoint()) || /[?&]size=/.test(src)) return undefined;
  return [128, 320, 512, 800].map(size =>
    (size === 800 ? src : src + "&size=" + size) + " " + size + "w"
  ).join(", ");
}

function portraitEndpoint() {
  const base = getApiBaseUrl().replace(/\/+$/, "").replace(/\/api$/, "");
  return base + "/api/artists/portrait?name=";
}

// Use the same artist identity for cached searches, saved artists and catalogue cards.
export function getArtistProfileImage(artist: { name?: string; title?: string } | string | null | undefined): string {
  const name = (typeof artist === "string" ? artist : artist?.name || artist?.title || "").normalize("NFKC").trim().replace(/\s+/g, " ");
  if (!name || name.length > 160 || /^https?:/i.test(name)) return "/logo.png";
  return portraitEndpoint() + encodeURIComponent(name);
}

export function cleanTitle(title?: string | null): string {
 return formatDisplayTitle(title);
}

/**
 * Universal Text Normalization Engine
 * Follows strict rules:
 * 1) Removes brackets and their contents () [] {}
 * 2) Trims whitespace
 * 3) Converts to lowercase
 * 4 & 5) Applies Title Case appropriately (Capitalizes first letter of every word)
 * 6) Preserves numbers and unique chars
 */
/**
 * Universal Text Normalization Engine
 * Strictly follows the Zenify formatting protocol.
 */
export function decodeHtmlEntities(input?: string | null): string {
  if (!input) return "";
  return input
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&#(\d+);/g, (_, dec) => String.fromCharCode(dec))
    .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => String.fromCharCode(parseInt(hex, 16)));
}

export function formatDisplayTitle(input?: string | null): string {
 if (!input) return "";

 // 1. Identify and preserve bracketed content containing version/credit keywords.
 // e.g. (feat. artist), (Sped Up), [Instrumental], (Remix), (Lofi Flip)
 let text = decodeHtmlEntities(input);
 const bracketRegex = /([\(\[\{][^\)\]\}]*[\)\]\}])/g;
 
 const keepKeywords = [
 'feat', 'featuring', 'sped', 'slow', 'reverb', 
 'instrumental', 'acapella', 'remix', 'flip', 'prod', 
 'version', 'mix', 'live', 'acoustic', 'cover', 'edit',
 'original', 'extended', 'radio', 'slowed',
 'lofi', 'lo-fi', 're-imagined', 'reimagined', 'remaster', 'remastered',
 'deluxe', 're-recorded', 'rerecorded', 're-imagine', 'reimagine',
 'mashup', 'bootleg', 'nightcore', 'vip', 'club', 'dub', 'bass',
  'tamil', 'telugu', 'hindi', 'kannada', 'malayalam', 'punjabi', 'bengali', 'marathi', 'gujarati', 'english', 'japanese', 'korean', 'mandarin', 'spanish',
  'part', 'chapter', 'pt', 'vol', 'volume', 'season', 'ost', 'soundtrack', 'theme', 'score'
 ];
 
 // Replace brackets that do NOT contain keep keywords with empty string
 text = text.replace(bracketRegex, (match) => {
 const lowerMatch = match.toLowerCase();
 const shouldKeep = keepKeywords.some(keyword => lowerMatch.includes(keyword));
 return shouldKeep ? match : '';
 });

 // 2. Strip bare noise words/phrases outside of brackets.
 // These are common YouTube/SoundCloud suffix patterns that don't add value.
 // We only remove them if they appear as standalone words/phrases (not part of the actual song name).
 const noisePhrases = [
 /\bvideo\s+song\b/gi,
 /\bofficial\s+video\b/gi,
 /\bofficial\s+audio\b/gi,
 /\bofficial\s+music\s+video\b/gi,
 /\bofficial\s+lyric\s+video\b/gi,
 /\bofficial\s+hd\s+video\b/gi,
 /\blyric\s+video\b/gi,
 /\bfull\s+video\b/gi,
 /\bfull\s+song\b/gi,
 /\bhd\s+video\b/gi,
 /\b4k\s+video\b/gi,
 /\bofficial\b/gi,
 /\blyrics?\b(?!\s*version)/gi, // "Lyrics" but not "Lyrics Version"
 /\bvisualizer\b/gi,
 /\baudio\s+visualizer\b/gi,
 /\bpromo\b/gi,
 /\bsingle\b(?!\s+mix)/gi, // "Single" but not "Single Mix"
 /\bteaser\b/gi,
 /\btrailer\b/gi,
 /\b(?:hd|hq|4k|8k|1080p|720p)\b/gi,
 ];

 for (const pattern of noisePhrases) {
 text = text.replace(pattern, '');
 }

 // Remove leftover separator characters at the end: | - ,
 text = text.replace(/[\|\-–—,]+\s*$/, '').trim();

 // Remove double spaces left over by deletions
 text = text.replace(/\s+/g, ' ').trim();

 // 3. Case normalization: Convert entire text to lowercase first
 text = text.toLowerCase();

 // 4. Capitalization: Capitalize strings and handle brackets properly
 text = text.trim()
 .split(' ')
 .filter(word => word.length > 0)
 .map(word => {
 // Handle capitalization inside brackets e.g. (feat. -> (Feat.
 if (word.startsWith('(') || word.startsWith('[') || word.startsWith('{')) {
 if (word.length > 1) {
 return word.charAt(0) + word.charAt(1).toUpperCase() + word.slice(2);
 }
 return word;
 }
 return word.charAt(0).toUpperCase() + word.slice(1);
 })
 .join(' ');

  return text || (input ? input.trim() : String());
}

export const PROTECTED_ARTISTS = [
  "simon & garfunkel",
  "simon and garfunkel",
  "crosby, stills, nash & young",
  "crosby, stills, nash and young",
  "brooks & dunn",
  "brooks and dunn",
  "hall & oates",
  "hall and oates",
  "earth, wind & fire",
  "earth, wind and fire",
  "kool & the gang",
  "kool and the gang",
  "florence + the machine",
  "florence and the machine",
  "mumford & sons",
  "mumford and sons",
  "iron & wine",
  "iron and wine",
  "raghu dixit project",
  "the local train"
];

export const HONORIFIC_TITLES = [
  "thenisai thendral",
  "isaignani",
  "isai gnani",
  "isai puyal",
  "isaipuyal",
  "padmashri",
  "padma shri",
  "padmabhushan",
  "padma bhushan",
  "padmavibhushan",
  "padma vibhushan",
  "maestro",
  "kavignar",
  "makkal thilagam",
  "nadigar thilagam",
  "puratchi thalaivar",
  "puratchi thalaivi",
  "captain",
  "dr.",
  "dr",
  "sir"
];

export function stripHonorifics(name: string): string {
  if (!name) return "";
  let clean = name.trim();
  for (const h of HONORIFIC_TITLES) {
    const escaped = h.replace(/[.*+?^\$\{\}()|[\]\\]/g, '\\$&');
    const reg = new RegExp('^' + escaped + '\\s+', 'i');
    clean = clean.replace(reg, '').trim();
  }
  return clean || name.trim();
}

export const ARTIST_DELIMITER_REGEX = /(?:\s*,\s*|\s*[/\\|•·]\s*|\s+(?:&|and|feat\.?|ft\.?|featuring|with|vs\.?|[xX])\s+|\s*&\s*)/i;

/**
 * Splits raw artist strings on common delimiters (&, comma, feat, ft, etc.)
 * Preserves recognized multi-word protected groups (e.g. "Simon & Garfunkel")
 * and strips common honorific titles (e.g. "Thenisai Thendral Deva" -> "Deva").
 */
export function splitArtistNames(raw: string | string[]): string[] {
  if (!raw) return [];
  const list = Array.isArray(raw) ? raw : [raw];
  const result: string[] = [];
  for (const item of list) {
    if (typeof item !== 'string') continue;
    const sanitized = item.replace(/^[\s,;&/|•·\-–—]+|[\s,;&/|•·\-–—]+$/g, '').trim();
    if (!sanitized) continue;

    const lower = sanitized.toLowerCase();
    if (PROTECTED_ARTISTS.some(p => p === lower || lower === p.replace(/&/g, 'and'))) {
      result.push(stripHonorifics(sanitized));
      continue;
    }

    const parts = sanitized
      .split(ARTIST_DELIMITER_REGEX)
      .map(p => p.replace(/^[\s,;&/|•·\-–—]+|[\s,;&/|•·\-–—]+$/g, '').trim())
      .map(p => stripHonorifics(p))
      .filter(p => p.length > 0 && !/^\d+$/.test(p) && !/^itunes\s*artist/i.test(p));
    result.push(...parts);
  }
  return result;
}

/**
 * Universal Artist Formatting
 * Combines the main artist with featured artists and applies consistent capitalization.
 */
export function formatArtists(track: any, fallback: string = "Unknown Artist"): string {
  if (!track) return fallback;

  const seen = new Set<string>();
  const parts: string[] = [];

  const add = (name: string, role?: string) => {
    if (!name || typeof name !== 'string') return;
    const split = splitArtistNames(name);
    for (const item of split) {
      const clean = item.replace(/^[\s,;&/|•·\-–—]+|[\s,;&/|•·\-–—]+$/g, '').trim();
      if (!clean || clean.length < 2 || /^\d+$/.test(clean) || /^itunes\s*artist/i.test(clean)) continue;
      const lower = clean.toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        const title = formatDisplayTitle(clean);
        parts.push(role ? `${title} (${role})` : title);
      }
    }
  };

  // 1. Main artist is the composer / music director
  const rawComposers = track.composers || 
                       track.music || 
                       track.musicDirector || 
                       track.more_info?.music || 
                       track.more_info?.composer || 
                       track.album?.musicDirector || 
                       track.album?.composer;
  const rawBgm = track.bgmComposer || track.bgm || track.more_info?.bgm;

  let hasComposer = false;
  if (rawComposers) {
    add(String(rawComposers));
    hasComposer = parts.length > 0;
  }
  if (rawBgm) {
    add(String(rawBgm), "BGM");
  }

  // 2. Primary artist from all metadata shapes
  let rawPrimary = "";
  if (Array.isArray(track.artists) && track.artists.length > 0) {
    const first = track.artists[0];
    rawPrimary = typeof first === 'string' ? first : (first?.name || first?.profile?.name || "");
  }
  if (!rawPrimary && Array.isArray(track.artists?.items) && track.artists.items.length > 0) {
    const first = track.artists.items[0];
    rawPrimary = first?.profile?.name || first?.name || "";
  }
  if (!rawPrimary && track.artist) {
    rawPrimary = typeof track.artist === 'string' ? track.artist : (track.artist.name || "");
  }
  if (!rawPrimary && track.artistName) {
    rawPrimary = track.artistName;
  }
  if (!rawPrimary && track.primaryArtists) {
    rawPrimary = track.primaryArtists;
  }
  if (!rawPrimary && track.more_info?.primary_artists) {
    rawPrimary = track.more_info.primary_artists;
  }
  if (!rawPrimary && track.album?.artist?.name) {
    rawPrimary = track.album.artist.name;
  }
  if (!rawPrimary && typeof track.album?.artist === 'string') {
    rawPrimary = track.album.artist;
  }
  if (!rawPrimary && track.subtitle && typeof track.subtitle === 'string') {
    if (!/^\d{4}\b/i.test(track.subtitle) && !/\bsong\b/i.test(track.subtitle)) {
      rawPrimary = track.subtitle;
    }
  }

  if (!hasComposer && rawPrimary) {
    add(rawPrimary);
  }

  // 3. Secondary artists: Singers
  const rawSingers = track.singers || 
                     track.more_info?.singers || 
                     track.singer || 
                     track.vocals || 
                     track.sungBy;
  if (rawSingers) {
    add(String(rawSingers), "Singer");
  } else if (hasComposer && rawPrimary) {
    add(rawPrimary, "Singer");
  }

  // 4. Secondary artists: Lyricists
  const rawLyricists = track.lyricist || 
                       track.lyricists || 
                       track.more_info?.lyricist || 
                       track.more_info?.lyrics;
  if (rawLyricists) {
    add(String(rawLyricists), "Lyricist");
  }

  // 5. Featured / other credits
  if (track.featuredArtists) {
    add(String(track.featuredArtists), "Featured");
  }

  // 6. Explicit artistMap if available
  if (track.more_info?.artistMap?.primary_artists && Array.isArray(track.more_info.artistMap.primary_artists)) {
    for (const pa of track.more_info.artistMap.primary_artists) {
      if (pa?.name) add(pa.name);
    }
  }

  if (parts.length === 0) return fallback;
  return parts.join(' • ');
}

/**
 * Safely resolves the navigation target for an artist from any track/artist object
 */
export function getArtistTarget(trackOrArtist: any): string | null {
  if (!trackOrArtist) return null;
  // If track has explicit artistId and the artist name is not a combo string
  if (typeof trackOrArtist.artist === 'object' && trackOrArtist.artist?.name) {
    const parts = splitArtistNames(trackOrArtist.artist.name);
    if (parts.length > 1) {
      // If combo, point to the first primary artist's individual page
      return `/artist/${encodeURIComponent(parts[0])}`;
    }
    if (trackOrArtist.artist.id) return `/artist/${trackOrArtist.artist.id}`;
    return `/artist/${encodeURIComponent(trackOrArtist.artist.name)}`;
  }
  if (trackOrArtist.artistId) {
    const name = trackOrArtist.artistName || trackOrArtist.artist?.name;
    if (name) {
      const parts = splitArtistNames(name);
      if (parts.length > 1) return `/artist/${encodeURIComponent(parts[0])}`;
    }
    return `/artist/${trackOrArtist.artistId}`;
  }
  if (typeof trackOrArtist.artist === 'string' && trackOrArtist.artist.trim()) {
    const parts = splitArtistNames(trackOrArtist.artist.trim());
    return `/artist/${encodeURIComponent(parts[0] || trackOrArtist.artist.trim())}`;
  }
  if (trackOrArtist.artistName && typeof trackOrArtist.artistName === 'string') {
    const parts = splitArtistNames(trackOrArtist.artistName.trim());
    return `/artist/${encodeURIComponent(parts[0] || trackOrArtist.artistName.trim())}`;
  }
  if (trackOrArtist.id && (trackOrArtist.name || trackOrArtist.follower_count !== undefined)) return `/artist/${trackOrArtist.id}`;
  if (trackOrArtist.name && typeof trackOrArtist.name === 'string') {
    const parts = splitArtistNames(trackOrArtist.name.trim());
    return `/artist/${encodeURIComponent(parts[0] || trackOrArtist.name.trim())}`;
  }
  return null;
}
