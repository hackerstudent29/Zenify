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
exports.LyricsPipelineController = void 0;
const prisma_1 = require("../utils/prisma");
const orchestrator_1 = require("../lyrics/orchestrator");
const deepgram_engine_1 = require("../lyrics/deepgram-engine");
class LyricsPipelineController {
    static pendingTrackJobs = new Set();
    /**
     * Public endpoint to fetch lyrics for a track:
     * GET /api/lyrics/:trackId
     */
    static async getLyrics(req, reply) {
        const { trackId } = req.params;
        if (!trackId) {
            return reply.code(400).send({ error: 'Missing trackId' });
        }
        const queryLang = (req.query?.language || '').toLowerCase().trim();
        const force = req.query?.force === 'true' || req.query?.force === true;
        reply.header('Cache-Control', 'public, max-age=300, stale-while-revalidate=600');
        // 1. Resolve track metadata from DB to determine target language
        const track = await prisma_1.prisma.track.findUnique({
            where: { id: trackId },
            include: { artist: true, album: true }
        });
        const titleLower = (track?.title || '').toLowerCase();
        const albumLower = (track?.album?.title || '').toLowerCase();
        let targetLanguage = queryLang;
        if (!targetLanguage || targetLanguage === 'english' || targetLanguage === 'other') {
            if (track?.language && track.language !== 'english' && track.language !== 'other') {
                targetLanguage = track.language.toLowerCase().trim();
            }
            else if (titleLower.includes('tamil') || albumLower.includes('tamil')) {
                targetLanguage = 'tamil';
            }
            else if (titleLower.includes('telugu') || albumLower.includes('telugu')) {
                targetLanguage = 'telugu';
            }
            else if (titleLower.includes('hindi') || albumLower.includes('hindi')) {
                targetLanguage = 'hindi';
            }
            else if (titleLower.includes('malayalam') || albumLower.includes('malayalam')) {
                targetLanguage = 'malayalam';
            }
            else if (titleLower.includes('kannada') || albumLower.includes('kannada')) {
                targetLanguage = 'kannada';
            }
            else if (titleLower.includes('punjabi') || albumLower.includes('punjabi')) {
                targetLanguage = 'punjabi';
            }
        }
        const { MatchingGuard } = await Promise.resolve().then(() => __importStar(require('../lyrics/matching-guard.js')));
        // 2. Check database cache (lyrics table) with language verification
        const cached = await prisma_1.prisma.lyrics.findUnique({
            where: { trackId }
        });
        if (cached && !force) {
            const isExpired = cached.expiresAt && cached.expiresAt.getTime() < Date.now();
            const contentLines = cached.contentJson?.lines || [];
            const sampleText = contentLines.map((l) => l.text).join(' ');
            const isMismatch = targetLanguage && MatchingGuard.isLyricsLanguageMismatch(sampleText, targetLanguage);
            if (isMismatch) {
                console.log(`[LyricsPipeline] Discarding mismatched cached lyrics in prisma.lyrics for track ${trackId} (target: ${targetLanguage})`);
                await prisma_1.prisma.lyrics.delete({ where: { trackId } }).catch(() => { });
            }
            else if (!isExpired) {
                const doc = {
                    syncLevel: cached.syncLevel,
                    providerId: cached.provider,
                    providerRef: cached.providerRef || undefined,
                    language: cached.language || undefined,
                    script: cached.script || undefined,
                    instrumental: cached.instrumental,
                    aiGenerated: cached.aiGenerated,
                    aiSynced: cached.aiSynced,
                    lines: contentLines
                };
                return reply.send({ status: 'ready', doc, lines: doc.lines });
            }
        }
        // 2b. Check if track in DB already has synced_lyrics with language verification
        if (track && track.synced_lyrics && Array.isArray(track.synced_lyrics) && track.synced_lyrics.length > 0 && !force) {
            const sampleText = track.synced_lyrics.map((l) => l.text).join(' ');
            const isMismatch = targetLanguage && MatchingGuard.isLyricsLanguageMismatch(sampleText, targetLanguage);
            if (isMismatch) {
                console.log(`[LyricsPipeline] Discarding mismatched track.synced_lyrics for track ${track.id} (target: ${targetLanguage})`);
                await prisma_1.prisma.track.update({
                    where: { id: track.id },
                    data: { synced_lyrics: null, lyrics: null, sync_source: null }
                }).catch(() => { });
            }
            else {
                const lines = track.synced_lyrics.map(l => ({
                    startMs: Math.round((l.time || 0) * 1000),
                    endMs: Math.round((l.endTime || (l.time + 3)) * 1000),
                    text: l.text || '',
                    words: Array.isArray(l.words) ? l.words.map((w) => ({
                        text: w.word || w.text || '',
                        startMs: Math.round((w.time || 0) * 1000),
                        endMs: Math.round((w.endTime || (w.time + 0.3)) * 1000)
                    })) : undefined
                }));
                const hasWordGranularity = lines.some(l => l.words && l.words.length > 0);
                const doc = {
                    syncLevel: hasWordGranularity ? 'word' : 'line',
                    providerId: track.sync_source || 'DATABASE_CACHE',
                    language: track.language || undefined,
                    instrumental: false,
                    aiGenerated: track.sync_source === 'DEEPGRAM_AI',
                    aiSynced: false,
                    lines
                };
                return reply.send({ status: 'ready', doc, lines: doc.lines });
            }
        }
        // 3. Check if Tier A job is actively pending
        if (LyricsPipelineController.pendingTrackJobs.has(trackId)) {
            return reply.send({ status: 'pending' });
        }
        const queryTitle = req.query?.title || track?.title || trackId;
        const queryArtist = req.query?.artist || track?.artist?.name || track?.primaryArtists || 'Unknown';
        const queryAlbum = req.query?.album || track?.album?.title;
        const queryDuration = Number(req.query?.duration) || track?.duration;
        const query = {
            trackId: track ? track.id : trackId,
            title: queryTitle,
            artist: queryArtist,
            album: queryAlbum,
            duration: queryDuration,
            isrc: track?.isrc || undefined,
            language: targetLanguage,
            providerId: track?.providerId || undefined
        };
        const startTime = Date.now();
        const { doc, needsTierA } = await orchestrator_1.LyricsOrchestrator.resolveLyrics(query);
        const elapsedMs = Date.now() - startTime;
        // Record attempt
        if (doc) {
            await prisma_1.prisma.lyricsAttempt.create({
                data: {
                    trackId,
                    provider: doc.providerId,
                    outcome: 'success',
                    ms: elapsedMs
                }
            }).catch(() => { });
            // Cache document for 7 days
            const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);
            const recheckAt = doc.syncLevel === 'word' ? null : new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);
            await prisma_1.prisma.lyrics.upsert({
                where: { trackId },
                create: {
                    trackId,
                    syncLevel: doc.syncLevel,
                    provider: doc.providerId,
                    providerRef: doc.providerRef,
                    language: doc.language || query.language,
                    script: doc.script,
                    instrumental: doc.instrumental,
                    aiGenerated: doc.aiGenerated,
                    aiSynced: doc.aiSynced,
                    contentJson: { lines: doc.lines },
                    expiresAt,
                    recheckAt
                },
                update: {
                    syncLevel: doc.syncLevel,
                    provider: doc.providerId,
                    providerRef: doc.providerRef,
                    language: doc.language || query.language,
                    script: doc.script,
                    instrumental: doc.instrumental,
                    aiGenerated: doc.aiGenerated,
                    aiSynced: doc.aiSynced,
                    contentJson: { lines: doc.lines },
                    fetchedAt: new Date(),
                    expiresAt,
                    recheckAt
                }
            }).catch(() => { });
            if (track) {
                const syncedTokens = doc.lines.map(l => ({
                    time: l.startMs / 1000,
                    endTime: l.endMs / 1000,
                    text: l.text,
                    words: l.words?.map(w => ({
                        word: w.text,
                        time: w.startMs / 1000,
                        endTime: w.endMs / 1000
                    }))
                }));
                prisma_1.prisma.track.update({
                    where: { id: track.id },
                    data: {
                        synced_lyrics: syncedTokens,
                        lyrics: doc.lines.map(l => l.text).join('\n'),
                        sync_source: doc.providerId,
                        language: targetLanguage || track.language || undefined
                    }
                }).catch(() => { });
            }
            return reply.send({ status: 'ready', doc, lines: doc.lines });
        }
        // 4. If all W, L, P fail and needsTierA, trigger async Deepgram worker
        if (needsTierA && track?.audioUrl) {
            LyricsPipelineController.pendingTrackJobs.add(trackId);
            // Fire and forget background transcription
            (async () => {
                try {
                    const dgDoc = await deepgram_engine_1.DeepgramEngine.transcribeTrack(track.audioUrl, query);
                    if (dgDoc) {
                        await prisma_1.prisma.lyrics.upsert({
                            where: { trackId },
                            create: {
                                trackId,
                                syncLevel: dgDoc.syncLevel,
                                provider: dgDoc.providerId,
                                providerRef: dgDoc.providerRef,
                                language: dgDoc.language || query.language,
                                instrumental: false,
                                aiGenerated: true,
                                aiSynced: true,
                                contentJson: { lines: dgDoc.lines },
                                expiresAt: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000)
                            },
                            update: {
                                syncLevel: dgDoc.syncLevel,
                                provider: dgDoc.providerId,
                                contentJson: { lines: dgDoc.lines },
                                aiGenerated: true,
                                aiSynced: true
                            }
                        }).catch(() => { });
                        if (track) {
                            const dgTokens = dgDoc.lines.map(l => ({
                                time: l.startMs / 1000,
                                endTime: l.endMs / 1000,
                                text: l.text,
                                words: l.words?.map(w => ({
                                    word: w.text,
                                    time: w.startMs / 1000,
                                    endTime: w.endMs / 1000
                                }))
                            }));
                            prisma_1.prisma.track.update({
                                where: { id: track.id },
                                data: {
                                    synced_lyrics: dgTokens,
                                    lyrics: dgDoc.lines.map(l => l.text).join('\n'),
                                    sync_source: dgDoc.providerId
                                }
                            }).catch(() => { });
                        }
                    }
                }
                finally {
                    LyricsPipelineController.pendingTrackJobs.delete(trackId);
                }
            })().catch(() => { });
            return reply.send({ status: 'pending' });
        }
        // Record failure attempt
        await prisma_1.prisma.lyricsAttempt.create({
            data: {
                trackId,
                provider: 'orchestrator',
                outcome: 'not_found',
                ms: elapsedMs
            }
        }).catch(() => { });
        return reply.send({ status: 'none' });
    }
    /**
     * Admin Health Telemetry:
     * GET /api/admin/lyrics/health
     */
    static async getHealth(req, reply) {
        // Auth check: return 404 for non-admins (hide existence)
        const user = req.user;
        if (!user || user.role !== 'ADMIN') {
            return reply.code(404).send({ error: 'Not found' });
        }
        const [totalDocs, tierCounts, recentAttempts] = await Promise.all([
            prisma_1.prisma.lyrics.count(),
            prisma_1.prisma.lyrics.groupBy({
                by: ['syncLevel'],
                _count: { syncLevel: true }
            }),
            prisma_1.prisma.lyricsAttempt.findMany({
                take: 200,
                orderBy: { createdAt: 'desc' }
            })
        ]);
        const totalAttempts = recentAttempts.length;
        const successfulAttempts = recentAttempts.filter(a => a.outcome === 'success').length;
        const successRate = totalAttempts > 0 ? (successfulAttempts / totalAttempts) * 100 : 100;
        const latencies = recentAttempts.map(a => a.ms).sort((a, b) => a - b);
        const p50Latency = latencies.length > 0 ? latencies[Math.floor(latencies.length * 0.5)] : 0;
        const p95Latency = latencies.length > 0 ? latencies[Math.floor(latencies.length * 0.95)] : 0;
        const tierDistribution = {};
        for (const tc of tierCounts) {
            tierDistribution[tc.syncLevel] = tc._count.syncLevel;
        }
        return reply.send({
            totalCachedDocuments: totalDocs,
            successRate: Math.round(successRate * 10) / 10,
            latency: {
                p50Ms: p50Latency,
                p95Ms: p95Latency
            },
            tierDistribution,
            deepgramEstimatedSpendUsd: deepgram_engine_1.DeepgramEngine.getEstimatedSpend()
        });
    }
    /**
     * Admin Purge (Takedown):
     * POST /api/admin/lyrics/purge/:trackId
     */
    static async purgeTrack(req, reply) {
        const user = req.user;
        if (!user || user.role !== 'ADMIN') {
            return reply.code(404).send({ error: 'Not found' });
        }
        const { trackId } = req.params;
        await prisma_1.prisma.lyrics.deleteMany({
            where: { trackId }
        });
        return reply.send({ success: true, message: `Lyrics purged for track ${trackId}` });
    }
    /**
     * Admin Purge by Provider:
     * POST /api/admin/lyrics/purge/provider/:providerId
     */
    static async purgeProvider(req, reply) {
        const user = req.user;
        if (!user || user.role !== 'ADMIN') {
            return reply.code(404).send({ error: 'Not found' });
        }
        const { providerId } = req.params;
        const deleted = await prisma_1.prisma.lyrics.deleteMany({
            where: { provider: providerId }
        });
        return reply.send({ success: true, count: deleted.count, message: `Purged ${deleted.count} documents from ${providerId}` });
    }
}
exports.LyricsPipelineController = LyricsPipelineController;
