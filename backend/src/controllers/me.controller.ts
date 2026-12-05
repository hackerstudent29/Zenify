import { FastifyRequest, FastifyReply } from 'fastify';
import { z } from 'zod';
import { UserSettingsService } from '../services/user-settings.service';
import { ListeningService } from '../services/listening.service';
import { AuthService } from '../services/auth.service';
import { prisma } from '../utils/prisma';

const updateSettingsSchema = z.object({
  settings: z.record(z.string(), z.any()).optional().default({}),
  timestamps: z.record(z.string(), z.string()).optional().default({}),
});

const listeningBatchSchema = z.object({
  events: z.array(
    z.object({
      eventId: z.string(),
      startedAt: z.string(),
      endedAt: z.string(),
      tzOffsetMin: z.number().int().nullish().default(0),
      listenedMs: z.number().int().min(0),
      trackDurationMs: z.number().int().nullish().default(0),
      endReason: z.string().nullish().default('completed'),
      trackSource: z.string().nullish().default('youtube'),
      trackId: z.string(),
      trackTitle: z.string(),
      trackAlbum: z.string().nullish(),
      language: z.string().nullish(),
      genre: z.string().nullish(),
      contextType: z.string().nullish(),
      contextId: z.string().nullish(),
      offline: z.boolean().nullish().default(false),
      quality: z.number().int().nullish().default(256),
      deviceId: z.string().nullish(),
      artists: z
        .array(
          z.object({
            artistKey: z.string().nullish().default('unknown'),
            artistName: z.string().nullish().default('Unknown Artist'),
            artistImage: z.string().nullish(),
            isPrimary: z.boolean().nullish().default(true),
          })
        )
        .nullish(),
    })
  ).min(1).max(200),
});

const updateLyricsSyncSchema = z.object({
  offsetMs: z.number().int().min(-15000).max(15000),
});

export class MeController {
  private authService: AuthService;

  constructor(server: any) {
    this.authService = new AuthService(server);
  }

  /**
   * GET /api/me/settings
   */
  async getSettings(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const data = await UserSettingsService.getSettings(userId);
    return reply.send(data);
  }

  /**
   * PUT /api/me/settings
   */
  async updateSettings(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const body = req.body as any;
    // Support either { settings: {...}, timestamps: {...} } or flat object
    let updates = body.settings || body;
    let timestamps = body.timestamps || body.syncTimestamps || {};

    const updated = await UserSettingsService.updateSettings(userId, updates, timestamps);
    return reply.send(updated);
  }

  /**
   * POST /api/me/listening/batch
   */
  async recordListeningBatch(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const parseResult = listeningBatchSchema.safeParse(req.body);
    if (!parseResult.success) {
      return reply.status(400).send({
        error: 'Invalid listening events payload',
        details: parseResult.error.format(),
      });
    }

    const result = await ListeningService.recordBatch(userId, parseResult.data.events);
    return reply.send({ success: true, ...result });
  }

  /**
   * GET /api/me/insights
   */
  async getInsights(req: FastifyRequest<{ Querystring: { range?: string } }>, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const range = (req.query.range as any) || 'all';
    const insights = await ListeningService.getInsights(userId, range);
    return reply.send(insights);
  }

  /**
   * GET /api/me/history
   */
  async getHistory(
    req: FastifyRequest<{
      Querystring: { cursor?: string; limit?: string; search?: string; source?: string; dateRange?: string };
    }>,
    reply: FastifyReply
  ) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const limit = req.query.limit ? parseInt(req.query.limit, 10) : 50;
    const history = await ListeningService.getHistory(userId, {
      cursor: req.query.cursor,
      limit,
      search: req.query.search,
      source: req.query.source,
      dateRange: req.query.dateRange as any,
    });
    return reply.send(history);
  }

  /**
   * DELETE /api/me/history/:eventId
   */
  async deleteHistoryEvent(req: FastifyRequest<{ Params: { eventId: string } }>, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const result = await ListeningService.deleteEvent(userId, req.params.eventId);
    return reply.send(result);
  }

  /**
   * DELETE /api/me/history
   */
  async clearHistory(
    req: FastifyRequest<{ Querystring: { all?: string; from?: string; to?: string } }>,
    reply: FastifyReply
  ) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const isAll = req.query.all === 'true';
    const from = req.query.from ? new Date(req.query.from) : undefined;
    const to = req.query.to ? new Date(req.query.to) : undefined;

    const result = await ListeningService.deleteHistory(userId, { all: isAll, from, to });
    return reply.send(result);
  }

  /**
   * GET /api/me/achievements
   */
  async getAchievements(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const achievements = await ListeningService.getAchievements(userId);
    return reply.send(achievements);
  }

  /**
   * GET /api/me/sessions
   */
  async getSessions(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const sessions = await this.authService.getSessions(userId);
    return reply.send(sessions);
  }

  /**
   * DELETE /api/me/sessions/:id
   */
  async revokeSession(req: FastifyRequest<{ Params: { id: string } }>, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const sessionId = req.params.id;
    const res = await this.authService.revokeSession(userId, sessionId);
    return reply.send(res);
  }

  /**
   * GET /api/me/export
   */
  async exportData(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const data = await this.authService.exportUserData(userId);
    return reply.send(data);
  }

  /**
   * DELETE /api/me/account
   */
  async deleteAccount(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const res = await this.authService.deleteAccount(userId);
    return reply.send(res);
  }

  /**
   * GET /api/me/lyrics-sync
   */
  async getLyricsSyncAll(req: FastifyRequest, reply: FastifyReply) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const rows = await prisma.userLyricsSync.findMany({
      where: { userId },
      select: { trackKey: true, offsetMs: true },
      orderBy: { updatedAt: 'desc' },
      take: 1000,
    });

    const offsets: Record<string, number> = {};
    for (const row of rows) {
      offsets[row.trackKey] = row.offsetMs;
    }
    return reply.send({ offsets });
  }

  /**
   * GET /api/me/lyrics-sync/:trackKey
   */
  async getLyricsSyncTrack(
    req: FastifyRequest<{ Params: { trackKey: string } }>,
    reply: FastifyReply
  ) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

    const trackKey = (req.params.trackKey || '').trim().slice(0, 128);
    if (!trackKey) {
      return reply.code(400).send({ error: 'Invalid trackKey' });
    }

    const row = await prisma.userLyricsSync.findUnique({
      where: { userId_trackKey: { userId, trackKey } },
      select: { offsetMs: true },
    });

    return reply.send({ trackKey, offsetMs: row?.offsetMs ?? 0 });
  }

  /**
   * PUT /api/me/lyrics-sync/:trackKey
   */
  async updateLyricsSyncTrack(
    req: FastifyRequest<{ Params: { trackKey: string } }>,
    reply: FastifyReply
  ) {
    const userId = (req.user as any)?.id;
    if (!userId) throw reply.server.httpErrors.unauthorized();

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
      await prisma.userLyricsSync.deleteMany({
        where: { userId, trackKey },
      });
      return reply.send({ ok: true, trackKey, offsetMs: 0 });
    }

    await prisma.userLyricsSync.upsert({
      where: { userId_trackKey: { userId, trackKey } },
      create: { userId, trackKey, offsetMs },
      update: { offsetMs },
    });

    return reply.send({ ok: true, trackKey, offsetMs });
  }
}

