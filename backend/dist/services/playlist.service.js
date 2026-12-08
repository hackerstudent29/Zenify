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
exports.PlaylistService = void 0;
const prisma_1 = require("../utils/prisma");
const cloudinary_1 = require("../utils/cloudinary");
class PlaylistService {
    server;
    constructor(server) {
        this.server = server;
    }
    async create(userId, data) {
        const coverUrl = data.coverUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(data.coverUrl, 'zenify/playlists') : data.coverUrl;
        return prisma_1.prisma.playlist.create({
            data: {
                ...data,
                coverUrl,
                userId,
            },
        });
    }
    async findAllPublic(limit = 20) {
        return prisma_1.prisma.playlist.findMany({
            where: { isPublic: true },
            take: limit,
            orderBy: { createdAt: 'desc' },
            include: {
                _count: { select: { tracks: true } },
                user: { select: { id: true, name: true, username: true, avatarUrl: true } },
                tracks: {
                    where: {
                        track: { deletedAt: null }
                    },
                    include: {
                        track: {
                            select: { coverUrl: true }
                        }
                    },
                    orderBy: { addedAt: 'asc' },
                    take: 4
                }
            },
        });
    }
    async findMyPlaylists(userId) {
        return prisma_1.prisma.playlist.findMany({
            where: { userId },
            orderBy: { updatedAt: 'desc' },
            include: {
                _count: { select: { tracks: true } },
                tracks: {
                    where: {
                        track: { deletedAt: null }
                    },
                    include: {
                        track: {
                            select: { coverUrl: true }
                        }
                    },
                    orderBy: { addedAt: 'asc' },
                    take: 4
                }
            }
        });
    }
    async findOne(id, requestingUserId, userRole) {
        if (id.startsWith('saavn-playlist-album-')) {
            const albId = id.replace(/^saavn-playlist-album-/, '');
            try {
                const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
                const res = await axios.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'content.getAlbumDetails', albumid: albId, _format: 'json', ctx: 'web6dot0' },
                    headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
                    timeout: 8000
                });
                const data = res.data;
                const rawSongs = data?.songs || [];
                const plTitle = `${data?.title || data?.name || 'Soundtrack'} (OST & Soundtracks)`;
                const plCover = (data?.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
                const tracks = rawSongs.map((s, idx) => {
                    const title = s.song || s.title;
                    const artistName = s.singers || s.primary_artists || s.more_info?.primary_artists || (data?.music || 'Various Artists');
                    const cover = (s.image || s.more_info?.image || plCover || '').replace('150x150', '500x500');
                    const dur = parseInt(s.duration || s.more_info?.duration, 10) || 180;
                    return {
                        id: `saavn-${s.id || idx}`,
                        title,
                        duration: dur,
                        coverUrl: cover,
                        artist: { name: artistName },
                        artists: [{ name: artistName }],
                        album: { title: s.album || s.more_info?.album || plTitle, coverUrl: cover },
                        audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${title}`)}`,
                        isVirtual: true,
                        trackNumber: idx + 1
                    };
                });
                return {
                    id,
                    name: plTitle,
                    title: plTitle,
                    description: `Official Motion Picture Soundtrack & BGMs • ${data?.music || 'Soundtrack'}`,
                    coverUrl: plCover,
                    isPublic: true,
                    tracks: tracks.map((t) => ({ track: t })),
                    user: {
                        id: 'saavn-soundtrack',
                        name: data?.music || 'Soundtrack Curator',
                        username: 'soundtrack'
                    },
                    _count: { tracks: tracks.length }
                };
            }
            catch (err) {
                console.warn('[PlaylistService] Saavn album playlist error:', err.message);
            }
        }
        if (id.startsWith('saavn-playlist-') || id.startsWith('saavn-')) {
            const listId = id.replace(/^saavn-playlist-/, '').replace(/^saavn-/, '');
            try {
                const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
                const res = await axios.get('https://www.jiosaavn.com/api.php', {
                    params: { __call: 'playlist.getDetails', listid: listId, _format: 'json', ctx: 'web6dot0' },
                    headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
                    timeout: 8000
                });
                const data = res.data;
                const rawSongs = data?.songs || data?.list || [];
                const plTitle = data?.listname || data?.title || 'JioSaavn Playlist';
                const plCover = (data?.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
                const tracks = rawSongs.map((s, idx) => {
                    const title = s.song || s.title;
                    const artistName = s.singers || s.primary_artists || s.more_info?.primary_artists || 'Unknown Artist';
                    const cover = (s.image || s.more_info?.image || plCover || '').replace('150x150', '500x500');
                    const dur = parseInt(s.duration || s.more_info?.duration, 10) || 180;
                    return {
                        id: `saavn-${s.id || idx}`,
                        title,
                        duration: dur,
                        coverUrl: cover,
                        artist: { name: artistName },
                        artists: [{ name: artistName }],
                        album: { title: s.album || s.more_info?.album || plTitle, coverUrl: cover },
                        audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${title}`)}`,
                        isVirtual: true,
                        trackNumber: idx + 1
                    };
                });
                return {
                    id,
                    name: plTitle,
                    title: plTitle,
                    description: data?.description || `${tracks.length} songs`,
                    coverUrl: plCover,
                    isPublic: true,
                    tracks: tracks.map((t) => ({ track: t })),
                    user: {
                        id: 'saavn-curator',
                        name: data?.firstname ? `${data.firstname} ${data.lastname || ''}`.trim() : (data?.username || 'JioSaavn'),
                        username: data?.username || 'jiosaavn'
                    },
                    _count: { tracks: tracks.length }
                };
            }
            catch (err) {
                console.warn('[PlaylistService] Saavn playlist error:', err.message);
            }
        }
        if (id.startsWith('sp-playlist-') || id.startsWith('sp-')) {
            const spId = id.replace(/^sp-playlist-/, '').replace(/^sp-/, '');
            try {
                const { default: axios } = await Promise.resolve().then(() => __importStar(require('axios')));
                const { SystemSettingsService } = await Promise.resolve().then(() => __importStar(require('./system-settings.service.js')));
                const rapidApiKey = await SystemSettingsService.getSpotifyApiKey();
                const [infoRes, tracksRes] = await Promise.allSettled([
                    axios.get('https://spotify81.p.rapidapi.com/playlist', {
                        params: { id: spId },
                        headers: { 'x-rapidapi-key': rapidApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                        timeout: 8000
                    }),
                    axios.get('https://spotify81.p.rapidapi.com/playlist_tracks', {
                        params: { id: spId, offset: 0, limit: 50 },
                        headers: { 'x-rapidapi-key': rapidApiKey, 'x-rapidapi-host': 'spotify81.p.rapidapi.com' },
                        timeout: 8000
                    })
                ]);
                const info = infoRes.status === 'fulfilled' ? infoRes.value.data : null;
                const items = tracksRes.status === 'fulfilled' ? (tracksRes.value.data?.items || []) : [];
                const tracks = items.map((item, idx) => {
                    const t = item.track || item;
                    const artists = (t.artists || []).map((a) => ({ name: a.name }));
                    const cover = t.album?.images?.[0]?.url || t.album?.images?.[1]?.url || '';
                    const artistName = artists.map((a) => a.name).join(', ') || 'Unknown Artist';
                    return {
                        id: `sp-${t.id || idx}`,
                        title: t.name,
                        duration: Math.round((t.duration_ms || 180000) / 1000),
                        coverUrl: cover,
                        artist: { name: artistName },
                        artists,
                        album: { title: t.album?.name || 'Spotify Playlist', coverUrl: cover },
                        audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${t.name}`)}`,
                        isVirtual: true,
                        trackNumber: idx + 1
                    };
                });
                // Ultra-Fast Local DB search for playlist tracks (<5-10ms)
                // If any of these songs were downloaded or imported from search, link the real local audio immediately!
                const trackTitles = tracks.map((t) => t.title).filter(Boolean);
                if (trackTitles.length > 0) {
                    try {
                        const localMatches = await prisma_1.prisma.track.findMany({
                            where: {
                                deletedAt: null,
                                title: { in: trackTitles, mode: 'insensitive' },
                                audioUrl: { not: '' }
                            },
                            include: { artist: true },
                            take: 100
                        });
                        if (localMatches.length > 0) {
                            for (const t of tracks) {
                                const cleanTTitle = (t.title || '').trim().toLowerCase();
                                const cleanTArtist = (t.artist?.name || '').trim().toLowerCase();
                                const match = localMatches.find(lm => {
                                    const lmTitle = (lm.title || '').trim().toLowerCase();
                                    const lmArtist = (lm.artist?.name || '').trim().toLowerCase();
                                    const isTitleMatch = lmTitle === cleanTTitle;
                                    const isArtistMatch = !cleanTArtist || lmArtist.includes(cleanTArtist) || cleanTArtist.includes(lmArtist);
                                    return isTitleMatch && isArtistMatch;
                                });
                                if (match && match.audioUrl && !match.audioUrl.includes('audio-ssl') && !match.audioUrl.includes('mzstatic') && !match.audioUrl.includes('itunes.apple.com')) {
                                    t.id = match.id;
                                    t.audioUrl = match.audioUrl;
                                    t.isVirtual = false;
                                    t.isLocalAvailable = true;
                                    if (match.duration)
                                        t.duration = match.duration;
                                    if (match.coverUrl)
                                        t.coverUrl = match.coverUrl;
                                }
                            }
                        }
                    }
                    catch (e) {
                        console.warn('[PlaylistService] Local track enrichment error:', e.message);
                    }
                }
                const plTitle = info?.name || 'Spotify Playlist';
                const plDesc = info?.description || 'Curated Spotify Playlist';
                const plCover = info?.images?.[0]?.url || tracks[0]?.coverUrl || '';
                const plOwner = info?.owner?.display_name || 'Spotify';
                return {
                    id,
                    name: plTitle,
                    title: plTitle,
                    description: plDesc,
                    coverUrl: plCover,
                    isPublic: true,
                    tracks: tracks.map((t, i) => ({
                        trackId: t.id,
                        order: i,
                        track: t
                    })),
                    user: { name: plOwner, username: plOwner.toLowerCase().replace(/\s+/g, '_') }
                };
            }
            catch (spErr) {
                console.warn(`[PlaylistService] Failed to load Spotify playlist ${spId}:`, spErr.message);
            }
        }
        const playlist = await prisma_1.prisma.playlist.findUnique({
            where: { id },
            include: {
                tracks: {
                    where: {
                        track: { deletedAt: null }
                    },
                    include: {
                        track: {
                            select: {
                                id: true,
                                title: true,
                                coverUrl: true,
                                audioUrl: true,
                                duration: true,
                                genre: true,
                                streams: true,
                                releaseStatus: true,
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
                                artist: { select: { id: true, name: true, imageUrl: true } },
                                album: { select: { id: true, title: true, coverUrl: true, palette: true } }
                            }
                        },
                    },
                    orderBy: { addedAt: 'asc' }
                },
                user: { select: { id: true, name: true, username: true, avatarUrl: true } }
            },
        });
        if (!playlist)
            throw this.server.httpErrors.notFound('Playlist not found');
        // Prevent unauthorized access to private playlists
        if (!playlist.isPublic && playlist.userId !== requestingUserId && userRole !== 'ADMIN') {
            throw this.server.httpErrors.notFound('Playlist not found');
        }
        // Sanitize tracks: upgrade any legacy 30s previews or empty audioUrls to full stream proxy
        if (playlist.tracks) {
            for (const pt of playlist.tracks) {
                if (pt.track) {
                    const audioUrl = pt.track.audioUrl || '';
                    const isPreviewUrl = audioUrl.includes('audio-ssl') || audioUrl.includes('mzstatic') || audioUrl.includes('itunes.apple.com');
                    if (!audioUrl || isPreviewUrl) {
                        pt.track.audioUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(`${pt.track.artist?.name || ''} - ${pt.track.title}`)}`;
                    }
                }
            }
        }
        return playlist;
    }
    async update(id, userId, data) {
        const playlist = await prisma_1.prisma.playlist.findUnique({ where: { id } });
        if (!playlist)
            throw this.server.httpErrors.notFound('Playlist not found');
        if (playlist.userId !== userId)
            throw this.server.httpErrors.forbidden('Not your playlist');
        const coverUrl = data.coverUrl !== undefined ? (data.coverUrl ? await (0, cloudinary_1.uploadUrlToCloudinary)(data.coverUrl, 'zenify/playlists') : null) : undefined;
        const updated = await prisma_1.prisma.playlist.update({
            where: { id },
            data: {
                ...data,
                coverUrl
            },
        });
        // Cleanup old cover if replaced
        if (coverUrl !== undefined && playlist.coverUrl && playlist.coverUrl !== coverUrl) {
            await (0, cloudinary_1.deleteFromCloudinary)(playlist.coverUrl);
        }
        return updated;
    }
    async delete(id, userId) {
        const playlist = await prisma_1.prisma.playlist.findUnique({ where: { id } });
        if (!playlist)
            throw this.server.httpErrors.notFound('Playlist not found');
        if (playlist.userId !== userId)
            throw this.server.httpErrors.forbidden('Not your playlist');
        if (playlist.coverUrl) {
            await (0, cloudinary_1.deleteFromCloudinary)(playlist.coverUrl);
        }
        return prisma_1.prisma.playlist.delete({ where: { id } });
    }
    async addTrack(playlistId, trackId, userId, metadata) {
        const playlist = await prisma_1.prisma.playlist.findUnique({ where: { id: playlistId } });
        if (!playlist)
            throw this.server.httpErrors.notFound('Playlist not found');
        if (playlist.userId !== userId)
            throw this.server.httpErrors.forbidden('Not your playlist');
        // Ensure track exists in PostgreSQL
        let realTrackId = trackId;
        const exists = await prisma_1.prisma.track.findUnique({ where: { id: trackId } });
        if (!exists) {
            try {
                const resolved = await this.server.trackService?.ensureTrack(trackId, metadata);
                if (resolved?.id) {
                    realTrackId = resolved.id;
                }
            }
            catch (err) {
                console.warn('[PlaylistService] ensureTrack failed for track:', trackId, err.message);
            }
        }
        // Check if track already exists in playlist
        const existing = await prisma_1.prisma.playlistTrack.findFirst({
            where: {
                playlistId,
                OR: [
                    { trackId: realTrackId },
                    { trackId: trackId }
                ]
            }
        });
        if (existing) {
            throw this.server.httpErrors.conflict('This song is already in your playlist');
        }
        return prisma_1.prisma.playlistTrack.create({
            data: {
                playlistId,
                trackId: realTrackId,
            }
        });
    }
    async removeTrack(playlistId, trackId, userId) {
        const playlist = await prisma_1.prisma.playlist.findUnique({ where: { id: playlistId } });
        if (!playlist)
            throw this.server.httpErrors.notFound('Playlist not found');
        if (playlist.userId !== userId)
            throw this.server.httpErrors.forbidden('Not your playlist');
        return prisma_1.prisma.playlistTrack.deleteMany({
            where: {
                playlistId,
                trackId
            }
        });
    }
    async importFromUrl(userId, inputUrl) {
        let url = (inputUrl || '').trim();
        if (!url)
            throw this.server.httpErrors.badRequest('Playlist URL is required');
        // 1. Check if Spotify playlist link
        if (url.includes('spotify.com/playlist/')) {
            const match = url.match(/playlist\/([a-zA-Z0-9]+)/);
            if (match && match[1]) {
                const spId = match[1];
                const resolved = await this.findOne(`sp-${spId}`, userId);
                if (resolved && resolved.tracks) {
                    const created = await prisma_1.prisma.playlist.create({
                        data: {
                            name: resolved.name || resolved.title || 'Imported Spotify Playlist',
                            description: (resolved.description || 'Imported from Spotify').slice(0, 500),
                            coverUrl: resolved.coverUrl,
                            userId,
                            isPublic: true,
                        }
                    });
                    for (const pt of resolved.tracks) {
                        const tr = pt.track || pt;
                        if (!tr)
                            continue;
                        let realTrackId = tr.id;
                        const exists = await prisma_1.prisma.track.findUnique({ where: { id: tr.id } });
                        if (!exists) {
                            try {
                                const ensured = await this.server.trackService?.ensureTrack(tr.id, {
                                    title: tr.title,
                                    artist: tr.artist?.name || tr.artistName || 'Unknown Artist',
                                    album: tr.album?.title || tr.album,
                                    duration: tr.duration,
                                    coverUrl: tr.coverUrl
                                });
                                if (ensured?.id)
                                    realTrackId = ensured.id;
                            }
                            catch (_) { }
                        }
                        try {
                            await prisma_1.prisma.playlistTrack.create({
                                data: {
                                    playlistId: created.id,
                                    trackId: realTrackId,
                                }
                            });
                        }
                        catch (_) { }
                    }
                    return this.findOne(created.id, userId);
                }
            }
        }
        // 2. YouTube & YouTube Music playlist extraction
        if (url.includes('music.youtube.com')) {
            url = url.replace('music.youtube.com', 'www.youtube.com');
        }
        if (!url.startsWith('http://') && !url.startsWith('https://')) {
            url = `https://www.youtube.com/playlist?list=${url}`;
        }
        const { runYtDlp } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
        let stdout = '';
        try {
            const res = await runYtDlp([
                '--socket-timeout', '20',
                '--no-check-certificates',
                '--dump-single-json',
                '--flat-playlist',
                '--no-warnings',
                url
            ], { timeout: 40000, maxBuffer: 15 * 1024 * 1024 });
            stdout = res.stdout;
        }
        catch (ytErr) {
            throw this.server.httpErrors.badRequest(`Failed to extract YouTube playlist: ${ytErr.message?.slice(0, 100)}`);
        }
        let parsedData = null;
        try {
            parsedData = JSON.parse(stdout);
        }
        catch (_) {
            throw this.server.httpErrors.badRequest('Could not parse YouTube playlist metadata');
        }
        const plTitle = parsedData?.title || 'Imported YouTube Playlist';
        const plDesc = (parsedData?.description || `Imported from ${parsedData?.channel || parsedData?.uploader || 'YouTube'}`).slice(0, 500);
        const thumbs = parsedData?.thumbnails;
        const plCover = Array.isArray(thumbs) && thumbs.length > 0 ? thumbs[thumbs.length - 1]?.url : '';
        const entries = Array.isArray(parsedData?.entries) ? parsedData.entries : [];
        if (entries.length === 0) {
            throw this.server.httpErrors.badRequest('No songs found in the provided YouTube playlist');
        }
        const created = await prisma_1.prisma.playlist.create({
            data: {
                name: plTitle,
                description: plDesc,
                coverUrl: plCover || undefined,
                userId,
                isPublic: true,
            }
        });
        // Import tracks (up to 250 items)
        for (const entry of entries.slice(0, 250)) {
            const rawTitle = (entry.title || '').trim();
            const rawArtist = (entry.uploader || entry.channel || 'Various Artists').trim();
            const dur = Math.round(entry.duration || 180);
            const entryThumbs = entry.thumbnails;
            const cover = Array.isArray(entryThumbs) && entryThumbs.length > 0 ? entryThumbs[entryThumbs.length - 1]?.url : plCover;
            const ytid = entry.id;
            if (!rawTitle || rawTitle === '[Private video]' || rawTitle === '[Deleted video]')
                continue;
            const cleanT = rawTitle.replace(/\(.*?\)|\[.*?\]/g, '').trim() || rawTitle;
            let realTrackId = null;
            if (ytid) {
                const existing = await prisma_1.prisma.track.findFirst({
                    where: { OR: [{ youtubeId: ytid }, { id: `yt-${ytid}` }] }
                });
                if (existing) {
                    realTrackId = existing.id;
                }
            }
            if (!realTrackId) {
                try {
                    const ensured = await this.server.trackService?.ensureTrack(`yt-${ytid || Date.now()}`, {
                        title: cleanT,
                        artist: rawArtist,
                        album: plTitle,
                        duration: dur,
                        coverUrl: cover,
                        youtubeId: ytid,
                        audioUrl: `/api/utils/stream-youtube?url=${encodeURIComponent(`${rawArtist} - ${cleanT}`)}&trackId=${ytid || ''}`
                    });
                    if (ensured?.id)
                        realTrackId = ensured.id;
                }
                catch (_) { }
            }
            if (realTrackId) {
                try {
                    await prisma_1.prisma.playlistTrack.create({
                        data: {
                            playlistId: created.id,
                            trackId: realTrackId
                        }
                    });
                }
                catch (_) { }
            }
        }
        return this.findOne(created.id, userId);
    }
}
exports.PlaylistService = PlaylistService;
