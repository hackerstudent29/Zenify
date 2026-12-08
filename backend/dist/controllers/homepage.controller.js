"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.HomepageController = void 0;
const homepage_service_1 = require("../services/homepage.service");
const home_sections_service_1 = require("../services/home-sections.service");
const personalization_engine_service_1 = require("../services/personalization-engine.service");
class HomepageController {
    homepageService = new homepage_service_1.HomepageService();
    getHomepage = async (req, reply) => {
        const userId = req.user?.id;
        const currentTrackId = req.query.currentTrackId;
        const result = await this.homepageService.getHomepage(userId, currentTrackId);
        return reply.send(result);
    };
    /**
     * GET /api/homepage/feed
     * Unified 8 canonical sections personalized feed (Desktop & Mobile)
     */
    getFeed = async (req, reply) => {
        const userId = req.user?.id;
        const rawLangs = req.query.languages || req.headers['x-user-languages'] || req.headers['x-user-language'];
        const languages = rawLangs ? rawLangs.split(',').map(s => s.trim().toLowerCase()).filter(Boolean) : [];
        const country = req.query.country || req.headers['x-user-country'];
        if (userId) {
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        }
        else {
            reply.header('Cache-Control', 'public, max-age=60');
        }
        const result = await personalization_engine_service_1.PersonalizationEngineService.getPersonalizedFeed({
            userId,
            languages,
            country
        });
        return reply.send(result);
    };
    // ── Dedicated Real-Time Section Handlers ──
    getMadeForYou = async (req, reply) => {
        const userId = req.user?.id;
        const language = req.query.language || req.headers['x-user-language'];
        const country = req.query.country || req.headers['x-user-country'];
        const recentArtists = req.query.recentArtists || req.headers['x-user-recent-artists'];
        if (userId)
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getMadeForYou(userId, language, country, recentArtists);
        return reply.send(result);
    };
    getTopCountry = async (req, reply) => {
        const userId = req.user?.id;
        const requestedCountry = req.query.country || req.headers['x-user-country'];
        const requestedLang = req.query.language || req.headers['x-user-language'];
        if (userId)
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getTopSongsInCountry(userId, requestedCountry, requestedLang);
        return reply.send(result);
    };
    getNewReleasesInLanguages = async (req, reply) => {
        const userId = req.user?.id;
        const language = req.query.language || req.headers['x-user-language'];
        const country = req.query.country || req.headers['x-user-country'];
        if (userId)
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getNewReleasesInLanguages(userId, language, country);
        return reply.send(result);
    };
    getTrendingNow = async (req, reply) => {
        const userId = req.user?.id;
        const language = req.query.language || req.headers['x-user-language'];
        const country = req.query.country || req.headers['x-user-country'];
        const recentArtists = req.query.recentArtists || req.headers['x-user-recent-artists'];
        const result = await home_sections_service_1.HomeSectionsService.getTrendingNow(userId, language, country, recentArtists);
        return reply.send(result);
    };
    getBecauseYouLike = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId) {
            return reply.send({ title: '', subtitle: '', type: 'because_you_like', items: [] });
        }
        reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getBecauseYouLike(userId);
        return reply.send(result);
    };
    getPopularArtistsInLanguages = async (req, reply) => {
        const userId = req.user?.id;
        const language = req.query.language || req.headers['x-user-language'];
        const country = req.query.country || req.headers['x-user-country'];
        const recentArtists = req.query.recentArtists || req.headers['x-user-recent-artists'];
        if (userId)
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getPopularArtistsInLanguages(userId, language, country, recentArtists);
        return reply.send(result);
    };
    getTopGenrePlaylists = async (req, reply) => {
        const userId = req.user?.id;
        const language = req.query.language || req.headers['x-user-language'];
        const country = req.query.country || req.headers['x-user-country'];
        const recentArtists = req.query.recentArtists || req.headers['x-user-recent-artists'];
        if (userId)
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getTopGenrePlaylists(userId, language, country, recentArtists);
        return reply.send(result);
    };
    getRecentlyPlayed = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId) {
            return reply.send({ title: '', subtitle: '', type: 'recently_played', items: [] });
        }
        reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        const result = await home_sections_service_1.HomeSectionsService.getRecentlyPlayed(userId);
        return reply.send(result);
    };
    // Legacy and standard endpoints
    getFeatured = async (req, reply) => {
        const userId = req.user?.id;
        const country = req.query?.country;
        const language = req.query?.language;
        const result = await this.homepageService.getFeaturedSection(userId, country, language);
        return reply.send(result);
    };
    getContinueListening = async (req, reply) => {
        let userId = req.user?.id;
        if (!userId) {
            try {
                const token = req.headers.authorization
                    ? req.headers.authorization.replace('Bearer ', '')
                    : req.cookies?.accessToken;
                if (token) {
                    const decoded = await req.server.jwt.verify(token);
                    if (decoded && decoded.id) {
                        userId = decoded.id;
                    }
                }
            }
            catch (e) {
                // ignore optional auth errors
            }
        }
        if (userId) {
            reply.header('Cache-Control', 'private, no-cache, no-store, must-revalidate');
        }
        const limitParam = req.query?.limit ? parseInt(String(req.query.limit), 10) : 10;
        const limit = (!isNaN(limitParam) && limitParam > 0) ? limitParam : 10;
        const result = await this.homepageService.getContinueListeningSection(userId, limit);
        return reply.send(result);
    };
    getNewArrivals = async (_req, reply) => {
        const result = await this.homepageService.getNewArrivalsSection();
        return reply.send(result);
    };
    getTrending = async (_req, reply) => {
        const result = await this.homepageService.getTrendingSection();
        return reply.send(result);
    };
    getMoods = async (_req, reply) => {
        const result = await this.homepageService.getMoodsSection();
        return reply.send(result);
    };
    getRecommendations = async (req, reply) => {
        const userId = req.user?.id;
        const result = await this.homepageService.getRecommendationsSection(userId);
        return reply.send(result);
    };
    getTopArtists = async (_req, reply) => {
        const result = await this.homepageService.getTopArtistsSection();
        return reply.send(result);
    };
    getTopAlbums = async (_req, reply) => {
        const result = await this.homepageService.getTopAlbumsSection();
        return reply.send(result);
    };
    refreshEngagement = async (_req, reply) => {
        homepage_service_1.HomepageService.updateEngagementScores();
        return reply.send({ message: 'Engagement score refresh triggered.' });
    };
}
exports.HomepageController = HomepageController;
