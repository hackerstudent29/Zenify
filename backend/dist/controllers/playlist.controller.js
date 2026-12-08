"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.PlaylistController = void 0;
const playlist_service_1 = require("../services/playlist.service");
class PlaylistController {
    playlistService;
    constructor(server) {
        this.playlistService = new playlist_service_1.PlaylistService(server);
    }
    create = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId)
            return reply.status(401).send({ error: 'Unauthorized' });
        const playlist = await this.playlistService.create(userId, req.body);
        return reply.status(201).send(playlist);
    };
    getPublic = async (req, reply) => {
        return this.playlistService.findAllPublic();
    };
    getMyPlaylists = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId)
            return reply.status(401).send({ error: 'Unauthorized' });
        return this.playlistService.findMyPlaylists(userId);
    };
    getOne = async (req, reply) => {
        let userId = undefined;
        let role = undefined;
        try {
            const rawToken = req.headers.authorization?.replace(/^Bearer\s+/i, '') || req.cookies?.accessToken;
            if (rawToken) {
                const decoded = req.server.jwt.verify(rawToken);
                userId = decoded?.id;
                role = decoded?.role;
            }
        }
        catch { }
        return this.playlistService.findOne(req.params.id, userId, role);
    };
    update = async (req, reply) => {
        return this.playlistService.update(req.params.id, req.user.id, req.body);
    };
    delete = async (req, reply) => {
        await this.playlistService.delete(req.params.id, req.user.id);
        return reply.status(204).send();
    };
    addTrack = async (req, reply) => {
        await this.playlistService.addTrack(req.params.id, req.body.trackId, req.user.id);
        return reply.send({ message: 'Track added' });
    };
    removeTrack = async (req, reply) => {
        await this.playlistService.removeTrack(req.params.id, req.params.trackId, req.user.id);
        return reply.send({ message: 'Track removed' });
    };
    importFromUrl = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { url } = req.body || {};
        if (!url || typeof url !== 'string') {
            return reply.status(400).send({ error: 'Playlist URL is required' });
        }
        const playlist = await this.playlistService.importFromUrl(userId, url);
        return reply.status(201).send(playlist);
    };
}
exports.PlaylistController = PlaylistController;
