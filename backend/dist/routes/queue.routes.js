"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.queueRoutes = queueRoutes;
const zod_1 = require("zod");
const recommendations_service_1 = require("../services/recommendations.service");
const radioQueueSchema = zod_1.z.object({
    seedType: zod_1.z.string().optional().default('track'),
    seedId: zod_1.z.string().min(1),
    title: zod_1.z.string().optional(),
    artist: zod_1.z.string().optional(),
    language: zod_1.z.string().optional(),
    genre: zod_1.z.string().optional(),
    country: zod_1.z.string().optional(),
    album: zod_1.z.string().optional(),
    movie: zod_1.z.string().optional(),
    mood: zod_1.z.string().optional(),
    aura_vibe: zod_1.z.string().optional(),
    excludeIds: zod_1.z.string().optional(),
    limit: zod_1.z.coerce.number().optional().default(30)
});
async function queueRoutes(server) {
    server.get('/radio', {
        config: {
            rateLimit: {
                max: 60,
                timeWindow: '1 minute'
            }
        },
        schema: {
            querystring: radioQueueSchema
        }
    }, async (req, reply) => {
        let userId;
        try {
            if (server.authenticate) {
                await server.authenticate(req, reply);
                userId = req.user?.id;
            }
        }
        catch {
            // Allow guest / unauthenticated sessions
        }
        const { seedType, seedId, title, artist, language, genre, country, album, movie, mood, aura_vibe, excludeIds, limit } = req.query;
        const excludedSet = new Set();
        if (excludeIds) {
            excludeIds.split(',').forEach(id => {
                const trimmed = id.trim();
                if (trimmed)
                    excludedSet.add(trimmed);
            });
        }
        const tracks = await recommendations_service_1.RecommendationsService.buildRadioQueue(userId, {
            type: (seedType === 'artist' || seedType === 'album') ? seedType : 'track',
            id: seedId
        }, limit, { title, artist, language, genre, country, album, movie, mood, aura_vibe, excludeIds: excludedSet });
        return reply.send({
            seedType,
            seedId,
            tracks
        });
    });
}
