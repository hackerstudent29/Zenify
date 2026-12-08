"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.LibraryController = void 0;
const prisma_1 = require("../utils/prisma");
const track_service_1 = require("../services/track.service");
class LibraryController {
    /**
     * GET /api/me/library
     * Returns the authenticated user's complete library:
     * - liked: tracks liked by this user
     * - artists: artists followed by this user
     * - albums: albums saved by this user
     * - playlists: playlists owned by this user
     */
    static async getLibrary(req, reply) {
        const userId = req.user?.id;
        if (!userId) {
            return reply.status(401).send({ error: 'Unauthorized' });
        }
        try {
            const [likes, followedArtists, savedAlbums, playlists] = await Promise.all([
                prisma_1.prisma.like.findMany({
                    where: { userId, track: { deletedAt: null } },
                    include: {
                        track: {
                            select: track_service_1.TRACK_LIST_SELECT
                        }
                    },
                    orderBy: { createdAt: 'desc' }
                }),
                prisma_1.prisma.artistFollow.findMany({
                    where: { userId },
                    orderBy: { createdAt: 'desc' }
                }),
                prisma_1.prisma.savedAlbum.findMany({
                    where: { userId },
                    orderBy: { createdAt: 'desc' }
                }),
                prisma_1.prisma.playlist.findMany({
                    where: { userId },
                    include: {
                        tracks: {
                            orderBy: { addedAt: 'asc' },
                            select: { trackId: true }
                        }
                    },
                    orderBy: { updatedAt: 'desc' }
                })
            ]);
            const formattedPlaylists = playlists.map(p => ({
                id: p.id,
                name: p.name,
                description: p.description,
                coverUrl: p.coverUrl,
                tracks: p.tracks.map(t => t.trackId)
            }));
            const formattedArtists = followedArtists.map(a => ({
                name: a.artistName,
                cover: a.artistImage || '',
                browseId: a.browseId || a.artistProviderId
            }));
            const formattedAlbums = savedAlbums.map(a => ({
                id: a.id,
                title: a.title,
                artist: a.artist,
                cover: a.coverUrl || '',
                browseId: a.browseId,
                year: a.year
            }));
            const formattedLiked = likes.map(l => l.track);
            return reply.send({
                liked: formattedLiked,
                artists: formattedArtists,
                albums: formattedAlbums,
                playlists: formattedPlaylists
            });
        }
        catch (err) {
            req.log.error(`[LibraryController] getLibrary error: ${err.message}`);
            return reply.status(500).send({ error: 'Failed to fetch user library' });
        }
    }
    /**
     * POST /api/me/library/albums
     * Saves an album to user's library.
     */
    static async saveAlbum(req, reply) {
        const userId = req.user?.id;
        if (!userId) {
            return reply.status(401).send({ error: 'Unauthorized' });
        }
        const { title, artist, coverUrl, browseId, year } = req.body || {};
        if (!title || !artist) {
            return reply.status(400).send({ error: 'title and artist are required' });
        }
        try {
            const album = await prisma_1.prisma.savedAlbum.upsert({
                where: {
                    userId_title_artist: {
                        userId,
                        title: title.trim(),
                        artist: artist.trim()
                    }
                },
                create: {
                    userId,
                    title: title.trim(),
                    artist: artist.trim(),
                    coverUrl: coverUrl?.trim(),
                    browseId: browseId?.trim(),
                    year: year || null
                },
                update: {
                    coverUrl: coverUrl?.trim(),
                    browseId: browseId?.trim(),
                    year: year || undefined
                }
            });
            return reply.status(200).send({ status: 'saved', album });
        }
        catch (err) {
            req.log.error(`[LibraryController] saveAlbum error: ${err.message}`);
            return reply.status(500).send({ error: 'Failed to save album' });
        }
    }
    /**
     * DELETE /api/me/library/albums
     * Removes an album from user's library.
     */
    static async removeAlbum(req, reply) {
        const userId = req.user?.id;
        if (!userId) {
            return reply.status(401).send({ error: 'Unauthorized' });
        }
        const id = req.body?.id || req.query?.id;
        const title = (req.body?.title || req.query?.title)?.trim();
        const artist = (req.body?.artist || req.query?.artist)?.trim();
        try {
            if (id) {
                await prisma_1.prisma.savedAlbum.deleteMany({
                    where: { id, userId }
                });
            }
            else if (title && artist) {
                await prisma_1.prisma.savedAlbum.deleteMany({
                    where: { userId, title, artist }
                });
            }
            else {
                return reply.status(400).send({ error: 'id or (title and artist) required' });
            }
            return reply.status(200).send({ status: 'removed' });
        }
        catch (err) {
            req.log.error(`[LibraryController] removeAlbum error: ${err.message}`);
            return reply.status(500).send({ error: 'Failed to remove album' });
        }
    }
    /**
     * POST /api/me/library/sync
     * Batch sync local library changes to the user's database records.
     */
    static async syncLibrary(req, reply) {
        const userId = req.user?.id;
        if (!userId) {
            return reply.status(401).send({ error: 'Unauthorized' });
        }
        const { albums, artists, liked, playlists } = req.body || {};
        try {
            if (Array.isArray(albums)) {
                for (const a of albums) {
                    if (!a.title || !a.artist)
                        continue;
                    await prisma_1.prisma.savedAlbum.upsert({
                        where: {
                            userId_title_artist: {
                                userId,
                                title: a.title.trim(),
                                artist: a.artist.trim()
                            }
                        },
                        create: {
                            userId,
                            title: a.title.trim(),
                            artist: a.artist.trim(),
                            coverUrl: a.cover?.trim(),
                            browseId: a.browseId?.trim()
                        },
                        update: {
                            coverUrl: a.cover?.trim(),
                            browseId: a.browseId?.trim()
                        }
                    }).catch(() => { });
                }
            }
            if (Array.isArray(artists)) {
                for (const art of artists) {
                    if (!art.name)
                        continue;
                    const providerId = art.browseId || `artist-${art.name.toLowerCase().trim()}`;
                    await prisma_1.prisma.artistFollow.upsert({
                        where: {
                            userId_artistProviderId: {
                                userId,
                                artistProviderId: providerId
                            }
                        },
                        create: {
                            userId,
                            artistProviderId: providerId,
                            artistName: art.name.trim(),
                            artistImage: art.cover?.trim(),
                            browseId: art.browseId?.trim()
                        },
                        update: {
                            artistImage: art.cover?.trim(),
                            browseId: art.browseId?.trim()
                        }
                    }).catch(() => { });
                }
            }
            if (Array.isArray(liked)) {
                for (const item of liked) {
                    const trackId = item?.id;
                    if (!trackId)
                        continue;
                    try {
                        let track = await prisma_1.prisma.track.findFirst({
                            where: {
                                OR: [
                                    { id: trackId },
                                    { youtubeId: trackId }
                                ]
                            }
                        });
                        if (!track) {
                            const title = item.title || 'Track';
                            const artistName = item.artist || 'Artist';
                            let artist = await prisma_1.prisma.artist.findFirst({ where: { name: artistName } });
                            if (!artist) {
                                artist = await prisma_1.prisma.artist.create({ data: { name: artistName } }).catch(() => null);
                            }
                            if (artist) {
                                track = await prisma_1.prisma.track.create({
                                    data: {
                                        id: trackId,
                                        title,
                                        artistId: artist.id,
                                        duration: item.duration || 180,
                                        coverUrl: item.coverUrl || '',
                                        audioUrl: '',
                                        provider: 'EXTERNAL'
                                    }
                                }).catch(() => null);
                            }
                        }
                        if (track) {
                            await prisma_1.prisma.like.upsert({
                                where: {
                                    userId_trackId: {
                                        userId,
                                        trackId: track.id
                                    }
                                },
                                create: {
                                    userId,
                                    trackId: track.id
                                },
                                update: {}
                            }).catch(() => { });
                        }
                    }
                    catch (_) { }
                }
            }
            if (Array.isArray(playlists)) {
                for (const p of playlists) {
                    if (!p.id || !p.name)
                        continue;
                    try {
                        const playlist = await prisma_1.prisma.playlist.upsert({
                            where: { id: p.id },
                            create: {
                                id: p.id,
                                name: p.name.trim(),
                                description: p.description?.trim(),
                                userId,
                                coverUrl: p.coverUrl?.trim()
                            },
                            update: {
                                name: p.name.trim(),
                                description: p.description?.trim(),
                                coverUrl: p.coverUrl?.trim()
                            }
                        });
                        if (Array.isArray(p.tracks)) {
                            for (const tid of p.tracks) {
                                if (!tid)
                                    continue;
                                let track = await prisma_1.prisma.track.findFirst({
                                    where: { OR: [{ id: tid }, { youtubeId: tid }] }
                                });
                                if (!track) {
                                    let defaultArtist = await prisma_1.prisma.artist.findFirst();
                                    if (!defaultArtist) {
                                        defaultArtist = await prisma_1.prisma.artist.create({ data: { name: 'Various Artists' } }).catch(() => null);
                                    }
                                    if (defaultArtist) {
                                        track = await prisma_1.prisma.track.create({
                                            data: {
                                                id: tid,
                                                title: 'Track',
                                                artistId: defaultArtist.id,
                                                duration: 180,
                                                coverUrl: '',
                                                audioUrl: '',
                                                provider: 'EXTERNAL'
                                            }
                                        }).catch(() => null);
                                    }
                                }
                                if (track) {
                                    await prisma_1.prisma.playlistTrack.upsert({
                                        where: {
                                            playlistId_trackId: {
                                                playlistId: playlist.id,
                                                trackId: track.id
                                            }
                                        },
                                        create: {
                                            playlistId: playlist.id,
                                            trackId: track.id
                                        },
                                        update: {}
                                    }).catch(() => { });
                                }
                            }
                        }
                    }
                    catch (_) { }
                }
            }
            return reply.status(200).send({ status: 'synced' });
        }
        catch (err) {
            req.log.error(`[LibraryController] syncLibrary error: ${err.message}`);
            return reply.status(500).send({ error: 'Failed to sync library' });
        }
    }
}
exports.LibraryController = LibraryController;
