"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.discoveryRoutes = discoveryRoutes;
const discovery_controller_1 = require("../controllers/discovery.controller");
async function discoveryRoutes(server) {
    const controller = new discovery_controller_1.DiscoveryController();
    // Strict country and language discovery (public or authenticated)
    server.get('/tracks', controller.discoverTracks.bind(controller));
    // Homepage country and language discovery shelves
    server.get('/sections', controller.getDiscoverSections.bind(controller));
    // Reference metadata & current user's country & language preferences
    server.get('/preferences', controller.getPreferences.bind(controller));
    // Save preferred country & language (authenticated)
    server.put('/preferences', {
        preHandler: [server.authenticate]
    }, controller.updatePreferences.bind(controller));
}
