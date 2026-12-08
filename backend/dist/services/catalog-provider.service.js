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
exports.CompositeCatalogService = exports.JioSaavnCatalogProvider = exports.RapidApiCatalogProvider = exports.ITunesCatalogProvider = exports.AppleMusicProvider = void 0;
const axios_1 = __importDefault(require("axios"));
const cache_1 = require("../utils/cache");
const jsonwebtoken_1 = __importDefault(require("jsonwebtoken"));
const artist_1 = require("../utils/artist");
// ─────────────────────────────────────────────────────────────────────────────
// RATE LIMITING & TOKEN BUCKET PER PROVIDER
// ─────────────────────────────────────────────────────────────────────────────
class TokenBucket {
    tokens;
    lastRefill;
    capacity;
    refillRatePerSecond;
    constructor(capacity, refillRatePerSecond) {
        this.capacity = capacity;
        this.tokens = capacity;
        this.refillRatePerSecond = refillRatePerSecond;
        this.lastRefill = Date.now();
    }
    async acquire() {
        const now = Date.now();
        const elapsedSeconds = (now - this.lastRefill) / 1000;
        this.tokens = Math.min(this.capacity, this.tokens + elapsedSeconds * this.refillRatePerSecond);
        this.lastRefill = now;
        if (this.tokens < 1) {
            const waitTimeMs = Math.ceil(((1 - this.tokens) / this.refillRatePerSecond) * 1000);
            await new Promise(res => setTimeout(res, Math.min(waitTimeMs, 2000)));
            this.tokens = 0;
        }
        else {
            this.tokens -= 1;
        }
    }
}
class CircuitBreaker {
    failureCount = 0;
    disabledUntil = 0;
    threshold;
    cooldownMs;
    constructor(threshold = 3, cooldownMs = 60000) {
        this.threshold = threshold;
        this.cooldownMs = cooldownMs;
    }
    isOpen() {
        if (Date.now() < this.disabledUntil)
            return true;
        if (this.disabledUntil > 0 && Date.now() >= this.disabledUntil) {
            this.failureCount = 0;
            this.disabledUntil = 0;
        }
        return false;
    }
    recordSuccess() {
        this.failureCount = 0;
        this.disabledUntil = 0;
    }
    recordFailure(isRateLimit = false) {
        this.failureCount += 1;
        if (this.failureCount >= this.threshold || isRateLimit) {
            this.disabledUntil = Date.now() + (isRateLimit ? this.cooldownMs * 2 : this.cooldownMs);
            console.warn(`[CircuitBreaker] Provider tripped circuit. Cooldown until ${new Date(this.disabledUntil).toISOString()}`);
        }
    }
}
// ─────────────────────────────────────────────────────────────────────────────
// 1. APPLE MUSIC DEVELOPER API PROVIDER (Primary)
// ─────────────────────────────────────────────────────────────────────────────
class AppleMusicProvider {
    name = 'apple';
    teamId = process.env.APPLE_MUSIC_TEAM_ID;
    keyId = process.env.APPLE_MUSIC_KEY_ID;
    privateKey = process.env.APPLE_MUSIC_PRIVATE_KEY;
    cachedToken = null;
    tokenExpiresAt = 0;
    bucket = new TokenBucket(15, 5);
    circuit = new CircuitBreaker(4, 60000);
    isAvailable() {
        return !this.circuit.isOpen();
    }
    async getDeveloperToken() {
        if (this.cachedToken && Date.now() < this.tokenExpiresAt - 3600000) {
            return this.cachedToken;
        }
        // 1. Try KeyPoolService / environment token
        try {
            const { KeyPoolService } = await Promise.resolve().then(() => __importStar(require('./key-pool.service.js')));
            const poolToken = await KeyPoolService.getKey('applemusic');
            if (poolToken) {
                this.cachedToken = poolToken;
                this.tokenExpiresAt = Date.now() + 86400 * 30 * 1000;
                return poolToken;
            }
        }
        catch { }
        if (process.env.APPLE_MUSIC_DEVELOPER_TOKEN) {
            this.cachedToken = process.env.APPLE_MUSIC_DEVELOPER_TOKEN;
            this.tokenExpiresAt = Date.now() + 86400 * 30 * 1000;
            return this.cachedToken;
        }
        if (!this.teamId || !this.keyId || !this.privateKey) {
            throw new Error('Apple Music developer credentials incomplete');
        }
        const issuedAt = Math.floor(Date.now() / 1000);
        const expiresAt = issuedAt + 86400 * 180; // 180 days max token validity
        const formattedKey = this.privateKey.includes('-----BEGIN PRIVATE KEY-----')
            ? this.privateKey
            : `-----BEGIN PRIVATE KEY-----\n${this.privateKey}\n-----END PRIVATE KEY-----`;
        const token = jsonwebtoken_1.default.sign({}, formattedKey, {
            algorithm: 'ES256',
            keyid: this.keyId,
            issuer: this.teamId,
            expiresIn: '180d'
        });
        this.cachedToken = token;
        this.tokenExpiresAt = expiresAt * 1000;
        return token;
    }
    async request(url, params = {}) {
        if (this.circuit.isOpen())
            throw new Error('Apple Music circuit breaker open');
        await this.bucket.acquire();
        try {
            const token = await this.getDeveloperToken();
            const res = await axios_1.default.get(url, {
                headers: {
                    Authorization: `Bearer ${token}`,
                    Origin: 'https://music.apple.com'
                },
                params,
                timeout: 5000
            });
            this.circuit.recordSuccess();
            return res.data;
        }
        catch (err) {
            const is429 = err.response?.status === 429;
            this.circuit.recordFailure(is429);
            throw err;
        }
    }
    async search(query, storefront, limit = 15) {
        const data = await this.request(`https://api.music.apple.com/v1/catalog/${storefront}/search`, {
            term: query,
            types: 'songs,artists,albums',
            limit
        });
        const songs = (data?.results?.songs?.data || []).map((s) => this.normalizeSong(s, storefront));
        const artists = (data?.results?.artists?.data || []).map((a) => this.normalizeArtist(a));
        const albums = (data?.results?.albums?.data || []).map((al) => this.normalizeAlbum(al));
        return { tracks: songs, artists, albums };
    }
    async getSearchHints(query, storefront) {
        const data = await this.request(`https://api.music.apple.com/v1/catalog/${storefront}/search/hints`, {
            term: query,
            limit: 7
        });
        return data?.results?.terms || [];
    }
    async getCharts(storefront, limit = 20) {
        const data = await this.request(`https://api.music.apple.com/v1/catalog/${storefront}/charts`, {
            types: 'songs',
            limit
        });
        const songs = data?.results?.songs?.[0]?.data || [];
        return songs.map((s) => this.normalizeSong(s, storefront));
    }
    async getNewReleases(storefront, languages, limit = 20) {
        const data = await this.request(`https://api.music.apple.com/v1/catalog/${storefront}/charts`, {
            types: 'albums,songs',
            limit
        });
        const songs = data?.results?.songs?.[0]?.data || [];
        return songs.map((s) => this.normalizeSong(s, storefront));
    }
    async getArtistTopSongs(artistName, storefront, limit = 15) {
        const searchRes = await this.search(artistName, storefront, 5);
        const artist = searchRes.artists[0];
        if (!artist)
            return searchRes.tracks;
        try {
            const data = await this.request(`https://api.music.apple.com/v1/catalog/${storefront}/artists/${artist.sourceId}/view/top-songs`, { limit });
            const songs = data?.data || [];
            return songs.map((s) => this.normalizeSong(s, storefront));
        }
        catch {
            return searchRes.tracks;
        }
    }
    async getTrending(storefront, languages, limit = 20) {
        return this.getCharts(storefront, limit);
    }
    normalizeSong(s, storefront) {
        const attr = s.attributes || {};
        const artworkUrl = attr.artwork?.url ? attr.artwork.url.replace('{w}x{h}', '600x600') : '';
        const artistName = attr.artistName || 'Unknown Artist';
        const previewUrl = attr.previews?.[0]?.url;
        const artistObj = {
            id: `apple-artist-${s.relationships?.artists?.data?.[0]?.id || encodeURIComponent(artistName)}`,
            name: artistName,
            imageUrl: artworkUrl
        };
        return {
            id: `apple-${s.id}`,
            source: 'apple',
            sourceId: s.id,
            isrc: attr.isrc,
            title: attr.name || 'Untitled Track',
            artists: [artistObj],
            artist: artistObj,
            album: attr.albumName ? {
                id: `apple-album-${s.relationships?.albums?.data?.[0]?.id || '0'}`,
                title: attr.albumName,
                coverUrl: artworkUrl
            } : undefined,
            duration: Math.round((attr.durationInMillis || 180000) / 1000),
            artwork: artworkUrl,
            coverUrl: artworkUrl,
            audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${attr.name || 'Song'}`)}&title=${encodeURIComponent(attr.name || 'Song')}&artist=${encodeURIComponent(artistName)}${attr.albumName ? `&album=${encodeURIComponent(attr.albumName)}` : ''}`,
            genre: attr.genreNames?.[0] || 'Pop',
            storefront,
            fetchedAt: Date.now(),
            isVirtual: true
        };
    }
    normalizeArtist(a) {
        const attr = a.attributes || {};
        const img = attr.artwork?.url ? attr.artwork.url.replace('{w}x{h}', '400x400') : undefined;
        return {
            id: `apple-artist-${a.id}`,
            source: 'apple',
            sourceId: a.id,
            name: attr.name,
            imageUrl: img,
            genres: attr.genreNames || []
        };
    }
    normalizeAlbum(al) {
        const attr = al.attributes || {};
        const img = attr.artwork?.url ? attr.artwork.url.replace('{w}x{h}', '500x500') : '';
        return {
            id: `apple-album-${al.id}`,
            source: 'apple',
            sourceId: al.id,
            title: attr.name,
            artist: {
                id: `apple-artist-${al.relationships?.artists?.data?.[0]?.id || '0'}`,
                name: attr.artistName || 'Unknown'
            },
            coverUrl: img,
            genre: attr.genreNames?.[0],
            trackCount: attr.trackCount,
            releaseDate: attr.releaseDate
        };
    }
}
exports.AppleMusicProvider = AppleMusicProvider;
// ─────────────────────────────────────────────────────────────────────────────
// 2. ITUNES SEARCH & RSS PROVIDER (Robust Universal Fallback & Primary)
// ─────────────────────────────────────────────────────────────────────────────
class ITunesCatalogProvider {
    name = 'itunes';
    bucket = new TokenBucket(20, 10);
    circuit = new CircuitBreaker(4, 30000);
    isAvailable() {
        return !this.circuit.isOpen();
    }
    async search(query, storefront, limit = 15) {
        await this.bucket.acquire();
        try {
            const res = await axios_1.default.get('https://itunes.apple.com/search', {
                params: {
                    term: query,
                    country: storefront || 'in',
                    media: 'music',
                    limit: Math.min(limit * 2, 50)
                },
                timeout: 4500
            });
            this.circuit.recordSuccess();
            let results = res.data?.results || [];
            if (results.length === 0 && (storefront === 'in' || !storefront)) {
                try {
                    const usRes = await axios_1.default.get('https://itunes.apple.com/search', {
                        params: {
                            term: query,
                            country: 'us',
                            media: 'music',
                            limit: Math.min(limit * 2, 50)
                        },
                        timeout: 4500
                    });
                    if (usRes.data?.results?.length) {
                        results = usRes.data.results;
                    }
                }
                catch { }
            }
            const tracks = [];
            const artistsMap = new Map();
            const albumsMap = new Map();
            for (const r of results) {
                if (r.wrapperType === 'track' && r.kind === 'song' && r.trackName) {
                    const t = this.normalizeTrack(r, storefront);
                    tracks.push(t);
                    if (r.artistName) {
                        const splitNames = (0, artist_1.splitArtistString)(r.artistName);
                        for (const name of splitNames) {
                            const normKey = name.toLowerCase().trim();
                            if (!artistsMap.has(normKey)) {
                                artistsMap.set(normKey, {
                                    id: `itunes-artist-${encodeURIComponent(normKey.replace(/[^a-z0-9]/g, '-'))}`,
                                    source: 'itunes',
                                    sourceId: String(r.artistId || normKey),
                                    name,
                                    imageUrl: t.artwork,
                                    genres: r.primaryGenreName ? [r.primaryGenreName] : []
                                });
                            }
                        }
                    }
                    const releaseId = String(r.collectionId || r.trackId);
                    if (r.collectionName && releaseId && !albumsMap.has(releaseId)) {
                        albumsMap.set(releaseId, {
                            id: `itunes-album-${releaseId}`,
                            source: 'itunes',
                            sourceId: releaseId,
                            title: r.collectionName,
                            artist: { id: `itunes-artist-${r.artistId}`, name: r.artistName },
                            coverUrl: t.artwork,
                            genre: r.primaryGenreName
                        });
                    }
                }
            }
            return {
                tracks: tracks.slice(0, limit),
                artists: Array.from(artistsMap.values()).slice(0, 8),
                albums: Array.from(albumsMap.values()).slice(0, 8)
            };
        }
        catch (err) {
            this.circuit.recordFailure(err.response?.status === 429);
            throw err;
        }
    }
    async getSearchHints(query, storefront) {
        try {
            const res = await axios_1.default.get('https://itunes.apple.com/search', {
                params: {
                    term: query,
                    country: storefront || 'in',
                    media: 'music',
                    entity: 'song',
                    limit: 7
                },
                timeout: 3000
            });
            const items = res.data?.results || [];
            const hints = new Set();
            for (const item of items) {
                if (item.trackName)
                    hints.add(item.trackName);
                if (item.artistName)
                    hints.add(item.artistName);
            }
            return Array.from(hints).slice(0, 6);
        }
        catch {
            return [];
        }
    }
    async getCharts(storefront, limit = 25) {
        await this.bucket.acquire();
        try {
            const res = await axios_1.default.get(`https://itunes.apple.com/${storefront || 'in'}/rss/topsongs/limit=${limit}/json`, {
                timeout: 4500
            });
            this.circuit.recordSuccess();
            const entries = res.data?.feed?.entry || [];
            const tracks = [];
            for (const e of entries) {
                const title = e['im:name']?.label;
                const artist = e['im:artist']?.label || 'Various Artists';
                const audioUrl = e.link?.find((l) => l.attributes?.type?.includes('audio'))?.attributes?.href || e.link?.[1]?.attributes?.href || '';
                let coverUrl = e['im:image']?.[2]?.label || e['im:image']?.[0]?.label || '';
                if (coverUrl) {
                    coverUrl = coverUrl.replace(/\/\d+x\d+bb\./, '/600x600bb.');
                }
                const sourceId = e.id?.attributes?.['im:id'] || Math.random().toString(36).slice(2);
                if (title) {
                    const artistObj = {
                        id: `itunes-artist-${encodeURIComponent(artist.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                        name: artist,
                        imageUrl: coverUrl
                    };
                    tracks.push({
                        id: `itunes-${sourceId}`,
                        source: 'itunes',
                        sourceId,
                        title,
                        artists: [artistObj],
                        artist: artistObj,
                        album: {
                            id: `itunes-album-${sourceId}`,
                            title: e['im:collection']?.['im:name']?.label || `${title} - Single`,
                            coverUrl
                        },
                        duration: 180,
                        artwork: coverUrl,
                        coverUrl,
                        audioUrl,
                        genre: e.category?.attributes?.label || 'Top Hits',
                        storefront,
                        fetchedAt: Date.now(),
                        isVirtual: true
                    });
                }
            }
            // If RSS returns 0 tracks (e.g. mainland China / CN storefront restrictions), fall back to seed artist charts
            if (tracks.length === 0) {
                const seedArtists = storefront === 'cn'
                    ? ['Jay Chou', 'JJ Lin', 'Eason Chan', 'G.E.M.', 'Jolin Tsai', 'Mayday']
                    : storefront === 'tw'
                        ? ['Jay Chou', 'Jolin Tsai', 'Mayday', 'Eric Chou']
                        : storefront === 'hk'
                            ? ['Eason Chan', 'Leslie Cheung', 'Jacky Cheung', 'Beyond']
                            : storefront === 'jp'
                                ? ['YOASOBI', 'Kenshi Yonezu', 'Ado', 'Fujii Kaze']
                                : storefront === 'kr'
                                    ? ['BTS', 'BLACKPINK', 'NewJeans', 'IU']
                                    : [`top ${storefront} hits`, `trending ${storefront}`];
                for (const artist of seedArtists) {
                    try {
                        const artistTracks = await this.getArtistTopSongs(artist, storefront, 4);
                        tracks.push(...artistTracks);
                        if (tracks.length >= limit)
                            break;
                    }
                    catch { }
                }
            }
            return tracks;
        }
        catch (err) {
            this.circuit.recordFailure(err.response?.status === 429);
            throw err;
        }
    }
    async getNewReleases(storefront, languages, limit = 20) {
        return this.getCharts(storefront, limit);
    }
    async getArtistTopSongs(artistName, storefront, limit = 15) {
        await this.bucket.acquire();
        try {
            const res = await axios_1.default.get('https://itunes.apple.com/search', {
                params: {
                    term: artistName,
                    country: storefront || 'in',
                    media: 'music',
                    entity: 'song',
                    limit: Math.min(limit * 2, 30)
                },
                timeout: 4000
            });
            this.circuit.recordSuccess();
            const results = (res.data?.results || [])
                .filter((r) => r.trackName)
                .map((r) => this.normalizeTrack(r, storefront));
            return results.slice(0, limit);
        }
        catch (err) {
            this.circuit.recordFailure(err.response?.status === 429);
            throw err;
        }
    }
    async getTrending(storefront, languages, limit = 20) {
        return this.getCharts(storefront, limit);
    }
    normalizeTrack(r, storefront) {
        let coverUrl = r.artworkUrl100 ? r.artworkUrl100.replace('100x100bb', '600x600bb') : '';
        const rawArtistName = r.artistName || 'Unknown Artist';
        const splitNames = (0, artist_1.splitArtistString)(rawArtistName);
        const primaryName = splitNames[0] || rawArtistName;
        const artists = splitNames.map(name => ({
            id: `itunes-artist-${encodeURIComponent(name.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
            name,
            imageUrl: coverUrl
        }));
        const artistObj = artists[0] || {
            id: `itunes-artist-${r.artistId || encodeURIComponent(primaryName.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
            name: primaryName,
            imageUrl: coverUrl
        };
        return {
            id: `itunes-${r.trackId}`,
            source: 'itunes',
            sourceId: String(r.trackId),
            isrc: r.isrc,
            title: r.trackName,
            artists,
            artist: artistObj,
            album: r.collectionName ? {
                id: `itunes-album-${r.collectionId || r.trackId}`,
                title: r.collectionName,
                coverUrl
            } : undefined,
            duration: Math.round((r.trackTimeMillis || 180000) / 1000),
            artwork: coverUrl,
            coverUrl,
            audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistObj.name} - ${r.trackName}`)}&title=${encodeURIComponent(r.trackName)}&artist=${encodeURIComponent(artistObj.name)}${r.collectionName ? `&album=${encodeURIComponent(r.collectionName)}` : ''}&trackId=itunes-${r.trackId}`,
            genre: r.primaryGenreName || 'Pop',
            storefront,
            fetchedAt: Date.now(),
            isVirtual: true
        };
    }
}
exports.ITunesCatalogProvider = ITunesCatalogProvider;
// ─────────────────────────────────────────────────────────────────────────────
// 3. RAPIDAPI PROVIDER (YouTube Music & Spotify Supplement)
// ─────────────────────────────────────────────────────────────────────────────
class RapidApiCatalogProvider {
    name = 'rapidapi';
    bucket = new TokenBucket(10, 3);
    circuit = new CircuitBreaker(4, 45000);
    isAvailable() {
        return !this.circuit.isOpen();
    }
    async search(query, storefront, limit = 10) {
        await this.bucket.acquire();
        try {
            const { KeyPoolService } = await Promise.resolve().then(() => __importStar(require('./key-pool.service.js')));
            const tracks = await KeyPoolService.executeWithFailover('rapidapi', async (rapidApiKey) => {
                const res = await axios_1.default.get('https://spotify23.p.rapidapi.com/search/', {
                    params: { q: query, type: 'tracks,artists', limit: Math.min(limit, 10) },
                    headers: {
                        'x-rapidapi-key': rapidApiKey,
                        'x-rapidapi-host': 'spotify23.p.rapidapi.com'
                    },
                    timeout: 4500
                });
                const rawTracks = res.data?.tracks?.items || [];
                return rawTracks.map((item) => {
                    const t = item.data || item;
                    const artistName = t.artists?.items?.[0]?.profile?.name || t.artists?.[0]?.name || 'Unknown Artist';
                    const cover = t.albumOfTrack?.coverArt?.sources?.[0]?.url || t.album?.images?.[0]?.url || '';
                    const artistObj = {
                        id: `rapid-artist-${encodeURIComponent(artistName)}`,
                        name: artistName,
                        imageUrl: cover
                    };
                    return {
                        id: `rapid-${t.id}`,
                        source: 'rapidapi',
                        sourceId: t.id,
                        title: t.name || 'Untitled',
                        artists: [artistObj],
                        artist: artistObj,
                        album: t.albumOfTrack?.name ? {
                            id: `rapid-album-${t.id}`,
                            title: t.albumOfTrack.name,
                            coverUrl: cover
                        } : undefined,
                        duration: Math.round((t.duration?.totalMilliseconds || 180000) / 1000),
                        artwork: cover,
                        coverUrl: cover,
                        storefront,
                        fetchedAt: Date.now(),
                        isVirtual: true
                    };
                });
            }, async () => []);
            this.circuit.recordSuccess();
            return { tracks, artists: [], albums: [] };
        }
        catch (err) {
            this.circuit.recordFailure(err.response?.status === 429);
            return { tracks: [], artists: [], albums: [] };
        }
    }
    async getSearchHints(query, storefront) {
        return [];
    }
    async getCharts(storefront, limit = 15) {
        return [];
    }
    async getNewReleases(storefront, languages, limit = 15) {
        return [];
    }
    async getArtistTopSongs(artistName, storefront, limit = 10) {
        const searchRes = await this.search(artistName, storefront, limit);
        return searchRes.tracks;
    }
    async getTrending(storefront, languages, limit = 15) {
        return [];
    }
}
exports.RapidApiCatalogProvider = RapidApiCatalogProvider;
// ─────────────────────────────────────────────────────────────────────────────
// 4. COMPOSITE CATALOG SERVICE (Auto Failover & Central Orchestrator)
class JioSaavnCatalogProvider {
    name = 'jiosaavn';
    bucket = new TokenBucket(30, 10);
    circuit = new CircuitBreaker(5, 30000);
    isAvailable() {
        return !this.circuit.isOpen();
    }
    async search(query, storefront, limit = 15) {
        await this.bucket.acquire();
        try {
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
            const res = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'search.getResults',
                    q: query,
                    p: 1,
                    n: limit,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                timeout: 3500
            });
            const rawTracks = res.data?.results || [];
            const tracks = [];
            const artists = [];
            const albums = [];
            for (const t of rawTracks) {
                if (!t.song && !t.title)
                    continue;
                const songTitle = (t.song || t.title).replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, '&').trim();
                const primaryArtist = (t.primary_artists || t.singers || 'Unknown Artist').replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, '&').trim();
                const albumTitle = (t.album || 'Single').replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, '&').trim();
                const cover = (t.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
                const dur = parseInt(t.duration || '180', 10) || 180;
                const enc = t.encrypted_media_url || t.more_info?.encrypted_media_url;
                const directAudioUrl = enc ? CleanCdnAudioService.decryptSaavnMediaUrl(enc) : null;
                const artistObj = {
                    id: `artist-${encodeURIComponent(primaryArtist.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                    name: primaryArtist,
                    imageUrl: cover
                };
                tracks.push({
                    id: `saavn-${t.id}`,
                    source: 'jiosaavn',
                    sourceId: t.id,
                    title: songTitle,
                    artists: [artistObj],
                    artist: artistObj,
                    album: {
                        id: `album-${encodeURIComponent(albumTitle.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                        title: albumTitle,
                        coverUrl: cover
                    },
                    duration: dur,
                    artwork: cover,
                    coverUrl: cover,
                    audioUrl: directAudioUrl || `/api/utils/stream-youtube?url=${encodeURIComponent(`${primaryArtist} - ${songTitle}`)}&title=${encodeURIComponent(songTitle)}&artist=${encodeURIComponent(primaryArtist)}&trackId=saavn-${t.id}`,
                    storefront,
                    fetchedAt: Date.now(),
                    isVirtual: true
                });
            }
            this.circuit.recordSuccess();
            return { tracks, artists, albums };
        }
        catch (err) {
            this.circuit.recordFailure(err.response?.status === 429);
            return { tracks: [], artists: [], albums: [] };
        }
    }
    async getSearchHints(query, storefront) {
        try {
            const res = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'autocomplete.get',
                    query,
                    _format: 'json',
                    _marker: '0',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                timeout: 2500
            });
            const top = res.data?.topquery?.data || [];
            const songs = res.data?.songs?.data || [];
            return [...top, ...songs].map((x) => x.title || x.song).filter(Boolean).slice(0, 8);
        }
        catch {
            return [];
        }
    }
    async getCharts(storefront, limit = 25) {
        const searchRes = await this.search('Top Trending Songs', storefront, limit);
        return searchRes.tracks;
    }
    async getNewReleases(storefront, languages, limit = 25) {
        const lang = languages?.[0] || 'Tamil';
        const searchRes = await this.search(`Latest ${lang} Hits`, storefront, limit);
        return searchRes.tracks;
    }
    async getArtistTopSongs(artistName, storefront, limit = 15) {
        try {
            // 1. Search for verified JioSaavn artist ID
            const artistSearch = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: { __call: 'search.getArtistResults', q: artistName, p: 1, n: 3, _format: 'json', ctx: 'web6dot0' },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                timeout: 2500
            });
            const topArtist = artistSearch.data?.results?.[0];
            if (topArtist?.id) {
                // 2. Fetch official top songs for artist
                const detailsRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'artist.getArtistPageDetails', artistId: topArtist.id, _format: 'json', ctx: 'web6dot0' },
                    headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/122.0.0.0' },
                    timeout: 2800
                });
                const rawSongs = detailsRes.data?.topSongs || [];
                if (rawSongs.length > 0) {
                    const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                    const tracks = [];
                    for (const s of rawSongs.slice(0, limit)) {
                        const songTitle = (s.title || s.song || '').trim();
                        if (!songTitle)
                            continue;
                        const dur = parseInt(s.more_info?.duration || s.duration, 10) || 180;
                        const primaryArtist = topArtist.name || artistName;
                        const albumName = s.more_info?.album || s.album || 'Single';
                        const encMedia = s.more_info?.encrypted_media_url || s.encrypted_media_url;
                        const directAudioUrl = encMedia ? CleanCdnAudioService.decryptSaavnMediaUrl(encMedia, '320') : undefined;
                        let cover = (s.image || s.more_info?.image || topArtist.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
                        const playCount = parseInt(s.play_count || '50000000', 10) || 50000000;
                        tracks.push({
                            id: `saavn-${s.id}`,
                            source: 'jiosaavn',
                            sourceId: String(s.id),
                            title: songTitle,
                            artists: [{ id: `artist-${encodeURIComponent(primaryArtist.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`, name: primaryArtist, imageUrl: cover }],
                            artist: { id: `artist-${encodeURIComponent(primaryArtist.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`, name: primaryArtist, imageUrl: cover },
                            album: { id: `album-${encodeURIComponent(albumName.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`, title: albumName, coverUrl: cover },
                            duration: dur,
                            artwork: cover,
                            coverUrl: cover,
                            audioUrl: directAudioUrl || `/api/utils/stream-youtube?url=${encodeURIComponent(`${primaryArtist} - ${songTitle}`)}&title=${encodeURIComponent(songTitle)}&artist=${encodeURIComponent(primaryArtist)}&trackId=saavn-${s.id}`,
                            storefront,
                            fetchedAt: Date.now(),
                            isVirtual: true,
                            streams: playCount,
                            playCount: playCount
                        });
                    }
                    if (tracks.length > 0)
                        return tracks;
                }
            }
        }
        catch (err) {
            console.warn(`[JioSaavn] getArtistTopSongs failed for "${artistName}":`, err.message);
        }
        const searchRes = await this.search(artistName, storefront, limit);
        return searchRes.tracks;
    }
    async getTrending(storefront, languages, limit = 25) {
        const lang = languages?.[0] || '';
        const q = lang ? `Trending ${lang}` : 'Trending Hits';
        const searchRes = await this.search(q, storefront, limit);
        return searchRes.tracks;
    }
}
exports.JioSaavnCatalogProvider = JioSaavnCatalogProvider;
// ─────────────────────────────────────────────────────────────────────────────
// 4. COMPOSITE CATALOG SERVICE (Auto Failover & Central Orchestrator)
// ─────────────────────────────────────────────────────────────────────────────
class CompositeCatalogService {
    static jiosaavnProvider = new JioSaavnCatalogProvider();
    static appleProvider = new AppleMusicProvider();
    static itunesProvider = new ITunesCatalogProvider();
    static rapidProvider = new RapidApiCatalogProvider();
    // In-flight single-flight request coalescing to eliminate duplicate egress calls
    static inFlightSearches = new Map();
    static inFlightCharts = new Map();
    static inFlightArtistTops = new Map();
    static getActiveProviders() {
        const list = [];
        if (this.jiosaavnProvider.isAvailable())
            list.push(this.jiosaavnProvider);
        if (this.appleProvider.isAvailable())
            list.push(this.appleProvider);
        list.push(this.itunesProvider);
        if (this.rapidProvider.isAvailable())
            list.push(this.rapidProvider);
        return list;
    }
    /**
     * Search external catalog with automatic failover and universal multi-engine coverage.
     * Single-flight request coalescing prevents duplicate concurrent egress requests.
     */
    static async search(query, storefront = 'in', limit = 15) {
        const clean = query.toLowerCase().trim();
        const cacheKey = `catalog:search:${storefront}:${clean}:${limit}`;
        const cached = await (0, cache_1.getCacheVal)(cacheKey);
        if (cached)
            return cached;
        // Return in-flight promise if query is already being executed concurrently
        if (this.inFlightSearches.has(cacheKey)) {
            return this.inFlightSearches.get(cacheKey);
        }
        const task = (async () => {
            // Primary: Universal Multi-Engine Search (Local DB + JioSaavn + iTunes IN/US + YouTube Music)
            try {
                const { UniversalSearchService } = await Promise.resolve().then(() => __importStar(require('./universal-search.service.js')));
                const universalResult = await UniversalSearchService.searchCatalog(query, storefront, limit);
                if (universalResult.tracks.length > 0 || universalResult.artists.length > 0) {
                    await (0, cache_1.setCacheVal)(cacheKey, universalResult, 300); // 5 min TTL
                    return universalResult;
                }
            }
            catch (err) {
                console.warn('[Catalog] UniversalSearchService primary search failed, trying fallback providers:', err.message);
            }
            for (const provider of this.getActiveProviders()) {
                try {
                    const result = await provider.search(query, storefront, limit);
                    if (result.tracks.length > 0 || result.artists.length > 0) {
                        await (0, cache_1.setCacheVal)(cacheKey, result, 300); // 5 min TTL
                        return result;
                    }
                }
                catch (err) {
                    console.warn(`[Catalog] Provider ${provider.name} search failed:`, err.message);
                }
            }
            return { tracks: [], artists: [], albums: [] };
        })();
        this.inFlightSearches.set(cacheKey, task);
        try {
            return await task;
        }
        finally {
            this.inFlightSearches.delete(cacheKey);
        }
    }
    /**
     * Get search hints with fast debounce & failover
     */
    static async getSearchHints(query, storefront = 'in') {
        const cacheKey = `catalog:hints:${storefront}:${query.toLowerCase().trim()}`;
        const cached = await (0, cache_1.getCacheVal)(cacheKey);
        if (cached)
            return cached;
        for (const provider of this.getActiveProviders()) {
            try {
                const hints = await provider.getSearchHints(query, storefront);
                if (hints.length > 0) {
                    await (0, cache_1.setCacheVal)(cacheKey, hints, 600);
                    return hints;
                }
            }
            catch { }
        }
        return [];
    }
    /**
     * Shared Top Songs Charts per storefront (15 min TTL) with single-flight egress deduplication
     */
    static async getCharts(storefront = 'in', limit = 25) {
        const cacheKey = `catalog:charts:${storefront}:${limit}`;
        const cached = await (0, cache_1.getCacheVal)(cacheKey);
        if (cached)
            return cached;
        if (this.inFlightCharts.has(cacheKey)) {
            return this.inFlightCharts.get(cacheKey);
        }
        const task = (async () => {
            for (const provider of this.getActiveProviders()) {
                try {
                    const charts = await provider.getCharts(storefront, limit);
                    if (charts.length > 0) {
                        await (0, cache_1.setCacheVal)(cacheKey, charts, 900); // 15 min TTL
                        return charts;
                    }
                }
                catch (err) {
                    console.warn(`[Catalog] Provider ${provider.name} charts failed:`, err.message);
                }
            }
            return [];
        })();
        this.inFlightCharts.set(cacheKey, task);
        try {
            return await task;
        }
        finally {
            this.inFlightCharts.delete(cacheKey);
        }
    }
    /**
     * Shared Top Songs per artist (6 hour TTL) with single-flight egress deduplication
     */
    static async getArtistTopSongs(artistName, storefront = 'in', limit = 15) {
        const clean = artistName.toLowerCase().trim();
        const cacheKey = `catalog:artist_top:${storefront}:${clean}:${limit}`;
        const cached = await (0, cache_1.getCacheVal)(cacheKey);
        if (cached)
            return cached;
        if (this.inFlightArtistTops.has(cacheKey)) {
            return this.inFlightArtistTops.get(cacheKey);
        }
        const task = (async () => {
            for (const provider of this.getActiveProviders()) {
                try {
                    const tracks = await provider.getArtistTopSongs(artistName, storefront, limit);
                    if (tracks.length > 0) {
                        await (0, cache_1.setCacheVal)(cacheKey, tracks, 21600); // 6 hours TTL
                        return tracks;
                    }
                }
                catch (err) {
                    console.warn(`[Catalog] Provider ${provider.name} artist top songs failed for "${artistName}":`, err.message);
                }
            }
            return [];
        })();
        this.inFlightArtistTops.set(cacheKey, task);
        try {
            return await task;
        }
        finally {
            this.inFlightArtistTops.delete(cacheKey);
        }
    }
}
exports.CompositeCatalogService = CompositeCatalogService;
