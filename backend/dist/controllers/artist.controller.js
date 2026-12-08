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
exports.ArtistController = exports.updateArtistSchema = exports.createArtistSchema = void 0;
const prisma_1 = require("../utils/prisma");
const zod_1 = require("zod");
const artist_sync_1 = require("../utils/artist-sync");
const cloudinary_1 = require("../utils/cloudinary");
const artist_js_1 = require("../utils/artist.js");
exports.createArtistSchema = zod_1.z.object({
    name: zod_1.z.string().min(1),
    bio: zod_1.z.string().optional().nullable(),
    role: zod_1.z.string().optional().nullable(),
    birthDate: zod_1.z.string().optional().nullable(),
    imageUrl: zod_1.z.string().optional().nullable(),
    coverUrl: zod_1.z.string().optional().nullable(),
    verified: zod_1.z.boolean().optional().default(false),
    monthlyListeners: zod_1.z.number().optional().default(0),
    totalStreams: zod_1.z.number().optional().default(0),
});
exports.updateArtistSchema = zod_1.z.object({
    name: zod_1.z.string().min(1).optional(),
    bio: zod_1.z.string().optional().nullable(),
    role: zod_1.z.string().optional().nullable(),
    birthDate: zod_1.z.string().optional().nullable(),
    imageUrl: zod_1.z.string().optional().nullable(),
    coverUrl: zod_1.z.string().optional().nullable(),
    verified: zod_1.z.boolean().optional(),
    monthlyListeners: zod_1.z.number().optional(),
    totalStreams: zod_1.z.number().optional(),
});
class ArtistController {
    server;
    constructor(server) {
        this.server = server;
    }
    getAll = async (request, reply) => {
        try {
            const rawArtists = await prisma_1.prisma.artist.findMany({
                orderBy: [
                    { tracks: { _count: 'desc' } },
                    { name: 'asc' }
                ],
                include: {
                    _count: {
                        select: { tracks: true, albums: true }
                    }
                }
            });
            // Smart deduplication: group by base normalized name (e.g. "Anirudh Ravichander")
            const seenBaseNames = new Set();
            const uniqueArtists = [];
            for (const artist of rawArtists) {
                if ((0, artist_js_1.isFakeOrNumericArtistName)(artist.name))
                    continue;
                const baseName = artist.name
                    .toLowerCase()
                    .replace(/\s*&\s*.*/, '')
                    .replace(/\s*,\s*.*/, '')
                    .replace(/\s+feat\.?.*/, '')
                    .replace(/\s+ft\.?.*/, '')
                    .trim();
                if (!seenBaseNames.has(baseName)) {
                    seenBaseNames.add(baseName);
                    uniqueArtists.push(artist);
                }
            }
            // Lazy enrichment - fix images on the fly for canonical artists
            const artists = await Promise.all(uniqueArtists.map(a => (0, artist_sync_1.syncArtistMetadata)(a)));
            const response = JSON.parse(JSON.stringify(artists, (key, value) => typeof value === 'bigint' ? value.toString() : value));
            return reply.send(response);
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to fetch artists' });
        }
    };
    getOne = async (request, reply) => {
        try {
            const { id } = request.params;
            let artist = await prisma_1.prisma.artist.findUnique({
                where: { id },
                include: {
                    tracks: {
                        where: {
                            deletedAt: null,
                            OR: [
                                { releaseStatus: 'PUBLISHED' },
                                { releaseStatus: 'SCHEDULED', scheduledAt: { lte: new Date() } }
                            ]
                        },
                        orderBy: { createdAt: 'desc' },
                        include: { album: true }
                    },
                    albums: {
                        orderBy: { releaseDate: 'desc' }
                    }
                }
            });
            if (!artist) {
                const decoded = decodeURIComponent(id).trim();
                const isUUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);
                if (!isUUID && decoded.length > 0) {
                    let cleanName = decoded
                        .replace(/^itunes-artist-/, '')
                        .replace(/^itunes-/, '')
                        .replace(/^artist-/, '')
                        .replace(/^yt-artist-/, '')
                        .replace(/^sp-artist-/, '')
                        .replace(/^canonical-/, '')
                        .replace(/-/g, ' ')
                        .trim();
                    if ((0, artist_js_1.isFakeOrNumericArtistName)(cleanName)) {
                        const numMatch = decoded.match(/\d+/) || cleanName.match(/\d+/);
                        if (numMatch) {
                            try {
                                const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
                                const itLookup = await axios.get(`https://itunes.apple.com/lookup?id=${numMatch[0]}&country=IN`, { timeout: 3500 }).catch(() => null);
                                const realArtistName = itLookup?.data?.results?.[0]?.artistName;
                                if (realArtistName && !(0, artist_js_1.isFakeOrNumericArtistName)(realArtistName)) {
                                    cleanName = realArtistName.trim();
                                }
                            }
                            catch { }
                        }
                    }
                    if (!(0, artist_js_1.isFakeOrNumericArtistName)(cleanName)) {
                        artist = await prisma_1.prisma.artist.findFirst({
                            where: {
                                OR: [
                                    { name: { equals: cleanName, mode: 'insensitive' } },
                                    { name: { equals: decoded, mode: 'insensitive' } }
                                ]
                            },
                            include: {
                                tracks: {
                                    where: {
                                        deletedAt: null,
                                        OR: [
                                            { releaseStatus: 'PUBLISHED' },
                                            { releaseStatus: 'SCHEDULED', scheduledAt: { lte: new Date() } }
                                        ]
                                    },
                                    orderBy: { createdAt: 'desc' },
                                    include: { album: true }
                                },
                                albums: {
                                    orderBy: { releaseDate: 'desc' }
                                }
                            }
                        });
                        // If still not found and valid name, create new artist entity so this page never 404s
                        if (!artist) {
                            try {
                                artist = await prisma_1.prisma.artist.create({
                                    data: {
                                        name: cleanName,
                                        imageUrl: `https://ui-avatars.com/api/?name=${encodeURIComponent(cleanName)}&background=18181b&color=e11d48`,
                                        bio: `Artist profile for ${cleanName} on Zenify.`
                                    },
                                    include: {
                                        tracks: { where: { deletedAt: null }, orderBy: { createdAt: 'desc' }, include: { album: true } },
                                        albums: { orderBy: { releaseDate: 'desc' } }
                                    }
                                });
                                (0, artist_sync_1.syncArtistMetadata)(artist).catch(() => { });
                            }
                            catch {
                                artist = await prisma_1.prisma.artist.findFirst({
                                    where: { name: { equals: cleanName, mode: 'insensitive' } },
                                    include: {
                                        tracks: { where: { deletedAt: null }, orderBy: { createdAt: 'desc' }, include: { album: true } },
                                        albums: { orderBy: { releaseDate: 'desc' } }
                                    }
                                });
                            }
                        }
                    }
                }
            }
            if (!artist) {
                return reply.status(404).send({ error: 'Artist not found' });
            }
            // Find tracks where this artist is featured
            const featuredTracks = await prisma_1.prisma.track.findMany({
                where: {
                    featuredArtists: { contains: artist.name, mode: 'insensitive' },
                    deletedAt: null,
                    OR: [
                        { releaseStatus: 'PUBLISHED' },
                        { releaseStatus: 'SCHEDULED', scheduledAt: { lte: new Date() } }
                    ]
                },
                orderBy: { createdAt: 'desc' },
                include: { album: true }
            });
            // Merge featured tracks avoiding duplicates
            const existingTrackIds = new Set(artist.tracks.map(t => t.id));
            const mergedTracks = [...artist.tracks];
            for (const ft of featuredTracks) {
                if (!existingTrackIds.has(ft.id)) {
                    mergedTracks.push(ft);
                }
            }
            // Filter out duplicate or fake albums where album title equals a single track title and track count <= 1
            const validLocalAlbums = (artist.albums || []).filter(alb => {
                const isSingleTrackNamedAlbum = mergedTracks.some(t => t.title.trim().toLowerCase() === alb.title.trim().toLowerCase());
                return !isSingleTrackNamedAlbum;
            });
            // Parallel external catalog enrichment: Genuine Albums, Playlists, Top Songs
            const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
            const { SystemSettingsService } = await Promise.resolve().then(() => __importStar(require('../services/system-settings.service.js')));
            const rapidApiKey = await SystemSettingsService.getSpotifyApiKey();
            const [itunesAlbumsInRes, itunesAlbumsGlobalRes, itunesSongsInRes, itunesSongsGlobalRes, spotifyPlaylistsRes] = await Promise.allSettled([
                // 1. Regional albums and soundtracks from iTunes India
                axios.get(`https://itunes.apple.com/search`, {
                    params: { term: artist.name, entity: 'album', country: 'IN', limit: 50 },
                    timeout: 4500
                }).then(r => r.data?.results || []).catch(() => []),
                // 2. Global albums from iTunes
                axios.get(`https://itunes.apple.com/search`, {
                    params: { term: artist.name, entity: 'album', limit: 40 },
                    timeout: 4500
                }).then(r => r.data?.results || []).catch(() => []),
                // 3. Regional songs from iTunes India
                axios.get(`https://itunes.apple.com/search`, {
                    params: { term: artist.name, entity: 'song', country: 'IN', limit: 50 },
                    timeout: 4500
                }).then(r => r.data?.results || []).catch(() => []),
                // 4. Global songs from iTunes
                axios.get(`https://itunes.apple.com/search`, {
                    params: { term: artist.name, entity: 'song', limit: 30 },
                    timeout: 4500
                }).then(r => r.data?.results || []).catch(() => []),
                // 5. Spotify Playlists for this artist
                rapidApiKey ? axios.get('https://spotify81.p.rapidapi.com/search', {
                    params: { q: artist.name, type: 'playlists', limit: 25 },
                    headers: { 'x-rapidapi-key': rapidApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                    timeout: 5000
                }).then(r => r.data?.playlists?.items || []).catch(() => []) : Promise.resolve([])
            ]);
            const externalAlbums = [
                ...(itunesAlbumsInRes.status === 'fulfilled' ? itunesAlbumsInRes.value : []),
                ...(itunesAlbumsGlobalRes.status === 'fulfilled' ? itunesAlbumsGlobalRes.value : [])
            ];
            const externalSongs = [
                ...(itunesSongsInRes.status === 'fulfilled' ? itunesSongsInRes.value : []),
                ...(itunesSongsGlobalRes.status === 'fulfilled' ? itunesSongsGlobalRes.value : [])
            ];
            const rawPlaylists = spotifyPlaylistsRes.status === 'fulfilled' ? spotifyPlaylistsRes.value : [];
            // Map and merge authentic albums (retaining all language releases & distinct collections)
            const seenCollectionIds = new Set(validLocalAlbums.map(a => a.id));
            const seenAlbumKeys = new Set(validLocalAlbums.map(a => `${(a.title || '').toLowerCase().trim()}:::${a.id}`));
            const enrichedAlbums = [...validLocalAlbums];
            const isAuthenticArtistRelease = (rawArtist, targetName) => {
                const a = (rawArtist || '').toLowerCase().trim();
                const t = (targetName || '').toLowerCase().trim();
                if (!a || !t)
                    return false;
                if (a === t || a.includes(t) || t.includes(a))
                    return true;
                const tWords = t.split(/\s+/).filter(w => w.length > 2);
                return tWords.length > 0 && tWords.every(w => a.includes(w));
            };
            for (const col of externalAlbums) {
                const albTitle = (col.collectionName || '').trim();
                const albArtist = col.artistName || '';
                const colId = `itunes-album-${col.collectionId}`;
                if (!albTitle || seenCollectionIds.has(colId))
                    continue;
                // Strict artist verification: Only albums where this artist is credited belong to this artist
                if (!isAuthenticArtistRelease(albArtist, artist.name))
                    continue;
                seenCollectionIds.add(colId);
                const artwork = col.artworkUrl100 ? col.artworkUrl100.replace('100x100bb', '1000x1000bb') : '';
                const count = col.trackCount || 1;
                enrichedAlbums.push({
                    id: colId,
                    title: albTitle,
                    coverUrl: artwork,
                    releaseDate: col.releaseDate ? new Date(col.releaseDate) : new Date(),
                    trackCount: count,
                    genre: col.primaryGenreName || 'Soundtrack',
                    artistId: artist.id,
                    isSingle: count <= 1 || albTitle.toLowerCase().includes('single'),
                    isVirtual: true
                });
            }
            // Map Spotify Playlists
            const artistPlaylists = rawPlaylists
                .map((p) => {
                const pl = p.data || p;
                const uri = pl.uri || '';
                const playlistId = uri.replace('spotify:playlist:', '');
                const name = pl.name || '';
                const cover = pl.images?.items?.[0]?.sources?.[0]?.url || pl.images?.[0]?.url || '';
                if (!playlistId || !name)
                    return null;
                return {
                    id: `sp-playlist-${playlistId}`,
                    name,
                    title: name,
                    description: pl.description || `Featuring ${artist.name}`,
                    coverUrl: cover,
                    owner: pl.ownerV2?.data?.name || pl.owner?.name || 'Spotify',
                    isVirtual: true
                };
            })
                .filter(Boolean);
            // Merge Top Tracks: DB tracks first, then external catalog tracks
            const seenTrackTitles = new Set(mergedTracks.map(t => t.title.toLowerCase().trim()));
            const allTopTracks = [...mergedTracks];
            for (const s of externalSongs) {
                const cleanTitle = (s.trackName || '').trim();
                const norm = cleanTitle.toLowerCase();
                if (!norm || seenTrackTitles.has(norm))
                    continue;
                seenTrackTitles.add(norm);
                const trackArtist = (0, artist_js_1.cleanArtistNames)(s.artistName || artist.name);
                const albumTitle = s.collectionName || 'Soundtrack';
                const art = s.artworkUrl100 ? s.artworkUrl100.replace('100x100bb', '1000x1000bb') : '';
                const instantAudioUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(`${trackArtist} - ${cleanTitle}`)}&title=${encodeURIComponent(cleanTitle)}&artist=${encodeURIComponent(trackArtist)}&album=${encodeURIComponent(albumTitle)}`;
                allTopTracks.push({
                    id: `itunes-${s.trackId}`,
                    title: cleanTitle,
                    artist: { id: artist.id, name: trackArtist },
                    artistId: artist.id,
                    duration: s.trackTimeMillis ? Math.round(s.trackTimeMillis / 1000) : 180,
                    coverUrl: art,
                    audioUrl: instantAudioUrl,
                    previewUrl: s.previewUrl || undefined,
                    album: {
                        id: s.collectionId ? `itunes-album-${s.collectionId}` : `itunes-col-${s.trackId}`,
                        title: albumTitle,
                        coverUrl: art
                    },
                    isVirtual: true
                });
            }
            const responseObj = {
                ...artist,
                tracks: allTopTracks,
                topTracks: allTopTracks.slice(0, 30),
                albums: enrichedAlbums,
                playlists: artistPlaylists,
                trackCount: allTopTracks.length
            };
            const response = JSON.parse(JSON.stringify(responseObj, (key, value) => typeof value === 'bigint' ? value.toString() : value));
            return reply.send(response);
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to fetch artist' });
        }
    };
    create = async (request, reply) => {
        try {
            const data = exports.createArtistSchema.parse(request.body);
            // Check if artist with this name already exists to avoid Prisma crash
            const existing = await prisma_1.prisma.artist.findUnique({
                where: { name: data.name }
            });
            if (existing) {
                return reply.status(400).send({ error: 'An artist with this name already exists.' });
            }
            // Auto-fetch missing details via AI / Web Scraping
            let bioToSave = data.bio;
            let dobToSave = (data.birthDate && data.birthDate.trim() !== "") ? new Date(data.birthDate) : null;
            let finalImageUrl = data.imageUrl || null;
            let finalCoverUrl = data.coverUrl || null;
            let roleToSave = data.role;
            if (!bioToSave || !dobToSave || !finalImageUrl || !finalCoverUrl || !roleToSave) {
                try {
                    const { AIArtistService } = await Promise.resolve().then(() => __importStar(require('../services/ai-artist.service.js')));
                    const enriched = await AIArtistService.enrichArtistProfile(data.name);
                    if (!bioToSave && enriched.bio)
                        bioToSave = enriched.bio;
                    if (!dobToSave && enriched.dob)
                        dobToSave = enriched.dob;
                    if (!finalImageUrl && enriched.imageUrl)
                        finalImageUrl = enriched.imageUrl;
                    if (!finalCoverUrl && enriched.coverUrl)
                        finalCoverUrl = enriched.coverUrl;
                    if (!roleToSave && enriched.genre)
                        roleToSave = enriched.genre;
                }
                catch (enrichErr) {
                    request.log.warn(`[ArtistController] AI enrichment failed for ${data.name}`);
                }
            }
            const imageUrl = finalImageUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(finalImageUrl, 'zenify/artists/profile') : null;
            const coverUrl = finalCoverUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(finalCoverUrl, 'zenify/artists/banner') : null;
            const artist = await prisma_1.prisma.artist.create({
                data: {
                    name: data.name,
                    bio: bioToSave,
                    role: roleToSave,
                    imageUrl,
                    coverUrl,
                    verified: data.verified ?? false,
                    birthDate: dobToSave,
                    monthlyListeners: data.monthlyListeners || 0,
                    totalStreams: BigInt(data.totalStreams || 0),
                }
            });
            // Reliable serialization for BigInt
            const response = JSON.parse(JSON.stringify(artist, (key, value) => typeof value === 'bigint' ? value.toString() : value));
            return reply.status(201).send(response);
        }
        catch (error) {
            if (error instanceof zod_1.z.ZodError) {
                return reply.status(400).send({ error: error.format() });
            }
            // Handle unique constraint violation specifically if findUnique was bypassed
            if (error.code === 'P2002') {
                return reply.status(400).send({ error: 'An artist with this name already exists.' });
            }
            request.log.error(error);
            return reply.status(500).send({ error: error.message || 'Failed to create artist' });
        }
    };
    update = async (request, reply) => {
        try {
            const { id } = request.params;
            const data = exports.updateArtistSchema.parse(request.body);
            const existing = await prisma_1.prisma.artist.findUnique({ where: { id } });
            if (!existing) {
                return reply.status(404).send({ error: 'Artist not found' });
            }
            const imageUrl = data.imageUrl !== undefined ? (data.imageUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(data.imageUrl, 'zenify/artists/profile') : null) : undefined;
            const coverUrl = data.coverUrl !== undefined ? (data.coverUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(data.coverUrl, 'zenify/artists/banner') : null) : undefined;
            const artist = await prisma_1.prisma.artist.update({
                where: { id },
                data: {
                    name: data.name,
                    bio: data.bio,
                    role: data.role,
                    imageUrl,
                    coverUrl,
                    verified: data.verified,
                    birthDate: data.birthDate === null ? null : (data.birthDate ? new Date(data.birthDate) : undefined),
                    monthlyListeners: data.monthlyListeners,
                    totalStreams: data.totalStreams !== undefined ? BigInt(data.totalStreams) : undefined,
                }
            });
            // Cleanup old assets if they were replaced
            if (imageUrl !== undefined && existing.imageUrl && existing.imageUrl !== imageUrl) {
                await (0, cloudinary_1.deleteFromCloudinary)(existing.imageUrl);
            }
            if (coverUrl !== undefined && existing.coverUrl && existing.coverUrl !== coverUrl) {
                await (0, cloudinary_1.deleteFromCloudinary)(existing.coverUrl);
            }
            const response = JSON.parse(JSON.stringify(artist, (key, value) => typeof value === 'bigint' ? value.toString() : value));
            return reply.send(response);
        }
        catch (error) {
            if (error instanceof zod_1.z.ZodError) {
                return reply.status(400).send({ error: error.format() });
            }
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to update artist' });
        }
    };
    delete = async (request, reply) => {
        try {
            const { id } = request.params;
            const existing = await prisma_1.prisma.artist.findUnique({ where: { id } });
            if (!existing) {
                return reply.status(404).send({ error: 'Artist not found' });
            }
            // Check if artist has tracks or albums
            const tracksCount = await prisma_1.prisma.track.count({ where: { artistId: id, deletedAt: null } });
            const albumsCount = await prisma_1.prisma.album.count({ where: { artistId: id } });
            if (tracksCount > 0 || albumsCount > 0) {
                return reply.status(400).send({
                    error: `Cannot delete artist. They have ${tracksCount} tracks and ${albumsCount} albums. Move or delete them first.`
                });
            }
            // Delete old Cloudinary assets
            if (existing.imageUrl) {
                await (0, cloudinary_1.deleteFromCloudinary)(existing.imageUrl);
            }
            if (existing.coverUrl) {
                await (0, cloudinary_1.deleteFromCloudinary)(existing.coverUrl);
            }
            await prisma_1.prisma.artist.delete({
                where: { id }
            });
            return reply.status(204).send();
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to delete artist' });
        }
    };
    getLiked = async (request, reply) => {
        try {
            const userId = request.user?.id;
            if (!userId)
                return reply.status(401).send({ error: 'Unauthorized' });
            const prefs = await prisma_1.prisma.userPreferences.findUnique({
                where: { userId }
            });
            const favs = Array.isArray(prefs?.favoriteArtists) ? prefs.favoriteArtists : [];
            return reply.send(favs);
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to get liked artists' });
        }
    };
    toggleLike = async (request, reply) => {
        try {
            const userId = request.user?.id;
            if (!userId)
                return reply.status(401).send({ error: 'Unauthorized' });
            const artistId = request.params.id;
            const body = request.body || {};
            let prefs = await prisma_1.prisma.userPreferences.findUnique({
                where: { userId }
            });
            if (!prefs) {
                prefs = await prisma_1.prisma.userPreferences.create({
                    data: { userId, favoriteArtists: [] }
                });
            }
            const currentFavorites = Array.isArray(prefs.favoriteArtists)
                ? [...prefs.favoriteArtists]
                : [];
            const targetName = (body.name || body.title || '').trim().toLowerCase();
            const existingIndex = currentFavorites.findIndex((f) => {
                if (f.id === artistId)
                    return true;
                const fn = (f.name || '').trim().toLowerCase();
                return targetName && fn === targetName;
            });
            const dbArtist = await prisma_1.prisma.artist.findFirst({
                where: {
                    OR: [
                        { id: artistId },
                        ...(targetName ? [{ name: { equals: body.name || body.title, mode: 'insensitive' } }] : [])
                    ]
                }
            });
            if (existingIndex >= 0) {
                currentFavorites.splice(existingIndex, 1);
                await prisma_1.prisma.userPreferences.update({
                    where: { userId },
                    data: { favoriteArtists: currentFavorites }
                });
                if (dbArtist) {
                    await prisma_1.prisma.artist.update({
                        where: { id: dbArtist.id },
                        data: { follower_count: { decrement: 1 } }
                    }).catch(() => { });
                }
                return reply.send({ liked: false, artistId, favoriteArtists: currentFavorites });
            }
            else {
                const resolvedName = (body.name || body.title || dbArtist?.name || 'Artist').trim();
                const resolvedImage = body.imageUrl || body.coverUrl || body.image || body.avatarUrl || dbArtist?.imageUrl || dbArtist?.coverUrl || '';
                const artistItem = {
                    id: dbArtist?.id || artistId,
                    name: resolvedName,
                    image: resolvedImage,
                    source: 'user'
                };
                currentFavorites.unshift(artistItem);
                await prisma_1.prisma.userPreferences.update({
                    where: { userId },
                    data: { favoriteArtists: currentFavorites }
                });
                if (dbArtist) {
                    await prisma_1.prisma.artist.update({
                        where: { id: dbArtist.id },
                        data: { follower_count: { increment: 1 } }
                    }).catch(() => { });
                }
                return reply.send({ liked: true, artistId, artist: artistItem, favoriteArtists: currentFavorites });
            }
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to toggle artist like' });
        }
    };
}
exports.ArtistController = ArtistController;
