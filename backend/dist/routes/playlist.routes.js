"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.playlistRoutes = playlistRoutes;
const playlist_controller_1 = require("../controllers/playlist.controller");
const playlist_schemas_1 = require("../controllers/playlist.schemas");
async function playlistRoutes(server) {
    const playlistController = new playlist_controller_1.PlaylistController(server);
    // Public routes
    server.get('/', playlistController.getPublic);
    server.get('/:id', playlistController.getOne);
    // Protected routes
    server.register(async (protectedRoutes) => {
        protectedRoutes.addHook('preHandler', server.authenticate);
        protectedRoutes.post('/', {
            schema: { body: playlist_schemas_1.createPlaylistSchema }
        }, playlistController.create);
        protectedRoutes.post('/import', playlistController.importFromUrl);
        protectedRoutes.get('/my', playlistController.getMyPlaylists);
        protectedRoutes.put('/:id', {
            schema: { body: playlist_schemas_1.updatePlaylistSchema }
        }, playlistController.update);
        protectedRoutes.delete('/:id', playlistController.delete);
        protectedRoutes.post('/:id/tracks', {
            schema: { body: playlist_schemas_1.addTrackSchema }
        }, playlistController.addTrack);
        protectedRoutes.delete('/:id/tracks/:trackId', playlistController.removeTrack);
    });
}
