import { FastifyRequest, FastifyReply } from 'fastify';
import { resolveTrackLyrics, legacyResponse } from '../lyrics/native-service';
import { validSource } from '../lyrics/native-resolution';
export class LyricsPipelineController {
    static async getLyrics(req: FastifyRequest<{
        Params: {
            trackId: string;
        };
    }>, reply: FastifyReply) { const q = (req.query || {}) as any; if (q.provider !== undefined && !validSource(q.provider))
        return reply.code(400).send({ error: 'Unsupported lyrics provider' }); reply.header('Cache-Control', 'no-store'); try {
        const { doc, pending } = await resolveTrackLyrics({ ...q, trackId: req.params.trackId }, { force: q.force === 'true', progress: q.progress === 'true' });
        return reply.send({ status: pending ? 'pending' : doc ? 'ready' : 'not_found', doc, lines: doc?.lines || [] });
    }
    catch {
        return reply.code(503).send({ error: 'Lyrics temporarily unavailable' });
    } }
    static async syncLyrics(req: FastifyRequest, reply: FastifyReply) { const body = (req.body || {}) as any; if (body.provider !== undefined && !validSource(body.provider))
        return reply.code(400).send({ error: 'Unsupported lyrics provider' }); try {
        const { doc, pending } = await resolveTrackLyrics(body, { force: body.force === true });
        return reply.send(legacyResponse(doc, pending));
    }
    catch {
        return reply.code(503).send({ error: 'Lyrics temporarily unavailable' });
    } }
    static async refetchLyrics(req: FastifyRequest, reply: FastifyReply) { const body = (req.body || {}) as any; const id = (req.params as any)?.id || body.trackId || body.id; if (!id)
        return reply.code(400).send({ error: 'Missing track ID' }); if (body.provider !== undefined && !validSource(body.provider))
        return reply.code(400).send({ error: 'Unsupported lyrics provider' }); try {
        const { doc, track } = await resolveTrackLyrics({ ...body, trackId: id }, { force: true });
        if (!doc)
            return reply.code(404).send({ error: 'No matching lyrics from selected provider' });
        const r = legacyResponse(doc);
        return reply.send({ ...r, track: { id: track?.id || id, lyrics: r.plainLyrics, synced_lyrics: r.syncedTokens, sync_source: r.source, romanizedLyrics: null, romanizedSyncedLyrics: null, romanizedLang: null } });
    }
    catch {
        return reply.code(503).send({ error: 'Lyrics temporarily unavailable' });
    } }
}
