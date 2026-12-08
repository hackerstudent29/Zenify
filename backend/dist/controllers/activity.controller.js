"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.ActivityController = void 0;
const zod_1 = require("zod");
const activity_service_1 = require("../services/activity.service");
const recommendations_service_1 = require("../services/recommendations.service");
const personalization_engine_service_js_1 = require("../services/personalization-engine.service.js");
const singleEventSchema = zod_1.z.object({
    eventType: zod_1.z.string().min(1),
    eventData: zod_1.z.record(zod_1.z.string(), zod_1.z.any()).optional().default({}),
    sourceType: zod_1.z.enum(['search', 'artist', 'album', 'playlist', 'autoplay', 'recommendation', 'library']).optional(),
    seedId: zod_1.z.string().optional()
});
const batchEventSchema = zod_1.z.object({
    events: zod_1.z.array(singleEventSchema).min(1).max(50)
});
const activityPayloadSchema = zod_1.z.union([singleEventSchema, batchEventSchema]);
const singleListenEventSchema = zod_1.z.object({
    clientEventId: zod_1.z.string().optional(),
    trackId: zod_1.z.string().min(1),
    artistIds: zod_1.z.array(zod_1.z.string()).optional(),
    albumId: zod_1.z.string().optional(),
    language: zod_1.z.string().optional(),
    msPlayed: zod_1.z.number().nonnegative(),
    durationMs: zod_1.z.number().nonnegative(),
    completed: zod_1.z.boolean().optional(),
    skipped: zod_1.z.boolean().optional(),
    source: zod_1.z.string().optional(),
    hour: zod_1.z.number().int().min(0).max(23).optional(),
});
const batchListenEventSchema = zod_1.z.object({
    events: zod_1.z.array(singleListenEventSchema).min(1).max(50),
});
const listenEventPayloadSchema = zod_1.z.union([
    singleListenEventSchema,
    batchListenEventSchema,
    zod_1.z.array(singleListenEventSchema).min(1).max(50),
]);
class ActivityController {
    /**
     * POST /api/activity/listen-event
     * Precise playback signal ingestion for personalization engine
     */
    async recordListenEvent(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const parseResult = listenEventPayloadSchema.safeParse(req.body);
        if (!parseResult.success) {
            return reply.status(400).send({
                error: 'Invalid listen event payload',
                details: parseResult.error.format()
            });
        }
        const payload = parseResult.data;
        const items = Array.isArray(payload) ? payload : ('events' in payload ? payload.events : [payload]);
        const results = await Promise.allSettled(items.map(item => personalization_engine_service_js_1.PersonalizationEngineService.recordListenEvent({ userId, ...item })));
        const saved = results
            .filter((r) => r.status === 'fulfilled' && r.value !== null)
            .map(r => r.value);
        return reply.send({
            success: true,
            count: saved.length,
            eventId: saved[0]?.id || null,
            events: saved
        });
    }
    /**
     * DELETE /api/activity/history
     * Privacy control: completely clear user's listening history
     */
    async clearHistory(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const result = await personalization_engine_service_js_1.PersonalizationEngineService.clearListeningHistory(userId);
        return reply.send(result);
    }
    /**
     * PUT /api/activity/personalization
     * Privacy control: toggle personalization on or off
     */
    async togglePersonalization(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const enabled = Boolean(req.body?.enabled ?? true);
        const result = await personalization_engine_service_js_1.PersonalizationEngineService.setPersonalizationEnabled(userId, enabled);
        return reply.send(result);
    }
    /**
     * POST /api/activity/event
     * Ingest single or batched user events
     */
    async recordEvent(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const parseResult = activityPayloadSchema.safeParse(req.body);
        if (!parseResult.success) {
            return reply.status(400).send({
                error: 'Invalid activity event payload',
                details: parseResult.error.format()
            });
        }
        const payload = parseResult.data;
        if ('events' in payload) {
            // Batch
            const formatted = payload.events.map(e => ({
                eventType: e.eventType,
                eventData: {
                    ...e.eventData,
                    sourceType: e.sourceType,
                    seedId: e.seedId
                }
            }));
            const res = await activity_service_1.ActivityService.logBatch(userId, formatted);
            return reply.send({ success: true, count: res.count });
        }
        else {
            // Single event
            const eventData = {
                ...payload.eventData,
                sourceType: payload.sourceType,
                seedId: payload.seedId
            };
            // If it's a play event, feed into RecommendationsService session taste!
            if (payload.eventType === 'play') {
                recommendations_service_1.RecommendationsService.recordSessionPlay(userId, {
                    genre: eventData.genre,
                    language: eventData.language,
                    artistId: eventData.artistId
                });
            }
            await activity_service_1.ActivityService.logEvent(userId, payload.eventType, eventData);
            return reply.send({ success: true });
        }
    }
    /**
     * POST /api/activity/reset
     * Reset personalization history and profile (Privacy feature)
     */
    async resetPersonalization(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const result = await activity_service_1.ActivityService.resetPersonalization(userId);
        return reply.send(result);
    }
}
exports.ActivityController = ActivityController;
