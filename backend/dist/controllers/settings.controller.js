"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.SettingsController = void 0;
const prisma_js_1 = require("../utils/prisma.js");
class SettingsController {
    server;
    constructor(server) {
        this.server = server;
    }
    getSettings = async (req, reply) => {
        try {
            const settings = await prisma_js_1.prisma.systemSettings.findUnique({
                where: { id: 'global' }
            });
            return reply.send(settings?.keys || {});
        }
        catch (error) {
            console.error('[Settings] Error fetching settings:', error);
            return reply.status(500).send({ error: 'Failed to fetch settings' });
        }
    };
    updateSettings = async (req, reply) => {
        try {
            const newKeys = req.body;
            const currentSettings = await prisma_js_1.prisma.systemSettings.findUnique({
                where: { id: 'global' }
            });
            const mergedKeys = { ...(currentSettings?.keys || {}), ...newKeys };
            const settings = await prisma_js_1.prisma.systemSettings.upsert({
                where: { id: 'global' },
                update: { keys: mergedKeys },
                create: { id: 'global', keys: mergedKeys }
            });
            return reply.send(settings.keys);
        }
        catch (error) {
            console.error('[Settings] Error updating settings:', error);
            return reply.status(500).send({ error: 'Failed to update settings' });
        }
    };
}
exports.SettingsController = SettingsController;
