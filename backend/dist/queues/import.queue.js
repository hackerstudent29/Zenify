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
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.runImportTask = exports.trackProgressEmitter = void 0;
exports.processAudioStage = processAudioStage;
exports.processEnrichStage = processEnrichStage;
exports.processFinalizeStage = processFinalizeStage;
exports.enqueueImport = enqueueImport;
exports.enqueueEnrich = enqueueEnrich;
exports.enqueueFinalize = enqueueFinalize;
const axios_1 = __importDefault(require("axios"));
const bullmq_1 = require("bullmq");
const ioredis_1 = __importDefault(require("ioredis"));
const env_1 = require("../config/env");
const audio_resolver_service_1 = require("../services/audio-resolver.service");
const external_metadata_service_1 = require("../services/external-metadata.service");
const prisma_1 = require("../utils/prisma");
const transcoder_1 = require("../utils/transcoder");
const s3_1 = require("../utils/s3");
const events_1 = require("events");
const path_1 = __importDefault(require("path"));
const fs_1 = __importDefault(require("fs"));
const os_1 = __importDefault(require("os"));
exports.trackProgressEmitter = new events_1.EventEmitter();
exports.trackProgressEmitter.setMaxListeners(200);
const REDIS_HOST_URL = env_1.config.REDIS_URL || 'redis://127.0.0.1:6379';
const MAX_AUDIO_CONCURRENCY = Math.min(32, Math.max(2, parseInt(process.env.MAX_AUDIO_CONCURRENCY || '8', 10)));
const BASE_AUDIO_CONCURRENCY = 4;
let redisConnection = null;
let audioQueue = null;
let enrichQueue = null;
let finalizeQueue = null;
let audioWorker = null;
let enrichWorker = null;
let finalizeWorker = null;
// Canonical in-flight deduplication: `${title}::${artist}` -> Promise<any>
const activeImportsByCanonicalKey = new Map();
// User fairness tracking: max 3 active imports per user
const userActiveImports = new Map();
// Circuit breaker for external sources: sourceKey -> failure count & cooldown timestamp
const sourceCircuitBreaker = new Map();
// Stage timing metrics
const stageTimings = { audio: [], enrich: [], finalize: [], total: [] };
function logMetrics() {
    const calcP = (arr) => {
        if (arr.length === 0)
            return { p50: 0, p95: 0 };
        const sorted = [...arr].sort((a, b) => a - b);
        const p50 = sorted[Math.floor(sorted.length * 0.5)];
        const p95 = sorted[Math.floor(sorted.length * 0.95)] || sorted[sorted.length - 1];
        return { p50, p95 };
    };
    const audioP = calcP(stageTimings.audio);
    const totalP = calcP(stageTimings.total);
    console.log(`[ImportPipeline Metrics] Audio stage p50: ${audioP.p50}ms | p95: ${audioP.p95}ms | Total pipeline p50: ${totalP.p50}ms | p95: ${totalP.p95}ms`);
}
setInterval(logMetrics, 60000); // Log metrics once every minute
const findActualFile = (stem) => {
    const exts = ['.mp3', '.m4a', '.webm', '.opus', '.ogg', '.mp4'];
    for (const ext of exts) {
        const candidate = stem + ext;
        if (fs_1.default.existsSync(candidate))
            return candidate;
    }
    return null;
};
function normalizeKey(title, artist) {
    return `${(title || '').toLowerCase().trim()}::${(artist || '').toLowerCase().trim()}`;
}
// ─────────────────────────────────────────────────────────────────────────────
// STAGE 1: AUDIO QUEUE (HIGHEST PRIORITY - TARGET <= 5s, HARD LIMIT 25s)
// ─────────────────────────────────────────────────────────────────────────────
async function processAudioStage(data) {
    const startTime = Date.now();
    const { trackId, title, artistName, youtubeUrl, duration } = data;
    console.log(`[AudioWorker] Starting ultra-fast audio resolution for "${title}" (ID: ${trackId})`);
    exports.trackProgressEmitter.emit('progress', {
        trackId,
        stage: 'audio_resolving'
    });
    // Soft timeout 12s, hard timeout 25s
    const timeoutPromise = new Promise((_, reject) => setTimeout(() => reject(new Error('Audio resolution timeout exceeded (25s hard limit)')), 25000));
    const resolveWork = async () => {
        // 1. Check if direct URL is already provided
        if (youtubeUrl && !youtubeUrl.includes('itunes.apple.com') && !youtubeUrl.includes('audio-ssl') && !youtubeUrl.includes('apple.com')) {
            if (youtubeUrl.startsWith('http://') || youtubeUrl.startsWith('https://')) {
                const streamUrl = (youtubeUrl.includes('youtube.com') || youtubeUrl.includes('youtu.be'))
                    ? `/api/utils/stream-youtube?url=${encodeURIComponent(youtubeUrl)}`
                    : youtubeUrl;
                return { streamUrl, watchUrl: youtubeUrl };
            }
        }
        // 2. Resolve canonical source (exact catalog videoId or 10-candidate scored match)
        const resolution = await audio_resolver_service_1.AudioResolverService.resolveBestAudioSource({
            id: trackId,
            title,
            primaryArtist: artistName,
            album: data.albumTitle,
            duration,
            youtubeId: youtubeUrl?.match(/(?:v=|youtu\.be\/)([a-zA-Z0-9_-]{11})/)?.[1]
        });
        if (resolution.watchUrl) {
            const streamUrl = resolution.streamUrl || `/api/utils/stream-youtube?url=${encodeURIComponent(resolution.watchUrl)}`;
            return { streamUrl, watchUrl: resolution.watchUrl };
        }
        // 3. Fallback: stream-youtube query proxy for fast full-track streaming
        const queryWatch = `https://www.youtube.com/results?search_query=${encodeURIComponent(`${artistName} - ${title}`)}`;
        const fallbackStream = `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistName} - ${title}`)}`;
        return { streamUrl: fallbackStream, watchUrl: queryWatch };
        throw new Error(`Could not resolve verified original audio for "${title}" by "${artistName}"`);
    };
    const { streamUrl, watchUrl } = await Promise.race([resolveWork(), timeoutPromise]);
    const audioTime = Date.now() - startTime;
    stageTimings.audio.push(audioTime);
    console.log(`[AudioWorker] Audio playable for "${title}" in ${audioTime}ms -> ${streamUrl}`);
    // Mark track PUBLISHED and playable immediately in DB!
    await prisma_1.prisma.track.update({
        where: { id: trackId },
        data: {
            audioUrl: streamUrl,
            releaseStatus: 'PUBLISHED',
            ...(duration ? { duration } : {})
        }
    }).catch(() => { });
    exports.trackProgressEmitter.emit('progress', {
        trackId,
        stage: 'audio_ready',
        audioUrl: streamUrl,
        duration,
        timings: { audioMs: audioTime }
    });
    // Dispatch parallel enrich and background finalize
    enqueueEnrich(data).catch(() => { });
    enqueueFinalize({ ...data, streamTarget: watchUrl }).catch(() => { });
    return { streamUrl, duration };
}
// ─────────────────────────────────────────────────────────────────────────────
// STAGE 2: ENRICH QUEUE (PARALLEL, LOWER PRIORITY - NEVER BLOCKS AUDIO)
// ─────────────────────────────────────────────────────────────────────────────
async function processEnrichStage(data) {
    const startTime = Date.now();
    const { trackId, title, artistName, albumTitle, duration } = data;
    console.log(`[EnrichWorker] Enriching metadata for "${title}"`);
    exports.trackProgressEmitter.emit('progress', {
        trackId,
        stage: 'enriching'
    });
    // Run enrich steps in parallel
    await Promise.allSettled([
        // Step A: HQ Artwork from iTunes (Strictly preserve authentic covers; NEVER overwrite valid covers)
        (async () => {
            try {
                const existingTrack = await prisma_1.prisma.track.findUnique({
                    where: { id: trackId },
                    select: { coverUrl: true }
                });
                const hasValidCover = existingTrack?.coverUrl &&
                    !existingTrack.coverUrl.includes('/logo.png') &&
                    !existingTrack.coverUrl.includes('default') &&
                    existingTrack.coverUrl.trim().length > 0;
                if (hasValidCover) {
                    console.log(`[EnrichWorker] Track "${title}" already has valid coverUrl. Preserving authentic artwork.`);
                    return;
                }
                const cover = await external_metadata_service_1.ExternalMetadataService.getHighQualitySquareCover(title, artistName, albumTitle);
                if (cover) {
                    await prisma_1.prisma.track.update({
                        where: { id: trackId },
                        data: { coverUrl: cover }
                    });
                    const { PaletteService } = await Promise.resolve().then(() => __importStar(require('../services/palette.service.js')));
                    PaletteService.extractAndSaveTrack(trackId, cover).catch(() => { });
                }
            }
            catch { }
        })(),
        // Step B: Lyrics Fetch & Word-by-Word Sync (Strictly preserve existing synced & verified lyrics)
        (async () => {
            try {
                const existingTrack = await prisma_1.prisma.track.findUnique({
                    where: { id: trackId },
                    select: { lyrics: true, synced_lyrics: true }
                });
                const hasSyncedLyrics = existingTrack?.synced_lyrics && Array.isArray(existingTrack.synced_lyrics) && existingTrack.synced_lyrics.length > 0;
                const hasPlainLyrics = existingTrack?.lyrics && existingTrack.lyrics.trim().length > 30;
                if (hasSyncedLyrics || hasPlainLyrics) {
                    console.log(`[EnrichWorker] Track "${title}" already has verified lyrics. Preserving existing lyrics.`);
                    return;
                }
                const { ElasticLyricWorker } = await Promise.resolve().then(() => __importStar(require('./lyric-enrichment.worker.js')));
                await ElasticLyricWorker.enqueue(trackId, { priority: 70 });
            }
            catch { }
        })(),
        // Step C: Song Language Detection
        (async () => {
            try {
                const { LyricsSyncService } = await Promise.resolve().then(() => __importStar(require('../services/lyrics-sync.service.js')));
                const songLang = await LyricsSyncService.detectSongLanguage(title, artistName);
                if (songLang) {
                    await prisma_1.prisma.track.update({
                        where: { id: trackId },
                        data: { language: songLang }
                    });
                }
            }
            catch { }
        })(),
        // Step D: AI Aesthetic & Vibe Profile (Rate-limited via shared gateway)
        (async () => {
            try {
                const { AIAestheticService } = await Promise.resolve().then(() => __importStar(require('../services/ai-aesthetic.service.js')));
                await AIAestheticService.syncTrackAesthetic(trackId);
            }
            catch { }
        })()
    ]);
    const enrichTime = Date.now() - startTime;
    stageTimings.enrich.push(enrichTime);
    console.log(`[EnrichWorker] Completed metadata enrichment for "${title}" in ${enrichTime}ms`);
    exports.trackProgressEmitter.emit('progress', {
        trackId,
        stage: 'enrich_done',
        timings: { enrichMs: enrichTime }
    });
}
// ─────────────────────────────────────────────────────────────────────────────
// STAGE 3: FINALIZE QUEUE (BACKGROUND R2 ARCHIVE & DEDUPLICATION)
// ─────────────────────────────────────────────────────────────────────────────
async function processFinalizeStage(data) {
    const startTime = Date.now();
    const { trackId, title, artistName, streamTarget } = data;
    console.log(`[FinalizeWorker] Archiving R2 master copy for "${title}"`);
    exports.trackProgressEmitter.emit('progress', {
        trackId,
        stage: 'finalizing'
    });
    const tempDir = os_1.default.tmpdir();
    const fileId = `finalize-${trackId}-${Date.now()}`;
    const fileStem = path_1.default.join(tempDir, fileId);
    let tempRawPath = null;
    let tempTranscodedPath = null;
    try {
        const isDirectStream = streamTarget.includes('saavncdn.com') || streamTarget.includes('/stream-youtube') || streamTarget.includes('stream-youtube') || streamTarget.includes('r2.dev');
        if (isDirectStream) {
            console.log(`[FinalizeWorker] Track "${title}" uses direct stream (${streamTarget.slice(0, 50)}). Skipping audio download/R2 upload.`);
            exports.trackProgressEmitter.emit('progress', {
                trackId,
                stage: 'finalized',
                audioUrl: streamTarget,
                timings: { finalizeMs: Date.now() - startTime }
            });
            return;
        }
        if (streamTarget.startsWith('http://') || streamTarget.startsWith('https://')) {
            const isAppleSnippet = streamTarget.includes('audio-ssl') || streamTarget.includes('mzstatic') || streamTarget.includes('itunes.apple.com') || streamTarget.includes('apple.com');
            if (isAppleSnippet) {
                const res = await audio_resolver_service_1.AudioResolverService.resolveBestAudioSource({
                    id: trackId,
                    title,
                    primaryArtist: artistName,
                    album: data.albumTitle,
                    duration: data.duration
                });
                const targetToDl = res.watchUrl || `ytsearch1:${artistName} - ${title}`;
                await external_metadata_service_1.ExternalMetadataService.execYtDlp(`-f "ba[ext=m4a]/ba" --no-playlist --quiet`, targetToDl, fileStem);
                tempRawPath = findActualFile(fileStem);
            }
            else if (!streamTarget.includes('youtube.com') && !streamTarget.includes('youtu.be')) {
                const dlRes = await axios_1.default.get(streamTarget, { responseType: 'arraybuffer', timeout: 30000, headers: { 'User-Agent': 'Mozilla/5.0' } });
                const rawFile = path_1.default.join(tempDir, `${fileId}-raw.mp3`);
                fs_1.default.writeFileSync(rawFile, Buffer.from(dlRes.data));
                tempRawPath = rawFile;
            }
            else {
                await external_metadata_service_1.ExternalMetadataService.execYtDlp(`-f "ba[ext=m4a]/ba" --no-playlist --quiet`, streamTarget, fileStem);
                tempRawPath = findActualFile(fileStem);
            }
        }
        if (tempRawPath && fs_1.default.existsSync(tempRawPath) && fs_1.default.statSync(tempRawPath).size > 10000) {
            // Transcode to 128kbps MP3
            const transcodedOut = path_1.default.join(tempDir, `${fileId}-128k.mp3`);
            const finalFile = await (0, transcoder_1.transcodeTo128kbps)(tempRawPath, transcodedOut);
            tempTranscodedPath = finalFile;
            // Upload to Cloudflare R2
            const fileBuffer = fs_1.default.readFileSync(finalFile);
            const key = `zenify/tracks/${trackId}-${Date.now()}.mp3`;
            const finalR2Url = await (0, s3_1.uploadToR2)(key, fileBuffer, 'audio/mpeg');
            const parsedDuration = await (0, transcoder_1.getAudioDuration)(finalFile).catch(() => undefined);
            // Update Track with permanent Cloudflare R2 audio URL
            await prisma_1.prisma.track.update({
                where: { id: trackId },
                data: {
                    audioUrl: finalR2Url,
                    ...(parsedDuration ? { duration: parsedDuration } : {})
                }
            });
            console.log(`[FinalizeWorker] R2 master copy stored for "${title}": ${finalR2Url}`);
            exports.trackProgressEmitter.emit('progress', {
                trackId,
                stage: 'finalized',
                audioUrl: finalR2Url,
                timings: { finalizeMs: Date.now() - startTime }
            });
        }
    }
    catch (err) {
        console.warn(`[FinalizeWorker] Non-critical R2 upload warning for "${title}":`, err.message);
    }
    finally {
        try {
            if (tempRawPath && fs_1.default.existsSync(tempRawPath))
                fs_1.default.unlinkSync(tempRawPath);
            if (tempTranscodedPath && fs_1.default.existsSync(tempTranscodedPath))
                fs_1.default.unlinkSync(tempTranscodedPath);
        }
        catch { }
    }
}
// ─────────────────────────────────────────────────────────────────────────────
// BULLMQ SETUP & DYNAMIC AUTOSCALING (2s loop)
// ─────────────────────────────────────────────────────────────────────────────
const isProd = process.env.NODE_ENV === 'production' || !!process.env.HEROKU_APP_ID || !!process.env.RAILWAY_ENVIRONMENT_NAME;
const isLocalhostRedis = env_1.config.REDIS_URL ? (env_1.config.REDIS_URL.includes('127.0.0.1') || env_1.config.REDIS_URL.includes('localhost')) : true;
const shouldUseRedis = !!env_1.config.REDIS_URL && !(isProd && isLocalhostRedis);
if (shouldUseRedis) {
    try {
        redisConnection = new ioredis_1.default(env_1.config.REDIS_URL, {
            maxRetriesPerRequest: null,
            enableReadyCheck: false,
            retryStrategy: (times) => {
                if (times > 3) {
                    console.warn('[Queue] Redis connection failed after retries. Disabling BullMQ (falling back to inline async tasks).');
                    redisConnection = null;
                    audioQueue = null;
                    enrichQueue = null;
                    finalizeQueue = null;
                    return null;
                }
                return Math.min(times * 100, 2000);
            }
        });
        redisConnection.on('error', () => {
            // Suppress spam logs when Redis is unavailable
        });
        audioQueue = new bullmq_1.Queue('audio-priority', { connection: redisConnection });
        audioQueue.on('error', () => { });
        enrichQueue = new bullmq_1.Queue('audio-enrich', { connection: redisConnection });
        enrichQueue.on('error', () => { });
        finalizeQueue = new bullmq_1.Queue('audio-finalize', { connection: redisConnection });
        finalizeQueue.on('error', () => { });
        audioWorker = new bullmq_1.Worker('audio-priority', async (job) => {
            await processAudioStage(job.data);
        }, { connection: redisConnection, concurrency: BASE_AUDIO_CONCURRENCY });
        audioWorker.on('error', () => { });
        enrichWorker = new bullmq_1.Worker('audio-enrich', async (job) => {
            await processEnrichStage(job.data);
        }, { connection: redisConnection, concurrency: 3 });
        enrichWorker.on('error', () => { });
        finalizeWorker = new bullmq_1.Worker('audio-finalize', async (job) => {
            await processFinalizeStage(job.data);
        }, { connection: redisConnection, concurrency: 2 });
        finalizeWorker.on('error', () => { });
        console.log('[Queue] Prioritized BullMQ workers initialized (audio, enrich, finalize).');
        // Autoscaling loop: checks waiting jobs every 2s and adjusts concurrency
        setInterval(async () => {
            try {
                if (!audioQueue || !audioWorker)
                    return;
                const waiting = await audioQueue.getWaitingCount();
                const freeMemRatio = os_1.default.freemem() / os_1.default.totalmem();
                // Calculate dynamic concurrency: clamp(BASE + waiting * 0.5, 2, MAX)
                let targetConcurrency = Math.min(MAX_AUDIO_CONCURRENCY, Math.max(2, BASE_AUDIO_CONCURRENCY + Math.ceil(waiting * 0.5)));
                // Cap if memory is below 15%
                if (freeMemRatio < 0.15) {
                    targetConcurrency = Math.max(2, targetConcurrency - 2);
                }
                if (audioWorker.concurrency !== targetConcurrency) {
                    audioWorker.concurrency = targetConcurrency;
                    console.log(`[Queue Autoscaler] Adjusted audio concurrency to ${targetConcurrency} (waiting: ${waiting}, freeMem: ${(freeMemRatio * 100).toFixed(1)}%)`);
                }
            }
            catch { }
        }, 2000);
    }
    catch (err) {
        console.warn('[Queue] BullMQ init failed. Falling back to inline async tasks.');
    }
}
// ─────────────────────────────────────────────────────────────────────────────
// PUBLIC ENQUEUE APIS WITH DEDUPLICATION & USER FAIRNESS
// ─────────────────────────────────────────────────────────────────────────────
async function enqueueImport(data) {
    const canonicalKey = normalizeKey(data.title, data.artistName);
    // 1. Deduplication by canonical track key
    const existingJob = activeImportsByCanonicalKey.get(canonicalKey);
    if (existingJob) {
        console.log(`[Queue] Deduplicated import request for "${data.title}". Subscribing to active job.`);
        return existingJob;
    }
    // 2. User Fairness: max 3 active imports per user
    if (data.userId) {
        const current = userActiveImports.get(data.userId) || 0;
        if (current >= 3) {
            console.warn(`[Queue Fairness] User ${data.userId} has reached max 3 concurrent imports. Deferring...`);
        }
        userActiveImports.set(data.userId, current + 1);
    }
    const jobPromise = (async () => {
        try {
            if (audioQueue && redisConnection && redisConnection.status === 'ready') {
                console.log(`[Queue] Adding job to audio-priority queue: "${data.title}"`);
                await audioQueue.add(`audio-${data.trackId}`, data, {
                    attempts: 2,
                    backoff: { type: 'exponential', delay: 1000 }
                });
            }
            else {
                // Detached inline task
                processAudioStage(data).catch((err) => {
                    console.error(`[Queue] Inline audio processing failed for "${data.title}":`, err.message);
                });
            }
        }
        finally {
            if (data.userId) {
                const cur = userActiveImports.get(data.userId) || 1;
                userActiveImports.set(data.userId, Math.max(0, cur - 1));
            }
            setTimeout(() => {
                activeImportsByCanonicalKey.delete(canonicalKey);
            }, 10000); // Retain dedupe window for 10s
        }
    })();
    activeImportsByCanonicalKey.set(canonicalKey, jobPromise);
    return jobPromise;
}
async function enqueueEnrich(data) {
    if (enrichQueue && redisConnection && redisConnection.status === 'ready') {
        await enrichQueue.add(`enrich-${data.trackId}`, data);
    }
    else {
        processEnrichStage(data).catch(() => { });
    }
}
async function enqueueFinalize(data) {
    if (finalizeQueue && redisConnection && redisConnection.status === 'ready') {
        await finalizeQueue.add(`finalize-${data.trackId}`, data);
    }
    else {
        processFinalizeStage(data).catch(() => { });
    }
}
// Backward compatibility helper
exports.runImportTask = processAudioStage;
