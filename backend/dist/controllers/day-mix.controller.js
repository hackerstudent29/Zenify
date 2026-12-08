"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.DayMixController = void 0;
const day_mix_service_1 = require("../services/day-mix.service");
const env_1 = require("../config/env");
class DayMixController {
    /**
     * Get user day mix for current or specified slot
     * GET /api/me/day-mix?slot=morning
     */
    static async getDayMix(request, reply) {
        if (!env_1.config.FEATURE_DAY_MIX && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Day Mixes are currently disabled.' });
        }
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const slotParam = request.query.slot;
        const result = await day_mix_service_1.DayMixService.getDayMix(user.userId || user.id, slotParam);
        return reply.status(200).send(result);
    }
    /**
     * Get metadata for all 4 slots
     * GET /api/me/day-mix/slots
     */
    static async getSlotsMeta(_request, reply) {
        const slots = day_mix_service_1.DayMixService.getSlotsMeta();
        return reply.status(200).send({ slots });
    }
}
exports.DayMixController = DayMixController;
