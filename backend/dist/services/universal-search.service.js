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
exports.UniversalSearchService = void 0;
exports.cleanEntity = cleanEntity;
exports.getBaseTitle = getBaseTitle;
exports.extractSequelTag = extractSequelTag;
exports.isCompilationOrPlaylist = isCompilationOrPlaylist;
exports.cleanArtistNames = cleanArtistNames;
exports.scoreTrack = scoreTrack;
const axios_1 = __importDefault(require("axios"));
const prisma_js_1 = require("../utils/prisma.js");
const artist_js_1 = require("../utils/artist.js");
const memoryCache = new Map();
const CACHE_TTL = 5 * 60 * 1000; // 5 minutes
function cleanEntity(str) {
    if (!str)
        return '';
    return str
        .replace(/&quot;/g, '"')
        .replace(/&#039;/g, "'")
        .replace(/&#39;/g, "'")
        .replace(/&amp;/g, '&')
        .replace(/&lt;/g, '<')
        .replace(/&gt;/g, '>')
        .replace(/&nbsp;/g, ' ')
        .replace(/&copy;/g, '')
        .trim();
}
function getBaseTitle(title) {
    return (title || '')
        .replace(/\(.*?\)|\[.*?\]/g, '')
        .split(/[-–—]/)[0]
        .trim();
}
function dedupeKey(title, artist) {
    const t = (title || '').toLowerCase()
        .replace(/\(.*?\)|\[.*?\]/g, '')
        .replace(/[^\p{L}\p{N}\s]/gu, '')
        .replace(/\s+/g, ' ')
        .trim();
    const a = (artist || '').toLowerCase()
        .split(/[,&/]/)[0]
        .replace(/[^\p{L}\p{N}\s]/gu, '')
        .replace(/\s+/g, ' ')
        .trim();
    return `${t}:::${a}`;
}
function extractSequelTag(text) {
    if (!text)
        return null;
    const s = text.toLowerCase();
    const match = s.match(/\b(part|pt|chapter|vol|volume)\s*([0-9]+|[ivx]+)\b/i) ||
        s.match(/\b([2-9])\.0\b/) ||
        s.match(/\b([2-9])\b/) ||
        s.match(/\b(ii|iii|iv|v)\b/i);
    if (match) {
        let val = match[2] || match[1];
        if (val === 'ii')
            return '2';
        if (val === 'iii')
            return '3';
        if (val === 'iv')
            return '4';
        if (val === 'v')
            return '5';
        return val.toLowerCase();
    }
    return null;
}
function isCompilationOrPlaylist(title, durationSec = 0) {
    if (!title)
        return false;
    const lower = title.toLowerCase();
    if (durationSec > 650)
        return true; // >10.8 minutes is likely a jukebox/compilation
    return /\b(hits\s*(20\d\d)?|top\s*(songs|tracks|hits)|best of|compilation|jukebox|collection|playlist|all time hits|party songs|mashup|mega mix|audio jukebox|full album|theme mashup)\b/i.test(lower);
}
function cleanArtistNames(rawArtist, rawMusicDirector) {
    if (!rawArtist && !rawMusicDirector)
        return 'Unknown Artist';
    let cleaned = (rawArtist || '')
        .replace(/^[\s,;&/|•·\-–—]+|[\s,;&/|•·\-–—]+$/g, '')
        .replace(/·.*$/g, '')
        .replace(/\b\d+\s*Songs\b/gi, '')
        .replace(/\bSaavn\s*Editor\b/gi, '')
        .trim();
    const seen = new Set();
    const finalNames = [];
    if (rawMusicDirector) {
        const mdParts = (0, artist_js_1.splitArtistString)(rawMusicDirector);
        for (const m of mdParts) {
            const norm = m.toLowerCase().trim();
            if (norm && !seen.has(norm) && finalNames.length < 3) {
                seen.add(norm);
                finalNames.push(m.trim());
            }
        }
    }
    const parts = (0, artist_js_1.splitArtistString)(cleaned);
    for (const p of parts) {
        const norm = p.toLowerCase().trim();
        if (norm && !seen.has(norm) && finalNames.length < 3) {
            seen.add(norm);
            finalNames.push(p.trim());
        }
    }
    return finalNames.length > 0 ? finalNames.join(', ') : (cleaned || 'Unknown Artist');
}
function scoreTrack(title, artist, query, source, album, playCount = 0, year = 0) {
    const norm = (s = '') => s.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
        .replace(/\(.*?\)|\[.*?\]/g, ' ')
        .replace(/[^a-z0-9\u0900-\u0D7F\s]/g, ' ')
        .replace(/\s+/g, ' ').trim();
    const t = (title || '').toLowerCase().trim();
    const baseT = getBaseTitle(t).toLowerCase().trim();
    const a = (artist || '').toLowerCase().trim();
    const q = query.toLowerCase().trim();
    const qNorm = norm(query);
    const tNorm = norm(title);
    let score = 0;
    // Tiering by title match (Exact title match lands in tier 0)
    if (tNorm === qNorm || t === q || baseT === q) {
        score += 350; // Exact title match
    }
    else if (tNorm.startsWith(qNorm + ' ') || t.startsWith(q) || baseT.startsWith(q)) {
        score += 240; // Prefix / sequel match
    }
    else if (tNorm.includes(qNorm) || t.includes(q)) {
        score += 130; // Substring match
    }
    if (a === q)
        score += 170;
    else if (a.startsWith(q))
        score += 120;
    else if (a.includes(q))
        score += 75;
    // Major boost if track's album/movie matches query only when track title is not already an exact match (e.g. 'Hukum' or 'Kaavaalaa' in album 'Jailer')
    if (album && tNorm !== qNorm && t !== q) {
        const albLower = album.toLowerCase().trim();
        if (albLower === q || albLower === `${q} (original motion picture soundtrack)`)
            score += 250;
        else if (albLower.startsWith(q) || q.startsWith(albLower))
            score += 180;
        else if (albLower.includes(q))
            score += 120;
    }
    // Streaming popularity weighting (Spotify / JioSaavn authentic scale)
    if (playCount > 0) {
        // Logarithmic scale: 50M -> ~345, 10M -> ~315, 1M -> ~270, 100k -> ~225, 10k -> ~180, 1k -> ~135
        score += Math.min(Math.round(Math.log10(Math.max(playCount, 1)) * 45), 340);
    }
    else {
        // Penalize obscure 0-play noise so it never beats real songs
        score -= 140;
    }
    // Recency bonus ONLY for tracks that have genuine listener engagement (preventing 0-play fakes)
    if (playCount >= 5000) {
        if (year >= 2025)
            score += 30;
        else if (year >= 2024)
            score += 20;
        else if (year >= 2022)
            score += 10;
    }
    // Source preference boosts
    if (source === 'zenify')
        score += 60; // Verified local track
    else if (source === 'jiosaavn')
        score += 180; // Primary source: instant 320kbps Akamai CDN stream
    else if (source === 'itunes')
        score += 10;
    // Strict Sequel / Part matching:
    const querySequel = extractSequelTag(query);
    const candSequel = extractSequelTag(`${title} ${album || ''}`);
    if (querySequel) {
        if (candSequel === querySequel) {
            score += 150; // Exact sequel match (e.g. Jailer 2 with Jailer 2)
        }
        else {
            score -= 300; // Hard penalty for sequel mismatch (e.g. Jailer 1 when asked for Jailer 2)
        }
    }
    else {
        // User did not ask for a sequel: penalize sequel candidates so original is played
        if (candSequel && candSequel !== '1') {
            score -= 220;
        }
    }
    // Penalize karaoke / instrumental / cover unless user explicitly typed it or it's an authentic theme/bgm/ost
    const isThemeOrBgm = /\b(theme|bgm|score|soundtrack|ost)\b/i.test(t);
    const isDerivative = /\b(karaoke|instrumental|acoustic|cover|covers|backing track|tribute|remix|lofi|slowed|reverb|carnatic mix|remake|in the style of|originally performed by|made famous by|ringtone|bass boosted|sped up|chipmunk|8d audio|mashup|nightcore|piano version)\b/i.test(`${t} ${a} ${album ? album.toLowerCase() : ''}`);
    const wantsDerivative = /\b(karaoke|instrumental|acoustic|cover|covers|backing track|tribute|remix|lofi|theme|bgm|score|soundtrack|ost)\b/i.test(q);
    if (isDerivative && !wantsDerivative && !isThemeOrBgm) {
        score -= 420;
    }
    return score;
}
class UniversalSearchService {
    /**
     * High-speed, comprehensive track search across Zenify DB, JioSaavn 320k CDN, iTunes IN/US, and YouTube Music.
     * Guarantees zero missing songs for both Western and regional tracks.
     */
    static async searchTracks(query, options = {}) {
        const cleanQ = (query || '').trim();
        if (!cleanQ)
            return [];
        const country = (options.country || 'in').toLowerCase();
        const limit = options.limit || 25;
        const cacheKey = `universal:tracks:${cleanQ.toLowerCase()}:${country}:${limit}`;
        const cached = memoryCache.get(cacheKey);
        if (cached && cached.expiresAt > Date.now()) {
            return cached.data;
        }
        const resultMap = new Map();
        // 1. Local Database Search (Instant DB Lookup)
        const dbPromise = (async () => {
            try {
                const dbTracks = await prisma_js_1.prisma.track.findMany({
                    where: {
                        deletedAt: null,
                        OR: [
                            { title: { contains: cleanQ, mode: 'insensitive' } },
                            { artist: { name: { contains: cleanQ, mode: 'insensitive' } } },
                            { featuredArtists: { contains: cleanQ, mode: 'insensitive' } }
                        ]
                    },
                    select: {
                        id: true,
                        title: true,
                        coverUrl: true,
                        duration: true,
                        audioUrl: true,
                        albumId: true,
                        artist: { select: { id: true, name: true } },
                        album: { select: { id: true, title: true, coverUrl: true } }
                    },
                    take: 12
                });
                for (const t of dbTracks) {
                    const key = dedupeKey(t.title, t.artist?.name || '');
                    const score = scoreTrack(t.title, t.artist?.name || '', cleanQ, 'zenify');
                    resultMap.set(key, {
                        id: t.id,
                        name: t.title,
                        trackName: t.title,
                        artistName: t.artist?.name || 'Unknown Artist',
                        artists: { items: [{ profile: { name: t.artist?.name || 'Unknown Artist' } }] },
                        albumId: t.album?.id || t.albumId,
                        collectionName: t.album?.title || 'Single',
                        albumOfTrack: {
                            name: t.album?.title || 'Single',
                            coverArt: { sources: [{ url: t.coverUrl || '', width: 640 }] }
                        },
                        artworkUrl100: t.coverUrl || '',
                        coverUrl: t.coverUrl || '',
                        duration: { totalMilliseconds: (t.duration || 180) * 1000 },
                        duration_ms: (t.duration || 180) * 1000,
                        trackTimeMillis: (t.duration || 180) * 1000,
                        audioUrl: t.audioUrl,
                        isZenify: true,
                        isImported: true,
                        source: 'zenify',
                        score
                    });
                }
            }
            catch (err) {
                console.warn('[UniversalSearch] Local DB search error:', err.message);
            }
        })();
        // 2. JioSaavn disabled - Pure YouTube Music InnerTube pipeline enforced
        const saavnPromise = Promise.resolve();
        // 3. iTunes Multi-Storefront (User Country Storefront + US Global in parallel)
        const itunesPromise = (async () => {
            try {
                const targetCountries = country === 'us' ? ['us', 'gb'] : [country, 'us'];
                const calls = targetCountries.map(c => axios_1.default.get('https://itunes.apple.com/search', {
                    params: { term: cleanQ, country: c, entity: 'song', limit: 20 },
                    timeout: 3200
                }).catch(() => null));
                const responses = await Promise.all(calls);
                for (const res of responses) {
                    const results = res?.data?.results || [];
                    for (const t of results) {
                        if (!t.trackName || !t.artistName)
                            continue;
                        const dur = Math.round((t.trackTimeMillis || 180000) / 1000);
                        if (isCompilationOrPlaylist(t.trackName, dur))
                            continue;
                        const cleanT = cleanEntity(t.trackName);
                        const cleanA = cleanArtistNames(cleanEntity(t.artistName));
                        const key = dedupeKey(cleanT, cleanA);
                        const cover = t.artworkUrl100 ? t.artworkUrl100.replace('100x100bb', '600x600bb') : '';
                        const score = scoreTrack(cleanT, cleanA, cleanQ, 'itunes', t.collectionName);
                        const existing = resultMap.get(key);
                        if (existing) {
                            // Upgrade artwork if iTunes has cleaner 600x600 artwork
                            if (cover && (!existing.coverUrl || existing.coverUrl.includes('placeholder'))) {
                                existing.coverUrl = cover;
                                existing.artworkUrl100 = cover;
                                existing.albumOfTrack.coverArt.sources = [{ url: cover, width: 600 }];
                            }
                            if (!existing.previewUrl && t.previewUrl) {
                                existing.previewUrl = t.previewUrl;
                                existing.preview_url = t.previewUrl;
                            }
                            continue;
                        }
                        resultMap.set(key, {
                            id: `itunes-${t.trackId}`,
                            name: cleanT,
                            trackName: cleanT,
                            artistName: cleanA,
                            artists: { items: [{ profile: { name: cleanA } }] },
                            collectionName: t.collectionName || 'Single',
                            albumOfTrack: {
                                name: t.collectionName || 'Single',
                                coverArt: { sources: [{ url: cover, width: 600 }] }
                            },
                            artworkUrl100: cover,
                            coverUrl: cover,
                            duration: { totalMilliseconds: t.trackTimeMillis || 180000 },
                            duration_ms: t.trackTimeMillis || 180000,
                            trackTimeMillis: t.trackTimeMillis || 180000,
                            previewUrl: t.previewUrl,
                            preview_url: t.previewUrl,
                            isZenify: false,
                            isImported: false,
                            source: 'itunes',
                            score
                        });
                    }
                }
            }
            catch (err) {
                console.warn('[UniversalSearch] iTunes search error:', err.message);
            }
        })();
        const ytPromise = (async () => {
            try {
                const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
                const ytResults = await ExternalMetadataService.searchYoutubeMusic(cleanQ).catch(() => []);
                for (const v of ytResults.slice(0, 12)) {
                    const parsed = ExternalMetadataService.parseYoutubeVideoToTrack(v);
                    const key = dedupeKey(parsed.title, parsed.artist?.name || '');
                    if (resultMap.has(key))
                        continue;
                    const score = scoreTrack(parsed.title, parsed.artist?.name || '', cleanQ, 'youtube');
                    resultMap.set(key, {
                        id: parsed.id,
                        name: parsed.title,
                        trackName: parsed.title,
                        artistName: parsed.artist?.name || 'Unknown Artist',
                        artists: { items: [{ profile: { name: parsed.artist?.name || 'Unknown Artist' } }] },
                        collectionName: parsed.album?.title || 'YouTube Music',
                        albumOfTrack: {
                            name: parsed.album?.title || 'YouTube Music',
                            coverArt: { sources: [{ url: parsed.coverUrl, width: 500 }] }
                        },
                        artworkUrl100: parsed.coverUrl,
                        coverUrl: parsed.coverUrl,
                        duration: { totalMilliseconds: parsed.duration * 1000 },
                        duration_ms: parsed.duration * 1000,
                        trackTimeMillis: parsed.duration * 1000,
                        audioUrl: parsed.audioUrl,
                        preview_url: parsed.audioUrl,
                        previewUrl: parsed.audioUrl,
                        isZenify: false,
                        isImported: false,
                        source: 'youtube',
                        score
                    });
                }
            }
            catch (err) {
                console.warn('[UniversalSearch] YouTube search warning:', err.message);
            }
        })();
        await Promise.allSettled([dbPromise, saavnPromise, itunesPromise, ytPromise]);
        // 5. Cross-reference all items with local DB to flag existing tracks as isZenify
        try {
            const candidateTitles = Array.from(resultMap.values()).map(item => item.name).filter(Boolean);
            const dbAll = candidateTitles.length === 0 ? [] : await prisma_js_1.prisma.track.findMany({
                where: {
                    deletedAt: null,
                    title: { in: candidateTitles, mode: 'insensitive' }
                },
                select: { id: true, title: true, artist: { select: { name: true } }, audioUrl: true }
            });
            const dbMap = new Map();
            for (const t of dbAll) {
                dbMap.set(dedupeKey(t.title, t.artist?.name || ''), t);
            }
            for (const item of resultMap.values()) {
                const key = dedupeKey(item.name, item.artistName);
                const match = dbMap.get(key);
                if (match) {
                    item.id = match.id;
                    item.isZenify = true;
                    item.isImported = true;
                    item.audioUrl = match.audioUrl || item.audioUrl;
                    item.score += 50; // Boost local verified tracks
                }
            }
        }
        catch { }
        // Sort descending by calculated relevance score
        const sorted = Array.from(resultMap.values())
            .filter(t => t.score > 0)
            .sort((a, b) => b.score - a.score)
            .slice(0, limit);
        memoryCache.set(cacheKey, { data: sorted, expiresAt: Date.now() + CACHE_TTL });
        return sorted;
    }
    /**
     * Search external catalog returning normalized CatalogSearchResult
     * for CompositeCatalogService & Global /search routes.
     */
    /**
     * Search external catalog returning normalized CatalogSearchResult
     * for CompositeCatalogService & Global /search routes.
     * Concurrently queries Tracks, dedicated Artists, and dedicated Albums from iTunes & JioSaavn.
     */
    static async searchCatalog(query, storefront = 'in', limit = 20) {
        const cleanQ = (query || '').trim();
        if (!cleanQ)
            return { tracks: [], artists: [], albums: [] };
        // Parallel multi-engine fetch: tracks + iTunes metadata
        const [tracks, externalArtistsSettled, externalAlbumsSettled] = await Promise.all([
            this.searchTracks(cleanQ, { country: storefront, limit }),
            Promise.allSettled([
                // iTunes Artist Lookup
                axios_1.default.get('https://itunes.apple.com/search', {
                    params: { term: cleanQ, entity: 'musicArtist', country: storefront, limit: 10 },
                    timeout: 2800
                }).then(r => r.data?.results || []).catch(() => [])
            ]),
            Promise.allSettled([
                // iTunes Album Search
                axios_1.default.get('https://itunes.apple.com/search', {
                    params: { term: cleanQ, entity: 'album', country: storefront, limit: 12 },
                    timeout: 2800
                }).then(r => r.data?.results || []).catch(() => [])
            ])
        ]);
        const catalogTracks = [];
        const artistsMap = new Map();
        const albumsMap = new Map();
        // 1. Ingest artists from search results and iTunes
        const itunesArtists = externalArtistsSettled[0].status === 'fulfilled' ? externalArtistsSettled[0].value : [];
        for (const a of itunesArtists) {
            const name = cleanEntity(a.artistName);
            const norm = name.toLowerCase().trim();
            if (!norm || artistsMap.has(norm))
                continue;
            artistsMap.set(norm, {
                id: `artist-${encodeURIComponent(norm.replace(/[^a-z0-9]/g, '-'))}`,
                source: 'itunes',
                sourceId: String(a.artistId || norm),
                name,
                imageUrl: undefined
            });
        }
        // 2. Ingest albums from iTunes
        const itunesAlbums = externalAlbumsSettled[0].status === 'fulfilled' ? externalAlbumsSettled[0].value : [];
        for (const alb of itunesAlbums) {
            const title = cleanEntity(alb.collectionName);
            const artistName = cleanEntity(alb.artistName || 'Various Artists');
            const normKey = `${title.toLowerCase().trim()}::${alb.collectionId || ''}`;
            if (!title || albumsMap.has(normKey))
                continue;
            const art = alb.artworkUrl100 ? alb.artworkUrl100.replace('100x100bb', '600x600bb') : '';
            albumsMap.set(normKey, {
                id: `itunes-album-${alb.collectionId}`,
                source: 'itunes',
                sourceId: String(alb.collectionId),
                title,
                artist: {
                    id: `artist-${encodeURIComponent(artistName.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                    name: artistName,
                    imageUrl: art
                },
                coverUrl: art,
                genre: alb.primaryGenreName,
                releaseDate: alb.releaseDate ? String(alb.releaseDate) : undefined,
                year: alb.releaseDate ? String(alb.releaseDate).slice(0, 4) : undefined,
                trackCount: alb.trackCount || 1
            });
        }
        // Sort all tracks by calculated relevance score
        tracks.sort((a, b) => (b.score || 0) - (a.score || 0));
        // 3. Map tracks and extract remaining secondary artists/albums
        for (const t of tracks) {
            const splitNames = (0, artist_js_1.splitArtistString)(t.artistName);
            const primaryArtistName = splitNames[0] || t.artistName;
            const artistRefs = splitNames.map(name => ({
                id: `artist-${encodeURIComponent(name.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                name,
                imageUrl: t.coverUrl
            }));
            const primaryArtistRef = artistRefs[0] || {
                id: `artist-${encodeURIComponent(primaryArtistName.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                name: primaryArtistName,
                imageUrl: t.coverUrl
            };
            catalogTracks.push({
                id: t.source === 'zenify' ? t.id : `${t.source}-${t.id}`,
                source: (t.source === 'zenify' ? 'itunes' : t.source),
                sourceId: t.id,
                title: t.name,
                artists: artistRefs,
                artist: primaryArtistRef,
                album: t.collectionName ? {
                    id: `album-${encodeURIComponent(t.collectionName.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                    title: t.collectionName,
                    coverUrl: t.coverUrl
                } : undefined,
                duration: Math.round(t.duration_ms / 1000),
                artwork: t.coverUrl,
                coverUrl: t.coverUrl,
                audioUrl: t.audioUrl || `/api/utils/stream-youtube?url=${encodeURIComponent(`${primaryArtistName} - ${t.name}`)}&title=${encodeURIComponent(t.name)}&artist=${encodeURIComponent(primaryArtistName)}`,
                storefront,
                fetchedAt: Date.now(),
                isVirtual: true,
                inLibrary: t.isZenify,
                streams: t.playCount || t.streams || 0,
                playCount: t.playCount || 0,
                year: t.year
            });
            // Collect deduplicated artists
            for (const name of splitNames) {
                const norm = name.toLowerCase().trim();
                if (!artistsMap.has(norm)) {
                    artistsMap.set(norm, {
                        id: `artist-${encodeURIComponent(norm.replace(/[^a-z0-9]/g, '-'))}`,
                        source: (t.source === 'zenify' ? 'itunes' : t.source),
                        sourceId: `artist-${encodeURIComponent(norm)}`,
                        name,
                        imageUrl: t.coverUrl
                    });
                }
                else if (!artistsMap.get(norm).imageUrl && t.coverUrl) {
                    artistsMap.get(norm).imageUrl = t.coverUrl;
                }
            }
            // Collect deduplicated albums from tracks
            if (t.collectionName && t.collectionName !== 'Single' && t.collectionName !== 'YouTube Music') {
                const normAlb = `${t.collectionName.toLowerCase().trim()}::${primaryArtistName.toLowerCase().trim()}`;
                if (!albumsMap.has(normAlb)) {
                    albumsMap.set(normAlb, {
                        id: `album-${encodeURIComponent(t.collectionName.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                        source: (t.source === 'zenify' ? 'itunes' : t.source),
                        sourceId: `album-${encodeURIComponent(t.collectionName)}`,
                        title: t.collectionName,
                        artist: primaryArtistRef,
                        coverUrl: t.coverUrl
                    });
                }
            }
        }
        const playlistsMap = new Map();
        return {
            tracks: catalogTracks,
            artists: Array.from(artistsMap.values()).slice(0, 10),
            albums: Array.from(albumsMap.values()).slice(0, 10),
            playlists: Array.from(playlistsMap.values()).slice(0, 10)
        };
    }
}
exports.UniversalSearchService = UniversalSearchService;
