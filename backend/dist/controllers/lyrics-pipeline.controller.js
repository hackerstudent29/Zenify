"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.LyricsPipelineController = void 0;
const native_service_1 = require("../lyrics/native-service");
const native_resolution_1 = require("../lyrics/native-resolution");
class LyricsPipelineController {
    static async getLyrics(req, reply) {
        const q = (req.query || {});
        if (q.provider !== undefined && !(0, native_resolution_1.validSource)(q.provider))
            return reply.code(400).send({ error: 'Unsupported lyrics provider' });
        reply.header('Cache-Control', 'no-store');
        try {
            const { doc, pending } = await (0, native_service_1.resolveTrackLyrics)({ ...q, trackId: req.params.trackId }, { force: q.force === 'true', progress: q.progress === 'true' });
            return reply.send({ status: pending ? 'pending' : doc ? 'ready' : 'not_found', doc, lines: doc?.lines || [] });
        }
        catch {
            return reply.code(503).send({ error: 'Lyrics temporarily unavailable' });
        }
    }
    static async syncLyrics(req, reply) {
        const body = (req.body || {});
        if (body.provider !== undefined && !(0, native_resolution_1.validSource)(body.provider))
            return reply.code(400).send({ error: 'Unsupported lyrics provider' });
        try {
            const { doc, pending } = await (0, native_service_1.resolveTrackLyrics)(body, { force: body.force === true });
            return reply.send((0, native_service_1.legacyResponse)(doc, pending));
        }
        catch {
            return reply.code(503).send({ error: 'Lyrics temporarily unavailable' });
        }
    }
    static async refetchLyrics(req, reply) {
        const body = (req.body || {});
        const id = req.params?.id || body.trackId || body.id;
        if (!id)
            return reply.code(400).send({ error: 'Missing track ID' });
        if (body.provider !== undefined && !(0, native_resolution_1.validSource)(body.provider))
            return reply.code(400).send({ error: 'Unsupported lyrics provider' });
        try {
            const { doc, track } = await (0, native_service_1.resolveTrackLyrics)({ ...body, trackId: id }, { force: true });
            if (!doc)
                return reply.code(404).send({ error: 'No matching lyrics from selected provider' });
            const r = (0, native_service_1.legacyResponse)(doc);
            return reply.send({ ...r, track: { id: track?.id || id, lyrics: r.plainLyrics, synced_lyrics: r.syncedTokens, sync_source: r.source, romanizedLyrics: null, romanizedSyncedLyrics: null, romanizedLang: null } });
        }
        catch {
            return reply.code(503).send({ error: 'Lyrics temporarily unavailable' });
        }
    }
}
exports.LyricsPipelineController = LyricsPipelineController;
