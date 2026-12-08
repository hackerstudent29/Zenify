"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.ReplayController = void 0;
const replay_aggregator_service_1 = require("../services/replay-aggregator.service");
const env_1 = require("../config/env");
class ReplayController {
    /**
     * Get user replay for specified year
     * GET /api/me/replay?year=2026
     */
    static async getReplay(request, reply) {
        if (!env_1.config.FEATURE_REPLAY && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Replay is currently disabled in production.' });
        }
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const currentYear = new Date().getFullYear();
        const year = parseInt(request.query.year || String(currentYear), 10);
        const force = request.query.force === 'true';
        if (isNaN(year) || year < 2020 || year > currentYear + 1) {
            return reply.status(400).send({ error: 'Invalid year requested.' });
        }
        const result = await replay_aggregator_service_1.ReplayAggregatorService.getReplay(user.userId || user.id, year, force);
        return reply.status(200).send(result);
    }
    /**
     * Force refresh user replay
     * POST /api/me/replay/refresh?year=2026
     */
    static async refreshReplay(request, reply) {
        if (!env_1.config.FEATURE_REPLAY && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Replay is currently disabled in production.' });
        }
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const currentYear = new Date().getFullYear();
        const year = parseInt(request.query.year || String(currentYear), 10);
        const result = await replay_aggregator_service_1.ReplayAggregatorService.getReplay(user.userId || user.id, year, true);
        return reply.status(200).send(result);
    }
}
exports.ReplayController = ReplayController;
