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
Object.defineProperty(exports, "__esModule", { value: true });
exports.clearSearchCache = clearSearchCache;
exports.searchRoutes = searchRoutes;
const prisma_1 = require("../utils/prisma");
const zod_1 = require("zod");
const ai_search_service_1 = require("../services/ai-search.service");
const catalog_provider_service_1 = require("../services/catalog-provider.service");
const artist_1 = require("../utils/artist");
const universal_search_service_1 = require("../services/universal-search.service");
const innertube_artwork_1 = require("../utils/innertube-artwork");
const web_search_1 = require("./web-search");
const searchSchema = zod_1.z.object({
    q: zod_1.z.string().min(1),
    limit: zod_1.z.coerce.number().default(16),
    source: zod_1.z.enum(['all', 'youtube', 'jiosaavn']).optional().default('all'),
});
const autocompleteSchema = zod_1.z.object({
    q: zod_1.z.string().min(2),
});
const searchCache = new Map();
function clearSearchCache() {
    searchCache.clear();
}
const SEARCH_CACHE_TTL = 5 * 60 * 1000; // 5 min cache
const COUNTRY_MAP = {
    india: 'in', in: 'in',
    'united states': 'us', us: 'us', usa: 'us',
    'united kingdom': 'gb', uk: 'gb', gb: 'gb'
};
/**
 * Calculates accurate relevance score for music search ranking
 */
/**
 * Calculates Levenshtein string similarity ratio between 0.0 and 1.0
 */
function stringSimilarity(s1, s2) {
    if (s1 === s2)
        return 1.0;
    if (!s1 || !s2)
        return 0;
    const l1 = s1.length;
    const l2 = s2.length;
    const maxLen = Math.max(l1, l2);
    if (maxLen === 0)
        return 1.0;
    if (Math.abs(l1 - l2) / maxLen > 0.5)
        return 0;
    const row = [];
    for (let j = 0; j <= l2; j++)
        row[j] = j;
    for (let i = 1; i <= l1; i++) {
        let prev = i;
        for (let j = 1; j <= l2; j++) {
            let val;
            if (s1.charAt(i - 1) === s2.charAt(j - 1)) {
                val = row[j - 1];
            }
            else {
                val = Math.min(row[j - 1] + 1, prev + 1, row[j] + 1);
            }
            row[j - 1] = prev;
            prev = val;
        }
        row[l2] = prev;
    }
    return (maxLen - row[l2]) / maxLen;
}
function getBaseTitle(title) {
    return (title || '')
        .replace(/\(.*?\)|\[.*?\]/g, '')
        .split(/[-–—]/)[0]
        .trim();
}
function scoreItem(targetName, query, type, popularity = 0, isLocal = false, albumTitle, year) {
    const t = targetName.toLowerCase().trim();
    const norm = (s = '') => s.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
        .replace(/\(.*?\)|\[.*?\]/g, ' ')
        .replace(/[^a-z0-9\u0900-\u0D7F\s]/g, ' ')
        .replace(/\s+/g, ' ').trim();
    const baseT = getBaseTitle(t).toLowerCase().trim();
    const q = query.toLowerCase().trim();
    const qNorm = norm(query);
    const tNorm = norm(targetName);
    let score = 0;
    const tWords = t.split(/[\s\-&,/]+/).filter(Boolean);
    const qWords = q.split(/[\s\-&,/]+/).filter(Boolean);
    const allTInQ = tWords.length > 0 && tWords.every(tw => q.includes(tw));
    const allQInT = qWords.length > 0 && qWords.every(qw => t.includes(qw));
    if (tNorm === qNorm || t === q || (type === 'track' && baseT === q)) {
        score += 350; // Exact match (Tier 0)
    }
    else if (tNorm.startsWith(qNorm + ' ') || t.startsWith(q) || (type === 'track' && baseT.startsWith(q))) {
        score += 240; // Starts with query (Tier 1)
    }
    else if (allQInT) {
        score += 160; // All query words match target (e.g. "anirudh ravi" in "Anirudh Ravichander")
    }
    else if (allTInQ) {
        score += 140; // Target is fully contained in query (e.g. "Anirudh Ravichander" in "Anirudh Ravichander songs")
    }
    else if (t.split(/[\s\-&,/]+/).some(word => word.startsWith(q))) {
        score += 120; // Word start match
    }
    else if (tNorm.includes(qNorm) || t.includes(q)) {
        score += 110; // Substring match (Tier 2)
    }
    else if (q.includes(t)) {
        score += 70; // Query contains target
    }
    else if (qWords.some(qw => qw.length > 2 && tWords.some(tw => tw.startsWith(qw) || qw.startsWith(tw)))) {
        score += 45; // Partial token overlap
    }
    else {
        // Check fuzzy similarity across tokens & full string
        let maxFuzzy = 0;
        for (const qw of qWords) {
            for (const tw of tWords) {
                if (qw.length >= 3 && tw.length >= 3) {
                    const sim = stringSimilarity(qw, tw);
                    if (sim > maxFuzzy)
                        maxFuzzy = sim;
                }
            }
        }
        const overallSim = stringSimilarity(t, q);
        if (overallSim > maxFuzzy)
            maxFuzzy = overallSim;
        if (maxFuzzy >= 0.75) {
            score += Math.round(180 * maxFuzzy);
        }
        else if (maxFuzzy >= 0.55) {
            score += Math.round(100 * maxFuzzy);
        }
        else {
            // Reject random noise entities that have no relation to the query,
            // UNLESS this is a track whose album name directly matches the search query (e.g. movie OST)
            if (type === 'track' && albumTitle && (albumTitle.toLowerCase().includes(q) || q.includes(albumTitle.toLowerCase()))) {
                score += 80;
            }
            else {
                return 0;
            }
        }
    }
    // Sequel & Part Number Strict Verification (e.g. Jailer 1 vs Jailer 2)
    const queryTag = (0, universal_search_service_1.extractSequelTag)(q);
    const targetTag = (0, universal_search_service_1.extractSequelTag)(`${t} ${albumTitle || ''}`);
    if (queryTag && targetTag) {
        if (queryTag === targetTag) {
            score += 150;
        }
        else {
            score -= 300;
        }
    }
    else if (!queryTag && targetTag) {
        score -= 80;
    }
    // Filter compilations/jukeboxes from top tracks
    if (type === 'track' && (0, universal_search_service_1.isCompilationOrPlaylist)(t, 0)) {
        score -= 160;
    }
    // Local verified items play immediately
    if (isLocal)
        score += 40;
    // Type Intent Boosts:
    if (type === 'artist') {
        if (t === q || t.startsWith(q) || q.startsWith(t)) {
            score += 70; // Direct artist intent bonus
        }
        // High-impact artist popularity weighting
        if (popularity >= 50000) {
            score += 150; // Major verified artist (Anirudh, AR Rahman, Arijit Singh, Ed Sheeran)
        }
        else if (popularity >= 5000) {
            score += 100;
        }
        else if (popularity >= 500) {
            score += 50;
        }
        else if (popularity <= 20 && !isLocal) {
            // Severe demotion for 0-follower random entity submissions (e.g. artist registered as 'Shape of You' or 'Hukum')
            const matchesQuery = t === q || t.startsWith(q) || q.startsWith(t) || stringSimilarity(t, q) >= 0.75;
            if (!matchesQuery) {
                score -= 250;
            }
        }
    }
    else if (type === 'album') {
        score += 35;
        if (year) {
            if (year >= 2025)
                score += 35;
            else if (year >= 2024)
                score += 25;
            else if (year >= 2022)
                score += 10;
        }
    }
    else if (type === 'track') {
        // Album / Movie Name match bonus (only when track title itself is not already an exact match)
        if (albumTitle && tNorm !== qNorm && t !== q) {
            const albLower = albumTitle.toLowerCase().trim();
            if (albLower === q || albLower === `${q} (original motion picture soundtrack)`) {
                score += 250;
            }
            else if (albLower.startsWith(q) || q.startsWith(albLower)) {
                score += 260;
            }
            else if (albLower.includes(q)) {
                score += 170;
            }
        }
        // Popularity weighting for tracks (Logarithmic Spotify/JioSaavn scale)
        if (popularity > 0) {
            score += Math.min(Math.round(Math.log10(popularity) * 45), 340);
        }
        else if (!isLocal) {
            score -= 150; // Heavily demote 0-stream obscure noise
        }
        if (year && popularity >= 5000) {
            if (year >= 2025)
                score += 30;
            else if (year >= 2024)
                score += 20;
            else if (year >= 2022)
                score += 10;
        }
        // Penalize cover / remix / karaoke versions unless query explicitly includes those words
        const isThemeOrBgm = /\b(theme|bgm|score|soundtrack|ost)\b/i.test(t);
        const isDerivative = /\b(remix|cover|karaoke|acoustic|slowed|reverb|instrumental|lofi|ringtone|carnatic mix|tribute|piano cover|guitar cover|sped up|chipmunk|8d audio|mashup|nightcore|piano version)\b/i.test(`${t} ${albumTitle || ''}`);
        const wantsDerivative = /\b(remix|cover|karaoke|acoustic|slowed|reverb|instrumental|lofi|ringtone|theme|bgm|score|soundtrack|ost|tribute)\b/i.test(q);
        if (isDerivative && !wantsDerivative && !isThemeOrBgm) {
            score -= 420;
        }
    }
    else if (type === 'playlist') {
        score += 15;
    }
    return Math.max(0, score);
}
async function searchRoutes(server) {
    (0, web_search_1.registerWebSearch)(server);
    const runYoutubeSearch = async (cleanQ) => {
        const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
        const ytRaw = await ExternalMetadataService.searchYoutubeMusic(cleanQ);
        const tracks = ytRaw.map((item) => {
            const videoId = item.videoId || item.id?.replace(/^yt-/, '');
            const artistName = item.artist?.name || item.artist || 'YouTube Artist';
            const cover = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(item.thumbnail || item.coverUrl, {
                videoId,
                kind: item.isVideo ? 'video' : 'song'
            });
            const title = item.title || 'YouTube Track';
            const streamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${title}`)}&trackId=yt-${videoId}&title=${encodeURIComponent(title)}&artist=${encodeURIComponent(artistName)}`;
            return {
                id: `yt-${videoId}`,
                title,
                artist: { id: '', name: typeof artistName === 'string' ? artistName.trim() : 'YouTube Artist' },
                album: { id: `yt-alb-${videoId}`, title: item.album?.title || item.album || 'YouTube Music', coverUrl: cover },
                coverUrl: cover,
                audioUrl: streamUrl,
                duration: item.duration || 210,
                source: 'youtube'
            };
        });
        const artistMap = new Map();
        for (const t of tracks) {
            const aName = t.artist.name;
            if (aName && aName !== 'YouTube Artist' && !artistMap.has(aName.toLowerCase())) {
                artistMap.set(aName.toLowerCase(), {
                    id: `yt-art-${encodeURIComponent(aName)}`,
                    name: aName,
                    imageUrl: t.coverUrl,
                    source: 'youtube'
                });
            }
        }
        const albumMap = new Map();
        for (const t of tracks) {
            const albTitle = t.album.title;
            if (albTitle && albTitle !== 'Single' && albTitle !== 'YouTube Music' && !albumMap.has(albTitle.toLowerCase())) {
                albumMap.set(albTitle.toLowerCase(), {
                    id: t.album.id,
                    title: albTitle,
                    coverUrl: t.coverUrl,
                    artist: t.artist.name,
                    source: 'youtube'
                });
            }
        }
        const topResult = tracks.length > 0 ? { item: tracks[0], type: 'track' } : null;
        return {
            topResult,
            tracks,
            artists: Array.from(artistMap.values()).slice(0, 8),
            albums: Array.from(albumMap.values()).slice(0, 8),
            playlists: [],
            otherVersions: []
        };
    };
    /**
     * 1. ULTRA-FAST HIGH-ACCURACY GLOBAL SEARCH
     * Runs Local PostgreSQL Indexed DB Search concurrently with External Catalog Search.
     * Prioritizes Exact/Prefix Matches, Artists > Albums > Tracks, and suppresses lag.
     */
    server.get('/', {
        schema: { querystring: searchSchema }
    }, async (req, reply) => {
        const startTime = Date.now();
        const { q, limit, source } = req.query;
        const cleanQ = q.trim();
        if (!cleanQ) {
            return reply.send({
                topResult: null,
                tracks: [],
                artists: [],
                albums: [],
                playlists: [],
                otherVersions: []
            });
        }
        if (source === 'youtube') {
            try {
                const payload = await runYoutubeSearch(cleanQ);
                return reply.send(payload);
            }
            catch (err) {
                server.log.warn(`[Search] YouTube direct search error: ${err.message}`);
                return reply.status(500).send({ error: 'Failed to search YouTube Music', tracks: [] });
            }
        }
        // 1. Resolve User ID, Language Weights & Storefront (Per-User Personalization)
        let userId = null;
        let userLangWeights = {};
        let userLanguages = [];
        let userFavArtists = [];
        let userGenres = [];
        let storefront = 'in';
        try {
            if (req.headers.authorization) {
                try {
                    const decoded = await req.jwtVerify();
                    userId = decoded?.id || null;
                }
                catch { }
            }
            else if (req.cookies?.accessToken) {
                try {
                    const decoded = server.jwt.verify(req.cookies.accessToken);
                    userId = decoded?.id || null;
                }
                catch { }
            }
            if (userId) {
                const [user, profile, preferences] = await Promise.all([
                    prisma_1.prisma.user.findUnique({ where: { id: userId }, select: { country: true } }),
                    prisma_1.prisma.userInterestProfile.findUnique({ where: { userId } }),
                    prisma_1.prisma.userPreferences.findUnique({ where: { userId } })
                ]);
                if (user?.country) {
                    storefront = COUNTRY_MAP[user.country.toLowerCase().trim()] || 'in';
                }
                if (preferences?.languages && Array.isArray(preferences.languages)) {
                    userLanguages = preferences.languages.map(l => l.toLowerCase().trim()).filter(Boolean);
                }
                if (preferences?.favoriteArtists) {
                    if (Array.isArray(preferences.favoriteArtists)) {
                        userFavArtists = preferences.favoriteArtists.map((a) => typeof a === 'string' ? a.toLowerCase().trim() : (a.name || '').toLowerCase().trim()).filter(Boolean);
                    }
                }
                if (preferences?.preferredGenres && Array.isArray(preferences.preferredGenres)) {
                    userGenres = preferences.preferredGenres.map(g => g.toLowerCase().trim()).filter(Boolean);
                }
                if (profile?.languageWeights && Object.keys(profile.languageWeights).length > 0) {
                    userLangWeights = profile.languageWeights;
                }
                else if (userLanguages.length > 0) {
                    userLanguages.forEach((l, idx) => {
                        userLangWeights[l] = Math.max(0.1, 1.0 - idx * 0.2);
                    });
                }
            }
        }
        catch { }
        const paramLang = (req.query.language || req.headers['x-user-language'] || '').toLowerCase().trim();
        if (paramLang && !userLanguages.includes(paramLang)) {
            userLanguages.unshift(paramLang);
        }
        const cacheKey = `search:${cleanQ.toLowerCase()}:${limit}:${storefront}:${userId || 'anon'}:${userLanguages.join('_')}`;
        const cached = searchCache.get(cacheKey);
        if (cached && cached.expires > Date.now()) {
            return reply.send(cached.data);
        }
        try {
            // 2. PARALLEL EXECUTION: Local Database Search + External Catalog Search (with strict 750ms race timeout)
            const localDbPromise = Promise.all([
                // A. Artists in DB
                prisma_1.prisma.artist.findMany({
                    where: { name: { contains: cleanQ, mode: 'insensitive' } },
                    take: 12,
                    include: {
                        _count: { select: { tracks: true, albums: true } }
                    }
                }),
                // B. Albums in DB
                prisma_1.prisma.album.findMany({
                    where: { title: { contains: cleanQ, mode: 'insensitive' } },
                    take: 12,
                    include: {
                        artist: true,
                        _count: { select: { tracks: true } }
                    }
                }),
                // C. Tracks in DB
                prisma_1.prisma.track.findMany({
                    where: {
                        deletedAt: null,
                        OR: [
                            { title: { contains: cleanQ, mode: 'insensitive' } },
                            { featuredArtists: { contains: cleanQ, mode: 'insensitive' } },
                            { artist: { name: { contains: cleanQ, mode: 'insensitive' } } },
                            { album: { title: { contains: cleanQ, mode: 'insensitive' } } }
                        ]
                    },
                    take: 32,
                    include: {
                        artist: true,
                        album: true
                    },
                    orderBy: { streams: 'desc' }
                }),
                // D. Playlists in DB
                prisma_1.prisma.playlist.findMany({
                    where: {
                        isPublic: true,
                        name: { contains: cleanQ, mode: 'insensitive' }
                    },
                    take: 10,
                    include: {
                        user: { select: { id: true, name: true, username: true } },
                        _count: { select: { tracks: true } }
                    }
                })
            ]).catch(err => {
                server.log.warn(`[Search] Local DB search warning: ${err.message}`);
                return [[], [], [], []];
            });
            // External catalog search (capped at 9000ms so cold external queries never drop valid catalog tracks)
            const catalogPromise = Promise.race([
                catalog_provider_service_1.CompositeCatalogService.search(cleanQ, storefront, limit),
                new Promise((_, reject) => setTimeout(() => reject(new Error('catalog_timeout')), 9000))
            ]).catch(() => ({ tracks: [], artists: [], albums: [] }));
            const [[dbArtists, dbAlbums, dbTracks, dbPlaylists], catalogResult] = await Promise.all([
                localDbPromise,
                catalogPromise
            ]);
            // 3. MERGE & DEDUPLICATE ARTISTS (Individual canonical entities, zero combined strings)
            const artistsMap = new Map();
            for (const a of dbArtists) {
                if ((0, artist_1.isFakeOrNumericArtistName)(a.name))
                    continue;
                const individualNames = (0, artist_1.splitArtistString)(a.name);
                for (const singleName of individualNames) {
                    if ((0, artist_1.isFakeOrNumericArtistName)(singleName))
                        continue;
                    const norm = singleName.toLowerCase().trim();
                    const score = scoreItem(singleName, cleanQ, 'artist', a.follower_count || 0, true);
                    if (score <= 0)
                        continue; // STRICT REJECTION: Must actually match the search query!
                    if (!artistsMap.has(norm) || (artistsMap.get(norm).score < score)) {
                        artistsMap.set(norm, {
                            id: a.name.toLowerCase().trim() === norm ? a.id : `artist-${encodeURIComponent(norm.replace(/[^a-z0-9]/g, '-'))}`,
                            name: singleName,
                            imageUrl: a.imageUrl,
                            coverUrl: a.coverUrl,
                            follower_count: a.follower_count || 0,
                            trackCount: a._count?.tracks || 0,
                            isArtist: true,
                            type: 'artist',
                            isLocal: true,
                            score
                        });
                    }
                }
            }
            for (const ca of (catalogResult.artists || [])) {
                if ((0, artist_1.isFakeOrNumericArtistName)(ca.name))
                    continue;
                const individualNames = (0, artist_1.splitArtistString)(ca.name);
                for (const singleName of individualNames) {
                    if ((0, artist_1.isFakeOrNumericArtistName)(singleName))
                        continue;
                    const norm = singleName.toLowerCase().trim();
                    const pop = ca.follower_count || 0;
                    const score = scoreItem(singleName, cleanQ, 'artist', pop, false);
                    if (score <= 0)
                        continue; // STRICT REJECTION: Must actually match the search query!
                    if (!artistsMap.has(norm) || (artistsMap.get(norm).score < score)) {
                        artistsMap.set(norm, {
                            id: ca.id && !ca.id.startsWith('itunes-artist-') && !/^\d+$/.test(ca.id) ? ca.id : `artist-${encodeURIComponent(norm.replace(/[^a-z0-9]/g, '-'))}`,
                            name: singleName,
                            imageUrl: ca.imageUrl,
                            coverUrl: ca.imageUrl,
                            follower_count: pop,
                            isArtist: true,
                            type: 'artist',
                            isLocal: false,
                            score
                        });
                    }
                }
            }
            const rankedArtists = Array.from(artistsMap.values()).sort((a, b) => b.score - a.score);
            // 4. MERGE & DEDUPLICATE ALBUMS (Preserve distinct multi-language editions)
            const albumsMap = new Map();
            for (const alb of dbAlbums) {
                const norm = `${alb.id}::${alb.title.toLowerCase().trim()}::${(alb.artist?.name || '').toLowerCase().trim()}`;
                const score = scoreItem(alb.title, cleanQ, 'album', alb._count?.tracks || 0, true);
                if (score <= 0)
                    continue;
                albumsMap.set(norm, {
                    id: alb.id,
                    title: alb.title,
                    coverUrl: alb.coverUrl,
                    artistId: alb.artistId,
                    artist: alb.artist,
                    trackCount: alb._count?.tracks || 0,
                    releaseDate: alb.releaseDate,
                    year: alb.releaseDate ? String(alb.releaseDate).slice(0, 4) : undefined,
                    isAlbum: true,
                    type: 'album',
                    isLocal: true,
                    score
                });
            }
            for (const calb of (catalogResult.albums || [])) {
                const cleanArtist = (0, artist_1.cleanArtistNames)(calb.artist?.name || '');
                if ((0, artist_1.isFakeOrNumericArtistName)(cleanArtist))
                    continue;
                const norm = `${calb.id}::${calb.title.toLowerCase().trim()}::${cleanArtist.toLowerCase().trim()}`;
                if (!albumsMap.has(norm)) {
                    const albYear = calb.year ? parseInt(String(calb.year), 10) : (calb.releaseDate ? parseInt(calb.releaseDate.slice(0, 4), 10) : 0);
                    const titleScore = scoreItem(calb.title, cleanQ, 'album', calb.trackCount || 0, false, undefined, albYear);
                    let artistScore = 0;
                    if (cleanArtist) {
                        const cLow = cleanArtist.toLowerCase();
                        const qLow = cleanQ.toLowerCase();
                        if (cLow === qLow || cLow.startsWith(qLow) || qLow.startsWith(cLow) || stringSimilarity(cLow, qLow) >= 0.75) {
                            artistScore = 200 + (calb.trackCount || 0) * 2;
                        }
                        else if (cLow.includes(qLow) || qLow.includes(cLow)) {
                            artistScore = 150;
                        }
                    }
                    const score = Math.max(titleScore, artistScore);
                    if (score <= 0)
                        continue;
                    albumsMap.set(norm, {
                        id: calb.id,
                        title: calb.title,
                        coverUrl: calb.coverUrl,
                        artistId: calb.artist?.id || (cleanArtist ? `artist-${cleanArtist.toLowerCase().replace(/[^a-z0-9]/g, '-')}` : ''),
                        artist: {
                            id: calb.artist?.id || (cleanArtist ? `artist-${cleanArtist.toLowerCase().replace(/[^a-z0-9]/g, '-')}` : ''),
                            name: cleanArtist
                        },
                        trackCount: calb.trackCount || 1,
                        releaseDate: calb.releaseDate,
                        year: calb.year || (calb.releaseDate ? String(calb.releaseDate).slice(0, 4) : undefined),
                        isAlbum: true,
                        type: 'album',
                        isLocal: false,
                        score
                    });
                }
            }
            const rankedAlbums = Array.from(albumsMap.values()).sort((a, b) => b.score - a.score);
            // 5. MERGE & DEDUPLICATE TRACKS
            const tracksMap = new Map();
            // A. Populate from DB tracks (Priority: real high-bitrate audio & library items)
            for (const t of dbTracks) {
                const cleanArtist = (0, artist_1.cleanArtistNames)(t.artist?.name || t.artistName || '');
                const norm = `${t.title.toLowerCase().trim()}::${cleanArtist.toLowerCase().trim()}`;
                const titleScore = scoreItem(t.title, cleanQ, 'track', t.streams || 0, true, t.album?.title);
                let artistScore = 0;
                if (cleanArtist) {
                    const cLow = cleanArtist.toLowerCase();
                    const qLow = cleanQ.toLowerCase();
                    if (cLow === qLow || cLow.startsWith(qLow) || qLow.startsWith(cLow) || stringSimilarity(cLow, qLow) >= 0.75) {
                        artistScore = 260 + Math.min(Math.round(Math.log10(Math.max(t.streams || 0, 1000)) * 40), 320);
                    }
                    else if (cLow.includes(qLow) || qLow.includes(cLow)) {
                        artistScore = 220 + Math.min(Math.round(Math.log10(Math.max(t.streams || 0, 1000)) * 30), 250);
                    }
                }
                const score = Math.max(titleScore, artistScore);
                tracksMap.set(norm, {
                    id: t.id,
                    title: t.title,
                    coverUrl: t.coverUrl,
                    audioUrl: t.audioUrl,
                    duration: t.duration,
                    genre: t.genre || 'Song',
                    language: t.language,
                    streams: t.streams,
                    like_count: t.like_count,
                    inLibrary: true,
                    isVirtual: false,
                    artistId: t.artistId,
                    artist: {
                        id: t.artist?.id || '',
                        name: cleanArtist,
                        imageUrl: t.artist?.imageUrl || t.coverUrl
                    },
                    featuredArtists: t.featuredArtists,
                    album: t.album,
                    type: 'track',
                    isLocal: true,
                    score
                });
            }
            // B. Supplement with External Catalog Tracks (Filter out compilations/jukeboxes)
            for (const ct of (catalogResult.tracks || [])) {
                if ((0, universal_search_service_1.isCompilationOrPlaylist)(ct.title, ct.duration))
                    continue;
                const cleanArtist = (0, artist_1.cleanArtistNames)(ct.artists?.[0]?.name || ct.artist?.name || '');
                const norm = `${ct.title.toLowerCase().trim()}::${cleanArtist.toLowerCase().trim()}`;
                if (!tracksMap.has(norm)) {
                    const trackStreams = ct.playCount || ct.streams || 0;
                    const trackYear = ct.year || 0;
                    const titleScore = scoreItem(ct.title, cleanQ, 'track', trackStreams, false, ct.album?.title, trackYear);
                    let artistScore = 0;
                    if (cleanArtist) {
                        const cLow = cleanArtist.toLowerCase();
                        const qLow = cleanQ.toLowerCase();
                        if (cLow === qLow || cLow.startsWith(qLow) || qLow.startsWith(cLow) || stringSimilarity(cLow, qLow) >= 0.75) {
                            artistScore = 260 + Math.min(Math.round(Math.log10(Math.max(trackStreams, 1000)) * 40), 320);
                        }
                        else if (cLow.includes(qLow) || qLow.includes(cLow)) {
                            artistScore = 220 + Math.min(Math.round(Math.log10(Math.max(trackStreams, 1000)) * 30), 250);
                        }
                    }
                    let albumScore = 0;
                    const albumTitle = ct.album?.title || '';
                    if (albumTitle) {
                        const aLow = albumTitle.toLowerCase();
                        const qLow = cleanQ.toLowerCase();
                        if (aLow === qLow || aLow.startsWith(qLow) || qLow.startsWith(aLow)) {
                            albumScore = 240 + Math.min(Math.round(Math.log10(Math.max(trackStreams, 1000)) * 30), 200);
                        }
                        else if (aLow.includes(qLow) || qLow.includes(aLow)) {
                            albumScore = 180;
                        }
                    }
                    const score = Math.max(titleScore, artistScore, albumScore);
                    if (score <= 0)
                        continue;
                    tracksMap.set(norm, {
                        id: ct.id,
                        catalogId: ct.id,
                        source: ct.source,
                        sourceId: ct.sourceId,
                        isrc: ct.isrc,
                        title: ct.title,
                        coverUrl: ct.coverUrl,
                        audioUrl: ct.audioUrl,
                        duration: ct.duration,
                        genre: ct.genre || 'Pop',
                        language: ct.language,
                        streams: trackStreams,
                        like_count: Math.round(trackStreams * 0.05),
                        inLibrary: false,
                        isVirtual: true,
                        artistId: ct.artists?.[0]?.id || (cleanArtist ? `artist-${cleanArtist.toLowerCase().replace(/[^a-z0-9]/g, '-')}` : ''),
                        artist: {
                            id: ct.artists?.[0]?.id || (cleanArtist ? `artist-${cleanArtist.toLowerCase().replace(/[^a-z0-9]/g, '-')}` : ''),
                            name: cleanArtist,
                            imageUrl: ct.artists?.[0]?.imageUrl || ct.coverUrl
                        },
                        album: ct.album ? {
                            id: ct.album.id,
                            title: ct.album.title,
                            coverUrl: ct.album.coverUrl || ct.coverUrl
                        } : undefined,
                        type: 'track',
                        isLocal: false,
                        year: ct.year,
                        score
                    });
                }
            }
            // C. If user query matches a prominent artist, inject their authentic iconic greatest hits!
            if (rankedArtists.length > 0) {
                const topArt = rankedArtists[0];
                const isQueryArtist = topArt && (topArt.name.toLowerCase() === cleanQ.toLowerCase() ||
                    topArt.name.toLowerCase().startsWith(cleanQ.toLowerCase()) ||
                    cleanQ.toLowerCase().startsWith(topArt.name.toLowerCase()) ||
                    stringSimilarity(topArt.name.toLowerCase(), cleanQ.toLowerCase()) >= 0.75);
                if (isQueryArtist) {
                    try {
                        const artistHits = await catalog_provider_service_1.CompositeCatalogService.getArtistTopSongs(topArt.name, storefront, 8);
                        for (const hit of artistHits) {
                            const candidate = hit.artist?.name || topArt.name;
                            const cleanArtist = (0, artist_1.cleanArtistNames)(candidate);
                            const finalArtist = (cleanArtist && cleanArtist !== 'Unknown Artist' && cleanArtist !== 'Various Artists') ? cleanArtist : topArt.name;
                            const norm = `${hit.title.toLowerCase().trim()}::${finalArtist.toLowerCase().trim()}`;
                            const playCount = hit.streams || hit.playCount || 50000000;
                            if (!tracksMap.has(norm)) {
                                tracksMap.set(norm, {
                                    id: hit.id,
                                    catalogId: hit.id,
                                    source: hit.source,
                                    sourceId: hit.sourceId,
                                    title: hit.title,
                                    coverUrl: hit.coverUrl,
                                    audioUrl: hit.audioUrl,
                                    duration: hit.duration,
                                    genre: hit.genre || 'Soundtrack',
                                    language: hit.language,
                                    streams: playCount,
                                    like_count: Math.round(playCount * 0.05),
                                    inLibrary: false,
                                    isVirtual: true,
                                    artistId: topArt.id,
                                    artist: {
                                        id: topArt.id,
                                        name: finalArtist,
                                        imageUrl: hit.coverUrl || topArt.imageUrl
                                    },
                                    album: hit.album,
                                    type: 'track',
                                    isLocal: false,
                                    year: hit.year,
                                    score: 720 // High score to guarantee famous artist tracks appear on top!
                                });
                            }
                            else {
                                const existing = tracksMap.get(norm);
                                existing.score = Math.max(existing.score, 720);
                                if (!existing.artist?.name || existing.artist.name === 'Unknown Artist') {
                                    existing.artist = { id: topArt.id, name: finalArtist, imageUrl: hit.coverUrl || topArt.imageUrl };
                                }
                            }
                        }
                    }
                    catch { }
                }
            }
            const allTracks = Array.from(tracksMap.values());
            const originals = [];
            const otherVersions = [];
            for (const item of allTracks) {
                const titleLower = item.title.toLowerCase();
                const isThemeOrBgm = /\b(theme|bgm|score|soundtrack|ost)\b/i.test(titleLower);
                const isDerivative = /\b(remix|cover|karaoke|acoustic|slowed|reverb|instrumental|lofi|ringtone|carnatic mix|tribute|piano cover|guitar cover|sped up|chipmunk|8d audio|mashup)\b|\s+x\s+/i.test(`${titleLower} ${item.album?.title || ''}`);
                const wantsDerivative = /\b(remix|cover|karaoke|acoustic|slowed|reverb|instrumental|lofi|ringtone|theme|bgm|score|soundtrack|ost|tribute)\b/i.test(cleanQ);
                // Personalized ranking priority order:
                // 1. User's selected languages
                const trackLang = (item.language || '').toLowerCase().trim();
                const artistName = (item.artist?.name || item.artistName || '').toLowerCase().trim();
                const genreName = (item.genre || '').toLowerCase().trim();
                let prefBoost = 0;
                if (userLanguages.length > 0) {
                    if (trackLang) {
                        const lIdx = userLanguages.indexOf(trackLang);
                        if (lIdx === 0)
                            prefBoost += 280; // Top selected language
                        else if (lIdx > 0)
                            prefBoost += 200; // Multi-selected language
                        else {
                            const queryHasLang = cleanQ.toLowerCase().includes(trackLang);
                            if (!queryHasLang)
                                prefBoost -= 220; // Unselected language penalty
                        }
                    }
                }
                // 2. Preferred artists
                if (userFavArtists.length > 0) {
                    if (userFavArtists.some(fa => artistName.includes(fa) || fa.includes(artistName))) {
                        prefBoost += 220;
                    }
                }
                // 5. Genre (tertiary signal only)
                if (userGenres.length > 0 && genreName) {
                    if (userGenres.some(ug => genreName.includes(ug) || ug.includes(genreName))) {
                        prefBoost += 30;
                    }
                }
                item.score = (item.score || 0) + prefBoost;
                if (isDerivative && !wantsDerivative && !isThemeOrBgm) {
                    otherVersions.push(item);
                }
                else {
                    originals.push(item);
                }
            }
            originals.sort((a, b) => b.score - a.score);
            otherVersions.sort((a, b) => b.score - a.score);
            // Apply personalized boost to artists
            for (const a of rankedArtists) {
                const aNorm = a.name.toLowerCase().trim();
                if (userFavArtists.some(fa => aNorm.includes(fa) || fa.includes(aNorm))) {
                    a.score = (a.score || 0) + 240;
                }
            }
            rankedArtists.sort((a, b) => b.score - a.score);
            // Apply personalized boost to albums
            for (const alb of rankedAlbums) {
                const albArt = (alb.artist?.name || '').toLowerCase().trim();
                let albBoost = 0;
                if (userFavArtists.some(fa => albArt.includes(fa) || fa.includes(albArt))) {
                    albBoost += 200;
                }
                if (userLanguages.length > 0 && alb.genre) {
                    const gLow = alb.genre.toLowerCase();
                    if (userLanguages.some(l => gLow.includes(l))) {
                        albBoost += 180;
                    }
                }
                alb.score = (alb.score || 0) + albBoost;
            }
            rankedAlbums.sort((a, b) => b.score - a.score);
            const rankedTracks = [...originals, ...otherVersions];
            // 6. RANK PLAYLISTS (Merge local DB playlists + external curated playlists)
            const playlistsMap = new Map();
            for (const pl of dbPlaylists) {
                if ((pl._count?.tracks || 0) <= 0)
                    continue;
                const score = scoreItem(pl.name, cleanQ, 'playlist', pl._count?.tracks || 0, true);
                if (score <= 0)
                    continue;
                playlistsMap.set(pl.name.toLowerCase().trim(), {
                    id: pl.id,
                    name: pl.name,
                    title: pl.name,
                    coverUrl: pl.coverUrl,
                    description: pl.description || `${pl._count?.tracks || 0} songs`,
                    trackCount: pl._count?.tracks || 0,
                    creator: pl.user?.name || pl.user?.username || 'Curator',
                    isPlaylist: true,
                    type: 'playlist',
                    isLocal: true,
                    score
                });
            }
            for (const cpl of (catalogResult.playlists || [])) {
                const norm = (cpl.name || cpl.title || '').toLowerCase().trim();
                if (!norm)
                    continue;
                const score = scoreItem(cpl.name || cpl.title, cleanQ, 'playlist', cpl.trackCount || 0, false);
                if (score <= 0)
                    continue;
                if (!playlistsMap.has(norm) || playlistsMap.get(norm).score < score) {
                    playlistsMap.set(norm, {
                        ...cpl,
                        score
                    });
                }
            }
            const rankedPlaylists = Array.from(playlistsMap.values()).sort((a, b) => b.score - a.score);
            // 7. TOP RESULT HERO CARD COMPUTATION
            // Spotify/Apple Music standard: Pick the entity with the highest relevance score
            const topArtist = rankedArtists[0];
            const topAlbum = rankedAlbums[0];
            const topTrack = rankedTracks[0];
            let topResult = null;
            const artistScore = topArtist ? topArtist.score : -1;
            const albumScore = topAlbum ? topAlbum.score : -1;
            const trackScore = topTrack ? topTrack.score : -1;
            const cleanQLower = cleanQ.toLowerCase();
            const isArtistIntent = topArtist && (topArtist.name.toLowerCase() === cleanQLower ||
                topArtist.name.toLowerCase().startsWith(cleanQLower) ||
                cleanQLower.startsWith(topArtist.name.toLowerCase()) ||
                stringSimilarity(topArtist.name.toLowerCase(), cleanQLower) >= 0.75);
            const isAlbumIntent = topAlbum && (topAlbum.title.toLowerCase() === cleanQLower ||
                topAlbum.title.toLowerCase().startsWith(cleanQLower) ||
                topAlbum.title.toLowerCase().includes(`(from "${cleanQLower}")`) ||
                cleanQLower.startsWith(topAlbum.title.toLowerCase()));
            // Top Result Decision:
            if (isArtistIntent) {
                topResult = { item: topArtist, type: 'artist' };
            }
            else if (isAlbumIntent && (!topTrack || albumScore >= (trackScore - 30))) {
                topResult = { item: topAlbum, type: 'album' };
            }
            else if (topTrack) {
                topResult = { item: topTrack, type: 'track' };
            }
            else if (topArtist && ((topArtist.follower_count && topArtist.follower_count > 200) || topArtist.isLocal)) {
                topResult = { item: topArtist, type: 'artist' };
            }
            else if (topAlbum) {
                topResult = { item: topAlbum, type: 'album' };
            }
            const requestedLimit = Math.max(Number(limit) || 24, 24);
            const response = {
                topResult,
                tracks: rankedTracks.slice(0, Math.max(requestedLimit, 40)),
                artists: rankedArtists.slice(0, 10),
                albums: rankedAlbums.slice(0, 10),
                playlists: rankedPlaylists.slice(0, 8),
                otherVersions: otherVersions.slice(0, 15),
                durationMs: Date.now() - startTime
            };
            if (rankedTracks.length > 0 || rankedArtists.length > 0 || rankedAlbums.length > 0) {
                searchCache.set(cacheKey, { data: response, expires: Date.now() + SEARCH_CACHE_TTL });
            }
            // Log search event asynchronously
            if (userId) {
                Promise.resolve().then(() => __importStar(require('../services/activity.service.js'))).then(({ ActivityService }) => {
                    ActivityService.logEvent(userId, 'search', { query: cleanQ, resultCount: rankedTracks.length }).catch(() => { });
                }).catch(() => { });
            }
            return reply.send(response);
        }
        catch (err) {
            server.log.error(err);
            return reply.status(500).send({ error: 'Search failed', details: err.message });
        }
    });
    /**
     * DIRECT YOUTUBE MUSIC INNERTUBE SEARCH
     * Direct high-speed YouTube Music Innertube search without server rate-limiting
     */
    server.get('/youtube', {
        schema: { querystring: searchSchema }
    }, async (req, reply) => {
        const { q } = req.query;
        const cleanQ = q.trim();
        if (!cleanQ)
            return reply.send({ topResult: null, tracks: [], artists: [], albums: [], playlists: [], otherVersions: [] });
        try {
            const payload = await runYoutubeSearch(cleanQ);
            return reply.send(payload);
        }
        catch (err) {
            server.log.warn(`[Search] YouTube direct search error: ${err.message}`);
            return reply.status(500).send({ error: 'Failed to search YouTube Music', tracks: [] });
        }
    });
    /**
     * DIRECT YOUTUBE MUSIC EXPLORE & TRENDING FEED
     */
    server.get('/youtube/trending', async (req, reply) => {
        try {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            const ytmHits = await ExternalMetadataService.searchYoutubeMusicInnertube('Trending Hits India').catch(() => []);
            const exploreTrending = await ExternalMetadataService.fetchYoutubeMusicExploreTrending().catch(() => []);
            const combined = [...ytmHits, ...exploreTrending];
            const seen = new Set();
            const tracks = [];
            for (const item of combined) {
                const videoId = item.videoId || item.id?.replace(/^yt-/, '');
                const title = item.title;
                if (!videoId || !title || seen.has(videoId))
                    continue;
                seen.add(videoId);
                const artistName = item.artist?.name || item.artist || 'YouTube Artist';
                const cover = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(item.thumbnail || item.coverUrl, {
                    videoId,
                    kind: item.isVideo ? 'video' : 'song'
                });
                const streamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${title}`)}&trackId=yt-${videoId}&title=${encodeURIComponent(title)}&artist=${encodeURIComponent(artistName)}`;
                tracks.push({
                    id: `yt-${videoId}`,
                    title: title.trim(),
                    artist: { id: '', name: typeof artistName === 'string' ? artistName.trim() : 'YouTube Artist' },
                    album: { id: `yt-alb-${videoId}`, title: item.album?.title || 'YouTube Music', coverUrl: cover },
                    coverUrl: cover,
                    audioUrl: streamUrl,
                    duration: item.duration || 210,
                    source: 'youtube'
                });
                if (tracks.length >= 25)
                    break;
            }
            return reply.send({ tracks });
        }
        catch (err) {
            server.log.warn(`[Search] YouTube trending feed error: ${err.message}`);
            return reply.send({ tracks: [] });
        }
    });
    /**
     * 2. LIVE SUGGESTIONS & SEARCH HINTS (Provider Hints, 250-300ms debounce)
     * Returns rich categorized autocomplete: Artists (with avatar), Tracks (with play trigger), Albums & Hints.
     */
    server.get('/autocomplete', {
        schema: { querystring: autocompleteSchema }
    }, async (req, reply) => {
        const { q } = req.query;
        const cleanQ = q.trim();
        try {
            const [hints, catalogResult] = await Promise.all([
                catalog_provider_service_1.CompositeCatalogService.getSearchHints(cleanQ),
                catalog_provider_service_1.CompositeCatalogService.search(cleanQ, 'in', 6).catch(() => ({ tracks: [], artists: [], albums: [] }))
            ]);
            const topArtists = (catalogResult.artists || [])
                .filter(a => !(0, artist_1.isFakeOrNumericArtistName)(a.name) && ((a.follower_count || 0) > 100 || a.name.toLowerCase().includes(cleanQ.toLowerCase()) || cleanQ.toLowerCase().includes(a.name.toLowerCase())))
                .slice(0, 2)
                .map(a => ({
                id: a.id,
                name: a.name,
                imageUrl: a.imageUrl,
                follower_count: a.follower_count,
                type: 'artist'
            }));
            const topTracks = (catalogResult.tracks || [])
                .filter(t => !/\b(karaoke|instrumental|cover|remix|slowed)\b/i.test(t.title))
                .slice(0, 4)
                .map(t => ({
                id: t.id,
                title: t.title,
                artist: t.artist?.name || t.artists?.[0]?.name || 'Artist',
                coverUrl: t.coverUrl,
                duration: t.duration,
                audioUrl: t.audioUrl,
                type: 'track'
            }));
            const topAlbums = (catalogResult.albums || [])
                .slice(0, 2)
                .map(a => ({
                id: a.id,
                title: a.title,
                artist: a.artist?.name || 'Artist',
                coverUrl: a.coverUrl,
                year: a.year,
                type: 'album'
            }));
            const formattedHints = hints.slice(0, 6).map(h => ({
                id: `hint-${encodeURIComponent(h)}`,
                title: h,
                isHint: true
            }));
            return reply.send({
                hints: formattedHints,
                artists: topArtists,
                tracks: topTracks,
                albums: topAlbums,
                legacy: formattedHints
            });
        }
        catch {
            return reply.send({ hints: [], artists: [], tracks: [], albums: [] });
        }
    });
    /**
     * 3. EMPTY STATE DISCOVER HOME (Personalized by Language & Country)
     */
    server.get('/home', async (req, reply) => {
        let storefront = 'in';
        let countryName = 'India';
        let languages = ['Tamil', 'Hindi', 'English', 'Telugu', 'Malayalam', 'Punjabi'];
        try {
            const authHeader = req.headers.authorization;
            let userId;
            if (authHeader) {
                try {
                    const decoded = server.jwt.verify(authHeader.replace('Bearer ', ''));
                    userId = decoded?.id;
                }
                catch { }
            }
            if (userId) {
                const [user, preferences] = await Promise.all([
                    prisma_1.prisma.user.findUnique({ where: { id: userId }, select: { country: true } }),
                    prisma_1.prisma.userPreferences.findUnique({ where: { userId }, select: { languages: true } })
                ]);
                if (user?.country) {
                    storefront = COUNTRY_MAP[user.country.toLowerCase().trim()] || 'in';
                    countryName = user.country;
                }
                if (preferences?.languages && preferences.languages.length > 0) {
                    languages = preferences.languages;
                }
            }
            const reqCountry = (req.headers['x-user-country'] || req.query?.country || '').trim();
            const reqLang = (req.headers['x-user-language'] || req.query?.language || '').trim();
            if (reqCountry) {
                storefront = COUNTRY_MAP[reqCountry.toLowerCase()] || storefront;
                countryName = reqCountry;
            }
            if (reqLang) {
                languages = [reqLang, ...languages.filter(l => l.toLowerCase() !== reqLang.toLowerCase())];
            }
            const charts = await catalog_provider_service_1.CompositeCatalogService.getCharts(storefront, 30);
            const trendingTracks = charts.slice(0, 12).map(t => ({
                id: t.id,
                catalogId: t.id,
                sourceId: t.sourceId,
                isrc: t.isrc,
                title: t.title,
                coverUrl: t.coverUrl,
                duration: t.duration,
                artist: t.artist,
                isVirtual: true
            }));
            // Curate authentic top artists matching user's region and languages
            const langLower = (languages[0] || 'tamil').toLowerCase();
            let seedNames = ['Anirudh Ravichander', 'A.R. Rahman', 'Yuvan Shankar Raja', 'Sid Sriram', 'Harris Jayaraj', 'Arijit Singh'];
            if (langLower.includes('hindi')) {
                seedNames = ['Arijit Singh', 'A.R. Rahman', 'Pritam', 'Shreya Ghoshal', 'Atif Aslam', 'Badshah'];
            }
            else if (langLower.includes('telugu')) {
                seedNames = ['Devi Sri Prasad', 'Thaman S', 'Sid Sriram', 'A.R. Rahman', 'Anirudh Ravichander', 'Ram Miriyala'];
            }
            else if (langLower.includes('malayalam')) {
                seedNames = ['Sushin Shyam', 'Hesham Abdul Wahab', 'K.J. Yesudas', 'Gopi Sundar', 'Shaan Rahman'];
            }
            else if (langLower.includes('punjabi')) {
                seedNames = ['Diljit Dosanjh', 'AP Dhillon', 'Sidhu Moose Wala', 'Karan Aujla', 'B Praak'];
            }
            else if (langLower.includes('english')) {
                seedNames = ['The Weeknd', 'Taylor Swift', 'Drake', 'Billie Eilish', 'Ed Sheeran', 'Dua Lipa'];
            }
            const { PreferencesService } = await Promise.resolve().then(() => __importStar(require('../services/preferences.service.js')));
            const artists = await Promise.all(seedNames.slice(0, 6).map(async (name) => {
                const pic = await PreferencesService.resolveArtistImage(name).catch(() => '');
                return {
                    id: `artist-${encodeURIComponent(name.toLowerCase().replace(/[^a-z0-9]/g, '-'))}`,
                    title: name,
                    name,
                    artistName: name,
                    imageUrl: pic || undefined,
                    coverUrl: pic || undefined,
                    isArtist: true,
                    type: 'artist'
                };
            }));
            // Top Albums from catalog tracks (strictly multi-track albums, not single songs)
            const albumsMap = new Map();
            for (const t of charts) {
                if (t.album && t.album.title && !albumsMap.has(t.album.title)) {
                    const aTitle = t.album.title.trim();
                    const isSingle = aTitle.toLowerCase().endsWith(' - single') || aTitle.toLowerCase() === 'single' || aTitle.toLowerCase() === (t.title || '').toLowerCase();
                    if (isSingle)
                        continue;
                    albumsMap.set(t.album.title, {
                        id: t.album.id || `album-${encodeURIComponent(t.album.title)}`,
                        title: t.album.title,
                        name: t.album.title,
                        coverUrl: t.album.coverUrl || t.coverUrl,
                        imageUrl: t.album.coverUrl || t.coverUrl,
                        artist: t.artist,
                        artistName: typeof t.artist === 'string' ? t.artist : t.artist?.name,
                        isAlbum: true,
                        type: 'album'
                    });
                }
            }
            const trendingAlbums = Array.from(albumsMap.values()).slice(0, 8);
            const trendingSearches = [
                'Anirudh Ravichander', 'Arijit Singh', 'Taylor Swift', 'The Weeknd',
                'A.R. Rahman', 'Sid Sriram', 'Shreya Ghoshal', 'Dua Lipa', 'Karan Aujla'
            ];
            return reply.send({
                countryName,
                languages,
                trendingTracks,
                topSongs: trendingTracks,
                artists,
                popularArtists: artists,
                trendingAlbums,
                trendingSearches
            });
        }
        catch (err) {
            server.log.error(err);
            return reply.status(500).send({ error: 'Failed to load search home', details: err.message });
        }
    });
    /**
     * 4. AI SMART SEARCH
     */
    server.get('/smart', async (req, reply) => {
        const { q } = req.query;
        if (!q)
            return reply.status(400).send({ error: 'Query is required' });
        try {
            const result = await ai_search_service_1.AISearchService.smartSearch(q);
            return reply.send(result || { message: null, sections: [], interpretedQuery: null });
        }
        catch (err) {
            return reply.status(500).send({ error: 'Smart Search Error' });
        }
    });
}
