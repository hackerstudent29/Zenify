"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.libraryRoutes = libraryRoutes;
const library_controller_1 = require("../controllers/library.controller");
async function libraryRoutes(server) {
    // All library routes require authentication
    server.register(async (protectedRoutes) => {
        protectedRoutes.addHook('preHandler', server.authenticate);
        // GET /api/me/library
        protectedRoutes.get('/', library_controller_1.LibraryController.getLibrary);
        // POST /api/me/library/albums
        protectedRoutes.post('/albums', library_controller_1.LibraryController.saveAlbum);
        // DELETE /api/me/library/albums
        protectedRoutes.delete('/albums', library_controller_1.LibraryController.removeAlbum);
        // POST /api/me/library/sync
        protectedRoutes.post('/sync', library_controller_1.LibraryController.syncLibrary);
    });
}
