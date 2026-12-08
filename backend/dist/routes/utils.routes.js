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
exports.youtubeStreamCache = void 0;
exports.utilsRoutes = utilsRoutes;
const axios_1 = __importDefault(require("axios"));
const https_1 = __importDefault(require("https"));
const http_1 = __importDefault(require("http"));
const cloudinary_js_1 = __importDefault(require("../utils/cloudinary.js"));
const cache_js_1 = require("../utils/cache.js");
// Module-level caches & concurrency management for YouTube streaming
let cachedYtBin = null;
exports.youtubeStreamCache = new Map();
/**
 * Async Semaphore to limit simultaneous yt-dlp child processes.
 * Prevents YouTube from rate-limiting/429 banning the server IP and protects CPU under concurrent user bursts.
 */
class AsyncSemaphore {
    permits;
    queue = [];
    constructor(permits) {
        this.permits = permits;
    }
    async acquire() {
        if (this.permits > 0) {
            this.permits--;
            let released = false;
            return () => {
                if (released)
                    return;
                released = true;
                this.release();
            };
        }
        return new Promise((resolve) => {
            this.queue.push(() => {
                let released = false;
                resolve(() => {
                    if (released)
                        return;
                    released = true;
                    this.release();
                });
            });
        });
    }
    release() {
        this.permits++;
        if (this.queue.length > 0 && this.permits > 0) {
            this.permits--;
            const next = this.queue.shift();
            if (next)
                next();
        }
    }
}
// Persistent connection pooling agents for ultra-fast audio streaming (up to 2,048 simultaneous sockets)
const httpsStreamingAgent = new https_1.default.Agent({
    keepAlive: true,
    keepAliveMsecs: 60000,
    maxSockets: 2048,
    maxFreeSockets: 256,
    timeout: 30000,
});
const httpStreamingAgent = new http_1.default.Agent({
    keepAlive: true,
    keepAliveMsecs: 60000,
    maxSockets: 2048,
    maxFreeSockets: 256,
    timeout: 30000,
});
// Circuit breaker to immediately route to Infinity Gates if host IP is rate-limited by YouTube
let localYtBlockCooldownUntil = 0;
// Concurrency semaphore: allows up to 10 parallel extractions for 1000+ simultaneous users
const ytdlpSemaphore = new AsyncSemaphore(10);
// In-flight single-flight map: collapses simultaneous user requests for the same track into a single extraction
const inFlightStreamResolutions = new Map();
/**
 * Resolves the available yt-dlp binary path and caches the result
 */
function getYtBin() {
    if (cachedYtBin)
        return cachedYtBin;
    const path = require('path');
    const fs = require('fs');
    const { execSync } = require('child_process');
    const localCandidates = [
        path.resolve(process.cwd(), 'yt-dlp.exe'),
        path.resolve(process.cwd(), 'backend', 'yt-dlp.exe'),
        path.resolve(__dirname, '..', '..', 'yt-dlp.exe'),
        path.resolve(__dirname, '..', '..', 'backend', 'yt-dlp.exe'),
        // Local Windows development binary candidates
    ];
    const candidates = [
        ...localCandidates.filter((p) => fs.existsSync(p)),
        'yt-dlp',
        'python -m yt_dlp',
        'python3 -m yt_dlp',
        '/usr/local/bin/yt-dlp',
        '/usr/bin/yt-dlp'
    ];
    for (const candidate of candidates) {
        try {
            execSync(`${candidate} --version`, { stdio: 'ignore', timeout: 3000 });
            cachedYtBin = candidate;
            return candidate;
        }
        catch { }
    }
    cachedYtBin = localCandidates.find((p) => fs.existsSync(p)) || 'yt-dlp';
    return cachedYtBin;
}
/**
 * Retrieves proxy arguments from environment or rotating proxies.txt file
 */
function getProxyArgs() {
    if (process.env.YOUTUBE_PROXY) {
        return ['--proxy', process.env.YOUTUBE_PROXY];
    }
    if (process.env.PROXY_URL) {
        return ['--proxy', process.env.PROXY_URL];
    }
    const path = require('path');
    const fs = require('fs');
    const proxyFilePaths = [
        path.resolve(process.cwd(), 'proxies.txt'),
        path.resolve(process.cwd(), 'backend', 'proxies.txt'),
    ];
    for (const pFile of proxyFilePaths) {
        if (fs.existsSync(pFile)) {
            const lines = fs.readFileSync(pFile, 'utf-8')
                .split('\n')
                .map((l) => l.trim())
                .filter((l) => l && !l.startsWith('#'));
            if (lines.length > 0) {
                const randomProxy = lines[Math.floor(Math.random() * lines.length)];
                return ['--proxy', randomProxy];
            }
        }
    }
    return [];
}
/**
 * Retrieves cookies arguments from temp directory or project root if present
 */
function getCookieArgs() {
    const path = require('path');
    const os = require('os');
    const fs = require('fs');
    const possibleCookiePaths = [
        path.join(os.tmpdir(), 'yt-cookies.txt'),
        path.resolve(process.cwd(), 'cookies.txt'),
        path.resolve(process.cwd(), 'backend', 'cookies.txt'),
        path.resolve(process.cwd(), 'yt-cookies.txt'),
        path.resolve(process.cwd(), 'backend', 'yt-cookies.txt'),
    ];
    for (const cPath of possibleCookiePaths) {
        if (fs.existsSync(cPath)) {
            return ['--cookies', cPath];
        }
    }
    return [];
}
/**
 * Resolves direct media URL using yt-dlp -g with client variations,
 * immediately falling back to distributed Infinity Gates (RapidAPI, Piped, Invidious, Cobalt)
 * when local IP is throttled or challenged by YouTube bot protection.
 */
async function resolveDirectStreamUrl(url, server, queryHint, artistHint, titleHint) {
    const videoIdMatch = url.match(/(?:v=|youtu\.be\/|embed\/|\/v\/)([a-zA-Z0-9_-]{11})/);
    let videoId = videoIdMatch ? videoIdMatch[1] : null;
    const ytBin = getYtBin();
    const cookiesArgs = getCookieArgs();
    const proxyArgs = getProxyArgs();
    // 0. Clean 320kbps CDN Resolver (Pristine Akamai CDN full song - Priority 1 per AGENTS.md Rule 1)
    let effectiveHint = queryHint;
    if (!effectiveHint && url && !url.includes('youtube.com/watch') && !url.includes('youtu.be/')) {
        const rawClean = url.replace(/^ytsearch[0-9]*:/, '').trim();
        if (rawClean.length > 2)
            effectiveHint = rawClean;
    }
    if (effectiveHint || (titleHint && artistHint)) {
        try {
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
            const cdnResult = await CleanCdnAudioService.resolveAudio({
                title: titleHint || (queryHint ? queryHint.split(' - ').slice(1).join(' - ').trim() : effectiveHint),
                primaryArtist: artistHint || (queryHint && queryHint.includes(' - ') ? queryHint.split(' - ')[0].trim() : undefined)
            });
            if (cdnResult?.url) {
                server.log.info(`[stream-youtube] Direct media URL resolved via Clean CDN (320kbps): ${cdnResult.url.slice(0, 80)}...`);
                return cdnResult.url;
            }
        }
        catch (cdnErr) {
            server.log.warn(`[stream-youtube] Clean CDN resolution skipped in Step 0: ${cdnErr.message}`);
        }
    }
    // 1. Direct extraction via yt-dlp -g (bypassed if local IP is under active circuit breaker cooldown)
    // If url is a search query and artistHint is given, verify video candidate first to prevent title collisions
    let verifiedUrlToExtract = url;
    if (!videoId && (url.startsWith('ytsearch') || !url.startsWith('http'))) {
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
            const cleanQuery = url.replace(/^ytsearch[0-9]*:/, '').trim();
            const searchCandidates = await ExternalMetadataService.searchYoutubeDirect(cleanQuery).catch(() => []);
            if (searchCandidates && searchCandidates.length > 0) {
                if (artistHint) {
                    const matched = searchCandidates.find((c) => CleanCdnAudioService.isArtistMatch(artistHint, `${c.uploader || c.channel || ''} ${c.title || ''}`).match);
                    if (matched?.id) {
                        videoId = matched.id;
                        verifiedUrlToExtract = `https://www.youtube.com/watch?v=${matched.id}`;
                        server.log.info(`[stream-youtube] Verified candidate videoId: ${videoId} for artist "${artistHint}"`);
                    }
                    else {
                        server.log.warn(`[stream-youtube] No YouTube candidate matched requested artist "${artistHint}". Skipping blind -g.`);
                        verifiedUrlToExtract = '';
                    }
                }
                else if (searchCandidates[0].id) {
                    videoId = searchCandidates[0].id;
                    verifiedUrlToExtract = `https://www.youtube.com/watch?v=${videoId}`;
                }
            }
        }
        catch { }
    }
    const isLocalBlocked = Date.now() < localYtBlockCooldownUntil;
    if (ytBin && !isLocalBlocked && verifiedUrlToExtract) {
        // Prioritize fastest unblocked clients first with tight timeouts before falling back to Infinity Gates
        const gClients = ['ios', 'android'];
        let botBlockCount = 0;
        for (const client of gClients) {
            try {
                const { safeExecFile } = await Promise.resolve().then(() => __importStar(require('../utils/security.js')));
                const [binExecutable, ...binPrefix] = ytBin.split(' ');
                const gArgs = [
                    ...binPrefix,
                    '--js-runtimes', 'node',
                    ...cookiesArgs,
                    ...proxyArgs,
                    '-g',
                    '--force-ipv4',
                    '--no-warnings',
                    '--no-check-certificates',
                    ...(client ? ['--extractor-args', `youtube:player_client=${client}`] : []),
                    '-f', 'ba/18/b/best',
                    '--no-playlist',
                    '--socket-timeout', '5',
                    verifiedUrlToExtract
                ];
                const { stdout } = await safeExecFile(binExecutable, gArgs, { timeout: 5500 });
                const urls = stdout.split(/\r?\n/).map(l => l.trim()).filter(l => l.startsWith('http'));
                const directMediaUrl = urls.find(u => u.includes('mime=audio') || u.includes('audio')) || urls[0];
                if (directMediaUrl && directMediaUrl.startsWith('http')) {
                    server.log.info(`[stream-youtube] Direct media URL resolved via -g (${client || 'default-node'}): ${directMediaUrl.slice(0, 80)}...`);
                    return directMediaUrl;
                }
            }
            catch (gErr) {
                server.log.warn(`[stream-youtube] Direct URL lookup -g (${client || 'default-node'}) failed: ${gErr.message}`);
                if (gErr.message?.includes('Sign in to confirm') || gErr.message?.includes('bot') || gErr.message?.includes('429')) {
                    botBlockCount++;
                    // Engage circuit breaker immediately if bot/429 challenge hits so subsequent tracks route via Infinity Gates in <1s
                    localYtBlockCooldownUntil = Date.now() + 120 * 1000;
                    break;
                }
            }
        }
        if (botBlockCount === gClients.length) {
            server.log.warn(`[stream-youtube] YouTube IP block/bot challenge detected. Engaging 120-second circuit breaker.`);
            localYtBlockCooldownUntil = Date.now() + 120 * 1000;
        }
    }
    else if (isLocalBlocked) {
        server.log.info(`[stream-youtube] Host IP in active circuit breaker cooldown. Routing directly to Infinity Gates network.`);
    }
    // 2. Infinity Gates fallback: If local yt-dlp was blocked or 429'd
    server.log.warn('[stream-youtube] Engaging Infinity Gates distributed resolver pool (RapidAPI MP3, Piped, Invidious, Cobalt)...');
    // Gate 0: Clean CDN Direct 320kbps Stream (JioSaavn full fidelity)
    if (queryHint) {
        try {
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
            const cdnResult = await CleanCdnAudioService.resolveAudio(queryHint);
            if (cdnResult?.url) {
                server.log.info(`[stream-youtube] Infinity Gate 0 (Clean CDN 320kbps) resolved: ${cdnResult.url.slice(0, 80)}...`);
                return cdnResult.url;
            }
        }
        catch (cdnErr) {
            server.log.warn(`[stream-youtube] Clean CDN resolution attempt: ${cdnErr.message}`);
        }
    }
    // Gate 1: RapidAPI Spotify / Music Downloader (Priority 3 per AGENTS.md)
    try {
        const { SystemSettingsService } = await Promise.resolve().then(() => __importStar(require('../services/system-settings.service.js')));
        const rapidApiKey = await SystemSettingsService.getRapidApiKey();
        if (rapidApiKey) {
            const targetQuery = queryHint || (url.startsWith('ytsearch') ? url.replace(/^ytsearch[0-9]*:/, '').trim() : url);
            // 1a. Try Spotify81 full track downloader
            const s81Res = await axios_1.default.get('https://spotify81.p.rapidapi.com/download_track', {
                params: { q: targetQuery, onlyLinks: 'true' },
                headers: { 'x-rapidapi-key': rapidApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                timeout: 8000
            }).catch(() => null);
            if (s81Res?.data?.url && !s81Res.data.url.includes('audio-ssl') && !s81Res.data.url.includes('mzstatic')) {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                const rapArtist = s81Res.data?.artists || s81Res.data?.artist || '';
                if (artistHint && rapArtist && !CleanCdnAudioService.isArtistMatch(artistHint, rapArtist).match) {
                    server.log.warn(`[stream-youtube] RapidAPI Spotify81 artist mismatch: requested "${artistHint}", got "${rapArtist}". Rejecting.`);
                }
                else {
                    server.log.info(`[stream-youtube] Infinity Gate 1 (RapidAPI Spotify81) successfully resolved full audio stream!`);
                    return s81Res.data.url;
                }
            }
            // 1b. Fallback to YT MP3 downloader (only for verified videoId / watch URL)
            const ytTargetUrl = videoId ? `https://www.youtube.com/watch?v=${videoId}` : (url.includes('youtube.com/watch') || url.includes('youtu.be/') ? url : null);
            const mp3Res = ytTargetUrl ? await axios_1.default.get('https://yt-search-and-download-mp3.p.rapidapi.com/mp3', {
                params: { url: ytTargetUrl },
                headers: { 'x-rapidapi-key': rapidApiKey, 'x-rapidapi-host': 'yt-search-and-download-mp3.p.rapidapi.com' },
                timeout: 5000
            }).catch(() => null) : null;
            if (mp3Res?.data?.success && mp3Res?.data?.download) {
                server.log.info(`[stream-youtube] Infinity Gate 1 (RapidAPI MP3) successfully resolved full audio stream!`);
                return mp3Res.data.download;
            }
        }
    }
    catch (rapErr) {
        server.log.warn(`[stream-youtube] RapidAPI MP3 Gateway error: ${rapErr.message}`);
    }
    // Resolve videoId if missing (e.g. url is a search query) so Infinity Gates can engage
    if (!videoId && (url.startsWith('ytsearch') || !url.startsWith('http'))) {
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
            const cleanQuery = url.replace(/^ytsearch[0-9]*:/, '').trim();
            const candidates = await ExternalMetadataService.searchYoutubeDirect(cleanQuery).catch(() => []);
            if (candidates && candidates.length > 0) {
                if (artistHint) {
                    const matched = candidates.find((c) => CleanCdnAudioService.isArtistMatch(artistHint, `${c.uploader || c.channel || ''} ${c.title || ''}`).match);
                    if (matched?.id) {
                        videoId = matched.id;
                        server.log.info(`[stream-youtube] Fast-resolved verified videoId: ${videoId} for artist "${artistHint}"`);
                    }
                }
                else if (candidates[0].id) {
                    videoId = candidates[0].id;
                    server.log.info(`[stream-youtube] Fast-resolved videoId: ${videoId} for query: "${cleanQuery}"`);
                }
            }
        }
        catch { }
    }
    // Gate 2 & 3: Distributed Piped + Invidious + Cobalt in simultaneous parallel race (<3.5s)
    if (videoId) {
        const pipedEndpoints = [
            `https://pipedapi.kavin.rocks/streams/${videoId}`,
            `https://piped-api.lunar.icu/streams/${videoId}`,
            `https://api.piped.projectsegfau.lt/streams/${videoId}`,
            `https://pipedapi.drgns.space/streams/${videoId}`,
            `https://pipedapi.leptons.xyz/streams/${videoId}`
        ];
        const fetchPiped = async (endpoint) => {
            const res = await axios_1.default.get(endpoint, { timeout: 3500 });
            const audioStreams = res.data?.audioStreams;
            if (Array.isArray(audioStreams) && audioStreams.length > 0) {
                const best = audioStreams.find((s) => s.mimeType?.includes('audio/mp4') || s.mimeType?.includes('audio/m4a')) || audioStreams[0];
                if (best?.url)
                    return best.url;
            }
            throw new Error(`No stream at ${endpoint}`);
        };
        const invidiousEndpoints = [
            `https://inv.nadeko.net/api/v1/videos/${videoId}`,
            `https://invidious.nerdvpn.de/api/v1/videos/${videoId}`,
            `https://inv.tux.pizza/api/v1/videos/${videoId}`,
            `https://invidious.no-valat.net/api/v1/videos/${videoId}`,
            `https://invidious.projectsegfau.lt/api/v1/videos/${videoId}`,
            `https://yt.artemislena.eu/api/v1/videos/${videoId}`
        ];
        const fetchInvidious = async (endpoint) => {
            const res = await axios_1.default.get(endpoint, { timeout: 3500 });
            const formats = res.data?.adaptiveFormats;
            if (Array.isArray(formats) && formats.length > 0) {
                const audio = formats.find((f) => f.type?.includes('audio/mp4') || f.type?.includes('audio/webm'));
                if (audio?.url)
                    return audio.url;
            }
            throw new Error(`No audio format at ${endpoint}`);
        };
        try {
            const directUrl = await Promise.any([
                ...pipedEndpoints.map(fetchPiped),
                ...invidiousEndpoints.map(fetchInvidious),
            ]);
            if (directUrl) {
                server.log.info(`[stream-youtube] Infinity Gates (Piped/Invidious parallel race) resolved stream!`);
                return directUrl;
            }
        }
        catch { }
    }
    // Gate 4: Cobalt Engine in parallel race
    if (videoId) {
        const cobaltEndpoints = [
            'https://api.cobalt.tools',
            'https://co.wuk.sh/api/json'
        ];
        const fetchCobalt = async (endpoint) => {
            const cobRes = await axios_1.default.post(endpoint, {
                url: `https://www.youtube.com/watch?v=${videoId}`,
                downloadMode: 'audio'
            }, {
                headers: { 'Accept': 'application/json', 'Content-Type': 'application/json' },
                timeout: 4000
            });
            if (cobRes.data?.url)
                return cobRes.data.url;
            throw new Error(`No URL at ${endpoint}`);
        };
        try {
            const directUrl = await Promise.any(cobaltEndpoints.map(fetchCobalt));
            if (directUrl) {
                server.log.info(`[stream-youtube] Infinity Gate 4 (Cobalt) resolved stream!`);
                return directUrl;
            }
        }
        catch { }
    }
    // Gate 5: Resilient Apify Spotify MP3 Full Audio Resolver
    try {
        const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
        const searchTarget = queryHint || (url.includes('spotify.com') ? url : (videoId ? `https://www.youtube.com/watch?v=${videoId}` : url));
        server.log.info(`[stream-youtube] Engaging Infinity Gate 5 (Apify Spotify) for: "${searchTarget}"`);
        const apifyUrl = await ExternalMetadataService.fetchAudioViaApifySpotify(searchTarget);
        if (apifyUrl) {
            server.log.info(`[stream-youtube] Infinity Gate 5 (Apify Spotify) successfully resolved full audio stream!`);
            return apifyUrl;
        }
    }
    catch (apifyErr) {
        server.log.warn(`[stream-youtube] Apify Spotify resolver error: ${apifyErr.message}`);
    }
    return null;
}
const security_1 = require("../utils/security");
/** Fetch a URL server-side and return { statusCode, contentType, body } */
function serverFetch(rawUrl, asBuffer = false) {
    return new Promise((resolve, reject) => {
        if (!(0, security_1.isSafePublicUrl)(rawUrl)) {
            return reject(new Error('Access to private or local network addresses is prohibited'));
        }
        let targetUrl;
        try {
            targetUrl = new URL(rawUrl);
        }
        catch {
            return reject(new Error('Invalid URL'));
        }
        const client = targetUrl.protocol === 'https:' ? https_1.default : http_1.default;
        const options = {
            hostname: targetUrl.hostname,
            port: targetUrl.port || (targetUrl.protocol === 'https:' ? 443 : 80),
            path: targetUrl.pathname + targetUrl.search,
            method: 'GET',
            headers: {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
                'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8',
                'Accept-Language': 'en-US,en;q=0.9',
                'Referer': targetUrl.origin + '/',
            },
            timeout: 12000,
        };
        const req = client.request(options, (res) => {
            // Follow redirects (up to 5)
            if ([301, 302, 307, 308].includes(res.statusCode) && res.headers.location) {
                const loc = res.headers.location;
                const nextUrl = loc.startsWith('http') ? loc : targetUrl.origin + loc;
                serverFetch(nextUrl, asBuffer).then(resolve).catch(reject);
                res.resume(); // drain
                return;
            }
            const chunks = [];
            res.on('data', (c) => chunks.push(c));
            res.on('end', () => resolve({
                statusCode: res.statusCode ?? 200,
                contentType: res.headers['content-type'] ?? '',
                body: Buffer.concat(chunks),
                finalUrl: rawUrl,
            }));
            res.on('error', reject);
        });
        req.on('timeout', () => { req.destroy(); reject(new Error('Timeout')); });
        req.on('error', reject);
        req.end();
    });
}
/** Extract the best image URL from an HTML string */
function extractImageFromHtml(html, baseUrl) {
    // Priority order: og:image → twitter:image → first large <img>
    const ogMatch = html.match(/<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i) ||
        html.match(/<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:image["']/i);
    if (ogMatch?.[1])
        return ogMatch[1];
    const twMatch = html.match(/<meta[^>]+name=["']twitter:image["'][^>]+content=["']([^"']+)["']/i) ||
        html.match(/<meta[^>]+content=["']([^"']+)["'][^>]+name=["']twitter:image["']/i);
    if (twMatch?.[1])
        return twMatch[1];
    // Generic schema.org image
    const schemaMatch = html.match(/<meta[^>]+itemprop=["']image["'][^>]+content=["']([^"']+)["']/i) ||
        html.match(/<meta[^>]+content=["']([^"']+)["'][^>]+itemprop=["']image["']/i);
    if (schemaMatch?.[1])
        return schemaMatch[1];
    // Fallback: first <img src> that looks like a real image, or Google Image Search specific classes
    const imgMatch = html.match(/<img[^>]+src=["']([^"']+\.(?:jpg|jpeg|png|webp|gif)[^"']*)["']/i) ||
        html.match(/<img[^>]+src=["'](https:\/\/[^"']+)["'][^>]*class=["'][^"']*rg_i[^"']*["']/i) ||
        html.match(/<img[^>]*class=["'][^"']*rg_i[^"']*["'][^>]+src=["'](https:\/\/[^"']+)["']/i);
    if (imgMatch?.[1] || imgMatch?.[2]) {
        const src = imgMatch[1] || imgMatch[2];
        if (src.startsWith('http'))
            return src;
        try {
            return new URL(src, baseUrl).toString();
        }
        catch {
            return null;
        }
    }
    return null;
}
/** Try to pull the real image URL out of common sources */
function resolveImageUrl(rawUrl) {
    try {
        const u = new URL(rawUrl);
        // Spotify: Convert thumbnails to high-res (640x640)
        // Patterns: ab67616d00001e02 (300) -> ab67616d0000b273 (640)
        if (u.hostname.includes('scdn.co') && u.pathname.includes('ab67616d')) {
            return rawUrl
                .replace('00001e02', '0000b273') // 300 -> 640
                .replace('00004851', '0000b273'); // 64 -> 640
        }
        // YouTube: Convert thumbnails to maxresdefault
        if (u.hostname.includes('ytimg.com')) {
            if (u.pathname.includes('default.jpg') || u.pathname.includes('hqdefault.jpg') || u.pathname.includes('mqdefault.jpg') || u.pathname.includes('sddefault.jpg')) {
                return rawUrl.replace(/\/(?:default|hqdefault|mqdefault|sddefault)\.jpg/, '/maxresdefault.jpg');
            }
        }
        // Apple Music: {w}x{h} -> 2000x2000bb
        if (u.hostname.includes('mzstatic.com')) {
            return rawUrl.replace(/\/\d+x\d+bb\.jpg$/, '/2000x2000bb.jpg');
        }
        // Bing Images: mediaurl param contains the real image
        if (u.hostname.includes('bing.com') && u.searchParams.has('mediaurl')) {
            return decodeURIComponent(u.searchParams.get('mediaurl'));
        }
        // Google Images (imgurl param)
        if (u.hostname.includes('google.com') && u.searchParams.has('imgurl')) {
            return decodeURIComponent(u.searchParams.get('imgurl'));
        }
        // Google Redirects (Right click > Copy link address on Google Images usually gives this)
        if (u.hostname.includes('google.com') && u.pathname.includes('/url') && u.searchParams.has('url')) {
            return decodeURIComponent(u.searchParams.get('url'));
        }
        // Pinterest — try to upsample pin image URL
        if (u.hostname.includes('pinimg.com')) {
            // Convert thumbnail sizes to originals
            return rawUrl.replace(/\/\d+x\//, '/originals/');
        }
    }
    catch { /* fall through */ }
    return rawUrl;
}
const paletteAICache = new Map();
// ── Route ──────────────────────────────────────────────────────────────────
async function utilsRoutes(server) {
    /**
     * POST /api/utils/upload-image
     *
     * Generic endpoint to upload an image and return the Cloudinary URL.
     */
    server.post('/upload-image', {
        preHandler: [server.authenticate]
    }, async (request, reply) => {
        const parts = request.parts();
        let uploadedUrl = "";
        try {
            for await (const p of parts) {
                const part = p;
                if (part.file && part.fieldname === 'image') {
                    const uploadPromise = new Promise((resolve, reject) => {
                        const uploadStream = cloudinary_js_1.default.uploader.upload_stream({
                            resource_type: 'image',
                            folder: 'zenify/uploads',
                        }, (error, result) => {
                            if (error)
                                reject(error);
                            else
                                resolve(result);
                        });
                        part.file.on('error', (err) => reject(err));
                        part.file.pipe(uploadStream);
                    });
                    const result = await uploadPromise;
                    uploadedUrl = result.secure_url;
                }
            }
            if (!uploadedUrl)
                return reply.status(400).send({ error: 'No image provided' });
            return reply.send({ url: uploadedUrl });
        }
        catch (err) {
            server.log.error(`[upload-image] ${err?.message}`);
            return reply.status(500).send({ error: 'Failed to upload image' });
        }
    });
    /**
     * GET /api/utils/extract-palette?url=<encoded-image-url>
     *
     * Fetches the image server-side, extracts the 4 most dominant colors using node-vibrant.
     * Returns an array of HEX colors.
     */
    server.get('/extract-palette', async (request, reply) => {
        const { url } = request.query;
        if (!url)
            return reply.status(400).send({ error: 'Missing url parameter' });
        if (!(0, security_1.isSafePublicUrl)(url))
            return reply.status(400).send({ error: 'Invalid or restricted URL' });
        try {
            const { PaletteService } = await Promise.resolve().then(() => __importStar(require('../services/palette.service.js')));
            const colors = await PaletteService.extractColors(url);
            if (!colors) {
                return reply.status(422).send({ error: 'Color extraction failed' });
            }
            const rgbToHex = (r, g, b) => '#' + [r, g, b].map(x => x.toString(16).padStart(2, '0')).join('').toUpperCase();
            const hexPalette = colors.map((c) => rgbToHex(c.r, c.g, c.b));
            return reply.send({ palette: hexPalette });
        }
        catch (err) {
            server.log.error(`[extract-palette] ${err?.message}`);
            return reply.status(500).send({ error: 'Internal error during palette extraction' });
        }
    });
    /**
     * POST /api/utils/backfill-palettes
     *
     * Admin only. Backfills palettes for all existing tracks/albums missing them.
     */
    server.post('/backfill-palettes', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, async (request, reply) => {
        try {
            const { PaletteService } = await Promise.resolve().then(() => __importStar(require('../services/palette.service.js')));
            const result = await PaletteService.backfillAll(100);
            return reply.send({ message: 'Backfill completed successfully', result });
        }
        catch (err) {
            server.log.error(`[backfill-palettes] ${err?.message}`);
            return reply.status(500).send({ error: 'Failed to run backfill' });
        }
    });
    /**
     * GET /api/utils/resolve-image?url=<encoded-url>
     *
     * Resolve a complex page URL (Bing, Google, Wiki) to a DIRECT image URL.
     * Returns JSON { url: string }
     */
    server.get('/resolve-image', async (request, reply) => {
        const { url } = request.query;
        if (!url)
            return reply.status(400).send({ error: 'Missing url parameter' });
        if (!(0, security_1.isSafePublicUrl)(url))
            return reply.status(400).send({ error: 'Invalid or restricted URL' });
        try {
            const resolved = resolveImageUrl(url);
            // Try fetching to see if it's HTML and extract
            const result = await serverFetch(resolved);
            if (result.contentType.includes('text/html')) {
                const extracted = extractImageFromHtml(result.body.toString('utf-8'), resolved);
                if (extracted)
                    return { url: extracted };
            }
            // If it's already an image or we can't extract, return the resolved wrapper
            return { url: resolved };
        }
        catch (err) {
            return { url }; // Fallback to original
        }
    });
    /**
     * GET /api/utils/proxy-image?url=<encoded-url>
     *
     * Smart image proxy:
     *   1. Checks for known URL patterns (Bing, Google Images) and extracts real image URL
     *   2. If the fetched content is HTML, parses og:image / twitter:image from the page
     *   3. Streams the final image back with permissive CORS headers
     */
    server.get('/proxy-image', async (request, reply) => {
        const { url: queryUrl } = request.query;
        if (!queryUrl)
            return reply.status(400).send({ error: 'Missing url parameter' });
        if (!(0, security_1.isSafePublicUrl)(queryUrl))
            return reply.status(400).send({ error: 'Invalid or restricted URL' });
        let url = queryUrl;
        try {
            // Smart extraction for media links (Apple Music, YouTube, Spotify)
            const isMediaUrl = url.includes('youtube.com') || url.includes('youtu.be') || url.includes('music.youtube.com') || url.includes('music.apple.com') || url.includes('spotify.com') || url.includes('instagram.com');
            if (isMediaUrl) {
                try {
                    const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
                    const isYoutube = url.includes('youtube.com') || url.includes('youtu.be') || url.includes('music.youtube.com');
                    let gotCover = false;
                    if (!isYoutube) {
                        // Eagerly try fetchFromUrl first to use iTunes/Spotify official APIs
                        const meta = await ExternalMetadataService.fetchFromUrl(url);
                        if (meta && meta.cover) {
                            url = meta.cover;
                            gotCover = true;
                        }
                    }
                    if (!gotCover) {
                        const infoRes = await ExternalMetadataService.execYtDlp('--dump-json --no-playlist --no-warnings', url);
                        const info = JSON.parse(infoRes);
                        if (info.thumbnail) {
                            url = info.thumbnail;
                        }
                        else if (info.thumbnails && info.thumbnails.length > 0) {
                            url = info.thumbnails[info.thumbnails.length - 1].url;
                        }
                    }
                }
                catch (e) {
                    server.log.warn(`[ProxyImage] Failed to resolve media thumbnail for ${url}: ${e.message}`);
                }
            }
            // Step 1: resolve common "wrapper" URLs to real image URLs
            const resolvedUrl = resolveImageUrl(url);
            // Step 2: fetch the resolved URL with 600x600bb fallback retry
            let result;
            try {
                result = await serverFetch(resolvedUrl);
            }
            catch (fetchErr) {
                if (resolvedUrl.includes('600x600bb')) {
                    const fallbackUrl = resolvedUrl.replace('600x600bb', '100x100bb');
                    server.log.warn(`[ProxyImage] 600x600bb fetch failed (${fetchErr.message}), falling back to 100x100bb: ${fallbackUrl}`);
                    try {
                        result = await serverFetch(fallbackUrl);
                    }
                    catch (fbErr) {
                        return reply.redirect('/logo.png');
                    }
                }
                else {
                    return reply.redirect('/logo.png');
                }
            }
            // Step 3: if it came back as HTML, extract the best image URL from the page
            let imageUrl = resolvedUrl;
            if (result.contentType.includes('text/html')) {
                const html = result.body.toString('utf-8');
                const extracted = extractImageFromHtml(html, resolvedUrl);
                if (!extracted) {
                    return reply.redirect('/logo.png');
                }
                imageUrl = extracted;
                // Fetch the actual image now
                try {
                    const imgResult = await serverFetch(imageUrl);
                    if (!imgResult.contentType.startsWith('image/')) {
                        return reply.redirect('/logo.png');
                    }
                    reply.raw.writeHead(200, {
                        'Content-Type': imgResult.contentType,
                        'Access-Control-Allow-Origin': '*',
                        'Cache-Control': 'public, max-age=31536000, immutable',
                        'Content-Length': String(imgResult.body.length),
                    });
                    reply.raw.end(imgResult.body);
                    return;
                }
                catch {
                    return reply.redirect('/logo.png');
                }
            }
            // Step 4: direct image — check content type
            let isImage = result.contentType.startsWith('image/') || result.contentType.includes('octet-stream');
            // Fallback: check URL extension or common image domains if content-type is weird
            if (!isImage) {
                const lowerUrl = resolvedUrl.toLowerCase();
                if (lowerUrl.match(/\.(jpg|jpeg|png|webp|gif|avif)(\?.*)?$/) || lowerUrl.includes('ytimg.com')) {
                    isImage = true;
                    // Force a valid content type
                    result.contentType = lowerUrl.includes('.webp') ? 'image/webp' : 'image/jpeg';
                }
            }
            if (!isImage) {
                return reply.redirect('/logo.png');
            }
            reply.raw.writeHead(200, {
                'Content-Type': result.contentType.includes('octet-stream') ? 'image/jpeg' : result.contentType,
                'Access-Control-Allow-Origin': '*',
                'Cache-Control': 'public, max-age=31536000, immutable',
                'Content-Length': String(result.body.length),
            });
            reply.raw.end(result.body);
        }
        catch (err) {
            server.log.warn(`Image proxy error for ${queryUrl}: ${err?.message}. Falling back to /logo.png`);
            return reply.redirect('/logo.png');
        }
    });
    /**
     * Shared helper to proxy direct HTTPS audio stream URLs with Range request and 206 Partial Content support
     */
    function streamProxyUrl(rawUrl, request, reply, depth = 0) {
        return new Promise((resolve, reject) => {
            if (depth > 5)
                return reject(new Error('Too many redirects'));
            if (!(0, security_1.isSafePublicUrl)(rawUrl))
                return reject(new Error('Access to private or local network addresses is prohibited'));
            // ── DIRECT CDN OFFLOAD (Decentralized Akamai / Cloudflare R2 Streaming) ──
            // If the audio URL is already on a public CORS-enabled CDN with HTTP 206 Range support,
            // NEVER proxy audio bytes through Fastify! Immediately 302 redirect the client browser.
            // This frees 100% of Node.js bandwidth & sockets, offloading delivery directly to the CDN edge.
            const isDirectCdn = rawUrl.includes('saavncdn.com') ||
                rawUrl.includes('r2.dev') ||
                rawUrl.includes('jiosaavn.com') ||
                rawUrl.includes('res.cloudinary.com') ||
                rawUrl.includes('supabase.co');
            if (isDirectCdn) {
                reply.header('Access-Control-Allow-Origin', '*');
                reply.header('Access-Control-Allow-Methods', 'GET, HEAD, OPTIONS');
                reply.header('Access-Control-Allow-Headers', 'Range, Origin, Accept, Content-Type');
                reply.header('Cache-Control', 'public, max-age=86400, immutable');
                reply.redirect(rawUrl, 302);
                return resolve();
            }
            let u;
            try {
                u = new URL(rawUrl);
            }
            catch {
                return reject(new Error('Invalid redirect URL'));
            }
            const rangeHeader = request.headers['range'];
            const client = u.protocol === 'https:' ? https_1.default : http_1.default;
            const isYtCdn = u.hostname.includes('googlevideo.com') || u.hostname.includes('youtube.com');
            const options = {
                hostname: u.hostname,
                port: u.port || (u.protocol === 'https:' ? 443 : 80),
                path: u.pathname + u.search,
                method: 'GET',
                family: 4,
                agent: u.protocol === 'https:' ? httpsStreamingAgent : httpStreamingAgent,
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
                    'Accept': 'audio/*,*/*;q=0.8',
                    'Accept-Encoding': 'identity',
                    ...(isYtCdn ? {
                        'Referer': 'https://www.youtube.com/',
                        'Origin': 'https://www.youtube.com/',
                    } : {}),
                    ...(rangeHeader ? { 'Range': rangeHeader } : {}),
                },
                timeout: 15000,
            };
            const req = client.request(options, (res) => {
                // Clear initial connection timeout once response begins streaming
                req.setTimeout(0);
                if (res.socket)
                    res.socket.setTimeout(0);
                if ([301, 302, 307, 308].includes(res.statusCode) && res.headers.location) {
                    const loc = res.headers.location;
                    const nextUrl = loc.startsWith('http') ? loc : u.origin + loc;
                    if (!(0, security_1.isSafePublicUrl)(nextUrl)) {
                        res.resume();
                        return reject(new Error('Redirected to prohibited private network address'));
                    }
                    res.resume();
                    streamProxyUrl(nextUrl, request, reply, depth + 1).then(resolve).catch(reject);
                    return;
                }
                let statusCode = res.statusCode === 206 ? 206 : 200;
                if (res.statusCode && res.statusCode >= 400) {
                    if (res.statusCode === 403 || res.statusCode === 401) {
                        res.resume(); // consume response data to free up memory
                        return reject(new Error(`Upstream returned ${res.statusCode}`));
                    }
                    statusCode = res.statusCode;
                }
                const responseHeaders = {
                    'Content-Type': res.headers['content-type'] || 'audio/mp4',
                    'Access-Control-Allow-Origin': '*',
                    'Cache-Control': 'public, max-age=31536000, immutable',
                    'Accept-Ranges': 'bytes',
                };
                if (res.headers['content-length'])
                    responseHeaders['Content-Length'] = res.headers['content-length'];
                if (res.headers['content-range'])
                    responseHeaders['Content-Range'] = res.headers['content-range'];
                reply.raw.writeHead(statusCode, responseHeaders);
                res.pipe(reply.raw);
                res.on('end', resolve);
                res.on('error', reject);
            });
            // If the client aborts or skips the track, kill upstream request immediately to free sockets
            request.raw.on('close', () => {
                req.destroy();
            });
            req.on('timeout', () => { req.destroy(); reject(new Error('Timeout')); });
            req.on('error', reject);
            req.end();
        });
    }
    /**
     * GET /api/utils/proxy-audio?url=<encoded-url>
     *
     * Proxy audio streams from external CDNs (like YouTube googlevideo, saavn, etc.)
     * to avoid CORS blockages when downloading/trimming audio in the browser.
     * Supports Range requests for browser seeking and streams to avoid buffering large files.
     */
    const ALLOWED_STREAM_CDNS = [
        'saavncdn.com',
        'aac.saavncdn.com',
        'c.saavncdn.com',
        'preview.saavncdn.com',
        'googlevideo.com',
        'r2.dev',
        'cloudinary.com',
        'scdn.co'
    ];
    const isAllowedCdnHost = (hostname) => {
        const low = hostname.toLowerCase();
        return ALLOWED_STREAM_CDNS.some(allowed => low === allowed || low.endsWith(`.${allowed}`));
    };
    const handleAudioStreamProxy = async (request, reply) => {
        const { url } = request.query;
        if (!url)
            return reply.status(400).send({ error: 'Missing url parameter' });
        if (!(0, security_1.isSafePublicUrl)(url))
            return reply.status(400).send({ error: 'Invalid or restricted URL' });
        let targetUrl;
        try {
            targetUrl = new URL(url);
        }
        catch {
            return reply.status(400).send({ error: 'Invalid URL' });
        }
        if (!isAllowedCdnHost(targetUrl.hostname) && !(0, security_1.isSafePublicUrl)(url)) {
            return reply.status(403).send({ error: 'Host not in allowed CDN list' });
        }
        const rangeHeader = request.headers['range'];
        const makeRequest = (rawUrl, depth = 0) => new Promise((resolve, reject) => {
            if (depth > 5)
                return reject(new Error('Too many redirects'));
            if (!(0, security_1.isSafePublicUrl)(rawUrl))
                return reject(new Error('Access to private or local network addresses is prohibited'));
            let u;
            try {
                u = new URL(rawUrl);
            }
            catch {
                return reject(new Error('Invalid redirect URL'));
            }
            const client = u.protocol === 'https:' ? https_1.default : http_1.default;
            const options = {
                hostname: u.hostname,
                port: u.port || (u.protocol === 'https:' ? 443 : 80),
                path: u.pathname + u.search,
                method: 'GET',
                family: 4,
                headers: {
                    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
                    'Accept': 'audio/*,*/*;q=0.8',
                    'Accept-Encoding': 'identity',
                    ...(rangeHeader ? { 'Range': rangeHeader } : {}),
                },
                timeout: 15000,
            };
            const req = client.request(options, (res) => {
                // Clear initial connection timeout once response begins streaming
                req.setTimeout(0);
                if (res.socket)
                    res.socket.setTimeout(0);
                // Follow redirects
                if ([301, 302, 307, 308].includes(res.statusCode) && res.headers.location) {
                    const loc = res.headers.location;
                    const nextUrl = loc.startsWith('http') ? loc : u.origin + loc;
                    res.resume();
                    makeRequest(nextUrl, depth + 1).then(resolve).catch(reject);
                    return;
                }
                let statusCode = res.statusCode === 206 ? 206 : 200;
                if (res.statusCode && res.statusCode >= 400)
                    statusCode = res.statusCode;
                let contentType = res.headers['content-type'] || 'audio/mpeg';
                if (contentType === 'audio/x-m4p' || contentType === 'audio/m4p') {
                    contentType = 'audio/mp4'; // Rewrite Apple's fake DRM type to standard MP4 container
                }
                const responseHeaders = {
                    'Content-Type': contentType,
                    'Access-Control-Allow-Origin': '*',
                    'Cache-Control': 'public, max-age=31536000, immutable',
                    'Accept-Ranges': 'bytes',
                };
                if (res.headers['content-length'])
                    responseHeaders['Content-Length'] = res.headers['content-length'];
                if (res.headers['content-range'])
                    responseHeaders['Content-Range'] = res.headers['content-range'];
                reply.raw.writeHead(statusCode, responseHeaders);
                res.pipe(reply.raw);
                res.on('end', resolve);
                res.on('error', reject);
            });
            // Immediately destroy upstream connection if client disconnects
            const onClientAbort = () => {
                req.destroy();
                reject(new Error('Client aborted'));
            };
            request.raw.on('close', onClientAbort);
            req.on('close', () => {
                request.raw.off('close', onClientAbort);
            });
            req.on('timeout', () => { req.destroy(); reject(new Error('Timeout')); });
            req.on('error', reject);
            req.end();
        });
        try {
            await makeRequest(url);
        }
        catch (err) {
            const isAborted = err?.message === 'Client aborted' ||
                err?.code === 'ECONNRESET' ||
                err?.code === 'ERR_STREAM_PREMATURE_CLOSE' ||
                err?.message?.includes('aborted');
            if (!isAborted) {
                console.error('[proxy-audio] Upstream audio proxy error:', err?.message || err);
                server.log.error({ err }, 'Audio proxy error');
            }
            if (!reply.raw.headersSent && !isAborted) {
                return reply.status(502).send({ error: 'Could not reach audio source' });
            }
        }
    };
    server.get('/proxy-audio', handleAudioStreamProxy);
    server.get('/stream', handleAudioStreamProxy);
    server.get('/stream-youtube', {
        config: {
            rateLimit: {
                max: 120,
                timeWindow: '1 minute'
            }
        }
    }, async (request, reply) => {
        let { url, title, artist, album, trackId, preview, mode, language, previewUrl } = request.query;
        const isPreviewRequested = preview === 'true' || mode === 'preview';
        // ── SCRAPER PROTECTION & BOT FILTERING ──
        const rawUa = (request.headers['user-agent'] || '').toLowerCase();
        const isBot = /python|scrapy|bytespider|ccbot|curl\/|wget\/|httpclient|java\/|libwww|aiohttp|urllib/i.test(rawUa);
        if (isBot) {
            server.log.warn(`[stream-youtube] Blocked unauthorized media scraper: UA="${rawUa}" IP="${request.ip}"`);
            return reply.status(403).send({ error: 'Audio stream scraping is strictly prohibited.' });
        }
        if (!url && !trackId && !title) {
            return reply.status(400).send({ error: 'URL or search query is required' });
        }
        if (url && (url.startsWith('http://') || url.startsWith('https://')) && !(0, security_1.isSafePublicUrl)(url)) {
            return reply.status(400).send({ error: 'Invalid or restricted URL' });
        }
        if (!url && title) {
            url = artist ? `${artist} - ${title}` : title;
        }
        const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
        const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
        let targetUrl = (url || '').trim();
        // ── IMMEDIATE STREAM CACHE PRE-CHECK (<0.1ms) ──────────
        const initialKeys = [
            trackId ? `track:${trackId}` : null,
            targetUrl || null
        ].filter(Boolean);
        for (const k of initialKeys) {
            const memCached = exports.youtubeStreamCache.get(k);
            if (memCached && memCached.expiresAt > Date.now()) {
                const isCachedPreview = memCached.directUrl.includes('audio-ssl') || memCached.directUrl.includes('mzstatic') || memCached.directUrl.includes('itunes.apple.com');
                if (!isPreviewRequested && isCachedPreview) {
                    exports.youtubeStreamCache.delete(k);
                    continue;
                }
                server.log.info(`[stream-youtube] Ultra-fast immediate stream cache hit for key "${k}"`);
                try {
                    return await streamProxyUrl(memCached.directUrl, request, reply);
                }
                catch (proxyErr) {
                    exports.youtubeStreamCache.delete(k);
                }
            }
        }
        // Parse title/artist candidates and videoId for ultra-fast local DB check
        let candId = trackId ? trackId.replace(/^(itunes-)+/, 'itunes-') : trackId;
        let candTitle = (title || '').trim();
        let candArtist = (artist || '').trim();
        let candAlbum = (album || '').trim();
        const videoIdMatch = targetUrl.match(/(?:v=|youtu\.be\/|embed\/|\/v\/)([a-zA-Z0-9_-]{11})/);
        const currentVideoId = videoIdMatch ? videoIdMatch[1] : null;
        if (!candId && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(targetUrl)) {
            candId = targetUrl;
        }
        if (!candTitle && !targetUrl.startsWith('http://') && !targetUrl.startsWith('https://') && !targetUrl.startsWith('itunes:') && !targetUrl.startsWith('spotify:')) {
            if (targetUrl.includes(' - ')) {
                const parts = targetUrl.split(' - ');
                candArtist = parts[0].trim();
                candTitle = parts.slice(1).join(' - ').trim();
            }
            else {
                candTitle = targetUrl;
            }
        }
        let cleanCandTitle = candTitle ? candTitle.replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').split('|')[0].trim() : '';
        let cleanCandArtist = candArtist ? candArtist.replace(/\(.*?\)/g, '').split(/[,&/|]/)[0].trim() : '';
        // ── 0. FAST CANONICAL JIOSAAVN ID LOOKUP (<100ms) ──────────
        const rawSaavnId = (candId && candId.startsWith('saavn-')) ? candId.replace(/^saavn-/, '') : (targetUrl.startsWith('saavn-') ? targetUrl.replace(/^saavn-/, '') : null);
        if (rawSaavnId && !rawSaavnId.includes(' ')) {
            try {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                const directCdn = await CleanCdnAudioService.resolveById(rawSaavnId);
                if (directCdn?.url) {
                    const reqArtist = candArtist || cleanCandArtist;
                    const artMatch = reqArtist ? CleanCdnAudioService.isArtistMatch(reqArtist, directCdn.artist) : { match: true, score: 1.0 };
                    if (!reqArtist || artMatch.match) {
                        server.log.info(`[stream-youtube] Fast Canonical Saavn ID match (320kbps): "${directCdn.title}" by "${directCdn.artist}"`);
                        const cachePayload = { directUrl: directCdn.url, expiresAt: Date.now() + 6 * 60 * 60 * 1000 };
                        exports.youtubeStreamCache.set(url, cachePayload);
                        if (targetUrl)
                            exports.youtubeStreamCache.set(targetUrl, cachePayload);
                        if (candId)
                            exports.youtubeStreamCache.set(`track:${candId}`, cachePayload);
                        if (directCdn.title)
                            reply.header('x-zenify-track-title', encodeURIComponent(directCdn.title));
                        if (directCdn.artist)
                            reply.header('x-zenify-track-artist', encodeURIComponent(directCdn.artist));
                        if (directCdn.album)
                            reply.header('x-zenify-track-album', encodeURIComponent(directCdn.album));
                        if (directCdn.coverUrl)
                            reply.header('x-zenify-track-cover', encodeURIComponent(directCdn.coverUrl));
                        return await streamProxyUrl(directCdn.url, request, reply);
                    }
                }
            }
            catch (saavnErr) {
                server.log.warn(`[stream-youtube] Fast Saavn ID resolution error: ${saavnErr.message}`);
            }
        }
        // ── 0. ULTRA-FAST LOCAL DB PRE-LOOKUP (<5-10ms) ──────────
        // If the track is already in the database (by id, by youtubeId, or by title/artist), use it directly!
        let localTrack = null;
        try {
            const startDb = Date.now();
            if (candId || cleanCandTitle || currentVideoId) {
                localTrack = await prisma.track.findFirst({
                    where: {
                        deletedAt: null,
                        ...(candId ? { id: candId } : {}),
                        ...(currentVideoId && !candId ? {
                            OR: [
                                { youtubeId: currentVideoId },
                                { audioUrl: { contains: currentVideoId } }
                            ]
                        } : {}),
                        ...(cleanCandTitle && !candId && !currentVideoId ? {
                            title: { equals: cleanCandTitle, mode: 'insensitive' },
                            ...(cleanCandArtist ? {
                                OR: [
                                    { artist: { name: { contains: cleanCandArtist, mode: 'insensitive' } } },
                                    { featuredArtists: { contains: cleanCandArtist, mode: 'insensitive' } }
                                ]
                            } : {})
                        } : {}),
                        audioUrl: { not: '' }
                    },
                    select: { id: true, title: true, audioUrl: true, youtubeId: true, audioResolutionScore: true, duration: true, language: true, artist: { select: { name: true } } }
                });
                if (localTrack) {
                    server.log.info(`[stream-youtube] Ultra-fast Local DB match in ${Date.now() - startDb}ms: "${localTrack.title}" (${localTrack.id})`);
                    if (!candTitle)
                        candTitle = localTrack.title;
                    if (!candArtist && localTrack.artist?.name)
                        candArtist = localTrack.artist.name;
                    if (!candId)
                        candId = localTrack.id;
                    cleanCandTitle = candTitle ? candTitle.replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').split('|')[0].trim() : '';
                    cleanCandArtist = candArtist ? candArtist.replace(/\(.*?\)/g, '').split(/[,&/|]/)[0].trim() : '';
                    // Asynchronously dispatch to Elastic Lyric Worker with 3s grace period so stream starts instantly
                    setTimeout(() => {
                        Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js'))).then(({ ElasticLyricWorker }) => {
                            ElasticLyricWorker.enqueue(localTrack.id, { priority: 100, userInitiated: true }).catch(() => { });
                        }).catch(() => { });
                    }, 3000);
                    // Check track cache by DB id
                    const trackCached = exports.youtubeStreamCache.get(`track:${localTrack.id}`);
                    if (trackCached && trackCached.expiresAt > Date.now()) {
                        const isCachedPreview = trackCached.directUrl.includes('audio-ssl') || trackCached.directUrl.includes('mzstatic') || trackCached.directUrl.includes('itunes.apple.com');
                        if (!isPreviewRequested && isCachedPreview) {
                            exports.youtubeStreamCache.delete(`track:${localTrack.id}`);
                        }
                        else {
                            server.log.info(`[stream-youtube] Stream cache hit for DB track:${localTrack.id}`);
                            try {
                                return await streamProxyUrl(trackCached.directUrl, request, reply);
                            }
                            catch {
                                exports.youtubeStreamCache.delete(`track:${localTrack.id}`);
                            }
                        }
                    }
                    // 1. Local uploaded file (e.g. /uploads/...)
                    if (localTrack.audioUrl && (localTrack.audioUrl.startsWith('/uploads/') || localTrack.audioUrl.startsWith('uploads/'))) {
                        const localFilePath = localTrack.audioUrl.startsWith('/') ? localTrack.audioUrl : `/${localTrack.audioUrl}`;
                        return reply.redirect(localFilePath);
                    }
                    // 2. Direct remote URL (Cloudinary, S3, custom CDN MP3/AAC - NOT preview, NOT unverified R2, and NOT youtube)
                    const dbAudio = (localTrack.audioUrl || '').trim();
                    const is30sPreview = dbAudio.includes('audio-ssl') || dbAudio.includes('mzstatic') || dbAudio.includes('itunes.apple.com') || dbAudio.includes('apple.com');
                    const isUnverifiedR2 = dbAudio.includes('r2.dev') && (!localTrack.audioResolutionScore || localTrack.audioResolutionScore < 50);
                    if (!is30sPreview && !isUnverifiedR2 && dbAudio.length > 5 && (dbAudio.startsWith('http://') || dbAudio.startsWith('https://')) && !dbAudio.includes('youtube.com') && !dbAudio.includes('youtu.be')) {
                        return await streamProxyUrl(dbAudio, request, reply);
                    }
                    // 3. YouTube canonical stream watch URL or known youtubeId (NEVER blocked by 30s preview!)
                    if (localTrack.youtubeId && /^[a-zA-Z0-9_-]{11}$/.test(localTrack.youtubeId)) {
                        targetUrl = `https://www.youtube.com/watch?v=${localTrack.youtubeId}`;
                        server.log.info(`[stream-youtube] Using known youtubeId: ${localTrack.youtubeId} for "${localTrack.title}"`);
                    }
                    else if (dbAudio.includes('youtube.com') || dbAudio.includes('youtu.be')) {
                        targetUrl = dbAudio;
                    }
                }
            }
        }
        catch (dbErr) {
            server.log.warn(`[stream-youtube] Local DB check error: ${dbErr.message}`);
        }
        // If metadata is still missing and we have a videoId, fast-resolve via oEmbed (<300ms)
        if (!cleanCandTitle && currentVideoId) {
            try {
                const oembedRes = await axios_1.default.get(`https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=${currentVideoId}&format=json`, { timeout: 2500 }).catch(() => null);
                if (oembedRes?.data?.title) {
                    const rawTitle = oembedRes.data.title;
                    const uploader = oembedRes.data.author_name || '';
                    if (rawTitle.includes(' - ')) {
                        const parts = rawTitle.split(' - ');
                        candArtist = parts[0].trim();
                        candTitle = parts.slice(1).join(' - ').trim();
                    }
                    else if (rawTitle.includes('|')) {
                        const parts = rawTitle.split('|');
                        candTitle = parts[0].trim();
                        if (parts[1])
                            candArtist = parts[1].trim();
                    }
                    else {
                        candTitle = rawTitle;
                        if (uploader)
                            candArtist = uploader;
                    }
                    cleanCandTitle = candTitle.replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').split('|')[0].trim();
                    cleanCandArtist = candArtist ? candArtist.replace(/\(.*?\)/g, '').split(/[,&/|]/)[0].trim() : '';
                    server.log.info(`[stream-youtube] Resolved canonical metadata via YouTube oEmbed: "${cleanCandArtist} - ${cleanCandTitle}"`);
                }
            }
            catch { }
        }
        // Convert spotify:track:xxxx to open.spotify.com/track/xxxx
        if (targetUrl.startsWith('spotify:track:')) {
            const id = targetUrl.split(':')[2];
            targetUrl = `https://open.spotify.com/track/${id}`;
        }
        // Direct support for itunes:trackId fallback - ALWAYS resolve to full artist - title song query for YouTube
        if (targetUrl.startsWith('itunes:') || targetUrl.startsWith('itunes-')) {
            const cleanId = targetUrl.replace(/^itunes:|^itunes-+/g, '').replace(/^(itunes-)+/, '').trim();
            const numericId = cleanId.replace(/[^0-9]/g, '');
            if (numericId) {
                try {
                    let itunesRes = await axios_1.default.get(`https://itunes.apple.com/lookup?id=${numericId}&entity=song&country=IN`, { timeout: 3500 }).catch(() => null);
                    if (!itunesRes?.data?.results?.length) {
                        itunesRes = await axios_1.default.get(`https://itunes.apple.com/lookup?id=${numericId}&entity=song&country=US`, { timeout: 3500 }).catch(() => null);
                    }
                    const item = itunesRes?.data?.results?.[0];
                    if (item) {
                        targetUrl = `${item.artistName || ''} - ${item.trackName || ''}`.trim();
                        server.log.info(`[stream-youtube] Resolved itunes:${numericId} to full search query: "${targetUrl}"`);
                    }
                }
                catch (err) {
                    server.log.warn(`[stream-youtube] Failed to lookup itunes:${numericId}: ${err.message}`);
                }
            }
        }
        // Direct support for audio-ssl and iTunes CDN streams - strictly upgrade to full song stream!
        if (targetUrl.includes('audio-ssl') || targetUrl.includes('mzstatic') || targetUrl.includes('itunes.apple.com') || targetUrl.includes('apple.com')) {
            if (cleanCandTitle) {
                targetUrl = cleanCandArtist ? `${cleanCandArtist} - ${cleanCandTitle}` : cleanCandTitle;
                server.log.info(`[stream-youtube] Upgrading 30s preview URL to full stream query: "${targetUrl}"`);
            }
            else if (targetUrl.includes(' - ')) {
                // Keep targetUrl as query
            }
        }
        // ── Language Auto-Detection (Heuristics + Low-cost Vercel Gateway LLM) ──
        let resolvedSongLang = language || localTrack?.language;
        if (!resolvedSongLang || resolvedSongLang === 'english') {
            try {
                const { AILyricsService } = await Promise.resolve().then(() => __importStar(require('../services/ai-lyrics.service.js')));
                const langRes = await AILyricsService.detectSongLanguageDetails({
                    title: cleanCandTitle || candTitle || targetUrl,
                    artist: cleanCandArtist || candArtist || '',
                    album: candAlbum || localTrack?.album?.title,
                    skipLLM: true
                });
                if (langRes && langRes.language && !langRes.isEnglish) {
                    resolvedSongLang = langRes.language.toLowerCase();
                    server.log.info(`[stream-youtube] Auto-detected song original release language: ${resolvedSongLang}`);
                }
            }
            catch { }
        }
        // ── 0.5. ULTRA-FAST CLEAN 320KBPS CDN RESOLVER (Protocol-Verified) ──
        if (cleanCandTitle) {
            try {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                const cdnResult = await CleanCdnAudioService.resolveAudio({
                    trackId: candId,
                    title: candTitle || cleanCandTitle,
                    primaryArtist: cleanCandArtist || candArtist || '',
                    album: candAlbum,
                    duration: localTrack?.duration,
                    language: resolvedSongLang
                });
                if (cdnResult?.url) {
                    server.log.info(`[stream-youtube] Protocol-Verified Clean CDN match (320kbps): "${cdnResult.title}" by "${cdnResult.artist}" (Album: "${cdnResult.album || 'Single'}")`);
                    const cachePayload = { directUrl: cdnResult.url, expiresAt: Date.now() + 4 * 60 * 60 * 1000 };
                    exports.youtubeStreamCache.set(url, cachePayload);
                    if (targetUrl)
                        exports.youtubeStreamCache.set(targetUrl, cachePayload);
                    const effectiveTrackId = candId || localTrack?.id;
                    if (effectiveTrackId) {
                        exports.youtubeStreamCache.set(`track:${effectiveTrackId}`, cachePayload);
                        if (!effectiveTrackId.startsWith('saavn-') && !effectiveTrackId.startsWith('itunes-') && cdnResult.coverUrl) {
                            prisma.track.update({
                                where: { id: effectiveTrackId },
                                data: { coverUrl: cdnResult.coverUrl }
                            }).catch(() => { });
                        }
                    }
                    if (cdnResult.title)
                        reply.header('x-zenify-track-title', encodeURIComponent(cdnResult.title));
                    if (cdnResult.artist)
                        reply.header('x-zenify-track-artist', encodeURIComponent(cdnResult.artist));
                    if (cdnResult.album)
                        reply.header('x-zenify-track-album', encodeURIComponent(cdnResult.album));
                    if (cdnResult.coverUrl)
                        reply.header('x-zenify-track-cover', encodeURIComponent(cdnResult.coverUrl));
                    return await streamProxyUrl(cdnResult.url, request, reply);
                }
            }
            catch (cdnErr) {
                server.log.warn(`[stream-youtube] Clean CDN resolution skipped: ${cdnErr.message}`);
            }
        }
        if (!targetUrl.includes('youtube.com') && !targetUrl.includes('youtu.be')) {
            try {
                if (targetUrl.includes('spotify.com')) {
                    const meta = await ExternalMetadataService.fetchFromUrl(targetUrl);
                    if (meta && meta.title) {
                        candArtist = meta.artist || candArtist;
                        candTitle = meta.title;
                    }
                }
                server.log.info(`[stream-youtube] Resolving clean official audio via AudioResolverService: "${candTitle || targetUrl}" - "${candArtist}"`);
                const { AudioResolverService } = await Promise.resolve().then(() => __importStar(require('../services/audio-resolver.service.js')));
                const resolverPromise = AudioResolverService.resolveBestAudioSource({
                    id: candId || localTrack?.id,
                    title: candTitle || cleanCandTitle || targetUrl,
                    primaryArtist: candArtist || cleanCandArtist || (localTrack?.artist?.name || ''),
                    album: candAlbum || localTrack?.album?.title,
                    duration: localTrack?.duration,
                    language: resolvedSongLang
                });
                const timeoutPromise = new Promise((resolve) => setTimeout(() => resolve(null), 9000));
                const resolution = await Promise.race([resolverPromise, timeoutPromise]);
                if (resolution && resolution.watchUrl && resolution.verified) {
                    targetUrl = resolution.watchUrl;
                    server.log.info(`[stream-youtube] Verified audio match [Score: ${resolution.score}]: ${targetUrl}`);
                }
                else {
                    server.log.warn(`[stream-youtube] AudioResolver found no verified watchUrl for: "${targetUrl}" by "${candArtist || cleanCandArtist}". Rejecting unverified audio.`);
                    const searchArtist = candArtist || cleanCandArtist || (localTrack?.artist?.name || '');
                    const searchTitle = candTitle || cleanCandTitle || targetUrl;
                    const searchAlbum = candAlbum || localTrack?.album?.title;
                    let combinedQuery = searchArtist ? `${searchArtist} - ${searchTitle}` : searchTitle;
                    if (searchAlbum && !searchTitle.toLowerCase().includes(searchAlbum.toLowerCase())) {
                        combinedQuery += ` ${searchAlbum}`;
                    }
                    if (!targetUrl.startsWith('http') && !targetUrl.startsWith('ytsearch')) {
                        targetUrl = `ytsearch1:${combinedQuery}`;
                    }
                }
            }
            catch (err) {
                server.log.warn(`[stream-youtube] AudioResolver lookup error for "${targetUrl}": ${err.message}. Falling back to direct query search.`);
                const searchArtist = candArtist || cleanCandArtist || (localTrack?.artist?.name || '');
                const searchTitle = candTitle || cleanCandTitle || targetUrl;
                const searchAlbum = candAlbum || localTrack?.album?.title;
                let combinedQuery = searchArtist ? `${searchArtist} - ${searchTitle}` : searchTitle;
                if (searchAlbum && !searchTitle.toLowerCase().includes(searchAlbum.toLowerCase())) {
                    combinedQuery += ` ${searchAlbum}`;
                }
                if (!targetUrl.startsWith('http') && !targetUrl.startsWith('ytsearch')) {
                    targetUrl = `ytsearch1:${combinedQuery}`;
                }
            }
        }
        url = targetUrl;
        // 1. Check in-memory stream cache
        const memCached = exports.youtubeStreamCache.get(url);
        if (memCached && memCached.expiresAt > Date.now()) {
            const isCachedPreview = memCached.directUrl.includes('audio-ssl') || memCached.directUrl.includes('mzstatic') || memCached.directUrl.includes('itunes.apple.com');
            if (!isPreviewRequested && isCachedPreview) {
                exports.youtubeStreamCache.delete(url);
            }
            else {
                server.log.info(`[stream-youtube] Serving in-memory cached direct URL for: ${url}`);
                try {
                    return await streamProxyUrl(memCached.directUrl, request, reply);
                }
                catch (proxyErr) {
                    server.log.warn(`[stream-youtube] In-memory cached URL failed, clearing: ${proxyErr}`);
                    exports.youtubeStreamCache.delete(url);
                    await (0, cache_js_1.invalidateCache)(`stream:${url}`).catch(() => { });
                }
            }
        }
        // 2. Check Redis stream cache
        const redisCachedUrl = await (0, cache_js_1.getCacheVal)(`stream:${url}`).catch(() => null);
        if (redisCachedUrl && typeof redisCachedUrl === 'string') {
            const isCachedPreview = redisCachedUrl.includes('audio-ssl') || redisCachedUrl.includes('mzstatic') || redisCachedUrl.includes('itunes.apple.com');
            if (!isPreviewRequested && isCachedPreview) {
                await (0, cache_js_1.invalidateCache)(`stream:${url}`).catch(() => { });
            }
            else {
                server.log.info(`[stream-youtube] Serving Redis cached direct URL for: ${url}`);
                exports.youtubeStreamCache.set(url, { directUrl: redisCachedUrl, expiresAt: Date.now() + 4 * 60 * 60 * 1000 });
                try {
                    return await streamProxyUrl(redisCachedUrl, request, reply);
                }
                catch (proxyErr) {
                    server.log.warn(`[stream-youtube] Redis cached URL failed, clearing: ${proxyErr}`);
                    exports.youtubeStreamCache.delete(url);
                    await (0, cache_js_1.invalidateCache)(`stream:${url}`).catch(() => { });
                }
            }
        }
        // 3. In-flight single-flight resolution with concurrency semaphore
        let directMediaUrl = null;
        let resolutionPromise = inFlightStreamResolutions.get(url);
        if (!resolutionPromise) {
            resolutionPromise = (async () => {
                const release = await ytdlpSemaphore.acquire();
                try {
                    const queryHint = cleanCandTitle ? `${cleanCandArtist ? cleanCandArtist + ' - ' : ''}${cleanCandTitle}` : (candTitle || undefined);
                    return await resolveDirectStreamUrl(url, server, queryHint, cleanCandArtist || candArtist, cleanCandTitle || candTitle);
                }
                finally {
                    release();
                }
            })();
            inFlightStreamResolutions.set(url, resolutionPromise);
        }
        else {
            server.log.info(`[stream-youtube] Awaiting in-flight resolution for: ${url}`);
        }
        try {
            directMediaUrl = await resolutionPromise;
        }
        finally {
            inFlightStreamResolutions.delete(url);
        }
        // 4. If directMediaUrl was resolved (via yt-dlp -g or Infinity Gates), stream via HTTP 206 Partial Content
        if (directMediaUrl) {
            const cachePayload = {
                directUrl: directMediaUrl,
                expiresAt: Date.now() + 4 * 60 * 60 * 1000
            };
            exports.youtubeStreamCache.set(url, cachePayload);
            if (targetUrl)
                exports.youtubeStreamCache.set(targetUrl, cachePayload);
            const effectiveTrackId = candId || localTrack?.id;
            if (effectiveTrackId) {
                exports.youtubeStreamCache.set(`track:${effectiveTrackId}`, cachePayload);
                // Persist youtubeId if available
                if (url.includes('v=')) {
                    try {
                        const parsedVideoId = new URL(url).searchParams.get('v');
                        if (parsedVideoId && /^[a-zA-Z0-9_-]{11}$/.test(parsedVideoId)) {
                            prisma.track.update({
                                where: { id: effectiveTrackId },
                                data: { youtubeId: parsedVideoId }
                            }).catch(() => { });
                        }
                    }
                    catch { }
                }
            }
            const isResolvedPreview = directMediaUrl.includes('audio-ssl') || directMediaUrl.includes('mzstatic') || directMediaUrl.includes('itunes.apple.com');
            if (!isResolvedPreview) {
                await (0, cache_js_1.setCacheVal)(`stream:${url}`, directMediaUrl, 14400).catch(() => { });
            }
            try {
                return await streamProxyUrl(directMediaUrl, request, reply);
            }
            catch (pipeErr) {
                server.log.warn(`[stream-youtube] Direct proxy of resolved URL failed: ${pipeErr.message}`);
                exports.youtubeStreamCache.delete(url);
                await (0, cache_js_1.invalidateCache)(`stream:${url}`).catch(() => { });
            }
        }
        // 5. Fallback: Live spawn piping with Rule 3 Container Header Integrity
        // If local IP is under circuit breaker cooldown, skip yt-dlp spawn entirely
        // but still run the CDN fallback chain below (CleanCDN, RapidAPI, Apify, etc.)
        const ytSpawnBlocked = Date.now() < localYtBlockCooldownUntil;
        if (ytSpawnBlocked) {
            server.log.warn(`[stream-youtube] Local IP in active circuit breaker cooldown. Skipping yt-dlp spawn — routing directly to CDN fallback chain.`);
        }
        let spawned = false;
        const spawnErrors = [];
        try {
            const isVerifiedUrl = url.includes('youtube.com/watch') || url.includes('youtu.be/') || /^[a-zA-Z0-9_-]{11}$/.test(url);
            if (!ytSpawnBlocked && isVerifiedUrl) {
                const { spawn } = await Promise.resolve().then(() => __importStar(require('child_process')));
                const ytBin = getYtBin();
                const cookiesArgs = getCookieArgs();
                server.log.info(`[stream-youtube] Direct extraction failed. Falling back to live spawn pipe for: ${url}`);
                const clientStrategies = [
                    ['--force-ipv4', '--extractor-args', 'youtube:player_client=ios'],
                    ['--force-ipv4', '--extractor-args', 'youtube:player_client=mweb'],
                    ['--force-ipv4', '--extractor-args', 'youtube:player_client=web_creator'],
                    ['--force-ipv4', '--extractor-args', 'youtube:player_client=android'],
                    ['--force-ipv4', '--extractor-args', 'youtube:player_client=tv_embedded'],
                ];
                for (const clientArgs of clientStrategies) {
                    const args = [
                        '--js-runtimes', 'node',
                        ...cookiesArgs,
                        ...clientArgs,
                        '--socket-timeout', '6',
                        '--extractor-retries', '1',
                        '--no-check-certificates',
                        '--no-warnings',
                        '--no-playlist',
                        '-f', 'ba/18/b/best',
                        '-o', '-',
                        url,
                    ];
                    const strategyName = clientArgs.join(' ') || 'default';
                    server.log.info(`[stream-youtube] Trying spawn: ${ytBin} ${strategyName}`);
                    const [binExecutable, ...binPrefix] = ytBin.split(' ');
                    const proc = spawn(binExecutable, [...binPrefix, ...args], { stdio: ['ignore', 'pipe', 'pipe'] });
                    const killProcSafely = () => {
                        if (!proc || proc.killed)
                            return;
                        try {
                            if (process.platform === 'win32' && proc.pid) {
                                Promise.resolve().then(() => __importStar(require('child_process'))).then(({ exec }) => {
                                    exec(`taskkill /pid ${proc.pid} /T /F`, { windowsHide: true }, () => { });
                                }).catch(() => {
                                    try {
                                        proc.kill('SIGKILL');
                                    }
                                    catch { }
                                });
                            }
                            else {
                                try {
                                    proc.kill('SIGKILL');
                                }
                                catch { }
                            }
                        }
                        catch {
                            try {
                                proc.kill('SIGKILL');
                            }
                            catch { }
                        }
                    };
                    let strategyStderr = '';
                    proc.stderr.on('data', (data) => {
                        strategyStderr += data.toString();
                    });
                    let firstChunk = null;
                    const startOk = await new Promise((resolve) => {
                        const timeout = setTimeout(() => {
                            if (!firstChunk) {
                                killProcSafely();
                                resolve(false);
                            }
                        }, 8000);
                        proc.stdout.once('data', (chunk) => {
                            firstChunk = chunk;
                            clearTimeout(timeout);
                            resolve(true);
                        });
                        proc.once('error', () => { clearTimeout(timeout); resolve(false); });
                        proc.once('close', () => {
                            clearTimeout(timeout);
                            if (!firstChunk)
                                resolve(false);
                        });
                    });
                    if (startOk && firstChunk) {
                        spawned = true;
                        server.log.info(`[stream-youtube] Stream started successfully using strategy: ${strategyName}`);
                        const buf = firstChunk;
                        const isWebm = buf[0] === 0x1a && buf[1] === 0x45 && buf[2] === 0xdf && buf[3] === 0xa3;
                        const contentType = isWebm ? 'audio/webm' : 'audio/mp4';
                        if (!reply.raw.headersSent) {
                            reply.raw.writeHead(200, {
                                'Content-Type': contentType,
                                'Access-Control-Allow-Origin': '*',
                                'Accept-Ranges': 'bytes',
                                'Cache-Control': 'no-cache',
                            });
                        }
                        reply.raw.write(firstChunk);
                        proc.stdout.pipe(reply.raw);
                        proc.stderr.on('data', (data) => {
                            server.log.warn(`[stream-youtube] strategy [${strategyName}] stderr: ${data.toString().slice(0, 200)}`);
                        });
                        proc.on('close', (code) => {
                            server.log.info(`[stream-youtube] yt-dlp strategy [${strategyName}] done (code ${code})`);
                            if (!reply.raw.writableEnded)
                                reply.raw.end();
                        });
                        proc.on('error', (err) => {
                            server.log.error(`[stream-youtube] proc error: ${err.message}`);
                            if (!reply.raw.writableEnded)
                                reply.raw.end();
                        });
                        request.raw.on('close', () => killProcSafely());
                        break;
                    }
                    else {
                        const cleanStderr = strategyStderr.trim().slice(0, 300);
                        spawnErrors.push(`${strategyName}: ${cleanStderr || 'No stderr output'}`);
                        killProcSafely();
                    }
                }
            }
            // 6. ULTIMATE RESILIENT FALLBACK: CDN chain runs whether yt-dlp spawn was
            //    skipped (circuit breaker) or all strategies failed.
            if (!spawned) {
                try {
                    let searchTitle = cleanCandTitle || candTitle || '';
                    let searchArtist = cleanCandArtist || candArtist || '';
                    if ((!searchTitle || searchTitle.startsWith('http')) && currentVideoId) {
                        try {
                            const oemb = await axios_1.default.get(`https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=${currentVideoId}&format=json`, { timeout: 2000 }).catch(() => null);
                            if (oemb?.data?.title) {
                                searchTitle = oemb.data.title.replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').split('|')[0].trim();
                                if (!searchArtist && oemb.data.author_name)
                                    searchArtist = oemb.data.author_name;
                            }
                        }
                        catch { }
                    }
                    if (!searchTitle || searchTitle.startsWith('http')) {
                        const rawClean = url.replace(/^ytsearch[0-9]*:/, '').replace(/https?:\/\/[^\s]+/g, '').trim();
                        if (rawClean.includes(' - ')) {
                            searchArtist = searchArtist || rawClean.split(' - ')[0].trim();
                            searchTitle = rawClean.split(' - ').slice(1).join(' ').trim();
                        }
                        else {
                            searchTitle = rawClean;
                        }
                    }
                    // 1. Clean CDN Full Song Fallback (320kbps JioSaavn pristine audio)
                    if (searchTitle || searchArtist) {
                        try {
                            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                            const queryToTry = searchArtist ? `${searchArtist} - ${searchTitle}` : searchTitle;
                            const cdnResult = await CleanCdnAudioService.resolveAudio(queryToTry);
                            if (cdnResult?.url) {
                                server.log.info(`[stream-youtube] Ultimate Fallback: Clean CDN 320k resolved for "${queryToTry}": ${cdnResult.url}`);
                                return await streamProxyUrl(cdnResult.url, request, reply);
                            }
                        }
                        catch (cdnErr) {
                            server.log.warn(`[stream-youtube] Clean CDN fallback attempt: ${cdnErr.message}`);
                        }
                    }
                    // 2. Full Song Fallback: Attempt intake to R2 cloud storage for permanent, 100% full song streaming
                    if (searchTitle || searchArtist) {
                        try {
                            server.log.info(`[stream-youtube] Attempting full audio R2 resolution fallback for: "${searchArtist} - ${searchTitle}"`);
                            const fullTrack = await ExternalMetadataService.fetchAudio(searchTitle, searchArtist, undefined, undefined, { preview: false, bypassCache: true });
                            if (fullTrack?.url && !fullTrack.url.includes('/stream-youtube')) {
                                if (!fullTrack.url.includes('audio-ssl') && !fullTrack.url.includes('itunes') && !fullTrack.url.includes('mzstatic')) {
                                    server.log.info(`[stream-youtube] R2 full audio stream resolved: ${fullTrack.url}`);
                                    return await streamProxyUrl(fullTrack.url, request, reply);
                                }
                            }
                        }
                        catch (r2Err) {
                            server.log.warn(`[stream-youtube] R2 fallback error: ${r2Err.message}`);
                        }
                    }
                    // 3. Clean CDN 320kbps Audio (JioSaavn) Full Song Fallback
                    try {
                        const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                        const cdnRes = await CleanCdnAudioService.resolveAudio({
                            title: searchTitle || cleanCandTitle || candTitle,
                            primaryArtist: searchArtist || cleanCandArtist || candArtist,
                            duration: localTrack?.duration,
                            language: resolvedSongLang
                        });
                        if (cdnRes?.url && !cdnRes.url.includes('audio-ssl') && !cdnRes.url.includes('mzstatic') && !cdnRes.url.includes('itunes.apple.com')) {
                            server.log.info(`[stream-youtube] Clean CDN 320kbps full song fallback resolved: ${cdnRes.url}`);
                            return await streamProxyUrl(cdnRes.url, request, reply);
                        }
                    }
                    catch (cdnErr) {
                        server.log.warn(`[stream-youtube] Clean CDN fallback error: ${cdnErr.message}`);
                    }
                    // 4. RapidAPI Spotify / Music Downloader Fallback (via RAPIDAPI_KEY)
                    try {
                        const rapidApiKey = process.env.RAPIDAPI_KEY || (process.env.RAPIDAPI_KEYS ? process.env.RAPIDAPI_KEYS.split(',')[0].trim() : null);
                        if (rapidApiKey) {
                            const queryForRapid = (searchArtist && searchTitle ? `${searchArtist} - ${searchTitle}` : null) || targetUrl || url;
                            server.log.info(`[stream-youtube] Attempting RapidAPI Spotify download fallback for: "${queryForRapid}"`);
                            const rapidRes = await axios_1.default.get('https://spotify81.p.rapidapi.com/download_track', {
                                params: { q: queryForRapid, onlyLinks: 'true' },
                                headers: {
                                    'x-rapidapi-key': rapidApiKey,
                                    'x-rapidapi-host': 'spotify81.p.rapidapi.com'
                                },
                                timeout: 12000
                            }).catch(() => null);
                            if (rapidRes?.data?.url && !rapidRes.data.url.includes('audio-ssl') && !rapidRes.data.url.includes('mzstatic') && !rapidRes.data.url.includes('itunes.apple.com')) {
                                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                                const rapArtist = rapidRes.data?.artists || rapidRes.data?.artist || '';
                                if (searchArtist && rapArtist && !CleanCdnAudioService.isArtistMatch(searchArtist, rapArtist).match) {
                                    server.log.warn(`[stream-youtube] Fallback RapidAPI Spotify artist mismatch: requested "${searchArtist}", got "${rapArtist}". Rejecting.`);
                                }
                                else {
                                    server.log.info(`[stream-youtube] RapidAPI Spotify stream fallback resolved full audio: ${rapidRes.data.url}`);
                                    return await streamProxyUrl(rapidRes.data.url, request, reply);
                                }
                            }
                        }
                    }
                    catch (rapidErr) {
                        server.log.warn(`[stream-youtube] RapidAPI download fallback error: ${rapidErr.message}`);
                    }
                    // 5. Direct Apify Spotify Fallback: When local/datacenter YouTube extraction is blocked or exhausted
                    try {
                        const fallbackTarget = (searchArtist && searchTitle ? `${searchArtist} - ${searchTitle}` : null) || targetUrl || url;
                        server.log.info(`[stream-youtube] Attempting Apify Spotify stream fallback for: "${fallbackTarget}"`);
                        const apifyUrl = await ExternalMetadataService.fetchAudioViaApifySpotify(fallbackTarget);
                        if (apifyUrl && !apifyUrl.includes('audio-ssl') && !apifyUrl.includes('mzstatic') && !apifyUrl.includes('itunes.apple.com')) {
                            server.log.info(`[stream-youtube] Apify Spotify stream fallback resolved full audio: ${apifyUrl}`);
                            return await streamProxyUrl(apifyUrl, request, reply);
                        }
                    }
                    catch (apifyErr) {
                        server.log.warn(`[stream-youtube] Apify stream fallback error: ${apifyErr.message}`);
                    }
                }
                catch (fallbackErr) {
                    server.log.warn(`[stream-youtube] Fallback error: ${fallbackErr.message}`);
                }
                server.log.error({ spawnErrors }, '[stream-youtube] All client strategies and CDN fallbacks failed');
                if (!reply.raw.headersSent) {
                    return reply.status(502).send({
                        error: 'Could not stream audio — all YouTube extraction methods failed.',
                        details: spawnErrors
                    });
                }
            }
        }
        catch (err) {
            server.log.error(`stream-youtube error: ${err.message}`);
            if (!reply.raw.headersSent) {
                return reply.status(500).send({ error: err.message });
            }
        }
    });
    server.get('/search-youtube', async (request, reply) => {
        const { q } = request.query;
        if (!q) {
            return reply.status(400).send({ error: 'Query parameter "q" is required' });
        }
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            const results = await ExternalMetadataService.searchYoutubeMusic(q);
            const tracks = results.map((v) => ExternalMetadataService.parseYoutubeVideoToTrack(v));
            return reply.send(tracks);
        }
        catch (err) {
            server.log.error(`search-youtube error: ${err.message}`);
            return reply.status(500).send({ error: err.message });
        }
    });
    // ── UNIVERSAL GLOBAL CATALOG SEARCH ──
    // Powers GlobalSearchModal and search bar. Guarantees 0 missing songs by federating Local DB, JioSaavn 320k, iTunes multi-country, and YouTube Music.
    server.get('/search-spotify', async (request, reply) => {
        const { q, country, limit, language } = request.query;
        if (!q || !q.trim())
            return reply.status(400).send({ error: 'Query parameter "q" is required' });
        try {
            const { UniversalSearchService } = await Promise.resolve().then(() => __importStar(require('../services/universal-search.service.js')));
            const items = await UniversalSearchService.searchTracks(q.trim(), {
                country: country || 'in',
                limit: limit ? parseInt(limit, 10) : 30,
                language: language || undefined
            });
            return reply.send(items);
        }
        catch (err) {
            server.log.error(`search-spotify / search-global error: ${err.message}`);
            return reply.status(500).send({ error: err.message });
        }
    });
    server.get('/search-global', async (request, reply) => {
        const { q, country, limit, language } = request.query;
        if (!q || !q.trim())
            return reply.status(400).send({ error: 'Query parameter "q" is required' });
        try {
            const { UniversalSearchService } = await Promise.resolve().then(() => __importStar(require('../services/universal-search.service.js')));
            const items = await UniversalSearchService.searchTracks(q.trim(), {
                country: country || 'in',
                limit: limit ? parseInt(limit, 10) : 30,
                language: language || undefined
            });
            return reply.send(items);
        }
        catch (err) {
            server.log.error(`search-global error: ${err.message}`);
            return reply.status(500).send({ error: err.message });
        }
    });
    server.get('/download-spotify', async (request, reply) => {
        const { id } = request.query;
        if (!id)
            return reply.status(400).send({ error: 'Query parameter "id" is required' });
        try {
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            // Strategy 1: spotify-downloader9 (Amazon S3 MP3)
            try {
                const res = await axios.get('https://spotify-downloader9.p.rapidapi.com/downloadSong', {
                    params: { songId: `https://open.spotify.com/track/${id}` },
                    headers: {
                        'x-rapidapi-key': process.env.RAPIDAPI_KEY,
                        'x-rapidapi-host': 'spotify-downloader9.p.rapidapi.com'
                    },
                    timeout: 20000
                });
                if (res.data?.success && res.data?.data?.downloadLink) {
                    server.log.info(`[Spotify API] Strategy 1 Success: ${id}`);
                    return reply.send({ downloadLink: res.data.data.downloadLink });
                }
            }
            catch (err) {
                server.log.warn(`[Spotify API] Strategy 1 Failed for ${id}: ${err.message}`);
            }
            // Strategy 2: spotify81 fallback (Checkleaked YouTube/SC bypass)
            try {
                const res2 = await axios.get('https://spotify81.p.rapidapi.com/download_track', {
                    params: { q: id, onlyLinks: 'true' },
                    headers: {
                        'x-rapidapi-key': process.env.RAPIDAPI_KEY,
                        'x-rapidapi-host': 'spotify81.p.rapidapi.com'
                    },
                    timeout: 20000
                });
                if (res2.data?.url) {
                    server.log.info(`[Spotify API] Strategy 2 Success: ${id}`);
                    return reply.send({ downloadLink: res2.data.url });
                }
            }
            catch (err) {
                server.log.warn(`[Spotify API] Strategy 2 Failed for ${id}: ${err.message}`);
            }
            return reply.status(404).send({ error: 'Download link not found from both Spotify APIs' });
        }
        catch (err) {
            server.log.error(`download-spotify fatal error: ${err.message}`);
            return reply.status(500).send({ error: err.message });
        }
    });
    // Flush all caches (Redis DB + in-memory cache + InnerTube/search/recommendation memory caches) - Protected: Admin Only
    server.post('/flush-cache', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
    }, async (request, reply) => {
        try {
            const { flushAllCaches } = await Promise.resolve().then(() => __importStar(require('../utils/cache.js')));
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            const { RecommendationsService } = await Promise.resolve().then(() => __importStar(require('../services/recommendations.service.js')));
            const { clearSearchCache } = await Promise.resolve().then(() => __importStar(require('./search.routes.js')));
            const result = await flushAllCaches();
            ExternalMetadataService.clearInnerTubeCaches();
            RecommendationsService.clearSessionTasteCache();
            clearSearchCache();
            server.log.info('[Utils] All cache DBs & runtime caches flushed cleanly by admin.');
            return reply.send({ success: true, message: 'All cache DBs flushed cleanly.', result });
        }
        catch (err) {
            server.log.error(`flush-cache error: ${err.message}`);
            return reply.status(500).send({ error: 'Failed to flush caches securely.' });
        }
    });
    // Reset catalog data (Tracks, Albums, Artists, Recommendations, Activity, Caches) while strictly preserving Users
    server.post('/reset-catalog-data', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
    }, async (request, reply) => {
        try {
            const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
            const { flushAllCaches } = await Promise.resolve().then(() => __importStar(require('../utils/cache.js')));
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            const { RecommendationsService } = await Promise.resolve().then(() => __importStar(require('../services/recommendations.service.js')));
            const { clearSearchCache } = await Promise.resolve().then(() => __importStar(require('./search.routes.js')));
            server.log.info('[Maintenance] Beginning catalog & recommendation reset (preserving user accounts)...');
            // 1. Delete dependent activity, recommendation profiles, likes, history & caches
            await prisma.lyricEnrichmentJob.deleteMany({}).catch(() => { });
            await prisma.trackVibeProfile.deleteMany({}).catch(() => { });
            await prisma.trackAnalytics.deleteMany({}).catch(() => { });
            await prisma.listeningEventArtist.deleteMany({}).catch(() => { });
            await prisma.listeningEvent.deleteMany({}).catch(() => { });
            await prisma.listenEvent.deleteMany({}).catch(() => { });
            await prisma.userActivityEvent.deleteMany({}).catch(() => { });
            await prisma.userInterestProfile.deleteMany({}).catch(() => { });
            await prisma.userAffinity.deleteMany({}).catch(() => { });
            await prisma.userDailyStat.deleteMany({}).catch(() => { });
            await prisma.userArtistStat.deleteMany({}).catch(() => { });
            await prisma.userHourlyStat.deleteMany({}).catch(() => { });
            await prisma.replaySnapshot.deleteMany({}).catch(() => { });
            await prisma.blendSnapshot.deleteMany({}).catch(() => { });
            await prisma.blendSession.deleteMany({}).catch(() => { });
            await prisma.artistFollow.deleteMany({}).catch(() => { });
            await prisma.artistRelease.deleteMany({}).catch(() => { });
            await prisma.playlistTrack.deleteMany({}).catch(() => { });
            await prisma.playlist.deleteMany({}).catch(() => { });
            await prisma.like.deleteMany({}).catch(() => { });
            await prisma.rating.deleteMany({}).catch(() => { });
            await prisma.userTrackStat.deleteMany({}).catch(() => { });
            await prisma.history.deleteMany({}).catch(() => { });
            await prisma.purchase.deleteMany({}).catch(() => { });
            await prisma.featuredContent.deleteMany({}).catch(() => { });
            await prisma.providerCache.deleteMany({}).catch(() => { });
            await prisma.trackArtist.deleteMany({}).catch(() => { });
            // 2. Delete Tracks & Albums
            const deletedTracks = await prisma.track.deleteMany({});
            const deletedAlbums = await prisma.album.deleteMany({});
            // 3. Delete Artist Aliases & Artists
            await prisma.artistAlias.deleteMany({}).catch(() => { });
            const deletedArtists = await prisma.artist.deleteMany({});
            // 4. Flush All Runtime & Redis Caches
            await flushAllCaches();
            ExternalMetadataService.clearInnerTubeCaches();
            RecommendationsService.clearSessionTasteCache();
            clearSearchCache();
            const usersCount = await prisma.user.count();
            const tracksCount = await prisma.track.count();
            const albumsCount = await prisma.album.count();
            const artistsCount = await prisma.artist.count();
            server.log.info(`[Maintenance] Catalog reset complete. Users preserved: ${usersCount}. Remaining tracks: ${tracksCount}.`);
            return reply.send({
                success: true,
                message: 'All track details, artists, albums, lyrics, and caches have been reset successfully while preserving all user accounts.',
                usersPreserved: usersCount,
                deleted: {
                    tracks: deletedTracks.count,
                    albums: deletedAlbums.count,
                    artists: deletedArtists.count
                },
                remaining: {
                    tracks: tracksCount,
                    albums: albumsCount,
                    artists: artistsCount
                }
            });
        }
        catch (err) {
            server.log.error(`reset-catalog-data error: ${err.message}`);
            return reply.status(500).send({ error: err.message });
        }
    });
    // Reset home section songs for all users (FeaturedContent, History, UserTrackStat, and flush caches)
    server.post('/reset-home-data', { preHandler: [server.authenticate, server.authorize(['ADMIN'])] }, async (request, reply) => {
        try {
            const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
            const { flushAllCaches } = await Promise.resolve().then(() => __importStar(require('../utils/cache.js')));
            const [f, h, u] = await Promise.all([
                prisma.featuredContent.deleteMany({}).catch(() => ({ count: 0 })),
                prisma.history.deleteMany({}).catch(() => ({ count: 0 })),
                prisma.userTrackStat.deleteMany({}).catch(() => ({ count: 0 }))
            ]);
            await flushAllCaches().catch(() => { });
            server.log.info(`[Maintenance] Home sections reset. FeaturedContent: ${f.count}, History: ${h.count}, UserTrackStats: ${u.count}`);
            return reply.send({
                success: true,
                message: 'Home section songs have been reset for all users.',
                deleted: { featured: f.count, history: h.count, userStats: u.count }
            });
        }
        catch (err) {
            server.log.error(`reset-home-data error: ${err.message}`);
            return reply.status(500).send({ error: err.message });
        }
    });
}
