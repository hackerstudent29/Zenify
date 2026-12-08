"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.AnalyticsController = void 0;
const analytics_service_1 = require("../services/analytics.service");
class AnalyticsController {
    analyticsService;
    constructor(server) {
        this.analyticsService = new analytics_service_1.AnalyticsService(server);
    }
    getStats = async (request, reply) => {
        // @ts-ignore
        const userId = request.user.id;
        try {
            const overview = await this.analyticsService.getOverallMetrics(userId);
            const topTracks = await this.analyticsService.getTopTracks(userId);
            const trends = await this.analyticsService.getActivityTrends(userId);
            const feedback = await this.analyticsService.getRecentFeedback(userId);
            const demographics = await this.analyticsService.getListenerDemographics(userId);
            return reply.send({
                overview,
                topTracks,
                trends,
                feedback,
                demographics
            });
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to fetch analytics data' });
        }
    };
    getLibraryOverview = async (request, reply) => {
        // @ts-ignore
        const userId = request.user.id;
        try {
            const overview = await this.analyticsService.getLibraryOverview(userId);
            return reply.send(overview);
        }
        catch (error) {
            request.log.error(error);
            return reply.status(500).send({ error: 'Failed to fetch library overview' });
        }
    };
}
exports.AnalyticsController = AnalyticsController;
