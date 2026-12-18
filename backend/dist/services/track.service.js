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
exports.TrackService = exports.TRACK_LIST_SELECT = void 0;
const external_metadata_service_1 = require("./external-metadata.service");
const prisma_1 = require("../utils/prisma");
const cloudinary_1 = __importStar(require("../utils/cloudinary"));
const s3_1 = require("../utils/s3");
const import_queue_1 = require("../queues/import.queue");
const stream_1 = __importDefault(require("stream"));
const util_1 = require("util");
const pipeline = (0, util_1.promisify)(stream_1.default.pipeline);
const path_1 = __importDefault(require("path"));
const fs_1 = __importDefault(require("fs"));
const artist_1 = require("../utils/artist");
const artist_mapping_service_1 = require("./artist-mapping.service");
const ai_artist_service_1 = require("./ai-artist.service");
const deduplication_service_js_1 = require("./deduplication.service.js");
const innertube_artwork_1 = require("../utils/innertube-artwork");
const ALLOWED_AUDIO_EXTENSIONS = new Set(['.mp3', '.m4a', '.wav', '.flac', '.aac', '.ogg', '.webm', '.opus']);
const ALLOWED_IMAGE_EXTENSIONS = new Set(['.jpg', '.jpeg', '.png', '.webp', '.avif']);
function validateTrackUpload(fieldname, filename, mimetype) {
    const ext = path_1.default.extname(filename || '').toLowerCase();
    if (fieldname === 'audio') {
        if (!ALLOWED_AUDIO_EXTENSIONS.has(ext)) {
            throw new Error(`Invalid audio format "${ext}". Supported formats: mp3, m4a, wav, flac, aac, ogg, webm, opus.`);
        }
        if (mimetype && !mimetype.startsWith('audio/') && mimetype !== 'application/octet-stream' && mimetype !== 'video/mp4') {
            throw new Error(`Invalid audio MIME type "${mimetype}".`);
        }
    }
    else if (fieldname === 'cover' || fieldname === 'image') {
        if (!ALLOWED_IMAGE_EXTENSIONS.has(ext)) {
            throw new Error(`Invalid image format "${ext}". Supported formats: jpg, jpeg, png, webp, avif.`);
        }
        if (mimetype && !mimetype.startsWith('image/')) {
            throw new Error(`Invalid image MIME type "${mimetype}".`);
        }
    }
}
exports.TRACK_LIST_SELECT = {
    id: true,
    title: true,
    coverUrl: true,
    audioUrl: true,
    duration: true,
    genre: true,
    streams: true,
    releaseStatus: true,
    releaseDate: true,
    createdAt: true,
    engagement_score: true,
    bpm: true,
    language: true,
    like_count: true,
    aura_color: true,
    aura_vibe: true,
    palette: true,
    artistId: true,
    albumId: true,
    trackNumber: true,
    featuredArtists: true,
    artist: {
        select: { id: true, name: true, imageUrl: true }
    },
    album: {
        select: { id: true, title: true, coverUrl: true, palette: true, artist: { select: { id: true, name: true } } }
    }
};
class TrackService {
    server;
    // Memory lock to prevent race conditions during concurrent imports
    static importLocks = new Map();
    static trackImportLocks = new Map();
    constructor(server) {
        this.server = server;
    }
    async create(data) {
        const { artistId, albumId, tags, releaseDate, ...rest } = data;
        let coverUrl = rest.coverUrl;
        if (coverUrl) {
            coverUrl = await (0, cloudinary_1.uploadUrlToCloudinary)(coverUrl, 'zenify/covers') || undefined;
        }
        const isExternalSource = !!(rest.audioUrl && (rest.audioUrl.includes('youtube.com') ||
            rest.audioUrl.includes('youtu.be') ||
            rest.audioUrl.includes('youtube-nocookie.com') ||
            rest.audioUrl.includes('googlevideo.com') ||
            rest.audioUrl.includes('cobalt') ||
            rest.audioUrl.includes('/tunnel') ||
            !rest.audioUrl.startsWith('http')));
        let audioUrl = rest.audioUrl || "";
        if (rest.audioUrl && !isExternalSource) {
            audioUrl = await (0, s3_1.uploadUrlToR2)(rest.audioUrl, 'zenify/tracks') || "";
        }
        else if (isExternalSource) {
            audioUrl = "";
        }
        const targetArtist = await prisma_1.prisma.artist.findUnique({ where: { id: artistId } });
        if (targetArtist) {
            const existingDuplicate = await deduplication_service_js_1.DeduplicationService.findExistingDuplicate(rest.title, targetArtist.name, rest.duration);
            if (existingDuplicate) {
                console.log(`[TrackService.create] Duplicate track detected for "${rest.title}" by "${targetArtist.name}". Reusing existing track ${existingDuplicate.id}.`);
                return existingDuplicate;
            }
        }
        const track = await prisma_1.prisma.track.create({
            data: {
                ...rest,
                coverUrl,
                audioUrl,
                releaseDate: releaseDate ? new Date(releaseDate) : null,
                artist: { connect: { id: artistId } },
                album: albumId ? { connect: { id: albumId } } : undefined,
                tags: tags || [],
                releaseStatus: isExternalSource ? "PENDING" : (rest.releaseStatus || "PUBLISHED")
            },
            include: { artist: true, album: { include: { artist: true } } }
        });
        if (isExternalSource && rest.audioUrl) {
            await (0, import_queue_1.enqueueImport)({
                trackId: track.id,
                youtubeUrl: rest.audioUrl,
                title: track.title,
                artistName: track.artist.name,
            });
        }
        return track;
    }
    async findAll(query, isAdmin = false) {
        const { cursor, limit = 20, search } = query;
        const whereClause = {
            deletedAt: null,
            ...(isAdmin ? {} : {
                OR: [
                    { releaseStatus: 'PUBLISHED' },
                    { releaseStatus: 'SCHEDULED', scheduledAt: { lte: new Date() } }
                ]
            })
        };
        if (search && search.trim()) {
            whereClause.AND = [
                {
                    OR: [
                        { title: { contains: search.trim(), mode: 'insensitive' } },
                        { artist: { name: { contains: search.trim(), mode: 'insensitive' } } },
                        { album: { title: { contains: search.trim(), mode: 'insensitive' } } }
                    ]
                }
            ];
        }
        const tracks = await prisma_1.prisma.track.findMany({
            take: limit + 1,
            cursor: cursor ? { id: cursor } : undefined,
            where: whereClause,
            select: exports.TRACK_LIST_SELECT,
            orderBy: { createdAt: 'desc' },
        });
        let nextCursor = undefined;
        if (tracks.length > limit) {
            const nextItem = tracks.pop();
            nextCursor = nextItem?.id;
        }
        return {
            items: tracks,
            nextCursor,
        };
    }
    static trackCache = new Map();
    static trackInflight = new Map();
    async findOne(id, isAdmin = false) {
        const cacheKey = `${id}::${isAdmin ? '1' : '0'}`;
        const hit = TrackService.trackCache.get(cacheKey);
        if (hit && hit.expires > Date.now())
            return hit.data;
        const inflight = TrackService.trackInflight.get(cacheKey);
        if (inflight)
            return inflight;
        const job = this.findOneUncached(id, isAdmin).then((res) => {
            if (res) {
                TrackService.trackCache.set(cacheKey, { data: res, expires: Date.now() + 3 * 60 * 1000 });
                if (TrackService.trackCache.size > 512)
                    TrackService.trackCache.delete(TrackService.trackCache.keys().next().value);
            }
            return res;
        });
        TrackService.trackInflight.set(cacheKey, job);
        try {
            return await job;
        }
        finally {
            TrackService.trackInflight.delete(cacheKey);
        }
    }
    async findOneUncached(id, isAdmin = false) {
        // 1. Intercept Virtual YouTube IDs and JIT resolve/import into PostgreSQL
        if (id.startsWith('yt-') || id.startsWith('yt:')) {
            const videoId = id.replace(/^yt[:-]/, '');
            // Check if track already exists by audioUrl containing videoId
            const existing = await prisma_1.prisma.track.findFirst({
                where: {
                    audioUrl: { contains: videoId },
                    deletedAt: null
                },
                include: {
                    artist: true,
                    album: { include: { artist: true } },
                }
            });
            if (existing)
                return existing;
            // Resolve and import JIT
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
            const watchUrl = `https://www.youtube.com/watch?v=${videoId}`;
            const meta = await ExternalMetadataService.fetchFromUrl(watchUrl).catch(() => null);
            if (meta && meta.title) {
                return await this.importExternal({
                    title: meta.title,
                    artistName: meta.artist || 'Unknown Artist',
                    coverUrl: (0, innertube_artwork_1.upgradeInnerTubeArtwork)(meta.cover, { videoId, kind: 'song' }) || `https://i.ytimg.com/vi/${videoId}/maxresdefault.jpg`,
                    audioUrl: watchUrl,
                    duration: meta.duration || 180,
                });
            }
        }
        // 2. Intercept Virtual Spotify IDs and JIT resolve/import into PostgreSQL
        if (id.startsWith('sp-')) {
            const spotifyId = id.replace('sp-', '');
            const existing = await prisma_1.prisma.track.findFirst({
                where: {
                    OR: [
                        { audioUrl: { contains: spotifyId } },
                        { id: spotifyId }
                    ],
                    deletedAt: null
                },
                include: {
                    artist: true,
                    album: { include: { artist: true } },
                }
            });
            if (existing)
                return existing;
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
            const spotifyUrl = `https://open.spotify.com/track/${spotifyId}`;
            const meta = await ExternalMetadataService.fetchFromUrl(spotifyUrl).catch(() => null);
            if (meta && meta.title) {
                return await this.importExternal({
                    title: meta.title,
                    artistName: meta.artist || 'Unknown Artist',
                    albumTitle: meta.album,
                    coverUrl: meta.cover,
                    audioUrl: meta.audioUrl || spotifyUrl,
                    duration: meta.duration || 180,
                });
            }
        }
        // 3. Intercept Virtual iTunes IDs and JIT resolve/import into PostgreSQL
        if (id.startsWith('itunes-')) {
            const itunesId = id.replace(/^(itunes-)+/, '');
            const existing = await prisma_1.prisma.track.findFirst({
                where: {
                    OR: [
                        { audioUrl: { contains: itunesId } },
                        { audioUrl: { contains: id } }
                    ],
                    deletedAt: null
                },
                include: {
                    artist: true,
                    album: { include: { artist: true } },
                }
            });
            if (existing)
                return existing;
            try {
                const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
                const itLookup = await axios.get(`https://itunes.apple.com/lookup?id=${itunesId}`, { timeout: 4000 }).catch(() => null);
                const item = itLookup?.data?.results?.[0];
                if (item && item.trackName) {
                    const cleanTitle = (item.trackName || '').trim();
                    const artistName = (item.artistName || 'Unknown Artist').trim();
                    // Check if already in DB matching this release
                    const dbTrack = await prisma_1.prisma.track.findFirst({
                        where: {
                            OR: [
                                { id },
                                { youtubeId: itunesId },
                                {
                                    title: { equals: cleanTitle, mode: 'insensitive' },
                                    artist: { name: { equals: artistName, mode: 'insensitive' } },
                                    ...(item.collectionName ? { album: { title: { equals: item.collectionName, mode: 'insensitive' } } } : {})
                                }
                            ],
                            deletedAt: null
                        },
                        include: { artist: true, album: { include: { artist: true } } }
                    });
                    if (dbTrack)
                        return dbTrack;
                    const artwork = item.artworkUrl100 ? item.artworkUrl100.replace('100x100bb', '600x600bb') : '';
                    return await this.importExternal({
                        title: cleanTitle,
                        artistName: artistName,
                        albumTitle: item.collectionName || 'Single',
                        coverUrl: artwork,
                        audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${cleanTitle}`)}`,
                        duration: Math.round((item.trackTimeMillis || 180000) / 1000),
                    });
                }
            }
            catch (itErr) {
                console.warn(`[TrackService] iTunes lookup failed for ${id}:`, itErr.message);
            }
        }
        // 4. Intercept Virtual JioSaavn IDs and JIT resolve/import into PostgreSQL with canonical provider IDs and TrackArtist
        if (id.startsWith('saavn-') || id.startsWith('jiosaavn-') || /^[a-zA-Z0-9_-]{8,12}$/.test(id)) {
            const saavnId = id.replace(/^(jiosaavn-)?saavn-/, '');
            const existing = await prisma_1.prisma.track.findFirst({
                where: {
                    OR: [
                        { id },
                        { providerId: id },
                        { providerId: saavnId },
                        { youtubeId: id },
                        { youtubeId: saavnId },
                        { audioUrl: { contains: saavnId } }
                    ],
                    deletedAt: null
                },
                include: {
                    artist: true,
                    album: { include: { artist: true } },
                    trackArtists: { include: { artist: true }, orderBy: { order: 'asc' } }
                }
            });
            if (existing)
                return existing;
            try {
                const { jiosaavnCatalog } = await Promise.resolve().then(() => __importStar(require('./jiosaavn-catalog.service.js')));
                const { DataIdentityService } = await Promise.resolve().then(() => __importStar(require('./data-identity.service.js')));
                const normalized = await jiosaavnCatalog.getTrack(saavnId);
                if (normalized) {
                    const dbTrack = await DataIdentityService.syncTrack(normalized);
                    return await prisma_1.prisma.track.findUnique({
                        where: { id: dbTrack.id },
                        include: {
                            artist: true,
                            album: { include: { artist: true } },
                            trackArtists: { include: { artist: true }, orderBy: { order: 'asc' } }
                        }
                    });
                }
            }
            catch (saavnErr) {
                console.warn(`[TrackService] JioSaavn canonical lookup failed for ${id}:`, saavnErr.message);
            }
        }
        let track = await prisma_1.prisma.track.findFirst({
            where: {
                OR: [
                    { id },
                    { providerId: id }
                ],
                deletedAt: null,
                ...(isAdmin ? {} : {
                    OR: [
                        { releaseStatus: 'PUBLISHED' },
                        { releaseStatus: 'SCHEDULED', scheduledAt: { lte: new Date() } }
                    ]
                })
            },
            include: {
                artist: true,
                album: { include: { artist: true } },
                trackArtists: { include: { artist: true }, orderBy: { order: 'asc' } }
            }
        });
        // Fallback 1: Search by youtubeId
        if (!track) {
            track = await prisma_1.prisma.track.findFirst({
                where: {
                    youtubeId: id,
                    deletedAt: null
                },
                include: {
                    artist: true,
                    album: { include: { artist: true } },
                    trackArtists: { include: { artist: true }, orderBy: { order: 'asc' } }
                }
            });
        }
        // Fallback 2: Search by audioUrl containing id
        if (!track && id.length >= 8) {
            track = await prisma_1.prisma.track.findFirst({
                where: {
                    audioUrl: { contains: id },
                    deletedAt: null
                },
                include: {
                    artist: true,
                    album: { include: { artist: true } },
                    trackArtists: { include: { artist: true }, orderBy: { order: 'asc' } }
                }
            });
        }
        // Fallback 3: If id is an 11-char YouTube video ID, dynamically resolve & JIT import
        if (!track && /^[a-zA-Z0-9_-]{11}$/.test(id)) {
            try {
                const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
                const watchUrl = `https://www.youtube.com/watch?v=${id}`;
                const meta = await ExternalMetadataService.fetchFromUrl(watchUrl).catch(() => null);
                if (meta && meta.title) {
                    return await this.importExternal({
                        title: meta.title,
                        artistName: meta.artist || 'Unknown Artist',
                        coverUrl: (0, innertube_artwork_1.upgradeInnerTubeArtwork)(meta.cover, { videoId: id, kind: 'song' }) || `https://i.ytimg.com/vi/${id}/maxresdefault.jpg`,
                        audioUrl: watchUrl,
                        duration: meta.duration || 180,
                    });
                }
            }
            catch (jitErr) {
                console.warn(`[TrackService] JIT resolution failed for ${id}:`, jitErr.message);
            }
        }
        if (!track)
            throw this.server.httpErrors.notFound('Track not found');
        // Dynamically enrich missing releaseDate, copyrightLabel, or albumId for canonical tracks
        if (track && track.providerId && (!track.releaseDate || !track.copyrightLabel || !track.albumId)) {
            try {
                const { jiosaavnCatalog } = await Promise.resolve().then(() => __importStar(require('./jiosaavn-catalog.service.js')));
                const { DataIdentityService } = await Promise.resolve().then(() => __importStar(require('./data-identity.service.js')));
                const normalized = await jiosaavnCatalog.getTrack(track.providerId);
                if (normalized) {
                    await DataIdentityService.syncTrack(normalized);
                    const enriched = await prisma_1.prisma.track.findUnique({
                        where: { id: track.id },
                        include: {
                            artist: true,
                            album: { include: { artist: true } },
                            trackArtists: { include: { artist: true }, orderBy: { order: 'asc' } }
                        }
                    });
                    if (enriched)
                        track = enriched;
                }
            }
            catch (enrichErr) {
                // Non-blocking enrichment
            }
        }
        // Dynamically trigger background elastic lyrics check / onset calibration for the fetched track
        const hasVerifiedLyrics = track.synced_lyrics &&
            Array.isArray(track.synced_lyrics) &&
            track.synced_lyrics.length > 2 &&
            track.sync_source && (track.sync_source.includes('ONSET_VERIFIED') || track.sync_source.includes('ONSET_ALIGNED'));
        if (!hasVerifiedLyrics) {
            Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js'))).then(({ ElasticLyricWorker }) => {
                ElasticLyricWorker.enqueue(track.id, { priority: 95, userInitiated: true }).catch(() => { });
            }).catch(() => { });
        }
        return track;
    }
    async update(id, data) {
        const track = await prisma_1.prisma.track.findUnique({ where: { id } });
        if (!track)
            throw this.server.httpErrors.notFound('Track not found');
        const { artistName, artistId, albumId, tags, trackType, ...rest } = data;
        let finalArtistId = artistId || track.artistId;
        if (artistName) {
            const resolved = await artist_mapping_service_1.ArtistMappingService.resolveArtist(artistName);
            let artist = null;
            if (resolved.id) {
                artist = await prisma_1.prisma.artist.findUnique({ where: { id: resolved.id } });
            }
            if (!artist) {
                const canonical = artist_1.CANONICAL_ARTISTS[resolved.name.toLowerCase()];
                const enriched = await ai_artist_service_1.AIArtistService.enrichArtistProfile(resolved.name);
                artist = await prisma_1.prisma.artist.upsert({
                    where: { name: resolved.name },
                    update: {},
                    create: {
                        name: resolved.name,
                        bio: canonical?.bio || enriched.bio || "Generated via update",
                        birthDate: canonical?.birthDate ? new Date(canonical.birthDate) : enriched.dob,
                        imageUrl: enriched.imageUrl || "https://ui-avatars.com/api/?name=" + encodeURIComponent(resolved.name),
                        coverUrl: enriched.coverUrl || null,
                        role: enriched.genre || null
                    }
                });
            }
            finalArtistId = artist.id;
        }
        const isExternalSource = !!(data.audioUrl && (data.audioUrl.includes('youtube.com') ||
            data.audioUrl.includes('youtu.be') ||
            data.audioUrl.includes('youtube-nocookie.com') ||
            data.audioUrl.includes('googlevideo.com') ||
            data.audioUrl.includes('cobalt') ||
            data.audioUrl.includes('/tunnel') ||
            !data.audioUrl.startsWith('http')));
        let coverUrl = rest.coverUrl;
        if (coverUrl !== undefined && coverUrl !== track.coverUrl) {
            coverUrl = coverUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(coverUrl, 'zenify/covers') || null : null;
        }
        let audioUrl = data.audioUrl;
        if (audioUrl !== undefined && audioUrl !== track.audioUrl) {
            if (isExternalSource) {
                audioUrl = "";
            }
            else if (audioUrl) {
                audioUrl = await (0, s3_1.uploadUrlToR2)(audioUrl, 'zenify/tracks') || "";
            }
        }
        else {
            audioUrl = track.audioUrl;
        }
        // Multi-artist extraction
        if (artistName && typeof artistName === 'string') {
            const splitArtists = artistName.split(/\s*[,&]\s*|\s+feat\.?\s+|\s+ft\.?\s+|\s+featuring\s+/i)
                .map(a => a.trim())
                .filter(a => a.length > 0);
            if (splitArtists.length > 1) {
                // The first artist is the main artist, the rest are featured
                const mainArtistName = splitArtists[0];
                const featured = splitArtists.slice(1).join(', ');
                // We re-resolve the main artist using AI
                const normalizedMain = (0, artist_1.normalizeArtistName)(mainArtistName);
                const mainCanonical = artist_1.CANONICAL_ARTISTS[normalizedMain.toLowerCase()];
                const mainEnriched = await ai_artist_service_1.AIArtistService.enrichArtistProfile(normalizedMain);
                const mainArtist = await prisma_1.prisma.artist.upsert({
                    where: { name: normalizedMain },
                    update: {},
                    create: {
                        name: normalizedMain,
                        bio: mainCanonical?.bio || mainEnriched.bio || "Generated via extraction",
                        birthDate: mainCanonical?.birthDate ? new Date(mainCanonical.birthDate) : mainEnriched.dob,
                        imageUrl: mainEnriched.imageUrl || "https://ui-avatars.com/api/?name=" + encodeURIComponent(normalizedMain),
                        coverUrl: mainEnriched.coverUrl || null,
                        role: mainEnriched.genre || null
                    }
                });
                finalArtistId = mainArtist.id;
                rest.featuredArtists = featured; // Save featured string to track
                // Fire off background creation for the featured artists so they get profiles too!
                Promise.all(splitArtists.slice(1).map(async (featName) => {
                    const normFeat = (0, artist_1.normalizeArtistName)(featName);
                    const exist = await prisma_1.prisma.artist.findUnique({ where: { name: normFeat } });
                    if (!exist) {
                        const enr = await ai_artist_service_1.AIArtistService.enrichArtistProfile(normFeat);
                        await prisma_1.prisma.artist.create({
                            data: {
                                name: normFeat,
                                bio: enr.bio || "Featured artist",
                                imageUrl: enr.imageUrl || "https://ui-avatars.com/api/?name=" + encodeURIComponent(normFeat),
                                coverUrl: enr.coverUrl || null,
                                role: enr.genre || null
                            }
                        });
                    }
                })).catch(err => console.error("Error creating featured artists in background", err));
            }
        }
        const updatedTrack = await prisma_1.prisma.track.update({
            where: { id },
            data: {
                ...rest,
                track_type: trackType !== undefined ? trackType : undefined,
                coverUrl: coverUrl !== undefined ? coverUrl : undefined,
                audioUrl: audioUrl,
                artist: { connect: { id: finalArtistId } },
                album: albumId ? { connect: { id: albumId } } : (albumId === null ? { disconnect: true } : undefined),
                tags: tags || undefined,
                genre: data.genre || "Pop",
                releaseStatus: isExternalSource ? "PENDING" : (data.releaseStatus || "PUBLISHED")
            },
            include: { artist: true, album: true }
        });
        if (data.lyrics !== undefined || data.synced_lyrics !== undefined) {
            Promise.resolve().then(() => __importStar(require('../queues/romanization.queue.js'))).then(({ enqueueRomanization }) => {
                enqueueRomanization({ trackId: updatedTrack.id, force: true }).catch(() => { });
            });
        }
        // Cleanup old replaced assets
        if (coverUrl !== undefined && track.coverUrl && track.coverUrl !== coverUrl) {
            await (0, cloudinary_1.deleteFromCloudinary)(track.coverUrl);
        }
        if (data.audioUrl !== undefined && track.audioUrl && track.audioUrl !== audioUrl) {
            await (0, s3_1.deleteUrlFromR2)(track.audioUrl);
        }
        if (isExternalSource) {
            await (0, import_queue_1.enqueueImport)({
                trackId: updatedTrack.id,
                youtubeUrl: data.audioUrl,
                title: updatedTrack.title,
                artistName: updatedTrack.artist.name,
                userId: updatedTrack.userId || undefined
            });
        }
        return updatedTrack;
    }
    async updateWithUpload(id, parts, userId) {
        let audioUrl = "";
        let coverUrl = "";
        const fields = {};
        // Ensure directory exists
        const uploadDir = path_1.default.join(__dirname, '../../public/music');
        if (!fs_1.default.existsSync(uploadDir)) {
            fs_1.default.mkdirSync(uploadDir, { recursive: true });
        }
        for await (const part of parts) {
            if (part.file) {
                validateTrackUpload(part.fieldname, part.filename, part.mimetype);
                console.log(`[Update] Processing file part: ${part.fieldname} (${part.filename})`);
                let audioBuffer = null;
                try {
                    if (part.fieldname === 'audio') {
                        const uniqueSuffix = `${Date.now()}-${Math.round(Math.random() * 1E9)}`;
                        const fileKey = `zenify/tracks/${uniqueSuffix}${path_1.default.extname(part.filename)}`;
                        const chunks = [];
                        for await (const chunk of part.file) {
                            chunks.push(chunk);
                        }
                        audioBuffer = Buffer.concat(chunks);
                        const mimeType = part.mimetype || 'audio/mpeg';
                        audioUrl = await (0, s3_1.uploadToR2)(fileKey, audioBuffer, mimeType);
                    }
                    else {
                        const uploadPromise = new Promise((resolve, reject) => {
                            const uploadStream = cloudinary_1.default.uploader.upload_stream({
                                resource_type: 'image',
                                folder: 'zenify/covers',
                                public_id: `upload-${Date.now()}-${Math.round(Math.random() * 1E9)}`,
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
                        coverUrl = result.secure_url;
                    }
                }
                catch (uploadErr) {
                    console.error(`[Update] Upload failed for ${part.fieldname}:`, uploadErr);
                    if (process.env.NODE_ENV !== 'production') {
                        const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
                        const filename = `${uniqueSuffix}${path_1.default.extname(part.filename)}`;
                        const savePath = path_1.default.join(uploadDir, filename);
                        if (part.fieldname === 'audio') {
                            if (audioBuffer) {
                                fs_1.default.writeFileSync(savePath, audioBuffer);
                            }
                            else {
                                const chunks = [];
                                for await (const chunk of part.file) {
                                    chunks.push(chunk);
                                }
                                fs_1.default.writeFileSync(savePath, Buffer.concat(chunks));
                            }
                        }
                        else {
                            await pipeline(part.file, fs_1.default.createWriteStream(savePath));
                        }
                        if (part.fieldname === 'audio')
                            audioUrl = `/public/music/${filename}`;
                        else if (part.fieldname === 'cover')
                            coverUrl = `/public/music/${filename}`;
                    }
                    else {
                        throw uploadErr;
                    }
                }
            }
            else {
                fields[part.fieldname] = part.value;
            }
        }
        // Build the update data
        const updateData = { ...fields };
        if (audioUrl)
            updateData.audioUrl = audioUrl;
        if (coverUrl)
            updateData.coverUrl = coverUrl;
        // Number coercions for fields that updateTrackSchema expects as numbers or booleans
        if (updateData.duration)
            updateData.duration = parseInt(updateData.duration, 10);
        if (updateData.bpm)
            updateData.bpm = parseFloat(updateData.bpm);
        if (updateData.isUnlisted === 'true')
            updateData.isUnlisted = true;
        if (updateData.isUnlisted === 'false')
            updateData.isUnlisted = false;
        if (updateData.allowDownloads === 'true')
            updateData.allowDownloads = true;
        if (updateData.allowDownloads === 'false')
            updateData.allowDownloads = false;
        if (updateData.enableComments === 'true')
            updateData.enableComments = true;
        if (updateData.enableComments === 'false')
            updateData.enableComments = false;
        return this.update(id, updateData);
    }
    async softDelete(id) {
        const track = await prisma_1.prisma.track.findUnique({ where: { id } });
        if (!track)
            throw this.server.httpErrors.notFound('Track not found');
        return prisma_1.prisma.track.update({
            where: { id },
            data: { deletedAt: new Date() },
        });
    }
    // New Production Features
    async getFeatured() {
        // Fetch explicitly featured tracks
        const featured = await prisma_1.prisma.track.findMany({
            where: { isFeatured: true, deletedAt: null },
            include: { artist: true, album: true },
            take: 15
        });
        // If less than 15, pad with the newest tracks automatically
        if (featured.length < 15) {
            const newest = await prisma_1.prisma.track.findMany({
                where: {
                    deletedAt: null,
                    id: { notIn: featured.map((f) => f.id) }
                },
                include: { artist: true, album: true },
                orderBy: { createdAt: 'desc' },
                take: 15 - featured.length
            });
            return [...featured, ...newest];
        }
        return featured;
    }
    async getTrending() {
        // Automatically fetch the highest streamed tracks (most played)
        return prisma_1.prisma.track.findMany({
            where: { deletedAt: null },
            select: exports.TRACK_LIST_SELECT,
            orderBy: { streams: 'desc' },
            take: 15
        });
    }
    async incrementStreamCount(id, userId, sessionData) {
        try {
            let track = await prisma_1.prisma.track.findUnique({
                where: { id },
                select: { id: true, artistId: true }
            }).catch(() => null);
            // Upsert track and artist on first play if not in database yet (e.g. played via search / JioSaavn / iTunes)
            if (!track && sessionData?.title) {
                const rawArtist = (sessionData.artist || 'Unknown Artist').trim();
                let artist = await prisma_1.prisma.artist.findFirst({
                    where: { name: { equals: rawArtist, mode: 'insensitive' } }
                }).catch(() => null);
                if (!artist) {
                    artist = await prisma_1.prisma.artist.create({
                        data: {
                            name: rawArtist,
                            imageUrl: sessionData.coverUrl || null
                        }
                    }).catch(() => null);
                }
                if (artist) {
                    track = await prisma_1.prisma.track.create({
                        data: {
                            id,
                            title: sessionData.title.trim(),
                            artistId: artist.id,
                            coverUrl: sessionData.coverUrl || null,
                            audioUrl: sessionData.audioUrl || '',
                            duration: sessionData.duration ? Math.round(Number(sessionData.duration)) : 180,
                            language: sessionData.language || null,
                            genre: sessionData.genre || null,
                            streams: 1
                        },
                        select: { id: true, artistId: true }
                    }).catch(() => null);
                }
            }
            if (track) {
                prisma_1.prisma.track.update({
                    where: { id },
                    data: {
                        streams: { increment: 1 },
                        ...(track.artistId ? { artist: { update: { totalStreams: { increment: 1 } } } } : {})
                    }
                }).catch((err) => this.server.log.warn(`[incrementStreamCount] Track stream update: ${err.message}`));
                const today = new Date();
                today.setHours(0, 0, 0, 0);
                // Update Daily Track Analytics (global) streams
                prisma_1.prisma.trackAnalytics.upsert({
                    where: { trackId_date: { trackId: id, date: today } },
                    create: { trackId: id, date: today, stream_count: 1, total_listen_time: 0 },
                    update: { stream_count: { increment: 1 } }
                }).catch((err) => this.server.log.warn(`[incrementStreamCount] TrackAnalytics: ${err.message}`));
                if (userId) {
                    // Record user history (Chronological)
                    prisma_1.prisma.history.create({
                        data: { userId, trackId: id }
                    }).catch((err) => this.server.log.warn(`[incrementStreamCount] History: ${err.message}`));
                    // Update stats (Aggregated)
                    prisma_1.prisma.userTrackStat.upsert({
                        where: { userId_trackId: { userId, trackId: id } },
                        create: {
                            userId, trackId: id, streamCount: 1, lastStreamedAt: new Date(),
                            skipCount: sessionData?.skipped ? 1 : 0,
                            totalListenDuration: sessionData?.listenDuration || 0,
                            completionRateAvg: sessionData?.completionRate || 0,
                        },
                        update: {
                            streamCount: { increment: 1 },
                            lastStreamedAt: new Date(),
                            skipCount: sessionData?.skipped ? { increment: 1 } : undefined,
                        }
                    }).catch((err) => this.server.log.warn(`[incrementStreamCount] UserTrackStat: ${err.message}`));
                }
            }
        }
        catch (err) {
            this.server.log.warn(`[incrementStreamCount] Error: ${err.message}`);
        }
    }
    async incrementListenDuration(id, userId, durationSeconds, progress) {
        try {
            const today = new Date();
            today.setHours(0, 0, 0, 0);
            // Update User's Daily Analytics (for Trends) - always succeeds regardless of whether track is virtual
            const minutes = Math.max(1, Math.round(durationSeconds / 60));
            prisma_1.prisma.userDailyStat.upsert({
                where: { userId_date: { userId, date: today } },
                create: { userId, date: today, minutesListened: minutes },
                update: { minutesListened: { increment: minutes } }
            }).catch((err) => this.server.log.warn(`[incrementListenDuration] UserDailyStat: ${err.message}`));
            // Only perform track-level database operations if the track actually exists in PostgreSQL
            const track = await prisma_1.prisma.track.findUnique({
                where: { id },
                select: { id: true }
            }).catch(() => null);
            if (track) {
                // Update User Specific Stats
                prisma_1.prisma.userTrackStat.upsert({
                    where: { userId_trackId: { userId, trackId: id } },
                    update: {
                        totalListenDuration: { increment: durationSeconds },
                        resumeProgress: progress !== undefined ? progress : undefined
                    },
                    create: {
                        userId,
                        trackId: id,
                        totalListenDuration: durationSeconds,
                        resumeProgress: progress !== undefined ? progress : 0
                    }
                }).catch((err) => this.server.log.warn(`[incrementListenDuration] UserTrackStat: ${err.message}`));
                // Update Daily Track Analytics (global) listen time
                prisma_1.prisma.trackAnalytics.upsert({
                    where: { trackId_date: { trackId: id, date: today } },
                    create: { trackId: id, date: today, total_listen_time: durationSeconds, stream_count: 0 },
                    update: { total_listen_time: { increment: durationSeconds } }
                }).catch((err) => this.server.log.warn(`[incrementListenDuration] TrackAnalytics: ${err.message}`));
            }
        }
        catch (err) {
            this.server.log.warn(`[incrementListenDuration] Error: ${err.message}`);
        }
    }
    async incrementDownloadCount(id) {
        // @ts-ignore
        prisma_1.prisma.track.update({
            where: { id },
            data: { downloads: { increment: 1 } }
        }).catch((err) => this.server.log.error(err));
    }
    async updateTrackDuration(id, durationSeconds) {
        try {
            const track = await prisma_1.prisma.track.findUnique({
                where: { id },
                select: { duration: true }
            });
            if (track && track.duration !== durationSeconds) {
                console.log(`[TrackService] Updating track "${id}" duration: ${track.duration}s -> ${durationSeconds}s`);
                await prisma_1.prisma.track.update({
                    where: { id },
                    data: { duration: durationSeconds }
                });
            }
        }
        catch (err) {
            this.server.log.error(`Failed to update track duration for ${id}: ${err.message}`);
        }
    }
    async updateLyricsOffset(id, offsetMs) {
        try {
            await prisma_1.prisma.track.update({
                where: { id },
                data: { lyricsOffset: offsetMs }
            });
            console.log(`[TrackService] Updated lyrics offset for "${id}" to ${offsetMs}ms`);
        }
        catch (err) {
            this.server.log.error(`Failed to update lyrics offset for ${id}: ${err.message}`);
        }
    }
    async getLiked(userId) {
        const likes = await prisma_1.prisma.like.findMany({
            where: {
                userId,
                track: { deletedAt: null }
            },
            include: {
                track: {
                    select: { ...exports.TRACK_LIST_SELECT, providerId: true, youtubeId: true, provider: true }
                }
            },
            orderBy: { createdAt: 'desc' }
        });
        return likes.map(like => like.track);
    }
    async ensureTrack(trackId, metadata) {
        // 1. Direct ID lookup in PostgreSQL
        let track = await prisma_1.prisma.track.findUnique({
            where: { id: trackId },
            include: { artist: true, album: { include: { artist: true } } }
        });
        if (track)
            return track;
        // 2. Check by virtual ID, youtubeId, or audioUrl
        const saavnCleanId = trackId.replace(/^(?:jiosaavn-|saavn-)+/, '');
        track = await prisma_1.prisma.track.findFirst({
            where: {
                OR: [
                    { providerId: trackId },
                    ...(saavnCleanId !== trackId ? [{ providerId: saavnCleanId, provider: "jiosaavn" }] : []),
                    { youtubeId: trackId },
                    { youtubeId: saavnCleanId },
                    { audioUrl: { contains: trackId } },
                    { audioUrl: { contains: saavnCleanId } }
                ],
                deletedAt: null
            },
            include: { artist: true, album: { include: { artist: true } } }
        });
        if (track)
            return track;
        // 3. If trackId is a recognized virtual ID (saavn-, yt-, sp-, itunes-), call findOne which imports it JIT
        if (trackId.startsWith('saavn-') ||
            trackId.startsWith('jiosaavn-') ||
            trackId.startsWith('yt-') ||
            trackId.startsWith('yt:') ||
            trackId.startsWith('sp-') ||
            trackId.startsWith('itunes-')) {
            try {
                const resolved = await this.findOne(trackId);
                if (resolved && resolved.id && await prisma_1.prisma.track.findUnique({ where: { id: resolved.id }, select: { id: true } })) {
                    return resolved;
                }
            }
            catch (err) {
                console.warn(`[TrackService] JIT findOne import failed for ${trackId}:`, err.message);
            }
        }
        // 4. If metadata was provided (from client payload)
        if (metadata && (metadata.title || metadata.song)) {
            const rawTitle = (metadata.title || metadata.song || '').trim();
            const rawArtist = ((typeof metadata.artist === 'string' ? metadata.artist : metadata.artist?.name) ||
                metadata.artistName ||
                metadata.singers ||
                'Unknown Artist').trim();
            if (rawTitle) {
                const match = await prisma_1.prisma.track.findFirst({
                    where: {
                        title: { equals: rawTitle, mode: 'insensitive' },
                        artist: { name: { equals: rawArtist, mode: 'insensitive' } },
                        deletedAt: null
                    },
                    include: { artist: true, album: { include: { artist: true } } }
                });
                if (match)
                    return match;
            }
            // Ingest via importExternal
            try {
                return await this.importExternal({
                    title: rawTitle,
                    artistName: rawArtist,
                    albumTitle: (typeof metadata.album === 'string' ? metadata.album : metadata.album?.title) || metadata.albumTitle || 'Single',
                    coverUrl: metadata.coverUrl || metadata.artwork || metadata.image || '',
                    audioUrl: metadata.audioUrl || '',
                    duration: Number(metadata.duration) || 180,
                });
            }
            catch (impErr) {
                console.warn(`[TrackService] importExternal failed for ${rawTitle}:`, impErr.message);
            }
        }
        return null;
    }
    async toggleLike(userId, trackId, metadata) {
        // Ensure track exists in PostgreSQL
        const track = await this.ensureTrack(trackId, metadata);
        if (!track) {
            throw this.server.httpErrors.notFound('Track could not be resolved or found');
        }
        const realTrackId = track.id;
        // Check if user already liked it by real track ID or original trackId
        const existingLike = await prisma_1.prisma.like.findFirst({
            where: {
                userId,
                OR: [
                    { trackId: realTrackId },
                    { trackId: trackId }
                ]
            }
        });
        if (existingLike) {
            await prisma_1.prisma.like.delete({
                where: { id: existingLike.id }
            });
            await prisma_1.prisma.track.update({
                where: { id: realTrackId },
                data: { like_count: { decrement: 1 } }
            }).catch(() => { });
            return { liked: false, trackId: realTrackId, originalId: trackId };
        }
        else {
            await prisma_1.prisma.like.create({
                data: { userId, trackId: realTrackId }
            });
            await prisma_1.prisma.track.update({
                where: { id: realTrackId },
                data: { like_count: { increment: 1 } }
            }).catch(() => { });
            return { liked: true, trackId: realTrackId, originalId: trackId, track };
        }
    }
    async upload(parts, userId) {
        let audioUrl = "";
        let coverUrl = "";
        const fields = {};
        // Ensure directory exists
        const uploadDir = path_1.default.join(__dirname, '../../public/music');
        if (!fs_1.default.existsSync(uploadDir)) {
            fs_1.default.mkdirSync(uploadDir, { recursive: true });
        }
        for await (const part of parts) {
            if (part.file) {
                validateTrackUpload(part.fieldname, part.filename, part.mimetype);
                console.log(`[Upload] Processing file part: ${part.fieldname} (${part.filename})`);
                let audioBuffer = null;
                try {
                    if (part.fieldname === 'audio') {
                        const uniqueSuffix = `${Date.now()}-${Math.round(Math.random() * 1E9)}`;
                        const fileKey = `zenify/tracks/${uniqueSuffix}${path_1.default.extname(part.filename)}`;
                        // Buffer the Fastify stream to prevent S3 Content-Length / stream consumptions issues
                        const chunks = [];
                        for await (const chunk of part.file) {
                            chunks.push(chunk);
                        }
                        audioBuffer = Buffer.concat(chunks);
                        const mimeType = part.mimetype || 'audio/mpeg';
                        audioUrl = await (0, s3_1.uploadToR2)(fileKey, audioBuffer, mimeType);
                        console.log(`[Upload] R2 upload success for audio:`, audioUrl);
                    }
                    else {
                        // Upload cover directly to Cloudinary via stream
                        const uploadPromise = new Promise((resolve, reject) => {
                            const uploadStream = cloudinary_1.default.uploader.upload_stream({
                                resource_type: 'image',
                                folder: 'zenify/covers',
                                public_id: `upload-${Date.now()}-${Math.round(Math.random() * 1E9)}`,
                            }, (error, result) => {
                                if (error)
                                    reject(error);
                                else
                                    resolve(result);
                            });
                            part.file.on('error', (err) => {
                                console.error(`[Upload] Stream error for cover:`, err);
                                reject(err);
                            });
                            part.file.pipe(uploadStream);
                        });
                        const result = await uploadPromise;
                        coverUrl = result.secure_url;
                        console.log(`[Upload] Cloudinary upload success for cover:`, coverUrl);
                    }
                }
                catch (uploadErr) {
                    console.error(`[Upload] Upload failed for ${part.fieldname}:`, uploadErr);
                    // Fallback to local storage only if upload fails and we are not in prod
                    if (process.env.NODE_ENV !== 'production') {
                        const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
                        const filename = `${uniqueSuffix}${path_1.default.extname(part.filename)}`;
                        const savePath = path_1.default.join(uploadDir, filename);
                        if (part.fieldname === 'audio') {
                            if (audioBuffer) {
                                fs_1.default.writeFileSync(savePath, audioBuffer);
                            }
                            else {
                                // In case it failed before buffer was filled, read from part.file
                                const chunks = [];
                                for await (const chunk of part.file) {
                                    chunks.push(chunk);
                                }
                                fs_1.default.writeFileSync(savePath, Buffer.concat(chunks));
                            }
                        }
                        else {
                            await pipeline(part.file, fs_1.default.createWriteStream(savePath));
                        }
                        if (part.fieldname === 'audio')
                            audioUrl = `/public/music/${filename}`;
                        else if (part.fieldname === 'cover')
                            coverUrl = `/public/music/${filename}`;
                    }
                    else {
                        throw uploadErr;
                    }
                }
            }
            else {
                fields[part.fieldname] = part.value;
            }
        }
        // Log for debugging
        console.log("Upload processed:", { fields, audioUrl, coverUrl });
        if (!audioUrl && !fields.audioUrl) {
            throw new Error("No audio file uploaded");
        }
        // Use pre-fetched Cloudinary URL if no file was uploaded
        if (!audioUrl && fields.audioUrl) {
            audioUrl = fields.audioUrl;
            console.log("[Upload] Using pre-fetched audioUrl:", audioUrl);
        }
        // Create or find artist via Intelligent Mapping
        // Use Intelligent Refinement for "Master Intake"
        const refinedMetadata = {
            title: fields.title || "Untitled Upload",
            artist: (fields.artistName || fields.artist || "Unknown Artist").trim(),
            album: fields.albumTitle || "",
            cover: coverUrl || fields.coverUrl || ""
        };
        external_metadata_service_1.ExternalMetadataService.refineMetadata(refinedMetadata);
        // Always try to fetch iTunes metadata to get the official release date and genre if not manually provided
        if (!refinedMetadata.releaseDate) {
            const hqMeta = await external_metadata_service_1.ExternalMetadataService.searchITunesMetadata(refinedMetadata.title, refinedMetadata.artist, refinedMetadata.album);
            if (hqMeta) {
                if (hqMeta.coverUrl && (!refinedMetadata.cover || refinedMetadata.cover.includes('ytimg.com'))) {
                    refinedMetadata.cover = hqMeta.coverUrl;
                }
                if (hqMeta.releaseDate) {
                    refinedMetadata.releaseDate = hqMeta.releaseDate;
                }
            }
        }
        const resolved = await artist_mapping_service_1.ArtistMappingService.resolveArtist(refinedMetadata.artist);
        let artist = null;
        if (resolved.id) {
            // Found a confident match
            artist = await prisma_1.prisma.artist.findUnique({ where: { id: resolved.id } });
        }
        if (!artist) {
            // Create new or confirmed canonical immediately
            const canonical = artist_1.CANONICAL_ARTISTS[resolved.name.toLowerCase()];
            artist = await prisma_1.prisma.artist.upsert({
                where: { name: resolved.name },
                update: {},
                create: {
                    name: resolved.name,
                    bio: canonical?.bio || `Rising talent in ${fields.genre || "the industry"}.`,
                    birthDate: canonical?.birthDate ? new Date(canonical.birthDate) : null,
                    imageUrl: null,
                    coverUrl: null,
                    role: null
                }
            });
            ai_artist_service_1.AIArtistService.enrichArtistProfile(resolved.name).then(async (enriched) => {
                await prisma_1.prisma.artist.update({
                    where: { id: artist.id },
                    data: {
                        bio: canonical?.bio || enriched.bio || `Rising talent in ${fields.genre || "the industry"}.`,
                        birthDate: canonical?.birthDate ? new Date(canonical.birthDate) : enriched.dob,
                        imageUrl: enriched.imageUrl || null,
                        coverUrl: enriched.coverUrl || null,
                        role: enriched.genre || null
                    }
                });
            }).catch(e => console.error(`[Upload] Background enrichment failed for ${resolved.name}:`, e.message));
        }
        // Combine suggested featured artists with any in fields
        const featuredFromAI = resolved.featuredNames?.join(', ') || '';
        const rawFeaturedArr = [fields.featuredArtists, refinedMetadata.featuredArtists, featuredFromAI]
            .filter(Boolean)
            .map(s => String(s))
            .flatMap(s => s.split(','))
            .map(s => s.trim())
            .filter(Boolean);
        const uniqueFeaturedNames = Array.from(new Set(rawFeaturedArr));
        const finalFeatured = uniqueFeaturedNames.join(', ');
        // Create profiles for featured artists so they have their own pages (background processing)
        for (const fn of uniqueFeaturedNames) {
            const normName = (0, artist_1.normalizeArtistName)(fn);
            await prisma_1.prisma.artist.upsert({
                where: { name: normName },
                update: {},
                create: {
                    name: normName,
                    bio: `Featured artist on ${refinedMetadata.title}`,
                }
            }).catch(e => console.error(`[Upload] Failed to init featured artist "${normName}":`, e.message));
            // Run AI enrichment in background
            ai_artist_service_1.AIArtistService.enrichArtistProfile(normName).then(async (enriched) => {
                await prisma_1.prisma.artist.update({
                    where: { name: normName },
                    data: {
                        bio: enriched.bio || `Featured artist on ${refinedMetadata.title}`,
                        imageUrl: enriched.imageUrl || null,
                        coverUrl: enriched.coverUrl || null,
                        birthDate: enriched.dob || null,
                        role: enriched.genre || null
                    }
                });
            }).catch(e => console.error(`[Upload] Background featured artist enrichment failed for "${normName}":`, e.message));
        }
        // Validate that the user exists before linking
        let validUserId = userId;
        if (userId) {
            const userExists = await prisma_1.prisma.user.findUnique({ where: { id: userId }, select: { id: true } });
            if (!userExists) {
                console.warn(`[Upload] userId "${userId}" not found in DB, uploading without user link.`);
                validUserId = undefined;
            }
        }
        const isExternalSource = !!(audioUrl && (audioUrl.includes('youtube.com') ||
            audioUrl.includes('youtu.be') ||
            audioUrl.includes('youtube-nocookie.com') ||
            audioUrl.includes('googlevideo.com') ||
            audioUrl.includes('cobalt') ||
            audioUrl.includes('/tunnel') ||
            !audioUrl.startsWith('http')));
        let finalCover = refinedMetadata.cover;
        if (finalCover) {
            finalCover = await (0, cloudinary_1.uploadUrlToCloudinary)(finalCover, 'zenify/covers') || undefined;
        }
        // Pre-insert duplicate check: reuse and update existing track instead of creating a duplicate
        const existingDuplicate = await deduplication_service_js_1.DeduplicationService.findExistingDuplicate(refinedMetadata.title, artist.name, fields.duration ? parseInt(fields.duration) : undefined);
        if (existingDuplicate) {
            console.log(`[Upload] Duplicate track detected for "${refinedMetadata.title}" by "${artist.name}". Updating existing track ${existingDuplicate.id}.`);
            const updated = await prisma_1.prisma.track.update({
                where: { id: existingDuplicate.id },
                data: {
                    audioUrl: (audioUrl && !isExternalSource) ? audioUrl : existingDuplicate.audioUrl,
                    coverUrl: finalCover || existingDuplicate.coverUrl,
                    lyrics: fields.lyrics || existingDuplicate.lyrics,
                    synced_lyrics: fields.synced_lyrics ? JSON.parse(fields.synced_lyrics) : existingDuplicate.synced_lyrics,
                    raw_lrc: fields.raw_lrc || existingDuplicate.raw_lrc,
                },
                include: { artist: true, album: true }
            });
            return updated;
        }
        const newTrack = await prisma_1.prisma.track.create({
            data: {
                title: refinedMetadata.title.trim(),
                artistId: artist.id,
                audioUrl: isExternalSource ? "" : audioUrl,
                coverUrl: finalCover || "https://images.unsplash.com/photo-1614613535308-eb5fbd3d2c17?q=80&w=600&auto=format&fit=crop",
                duration: fields.duration ? parseInt(fields.duration) : 180,
                genre: fields.genre && fields.genre !== 'Unknown' ? fields.genre : await ai_artist_service_1.AIArtistService.predictTrackGenre(refinedMetadata.title, artist.name),
                lyrics: fields.lyrics || "",
                description: fields.description || "",
                streams: 0,
                userId: validUserId,
                albumId: fields.albumId || null,
                // New Fields
                isUnlisted: fields.isUnlisted === 'true',
                allowDownloads: fields.allowDownloads === 'true',
                enableComments: fields.enableComments === 'true',
                releaseStatus: isExternalSource ? "PENDING" : (fields.releaseStatus || "PUBLISHED"),
                scheduledAt: fields.scheduledAt && !isNaN(new Date(fields.scheduledAt).getTime()) ? new Date(fields.scheduledAt) : null,
                copyrightLabel: fields.copyrightLabel || null,
                bpm: fields.bpm ? parseInt(fields.bpm) : null,
                key: fields.key || null,
                composers: fields.composers || null,
                featuredArtists: finalFeatured || null,
                synced_lyrics: fields.synced_lyrics ? JSON.parse(fields.synced_lyrics) : null,
                raw_lrc: fields.raw_lrc || null,
                releaseDate: (refinedMetadata.releaseDate && !isNaN(new Date(refinedMetadata.releaseDate).getTime()))
                    ? new Date(refinedMetadata.releaseDate)
                    : null,
            },
            include: { artist: true, album: true }
        });
        if (fields.lyrics || fields.synced_lyrics) {
            Promise.resolve().then(() => __importStar(require('../queues/romanization.queue.js'))).then(({ enqueueRomanization }) => {
                enqueueRomanization({ trackId: newTrack.id }).catch(() => { });
            });
        }
        if (isExternalSource) {
            await (0, import_queue_1.enqueueImport)({
                trackId: newTrack.id,
                youtubeUrl: audioUrl,
                title: refinedMetadata.title,
                artistName: artist.name,
                userId: validUserId
            });
        }
        return newTrack;
    }
    async importExternal(data, userId) {
        const fingerprint = `${data.title || ''}:${data.artistName || ''}`.toLowerCase().replace(/[^a-z0-9]/g, '');
        if (TrackService.trackImportLocks.has(fingerprint)) {
            console.log(`[Import] Waiting for existing import lock for track: ${fingerprint}`);
            await TrackService.trackImportLocks.get(fingerprint);
        }
        let lockResolver;
        TrackService.trackImportLocks.set(fingerprint, new Promise(resolve => lockResolver = resolve));
        try {
            return await this._importExternalCore(data, userId);
        }
        finally {
            lockResolver();
            TrackService.trackImportLocks.delete(fingerprint);
        }
    }
    async _importExternalCore(data, userId) {
        // Master Intake Intelligent Refinement
        const refined = {
            title: data.title || "External Track",
            artist: data.artistName || "Unknown Artist",
            album: data.albumTitle || "",
            cover: data.coverUrl || ""
        };
        external_metadata_service_1.ExternalMetadataService.refineMetadata(refined);
        console.log(`[Import] Refined Metadata:`, JSON.stringify(refined, null, 2));
        // Task 1, 2 & 3: Parallel AI & Metadata Resolution
        const genericAlbumTitles = ["", "single", "unknown album", "various artists", "unknown"];
        const currentAlbum = (refined.album || "").trim();
        const hasSubstantialAlbum = currentAlbum && !genericAlbumTitles.includes(currentAlbum.toLowerCase());
        const [resolved, iTunesMeta, classification] = await Promise.all([
            artist_mapping_service_1.ArtistMappingService.resolveArtist(refined.artist),
            external_metadata_service_1.ExternalMetadataService.searchITunesMetadata(refined.title, refined.artist, refined.album).catch(() => null),
            (!hasSubstantialAlbum)
                ? ai_artist_service_1.AIArtistService.classifyTrack(refined.title, refined.artist, refined.album, data.description || refined.description)
                : Promise.resolve({ isMovie: false, movieName: null })
        ]);
        if (iTunesMeta) {
            if (iTunesMeta.coverUrl && (!refined.cover || refined.cover.includes('ytimg.com'))) {
                refined.cover = iTunesMeta.coverUrl;
            }
            if (iTunesMeta.releaseDate)
                refined.releaseDate = iTunesMeta.releaseDate;
            if (iTunesMeta.genre && (!data.genre || data.genre === 'Unknown'))
                refined.genre = iTunesMeta.genre;
            if (iTunesMeta.album && (!refined.album || genericAlbumTitles.includes(refined.album.toLowerCase()))) {
                refined.album = iTunesMeta.album;
            }
        }
        let artist = null;
        if (resolved.id) {
            artist = await prisma_1.prisma.artist.findUnique({ where: { id: resolved.id } });
        }
        if (!artist) {
            const canonical = artist_1.CANONICAL_ARTISTS[resolved.name.toLowerCase()];
            artist = await prisma_1.prisma.artist.upsert({
                where: { name: resolved.name },
                update: {},
                create: {
                    name: resolved.name,
                    bio: canonical?.bio || "Generating music that resonates with the soul.",
                    birthDate: canonical?.birthDate ? new Date(canonical.birthDate) : null,
                    imageUrl: null,
                    coverUrl: null,
                    role: null
                }
            });
            // Trigger AI enrichment in background
            ai_artist_service_1.AIArtistService.enrichArtistProfile(resolved.name).then(async (enriched) => {
                await prisma_1.prisma.artist.update({
                    where: { id: artist.id },
                    data: {
                        bio: canonical?.bio || enriched.bio || "Generating music that resonates with the soul.",
                        birthDate: canonical?.birthDate ? new Date(canonical.birthDate) : enriched.dob,
                        imageUrl: enriched.imageUrl || null,
                        coverUrl: enriched.coverUrl || null,
                        role: enriched.genre || null
                    }
                });
            }).catch(e => console.error(`[Import] Background enrichment failed for ${resolved.name}:`, e.message));
        }
        // Extract other data from payload
        let audioUrl = data.audioUrl;
        if (audioUrl && audioUrl.includes('/stream-youtube') && audioUrl.includes('url=')) {
            try {
                const urlObj = new URL(audioUrl.startsWith('http') ? audioUrl : `http://localhost${audioUrl}`);
                const extracted = urlObj.searchParams.get('url');
                if (extracted) {
                    audioUrl = extracted;
                    console.log(`[Import] Extracted original YouTube URL from stream proxy: ${audioUrl}`);
                }
            }
            catch (err) {
                console.warn(`[Import] Failed to parse YouTube URL from stream proxy:`, err.message);
            }
        }
        const { genre, duration } = data;
        // Add detected secondary artists to featured
        const featuredFromAI = resolved.featuredNames?.join(', ') || '';
        const rawFeaturedArr = [data.featuredArtists, refined.featuredArtists, featuredFromAI]
            .filter(Boolean)
            .map(s => String(s))
            .flatMap(s => s.split(','))
            .map(s => s.trim())
            .filter(Boolean);
        const uniqueFeaturedNames = Array.from(new Set(rawFeaturedArr));
        const finalFeatured = uniqueFeaturedNames.join(', ');
        // Create profiles for featured artists so they have their own pages (background processing)
        for (const fn of uniqueFeaturedNames) {
            const normName = (0, artist_1.normalizeArtistName)(fn);
            await prisma_1.prisma.artist.upsert({
                where: { name: normName },
                update: {},
                create: {
                    name: normName,
                    bio: `Featured artist on ${refined.title}`,
                }
            }).catch(e => console.error(`[Import] Failed to init featured artist "${normName}":`, e.message));
            ai_artist_service_1.AIArtistService.enrichArtistProfile(normName).then(async (enriched) => {
                await prisma_1.prisma.artist.update({
                    where: { name: normName },
                    data: {
                        bio: enriched.bio || `Featured artist on ${refined.title}`,
                        imageUrl: enriched.imageUrl || null,
                        coverUrl: enriched.coverUrl || null,
                        birthDate: enriched.dob || null,
                        role: enriched.genre || null
                    }
                });
            }).catch(e => console.error(`[Import] Background featured artist enrichment failed for "${normName}":`, e.message));
        }
        // Create or find album if provided and valid
        let albumId = undefined;
        // Determine movie / single classification
        let albumTitleToUse = "";
        let isMovieAlbum = false;
        if (!hasSubstantialAlbum) {
            if (refined.album) {
                albumTitleToUse = refined.album.trim();
            }
            else if (classification.isMovie && classification.movieName) {
                albumTitleToUse = classification.movieName.trim();
                isMovieAlbum = true;
            }
            else {
                const match = (refined.title || '').match(/[\(\[]\s*From\s+["'“]?([^"'”\)\]]+)["'”]?\s*[\)\]]/i);
                if (match) {
                    albumTitleToUse = match[1].trim();
                    isMovieAlbum = true;
                }
            }
        }
        else {
            albumTitleToUse = currentAlbum;
            // CHECK if this album is a soundtrack or compilation
            const lowerAlbum = albumTitleToUse.toLowerCase();
            if (lowerAlbum.includes('soundtrack') ||
                lowerAlbum.includes('motion picture') ||
                lowerAlbum.includes('compilation') ||
                lowerAlbum.includes('various artists') ||
                lowerAlbum.includes('original score') ||
                lowerAlbum.includes('ost')) {
                isMovieAlbum = true;
            }
        }
        if (albumTitleToUse) {
            const fingerprint = albumTitleToUse.toLowerCase().replace(/[^a-z0-9]/g, '');
            console.log(`[Import] Processing album: ${albumTitleToUse} (Movie: ${isMovieAlbum}, Fingerprint: ${fingerprint})`);
            // Apply Lock to prevent race conditions during bulk imports
            if (TrackService.importLocks.has(fingerprint)) {
                await TrackService.importLocks.get(fingerprint);
            }
            let lockResolver;
            TrackService.importLocks.set(fingerprint, new Promise(resolve => lockResolver = resolve));
            try {
                // Find existing album strictly by exact title and artist for this release
                const existingAlbum = await prisma_1.prisma.album.findFirst({
                    where: {
                        artistId: artist.id,
                        title: { equals: albumTitleToUse, mode: 'insensitive' }
                    }
                });
                if (existingAlbum) {
                    console.log(`[Import] Found existing album: ${existingAlbum.title}`);
                    albumId = existingAlbum.id;
                }
                else if (albumTitleToUse && !genericAlbumTitles.includes(albumTitleToUse.toLowerCase()) && albumTitleToUse.toLowerCase() !== refined.title.toLowerCase()) {
                    console.log(`[Import] Creating album: ${albumTitleToUse}`);
                    const newAlbum = await prisma_1.prisma.album.create({
                        data: {
                            title: albumTitleToUse,
                            artistId: artist.id,
                            coverUrl: refined.cover
                        }
                    });
                    albumId = newAlbum.id;
                }
                else {
                    console.log(`[Import] Skipping album creation for single: ${albumTitleToUse}`);
                }
            }
            finally {
                lockResolver();
                TrackService.importLocks.delete(fingerprint);
            }
        }
        else {
            console.log(`[Import] Track classified as SINGLE. No album assigned.`);
        }
        // Validate that the user exists before linking
        let validUserId = userId;
        if (userId) {
            const userExists = await prisma_1.prisma.user.findUnique({ where: { id: userId }, select: { id: true } });
            if (!userExists) {
                console.warn(`[Import] userId "${userId}" not found in DB, importing without user link.`);
                validUserId = undefined;
            }
        }
        // Duplicate Check: Scoped strictly to this album release
        let existingTrack = await prisma_1.prisma.track.findFirst({
            where: {
                title: { equals: refined.title, mode: 'insensitive' },
                artistId: artist.id,
                ...(albumId ? { albumId } : { albumId: null }),
            },
            include: { artist: true, album: true }
        });
        if (existingTrack) {
            console.log(`[Import] Found existing track: "${existingTrack.title}" (ID: ${existingTrack.id}) for refined title: "${refined.title}"`);
        }
        else {
            console.log(`[Import] No existing track found for "${refined.title}". Creating new...`);
        }
        const isExternalSource = !!(audioUrl && (audioUrl.includes('youtube.com') ||
            audioUrl.includes('youtu.be') ||
            audioUrl.includes('youtube-nocookie.com') ||
            audioUrl.includes('googlevideo.com') ||
            audioUrl.includes('cobalt') ||
            audioUrl.includes('/tunnel') ||
            audioUrl.includes('saavncdn.com') ||
            audioUrl.includes('/stream') ||
            !audioUrl.startsWith('http')));
        const isApplePreview = !!(audioUrl && (audioUrl.includes('itunes.apple.com') ||
            audioUrl.includes('audio-ssl') ||
            audioUrl.includes('mzstatic') ||
            audioUrl.includes('apple.com')));
        let finalCover = refined.cover;
        if (finalCover && finalCover.startsWith('http') && !finalCover.includes('cloudinary.com')) {
            finalCover = await (0, cloudinary_1.uploadUrlToCloudinary)(finalCover, 'zenify/covers').catch(() => null) || finalCover;
        }
        let finalAudioUrl = audioUrl;
        // Direct streaming: Never download or upload direct CDN streams to R2
        if (finalAudioUrl && !isExternalSource && !isApplePreview && !finalAudioUrl.includes('saavncdn.com')) {
            finalAudioUrl = await (0, s3_1.uploadUrlToR2)(finalAudioUrl, 'zenify/tracks').catch(() => null) || finalAudioUrl;
        }
        // Always guarantee full audio stream URL (never save 30s Apple preview snippets)
        const streamYoutubeFallback = `/api/utils/stream-youtube?url=${encodeURIComponent(`${artist.name} - ${refined.title}`)}`;
        const effectiveAudioUrl = (finalAudioUrl && finalAudioUrl.startsWith('http') && !isApplePreview)
            ? finalAudioUrl
            : streamYoutubeFallback;
        const effectiveStatus = "PUBLISHED";
        const { AILyricsService } = await Promise.resolve().then(() => __importStar(require('./ai-lyrics.service.js')));
        const detectedSongLang = await AILyricsService.detectSongLanguageDetails({
            title: refined.title,
            artist: artist.name,
            album: albumTitleToUse
        }).catch(() => null);
        const resolvedLanguage = (detectedSongLang?.language || data.language || 'english').toLowerCase();
        if (existingTrack) {
            console.log(`[Import] Track "${refined.title}" already exists. Updating record...`);
            const coverUrlToSave = finalCover || existingTrack.coverUrl;
            const audioUrlToSave = (existingTrack.audioUrl && !existingTrack.audioUrl.includes('audio-ssl') && !existingTrack.audioUrl.includes('mzstatic') && !existingTrack.audioUrl.includes('apple.com'))
                ? existingTrack.audioUrl
                : effectiveAudioUrl;
            const updateData = {
                deletedAt: null, // Restore if it was soft-deleted
                audioUrl: audioUrlToSave,
                coverUrl: coverUrlToSave,
                language: resolvedLanguage,
                lyrics: data.lyrics || existingTrack.lyrics,
                synced_lyrics: data.synced_lyrics || existingTrack.synced_lyrics,
                raw_lrc: data.raw_lrc || existingTrack.raw_lrc,
                releaseStatus: effectiveStatus,
                isUnlisted: data.isUnlisted !== undefined ? data.isUnlisted : existingTrack.isUnlisted,
                createdAt: new Date(), // Bump so re-imported track appears in New Arrivals
                releaseDate: (refined.releaseDate && !isNaN(new Date(refined.releaseDate).getTime()))
                    ? new Date(refined.releaseDate)
                    : (existingTrack.releaseDate || null),
            };
            if (albumId) {
                updateData.albumId = albumId;
                updateData.trackNumber = data.trackNumber ? Number(data.trackNumber) : (existingTrack.trackNumber || 1);
            }
            const updated = await prisma_1.prisma.track.update({
                where: { id: existingTrack.id },
                data: updateData,
                include: { artist: true, album: true }
            });
            if (data.lyrics || data.synced_lyrics) {
                Promise.resolve().then(() => __importStar(require('../queues/romanization.queue.js'))).then(({ enqueueRomanization }) => {
                    enqueueRomanization({ trackId: updated.id }).catch(() => { });
                });
            }
            const isCdnStream = !!(updated.audioUrl && (updated.audioUrl.includes('saavncdn.com') || updated.audioUrl.includes('/stream')));
            const needsFullIntake = !isCdnStream && (isExternalSource || !updated.audioUrl || isApplePreview || updated.audioUrl.includes('itunes.apple.com') || updated.audioUrl.includes('audio-ssl'));
            if (needsFullIntake) {
                await (0, import_queue_1.enqueueImport)({
                    trackId: updated.id,
                    youtubeUrl: isApplePreview ? `${artist.name} - ${refined.title}` : (audioUrl || `${artist.name} - ${refined.title}`),
                    title: refined.title,
                    artistName: artist.name,
                    userId: validUserId,
                    isInstant: true
                });
            }
            return updated;
        }
        const newTrack = await prisma_1.prisma.track.create({
            data: {
                title: refined.title || "External Track",
                artistId: artist.id,
                albumId,
                language: resolvedLanguage,
                audioUrl: effectiveAudioUrl,
                coverUrl: finalCover || "https://images.unsplash.com/photo-1614613535308-eb5fbd3d2c17?q=80&w=600&auto=format&fit=crop",
                duration: duration ? Math.round(Number(duration)) : 180,
                trackNumber: data.trackNumber ? Number(data.trackNumber) : 1,
                genre: genre && genre !== 'Unknown' ? genre : await ai_artist_service_1.AIArtistService.predictTrackGenre(refined.title, artist.name),
                userId: validUserId,
                releaseStatus: effectiveStatus,
                scheduledAt: data.scheduledAt ? new Date(data.scheduledAt) : null,
                copyrightLabel: data.copyrightLabel || null,
                bpm: data.bpm ? parseInt(data.bpm) : null,
                key: data.key || null,
                composers: data.composers || null,
                featuredArtists: finalFeatured || null,
                lyrics: data.lyrics || null,
                synced_lyrics: data.synced_lyrics || null,
                raw_lrc: data.raw_lrc || null,
                releaseDate: (refined.releaseDate && !isNaN(new Date(refined.releaseDate).getTime()))
                    ? new Date(refined.releaseDate)
                    : null,
            },
            include: { artist: true, album: true }
        });
        const isNewCdnStream = !!(newTrack.audioUrl && (newTrack.audioUrl.includes('saavncdn.com') || newTrack.audioUrl.includes('/stream')));
        const needsFullIntake = !isNewCdnStream && (isExternalSource || !newTrack.audioUrl || isApplePreview || newTrack.audioUrl.includes('itunes.apple.com') || newTrack.audioUrl.includes('audio-ssl'));
        if (needsFullIntake) {
            await (0, import_queue_1.enqueueImport)({
                trackId: newTrack.id,
                youtubeUrl: isApplePreview ? `${artist.name} - ${refined.title}` : (audioUrl || `${artist.name} - ${refined.title}`),
                title: refined.title,
                artistName: artist.name,
                userId: validUserId,
                isInstant: true
            });
        }
        return newTrack;
    }
}
exports.TrackService = TrackService;
