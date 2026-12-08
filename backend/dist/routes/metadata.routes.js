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
    server.post('/romanize-track', {
        config: {
            rateLimit: {
                max: 30,
                timeWindow: '1 minute'
            }
        },
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string(),
                force: zod_1.z.boolean().optional()
            })
        },
        handler: controller.romanizeTrack.bind(controller)
    });
    server.post('/sync-lyrics', {
        config: {
            rateLimit: {
                max: 30,
                timeWindow: '1 minute'
            }
        },
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string().optional(),
                title: zod_1.z.string(),
                artist: zod_1.z.string(),
                audioUrl: zod_1.z.string().optional(),
                rawLyrics: zod_1.z.string().optional(),
                duration: zod_1.z.number().optional(),
                force: zod_1.z.boolean().optional(),
                language: zod_1.z.string().optional(),
                album: zod_1.z.string().optional()
            })
        },
        handler: controller.syncLyrics.bind(controller)
    });
    server.post('/refetch-lyrics', { preHandler: [server.authenticate] }, async (req, reply) => {
        const body = (req.body || {});
        const trackId = body.trackId || body.id;
        if (!trackId) {
            return reply.status(400).send({ message: 'trackId is required' });
        }
        // Redirect/call internal handler
        const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
        const track = await prisma.track.findUnique({ where: { id: trackId }, include: { artist: true, album: true } });
        if (!track)
            return reply.status(404).send({ message: 'Track not found' });
        // Call refetch-lyrics logic
        const { LyricEnrichmentService } = await Promise.resolve().then(() => __importStar(require('../services/lyric-enrichment.service.js')));
        const { DeepgramLyricsService } = await Promise.resolve().then(() => __importStar(require('../services/deepgram-lyrics.service.js')));
        const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('../services/lyrics-enhancement.service.js')));
        const { LyricsSyncService } = await Promise.resolve().then(() => __importStar(require('../services/lyrics-sync.service.js')));
        const { AIAudioAlignerService } = await Promise.resolve().then(() => __importStar(require('../services/ai-audio-aligner.service.js')));
        const { enqueueRomanization } = await Promise.resolve().then(() => __importStar(require('../queues/romanization.queue.js')));
        const provider = body.provider || 'auto';
        const artistName = track.artist?.name || '';
        const targetLanguage = track.language || (track.title.toLowerCase().includes('tamil') ? 'tamil' :
            track.title.toLowerCase().includes('telugu') ? 'telugu' :
                track.title.toLowerCase().includes('hindi') ? 'hindi' :
                    track.title.toLowerCase().includes('malayalam') ? 'malayalam' :
                        track.title.toLowerCase().includes('kannada') ? 'kannada' : undefined);
        let syncedTokens = [];
        let plainLyrics = '';
        if (track.lyrics && (!targetLanguage || !LyricsEnhancementService.isLyricsLanguageMismatch(track.lyrics, targetLanguage))) {
            plainLyrics = track.lyrics;
        }
        let rawLrc;
        let chosenSource = provider;
        if (provider === 'deepgram') {
            const dg = await DeepgramLyricsService.syncTrackLyrics(track.id, { force: true, tryVocals: true }).catch(() => null);
            if (dg?.syncedTokens?.length) {
                syncedTokens = dg.syncedTokens;
                plainLyrics = dg.plainLyrics || plainLyrics;
                chosenSource = 'DEEPGRAM_AI';
            }
        }
        else if (provider === 'lrclib') {
            const lrc = await LyricsEnhancementService.fetchLRCLib(track.title, artistName, track.duration, targetLanguage).catch(() => null);
            if (lrc?.lyrics) {
                if (lrc.isSynced) {
                    const parsed = LyricsSyncService.parseLRC(lrc.lyrics);
                    syncedTokens = parsed;
                    rawLrc = lrc.lyrics;
                    plainLyrics = parsed.map((p) => p.text).filter(Boolean).join('\n');
                }
                else {
                    plainLyrics = lrc.lyrics;
                }
                chosenSource = 'LRCLIB';
            }
        }
        else if (provider === 'spotify') {
            const sp = await LyricsEnhancementService.fetchSpotifyRapidApiLyrics(track.title, artistName).catch(() => null);
            if (sp?.lyrics) {
                if (sp.isSynced) {
                    const parsed = LyricsSyncService.parseLRC(sp.lyrics);
                    syncedTokens = parsed;
                    rawLrc = sp.lyrics;
                }
                plainLyrics = sp.lyrics;
                chosenSource = 'SPOTIFY_LRC';
            }
        }
        else if (provider === 'musixmatch') {
            const mm = await LyricsEnhancementService.fetchMusixmatchRapidApiLyrics(track.title, artistName, track.duration).catch(() => null)
                || await LyricsEnhancementService.fetchMusixmatchLyrics(track.title, artistName).catch(() => null);
            if (mm?.lyrics) {
                plainLyrics = mm.lyrics;
                chosenSource = 'MUSIXMATCH';
            }
        }
        else if (provider === 'genius') {
            const gn = await LyricsEnhancementService.fetchGeniusRapidApiLyrics(track.title, artistName).catch(() => null)
                || await LyricsEnhancementService.fetchGeniusRapidApi5Lyrics(track.title, artistName).catch(() => null);
            if (gn?.lyrics) {
                plainLyrics = gn.lyrics;
                chosenSource = 'GENIUS';
            }
        }
        else if (provider === 'azlyrics') {
            const az = await LyricsEnhancementService.fetchAZLyrics(track.title, artistName).catch(() => null);
            if (az?.lyrics) {
                plainLyrics = az.lyrics;
                chosenSource = 'AZLYRICS';
            }
        }
        else if (provider === 'youtube') {
            const yt = await LyricsSyncService.fetchYouTubeSubtitles(track.title, artistName, track.audioUrl || undefined, track.duration).catch(() => null);
            if (yt?.syncedTokens?.length) {
                syncedTokens = yt.syncedTokens;
                rawLrc = yt.rawLrc;
                chosenSource = 'YOUTUBE_CAPTIONS';
            }
        }
        else if (provider === 'ai_align') {
            if (plainLyrics.trim()) {
                const aligned = await AIAudioAlignerService.alignPlainLyricsToAudio({
                    trackId: track.id,
                    audioUrl: track.audioUrl || undefined,
                    plainLyrics,
                    title: track.title,
                    artist: artistName,
                    duration: track.duration
                }).catch(() => null);
                if (aligned?.syncedTokens?.length) {
                    syncedTokens = aligned.syncedTokens;
                    rawLrc = aligned.rawLrc;
                    chosenSource = 'AI_AUDIO_ALIGNER';
                }
            }
        }
        else {
            // Auto / Best Available Pipeline:
            // 0. Primary JioSaavn authentic lyrics
            const saavn = await LyricsEnhancementService.fetchJioSaavnLyrics(track.title, artistName, track.sourceId || track.id).catch(() => null);
            if (saavn?.lyrics) {
                plainLyrics = saavn.lyrics;
                chosenSource = 'JIOSAAVN';
            }
            // 1. LRCLIB with language verification
            const lrc = await LyricsEnhancementService.fetchLRCLib(track.title, artistName, track.duration, targetLanguage).catch(() => null);
            if (lrc?.lyrics) {
                if (lrc.isSynced) {
                    const parsed = LyricsSyncService.parseLRC(lrc.lyrics);
                    syncedTokens = parsed;
                    rawLrc = lrc.lyrics;
                    plainLyrics = parsed.map((p) => p.text).filter(Boolean).join('\n');
                    chosenSource = 'LRCLIB';
                }
                else {
                    plainLyrics = lrc.lyrics;
                }
            }
            // 2. Deepgram if audioUrl is present and still not synced
            if (!syncedTokens.length && track.audioUrl && DeepgramLyricsService.isAvailable()) {
                const dg = await DeepgramLyricsService.syncTrackLyrics(track.id, { force: true }).catch(() => null);
                if (dg?.syncedTokens?.length) {
                    syncedTokens = dg.syncedTokens;
                    plainLyrics = dg.plainLyrics || plainLyrics;
                    chosenSource = 'DEEPGRAM_AI';
                }
            }
            // 3. Spotify
            if (!syncedTokens.length) {
                const sp = await LyricsEnhancementService.fetchSpotifyRapidApiLyrics(track.title, artistName).catch(() => null);
                if (sp?.lyrics) {
                    if (sp.isSynced) {
                        const parsed = LyricsSyncService.parseLRC(sp.lyrics);
                        syncedTokens = parsed;
                        rawLrc = sp.lyrics;
                        chosenSource = 'SPOTIFY_LRC';
                    }
                    plainLyrics = sp.lyrics;
                }
            }
        }
        if (syncedTokens.length > 0) {
            syncedTokens = syncedTokens.map(t => ({
                ...t,
                text: LyricEnrichmentService.formatLyricLine(t.text || '')
            }));
        }
        if (plainLyrics) {
            plainLyrics = plainLyrics.split('\n').map(l => LyricEnrichmentService.formatLyricLine(l)).join('\n');
        }
        const updateData = {};
        if (plainLyrics)
            updateData.lyrics = plainLyrics;
        if (syncedTokens.length > 0) {
            updateData.synced_lyrics = syncedTokens;
            updateData.sync_source = chosenSource;
            if (rawLrc)
                updateData.raw_lrc = rawLrc;
        }
        // Purge previous conflicting language romanizations
        updateData.romanizedLyrics = null;
        updateData.romanizedSyncedLyrics = null;
        updateData.romanizedLang = null;
        const updated = await prisma.track.update({
            where: { id: track.id },
            data: updateData,
            select: { id: true, title: true, lyrics: true, synced_lyrics: true, raw_lrc: true, sync_source: true, romanizedLyrics: true, romanizedSyncedLyrics: true, romanizedLang: true }
        });
        await enqueueRomanization({ trackId: track.id, force: true }).catch(() => { });
        return reply.send({
            success: true,
            provider: chosenSource,
            track: updated,
            syncedTokens: updated.synced_lyrics || [],
            plainLyrics: updated.lyrics || '',
            hasSynced: Boolean(updated.synced_lyrics && updated.synced_lyrics.length > 0)
        });
    });
    server.post('/whisper-sync', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string()
            })
        },
        handler: controller.whisperSync.bind(controller)
    });
    server.post('/deepgram-sync', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string(),
                tryVocals: zod_1.z.boolean().optional(),
                force: zod_1.z.boolean().optional(),
                plainLyrics: zod_1.z.string().optional(),
                language: zod_1.z.string().optional()
            })
        },
        handler: controller.deepgramSync.bind(controller)
    });
    server.post('/align-plain-lyrics', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string().optional(),
                audioUrl: zod_1.z.string().optional(),
                plainLyrics: zod_1.z.string(),
                title: zod_1.z.string().optional(),
                artist: zod_1.z.string().optional(),
                duration: zod_1.z.number().optional()
            })
        },
        handler: controller.alignPlainLyrics.bind(controller)
    });
    server.post('/sync-aesthetic', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string().optional(),
                albumId: zod_1.z.string().optional()
            })
        }
    }, controller.syncAesthetic);
    server.post('/lyrics-insight', {
        preHandler: [server.authenticate],
        config: {
            rateLimit: {
                max: 15,
                timeWindow: '1 minute'
            }
        },
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string()
            })
        },
        handler: controller.generateLyricsInsight.bind(controller)
    });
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
    server.post('/import-lyrics', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string().optional(),
                title: zod_1.z.string().optional(),
                artist: zod_1.z.string().optional(),
                url: zod_1.z.string().optional(),
                duration: zod_1.z.number().optional()
            })
        },
        handler: controller.importLyrics.bind(controller)
    });
    server.get('/lyrics-enrichment/stats', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        handler: controller.getLyricEnrichmentStats.bind(controller)
    });
    server.post('/lyrics-enrichment/sweep', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        handler: controller.triggerLyricEnrichmentSweep.bind(controller)
    });
    server.post('/lyrics-enrichment/reprocess', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string()
            })
        },
        handler: controller.reprocessTrackLyrics.bind(controller)
    });
    server.post('/lyrics-enrichment/calibrate-onset', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])],
        schema: {
            body: zod_1.z.object({
                trackId: zod_1.z.string()
            })
        },
        handler: controller.calibrateLyricsOnset.bind(controller)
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
