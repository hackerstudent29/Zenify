"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.ExternalMetadataService = exports.runYtDlp = void 0;
const axios_1 = __importDefault(require("axios"));
const child_process_1 = require("child_process");
const path_1 = __importDefault(require("path"));
const fs_1 = __importDefault(require("fs"));
const os_1 = __importDefault(require("os"));
const cloudinary_1 = __importDefault(require("../utils/cloudinary"));
const s3_1 = require("../utils/s3");
const lyrics_enhancement_service_1 = require("./lyrics-enhancement.service");
const system_settings_service_1 = require("./system-settings.service");
const security_1 = require("../utils/security");
const innertube_artwork_1 = require("../utils/innertube-artwork");
// Dynamic imports for ESM modules if needed, or stick to require if it's simpler for these libs
const fetch = require('node-fetch');
const spotifyUrlInfo = require('spotify-url-info')(fetch);
const spotifyUri = require('spotify-uri');
const cheerio = require('cheerio');
function getCookieArgs() {
    if (process.env.YOUTUBE_COOKIES) {
        try {
            const cookiesPath = path_1.default.join(os_1.default.tmpdir(), 'yt-cookies.txt');
            fs_1.default.writeFileSync(cookiesPath, Buffer.from(process.env.YOUTUBE_COOKIES, 'base64').toString('utf-8'));
            return ['--cookies', cookiesPath];
        }
        catch (e) {
            console.error('[ExternalMetadata] Failed to parse YOUTUBE_COOKIES env var', e);
        }
    }
    return [];
}
const getYTRunner = () => {
    const localExe = path_1.default.resolve(process.cwd(), 'yt-dlp.exe');
    if (fs_1.default.existsSync(localExe)) {
        console.log(`[ExternalMetadata] Using local yt-dlp binary: "${localExe}"`);
        return { executable: localExe, prefixArgs: [], cookieArgs: getCookieArgs() };
    }
    const candidates = [
        { executable: 'yt-dlp', prefixArgs: [] },
        { executable: 'python', prefixArgs: ['-m', 'yt_dlp'] },
        { executable: 'python3', prefixArgs: ['-m', 'yt_dlp'] },
        { executable: '/usr/local/bin/yt-dlp', prefixArgs: [] },
        { executable: '/usr/bin/yt-dlp', prefixArgs: [] }
    ];
    for (const cand of candidates) {
        try {
            (0, child_process_1.execFileSync)(cand.executable, [...cand.prefixArgs, '--version'], { stdio: 'ignore', timeout: 3000 });
            console.log(`[ExternalMetadata] Probe success for yt-dlp command: "${cand.executable} ${cand.prefixArgs.join(' ')}"`);
            return { executable: cand.executable, prefixArgs: cand.prefixArgs, cookieArgs: getCookieArgs() };
        }
        catch {
            // Try next candidate
        }
    }
    console.warn('[ExternalMetadata] All yt-dlp probes failed. Falling back to environment-based logic.');
    if (process.env.NODE_ENV !== 'production') {
        return { executable: 'python', prefixArgs: ['-m', 'yt_dlp'], cookieArgs: getCookieArgs() };
    }
    else if (fs_1.default.existsSync('/usr/local/bin/yt-dlp')) {
        return { executable: '/usr/local/bin/yt-dlp', prefixArgs: [], cookieArgs: getCookieArgs() };
    }
    else {
        return { executable: 'yt-dlp', prefixArgs: [], cookieArgs: getCookieArgs() };
    }
};
const ytRunner = getYTRunner();
console.log(`[ExternalMetadata] Using yt-dlp executable: "${ytRunner.executable}" with prefix [${ytRunner.prefixArgs.join(' ')}]`);
const runYtDlp = (args, options) => {
    return (0, security_1.safeExecFile)(ytRunner.executable, ['--js-runtimes', 'node', ...ytRunner.prefixArgs, ...ytRunner.cookieArgs, ...args], options);
};
exports.runYtDlp = runYtDlp;
// In-memory cache for audio search results to prevent redundant slow searches
const audioSearchCache = new Map();
const inFlightAudioSearches = new Map();
const CACHE_TTL = 1000 * 60 * 30; // 30 minutes
const youtubeSearchCache = new Map();
const ytMusicFeedCache = new Map();
// Optional Diagnostic: Test yt-dlp version on start if in prod
if (process.env.NODE_ENV === 'production') {
    (0, exports.runYtDlp)(['--version'])
        .then(({ stdout }) => console.log(`[ExternalMetadata] yt-dlp version: ${stdout.trim()}`))
        .catch(err => console.error(`[ExternalMetadata] CRITICAL: yt-dlp failed diagnostic! ${err.message}`));
}
class ExternalMetadataService {
    static clearInnerTubeCaches() {
        youtubeSearchCache.clear();
        ytMusicFeedCache.clear();
        audioSearchCache.clear();
    }
    static async fetchFromUrl(url) {
        url = url.trim();
        let metadata = {
            title: '',
            artist: '',
            cover: '',
        };
        let isUrl = url.startsWith('http');
        if (!isUrl) {
            // Treat as search query "Artist - Title"
            if (url.includes(' - ')) {
                const parts = url.split(' - ');
                metadata.title = parts[1].trim();
                metadata.artist = parts[0].trim();
            }
            else {
                metadata.title = url;
            }
            return metadata;
        }
        if (!(0, security_1.isSafePublicUrl)(url)) {
            metadata.error = "Invalid or restricted target URL";
            return metadata;
        }
        try {
            // Priority 0: Instagram
            if (url.includes('instagram.com/p/') || url.includes('instagram.com/reel/')) {
                try {
                    const match = url.match(/instagram\.com\/(?:p|reel)\/([a-zA-Z0-9_-]+)/);
                    if (match && match[1]) {
                        const shortcode = match[1];
                        const mediaUrl = `https://www.instagram.com/p/${shortcode}/media/?size=l`;
                        const res = await axios_1.default.get(mediaUrl, {
                            maxRedirects: 0,
                            validateStatus: () => true,
                            timeout: 5000,
                            headers: {
                                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
                            }
                        });
                        const redirectUrl = res.headers.location || mediaUrl;
                        metadata.title = `Instagram Post ${shortcode}`;
                        metadata.artist = 'Instagram';
                        metadata.cover = redirectUrl;
                        return metadata;
                    }
                }
                catch (instaErr) {
                    console.warn('[Instagram] Fetch failed:', instaErr.message);
                }
            }
            // Priority 1A: YouTube / YouTube Music API
            if (url.includes('youtube.com') || url.includes('youtu.be')) {
                try {
                    const isPlaylist = url.includes('list=') && !url.includes('watch?v=') && !url.includes('youtu.be/');
                    if (isPlaylist) {
                        try {
                            const { stdout } = await (0, exports.runYtDlp)(['--dump-single-json', '--flat-playlist', url]);
                            const playlist = JSON.parse(stdout);
                            metadata.title = playlist.title || "YouTube Playlist";
                            metadata.artist = playlist.uploader || playlist.channel || "Various Artists";
                            metadata.isCollection = true;
                            // Set cover artwork (best available thumbnail)
                            if (playlist.thumbnails && playlist.thumbnails.length > 0) {
                                metadata.cover = playlist.thumbnails[playlist.thumbnails.length - 1].url;
                            }
                            else if (playlist.thumbnail) {
                                metadata.cover = playlist.thumbnail;
                            }
                            else {
                                metadata.cover = '/logo.png';
                            }
                            const entries = playlist.entries || [];
                            metadata.tracks = entries.map((entry, i) => {
                                const videoId = entry.id || (entry.url && entry.url.match(/(?:v=|youtu\.be\/)([a-zA-Z0-9_-]{11})/)?.[1]);
                                const watchUrl = videoId ? `https://www.youtube.com/watch?v=${videoId}` : (entry.url || entry.webpage_url);
                                const streamProxyUrl = watchUrl ? `/api/utils/stream-youtube?url=${encodeURIComponent(watchUrl)}` : undefined;
                                const trackCover = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(entry.thumbnails?.[entry.thumbnails.length - 1]?.url || metadata.cover, { videoId, kind: 'song' }) || metadata.cover;
                                let rawTitle = (entry.title || `Track ${i + 1}`).trim();
                                let trackArtist = entry.uploader || entry.channel || metadata.artist;
                                let trackTitle = rawTitle;
                                // Clean brackets noise and split "Artist - Title" or "Artist | Title"
                                if (rawTitle.includes(' - ') || rawTitle.includes(' | ')) {
                                    const parts = rawTitle.split(/ - | \| /);
                                    if (parts.length >= 2) {
                                        trackArtist = parts[0].trim();
                                        trackTitle = parts.slice(1).join(' - ').replace(/\[.*?\]/g, '').replace(/\(Official.*?\)/ig, '').trim();
                                    }
                                }
                                return {
                                    title: trackTitle || rawTitle,
                                    artist: trackArtist || metadata.artist,
                                    duration: entry.duration || undefined,
                                    trackNumber: i + 1,
                                    audioUrl: watchUrl || undefined,
                                    previewUrl: streamProxyUrl || undefined,
                                    cover: trackCover
                                };
                            });
                        }
                        catch (playlistErr) {
                            console.warn('YouTube playlist fetch failed:', playlistErr);
                            metadata.error = "Failed to fetch YouTube playlist. Please check the URL and try again.";
                        }
                        return metadata;
                    }
                    else {
                        const videoIdMatch = url.match(/(?:v=|youtu\.be\/)([a-zA-Z0-9_-]{11})/);
                        const cleanUrl = videoIdMatch
                            ? `https://www.youtube.com/watch?v=${videoIdMatch[1]}`
                            : url;
                        const videoId = videoIdMatch ? videoIdMatch[1] : null;
                        let video = null;
                        try {
                            const { stdout } = await (0, exports.runYtDlp)(['--dump-json', '--no-playlist', cleanUrl]);
                            video = JSON.parse(stdout);
                        }
                        catch (ytDlpErr) {
                            console.warn('[YouTube] yt-dlp --dump-json failed, trying oEmbed fallback:', ytDlpErr.message?.slice(0, 80));
                            // Fallback: use YouTube oEmbed API for title/author (no auth needed)
                            if (videoId) {
                                try {
                                    const oembedRes = await axios_1.default.get(`https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=${videoId}&format=json`, { timeout: 5000 });
                                    video = {
                                        id: videoId,
                                        title: oembedRes.data.title || `YouTube Video`,
                                        uploader: oembedRes.data.author_name || 'Unknown Artist',
                                        thumbnail: `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`,
                                        thumbnails: [
                                            { url: `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`, width: 1280 },
                                            { url: `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`, width: 1280 },
                                        ],
                                        duration: null,
                                    };
                                    console.log(`[YouTube] oEmbed fallback success: "${video.title}" by "${video.uploader}"`);
                                }
                                catch (oembedErr) {
                                    console.warn('[YouTube] oEmbed fallback also failed:', oembedErr.message?.slice(0, 60));
                                    // Last resort: construct minimal metadata from video ID
                                    video = {
                                        id: videoId,
                                        title: `YouTube Video`,
                                        uploader: 'Unknown Artist',
                                        thumbnail: `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`,
                                        thumbnails: [{ url: `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`, width: 1280 }],
                                        duration: null,
                                    };
                                }
                            }
                        }
                        if (!video) {
                            console.warn('[YouTube] Could not extract any metadata for URL:', url);
                        }
                        else {
                            metadata.title = video.track || (video.title || '').replace(/\[.*?\]/g, '').replace(/\(Official.*?\)/ig, '').trim() || 'Unknown Title';
                            metadata.artist = video.artist || video.uploader || video.channel || "Unknown Artist";
                            metadata.album = video.album || undefined;
                            metadata.duration = video.duration || undefined;
                            // Parse credits from YouTube description
                            const parsedCredits = ExternalMetadataService.parseCreditsFromDescription(video.description || '');
                            // Refine metadata BEFORE retrieving the high quality square cover
                            ExternalMetadataService.refineMetadata(metadata);
                            // Try to get HQ square cover and details from iTunes/YouTube Music
                            const itunesTrack = await ExternalMetadataService.getITunesTrackInfo(metadata.title, metadata.artist, video.album);
                            if (itunesTrack) {
                                metadata.title = itunesTrack.trackName || metadata.title;
                                metadata.artist = itunesTrack.artistName || metadata.artist;
                                metadata.album = itunesTrack.collectionName || metadata.album;
                                metadata.genre = itunesTrack.primaryGenreName || metadata.genre;
                                metadata.releaseDate = itunesTrack.releaseDate || metadata.releaseDate;
                                metadata.composers = itunesTrack.composerName || parsedCredits.composers || undefined;
                                let hqArt = itunesTrack.artworkUrl100 || itunesTrack.artworkUrl60;
                                if (hqArt) {
                                    metadata.cover = hqArt.replace(/[0-9]+x[0-9]+[a-zA-Z]*/i, '1000x1000bb');
                                }
                                console.log(`[Artwork] Successfully matched and updated track details via iTunes: "${metadata.title}" by "${metadata.artist}"`);
                            }
                            else {
                                const refinedCover = await ExternalMetadataService.getHighQualitySquareCover(metadata.title, metadata.artist, video.album);
                                if (refinedCover) {
                                    metadata.cover = refinedCover;
                                }
                                else if (video.thumbnails && video.thumbnails.length > 0) {
                                    const sortedThumbs = [...video.thumbnails]
                                        .filter((t) => t && t.url)
                                        .sort((a, b) => (b.width || 0) - (a.width || 0));
                                    metadata.cover = sortedThumbs[0]?.url || video.thumbnail || `https://i.ytimg.com/vi/${video.id}/maxresdefault.jpg`;
                                }
                                else if (video.thumbnail) {
                                    metadata.cover = video.thumbnail;
                                }
                                else if (videoId) {
                                    metadata.cover = `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`;
                                }
                                metadata.composers = parsedCredits.composers || parsedCredits.lyricists || undefined;
                            }
                            // Promote actual artists over generic label channels if found in description
                            const lowerArtist = (metadata.artist || '').toLowerCase();
                            const isLabelChannel = lowerArtist.includes('music') ||
                                lowerArtist.includes('records') ||
                                lowerArtist.includes('t-series') ||
                                lowerArtist.includes('vevo') ||
                                lowerArtist.includes('channel') ||
                                lowerArtist.includes('label') ||
                                lowerArtist.includes('entertainment') ||
                                lowerArtist.includes('india');
                            if (isLabelChannel && (parsedCredits.singers || parsedCredits.composers)) {
                                const promotedArtist = parsedCredits.singers || parsedCredits.composers;
                                console.log(`[Metadata] Promoting description credit "${promotedArtist}" as artist (replaced label channel "${metadata.artist}")`);
                                metadata.artist = promotedArtist;
                            }
                            // Extract featured artists from singers
                            if (parsedCredits.singers) {
                                const mainArtist = metadata.artist.toLowerCase();
                                const singersList = parsedCredits.singers.split(/,|\band\b|&/i).map(s => s.trim()).filter(s => s.length > 1);
                                const featured = singersList.filter(s => !mainArtist.includes(s.toLowerCase()) && !s.toLowerCase().includes(mainArtist));
                                if (featured.length > 0) {
                                    metadata.featuredArtists = featured.join(', ');
                                }
                            }
                            if (video.description) {
                                metadata.description = video.description.substring(0, 500);
                            }
                        }
                    }
                }
                catch (ytErr) {
                    console.warn('[YouTube] Outer fetch failed:', ytErr.message?.slice(0, 80));
                }
            }
            // Priority 0: Spotify (Using RapidAPI spotify81 with fallback to spotify-url-info)
            else if (url.includes('spotify.com')) {
                try {
                    let rapidSuccess = false;
                    try {
                        const spotifyApiKey = await system_settings_service_1.SystemSettingsService.getSpotifyApiKey();
                        if (spotifyApiKey) {
                            const typeMatch = url.match(/(track|album|playlist)\/([a-zA-Z0-9]+)/);
                            if (typeMatch) {
                                const type = typeMatch[1];
                                const id = typeMatch[2];
                                if (type === 'track') {
                                    // Tier 1: Spotify81 Tracks
                                    try {
                                        const res = await axios_1.default.get(`https://spotify81.p.rapidapi.com/tracks?ids=${id}`, {
                                            headers: { 'x-rapidapi-key': spotifyApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                                            timeout: 5000
                                        });
                                        if (res.data && res.data.tracks && res.data.tracks[0]) {
                                            const t = res.data.tracks[0];
                                            metadata.title = t.name;
                                            metadata.artist = t.artists?.[0]?.name || "Unknown Artist";
                                            metadata.cover = t.album?.images?.[0]?.url || "";
                                            metadata.duration = Math.floor((t.duration_ms || 0) / 1000);
                                            metadata.previewUrl = undefined;
                                            metadata.audioUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(url)}`;
                                            if (t.album?.name)
                                                metadata.album = t.album.name;
                                            rapidSuccess = true;
                                        }
                                    }
                                    catch (e1) {
                                        console.warn('[Spotify] spotify81 track lookup failed:', e1.message);
                                    }
                                    // Tier 2: Spotify23 Track Fallback
                                    if (!rapidSuccess) {
                                        try {
                                            const res23 = await axios_1.default.get(`https://spotify23.p.rapidapi.com/tracks/?ids=${id}`, {
                                                headers: { 'x-rapidapi-key': spotifyApiKey, 'x-rapidapi-host': 'spotify23.p.rapidapi.com' },
                                                timeout: 5000
                                            });
                                            if (res23.data && res23.data.tracks && res23.data.tracks[0]) {
                                                const t = res23.data.tracks[0];
                                                metadata.title = t.name;
                                                metadata.artist = t.artists?.[0]?.name || "Unknown Artist";
                                                metadata.cover = t.album?.images?.[0]?.url || "";
                                                metadata.duration = Math.floor((t.duration_ms || 0) / 1000);
                                                if (t.album?.name)
                                                    metadata.album = t.album.name;
                                                rapidSuccess = true;
                                            }
                                        }
                                        catch (e2) {
                                            console.warn('[Spotify] spotify23 track lookup failed:', e2.message);
                                        }
                                    }
                                }
                                else if (type === 'album') {
                                    // Tier 1: Spotify81 Albums
                                    try {
                                        const res = await axios_1.default.get(`https://spotify81.p.rapidapi.com/albums?ids=${id}`, {
                                            headers: { 'x-rapidapi-key': spotifyApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                                            timeout: 5000
                                        });
                                        if (res.data && res.data.albums && res.data.albums[0]) {
                                            const a = res.data.albums[0];
                                            metadata.title = a.name;
                                            metadata.artist = a.artists?.[0]?.name || "Unknown Artist";
                                            metadata.cover = a.images?.[0]?.url || "";
                                            metadata.isCollection = true;
                                            if (a.release_date)
                                                metadata.releaseDate = a.release_date;
                                            if (a.tracks && a.tracks.items) {
                                                metadata.tracks = a.tracks.items.map((t, i) => ({
                                                    title: t.name,
                                                    artist: t.artists?.[0]?.name || metadata.artist,
                                                    duration: Math.floor((t.duration_ms || 0) / 1000),
                                                    trackNumber: t.track_number || i + 1,
                                                    cover: metadata.cover
                                                }));
                                            }
                                            rapidSuccess = true;
                                        }
                                    }
                                    catch (e1) {
                                        console.warn('[Spotify] spotify81 album lookup failed:', e1.message);
                                    }
                                }
                            }
                        }
                    }
                    catch (err) {
                        console.warn('[Spotify] RapidAPI fetch failed, falling back to spotify-url-info:', err.message);
                    }
                    if (!rapidSuccess) {
                        const tracks = await spotifyUrlInfo.getTracks(url);
                        const details = await spotifyUrlInfo.getDetails(url);
                        if (details && details.preview) {
                            metadata.title = details.preview.title;
                            metadata.artist = details.preview.artist || details.preview.description?.split(' · ')[0] || "Unknown Artist";
                            metadata.cover = details.preview.image;
                            metadata.previewUrl = undefined;
                            metadata.audioUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(url)}`;
                            const parsed = spotifyUri.parse(url);
                            if (parsed.type === 'album' || parsed.type === 'playlist') {
                                metadata.isCollection = true;
                            }
                            if (tracks && tracks.length > 0) {
                                metadata.tracks = tracks.map((t, i) => ({
                                    title: t.name,
                                    artist: t.artist || t.artists?.[0]?.name || metadata.artist,
                                    duration: Math.floor((t.duration || t.duration_ms || 0) / 1000),
                                    trackNumber: i + 1,
                                    cover: t.cover || t.image || t.thumbnailUrl || (t.images && t.images[0]?.url) || metadata.cover,
                                    previewUrl: undefined,
                                    audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${t.artist || t.artists?.[0]?.name || metadata.artist} - ${t.name}`)}`
                                }));
                            }
                        }
                    }
                }
                catch (spErr) {
                    console.warn('Spotify fallback fetch failed, falling back to generic scraper:', spErr);
                }
            }
            // Priority 0.5: SoundCloud (Using soundcloud-api4)
            else if (url.includes('soundcloud.com')) {
                try {
                    const scApiKey = await system_settings_service_1.SystemSettingsService.getSoundcloudApiKey();
                    if (scApiKey) {
                        const res = await axios_1.default.get(`https://soundcloud-api4.p.rapidapi.com/api/track/info?url=${encodeURIComponent(url)}`, {
                            headers: {
                                'x-rapidapi-key': scApiKey,
                                'x-rapidapi-host': 'soundcloud-api4.p.rapidapi.com'
                            },
                            timeout: 5000
                        });
                        const t = res.data;
                        if (t && t.title) {
                            metadata.title = t.title.replace(/\[.*?\]/g, '').trim();
                            metadata.artist = t.user?.username || t.user?.full_name || 'Unknown Artist';
                            metadata.cover = (t.artwork_url || t.user?.avatar_url || '').replace('-large', '-t500x500');
                            metadata.duration = Math.floor((t.duration || 0) / 1000);
                            metadata.genre = t.genre || undefined;
                        }
                    }
                }
                catch (scErr) {
                    console.warn('[SoundCloud] RapidAPI fetch failed:', scErr.message);
                }
            }
            // Priority 1: Apple Music iTunes API (Very Reliable)
            else if (url.includes('music.apple.com')) {
                try {
                    const isPlaylist = url.includes('/playlist/');
                    const trackIdMatch = url.match(/[?&]i=(\d+)/);
                    const collectionIdMatch = url.match(/\/id(\d+)/) || url.match(/\/album\/[^\/]+\/(\d+)/);
                    const countryMatch = url.match(/apple\.com\/([a-z]{2})\//);
                    const country = countryMatch ? countryMatch[1] : 'us';
                    if (trackIdMatch) {
                        const id = trackIdMatch[1];
                        // Try multiple country codes — some tracks are only in certain stores
                        const countriesToTry = [country, 'us', 'gb', 'in'].filter((c, i, a) => a.indexOf(c) === i);
                        let result = null;
                        for (const c of countriesToTry) {
                            try {
                                const itunesRes = await axios_1.default.get(`https://itunes.apple.com/lookup?id=${id}&country=${c}`, { timeout: 5000 });
                                if (itunesRes.data.results && itunesRes.data.results[0]) {
                                    result = itunesRes.data.results[0];
                                    break;
                                }
                            }
                            catch { /* try next country */ }
                        }
                        if (result) {
                            metadata.title = result.trackName || '';
                            metadata.artist = result.artistName || '';
                            metadata.cover = (result.artworkUrl100 || '').replace('100x100bb', '800x800bb');
                            metadata.album = result.collectionName;
                            metadata.genre = result.primaryGenreName;
                            if (result.releaseDate) {
                                metadata.releaseDate = result.releaseDate;
                            }
                            if (result.previewUrl) {
                                metadata.previewUrl = result.previewUrl;
                            }
                            // --- Featured Artists extraction from artist name ---
                            const artistName = result.artistName || '';
                            if (artistName.includes(' & ')) {
                                const artists = artistName.split(' & ').map((a) => a.trim());
                                metadata.artist = artists[0]; // Primary artist
                                metadata.featuredArtists = artists.slice(1).join(', ');
                            }
                            else if (artistName.includes(', ')) {
                                const artists = artistName.split(', ').map((a) => a.trim());
                                metadata.artist = artists[0];
                                metadata.featuredArtists = artists.slice(1).join(', ');
                            }
                            // --- Extract "feat." from title ---
                            if (metadata.title.toLowerCase().includes(' feat. ')) {
                                const featParts = metadata.title.split(/ feat\. /i);
                                metadata.title = featParts[0].trim();
                                const featArtists = featParts[1].replace(/[()]/g, '').split(' & ').join(', ');
                                metadata.featuredArtists = metadata.featuredArtists
                                    ? `${metadata.featuredArtists}, ${featArtists}`
                                    : featArtists;
                            }
                            else if (metadata.title.toLowerCase().includes('(feat.')) {
                                const featParts = metadata.title.split(/\(feat\.\s*/i);
                                metadata.title = featParts[0].trim();
                                const featArtists = featParts[1].replace(')', '').split(' & ').join(', ');
                                metadata.featuredArtists = metadata.featuredArtists
                                    ? `${metadata.featuredArtists}, ${featArtists}`
                                    : featArtists;
                            }
                            // --- Auto-generate track description ---
                            const descParts = [];
                            if (result.collectionName)
                                descParts.push(`From the album "${result.collectionName}"`);
                            if (result.primaryGenreName)
                                descParts.push(`Genre: ${result.primaryGenreName}`);
                            if (result.releaseDate) {
                                const releaseDate = new Date(result.releaseDate);
                                descParts.push(`Released: ${releaseDate.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric' })}`);
                            }
                            if (result.trackTimeMillis) {
                                const mins = Math.floor(result.trackTimeMillis / 60000);
                                const secs = Math.floor((result.trackTimeMillis % 60000) / 1000);
                                descParts.push(`Duration: ${mins}:${secs.toString().padStart(2, '0')}`);
                                metadata.duration = Math.floor(result.trackTimeMillis / 1000);
                            }
                            metadata.description = descParts.join(' · ');
                        } // close if (result)
                    }
                    else if (collectionIdMatch && !isPlaylist) {
                        // Album Fetch
                        const id = collectionIdMatch[1];
                        const itunesRes = await axios_1.default.get(`https://itunes.apple.com/lookup?id=${id}&country=${country}&entity=song`, { timeout: 8000 });
                        if (itunesRes.data.results && itunesRes.data.results.length > 0) {
                            const albumInfo = itunesRes.data.results.find((r) => r.wrapperType === 'collection');
                            const tracks = itunesRes.data.results.filter((r) => r.wrapperType === 'track');
                            if (albumInfo) {
                                metadata.title = albumInfo.collectionName;
                                metadata.artist = albumInfo.artistName;
                                metadata.cover = (albumInfo.artworkUrl100 || '').replace('100x100bb', '1000x1000bb');
                                metadata.genre = albumInfo.primaryGenreName;
                                metadata.isCollection = true;
                                if (albumInfo.releaseDate) {
                                    metadata.releaseDate = albumInfo.releaseDate;
                                }
                                metadata.tracks = tracks.map((t) => ({
                                    title: t.trackName,
                                    artist: t.artistName,
                                    duration: Math.floor(t.trackTimeMillis / 1000),
                                    trackNumber: t.trackNumber,
                                    cover: (t.artworkUrl100 || '').replace('100x100bb', '1000x1000bb') || metadata.cover,
                                    releaseDate: t.releaseDate || albumInfo.releaseDate,
                                    previewUrl: undefined,
                                    audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${t.artistName} - ${t.trackName}`)}`
                                }));
                            }
                        }
                    }
                    // --- Scrape Apple Music page for BPM, Key, Composers ---
                    // Even if iTunes API worked, we try scraping the page for extra metadata
                    try {
                        const pageRes = await axios_1.default.get(url, {
                            headers: {
                                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                                'Accept-Language': 'en-US,en;q=0.9',
                            },
                            timeout: 8000,
                        });
                        const html = pageRes.data;
                        // BPM from page JSON
                        const bpmMatch = html.match(/["']bpm["']\s*:\s*(\d+)/i);
                        if (bpmMatch)
                            metadata.bpm = parseInt(bpmMatch[1]);
                        // Musical Key from page JSON
                        const keyMatch = html.match(/["']key["']\s*:\s*["']([^"']+)["']/i);
                        if (keyMatch)
                            metadata.key = keyMatch[1];
                        // Composers from page credits
                        const composerMatch = html.match(/["']composers["']\s*:\s*\[([^\]]+)\]/i);
                        if (composerMatch) {
                            metadata.composers = composerMatch[1].replace(/["']/g, '').split(',').map((s) => s.trim()).join(', ');
                        }
                        // Apple Music specific credits section
                        const creditsMatch = html.match(/class="song-credits"[^>]*>([\s\S]+?)<\/div>/i);
                        if (creditsMatch && !metadata.composers) {
                            const creditsText = creditsMatch[1].replace(/<[^>]+>/g, ' ').trim();
                            if (creditsText.toLowerCase().includes('writer') || creditsText.toLowerCase().includes('composer')) {
                                metadata.composers = creditsText;
                            }
                        }
                        // JSON-LD for composers
                        const jsonLdMatch = html.match(/<script type="application\/ld\+json">([\s\S]+?)<\/script>/);
                        if (jsonLdMatch && !metadata.composers) {
                            try {
                                const ld = JSON.parse(jsonLdMatch[1]);
                                if (ld.workExample && ld.workExample[0]) {
                                    const creators = ld.workExample[0].creator?.map((c) => c.name).join(', ');
                                    if (creators)
                                        metadata.composers = creators;
                                }
                            }
                            catch (e) { }
                        }
                        // Try to get description from meta
                        const descMatch = html.match(/name=["']description["']\s+content=["']([^"']+)["']/i) ||
                            html.match(/property=["']og:description["']\s+content=["']([^"']+)["']/i);
                        if (descMatch && !metadata.description) {
                            metadata.description = descMatch[1];
                        }
                    }
                    catch (scrapeErr) {
                        console.warn('Apple Music page scrape failed (non-critical):', scrapeErr.message);
                    }
                }
                catch (apiErr) {
                    console.warn('iTunes API failed, falling back to scraper:', apiErr);
                }
            }
            // Global Cleanups
            const decode = (str) => str
                .replace(/&quot;/g, '"')
                .replace(/&amp;/g, '&')
                .replace(/&#39;/g, "'")
                .replace(/&lt;/g, '<')
                .replace(/&gt;/g, '>')
                .replace(/&apos;/g, "'")
                .replace(/\u00A0/g, ' '); // Non-breaking space
            // Priority 1B: Masstamilan.dev (Regional Powerhouse)
            if (url.includes('masstamilan')) {
                try {
                    // Use native fetch as Axios often gets blocked by Cloudflare 403s on Masstamilan
                    const response = await fetch(url, {
                        headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36' }
                    });
                    const html = await response.text();
                    const $ = cheerio.load(html);
                    const titleText = $('h1').text();
                    if (titleText) {
                        metadata.title = decode(titleText.replace(/mp3 songs download.*/i, '').trim());
                    }
                    // Look for Music director
                    $('b').each((i, el) => {
                        if ($(el).text().trim() === 'Music:') {
                            const artistLink = $(el).next('a').text().trim();
                            if (artistLink)
                                metadata.artist = decode(artistLink);
                        }
                    });
                    const img = $('figure.ib img').attr('src');
                    if (img) {
                        metadata.cover = img.startsWith('http') ? img : `https://www.masstamilan.dev${img}`;
                    }
                    // Scrape Tracklist using robust DOM traversal instead of regex
                    const tracks = [];
                    $('tr[itemprop="itemListElement"]').each((i, el) => {
                        const trackNumberStr = $(el).find('[itemprop="position"]').text().trim();
                        const trackNumber = trackNumberStr ? parseInt(trackNumberStr) : i + 1;
                        const trackTitle = decode($(el).find('[itemprop="name"] a').text().trim());
                        const trackArtist = decode($(el).find('[itemprop="byArtist"]').text().trim() || metadata.artist);
                        const durationText = $(el).find('[itemprop="duration"]').text().trim();
                        let duration = 180;
                        if (durationText.includes(':')) {
                            const parts = durationText.split(':');
                            duration = parseInt(parts[0]) * 60 + parseInt(parts[1]);
                        }
                        if (trackTitle) {
                            tracks.push({
                                trackNumber,
                                title: trackTitle,
                                artist: trackArtist,
                                duration
                            });
                        }
                    });
                    if (tracks.length > 0) {
                        metadata.isCollection = true;
                        metadata.tracks = tracks;
                    }
                    if (metadata.title)
                        return metadata;
                }
                catch (err) {
                    console.warn('Masstamilan fetch failed, falling back to generic:', err);
                }
            }
            // Priority 2: Generic Scraper (for Spotify and Fallbacks) - Only run if title not found yet
            if (!metadata.title) {
                const response = await axios_1.default.get(url, {
                    headers: {
                        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36',
                        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
                    },
                    timeout: 8000
                });
                const html = response.data;
                const ogTitle = html.match(/<meta property="og:title" content="([^"]+)"/)?.[1] ||
                    html.match(/<title>([^<]+)<\/title>/)?.[1];
                const ogImage = html.match(/<meta property="og:image" content="([^"]+)"/)?.[1];
                const ogType = html.match(/<meta property="og:type" content="([^"]+)"/)?.[1];
                const ogDesc = html.match(/<meta property="og:description" content="([^"]+)"/)?.[1];
                metadata.cover = metadata.cover || ogImage || '';
                if (ogType?.includes('music.album') || ogType?.includes('music.playlist') || url.includes('/album/') || url.includes('/playlist/')) {
                    metadata.isCollection = true;
                }
                if (url.includes('spotify.com')) {
                    const cleanTitle = ogTitle ? ogTitle.split(' | Spotify')[0] : '';
                    if (cleanTitle.includes(' - ')) {
                        const parts = cleanTitle.split(' - ');
                        metadata.title = parts[0].trim();
                        metadata.artist = parts[parts.length - 1].replace(/album by /i, '').replace(/playlist by /i, '').trim();
                    }
                    else {
                        metadata.title = cleanTitle;
                    }
                    // Extract Featured Artists from title
                    if (metadata.title.toLowerCase().includes(' feat. ')) {
                        const featParts = metadata.title.split(/ feat\. /i);
                        metadata.title = featParts[0].trim();
                        metadata.featuredArtists = featParts[1].split(' & ').join(', ');
                    }
                    else if (metadata.title.toLowerCase().includes(' (feat. ')) {
                        const featParts = metadata.title.split(/ \(feat\. /i);
                        metadata.title = featParts[0].trim();
                        metadata.featuredArtists = featParts[1].replace(')', '').split(' & ').join(', ');
                    }
                    const composerMatch = html.match(/["']composers["']\s*:\s*\[([^\]]+)\]/i);
                    if (composerMatch) {
                        metadata.composers = composerMatch[1].replace(/["']/g, '').split(',').map((s) => s.trim()).join(', ');
                    }
                    // Attempt to extract BPM/Key if available in hidden JSON
                    const bpmMatch = html.match(/["']bpm["']\s*:\s*(\d+)/i);
                    if (bpmMatch)
                        metadata.bpm = parseInt(bpmMatch[1]);
                    const keyMatch = html.match(/["']key["']\s*:\s*["']([^"']+)["']/i);
                    if (keyMatch)
                        metadata.key = keyMatch[1];
                    // Extract track count - more robust regex
                    if (ogDesc) {
                        const decodedDesc = decode(ogDesc);
                        const trackCountMatch = decodedDesc.match(/(\d+)[\s\u00A0,]+(songs?|tracks?)/i);
                        if (trackCountMatch && metadata.isCollection) {
                            const count = parseInt(trackCountMatch[1]);
                            if (count > 0 && (!metadata.tracks || metadata.tracks.length === 0)) {
                                metadata.tracks = Array(count).fill(null).map((_, i) => ({
                                    title: `Track ${i + 1}`,
                                    artist: metadata.artist || 'Unknown Artist',
                                    isPlaceholder: true,
                                }));
                            }
                        }
                    }
                    // Priority 3: JSON-LD Parsing (Highly reliable strategy for modern platforms)
                    const jsonLdMatch = html.match(/<script type="application\/ld\+json">([\s\S]+?)<\/script>/);
                    if (jsonLdMatch) {
                        try {
                            const ld = JSON.parse(jsonLdMatch[1]);
                            const root = Array.isArray(ld) ? ld[0] : ld;
                            // If it's a collection (Album/Playlist)
                            if (root['@type'] === 'MusicAlbum' || root['@type'] === 'MusicPlaylist' || root.tracks) {
                                metadata.isCollection = true;
                                if (root.name)
                                    metadata.title = root.name;
                                if (root.byArtist?.name)
                                    metadata.artist = root.byArtist.name;
                                if (root.image)
                                    metadata.cover = Array.isArray(root.image) ? root.image[0] : root.image;
                                // Try to extract track list
                                const tracks = root.tracks?.items || root.track?.itemListElement || root.itemListElement || [];
                                if (tracks.length > 0) {
                                    metadata.tracks = tracks.map((t, idx) => {
                                        const song = t.item || t;
                                        return {
                                            title: song.name || `Track ${idx + 1}`,
                                            artist: song.byArtist?.name || metadata.artist || "Zen Artist",
                                            duration: song.duration ? ExternalMetadataService.parseISO8601Duration(song.duration) : 180,
                                            trackNumber: idx + 1
                                        };
                                    });
                                }
                            }
                            else if (root['@type'] === 'MusicRecording') {
                                // Single track
                                metadata.title = root.name;
                                metadata.artist = root.byArtist?.name || root.author?.name;
                                if (root.image)
                                    metadata.cover = Array.isArray(root.image) ? root.image[0] : root.image;
                                if (root.duration)
                                    metadata.duration = ExternalMetadataService.parseISO8601Duration(root.duration);
                            }
                        }
                        catch (ldErr) {
                            console.warn("[GenericScraper] JSON-LD parse failed:", ldErr);
                        }
                    }
                    // Priority 4: Final fallback for track placeholders if still empty
                    if (metadata.isCollection && (!metadata.tracks || metadata.tracks.length === 0)) {
                        const countMatch = html.match(/(\d+) (tracks|songs|items)/i);
                        const count = countMatch ? parseInt(countMatch[1]) : 0;
                        if (count > 0) {
                            metadata.tracks = Array(count).fill(null).map((_, i) => ({
                                title: `Track ${i + 1}`,
                                artist: metadata.artist || 'Unknown Artist',
                                isPlaceholder: true,
                            }));
                        }
                    }
                }
                else if (url.includes('music.apple.com')) {
                    if (ogTitle?.includes(' by ')) {
                        const parts = ogTitle.split(' by ');
                        metadata.title = parts[0].trim();
                        metadata.artist = parts[1].trim();
                    }
                    // Try to extract composer from Apple Music credits
                    const creditsMatch = html.match(/class="song-credits"[^>]*>([\s\S]+?)<\/div>/i);
                    if (creditsMatch) {
                        const creditsText = creditsMatch[1].replace(/<[^>]+>/g, ' ').trim();
                        if (creditsText.toLowerCase().includes('writer') || creditsText.toLowerCase().includes('composer')) {
                            metadata.composers = creditsText;
                        }
                    }
                }
            }
            if (metadata.title) {
                let cleanT = metadata.title;
                // Handle "Artist - Title" commonly found on YouTube
                if (cleanT.includes(' - ') || cleanT.includes(' \u2014 ')) {
                    let parts = cleanT.split(/ - | \u2014 /);
                    let lastPartLower = parts[parts.length - 1].toLowerCase();
                    // If the last part is just noise like "audio" or "official video", strip it
                    if (['audio', 'lyric', 'official', 'video', 'visualizer'].some(kw => lastPartLower.includes(kw))) {
                        parts = parts.slice(0, -1);
                        cleanT = parts.join(' - ');
                    }
                    // After potentially stripping noise, check if it's "Artist - Title"
                    if (parts.length >= 2) {
                        metadata.artist = decode(parts[0].trim());
                        cleanT = parts.slice(1).join(' - ');
                    }
                }
                metadata.title = decode(cleanT.trim());
            }
            if (metadata.artist)
                metadata.artist = decode(metadata.artist.split(' | ')[0].split(' · ')[0].trim());
            // 4.5 Eagerly attempt to upgrade cover logic to high quality square cover
            if (metadata.title && !url.includes('music.apple.com')) {
                let searchArtist = metadata.artist;
                if (metadata.isCollection && (!searchArtist || searchArtist === 'Various Artists') && metadata.tracks && metadata.tracks.length > 0) {
                    searchArtist = metadata.tracks[0].artist;
                }
                if (searchArtist) {
                    // Refine metadata BEFORE retrieving the high quality square cover to clean up titles/artists for iTunes!
                    ExternalMetadataService.refineMetadata(metadata);
                    const albumTitle = metadata.isCollection ? metadata.title : (metadata.album || metadata.title);
                    const hqCover = await ExternalMetadataService.getHighQualitySquareCover(metadata.isCollection ? albumTitle : metadata.title, searchArtist, albumTitle);
                    if (hqCover)
                        metadata.cover = hqCover;
                }
            }
            // 5. Mirror artwork to Cloudinary for safety/persistence
            if (metadata.cover && metadata.cover.startsWith('http')) {
                try {
                    const uploadResult = await cloudinary_1.default.uploader.upload(metadata.cover, {
                        folder: 'zenify/artwork_mirrors',
                        resource_type: 'image'
                    });
                    metadata.cover = uploadResult.secure_url;
                }
                catch (mirrorErr) {
                    console.warn("Could not mirror artwork to Cloudinary:", mirrorErr);
                }
            }
            // Clean tracks if any and run refinement on each track to boost downstream syncing/sync matching
            if (metadata.tracks) {
                metadata.tracks = metadata.tracks.map(t => {
                    const cleanTrack = {
                        title: decode(t.title),
                        artist: decode(t.artist),
                        cover: t.cover || '',
                        duration: t.duration,
                        trackNumber: t.trackNumber,
                        lyrics: t.lyrics,
                        featuredArtists: t.featuredArtists
                    };
                    ExternalMetadataService.refineMetadata(cleanTrack);
                    return {
                        ...t,
                        title: cleanTrack.title,
                        artist: cleanTrack.artist,
                        featuredArtists: cleanTrack.featuredArtists
                    };
                });
                // Assign default album cover to tracks in collection if missing
                for (const track of metadata.tracks) {
                    if (!track.cover) {
                        track.cover = metadata.cover || '';
                    }
                }
            }
            // Final Refinements (Split artists, clean Topic/Vevo, etc)
            ExternalMetadataService.refineMetadata(metadata);
            return metadata;
        }
        catch (err) {
            console.error('ExternalMetadataService Error:', err.message);
            return { title: '', artist: '', cover: '', error: err.message };
        }
    }
    // ========================================================
    // STATIC UTILITIES for Artwork & Parsing
    // ========================================================
    static async fetchLyricsFromLRCLib(title, artist, durationSeconds) {
        try {
            const cleanTitle = title.replace(/\(.*\)/g, '').replace(/\[.*\]/g, '').trim();
            const cleanArtist = artist.split(',')[0].split('&')[0].trim();
            let url = `https://lrclib.net/api/get?artist_name=${encodeURIComponent(cleanArtist)}&track_name=${encodeURIComponent(cleanTitle)}`;
            if (durationSeconds && durationSeconds > 0) {
                url += `&duration=${durationSeconds}`;
            }
            try {
                const res = await axios_1.default.get(url, { timeout: 4000 });
                if (res.data) {
                    return res.data.syncedLyrics || res.data.plainLyrics;
                }
            }
            catch (err) {
                if (err.response && err.response.status === 404 && durationSeconds) {
                    console.log(`[Lyrics] Strict match failed for ${cleanTitle}, falling back to search...`);
                    const searchUrl = `https://lrclib.net/api/search?artist_name=${encodeURIComponent(cleanArtist)}&track_name=${encodeURIComponent(cleanTitle)}`;
                    const searchRes = await axios_1.default.get(searchUrl, { timeout: 4000 });
                    if (searchRes.data && searchRes.data.length > 0) {
                        return searchRes.data[0].syncedLyrics || searchRes.data[0].plainLyrics;
                    }
                }
            }
        }
        catch (e) {
            // Ignore 404s
        }
        return undefined;
    }
    /**
     * Fetch authentic high-resolution artist profile picture and banner using RapidAPI Spotify.
     */
    static async fetchArtistVisualsFromRapidApi(name) {
        try {
            const { SystemSettingsService } = await Promise.resolve().then(() => __importStar(require('./system-settings.service.js')));
            const rapidKey = await SystemSettingsService.getSpotifyApiKey();
            if (!rapidKey)
                return null;
            const cleanName = name
                .replace(/\([^)]*\)/g, '')
                .replace(/\[[^\]]*\]/g, '')
                .trim();
            const queries = [cleanName];
            if (cleanName.includes('&')) {
                queries.push(cleanName.split('&')[0].trim());
            }
            else if (cleanName.toLowerCase().includes('feat.')) {
                queries.push(cleanName.split(/feat\./i)[0].trim());
            }
            else if (cleanName.includes(',')) {
                queries.push(cleanName.split(',')[0].trim());
            }
            for (const q of queries) {
                const res = await axios_1.default.get('https://spotify23.p.rapidapi.com/search/', {
                    params: { q, type: 'artists', limit: 3 },
                    headers: {
                        'x-rapidapi-key': rapidKey,
                        'x-rapidapi-host': 'spotify23.p.rapidapi.com'
                    },
                    timeout: 6000
                });
                const items = res.data?.artists?.items || [];
                for (const it of items) {
                    const d = it.data || it;
                    const avatar = d.visuals?.avatarImage?.sources?.[0]?.url;
                    if (avatar && !avatar.includes('placeholder') && !avatar.includes('ui-avatars')) {
                        return {
                            imageUrl: avatar,
                            coverUrl: avatar // Use correct profile picture for banner also
                        };
                    }
                }
            }
        }
        catch (err) {
            console.warn(`[RapidAPI] Failed to fetch artist visuals for "${name}":`, err.message);
        }
        return null;
    }
    static async fetchArtistFromAudioDB(name) {
        try {
            console.log(`[TheAudioDB] Fetching artist info for: "${name}"`);
            const res = await axios_1.default.get(`https://www.theaudiodb.com/api/v1/json/123/search.php?s=${encodeURIComponent(name)}`, { timeout: 4000 });
            if (res.data && res.data.artists && res.data.artists.length > 0) {
                const artist = res.data.artists[0];
                return {
                    bio: artist.strBiographyEN || null,
                    imageUrl: artist.strArtistThumb || null,
                    coverUrl: artist.strArtistFanart || artist.strArtistWideThumb || null,
                    followers: artist.intFollowers ? parseInt(artist.intFollowers) : null,
                };
            }
        }
        catch (err) {
            console.warn('[TheAudioDB] Failed to fetch artist info:', err.message);
        }
        return null;
    }
    /**
     * Search JioSaavn catalog for high-fidelity 500x500 movie/single artwork,
     * release dates, and album metadata.
     */
    static async searchSaavnMetadata(title, artist, album) {
        try {
            const cleanArtist = artist
                .replace(/\s*-\s*topic$/i, '')
                .replace(/\s*vevo$/i, '')
                .replace(/\(.*?\)/g, '')
                .replace(/\[.*?\]/g, '')
                .replace(/feat\..*$/i, '')
                .trim();
            const cleanTitle = title
                .replace(/\(.*?\)/g, '')
                .replace(/\[.*?\]/g, '')
                .replace(/(official|video|audio|lyric|song|full video)/gi, '')
                .trim();
            const query = `${cleanArtist} ${cleanTitle}`.trim();
            if (!query)
                return null;
            const res = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'search.getResults',
                    q: query,
                    _format: 'json',
                    _marker: '0',
                    n: 6
                },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
                timeout: 4500
            });
            const results = res.data?.results || [];
            if (results.length > 0) {
                const normalize = (s) => (s || '').toLowerCase().replace(/[^a-z0-9]/g, '');
                const normTitle = normalize(cleanTitle);
                const normArtist = normalize(cleanArtist);
                let bestCand = null;
                let bestScore = -1;
                for (const c of results) {
                    const cTitle = normalize(c.song || c.title || '');
                    const cArtist = normalize(c.primary_artists || c.singers || c.music || '');
                    let score = 0;
                    if (cTitle === normTitle)
                        score += 6;
                    else if (cTitle.includes(normTitle) || normTitle.includes(cTitle))
                        score += 3;
                    if (cArtist.includes(normArtist) || normArtist.includes(cArtist))
                        score += 4;
                    if (album && normalize(c.album || '').includes(normalize(album)))
                        score += 5;
                    if (score > bestScore) {
                        bestScore = score;
                        bestCand = c;
                    }
                }
                if (bestScore >= 2 && bestCand?.image) {
                    const hqCover = bestCand.image.replace('150x150', '500x500').replace('50x50', '500x500');
                    const relDate = bestCand.release_date || (bestCand.year ? `${bestCand.year}-01-01` : null);
                    console.log(`[SaavnMetadata] Match (score ${bestScore}): "${bestCand.song || bestCand.title}" (${bestCand.album}) by "${bestCand.primary_artists || bestCand.singers}"`);
                    return {
                        coverUrl: hqCover,
                        releaseDate: relDate,
                        genre: bestCand.language ? `${bestCand.language.charAt(0).toUpperCase() + bestCand.language.slice(1)}` : null,
                        album: bestCand.album,
                        title: bestCand.song || bestCand.title,
                        artist: bestCand.primary_artists || bestCand.singers || bestCand.music
                    };
                }
            }
        }
        catch (err) {
            console.warn('[SaavnMetadata] Search failed:', err.message);
        }
        return null;
    }
    /**
     * Searches iTunes metadata for songs (HQ artwork, releaseDate, genre).
     * Strictly prioritizes JioSaavn authentic movie/soundtrack/single artwork.
     * Prevents using rectangular YouTube thumbnails.
     */
    static async searchITunesMetadata(title, artist, album) {
        // Priority 1: High-fidelity JioSaavn authentic soundtrack/single artwork
        const saavnMatch = await ExternalMetadataService.searchSaavnMetadata(title, artist, album).catch(() => null);
        if (saavnMatch && saavnMatch.coverUrl) {
            return {
                coverUrl: saavnMatch.coverUrl,
                releaseDate: saavnMatch.releaseDate,
                genre: saavnMatch.genre
            };
        }
        try {
            const cleanArtist = artist
                .replace(/\s*-\s*topic$/i, '')
                .replace(/\s*vevo$/i, '')
                .trim();
            const query = `${cleanArtist} ${title}`.trim();
            const itunesRes = await axios_1.default.get(`https://itunes.apple.com/search?term=${encodeURIComponent(query)}&media=music&entity=song&limit=5`, { timeout: 5000 });
            if (itunesRes.data.results && itunesRes.data.results.length > 0) {
                const results = itunesRes.data.results;
                const normalize = (s) => s.toLowerCase().replace(/[^a-z0-9]/g, '');
                const normTitle = normalize(title);
                const normArtist = normalize(cleanArtist);
                let bestResult = results[0];
                let bestScore = -1;
                for (const r of results) {
                    const rTitle = normalize(r.trackName || '');
                    const rArtist = normalize(r.artistName || '');
                    let score = 0;
                    if (rTitle === normTitle)
                        score += 3;
                    else if (rTitle.includes(normTitle) || normTitle.includes(rTitle))
                        score += 1;
                    if (rArtist === normArtist)
                        score += 3;
                    else if (rArtist.includes(normArtist) || normArtist.includes(rArtist))
                        score += 1;
                    if (score > bestScore) {
                        bestScore = score;
                        bestResult = r;
                    }
                }
                if (bestScore >= 2) {
                    let hqArt = bestResult.artworkUrl100 || bestResult.artworkUrl60 || null;
                    if (hqArt) {
                        hqArt = hqArt.replace(/[0-9]+x[0-9]+[a-zA-Z]*/i, '1000x1000bb');
                    }
                    console.log(`[iTunesSearch] Match (score ${bestScore}): "${bestResult.trackName}" by "${bestResult.artistName}"`);
                    return {
                        coverUrl: hqArt,
                        releaseDate: bestResult.releaseDate || null,
                        genre: bestResult.primaryGenreName || null
                    };
                }
            }
        }
        catch (e) {
            console.warn('[iTunesSearch] Official search failed:', e.message);
            // Backup RapidAPIs as requested by user
            console.log('[iTunesSearch] Trying RapidAPI fallbacks...');
            const rapidApiKey = process.env.RAPIDAPI_KEY;
            try {
                // Fallback 1: apple-music24 (Currently placeholder as exact search endpoint is needed)
                // const fb1 = await axios.get('https://apple-music24.p.rapidapi.com/search', { ... });
                // Fallback 2: apple-music-scraper-data-extractor-api-premium
                // const fb2 = await axios.get('https://apple-music-scraper-data-extractor-api-premium.p.rapidapi.com/search', { ... });
                // For now, if iTunes officially fails, we will gracefully return null to let AI classification take over
                return null;
            }
            catch (fbErr) {
                console.warn('[iTunesSearch] Fallbacks also failed:', fbErr.message);
            }
        }
        return null;
    }
    static async getITunesTrackInfo(title, artist, album) {
        try {
            const cleanArtist = artist
                .replace(/\s*-\s*topic$/i, '')
                .replace(/\s*vevo$/i, '')
                .trim();
            const query = `${cleanArtist} ${title}`.trim();
            const itunesRes = await axios_1.default.get(`https://itunes.apple.com/search?term=${encodeURIComponent(query)}&media=music&entity=song&limit=5`, { timeout: 5000 });
            let results = itunesRes.data.results || [];
            let bestResult = null;
            let bestScore = -1;
            const normalize = (s) => s.toLowerCase().replace(/[^a-z0-9]/g, '');
            const cleanPart = (p) => p
                .replace(/(video|lyric|audio|official|song|full video)/gi, '')
                .replace(/\[.*?\]/g, '')
                .replace(/\(.*?\)/g, '')
                .trim();
            if (results.length > 0) {
                const normTitle = normalize(title);
                const normArtist = normalize(cleanArtist);
                for (const r of results) {
                    const rTitle = normalize(r.trackName || '');
                    const rArtist = normalize(r.artistName || '');
                    let score = 0;
                    if (rTitle === normTitle)
                        score += 3;
                    else if (rTitle.includes(normTitle) || normTitle.includes(rTitle))
                        score += 1;
                    if (rArtist === normArtist)
                        score += 3;
                    else if (rArtist.includes(normArtist) || normArtist.includes(rArtist))
                        score += 1;
                    const trackNameRaw = (r.trackName || '').toLowerCase();
                    const collectionRaw = (r.collectionName || '').toLowerCase();
                    const queryRaw = query.toLowerCase();
                    if ((trackNameRaw.includes('telugu') || collectionRaw.includes('telugu')) && !queryRaw.includes('telugu')) {
                        score -= 10;
                    }
                    if ((trackNameRaw.includes('hindi') || collectionRaw.includes('hindi')) && !queryRaw.includes('hindi')) {
                        score -= 10;
                    }
                    if (collectionRaw.includes('top hits') || collectionRaw.includes('best of') || collectionRaw.includes('greatest hits') || collectionRaw.includes('compilation') || collectionRaw.includes('annual') || collectionRaw.includes('vol.')) {
                        score -= 15;
                    }
                    if (album && collectionRaw.includes(album.toLowerCase().trim())) {
                        score += 6;
                    }
                    if (score > bestScore) {
                        bestScore = score;
                        bestResult = r;
                    }
                }
            }
            // Fallbacks
            if (bestScore < 2) {
                const titleParts = title.split(/ - | \| /).map(cleanPart).filter(p => p.length > 1);
                const fallbackQueries = [];
                if (titleParts.length >= 3) {
                    fallbackQueries.push(`${titleParts[2]} ${titleParts[1]}`);
                    fallbackQueries.push(`${titleParts[1]} ${titleParts[0]}`);
                    fallbackQueries.push(titleParts[1]);
                }
                else if (titleParts.length === 2) {
                    fallbackQueries.push(`${titleParts[0]} ${titleParts[1]}`);
                    fallbackQueries.push(titleParts[1]);
                    fallbackQueries.push(titleParts[0]);
                }
                else if (titleParts.length === 1) {
                    fallbackQueries.push(titleParts[0]);
                }
                const isGenericArtist = !cleanArtist || cleanArtist.toLowerCase().includes('various artist') || cleanArtist.toLowerCase().includes('unknown') || cleanArtist.toLowerCase().includes('music') || cleanArtist.toLowerCase().includes('records');
                if (!isGenericArtist) {
                    const cleanTitleOnly = titleParts[0] || cleanPart(title);
                    fallbackQueries.push(`${cleanArtist} ${cleanTitleOnly}`);
                }
                for (const fbQuery of fallbackQueries) {
                    try {
                        const fbRes = await axios_1.default.get(`https://itunes.apple.com/search?term=${encodeURIComponent(fbQuery)}&media=music&entity=song&limit=5`, { timeout: 4000 });
                        const fbResults = fbRes.data.results || [];
                        if (fbResults.length > 0) {
                            let bestFbResult = fbResults[0];
                            let bestFbScore = -1;
                            for (const r of fbResults) {
                                const rTitle = normalize(r.trackName || '');
                                const rArtist = normalize(r.artistName || '');
                                let score = 0;
                                for (const part of titleParts) {
                                    const normPart = normalize(part);
                                    if (rTitle === normPart)
                                        score += 4;
                                    else if (rTitle.includes(normPart) || normPart.includes(rTitle))
                                        score += 2;
                                    if (rArtist === normPart)
                                        score += 3;
                                    else if (rArtist.includes(normPart) || normPart.includes(rArtist))
                                        score += 1;
                                }
                                if (score > bestFbScore) {
                                    bestFbScore = score;
                                    bestFbResult = r;
                                }
                            }
                            if (bestFbScore >= 2) {
                                bestResult = bestFbResult;
                                bestScore = bestFbScore;
                                break;
                            }
                        }
                    }
                    catch (fbErr) {
                        // ignore and try next query
                    }
                }
            }
            if (bestResult && bestScore >= 2) {
                return bestResult;
            }
            return null;
        }
        catch (e) {
            console.warn('[iTunesSearch] getITunesTrackInfo failed:', e.message);
            return null;
        }
    }
    static async getHighQualitySquareCover(title, artist, album) {
        const bestResult = await ExternalMetadataService.getITunesTrackInfo(title, artist, album);
        if (bestResult) {
            let hqArt = bestResult.artworkUrl100 || bestResult.artworkUrl60;
            if (hqArt) {
                hqArt = hqArt.replace(/[0-9]+x[0-9]+[a-zA-Z]*/i, '1000x1000bb');
                return hqArt;
            }
        }
        try {
            // Priority 2: YouTube Music search (Square thumbnails)
            const ytQuery = `${artist} ${title} official audio`;
            const { stdout } = await (0, exports.runYtDlp)(['--dump-json', '--flat-playlist', '--no-warnings', `ytsearch1:${ytQuery}`]);
            const video = JSON.parse(stdout);
            if (video && video.thumbnails && video.thumbnails.length > 0) {
                const sortedThumbs = [...video.thumbnails]
                    .filter((t) => t && t.url)
                    .sort((a, b) => (b.width || 0) - (a.width || 0));
                let bestThumb = sortedThumbs.length > 0 ? sortedThumbs[0].url : video.thumbnails[video.thumbnails.length - 1].url;
                if (bestThumb) {
                    if (bestThumb.includes('hqdefault.jpg')) {
                        bestThumb = bestThumb.replace('hqdefault.jpg', 'maxresdefault.jpg');
                    }
                    bestThumb = bestThumb.split('?')[0];
                    console.log(`[Artwork] YouTube Music Match: ${bestThumb}`);
                    return bestThumb;
                }
            }
        }
        catch (e) {
            console.warn('[Artwork] YouTube search fallback failed:', e.message);
        }
        return null;
    }
    static parseISO8601Duration(duration) {
        const match = duration.match(/P(?:(\d+)D)?T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)(?:\.(\d+))?S)?/);
        if (!match)
            return 0;
        const days = parseInt(match[1]) || 0;
        const hours = parseInt(match[2]) || 0;
        const mins = parseInt(match[3]) || 0;
        const secs = parseInt(match[4]) || 0;
        return (days * 86400) + (hours * 3600) + (mins * 60) + secs;
    }
    static refineMetadata(metadata) {
        const originalTitle = metadata.title;
        console.log(`[Metadata] Refining: "${originalTitle}" by "${metadata.artist}"`);
        // 1. Clean uploader noise like " - Topic" or " Vevo"
        const cleanArtist = (a) => a
            .replace(/\s*-\s*topic$/i, '')
            .replace(/\s*vevo$/i, '')
            .replace(/\s*official$/i, '')
            .trim();
        if (metadata.artist)
            metadata.artist = cleanArtist(metadata.artist);
        // 2. Handle Multi-Artist Splitting ("A & B" or "A, B, C")
        const artistStr = metadata.artist || "";
        const splitters = [", ", " & ", " x ", " X ", " ft. ", " feat. "];
        let foundSplitter = "";
        for (const s of splitters) {
            if (artistStr.includes(s)) {
                foundSplitter = s;
                break;
            }
        }
        if (foundSplitter) {
            const parts = artistStr.split(foundSplitter);
            metadata.artist = parts[0].trim();
            const others = parts.slice(1).join(", ").trim();
            metadata.featuredArtists = metadata.featuredArtists
                ? `${metadata.featuredArtists}, ${others}`
                : others;
        }
        // 3. Extract "feat." from Title if not already done
        if (metadata.title.toLowerCase().includes(' feat. ')) {
            const featParts = metadata.title.split(/ feat\. /i);
            metadata.title = featParts[0].trim();
            const featArtists = featParts[1].replace(/[()]/g, '').trim();
            metadata.featuredArtists = metadata.featuredArtists
                ? `${metadata.featuredArtists}, ${featArtists}`
                : featArtists;
        }
        // 4. Final deduplication of featured artists
        if (metadata.featuredArtists) {
            const unique = Array.from(new Set(metadata.featuredArtists.split(',').map(s => s.trim())));
            metadata.featuredArtists = unique.join(', ');
        }
        // 5. Clean brackets/parentheses/braces from Title for known noise ONLY.
        //    We want to keep almost everything else (like feat, sped up, etc. or just extra song info)
        const NOISE_KEYWORDS = [
            'official video',
            'official music video',
            'official lyric video',
            'official audio',
            'lyric video',
            'lyrics',
            'audio',
            'music video',
            'visualizer'
        ];
        metadata.title = metadata.title.replace(/(\s*\([^)]*\)|\s*\[[^\]]*\]|\s*\{[^}]*\})/gi, (match) => {
            const lowerMatch = match.toLowerCase();
            if (NOISE_KEYWORDS.some(kw => lowerMatch.includes(kw))) {
                return ''; // Remove known noise
            }
            return match; // Keep everything else
        }).replace(/\s+/g, ' ').trim();
        if (metadata.title !== originalTitle) {
            console.log(`[Metadata] Title refined: "${originalTitle}" -> "${metadata.title}"`);
        }
    }
    static parseCreditsFromDescription(description) {
        if (!description)
            return { composers: '', lyricists: '', singers: '' };
        const lines = description.split('\n');
        let composers = '';
        let lyricists = '';
        let singers = '';
        const cleanName = (name) => name
            .replace(/https?:\/\/\S+/gi, '')
            .replace(/@\S+/g, '')
            .replace(/\s+/g, ' ')
            .trim()
            .replace(/,$/, '')
            .trim();
        const composerRegex = /(?:music composer|music director|^music|composed by|^composer|composers)\s*:\s*([^|\n\r]+)/i;
        const lyricistRegex = /(?:lyrics by|lyricist|lyrics|^lyric|songwriter|songwriters)\s*:\s*([^|\n\r]+)/i;
        const singerRegex = /(?:singers|^singer|vocals|sung by|vocalist|vocalists)\s*:\s*([^|\n\r]+)/i;
        for (const line of lines) {
            const trimmed = line.trim();
            if (!composers) {
                const match = trimmed.match(composerRegex);
                if (match)
                    composers = cleanName(match[1]);
            }
            if (!lyricists) {
                const match = trimmed.match(lyricistRegex);
                if (match)
                    lyricists = cleanName(match[1]);
            }
            if (!singers) {
                const match = trimmed.match(singerRegex);
                if (match)
                    singers = cleanName(match[1]);
            }
        }
        return { composers, lyricists, singers };
    }
    static async fetchAudio(title, artist, targetDuration, directUrl, options = {}) {
        const isPreview = options.preview === true;
        const cacheKey = `${title.toLowerCase().trim()}:${artist.toLowerCase().trim()}:${targetDuration || 'any'}:${isPreview ? 'p' : 'f'}`;
        const cached = audioSearchCache.get(cacheKey);
        if (!options.bypassCache && cached && cached.expires > Date.now()) {
            const isPreviewUrl = cached.url.includes('itunes.apple.com') ||
                cached.url.includes('audio-ssl') ||
                cached.url.includes('mzstatic') ||
                cached.url.includes('apple.com') ||
                cached.sourceType?.includes('preview') ||
                (cached.duration && cached.duration <= 35);
            // If full song requested, bypass if cached item is only a 30s preview
            if (!options.preview && isPreviewUrl) {
                console.log(`[SmartAudio] Cached item is only a 30s preview (${cached.url.slice(0, 50)}). Bypassing cache to fetch FULL song for "${title}"!`);
            }
            else {
                console.log(`[SmartAudio] Cache hit for: "${title}" by "${artist}"`);
                return cached;
            }
        }
        // Prevent double fetch of same song: check in-flight active lookup
        if (!options.bypassCache && inFlightAudioSearches.has(cacheKey)) {
            console.log(`[SmartAudio] In-flight deduplication hit for "${title}" by "${artist}". Reusing active request.`);
            return inFlightAudioSearches.get(cacheKey);
        }
        const searchTask = (async () => {
            console.log(`[SmartAudio] Initiating intake for: "${title}" by "${artist}" (Target: ${targetDuration}s, Mode: ${options.preview ? 'PREVIEW' : 'FULL_SONG'})`);
            const tempDir = os_1.default.tmpdir();
            // Priority 1: Clean 320kbps CDN Resolver (JioSaavn Akamai edge full song - Priority 1 per AGENTS.md)
            try {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                const cleanCdn = await CleanCdnAudioService.resolveAudio({
                    title,
                    primaryArtist: artist,
                    duration: targetDuration
                });
                if (cleanCdn?.url) {
                    console.log(`[SmartAudio] Clean 320kbps CDN direct stream resolved for "${title}": ${cleanCdn.url.slice(0, 70)}...`);
                    const directResult = {
                        url: cleanCdn.url,
                        duration: cleanCdn.duration || targetDuration || 180,
                        sourceType: 'clean_cdn_direct',
                        watchUrl: undefined
                    };
                    audioSearchCache.set(cacheKey, { ...directResult, expires: Date.now() + CACHE_TTL });
                    return directResult;
                }
            }
            catch (cdnErr) {
                console.warn(`[SmartAudio] Clean CDN resolution skipped: ${cdnErr.message}`);
            }
            // Fast iTunes search preview-first optimization
            if (false) { // Disabled: 100% full song streaming only
                try {
                    console.log(`[SmartAudio] Preview requested. Attempting iTunes search lookup...`);
                    const cleanTitle = title.split('|')[0].replace(/\(Lyric Video\)/i, '').replace(/\(Official Audio\)/i, '').replace(/\(Official Video\)/i, '').replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').trim();
                    const titleParts = title.split('|').map(s => s.trim());
                    const featuredNames = titleParts.slice(1).join(' ').replace(/\|/g, ' ').trim();
                    const cleanArtist = artist.replace(/\s*-\s*topic$/i, '').replace(/\s*vevo$/i, '').replace(/\|.*/g, '').replace(/\(.*?\)/g, '').trim();
                    const isGenericArtist = !cleanArtist || cleanArtist.toLowerCase().includes('various artist') || cleanArtist.toLowerCase().includes('unknown');
                    const queriesToTry = [
                        cleanTitle,
                        `${cleanTitle} ${featuredNames}`.trim(),
                        !isGenericArtist ? `${cleanArtist} ${cleanTitle}`.trim() : null,
                    ].filter((q) => !!q && q.length > 2);
                    let match = null;
                    for (const query of queriesToTry) {
                        try {
                            console.log(`[SmartAudio] Searching iTunes with query: "${query}"`);
                            const itunesRes = await axios_1.default.get(`https://itunes.apple.com/search?term=${encodeURIComponent(query)}&media=music&entity=song&limit=5`, { timeout: 3500 });
                            if (itunesRes.data.results && itunesRes.data.results.length > 0) {
                                const candidateMatch = itunesRes.data.results.find((r) => r.previewUrl);
                                if (candidateMatch) {
                                    match = candidateMatch;
                                    break;
                                }
                            }
                        }
                        catch (qErr) {
                            // Continue to next query
                        }
                    }
                    if (match && match.previewUrl) {
                        console.log(`[SmartAudio] iTunes direct preview URL found (Instant Play): ${match.previewUrl}`);
                        const previewResult = {
                            url: match.previewUrl,
                            duration: match.trackTimeMillis ? Math.floor(match.trackTimeMillis / 1000) : undefined,
                            sourceType: 'itunes_direct_preview',
                            watchUrl: match.trackViewUrl || directUrl || undefined
                        };
                        // Non-blocking background YouTube watchUrl resolution
                        ExternalMetadataService.searchYoutubeDirect(`${cleanArtist} ${cleanTitle} official audio`)
                            .then(ytCandidates => {
                            if (ytCandidates && ytCandidates.length > 0) {
                                previewResult.watchUrl = `https://www.youtube.com/watch?v=${ytCandidates[0].id}`;
                            }
                        })
                            .catch(() => { });
                        audioSearchCache.set(cacheKey, { ...previewResult, expires: Date.now() + CACHE_TTL });
                        return previewResult;
                    }
                }
                catch (err) {
                    console.warn(`[SmartAudio] iTunes preview lookup failed:`, err.message);
                }
            }
            const findActualFile = (stem) => {
                const exts = ['.mp3', '.m4a', '.webm', '.opus', '.ogg', '.mp4'];
                for (const ext of exts) {
                    const candidate = stem + ext;
                    if (fs_1.default.existsSync(candidate))
                        return candidate;
                }
                return null;
            };
            // Smart Checklist Validation logic
            const validateMatch = (candTitle, candArtist, candDuration, uploader) => {
                let score = 0;
                const clean = (s) => s.toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
                const t1 = clean(title);
                const t2 = clean(candTitle);
                const a1 = clean(artist);
                const a2 = clean(candArtist);
                const up = clean(uploader || '');
                // 1. Title Similarity (High weight)
                if (t1 && (t2.includes(t1) || t1.includes(t2)))
                    score += 60;
                // 2. Artist Match (Check both title and uploader)
                const hasArtistMatch = !a1 || (a2.includes(a1) || a1.includes(a2) || up.includes(a1) || a1.includes(up));
                if (a1 && a1.length > 2 && !hasArtistMatch)
                    return -999; // Reject candidate by different artist
                if (a1 && (a2.includes(a1) || a1.includes(a2)))
                    score += 30;
                if (a1 && (up.includes(a1) || a1.includes(up)))
                    score += 40; // Huge boost if uploader is the artist
                // 3. Duration Check (Intelligent Tolerance)
                if (targetDuration && candDuration) {
                    const diff = Math.abs(targetDuration - candDuration);
                    if (diff < 8)
                        score += 40; // Near perfect
                    else if (diff < 15)
                        score += 20; // Acceptable
                    else if (diff > 45)
                        score -= 100; // Likely a different version/mix
                }
                // 4. Official Source Bonuses (The "Seal of Quality")
                const lowTitle = candTitle.toLowerCase();
                const lowUp = (uploader || '').toLowerCase();
                if (lowTitle.includes('official audio'))
                    score += 50;
                if (lowUp.includes('- topic'))
                    score += 60; // YouTube "Topic" channels are official releases
                if (lowTitle.includes('official video') || lowTitle.includes('music video'))
                    score += 30;
                if (lowTitle.includes('lyric video'))
                    score += 20;
                // 5. Hard Negatives (Wider net)
                if (lowTitle.includes('cover') && !title.toLowerCase().includes('cover'))
                    score -= 150;
                if (lowTitle.includes('mashup') && !title.toLowerCase().includes('mashup'))
                    score -= 150;
                if (lowTitle.includes('remix') && !title.toLowerCase().includes('remix'))
                    score -= 80;
                if (lowTitle.includes('slowed') || lowTitle.includes('reverb') || lowTitle.includes('sped up')) {
                    if (!title.toLowerCase().includes('slowed') && !title.toLowerCase().includes('sped up'))
                        score -= 150;
                }
                if (lowTitle.includes('karaoke') || lowTitle.includes('instrumental'))
                    score -= 200;
                return score;
            };
            try {
                // Step 0: Clean 320kbps CDN Resolver (JioSaavn Akamai edge full song - Priority 1 per AGENTS.md)
                if (!directUrl) {
                    try {
                        const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                        const cleanCdn = await CleanCdnAudioService.resolveAudio({
                            title,
                            primaryArtist: artist,
                            duration: targetDuration
                        });
                        if (cleanCdn?.url) {
                            console.log(`[SmartAudio] Step 0: Clean 320kbps CDN resolved for "${title}": ${cleanCdn.url.slice(0, 70)}...`);
                            if (options.preview) {
                                return { url: cleanCdn.url, duration: cleanCdn.duration || targetDuration || 180, sourceType: 'clean_cdn_direct', watchUrl: undefined };
                            }
                        }
                    }
                    catch (cdnErr) {
                        console.warn(`[SmartAudio] Step 0 Clean CDN resolution skipped: ${cdnErr.message}`);
                    }
                }
                // Direct URL logic (YouTube override)
                if (directUrl) {
                    console.log(`[SmartAudio] Direct URL override: ${directUrl}`);
                    let info = null;
                    try {
                        const { stdout: infoJson } = await (0, exports.runYtDlp)(['--dump-json', '--no-playlist', directUrl]);
                        info = JSON.parse(infoJson);
                    }
                    catch (infoErr) {
                        console.warn(`[SmartAudio] yt-dlp direct url info dump failed: ${infoErr.message}. Bypassing info query...`);
                    }
                    const duration = info?.duration || targetDuration || 180;
                    // Preview mode: try fast iTunes direct preview stream first
                    if (false) { // Disabled: 100% full song streaming only
                        try {
                            const cleanTitle = title.split('|')[0].replace(/\(Lyric Video\)/i, '').replace(/\(Official Audio\)/i, '').replace(/\(Official Video\)/i, '').replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').trim();
                            const titleParts = title.split('|').map(s => s.trim());
                            const featuredNames = titleParts.slice(1).join(' ').replace(/\|/g, ' ').trim();
                            const cleanArtist = artist.replace(/\s*-\s*topic$/i, '').replace(/\s*vevo$/i, '').replace(/\|.*/g, '').replace(/\(.*?\)/g, '').trim();
                            const queriesToTry = [
                                cleanTitle,
                                `${cleanTitle} ${featuredNames}`.trim(),
                                `${cleanArtist} ${cleanTitle}`.trim(),
                            ].filter(q => q.length > 2);
                            for (const query of queriesToTry) {
                                try {
                                    const itunesRes = await axios_1.default.get(`https://itunes.apple.com/search?term=${encodeURIComponent(query)}&media=music&entity=song&limit=5`, { timeout: 3500 });
                                    if (itunesRes.data.results && itunesRes.data.results.length > 0) {
                                        const match = itunesRes.data.results.find((r) => r.previewUrl);
                                        if (match && match.previewUrl) {
                                            console.log(`[SmartAudio] iTunes direct preview URL found for directUrl: ${match.previewUrl}`);
                                            return {
                                                url: match.previewUrl,
                                                duration: match.trackTimeMillis ? Math.floor(match.trackTimeMillis / 1000) : duration,
                                                sourceType: 'itunes_direct_preview',
                                                watchUrl: directUrl
                                            };
                                        }
                                    }
                                }
                                catch (qErr) { }
                            }
                        }
                        catch (itunesErr) {
                            console.warn(`[SmartAudio] iTunes preview check for directUrl failed:`, itunesErr.message);
                        }
                        try {
                            const streamUrl = await ExternalMetadataService.fetchYoutubeAudioViaPublicAPI(directUrl);
                            if (streamUrl) {
                                console.log(`[SmartAudio] Preview stream URL obtained for direct URL`);
                                return { url: streamUrl, duration, sourceType: 'direct_yt_preview', watchUrl: directUrl };
                            }
                        }
                        catch (previewErr) {
                            console.warn(`[SmartAudio] Preview stream fetch failed: ${previewErr.message}`);
                        }
                        console.warn("[SmartAudio] Preview stream failed for direct URL. Falling back to search matching...");
                    }
                    else {
                        // Full download mode: download and upload to R2
                        try {
                            const fileId = `direct-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
                            const fileStem = path_1.default.join(tempDir, fileId);
                            await ExternalMetadataService.execYtDlp(`-f "ba[ext=m4a]/ba" --no-playlist --quiet`, directUrl, fileStem);
                            const actualFile = findActualFile(fileStem);
                            if (actualFile) {
                                const buffer = fs_1.default.readFileSync(actualFile);
                                const fileKey = `zenify/direct_imports/${fileId}${path_1.default.extname(actualFile)}`;
                                const publicUrl = await (0, s3_1.uploadToR2)(fileKey, buffer, path_1.default.extname(actualFile) === '.mp3' ? 'audio/mpeg' : 'audio/mp4');
                                fs_1.default.unlinkSync(actualFile);
                                return { url: publicUrl, duration, sourceType: 'direct_yt', watchUrl: directUrl };
                            }
                        }
                        catch (directErr) {
                            console.error("[SmartAudio] Direct URL resolution failed:", directErr.message);
                        }
                        console.warn("[SmartAudio] Direct URL processing failed. Falling back to search matching...");
                    }
                }
                // 1. Multi-Candidate Search with Validator Checklist
                const getCandidates = async (q) => {
                    try {
                        console.log(`[SmartAudio] Trying RapidAPI fast search for query: "${q}"`);
                        const rapidApiResults = await ExternalMetadataService.searchYoutubeRapidAPI(q);
                        if (rapidApiResults && rapidApiResults.length > 0) {
                            return rapidApiResults;
                        }
                    }
                    catch (rapidErr) {
                        console.warn(`[SmartAudio] RapidAPI search failed: ${rapidErr.message}`);
                    }
                    try {
                        console.log(`[SmartAudio] Trying play-dl search for query: "${q}"`);
                        const play = require('play-dl');
                        const playResults = await play.search(q, { limit: 10 });
                        if (playResults && playResults.length > 0) {
                            return playResults.map((r) => ({
                                id: r.id,
                                title: r.title,
                                duration: r.durationInSec,
                                uploader: r.channel?.name || ''
                            }));
                        }
                    }
                    catch (playSearchErr) {
                        console.warn(`[SmartAudio] play-dl search failed: ${playSearchErr.message}`);
                    }
                    try {
                        console.log(`[SmartAudio] Trying yt-dlp search for query: "${q}"`);
                        const { stdout } = await (0, exports.runYtDlp)(['--socket-timeout', '20', '--no-check-certificates', '--dump-json', '--flat-playlist', '--no-warnings', `ytsearch10:${q}`]);
                        const results = stdout.trim().split('\n').filter(l => l.trim()).map(line => {
                            try {
                                return JSON.parse(line);
                            }
                            catch {
                                return null;
                            }
                        }).filter(v => v);
                        if (results && results.length > 0) {
                            return results;
                        }
                        console.warn('[SmartAudio] yt-dlp search returned 0 candidates. Falling back to alternative search methods...');
                    }
                    catch (ytSearchErr) {
                        console.warn(`[SmartAudio] yt-dlp search failed (${ytSearchErr.message.slice(0, 120)}). Trying fallback search methods...`);
                    }
                    // Fallback 1: Direct YouTube HTML Search Scraper
                    const directResults = await ExternalMetadataService.searchYoutubeDirect(q);
                    if (directResults && directResults.length > 0) {
                        return directResults;
                    }
                    // Fallback 2: FreightPass (Y2Mate clone) Scraper
                    const fpResults = await ExternalMetadataService.searchYoutubeViaFreightPass(q);
                    if (fpResults && fpResults.length > 0) {
                        return fpResults;
                    }
                    // Fallback 3: HexaDesigns (Mp3Juice clone) Scraper
                    const hdResults = await ExternalMetadataService.searchYoutubeViaHexaDesigns(q);
                    if (hdResults && hdResults.length > 0) {
                        return hdResults;
                    }
                    return [];
                };
                console.log("[SmartAudio] Fetching audio candidates for validator checklist...");
                const primaryArtist = artist.split(',')[0].trim().replace(/\s*feat\.?\s*.*/i, '').replace(/\s*ft\.?\s*.*/i, '').trim();
                // Run multiple searches concurrently to cast a wide net
                const [officialCands, topicCands, cleanCands] = await Promise.all([
                    getCandidates(`${primaryArtist} ${title} official audio`).catch(() => []),
                    getCandidates(`${primaryArtist} ${title} topic`).catch(() => []),
                    getCandidates(`${primaryArtist} ${title}`).catch(() => [])
                ]);
                // Combine and deduplicate candidates by ID
                const allCandidates = [...topicCands, ...officialCands, ...cleanCands];
                const seenIds = new Set();
                let candidates = [];
                for (const cand of allCandidates) {
                    if (!seenIds.has(cand.id)) {
                        seenIds.add(cand.id);
                        candidates.push(cand);
                    }
                }
                const scored = candidates.map((v) => ({
                    ...v,
                    score: validateMatch(v.title, v.uploader || v.channel || '', v.duration, v.uploader || v.channel)
                })).sort((a, b) => b.score - a.score);
                // Log top candidates for debugging
                scored.slice(0, 3).forEach(c => console.log(`[SmartAudio] Candidate: "${c.title}" | Score: ${c.score} | Duration: ${c.duration}s`));
                const valid = scored.filter(v => v.score >= 45);
                // Pick the best candidate: preferably one that meets the threshold
                const best = valid.length > 0 ? valid[0] : (scored.length > 0 ? scored[0] : null);
                if (!best) {
                    throw new Error("Validation Failed: No audio candidates found at all.");
                }
                if (valid.length === 0) {
                    if (artist && artist.trim().length > 1) {
                        throw new Error(`Validation Failed: No verified audio candidate found for "${title}" by "${artist}".`);
                    }
                    console.warn(`[SmartAudio] Top candidate scored low (${best.score}), but using as fallback: "${best.title}"`);
                }
                const result = (async () => {
                    console.log(`[SmartAudio] Selected candidate: "${best.title}" (Score: ${best.score}, Duration: ${best.duration}s)`);
                    const videoUrl = `https://www.youtube.com/watch?v=${best.id}`;
                    const sourceType = best.score >= 45 ? 'smart_validated' : 'smart_fallback';
                    // If we only need a preview, do not download the file to R2
                    // We return watchUrl instantly so the backend proxy can stream it in the background
                    if (options.preview) {
                        return { url: videoUrl, duration: best.duration, sourceType: 'preview_only', watchUrl: videoUrl };
                    }
                    const fileId = `smart-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
                    const fileStem = path_1.default.join(tempDir, fileId);
                    // Fast Path: Try Clean 320kbps CDN first (saves server CPU, avoids yt-dlp rate limits)
                    try {
                        const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                        const cleanCdn = await CleanCdnAudioService.resolveAudio({
                            title,
                            primaryArtist: artist,
                            duration: targetDuration || best.duration
                        });
                        if (cleanCdn?.url) {
                            console.log(`[SmartAudio] Clean 320kbps CDN direct stream resolved for intake: ${cleanCdn.url.slice(0, 70)}...`);
                            return { url: cleanCdn.url, duration: cleanCdn.duration || best.duration, sourceType: 'clean_cdn_direct', watchUrl: videoUrl };
                        }
                    }
                    catch (cleanCdnErr) {
                        console.warn(`[SmartAudio] Clean CDN intake skipped:`, cleanCdnErr.message);
                    }
                    // Direct streaming via stream proxy URL (no physical file download)
                    const streamProxyUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(videoUrl)}`;
                    console.log(`[SmartAudio] Using direct stream proxy for intake: ${streamProxyUrl}`);
                    return { url: streamProxyUrl, duration: best.duration, sourceType: 'stream_proxy', watchUrl: videoUrl };
                })();
                const finalResult = await result;
                audioSearchCache.set(cacheKey, { ...finalResult, expires: Date.now() + CACHE_TTL });
                return finalResult;
            }
            catch (err) {
                console.error(`[SmartAudio] Intake failed for ${title}:`, err.message);
                // Resilient Apify Spotify full MP3 fallback
                try {
                    console.log(`[SmartAudio] Attempting Apify Spotify fallback for: "${artist} - ${title}"`);
                    const apifyAudioUrl = await ExternalMetadataService.fetchAudioViaApifySpotify(directUrl || `${artist} - ${title}`);
                    if (apifyAudioUrl) {
                        let resolvedAudioUrl = apifyAudioUrl;
                        if (!options.preview) {
                            try {
                                const fileId = `apify-${Date.now()}-${Math.floor(Math.random() * 10000)}`;
                                const tempFile = path_1.default.join(tempDir, `${fileId}.mp3`);
                                await ExternalMetadataService.downloadFile(apifyAudioUrl, tempFile);
                                if (fs_1.default.existsSync(tempFile)) {
                                    const buffer = fs_1.default.readFileSync(tempFile);
                                    const fileKey = `zenify/smart_imports/${fileId}.mp3`;
                                    resolvedAudioUrl = await (0, s3_1.uploadToR2)(fileKey, buffer, 'audio/mpeg');
                                    fs_1.default.unlinkSync(tempFile);
                                    console.log(`[SmartAudio] Uploaded Apify Spotify audio to R2: ${resolvedAudioUrl}`);
                                }
                            }
                            catch (r2UploadErr) {
                                console.warn(`[SmartAudio] Failed to persist Apify audio to R2, using direct URL:`, r2UploadErr.message);
                            }
                        }
                        const fallbackResult = {
                            url: resolvedAudioUrl,
                            duration: targetDuration,
                            sourceType: 'apify_spotify_fallback',
                            watchUrl: directUrl || undefined
                        };
                        audioSearchCache.set(cacheKey, { ...fallbackResult, expires: Date.now() + CACHE_TTL });
                        return fallbackResult;
                    }
                }
                catch (apifyFallbackErr) {
                    console.warn(`[SmartAudio] Apify Spotify fallback error:`, apifyFallbackErr.message);
                }
                // Resilient Multi-Backup Fallback: JioSaavn Clean CDN & Apple iTunes AAC Stream (global)
                try {
                    console.log(`[SmartAudio] Attempting multi-tier CDN fallback for: "${artist} - ${title}"`);
                    const cleanT = title.split('|')[0].replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').trim();
                    const cleanA = artist.replace(/\(.*?\)/g, '').split(/[,&/|]/)[0].trim();
                    // Tier 1: JioSaavn Clean CDN (320kbps)
                    try {
                        const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                        const cdnResult = await CleanCdnAudioService.resolveAudio({
                            title: cleanT,
                            primaryArtist: cleanA,
                            duration: targetDuration
                        });
                        if (cdnResult?.url) {
                            console.log(`[SmartAudio] Clean CDN fallback resolved for "${title}":`, cdnResult.url);
                            const cdnFallback = {
                                url: cdnResult.url,
                                duration: cdnResult.duration || targetDuration,
                                sourceType: 'clean_cdn_direct',
                                watchUrl: directUrl || undefined
                            };
                            audioSearchCache.set(cacheKey, { ...cdnFallback, expires: Date.now() + CACHE_TTL });
                            return cdnFallback;
                        }
                    }
                    catch { }
                    // Tier 2: RapidAPI Spotify Downloader (full MP3 song)
                    const rapidApiKey = process.env.RAPIDAPI_KEY || (process.env.RAPIDAPI_KEYS ? process.env.RAPIDAPI_KEYS.split(',')[0].trim() : null);
                    if (rapidApiKey) {
                        const queryForRapid = cleanA ? `${cleanA} - ${cleanT}` : cleanT;
                        try {
                            const rapidRes = await axios_1.default.get('https://spotify81.p.rapidapi.com/download_track', {
                                params: { q: queryForRapid, onlyLinks: 'true' },
                                headers: { 'x-rapidapi-key': rapidApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                                timeout: 10000
                            }).catch(() => null);
                            if (rapidRes?.data?.url && !rapidRes.data.url.includes('audio-ssl') && !rapidRes.data.url.includes('mzstatic') && !rapidRes.data.url.includes('itunes.apple.com')) {
                                console.log(`[SmartAudio] RapidAPI full audio resolved for "${title}":`, rapidRes.data.url);
                                const rapidFallback = {
                                    url: rapidRes.data.url,
                                    duration: targetDuration,
                                    sourceType: 'rapidapi_direct',
                                    watchUrl: directUrl || undefined
                                };
                                audioSearchCache.set(cacheKey, { ...rapidFallback, expires: Date.now() + CACHE_TTL });
                                return rapidFallback;
                            }
                        }
                        catch { }
                    }
                }
                catch (fallbackCatchErr) {
                    console.warn(`[SmartAudio] Multi-tier fallback error:`, fallbackCatchErr.message);
                }
                throw err;
            }
        })().finally(() => {
            inFlightAudioSearches.delete(cacheKey);
        });
        inFlightAudioSearches.set(cacheKey, searchTask);
        return searchTask;
    }
    /**
     * Fast path: Search YouTube using RapidAPI (youtube138) to skip slow yt-dlp scraping
     */
    static async searchYoutubeRapidAPI(query) {
        const rapidApiKey = await system_settings_service_1.SystemSettingsService.getRapidApiKey();
        try {
            const searchRes = await axios_1.default.get('https://youtube138.p.rapidapi.com/search/', {
                params: { q: query, hl: 'en', gl: 'US' },
                headers: {
                    'x-rapidapi-key': rapidApiKey,
                    'x-rapidapi-host': 'youtube138.p.rapidapi.com'
                },
                timeout: 3000
            });
            const contents = searchRes.data?.contents || [];
            const results = [];
            for (const item of contents) {
                if (item.type === 'video' && item.video && item.video.videoId) {
                    const v = item.video;
                    results.push({
                        id: v.videoId,
                        title: v.title,
                        duration: v.lengthSeconds || 0,
                        uploader: v.author?.title || '',
                        channel: v.author?.title || ''
                    });
                }
            }
            return results;
        }
        catch (e) {
            console.warn("[RapidAPI] YouTube Search failed:", e.message);
            return [];
        }
    }
    /**
     * Secondary Fallback: Search Spotify via RapidAPI for high-quality metadata (Cover art, clean title/artist)
     */
    static async searchSpotifyRapidAPI(query) {
        try {
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            const searchRes = await axios.get('https://spotify-music-data-api.p.rapidapi.com/search/', {
                params: { type: 'multi', q: query, numberOfTopResults: 5, limit: 10, offset: 0 },
                headers: {
                    'x-rapidapi-key': process.env.RAPIDAPI_KEY,
                    'x-rapidapi-host': 'spotify-music-data-api.p.rapidapi.com'
                },
                timeout: 5000
            });
            if (searchRes.data?.tracks?.items?.length > 0) {
                const track = searchRes.data.tracks.items[0]?.data;
                if (track) {
                    console.log(`[SmartAudio] Spotify Metadata Fallback success for: ${query}`);
                    const coverArts = track.albumOfTrack?.coverArt?.sources || [];
                    const bestCover = coverArts.length > 0 ? coverArts[coverArts.length - 1].url : null;
                    return {
                        title: track.name,
                        artist: track.artists?.items?.[0]?.profile?.name || '',
                        duration: track.duration?.totalMilliseconds ? Math.floor(track.duration.totalMilliseconds / 1000) : 0,
                        coverUrl: bestCover
                    };
                }
            }
            return null;
        }
        catch (e) {
            console.warn("[RapidAPI] Spotify Search Fallback failed:", e.message);
            return null;
        }
    }
    /**
     * Resilient Fallback: Stream full-length MP3 via Apify Actor easyapi/spotify-music-mp3-downloader.
     * Engaged when YouTube stream extraction / yt-dlp is blocked or fails.
     */
    static async fetchAudioViaApifySpotify(trackUrlOrQuery) {
        try {
            let spotifyUrl = (trackUrlOrQuery || '').trim();
            if (!spotifyUrl)
                return null;
            // Normalize Spotify URI
            if (spotifyUrl.startsWith('spotify:track:')) {
                const id = spotifyUrl.split(':')[2];
                spotifyUrl = `https://open.spotify.com/track/${id}`;
            }
            // If not already a direct Spotify track URL, resolve one via Spotify Search API
            if (!spotifyUrl.includes('spotify.com/track/')) {
                // If it's a YouTube URL, extract videoId and fetch title via oEmbed
                let searchQuery = spotifyUrl;
                const ytMatch = spotifyUrl.match(/(?:v=|youtu\.be\/|embed\/|\/v\/)([a-zA-Z0-9_-]{11})/);
                if (ytMatch) {
                    try {
                        const oembed = await axios_1.default.get(`https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=${ytMatch[1]}&format=json`, { timeout: 3000 }).catch(() => null);
                        if (oembed?.data?.title) {
                            searchQuery = `${oembed.data.author_name || ''} ${oembed.data.title}`;
                        }
                    }
                    catch { }
                }
                const cleanQuery = searchQuery
                    .replace(/^ytsearch[0-9]*:/, '')
                    .replace(/https?:\/\/[^\s]+/g, '')
                    .replace(/\(Official Audio\)/i, '')
                    .replace(/\(Official Video\)/i, '')
                    .replace(/\(Lyric Video\)/i, '')
                    .replace(/\(.*?\)/g, '')
                    .replace(/\[.*?\]/g, '')
                    .split('|')[0]
                    .trim();
                if (!cleanQuery)
                    return null;
                console.log(`[ApifySpotify] Resolving Spotify track URL for: "${cleanQuery}"`);
                const spotifyKey = await system_settings_service_1.SystemSettingsService.getSpotifyApiKey();
                let foundTrackId = null;
                if (spotifyKey) {
                    // 1. Try spotify81 search
                    try {
                        const res81 = await axios_1.default.get('https://spotify81.p.rapidapi.com/search', {
                            params: { q: cleanQuery, type: 'tracks', limit: 3 },
                            headers: {
                                'x-rapidapi-key': spotifyKey,
                                'x-rapidapi-host': 'spotify81.p.rapidapi.com'
                            },
                            timeout: 5000
                        });
                        const items = res81.data?.tracks || [];
                        if (items.length > 0) {
                            const trackData = items[0]?.data || items[0];
                            if (trackData?.id) {
                                foundTrackId = trackData.id;
                            }
                        }
                    }
                    catch (e81) {
                        console.warn('[ApifySpotify] spotify81 search error:', e81.message);
                    }
                    // 2. Try spotify-downloader9 search
                    if (!foundTrackId) {
                        try {
                            const res9 = await axios_1.default.get('https://spotify-downloader9.p.rapidapi.com/search', {
                                params: { q: cleanQuery, type: 'tracks', limit: 3 },
                                headers: {
                                    'x-rapidapi-key': spotifyKey,
                                    'x-rapidapi-host': 'spotify-downloader9.p.rapidapi.com'
                                },
                                timeout: 5000
                            });
                            const items = res9.data?.data?.tracks?.items || [];
                            if (items.length > 0 && items[0]?.id) {
                                foundTrackId = items[0].id;
                            }
                        }
                        catch (e9) {
                            console.warn('[ApifySpotify] spotify-downloader9 search error:', e9.message);
                        }
                    }
                }
                if (foundTrackId) {
                    spotifyUrl = `https://open.spotify.com/track/${foundTrackId}`;
                    console.log(`[ApifySpotify] Successfully matched "${cleanQuery}" -> ${spotifyUrl}`);
                }
                else {
                    console.warn(`[ApifySpotify] Could not resolve Spotify track ID for: "${cleanQuery}"`);
                    return null;
                }
            }
            const apifyToken = await system_settings_service_1.SystemSettingsService.getApifyToken();
            if (!apifyToken) {
                console.warn('[ApifySpotify] Missing APIFY_API_TOKEN');
                return null;
            }
            console.log(`[ApifySpotify] Invoking Apify Actor easyapi/spotify-music-mp3-downloader for: ${spotifyUrl}`);
            const start = Date.now();
            const res = await axios_1.default.post(`https://api.apify.com/v2/acts/easyapi~spotify-music-mp3-downloader/run-sync-get-dataset-items?token=${apifyToken}`, { links: [spotifyUrl] }, {
                headers: { 'Content-Type': 'application/json' },
                timeout: 45000
            });
            const items = res.data;
            if (Array.isArray(items) && items.length > 0) {
                const first = items[0];
                const mediaUrl = first?.result?.medias?.[0]?.url;
                if (mediaUrl && typeof mediaUrl === 'string' && mediaUrl.startsWith('http')) {
                    console.log(`[ApifySpotify] Successfully resolved full MP3 stream in ${Date.now() - start}ms: ${mediaUrl.slice(0, 80)}...`);
                    return mediaUrl;
                }
            }
            console.warn('[ApifySpotify] Actor completed without returning valid media URL');
            return null;
        }
        catch (err) {
            console.error('[ApifySpotify] Resolution failed:', err.message);
            return null;
        }
    }
    /**
     * Helper to execute yt-dlp with automatic fallback for format/bot-detection issues.
     */
    static async execYtDlp(args, url, fileStem) {
        if (url.includes('music.youtube.com')) {
            url = url.replace('music.youtube.com', 'youtube.com');
        }
        const outputArgs = fileStem ? ['-o', `${fileStem}.%(ext)s`] : [];
        // Removed --force-ipv6 as it causes instant failure on networks without outbound IPv6
        const commonFlags = ['--socket-timeout', '30', '--extractor-retries', '3', '--no-check-certificates', '--no-warnings'];
        const extraArgs = args ? args.trim().split(/\s+/).filter(Boolean) : [];
        const isMetadataQuery = args.includes('--dump-json') ||
            args.includes('--write-subs') ||
            args.includes('--write-auto-subs') ||
            args.includes('--skip-download') ||
            args.includes('--flat-playlist') ||
            args.includes('-g') ||
            args.includes('--get-url');
        // Strategy 1: Try public/alternative APIs first (no yt-dlp needed)
        if (!isMetadataQuery && (url.includes('youtube.com') || url.includes('youtu.be'))) {
            try {
                console.log('[SmartAudio] Trying public API extraction first...');
                const streamUrl = await ExternalMetadataService.fetchYoutubeAudioViaPublicAPI(url);
                if (streamUrl) {
                    if (fileStem) {
                        const dest = `${fileStem}.mp3`;
                        await ExternalMetadataService.downloadFile(streamUrl, dest);
                        console.log(`[SmartAudio] Public API download successful: ${dest}`);
                    }
                    return streamUrl;
                }
            }
            catch (apiErr) {
                console.warn(`[SmartAudio] Public API failed: ${apiErr.message.slice(0, 80)}`);
            }
        }
        // Strategy 2: yt-dlp with Node JS runtime and resilient client strategies
        const strategies = [
            {
                name: 'default (node-powered modern client)',
                args: ['--force-ipv4', ...commonFlags, ...extraArgs, '-f', 'bestaudio[ext=m4a]/bestaudio/best', ...outputArgs, url]
            },
            {
                name: 'ios client (anti-bot bypass)',
                args: ['--force-ipv4', ...commonFlags, ...extraArgs, '--extractor-args', 'youtube:player_client=ios', '-f', 'bestaudio/best', ...outputArgs, url]
            },
            {
                name: 'android_vr client (anti-bot bypass)',
                args: ['--force-ipv4', ...commonFlags, ...extraArgs, '--extractor-args', 'youtube:player_client=android_vr', '-f', 'bestaudio/best', ...outputArgs, url]
            },
            {
                name: 'mweb client',
                args: ['--force-ipv4', ...commonFlags, ...extraArgs, '--extractor-args', 'youtube:player_client=mweb', '-f', 'bestaudio/best', ...outputArgs, url]
            },
            {
                name: 'default (IPv6 fallback)',
                args: ['--force-ipv6', ...commonFlags, ...extraArgs, '-f', 'bestaudio[ext=m4a]/bestaudio/best', ...outputArgs, url]
            },
        ];
        for (const strategy of strategies) {
            try {
                console.log(`[SmartAudio] Trying yt-dlp ${strategy.name}...`);
                const { stdout } = await (0, exports.runYtDlp)(strategy.args);
                console.log(`[SmartAudio] Success with ${strategy.name}`);
                return stdout;
            }
            catch (err) {
                console.warn(`[SmartAudio] ${strategy.name} failed: ${err.message?.slice(0, 100)}`);
            }
        }
        // Strategy 3: Final retry of public APIs
        console.warn("[SmartAudio] All yt-dlp strategies failed. Final API retry...");
        try {
            const streamUrl = await ExternalMetadataService.fetchYoutubeAudioViaPublicAPI(url);
            if (streamUrl) {
                if (fileStem) {
                    const dest = `${fileStem}.mp3`;
                    await ExternalMetadataService.downloadFile(streamUrl, dest);
                }
                return streamUrl;
            }
        }
        catch (e) {
            console.error("[SmartAudio] Final API retry failed:", e.message);
        }
        throw new Error(`Audio intake failed: All download methods exhausted. Please ensure yt-dlp is updated (run: yt-dlp -U or pip install -U yt-dlp). YouTube may also be blocking requests temporarily.`);
    }
    /**
     * Downloads a file from direct URL to disk.
     */
    static async downloadFile(url, outputPath) {
        console.log(`[SmartAudio] Downloading stream directly to: ${outputPath}`);
        const response = await (0, axios_1.default)({
            method: 'get',
            url: url,
            responseType: 'stream',
            headers: {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
            },
            timeout: 30000
        });
        const writer = fs_1.default.createWriteStream(outputPath);
        return new Promise((resolve, reject) => {
            let lastBytes = 0;
            let currentBytes = 0;
            // Watchdog: reject if no data received for 20 seconds
            const timer = setInterval(() => {
                if (currentBytes === lastBytes) {
                    clearInterval(timer);
                    response.data.destroy();
                    writer.destroy();
                    reject(new Error("Download stream stalled (no data received for 20s)"));
                }
                else {
                    lastBytes = currentBytes;
                }
            }, 20000);
            response.data.on('data', (chunk) => {
                currentBytes += chunk.length;
            });
            response.data.on('error', (err) => {
                clearInterval(timer);
                reject(err);
            });
            writer.on('finish', () => {
                clearInterval(timer);
                resolve();
            });
            writer.on('error', (err) => {
                clearInterval(timer);
                reject(err);
            });
            response.data.pipe(writer);
        });
    }
    /**
     * Fetches YouTube audio stream URLs via multiple public APIs and Invidious instances.
     * Order: Invidious -> Piped -> Cobalt -> direct page extraction -> yt-dlp -g
     */
    static async fetchYoutubeAudioViaPublicAPI(youtubeUrl) {
        console.log(`[SmartAudio] Requesting audio stream from yt-search-and-download-mp3 API for: ${youtubeUrl}`);
        try {
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            const res = await axios.get('https://yt-search-and-download-mp3.p.rapidapi.com/mp3', {
                params: { url: youtubeUrl },
                headers: {
                    'x-rapidapi-key': process.env.RAPIDAPI_KEY,
                    'x-rapidapi-host': 'yt-search-and-download-mp3.p.rapidapi.com'
                },
                timeout: 15000
            });
            if (res.data && res.data.success && res.data.download) {
                console.log(`[SmartAudio] Successfully obtained MP3 URL from RapidAPI!`);
                return res.data.download;
            }
            console.warn('[SmartAudio] RapidAPI responded but did not provide a download URL.');
            return null;
        }
        catch (err) {
            console.warn(`[SmartAudio] yt-search-and-download-mp3 RapidAPI failed: ${err.message}`);
            return null;
        }
    }
    /**
     * Fallback 1: Scrapes YouTube search page directly via axios and parses ytInitialData.
     */
    static async searchYoutubeDirect(query) {
        const userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
        try {
            console.log(`[SmartAudio] [YoutubeDirect] Searching directly for: "${query}"`);
            const res = await axios_1.default.get(`https://www.youtube.com/results?search_query=${encodeURIComponent(query)}`, {
                headers: {
                    'User-Agent': userAgent,
                    'Accept-Language': 'en-US,en;q=0.9'
                },
                timeout: 8000
            });
            const html = res.data;
            const match = html.match(/var ytInitialData\s*=\s*({.*?});/);
            if (!match) {
                console.warn('[YoutubeDirect] Could not find ytInitialData in HTML');
                return [];
            }
            const data = JSON.parse(match[1]);
            let contents = null;
            try {
                contents = data.contents.twoColumnSearchResultsRenderer.primaryContents.sectionListRenderer.contents[0].itemSectionRenderer.contents;
            }
            catch (e) { }
            if (!contents) {
                try {
                    const items = data.contents.twoColumnSearchResultsRenderer.primaryContents.sectionListRenderer.contents;
                    for (const item of items) {
                        if (item.itemSectionRenderer) {
                            contents = item.itemSectionRenderer.contents;
                            break;
                        }
                    }
                }
                catch (e) { }
            }
            if (!contents) {
                console.warn('[YoutubeDirect] Could not parse contents path in ytInitialData');
                return [];
            }
            const results = [];
            for (const item of contents) {
                if (item.videoRenderer) {
                    const vr = item.videoRenderer;
                    const title = vr.title?.runs?.[0]?.text || vr.title?.accessibility?.accessibilityData?.label || 'Unknown Title';
                    const id = vr.videoId;
                    const durationText = vr.lengthText?.simpleText || '';
                    const uploader = vr.ownerText?.runs?.[0]?.text || vr.shortBylineText?.runs?.[0]?.text || 'Unknown';
                    let durationSeconds = 180;
                    if (durationText) {
                        const parts = durationText.split(':').map((x) => parseInt(x, 10));
                        if (parts.every((x) => !isNaN(x))) {
                            if (parts.length === 2) {
                                durationSeconds = parts[0] * 60 + parts[1];
                            }
                            else if (parts.length === 3) {
                                durationSeconds = parts[0] * 3600 + parts[1] * 60 + parts[2];
                            }
                        }
                    }
                    const videoId = id || vr.videoId;
                    const rawThumb = vr.thumbnail?.thumbnails?.[vr.thumbnail.thumbnails.length - 1]?.url || '';
                    const thumb = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { videoId, kind: 'video' }) || `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`;
                    results.push({
                        id: videoId,
                        videoId: videoId,
                        title,
                        duration: durationSeconds,
                        thumbnail: thumb,
                        uploader,
                        channel: uploader
                    });
                }
            }
            console.log(`[YoutubeDirect] Successfully scraped ${results.length} candidates.`);
            return results;
        }
        catch (e) {
            console.error('[YoutubeDirect] Direct search failed:', e.message);
            return [];
        }
    }
    /**
     * Pure YouTube Music Database Search (music.youtube.com Innertube API)
     * Queries official music tracks, artists, albums, and releases only.
     */
    static async searchYoutubeMusicInnertube(query) {
        try {
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            const ymd = new Date().toISOString().slice(0, 10).replace(/-/g, '');
            const postData = {
                context: {
                    client: {
                        clientName: 'WEB_REMIX',
                        clientVersion: `1.${ymd}.01.00`,
                        hl: 'en',
                        gl: 'IN'
                    }
                },
                query: query,
                params: 'EgWKAQIIAWoKEAUQAxAEEAkQEQ%3D%3D' // Pure YouTube Music songs only filter
            };
            const res = await axios.post('https://music.youtube.com/youtubei/v1/search', postData, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                    'Origin': 'https://music.youtube.com',
                    'Referer': 'https://music.youtube.com/',
                    'Content-Type': 'application/json'
                },
                timeout: 7000
            });
            const data = res.data;
            const sections = data?.contents?.tabbedSearchResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents || [];
            const results = [];
            const seenVideoIds = new Set();
            const parseRenderer = (m) => {
                if (!m)
                    return;
                const flexCols = m.flexColumns || [];
                const title = flexCols[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text;
                const videoId = m.playlistItemData?.videoId ||
                    flexCols[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.navigationEndpoint?.watchEndpoint?.videoId ||
                    m.overlay?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint?.videoId;
                if (!title || !videoId || seenVideoIds.has(videoId))
                    return;
                seenVideoIds.add(videoId);
                const secondColRuns = flexCols[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
                let artist = secondColRuns[0]?.text || 'Unknown Artist';
                let album = 'Single';
                let durationSeconds = 180;
                // Extract exact duration from runs
                for (let i = secondColRuns.length - 1; i >= 0; i--) {
                    const text = secondColRuns[i]?.text || '';
                    if (text.includes(':')) {
                        const parts = text.split(':').map((x) => parseInt(x, 10));
                        if (parts.length === 2 && !isNaN(parts[0]) && !isNaN(parts[1])) {
                            durationSeconds = parts[0] * 60 + parts[1];
                        }
                        else if (parts.length === 3 && !isNaN(parts[0])) {
                            durationSeconds = parts[0] * 3600 + parts[1] * 60 + parts[2];
                        }
                        break;
                    }
                }
                // Extract album name from runs
                for (let i = 1; i < secondColRuns.length - 1; i++) {
                    const run = secondColRuns[i];
                    if (run.navigationEndpoint?.browseEndpoint?.browseEndpointContextSupportedConfigs?.browseEndpointContextMusicConfig?.pageType === 'MUSIC_PAGE_TYPE_ALBUM') {
                        album = run.text || album;
                        break;
                    }
                }
                const thumbs = m.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                const highResThumb = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { videoId, kind: 'song' });
                results.push({
                    id: videoId,
                    videoId: videoId,
                    title: title.trim(),
                    artist: artist.trim(),
                    uploader: artist.trim(),
                    album: album.trim(),
                    duration: durationSeconds,
                    thumbnail: highResThumb || `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`,
                    isYtMusic: true
                });
            };
            for (const section of sections) {
                // Top Result Card (Echo-Music pattern)
                if (section.musicCardShelfRenderer) {
                    const card = section.musicCardShelfRenderer;
                    const cardTitle = card.title?.runs?.[0]?.text;
                    const cardVideoId = card.onTap?.watchEndpoint?.videoId;
                    if (cardTitle && cardVideoId && !seenVideoIds.has(cardVideoId)) {
                        seenVideoIds.add(cardVideoId);
                        const subRuns = card.subtitle?.runs || [];
                        const cardArtist = subRuns[0]?.text || 'Unknown Artist';
                        const thumbs = card.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                        const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                        results.push({
                            id: cardVideoId,
                            videoId: cardVideoId,
                            title: cardTitle.trim(),
                            artist: cardArtist.trim(),
                            uploader: cardArtist.trim(),
                            album: 'Top Result',
                            duration: 210,
                            thumbnail: (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { videoId: cardVideoId, kind: 'song' }) || `https://i.ytimg.com/vi/${cardVideoId}/maxresdefault.jpg`,
                            isYtMusic: true
                        });
                    }
                    // Nested items in the top card
                    for (const item of (card.contents || [])) {
                        parseRenderer(item.musicResponsiveListItemRenderer);
                    }
                }
                // Shelves: Songs, Albums, Videos
                if (section.musicShelfRenderer) {
                    for (const item of (section.musicShelfRenderer.contents || [])) {
                        parseRenderer(item.musicResponsiveListItemRenderer);
                    }
                }
                // Fallback item sections
                if (section.itemSectionRenderer) {
                    for (const item of (section.itemSectionRenderer.contents || [])) {
                        parseRenderer(item.musicResponsiveListItemRenderer);
                    }
                }
            }
            console.log(`[SmartAudio] [YTMusicInnertube] Found ${results.length} official YouTube Music tracks for: "${query}"`);
            return results;
        }
        catch (err) {
            console.warn(`[SmartAudio] [YTMusicInnertube] Search failed for "${query}":`, err.message);
            return [];
        }
    }
    /**
     * Unified YouTube Music Search: Priority #1 is music.youtube.com (YouTube Music DB),
     * with graceful fallbacks across RapidAPI, Direct Scraper & mirrors
     */
    static async searchYoutubeMusic(query) {
        const cacheKey = query.trim().toLowerCase();
        const cached = youtubeSearchCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return cached.results;
        }
        let results = [];
        // 1. PRIMARY: Official YouTube Music Database (music.youtube.com only)
        try {
            results = await ExternalMetadataService.searchYoutubeMusicInnertube(query);
        }
        catch { }
        // 2. Secondary fallback
        if (!results || results.length === 0) {
            try {
                results = await ExternalMetadataService.searchYoutubeRapidAPI(query);
            }
            catch { }
        }
        // 3. Third fallback
        if (!results || results.length === 0) {
            try {
                results = await ExternalMetadataService.searchYoutubeDirect(query);
            }
            catch { }
        }
        // 4. Fourth fallback
        if (!results || results.length === 0) {
            try {
                results = await ExternalMetadataService.searchYoutubeViaFreightPass(query);
            }
            catch { }
        }
        if (results && results.length > 0) {
            youtubeSearchCache.set(cacheKey, { results, expires: Date.now() + 10 * 60 * 1000 });
        }
        return results || [];
    }
    /**
     * Official YouTube Music Live Engine (music.youtube.com Innertube WEB_REMIX API)
     * Fetches raw browse endpoint responses with 15-minute in-memory caching.
     */
    static async browseYoutubeMusic(browseId) {
        const cacheKey = `browse_${browseId}`;
        const cached = ytMusicFeedCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return cached.data;
        }
        try {
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            const ymd = new Date().toISOString().slice(0, 10).replace(/-/g, '');
            const res = await axios.post('https://music.youtube.com/youtubei/v1/browse', {
                context: {
                    client: {
                        clientName: 'WEB_REMIX',
                        clientVersion: `1.${ymd}.01.00`,
                        hl: 'en',
                        gl: 'IN'
                    }
                },
                browseId
            }, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                    'Origin': 'https://music.youtube.com',
                    'Referer': 'https://music.youtube.com/',
                    'Content-Type': 'application/json'
                },
                timeout: 8000
            });
            if (res.data) {
                ytMusicFeedCache.set(cacheKey, { data: res.data, expires: Date.now() + 15 * 60 * 1000 });
            }
            return res.data;
        }
        catch (err) {
            console.warn(`[YTMusic] Browse failed for "${browseId}":`, err.message);
            return null;
        }
    }
    /**
     * Extracts real-time trending tracks from YouTube Music Explore (FEmusic_explore)
     */
    static async fetchYoutubeMusicExploreTrending() {
        const cacheKey = 'ytm_explore_trending';
        const cached = ytMusicFeedCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return cached.data;
        }
        try {
            const data = await ExternalMetadataService.browseYoutubeMusic('FEmusic_explore');
            const sections = data?.contents?.singleColumnBrowseResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents || [];
            const trendingSection = sections.find((s) => s.musicCarouselShelfRenderer?.header?.musicCarouselShelfBasicHeaderRenderer?.title?.runs?.[0]?.text?.toLowerCase().includes('trending'));
            const items = trendingSection?.musicCarouselShelfRenderer?.contents || [];
            const results = [];
            for (const item of items) {
                const r = item.musicResponsiveListItemRenderer;
                if (!r)
                    continue;
                const flex = r.flexColumns || [];
                const title = flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text;
                const videoId = r.playlistItemData?.videoId || flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.navigationEndpoint?.watchEndpoint?.videoId;
                const subRuns = flex[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
                const artistName = subRuns[0]?.text || 'Trending Artist';
                // Get high-res square thumbnail (1200x1200)
                const thumbs = r.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                const highResThumb = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { videoId, kind: 'song' });
                if (title && videoId) {
                    results.push({
                        id: `yt-${videoId}`,
                        title: title.trim(),
                        coverUrl: highResThumb,
                        audioUrl: `https://www.youtube.com/watch?v=${videoId}`,
                        duration: 210,
                        genre: 'Trending',
                        trendingScore: 95,
                        artist: { id: '', name: artistName.trim() },
                        album: { id: `yt-album-${videoId}`, title: title.trim(), coverUrl: highResThumb },
                        isVirtual: true,
                        isYoutube: true,
                        youtubeId: videoId
                    });
                }
            }
            if (results.length > 0) {
                ytMusicFeedCache.set(cacheKey, { data: results, expires: Date.now() + 15 * 60 * 1000 });
            }
            return results;
        }
        catch (err) {
            console.warn('[YTMusic] fetchYoutubeMusicExploreTrending failed:', err.message);
            return [];
        }
    }
    /**
     * Extracts real-time new albums & singles from YouTube Music Explore (FEmusic_explore)
     */
    static async fetchYoutubeMusicExploreAlbums() {
        const cacheKey = 'ytm_explore_albums';
        const cached = ytMusicFeedCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return cached.data;
        }
        try {
            const data = await ExternalMetadataService.browseYoutubeMusic('FEmusic_explore');
            const sections = data?.contents?.singleColumnBrowseResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents || [];
            const albumsSection = sections.find((s) => {
                const title = s.musicCarouselShelfRenderer?.header?.musicCarouselShelfBasicHeaderRenderer?.title?.runs?.[0]?.text?.toLowerCase() || '';
                return title.includes('new albums') || title.includes('albums');
            });
            const items = albumsSection?.musicCarouselShelfRenderer?.contents || [];
            const results = [];
            for (const item of items) {
                const r = item.musicTwoRowItemRenderer;
                if (!r)
                    continue;
                const albumTitle = r.title?.runs?.map((x) => x.text).join('')?.trim();
                const subtitle = r.subtitle?.runs?.map((x) => x.text).join('')?.trim() || '';
                const browseId = r.navigationEndpoint?.browseEndpoint?.browseId;
                let artistName = 'Various Artists';
                if (subtitle.includes(' • ')) {
                    artistName = subtitle.split(' • ').slice(1).join(' • ').trim();
                }
                else if (subtitle) {
                    artistName = subtitle;
                }
                const thumbs = r.thumbnailRenderer?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                const highResCover = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { kind: 'album' });
                if (albumTitle && browseId) {
                    results.push({
                        id: `yt-album-${browseId}`,
                        title: albumTitle,
                        artist: { name: artistName },
                        coverUrl: highResCover,
                        duration: 1800,
                        isAlbum: true,
                        browseId: browseId,
                        href: `/album/yt-album-${browseId}`
                    });
                }
            }
            if (results.length > 0) {
                ytMusicFeedCache.set(cacheKey, { data: results, expires: Date.now() + 15 * 60 * 1000 });
            }
            return results;
        }
        catch (err) {
            console.warn('[YTMusic] fetchYoutubeMusicExploreAlbums failed:', err.message);
            return [];
        }
    }
    /**
     * Extracts real-time 40 top artists from YouTube Music Charts (FEmusic_charts)
     */
    static async fetchYoutubeMusicChartsTopArtists() {
        const cacheKey = 'ytm_charts_artists';
        const cached = ytMusicFeedCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return cached.data;
        }
        try {
            const data = await ExternalMetadataService.browseYoutubeMusic('FEmusic_charts');
            const sections = data?.contents?.singleColumnBrowseResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents || [];
            const artistSection = sections.find((s) => {
                const title = s.musicCarouselShelfRenderer?.header?.musicCarouselShelfBasicHeaderRenderer?.title?.runs?.[0]?.text?.toLowerCase() || '';
                return title.includes('top artists') || title.includes('artists');
            });
            const items = artistSection?.musicCarouselShelfRenderer?.contents || [];
            const results = [];
            for (const item of items) {
                const r = item.musicResponsiveListItemRenderer;
                if (!r)
                    continue;
                const flex = r.flexColumns || [];
                const artistName = flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text?.trim();
                const browseId = r.navigationEndpoint?.browseEndpoint?.browseId || flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.navigationEndpoint?.browseEndpoint?.browseId;
                const subRuns = flex[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.map((x) => x.text).join('') || '';
                const thumbs = r.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                const highResAvatar = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { kind: 'artist_avatar' })
                    || `https://ui-avatars.com/api/?name=${encodeURIComponent(artistName || 'Artist')}&background=random&color=fff&size=512`;
                if (artistName) {
                    results.push({
                        id: `yt-artist-${browseId || encodeURIComponent(artistName)}`,
                        title: artistName,
                        artist: { name: subRuns || 'Top Artist' },
                        coverUrl: highResAvatar,
                        imageUrl: highResAvatar,
                        isArtist: true,
                        browseId: browseId,
                        href: `/artist/${encodeURIComponent(artistName)}`
                    });
                }
            }
            if (results.length > 0) {
                ytMusicFeedCache.set(cacheKey, { data: results, expires: Date.now() + 15 * 60 * 1000 });
            }
            return results;
        }
        catch (err) {
            console.warn('[YTMusic] fetchYoutubeMusicChartsTopArtists failed:', err.message);
            return [];
        }
    }
    /**
     * Searches official music videos on YouTube Music Innertube and returns 1280x720 thumbnails.
     */
    static async searchYoutubeMusicVideosInnertube(query) {
        try {
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            const ymd = new Date().toISOString().slice(0, 10).replace(/-/g, '');
            const res = await axios.post('https://music.youtube.com/youtubei/v1/search', {
                context: {
                    client: {
                        clientName: 'WEB_REMIX',
                        clientVersion: `1.${ymd}.01.00`,
                        hl: 'en',
                        gl: 'IN'
                    }
                },
                query,
                params: 'EgWKAQIQAWoKEAMQBBAKEAkQBQ%3D%3D'
            }, {
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                    'Origin': 'https://music.youtube.com',
                    'Referer': 'https://music.youtube.com/',
                    'Content-Type': 'application/json'
                },
                timeout: 7000
            });
            const contents = res.data?.contents?.tabbedSearchResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents?.[0]?.musicShelfRenderer?.contents || [];
            const results = [];
            for (const item of contents) {
                const m = item.musicResponsiveListItemRenderer;
                if (!m)
                    continue;
                const flexCols = m.flexColumns || [];
                const title = flexCols[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text;
                const videoId = m.playlistItemData?.videoId || flexCols[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.navigationEndpoint?.watchEndpoint?.videoId;
                if (!title || !videoId)
                    continue;
                const secondColRuns = flexCols[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
                let artist = secondColRuns[0]?.text || 'Unknown Artist';
                if (artist.toLowerCase() === 'video' && secondColRuns[2]?.text) {
                    artist = secondColRuns[2].text;
                }
                const rawUploader = artist;
                if ((0, innertube_artwork_1.isDistributorOrLabel)(artist) || artist === 'Unknown Artist') {
                    const extracted = (0, innertube_artwork_1.extractArtistsFromVideoTitle)(title);
                    if (extracted)
                        artist = extracted;
                }
                let year;
                for (const run of secondColRuns) {
                    const text = (run?.text || '').trim();
                    const ym = text.match(/\b(19\d{2}|20\d{2})\b/);
                    if (ym) {
                        year = ym[1];
                        break;
                    }
                }
                if (!year) {
                    const ym = title.match(/\b(19\d{2}|20\d{2})\b/);
                    if (ym)
                        year = ym[1];
                }
                let durationSeconds = 210;
                for (let i = secondColRuns.length - 1; i >= 0; i--) {
                    const text = secondColRuns[i]?.text || '';
                    if (text.includes(':')) {
                        const parts = text.split(':').map((x) => parseInt(x, 10));
                        if (parts.length === 2 && !isNaN(parts[0]) && !isNaN(parts[1])) {
                            durationSeconds = parts[0] * 60 + parts[1];
                        }
                        break;
                    }
                }
                const thumbs = m.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                const highResThumb = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { videoId, kind: 'video' })
                    || `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`;
                results.push({
                    id: videoId,
                    videoId,
                    title: title.trim(),
                    artist: artist.trim(),
                    uploader: rawUploader.trim(),
                    duration: durationSeconds,
                    thumbnail: highResThumb,
                    isYtMusic: true,
                    isVideo: true,
                    year
                });
            }
            return results;
        }
        catch (err) {
            console.warn(`[YTMusic] Video search failed for "${query}":`, err.message);
            return [];
        }
    }
    /**
     * Resolves an artist's HD portrait avatar (1200x1200) and wide hero banner (1920x1080/2880x1200)
     * plus bio and top songs directly from YouTube Music Innertube.
     */
    static async fetchYoutubeMusicArtistProfile(nameOrBrowseId) {
        const clean = (nameOrBrowseId || '').trim();
        if (!clean)
            return null;
        try {
            let browseId = clean.startsWith('UC') ? clean : '';
            let cardAvatar = '';
            let resolvedName = clean;
            if (!browseId) {
                const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
                const ymd = new Date().toISOString().slice(0, 10).replace(/-/g, '');
                const searchRes = await axios.post('https://music.youtube.com/youtubei/v1/search', {
                    context: {
                        client: {
                            clientName: 'WEB_REMIX',
                            clientVersion: `1.${ymd}.01.00`,
                            hl: 'en',
                            gl: 'IN'
                        }
                    },
                    query: clean,
                    params: 'EgWKAQIgAWoKEAUQAxAEEAkQEQ%3D%3D'
                }, {
                    headers: {
                        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                        'Origin': 'https://music.youtube.com',
                        'Referer': 'https://music.youtube.com/',
                        'Content-Type': 'application/json'
                    },
                    timeout: 7000
                });
                const sections = searchRes.data?.contents?.tabbedSearchResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents || [];
                for (const sec of sections) {
                    const items = sec?.musicShelfRenderer?.contents || [];
                    for (const it of items) {
                        const r = it?.musicResponsiveListItemRenderer;
                        const bId = r?.navigationEndpoint?.browseEndpoint?.browseId;
                        if (bId && bId.startsWith('UC')) {
                            browseId = bId;
                            resolvedName = r?.flexColumns?.[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text?.trim() || clean;
                            const thumbs = r?.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                            const raw = thumbs[thumbs.length - 1]?.url || '';
                            cardAvatar = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(raw, { kind: 'artist_avatar' });
                            break;
                        }
                    }
                    if (browseId)
                        break;
                }
            }
            if (!browseId)
                return null;
            const data = await ExternalMetadataService.browseYoutubeMusic(browseId);
            const header = data?.header?.musicImmersiveHeaderRenderer
                || data?.header?.musicVisualHeaderRenderer
                || data?.header?.musicHeaderRenderer
                || {};
            const headerName = header?.title?.runs?.[0]?.text?.trim();
            if (headerName)
                resolvedName = headerName;
            const bannerThumbs = header?.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails
                || header?.thumbnail?.croppedSquareThumbnailRenderer?.thumbnail?.thumbnails
                || [];
            const rawBanner = bannerThumbs[bannerThumbs.length - 1]?.url || '';
            const fgThumbs = header?.foregroundThumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
            const rawFg = fgThumbs[fgThumbs.length - 1]?.url || '';
            const coverUrl = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawBanner || rawFg || cardAvatar, { kind: 'artist_banner' });
            const imageUrl = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawFg || cardAvatar || rawBanner, { kind: 'artist_avatar' });
            const bio = header?.description?.runs?.[0]?.text?.trim();
            const tabSections = data?.contents?.singleColumnBrowseResultsRenderer?.tabs?.[0]?.tabRenderer?.content?.sectionListRenderer?.contents || [];
            const topSongs = [];
            for (const sec of tabSections) {
                const items = sec?.musicShelfRenderer?.contents || [];
                for (const it of items) {
                    const m = it?.musicResponsiveListItemRenderer;
                    if (!m)
                        continue;
                    const flex = m.flexColumns || [];
                    const title = flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text?.trim();
                    const videoId = m.playlistItemData?.videoId || flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.navigationEndpoint?.watchEndpoint?.videoId;
                    if (!title || !videoId)
                        continue;
                    const subRuns = flex[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
                    const thumbs = m.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
                    const rawThumb = thumbs[thumbs.length - 1]?.url || '';
                    topSongs.push({
                        id: videoId,
                        videoId,
                        title,
                        artist: subRuns[0]?.text?.trim() || resolvedName,
                        thumbnail: (0, innertube_artwork_1.upgradeInnerTubeArtwork)(rawThumb, { videoId, kind: 'song' })
                    });
                }
            }
            return {
                name: resolvedName,
                browseId,
                imageUrl: imageUrl || coverUrl,
                coverUrl: coverUrl || imageUrl,
                bio,
                topSongs
            };
        }
        catch (err) {
            console.warn(`[YTMusic] fetchYoutubeMusicArtistProfile failed for "${clean}":`, err.message);
            return null;
        }
    }
    /**
     * Extracts real-time featured tracks / quick picks from YouTube Music database
     */
    static async fetchYoutubeMusicHomeFeatured() {
        const cacheKey = 'ytm_home_featured';
        const cached = ytMusicFeedCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return cached.data;
        }
        try {
            // Query YouTube Music database for pure top hits and trending
            const ytmHits = await ExternalMetadataService.searchYoutubeMusicInnertube('Top Hits');
            const trending = await ExternalMetadataService.fetchYoutubeMusicExploreTrending();
            const results = [];
            const seen = new Set();
            // Interleave hits and trending
            const combined = [...ytmHits, ...trending];
            for (const item of combined) {
                const videoId = item.videoId || item.id?.replace(/^yt-/, '');
                const title = item.title;
                if (!videoId || !title || seen.has(videoId))
                    continue;
                seen.add(videoId);
                const artistName = item.artist?.name || item.artist || 'Featured Artist';
                const thumb = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(item.thumbnail || item.coverUrl, { videoId, kind: 'song' });
                results.push({
                    id: `yt-${videoId}`,
                    title: title.trim(),
                    coverUrl: thumb,
                    audioUrl: item.audioUrl || `https://www.youtube.com/watch?v=${videoId}`,
                    duration: item.duration || 210,
                    artist: { id: '', name: typeof artistName === 'string' ? artistName.trim() : 'Featured Artist' },
                    album: { id: `yt-album-${videoId}`, title: title.trim(), coverUrl: thumb },
                    isVirtual: true,
                    isYoutube: true,
                    youtubeId: videoId
                });
                if (results.length >= 20)
                    break;
            }
            if (results.length > 0) {
                ytMusicFeedCache.set(cacheKey, { data: results, expires: Date.now() + 15 * 60 * 1000 });
            }
            return results;
        }
        catch (err) {
            console.warn('[YTMusic] fetchYoutubeMusicHomeFeatured failed:', err.message);
            return [];
        }
    }
    /**
     * Browses full album metadata and tracklist from YouTube Music (music.youtube.com)
     */
    static async browseYoutubeMusicAlbum(browseId) {
        try {
            const cleanBrowseId = browseId.replace(/^yt-album-/, '');
            const data = await ExternalMetadataService.browseYoutubeMusic(cleanBrowseId);
            if (!data)
                return null;
            const mf = data.microformat?.microformatDataRenderer;
            const albumTitle = mf?.title || 'Unknown Album';
            const desc = mf?.description || '';
            const rawCover = mf?.thumbnail?.thumbnails?.slice(-1)[0]?.url || '';
            const coverUrl = rawCover ? rawCover.replace(/=w\d+-h\d+/, '=w1000-h1000') : '';
            let artistName = 'Various Artists';
            if (desc.includes(' • ')) {
                artistName = desc.split(' • ').slice(1).join(' • ').trim();
            }
            else if (desc) {
                artistName = desc;
            }
            const shelf = data.contents?.twoColumnBrowseResultsRenderer?.secondaryContents?.sectionListRenderer?.contents?.[0]?.musicShelfRenderer;
            const items = shelf?.contents || [];
            const tracks = items.map((item, idx) => {
                const r = item.musicResponsiveListItemRenderer;
                const flex = r?.flexColumns || [];
                const songTitle = flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.text?.trim() || `Track ${idx + 1}`;
                const songArtist = flex[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.map((x) => x.text).join('')?.trim() || artistName;
                const videoId = r?.playlistItemData?.videoId || flex[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]?.navigationEndpoint?.watchEndpoint?.videoId;
                const durationStr = r?.fixedColumns?.[0]?.musicResponsiveListItemFixedColumnRenderer?.text?.runs?.[0]?.text || '3:00';
                const parts = durationStr.split(':').map(Number);
                const duration = parts.length === 2 ? (parts[0] * 60 + parts[1]) : (parts.length === 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : 180);
                const trackNumber = parseInt(r?.index?.runs?.[0]?.text || `${idx + 1}`, 10) || (idx + 1);
                return {
                    id: `yt-${videoId}`,
                    title: songTitle,
                    duration,
                    trackNumber,
                    coverUrl,
                    audioUrl: `https://www.youtube.com/watch?v=${videoId}`,
                    artistId: `yt-artist-${encodeURIComponent(songArtist)}`,
                    artist: {
                        id: `yt-artist-${encodeURIComponent(songArtist)}`,
                        name: songArtist,
                        imageUrl: coverUrl
                    },
                    album: {
                        id: `yt-album-${cleanBrowseId}`,
                        title: albumTitle,
                        coverUrl
                    },
                    genre: 'Music',
                    isVirtual: true,
                    isYoutube: true,
                    youtubeId: videoId,
                    streams: 0,
                    like_count: 0
                };
            });
            return {
                id: `yt-album-${cleanBrowseId}`,
                title: albumTitle,
                coverUrl,
                releaseDate: new Date(),
                createdAt: new Date(),
                genre: 'Music',
                artist: {
                    id: `yt-artist-${encodeURIComponent(artistName)}`,
                    name: artistName,
                    imageUrl: coverUrl
                },
                tracks
            };
        }
        catch (err) {
            console.warn(`[YTMusic] browseYoutubeMusicAlbum failed for "${browseId}":`, err.message);
            return null;
        }
    }
    /**
     * Normalizes a raw YouTube Music search result into a virtual Zenify Track
     */
    static parseYoutubeVideoToTrack(v) {
        let rawTitle = (v.title || '').trim();
        let artistName = v.artist || v.uploader || v.channel || 'Unknown Artist';
        let cleanTitle = rawTitle;
        if (v.isYtMusic) {
            // Already clean official YouTube Music metadata!
            cleanTitle = rawTitle;
            artistName = v.artist || artistName;
        }
        else {
            if (rawTitle.includes(' - ')) {
                const parts = rawTitle.split(' - ');
                if (parts.length >= 2) {
                    artistName = parts[0].trim();
                    cleanTitle = parts.slice(1).join(' - ').trim();
                }
            }
            else if (rawTitle.includes(' | ')) {
                const parts = rawTitle.split(' | ');
                if (parts.length >= 2) {
                    cleanTitle = parts[0].trim();
                    artistName = parts[1].trim();
                }
            }
            // Clean common YouTube title noise
            cleanTitle = cleanTitle
                .replace(/\(Official Music Video\)/gi, '')
                .replace(/\[Official Music Video\]/gi, '')
                .replace(/\(Official Video\)/gi, '')
                .replace(/\[Official Video\]/gi, '')
                .replace(/\(Official Audio\)/gi, '')
                .replace(/\[Official Audio\]/gi, '')
                .replace(/\(Lyric Video\)/gi, '')
                .replace(/\[Lyric Video\]/gi, '')
                .replace(/\(Official\)/gi, '')
                .replace(/\[Official\]/gi, '')
                .replace(/\(Audio\)/gi, '')
                .replace(/\[Audio\]/gi, '')
                .replace(/\(Video\)/gi, '')
                .replace(/\[Video\]/gi, '')
                .replace(/\(4K\)/gi, '')
                .replace(/\[4K\]/gi, '')
                .replace(/\(HD\)/gi, '')
                .replace(/\[HD\]/gi, '')
                .replace(/\s+/g, ' ')
                .trim();
            artistName = artistName
                .replace(/\s*-\s*Topic$/i, '')
                .replace(/VEVO$/i, '')
                .trim();
        }
        const videoId = v.id || v.videoId;
        const duration = Number(v.duration) || Number(v.lengthSeconds) || 180;
        const coverArt = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(v.thumbnail, {
            videoId,
            kind: v.isVideo ? 'video' : 'song'
        });
        const albumName = v.album || 'Single';
        return {
            id: `yt-${videoId}`,
            title: cleanTitle || rawTitle,
            artist: {
                id: `yt-artist-${videoId}`,
                name: artistName || 'Unknown Artist',
                imageUrl: null
            },
            artistName: artistName || 'Unknown Artist',
            album: {
                id: `yt-album-${videoId}`,
                title: albumName,
                coverUrl: coverArt
            },
            duration,
            coverUrl: coverArt,
            audioUrl: `https://www.youtube.com/watch?v=${videoId}`,
            type: 'track',
            isVirtual: true,
            isYoutube: true,
            youtubeId: videoId,
            streams: 0,
            like_count: 0
        };
    }
    /**
     * Fallback 2: Queries FreightPass (Y2Mate clone) JSON endpoint.
     */
    static async searchYoutubeViaFreightPass(query) {
        const userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
        try {
            console.log(`[SmartAudio] [FreightPass] Searching for: "${query}"`);
            const res1 = await axios_1.default.post('https://freightpass.ca/convert/', new URLSearchParams({ q: query }).toString(), {
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded',
                    'User-Agent': userAgent
                },
                timeout: 8000
            });
            const finalUrl = res1.request.res.responseUrl || 'https://freightpass.ca/convert/';
            const res2 = await axios_1.default.post(finalUrl, {}, {
                headers: {
                    'Accept': 'application/json',
                    'User-Agent': userAgent
                },
                timeout: 8000
            });
            if (Array.isArray(res2.data)) {
                const results = res2.data.map((item) => {
                    let durationSeconds = 180;
                    if (item.duration && typeof item.duration === 'string' && item.duration.includes(':')) {
                        const parts = item.duration.split(':').map((x) => parseInt(x, 10));
                        if (parts.every((x) => !isNaN(x))) {
                            if (parts.length === 2) {
                                durationSeconds = parts[0] * 60 + parts[1];
                            }
                            else if (parts.length === 3) {
                                durationSeconds = parts[0] * 3600 + parts[1] * 60 + parts[2];
                            }
                        }
                    }
                    const uploader = item.artist || 'Unknown';
                    return {
                        id: item.id,
                        title: item.title,
                        duration: durationSeconds,
                        uploader: uploader,
                        channel: uploader
                    };
                });
                console.log(`[FreightPass] Successfully retrieved ${results.length} candidates.`);
                return results;
            }
        }
        catch (e) {
            console.error('[FreightPass] Search fallback failed:', e.message);
        }
        return [];
    }
    /**
     * Fallback 3: Queries HexaDesigns (Mp3Juice clone) JSON endpoint.
     */
    static async searchYoutubeViaHexaDesigns(query) {
        const userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
        try {
            console.log(`[SmartAudio] [HexaDesigns] Searching for: "${query}"`);
            const res = await axios_1.default.get(`https://hexadesigns.fr/grab/json.php?q=${encodeURIComponent(query)}`, {
                headers: {
                    'User-Agent': userAgent
                },
                timeout: 8000
            });
            if (res.data && Array.isArray(res.data.items)) {
                const results = res.data.items.map((item) => {
                    let durationSeconds = 180;
                    if (item.duration && typeof item.duration === 'string' && item.duration.includes(':')) {
                        const parts = item.duration.split(':').map((x) => parseInt(x, 10));
                        if (parts.every((x) => !isNaN(x))) {
                            if (parts.length === 2) {
                                durationSeconds = parts[0] * 60 + parts[1];
                            }
                            else if (parts.length === 3) {
                                durationSeconds = parts[0] * 3600 + parts[1] * 60 + parts[2];
                            }
                        }
                    }
                    const uploaderParts = [item.artist, item.views, item.duration].filter((x) => typeof x === 'string' && x.length > 0 && !/^\d+(:\d+)+$/.test(x.trim()));
                    const uploader = uploaderParts.join(' ') || 'Unknown';
                    return {
                        id: item.id,
                        title: item.title,
                        duration: durationSeconds,
                        uploader: uploader,
                        channel: uploader
                    };
                });
                console.log(`[HexaDesigns] Successfully retrieved ${results.length} candidates.`);
                return results;
            }
        }
        catch (e) {
            console.error('[HexaDesigns] Search fallback failed:', e.message);
        }
        return [];
    }
    // ========================================================
    // LYRICS FETCHER — multi-source with song structure formatting
    // ========================================================
    static async fetchLyrics(title, artist, durationSeconds) {
        console.log(`[Lyrics] Fetching lyrics for: "${title}" by ${artist}`);
        // Try the enhanced service first (which includes cache, Musixmatch, etc.)
        const enhanced = await lyrics_enhancement_service_1.LyricsEnhancementService.getLyricsWithCache(title, artist, durationSeconds);
        if (enhanced && enhanced.lyrics) {
            return this.formatLyricsStructure(enhanced.lyrics);
        }
        // Clean the title for better search results
        const cleanTitle = title
            .replace(/\s*\(.*?\)\s*/g, '') // remove parenthetical info
            .replace(/\s*\[.*?\]\s*/g, '') // remove bracket info
            .replace(/\s*-\s*.*$/, '') // remove "- Remaster" etc.
            .trim();
        const artistList = artist.split(',').map(s => s.trim());
        const primaryArtist = artistList[0]
            .replace(/\s*feat\.?\s*.*/i, '')
            .replace(/\s*ft\.?\s*.*/i, '')
            .trim();
        const fullCollective = artistList.join(', '); // Standardized ARJN, KDS, FIFTY4, RONN
        let rawLyrics = null;
        // Source 1: lyrics.ovh (Free, no API key)
        if (!rawLyrics) {
            try {
                // Try primary artist first as lyrics.ovh is strict
                const res = await axios_1.default.get(`https://api.lyrics.ovh/v1/${encodeURIComponent(primaryArtist)}/${encodeURIComponent(cleanTitle)}`, { timeout: 8000 });
                if (res.data?.lyrics) {
                    rawLyrics = res.data.lyrics.trim();
                    console.log(`[Lyrics] Found via lyrics.ovh (${rawLyrics.length} chars)`);
                }
            }
            catch (err) {
                console.log('[Lyrics] lyrics.ovh miss, trying next source...');
            }
        }
        // Source 3: lrclib.net (Free, has synced lyrics)
        if (!rawLyrics) {
            try {
                // Try primary first
                const res = await axios_1.default.get(`https://lrclib.net/api/get?artist_name=${encodeURIComponent(primaryArtist)}&track_name=${encodeURIComponent(cleanTitle)}`, { timeout: 8000 });
                if (res.data?.plainLyrics) {
                    rawLyrics = res.data.plainLyrics.trim();
                    console.log(`[Lyrics] Found via lrclib.net (${rawLyrics.length} chars)`);
                }
                else if (res.data?.syncedLyrics) {
                    // Strip timestamp tags
                    rawLyrics = res.data.syncedLyrics.replace(/\[\d{2}:\d{2}\.\d{2,3}\]\s*/g, '').trim();
                    console.log(`[Lyrics] Found synced lyrics via lrclib.net (${rawLyrics.length} chars)`);
                }
            }
            catch (err) {
                console.log('[Lyrics] lrclib.net miss, trying next source...');
            }
        }
        // Source 4: Search lrclib by query (broad search with collective)
        if (!rawLyrics) {
            try {
                // Use full collective for searching
                const res = await axios_1.default.get(`https://lrclib.net/api/search?q=${encodeURIComponent(`${fullCollective} ${cleanTitle}`)}`, { timeout: 8000 });
                if (res.data && res.data.length > 0) {
                    const best = res.data[0];
                    rawLyrics = (best.plainLyrics || best.syncedLyrics?.replace(/\[\d{2}:\d{2}\.\d{2,3}\]\s*/g, '') || '').trim();
                }
            }
            catch (err) {
                console.log('[Lyrics] lrclib.net search failed');
            }
        }
        if (!rawLyrics) {
            console.log(`[Lyrics] No lyrics found for "${title}" by ${artist}`);
            return null;
        }
        // Format the lyrics into proper song structure
        return this.formatLyricsStructure(rawLyrics);
    }
    // ========================================================
    // LYRICS FORMATTER — Detect and label song sections
    // ========================================================
    static formatLyricsStructure(raw) {
        // If lyrics already have section labels like [Verse], [Chorus], return as-is
        if (/\[(Verse|Chorus|Bridge|Hook|Intro|Outro|Pre-Chorus|Refrain)/i.test(raw)) {
            return raw;
        }
        const lines = raw.split('\n');
        const sections = [];
        let currentSection = [];
        // Split into sections based on empty lines
        for (const line of lines) {
            if (line.trim() === '') {
                if (currentSection.length > 0) {
                    sections.push([...currentSection]);
                    currentSection = [];
                }
            }
            else {
                currentSection.push(line);
            }
        }
        if (currentSection.length > 0) {
            sections.push(currentSection);
        }
        if (sections.length === 0)
            return raw;
        // Detect repeated sections (likely choruses)
        const sectionFingerprints = sections.map(s => s.slice(0, 2).join('|').toLowerCase().replace(/[^a-z0-9]/g, ''));
        // Find the most repeated fingerprint = Chorus
        const fpCounts = {};
        for (const fp of sectionFingerprints) {
            if (fp.length > 5) { // Ignore very short sections
                fpCounts[fp] = (fpCounts[fp] || 0) + 1;
            }
        }
        let chorusFingerprint = '';
        let maxCount = 0;
        for (const [fp, count] of Object.entries(fpCounts)) {
            if (count > maxCount) {
                maxCount = count;
                chorusFingerprint = fp;
            }
        }
        // Now label sections
        let verseCount = 1;
        let chorusCount = 0;
        const labeled = [];
        for (let i = 0; i < sections.length; i++) {
            const fp = sectionFingerprints[i];
            const sectionText = sections[i].join('\n');
            const sectionLen = sections[i].length;
            // Determine section type
            let label;
            if (chorusFingerprint && fp === chorusFingerprint && maxCount > 1) {
                chorusCount++;
                label = '🎵 Chorus';
            }
            else if (i === 0 && sectionLen <= 3) {
                label = '🎤 Intro';
            }
            else if (i === sections.length - 1 && sectionLen <= 3) {
                label = '🔚 Outro';
            }
            else if (sectionLen <= 2 && i > 0 && i < sections.length - 1) {
                // Short section before a detected chorus = likely Pre-Chorus
                const nextFp = sectionFingerprints[i + 1];
                if (chorusFingerprint && nextFp === chorusFingerprint) {
                    label = '🎶 Pre-Chorus';
                }
                else {
                    label = `📝 Bridge`;
                }
            }
            else {
                label = `🎙️ Verse ${verseCount}`;
                verseCount++;
            }
            labeled.push(`[${label}]`);
            labeled.push(sectionText);
            labeled.push(''); // empty line between sections
        }
        return labeled.join('\n').trim();
    }
}
exports.ExternalMetadataService = ExternalMetadataService;
