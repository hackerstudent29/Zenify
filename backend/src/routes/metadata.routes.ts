import { FastifyInstance } from 'fastify';
import { MetadataController } from '../controllers/metadata.controller';
import { z } from 'zod';
import { LyricsPipelineController } from '../controllers/lyrics-pipeline.controller';

export async function metadataRoutes(server: FastifyInstance) {
    const controller = new MetadataController();

    server.get('/fetch', {
        preHandler: [server.authenticate],
        schema: {
            querystring: z.object({
                url: z.string(),
                fetchAudio: z.string().optional(),
                mode: z.string().optional()
            })
        }
    }, controller.fetchMetadata);

    server.post('/sync-lyrics', {config:{rateLimit:{max:30,timeWindow:'1 minute'}}}, LyricsPipelineController.syncLyrics);
    server.post('/refetch-lyrics', {config:{rateLimit:{max:30,timeWindow:'1 minute'}}}, LyricsPipelineController.refetchLyrics);
    for (const endpoint of ['/romanize-track','/whisper-sync','/deepgram-sync','/align-plain-lyrics','/lyrics-insight','/import-lyrics','/lyrics-enrichment/sweep','/lyrics-enrichment/reprocess','/lyrics-enrichment/calibrate-onset']) {
      server.post(endpoint, async (_req,reply)=>reply.code(410).send({error:'Legacy lyrics service retired; use the native provider resolver'}));
    }

    server.post('/sync-aesthetic', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: z.object({
                trackId: z.string().optional(),
                albumId: z.string().optional()
            })
        }
    }, controller.syncAesthetic);

    /** Save manually-crafted synced lyrics (from Lyric Sync Studio) */
    server.patch('/save-synced-lyrics', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: z.object({
                trackId: z.string(),
                syncedTokens: z.array(z.object({
                    time: z.number().nullable(),
                    endTime: z.number().optional(),
                    text: z.string(),
                    synced: z.boolean().optional(),
                    words: z.array(z.object({
                        time: z.number(),
                        endTime: z.number().optional(),
                        word: z.string()
                    })).optional()
                })),
                rawLrc: z.string().optional(),
                language: z.string().optional()
            })
        },
        handler: controller.saveSyncedLyrics.bind(controller)
    });

    server.post('/clean-title', {
        schema: {
            body: z.object({
                title: z.string(),
                artist: z.string().optional()
            })
        },
        handler: async (request, reply) => {
            const { title, artist } = request.body as { title: string; artist?: string };
            const { AIArtistService } = await import('../services/ai-artist.service.js');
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
            body: z.object({
                batchSize: z.number().optional()
            }).optional()
        },
        handler: controller.triggerPlaybackHealthSweep.bind(controller)
    });

    server.post('/playback-health/check-track', {
        preHandler: [server.authenticate],
        schema: {
            body: z.object({
                trackId: z.string()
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
