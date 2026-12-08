"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.settingsRoutes = settingsRoutes;
const settings_controller_js_1 = require("../controllers/settings.controller.js");
async function settingsRoutes(server) {
    const settingsController = new settings_controller_js_1.SettingsController(server);
    server.get('/', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, settingsController.getSettings);
    server.put('/', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, settingsController.updateSettings);
}
