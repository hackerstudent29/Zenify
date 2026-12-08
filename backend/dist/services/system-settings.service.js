"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.SystemSettingsService = void 0;
const prisma_1 = require("../utils/prisma");
const key_pool_service_1 = require("./key-pool.service");
class SystemSettingsService {
    static cache = null;
    static lastFetched = 0;
    static CACHE_TTL = 30000; // 30 seconds
    static async getKeys() {
        const now = Date.now();
        if (this.cache && (now - this.lastFetched) < this.CACHE_TTL) {
            return this.cache;
        }
        try {
            const settings = await prisma_1.prisma.systemSettings.findUnique({
                where: { id: 'global' }
            });
            this.cache = settings?.keys || {};
            this.lastFetched = now;
            return this.cache;
        }
        catch (err) {
            console.error('[SystemSettings] Failed to fetch settings', err);
            return {};
        }
    }
    static async getRapidApiKey() {
        return key_pool_service_1.KeyPoolService.getKey('rapidapi');
    }
    static async getGeniusApiKey() {
        return key_pool_service_1.KeyPoolService.getKey('genius');
    }
    static async getSpotifyApiKey() {
        return key_pool_service_1.KeyPoolService.getKey('spotify');
    }
    static async getSoundcloudApiKey() {
        return key_pool_service_1.KeyPoolService.getKey('soundcloud');
    }
    static async getYoutubeApiKey() {
        return key_pool_service_1.KeyPoolService.getKey('youtube');
    }
    static async getLyricsApiKey() {
        return key_pool_service_1.KeyPoolService.getKey('lyrics');
    }
    static async getMusixmatchApiKey() {
        const keys = await this.getKeys();
        return keys.MUSIXMATCH_API_KEY || process.env.MUSIXMATCH_API_KEY || '';
    }
    static async getSpotifyCredentials() {
        const keys = await this.getKeys();
        const clientId = keys.SPOTIFY_CLIENT_ID || process.env.SPOTIFY_CLIENT_ID || '';
        const clientSecret = keys.SPOTIFY_CLIENT_SECRET || process.env.SPOTIFY_CLIENT_SECRET || '';
        if (clientId && clientSecret) {
            return { clientId, clientSecret };
        }
        return null;
    }
    static async getAppleMusicCredentials() {
        const keys = await this.getKeys();
        const developerToken = keys.APPLE_MUSIC_DEVELOPER_TOKEN || process.env.APPLE_MUSIC_DEVELOPER_TOKEN || '';
        const keyId = keys.APPLE_MUSIC_KEY_ID || process.env.APPLE_MUSIC_KEY_ID || '';
        const teamId = keys.APPLE_MUSIC_TEAM_ID || process.env.APPLE_MUSIC_TEAM_ID || '';
        const privateKey = keys.APPLE_MUSIC_PRIVATE_KEY || process.env.APPLE_MUSIC_PRIVATE_KEY || '';
        if (developerToken || (keyId && teamId && privateKey)) {
            return { developerToken, keyId, teamId, privateKey };
        }
        return null;
    }
    static async getApifyToken() {
        const keys = await this.getKeys();
        return keys.APIFY_API_TOKEN || process.env.APIFY_API_TOKEN || '';
    }
}
exports.SystemSettingsService = SystemSettingsService;
