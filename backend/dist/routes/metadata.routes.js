"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
Object.defineProperty(exports, "__esModule", { value: true });
exports.metadataRoutes = metadataRoutes;
const metadata_controller_1 = require("../controllers/metadata.controller");
const zod_1 = require("zod");
const lyrics_pipeline_controller_1 = require("../controllers/lyrics-pipeline.controller");
async function metadataRoutes(server) {
    const controller = new metadata_controller_1.MetadataController();
    server.get('/fetch', {
        preHandler: [server.authenticate],
        schema: {
            querystring: zod_1.z.object({
                url: zod_1.z.string(),
                fetchAudio: zod_1.z.string().optional(),
                mode: zod_1.z.string().optional()
            })
        }
    }, controller.fetchMetadata);
    server.post('/sync-lyrics', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, lyrics_pipeline_controller_1.LyricsPipelineController.syncLyrics);
    server.post('/refetch-lyrics', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, lyrics_pipeline_controller_1.LyricsPipelineController.refetchLyrics);
    for (const endpoint of ['/romanize-track', '/whisper-sync', '/deepgram-sync', '/align-plain-lyrics', '/lyrics-insight', '/import-lyrics', '/lyrics-enrichment/sweep', '/lyrics-enrichment/reprocess', '/lyrics-enrichment/calibrate-onset']) {
        server.post(endpoint, async (_req, reply) => reply.code(410).send({ error: 'Legacy lyrics service retired; use the native provider resolver' }));
    }
    server.post('/sync-aesthetic', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string().optional(),
                albumId: zod_1.z.string().optional()
            })
        }
    }, controller.syncAesthetic);
    /** Save manually-crafted synced lyrics (from Lyric Sync Studio) */
    server.patch('/save-synced-lyrics', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string(),
                syncedTokens: zod_1.z.array(zod_1.z.object({
                    time: zod_1.z.number().nullable(),
                    endTime: zod_1.z.number().optional(),
                    text: zod_1.z.string(),
                    synced: zod_1.z.boolean().optional(),
                    words: zod_1.z.array(zod_1.z.object({
                        time: zod_1.z.number(),
                        endTime: zod_1.z.number().optional(),
                        word: zod_1.z.string()
                    })).optional()
                })),
                rawLrc: zod_1.z.string().optional(),
                language: zod_1.z.string().optional()
            })
        },
        handler: controller.saveSyncedLyrics.bind(controller)
    });
    server.post('/clean-title', {
        schema: {
            body: zod_1.z.object({
                title: zod_1.z.string(),
                artist: zod_1.z.string().optional()
            })
        },
        handler: async (request, reply) => {
            const { title, artist } = request.body;
            const { AIArtistService } = await Promise.resolve().then(() => __importStar(require('../services/ai-artist.service.js')));
            const result = await AIArtistService.cleanMetadataWithAI(title, artist);
            return reply.send(result);
        }
    });
    // Automated Song Playback Health & Self-Healing Endpoints
    server.get('/playback-health/report', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        handler: controller.getPlaybackHealthReport.bind(controller)
    });
    server.post('/playback-health/sweep', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                batchSize: zod_1.z.number().optional()
            }).optional()
        },
        handler: controller.triggerPlaybackHealthSweep.bind(controller)
    });
    server.post('/playback-health/check-track', {
        preHandler: [server.authenticate],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string()
            })
        },
        handler: controller.diagnoseAndHealTrack.bind(controller)
    });
    // Real-Time System Workers Health Status
    server.get('/workers/status', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        handler: controller.getAllWorkersStatus.bind(controller)
    });
}
