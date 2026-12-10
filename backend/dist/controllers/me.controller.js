"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.MeController = void 0;
const zod_1 = require("zod");
const user_settings_service_1 = require("../services/user-settings.service");
const listening_service_1 = require("../services/listening.service");
const auth_service_1 = require("../services/auth.service");
const prisma_1 = require("../utils/prisma");
const updateSettingsSchema = zod_1.z.object({
    settings: zod_1.z.record(zod_1.z.string(), zod_1.z.any()).optional().default({}),
    timestamps: zod_1.z.record(zod_1.z.string(), zod_1.z.string()).optional().default({}),
});
const listeningBatchSchema = zod_1.z.object({
    events: zod_1.z.array(zod_1.z.object({
        eventId: zod_1.z.string(),
        startedAt: zod_1.z.string(),
        endedAt: zod_1.z.string(),
        tzOffsetMin: zod_1.z.number().int().nullish().default(0),
        listenedMs: zod_1.z.number().int().min(0),
        trackDurationMs: zod_1.z.number().int().nullish().default(0),
        endReason: zod_1.z.string().nullish().default('completed'),
        trackSource: zod_1.z.string().nullish().default('youtube'),
        trackId: zod_1.z.string(),
        trackTitle: zod_1.z.string(),
        trackAlbum: zod_1.z.string().nullish(),
        language: zod_1.z.string().nullish(),
        genre: zod_1.z.string().nullish(),
        contextType: zod_1.z.string().nullish(),
        contextId: zod_1.z.string().nullish(),
        offline: zod_1.z.boolean().nullish().default(false),
        quality: zod_1.z.number().int().nullish().default(256),
        deviceId: zod_1.z.string().nullish(),
        artists: zod_1.z
            .array(zod_1.z.object({
            artistKey: zod_1.z.string().nullish().default('unknown'),
            artistName: zod_1.z.string().nullish().default('Unknown Artist'),
            artistImage: zod_1.z.string().nullish(),
            isPrimary: zod_1.z.boolean().nullish().default(true),
        }))
            .nullish(),
    })).min(1).max(200),
});
const updateLyricsSyncSchema = zod_1.z.object({
    offsetMs: zod_1.z.number().int().min(-60000).max(60000),
});
class MeController {
    authService;
    constructor(server) {
        this.authService = new auth_service_1.AuthService(server);
    }
    /**
     * GET /api/me/settings
     */
    async getSettings(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const data = await user_settings_service_1.UserSettingsService.getSettings(userId);
        return reply.send(data);
    }
    /**
     * PUT /api/me/settings
     */
    async updateSettings(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const body = req.body;
        // Support either { settings: {...}, timestamps: {...} } or flat object
        let updates = body.settings || body;
        let timestamps = body.timestamps || body.syncTimestamps || {};
        const updated = await user_settings_service_1.UserSettingsService.updateSettings(userId, updates, timestamps);
        return reply.send(updated);
    }
    /**
     * POST /api/me/listening/batch
     */
    async recordListeningBatch(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const parseResult = listeningBatchSchema.safeParse(req.body);
        if (!parseResult.success) {
            return reply.status(400).send({
                error: 'Invalid listening events payload',
                details: parseResult.error.format(),
            });
        }
        const result = await listening_service_1.ListeningService.recordBatch(userId, parseResult.data.events);
        return reply.send({ success: true, ...result });
    }
    /**
     * GET /api/me/insights
     */
    async getInsights(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const range = req.query.range || 'all';
        const insights = await listening_service_1.ListeningService.getInsights(userId, range);
        return reply.send(insights);
    }
    /**
     * GET /api/me/history
     */
    async getHistory(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const limit = req.query.limit ? parseInt(req.query.limit, 10) : 50;
        const history = await listening_service_1.ListeningService.getHistory(userId, {
            cursor: req.query.cursor,
            limit,
            search: req.query.search,
            source: req.query.source,
            dateRange: req.query.dateRange,
        });
        return reply.send(history);
    }
    /**
     * DELETE /api/me/history/:eventId
     */
    async deleteHistoryEvent(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const result = await listening_service_1.ListeningService.deleteEvent(userId, req.params.eventId);
        return reply.send(result);
    }
    /**
     * DELETE /api/me/history
     */
    async clearHistory(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const isAll = req.query.all === 'true';
        const from = req.query.from ? new Date(req.query.from) : undefined;
        const to = req.query.to ? new Date(req.query.to) : undefined;
        const result = await listening_service_1.ListeningService.deleteHistory(userId, { all: isAll, from, to });
        return reply.send(result);
    }
    /**
     * GET /api/me/achievements
     */
    async getAchievements(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const achievements = await listening_service_1.ListeningService.getAchievements(userId);
        return reply.send(achievements);
    }
    /**
     * GET /api/me/sessions
     */
    async getSessions(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const sessions = await this.authService.getSessions(userId);
        return reply.send(sessions);
    }
    /**
     * DELETE /api/me/sessions/:id
     */
    async revokeSession(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const sessionId = req.params.id;
        const res = await this.authService.revokeSession(userId, sessionId);
        return reply.send(res);
    }
    /**
     * GET /api/me/export
     */
    async exportData(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const data = await this.authService.exportUserData(userId);
        return reply.send(data);
    }
    /**
     * DELETE /api/me/account
     */
    async deleteAccount(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const res = await this.authService.deleteAccount(userId);
        return reply.send(res);
    }
    /**
     * GET /api/me/lyrics-sync
     */
    async getLyricsSyncAll(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const rows = await prisma_1.prisma.userLyricsSync.findMany({
            where: { userId },
            select: { trackKey: true, offsetMs: true },
            orderBy: { updatedAt: 'desc' },
            take: 1000,
        });
        const offsets = {};
        for (const row of rows) {
            offsets[row.trackKey] = row.offsetMs;
        }
        return reply.send({ offsets });
    }
    /**
     * GET /api/me/lyrics-sync/:trackKey
     */
    async getLyricsSyncTrack(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const trackKey = (req.params.trackKey || '').trim().slice(0, 128);
        if (!trackKey) {
            return reply.code(400).send({ error: 'Invalid trackKey' });
        }
        const row = await prisma_1.prisma.userLyricsSync.findUnique({
            where: { userId_trackKey: { userId, trackKey } },
            select: { offsetMs: true },
        });
        return reply.send({ trackKey, offsetMs: row?.offsetMs ?? 0 });
    }
    /**
     * PUT /api/me/lyrics-sync/:trackKey
     */
    async updateLyricsSyncTrack(req, reply) {
        const userId = req.user?.id;
        if (!userId)
            throw reply.server.httpErrors.unauthorized();
        const trackKey = (req.params.trackKey || '').trim().slice(0, 128);
        if (!trackKey) {
            return reply.code(400).send({ error: 'Invalid trackKey' });
        }
        const parsed = updateLyricsSyncSchema.safeParse(req.body);
        if (!parsed.success) {
            return reply.code(400).send({
                error: 'Validation failed',
                details: parsed.error.flatten(),
            });
        }
        const { offsetMs } = parsed.data;
        if (offsetMs === 0) {
            await prisma_1.prisma.userLyricsSync.deleteMany({
                where: { userId, trackKey },
            });
            return reply.send({ ok: true, trackKey, offsetMs: 0 });
        }
        await prisma_1.prisma.userLyricsSync.upsert({
            where: { userId_trackKey: { userId, trackKey } },
            create: { userId, trackKey, offsetMs },
            update: { offsetMs },
        });
        return reply.send({ ok: true, trackKey, offsetMs });
    }
}
exports.MeController = MeController;
