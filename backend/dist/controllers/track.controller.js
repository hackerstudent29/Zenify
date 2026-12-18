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
exports.TrackController = void 0;
const track_service_1 = require("../services/track.service");
const audio_processor_service_1 = require("../services/audio-processor.service");
const inFlightInstantImports = new Map();
class TrackController {
    trackService;
    constructor(server) {
        this.trackService = new track_service_1.TrackService(server);
    }
    create = async (req, reply) => {
        const track = await this.trackService.create(req.body);
        // Trigger palette extraction & AI Vision in background
        if (track) {
            if (track.coverUrl) {
                Promise.resolve().then(() => __importStar(require('../services/palette.service.js'))).then(({ PaletteService }) => {
                    PaletteService.extractAndSaveTrack(track.id, track.coverUrl).catch((err) => {
                        console.error(`[TrackController] Failed to extract palette for track ${track.id}:`, err);
                    });
                }).catch((err) => {
                    console.error('[TrackController] Failed to import PaletteService:', err);
                });
            }
            Promise.resolve().then(() => __importStar(require('../services/ai-aesthetic.service.js'))).then(({ AIAestheticService }) => {
                AIAestheticService.syncTrackAesthetic(track.id).catch((err) => {
                    console.error(`[TrackController] Failed to sync aesthetic for track ${track.id}:`, err);
                });
            }).catch((err) => {
                console.error('[TrackController] Failed to import AIAestheticService:', err);
            });
            Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js'))).then(({ ElasticLyricWorker }) => {
                ElasticLyricWorker.enqueue(track.id, { priority: 70 }).catch(() => { });
            }).catch(() => { });
        }
        return reply.status(201).send(track);
    };
    upload = async (req, reply) => {
        const userId = req.user?.id;
        const parts = req.parts();
        const track = await this.trackService.upload(parts, userId);
        // Trigger palette extraction & AI Vision in background
        if (track) {
            if (track.coverUrl) {
                Promise.resolve().then(() => __importStar(require('../services/palette.service.js'))).then(({ PaletteService }) => {
                    PaletteService.extractAndSaveTrack(track.id, track.coverUrl).catch((err) => {
                        console.error(`[TrackController] Failed to extract palette for track ${track.id}:`, err);
                    });
                }).catch((err) => {
                    console.error('[TrackController] Failed to import PaletteService:', err);
                });
            }
            Promise.resolve().then(() => __importStar(require('../services/ai-aesthetic.service.js'))).then(({ AIAestheticService }) => {
                AIAestheticService.syncTrackAesthetic(track.id).catch((err) => {
                    console.error(`[TrackController] Failed to sync aesthetic for track ${track.id}:`, err);
                });
            }).catch((err) => {
                console.error('[TrackController] Failed to import AIAestheticService:', err);
            });
            Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js'))).then(({ ElasticLyricWorker }) => {
                ElasticLyricWorker.enqueue(track.id, { priority: 70 }).catch(() => { });
            }).catch(() => { });
        }
        return reply.status(201).send(track);
    };
    importExternal = async (req, reply) => {
        const userId = req.user?.id;
        const track = await this.trackService.importExternal(req.body, userId);
        // Trigger palette extraction & AI Vision in background
        if (track) {
            if (track.coverUrl) {
                Promise.resolve().then(() => __importStar(require('../services/palette.service.js'))).then(({ PaletteService }) => {
                    PaletteService.extractAndSaveTrack(track.id, track.coverUrl).catch((err) => {
                        console.error(`[TrackController] Failed to extract palette for track ${track.id}:`, err);
                    });
                }).catch((err) => {
                    console.error('[TrackController] Failed to import PaletteService:', err);
                });
            }
            Promise.resolve().then(() => __importStar(require('../services/ai-aesthetic.service.js'))).then(({ AIAestheticService }) => {
                AIAestheticService.syncTrackAesthetic(track.id).catch((err) => {
                    console.error(`[TrackController] Failed to sync aesthetic for track ${track.id}:`, err);
                });
            }).catch((err) => {
                console.error('[TrackController] Failed to import AIAestheticService:', err);
            });
            Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js'))).then(({ ElasticLyricWorker }) => {
                ElasticLyricWorker.enqueue(track.id, { priority: 80 }).catch(() => { });
            }).catch(() => { });
        }
        return reply.status(201).send(track);
    };
    importInstant = async (req, reply) => {
        const userId = req.user?.id || undefined;
        const data = req.body;
        console.log(`[ImportInstant] Received instant play request for "${data.title}" by ${data.artistName} (sourceId: ${data.sourceId || data.id}, isrc: ${data.isrc})`);
        // Step 1: Look up in DB by sourceId / ISRC / UUID, AND Title + Artist!
        const candidateSourceId = data.sourceId || data.youtubeId || (data.id && !data.id.startsWith('itunes-') && !data.id.startsWith('apple-') && !data.id.startsWith('rapid-') ? data.id : undefined);
        const cleanTitle = (data.title || '').trim();
        const cleanArtist = (data.artistName || '').trim();
        try {
            const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
            const orConditions = [];
            if (data.isrc)
                orConditions.push({ isrc: data.isrc });
            if (candidateSourceId)
                orConditions.push({ youtubeId: candidateSourceId });
            if (data.id && !data.id.startsWith('itunes-') && !data.id.startsWith('apple-') && !data.id.startsWith('yt-') && !data.id.startsWith('sp-') && !data.id.startsWith('rapid-')) {
                orConditions.push({ id: data.id });
            }
            // Title + Artist search in DB (case-insensitive)
            if (cleanTitle && cleanArtist) {
                orConditions.push({
                    title: { equals: cleanTitle, mode: 'insensitive' },
                    artist: { name: { equals: cleanArtist, mode: 'insensitive' } }
                });
            }
            else if (cleanTitle) {
                orConditions.push({
                    title: { equals: cleanTitle, mode: 'insensitive' }
                });
            }
            if (orConditions.length > 0) {
                const existingTrack = await prisma.track.findFirst({
                    where: {
                        deletedAt: null,
                        OR: orConditions
                    },
                    include: { artist: true, album: true }
                });
                if (existingTrack && existingTrack.audioUrl && existingTrack.audioUrl.length > 5) {
                    console.log(`[ImportInstant] Found existing track in DB: "${existingTrack.title}" (${existingTrack.id}) with audioUrl.`);
                    return reply.status(200).send(existingTrack);
                }
            }
        }
        catch (dbErr) {
            console.warn('[ImportInstant] DB pre-lookup error:', dbErr.message);
        }
        const dedupeKey = data.isrc || candidateSourceId || `${(data.title || '').trim().toLowerCase()}:${(data.artistName || '').trim().toLowerCase()}`;
        if (inFlightInstantImports.has(dedupeKey)) {
            console.log(`[ImportInstant] In-flight deduplication hit for "${data.title}". Reusing active import promise.`);
            try {
                const existingTrack = await inFlightInstantImports.get(dedupeKey);
                return reply.status(200).send(existingTrack);
            }
            catch (e) {
                // If previous attempt failed, allow fresh attempt
            }
        }
        const taskPromise = (async () => {
            // Step 1: Resolve high-speed playable audio stream URL (<50ms)
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            let audioUrl = data.audioUrl;
            if (audioUrl && (audioUrl.startsWith('local:') ||
                audioUrl.includes('itunes.apple.com') ||
                audioUrl.includes('audio-ssl') ||
                audioUrl.includes('mzstatic') ||
                audioUrl.includes('apple.com'))) {
                audioUrl = undefined;
            }
            // Step 1: Detect track singing language
            const { AILyricsService } = await Promise.resolve().then(() => __importStar(require('../services/ai-lyrics.service.js')));
            const detectedLangObj = await AILyricsService.detectSongLanguageDetails({
                title: data.title,
                artist: data.artistName,
                album: data.albumTitle,
                skipLLM: true
            }).catch(() => null);
            const targetLang = (detectedLangObj?.language || data.language || 'english').toLowerCase();
            // Step 2: Resolve canonical audio source using AudioResolverService (exact videoId if available, otherwise 10 scored candidates)
            const { AudioResolverService } = await Promise.resolve().then(() => __importStar(require('../services/audio-resolver.service.js')));
            const resolution = await AudioResolverService.resolveBestAudioSource({
                id: data.id,
                title: data.title,
                primaryArtist: data.artistName,
                album: data.albumTitle,
                duration: data.duration,
                language: targetLang,
                youtubeId: data.youtubeId || (data.id && (data.id.startsWith('yt-') || data.id.startsWith('yt:')) ? data.id.replace(/^yt[:-]/, '') : undefined)
            });
            if (resolution.watchUrl) {
                audioUrl = resolution.watchUrl;
                if (resolution.videoId)
                    data.youtubeId = resolution.videoId;
                console.log(`[ImportInstant] Canonical audio source resolved (${resolution.source}, score: ${resolution.score}): ${audioUrl}`);
            }
            else if (!audioUrl) {
                audioUrl = `${data.artistName || 'Unknown'} - ${data.title}`;
            }
            // Step 2: Import track into DB
            const track = await this.trackService.importExternal({
                ...data,
                audioUrl,
            }, userId);
            if (track) {
                const trackArtistName = track.artist?.name || data.artistName || 'Unknown Artist';
                // ==========================================
                // 🚀 PARALLEL WORKERS SYSTEM FOR INSTANT IMPORT
                // ==========================================
                // WORKER 1: Audio Stream Downloader, 128kbps Transcoder & Cloud R2 Storage Sync
                Promise.resolve().then(() => __importStar(require('../queues/import.queue.js'))).then(({ enqueueImport }) => {
                    enqueueImport({
                        trackId: track.id,
                        youtubeUrl: audioUrl,
                        title: track.title,
                        artistName: trackArtistName,
                        duration: track.duration || data.duration,
                        userId: userId,
                        isInstant: true
                    }).catch(err => console.error('[Worker 1: Audio/R2] Failed:', err.message));
                });
                // WORKER 2: Elastic Synced Lyrics & Deepgram Onset Alignment Worker
                (async () => {
                    try {
                        const { ElasticLyricWorker } = await Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js')));
                        await ElasticLyricWorker.enqueue(track.id, { priority: 90, userInitiated: true });
                        console.log(`[Worker 2: Lyrics] Elastic lyrics & onset alignment scheduled/processed for "${track.title}"`);
                    }
                    catch (lyricErr) {
                        console.warn('[Worker 2: Lyrics] Lyrics enrichment failed:', lyricErr.message);
                    }
                })();
                // WORKER 3: Parallel Track & Artist Details Enrichment (Metadata / Covers / Bios)
                (async () => {
                    try {
                        const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
                        const meta = await ExternalMetadataService.searchITunesMetadata(track.title, trackArtistName, data.albumTitle).catch(() => null);
                        if (meta) {
                            const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
                            const current = await prisma.track.findUnique({
                                where: { id: track.id },
                                select: { coverUrl: true }
                            });
                            const hasCover = current?.coverUrl && !current.coverUrl.includes('/logo.png') && !current.coverUrl.includes('default') && current.coverUrl.trim().length > 0;
                            await prisma.track.update({
                                where: { id: track.id },
                                data: {
                                    genre: meta.genre || undefined,
                                    releaseDate: meta.releaseDate ? new Date(meta.releaseDate) : undefined,
                                    coverUrl: meta.coverUrl && !hasCover ? meta.coverUrl : undefined
                                }
                            });
                            console.log(`[Worker 3: Details] Enriched track metadata for "${track.title}"`);
                        }
                    }
                    catch (metaErr) {
                        console.warn('[Worker 3: Details] Metadata enrichment failed:', metaErr.message);
                    }
                })();
                // WORKER 4: Color Palette & Visual Aesthetic Sync Worker
                if (track.coverUrl) {
                    Promise.resolve().then(() => __importStar(require('../services/palette.service.js'))).then(({ PaletteService }) => {
                        PaletteService.extractAndSaveTrack(track.id, track.coverUrl).catch(err => console.error('[Worker 4: Palette] Failed:', err.message));
                    });
                }
                Promise.resolve().then(() => __importStar(require('../services/ai-aesthetic.service.js'))).then(({ AIAestheticService }) => {
                    AIAestheticService.syncTrackAesthetic(track.id).catch(err => console.error('[Worker 4: Aesthetic] Failed:', err.message));
                });
                if (data.audioUrl && (data.audioUrl.includes('audio-ssl') || data.audioUrl.includes('mzstatic') || data.audioUrl.includes('apple.com'))) {
                    track.audioUrl = data.audioUrl;
                }
                else if (audioUrl) {
                    const trackArtistName = track.artist?.name || data.artistName || '';
                    const playableUrl = (audioUrl.includes('youtube.com') || audioUrl.includes('youtu.be'))
                        ? `/api/utils/stream-youtube?url=${encodeURIComponent(audioUrl)}&trackId=${track.id}&title=${encodeURIComponent(track.title)}&artist=${encodeURIComponent(trackArtistName)}`
                        : audioUrl;
                    console.log(`[ImportInstant] Using resolved audioUrl for instant playback: ${playableUrl.slice(0, 80)}`);
                    track.audioUrl = playableUrl;
                }
            }
            return track;
        })().finally(() => {
            inFlightInstantImports.delete(dedupeKey);
        });
        inFlightInstantImports.set(dedupeKey, taskPromise);
        try {
            const track = await taskPromise;
            return reply.status(201).send(track);
        }
        catch (error) {
            console.error(`[ImportInstant] Failed to instantly import track:`, error);
            return reply.status(500).send({ error: 'Failed to instant import track' });
        }
    };
    importBatch = async (req, reply) => {
        const userId = req.user?.id;
        const { tracks, opts } = req.body;
        console.log(`[BatchImport] Received ${tracks.length} track(s) for background import. Returning 202 immediately.`);
        // Detached promise to process in background
        (async () => {
            const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
            let successCount = 0;
            let failCount = 0;
            for (let i = 0; i < tracks.length; i++) {
                const trackData = tracks[i];
                console.log(`[BatchImport] Processing ${i + 1}/${tracks.length}: "${trackData.title}" by ${trackData.artistName}`);
                try {
                    let audioUrl = trackData.audioUrl;
                    let lyrics = trackData.lyrics;
                    if (!audioUrl || audioUrl.startsWith('local:') || audioUrl.includes('itunes.apple.com') || audioUrl.includes('audio-ssl')) {
                        console.log(`[BatchImport] Resolving full audio stream for "${trackData.title}"...`);
                        const audioResult = await ExternalMetadataService.fetchAudio(trackData.title, trackData.artistName, trackData.duration, trackData.customUrl || undefined, { preview: false }).catch(e => {
                            console.warn(`[BatchImport] Audio search failed for "${trackData.title}":`, e.message);
                            return null;
                        });
                        if (audioResult) {
                            audioUrl = audioResult.watchUrl || audioResult.url;
                            console.log(`[BatchImport] Found audio for "${trackData.title}": ${audioUrl}`);
                        }
                        else {
                            // Search fallback: Use clean search query as audio link target
                            audioUrl = `${trackData.artistName || 'Various Artists'} - ${trackData.title}`;
                            console.log(`[BatchImport] Using search target fallback for "${trackData.title}": ${audioUrl}`);
                        }
                    }
                    if (audioUrl) {
                        const importedTrack = await this.trackService.importExternal({
                            ...trackData,
                            audioUrl,
                            lyrics
                        }, userId);
                        if (importedTrack) {
                            successCount++;
                            if (importedTrack.coverUrl) {
                                Promise.resolve().then(() => __importStar(require('../services/palette.service.js'))).then(({ PaletteService }) => {
                                    PaletteService.extractAndSaveTrack(importedTrack.id, importedTrack.coverUrl).catch(console.error);
                                }).catch(console.error);
                            }
                            Promise.resolve().then(() => __importStar(require('../services/ai-aesthetic.service.js'))).then(({ AIAestheticService }) => {
                                AIAestheticService.syncTrackAesthetic(importedTrack.id).catch(console.error);
                            });
                        }
                    }
                    else {
                        failCount++;
                    }
                }
                catch (e) {
                    failCount++;
                    console.error(`[BatchImport] Failed track: ${trackData.title}`, e);
                }
            }
            console.log(`[BatchImport] ✅ Complete! ${successCount} succeeded, ${failCount} failed out of ${tracks.length} total.`);
        })();
        return reply.status(202).send({ message: "Batch import started in the background", total: tracks.length });
    };
    download = async (req, reply) => {
        // @ts-ignore
        await this.trackService.incrementDownloadCount(req.params.id);
        return reply.send({ status: 'downloading' });
    };
    processDownload = async (req, reply) => {
        try {
            const track = await this.trackService.findOne(req.params.id);
            if (!track || !track.audioUrl) {
                return reply.status(404).send({ error: 'Track not found or audio missing' });
            }
            const format = req.query.format || 'mp3';
            const fx = req.query.fx || 'flat';
            const speed = parseFloat(req.query.speed || '1.0');
            const direction8D = req.query.direction8d || 'clockwise';
            const freq8D = parseFloat(req.query.freq8d || '0.125');
            // Format filename safely
            const artistName = track.artist?.name || 'Unknown Artist';
            const safeTitle = track.title.replace(/[^a-zA-Z0-9 -]/g, '');
            const safeArtist = artistName.replace(/[^a-zA-Z0-9 -]/g, '');
            const fxSuffix = (fx !== 'flat' || speed !== 1.0) ? ` (${fx.toUpperCase()}${speed !== 1.0 ? ` ${speed}x` : ''})` : '';
            const filename = `${safeTitle} - ${safeArtist}${fxSuffix}`;
            await this.trackService.incrementDownloadCount(track.id);
            let audioUrl = track.audioUrl;
            const isPreviewOrSpotify = audioUrl ? (audioUrl.includes('itunes.apple.com') ||
                audioUrl.includes('audio-ssl') ||
                audioUrl.includes('mzstatic.com') ||
                audioUrl.startsWith('spotify:') ||
                audioUrl.includes('spotify.com')) : true;
            if (isPreviewOrSpotify || !audioUrl) {
                const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
                console.log(`[processDownload] Dynamically resolving audio stream for "${track.title}"...`);
                const audioResult = await ExternalMetadataService.fetchAudio(track.title, track.artist?.name || 'Unknown Artist', track.duration || undefined, undefined, { preview: false }).catch((e) => {
                    console.warn(`[processDownload] Dynamic audio resolution failed:`, e.message);
                    return null;
                });
                if (audioResult && audioResult.watchUrl && (audioResult.watchUrl.includes('youtube.com') || audioResult.watchUrl.includes('youtu.be'))) {
                    audioUrl = audioResult.watchUrl;
                }
                else {
                    audioUrl = `${track.artist?.name || 'Unknown'} - ${track.title}`;
                }
                await this.trackService.update(track.id, { audioUrl });
            }
            // If audioUrl is a YouTube URL or query, resolve it to direct media stream link using yt-dlp
            if (audioUrl.includes('youtube.com') || audioUrl.includes('youtu.be') || (!audioUrl.startsWith('http') && !audioUrl.startsWith('uploads/') && !audioUrl.startsWith('/') && !audioUrl.startsWith('zenify/'))) {
                const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
                let targetYtUrl = audioUrl;
                if (!targetYtUrl.startsWith('http')) {
                    const ytCandidates = await ExternalMetadataService.searchYoutubeDirect(targetYtUrl).catch(() => []);
                    if (ytCandidates && ytCandidates.length > 0) {
                        targetYtUrl = `https://www.youtube.com/watch?v=${ytCandidates[0].id}`;
                    }
                    else {
                        return reply.status(404).send({ error: 'Could not resolve track query on YouTube' });
                    }
                }
                try {
                    const { safeExecFile } = await Promise.resolve().then(() => __importStar(require('../utils/security.js')));
                    let ytBin = 'yt-dlp';
                    const path = require('path');
                    const fs = require('fs');
                    const localExe = path.resolve(process.cwd(), 'yt-dlp.exe');
                    if (fs.existsSync(localExe)) {
                        ytBin = localExe;
                    }
                    console.log(`[processDownload] Resolving direct stream URL using ${ytBin} for: ${targetYtUrl}`);
                    const [binExecutable, ...binPrefix] = ytBin.split(' ');
                    const gArgs = [...binPrefix, '--js-runtimes', 'node', '-g', '--force-ipv4', '-f', 'bestaudio[ext=m4a]/bestaudio/best', '--no-playlist', targetYtUrl];
                    const { stdout } = await safeExecFile(binExecutable, gArgs, { timeout: 15000 });
                    const directMediaUrl = stdout.trim().split('\n')[0];
                    if (directMediaUrl && directMediaUrl.startsWith('http')) {
                        audioUrl = directMediaUrl;
                    }
                    else {
                        throw new Error("Empty resolved URL");
                    }
                }
                catch (dlpErr) {
                    console.warn(`[processDownload] yt-dlp -g resolution failed: ${dlpErr.message}. Falling back to public API...`);
                    const streamUrl = await ExternalMetadataService.fetchYoutubeAudioViaPublicAPI(targetYtUrl).catch(() => null);
                    if (streamUrl) {
                        audioUrl = streamUrl;
                    }
                    else {
                        return reply.status(500).send({ error: 'Failed to resolve YouTube audio stream' });
                    }
                }
            }
            const finalAudioUrl = audioUrl.startsWith('http') ? audioUrl : `https://${audioUrl}`;
            await audio_processor_service_1.AudioProcessorService.processAndStream(finalAudioUrl, format, fx, speed, direction8D, freq8D, reply, filename);
        }
        catch (error) {
            console.error('[TrackController] Process download failed:', error);
            if (!reply.raw.headersSent) {
                return reply.status(500).send({ error: 'Failed to process audio for download' });
            }
        }
    };
    getAll = async (req, reply) => {
        let isAdmin = false;
        try {
            const token = req.headers.authorization
                ? req.headers.authorization.replace('Bearer ', '')
                : req.cookies?.accessToken;
            if (token) {
                const decoded = await req.server.jwt.verify(token);
                if (decoded && decoded.role === 'ADMIN') {
                    isAdmin = true;
                }
            }
        }
        catch (e) {
            // Optional auth verification failed
        }
        return this.trackService.findAll(req.query, isAdmin);
    };
    getFeatured = async (_req, _reply) => {
        return this.trackService.getFeatured();
    };
    getTrending = async (_req, _reply) => {
        return this.trackService.getTrending();
    };
    getOne = async (req, reply) => {
        let isAdmin = false;
        try {
            const token = req.headers.authorization
                ? req.headers.authorization.replace('Bearer ', '')
                : req.cookies?.accessToken;
            if (token) {
                const decoded = await req.server.jwt.verify(token);
                if (decoded && decoded.role === 'ADMIN') {
                    isAdmin = true;
                }
            }
        }
        catch (e) {
            // Optional auth verification failed
        }
        return this.trackService.findOne(req.params.id, isAdmin);
    };
    update = async (req, reply) => {
        if (req.isMultipart()) {
            const userId = req.user?.id;
            const parts = req.parts();
            return this.trackService.updateWithUpload(req.params.id, parts, userId);
        }
        else {
            return this.trackService.update(req.params.id, req.body);
        }
    };
    delete = async (req, reply) => {
        await this.trackService.softDelete(req.params.id);
        return reply.status(204).send();
    };
    play = async (req, reply) => {
        // Logic to return signed URL could go here if using Cloudinary
        // For now, we just increment play count
        let userId = req.user?.id;
        if (!userId) {
            try {
                const token = req.headers.authorization
                    ? req.headers.authorization.replace('Bearer ', '')
                    : req.cookies?.accessToken;
                if (token) {
                    const decoded = await req.server.jwt.verify(token);
                    if (decoded && decoded.id) {
                        userId = decoded.id;
                    }
                }
            }
            catch (e) {
                // Ignore optional auth error
            }
        }
        this.trackService.incrementStreamCount(req.params.id, userId, req.body);
        // Dynamically trigger background elastic lyrics check / onset calibration
        Promise.resolve().then(() => __importStar(require('../queues/lyric-enrichment.worker.js'))).then(({ ElasticLyricWorker }) => {
            ElasticLyricWorker.enqueue(req.params.id, { priority: 95, userInitiated: true }).catch(() => { });
        }).catch(() => { });
        return reply.send({ status: 'playing' });
    };
    heartbeat = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId)
            return reply.status(401).send({ message: "Unauthorized" });
        await this.trackService.incrementListenDuration(req.params.id, userId, req.body.duration || 60, req.body.progress);
        return reply.send({ status: 'recorded' });
    };
    getLiked = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId)
            return reply.status(401).send({ error: 'Unauthorized' });
        return this.trackService.getLiked(userId);
    };
    toggleLike = async (req, reply) => {
        const userId = req.user?.id;
        if (!userId)
            return reply.status(401).send({ error: 'Unauthorized' });
        const result = await this.trackService.toggleLike(userId, req.params.id, req.body);
        return reply.send(result);
    };
    updateDuration = async (req, reply) => {
        const { duration } = req.body;
        if (!duration || isNaN(duration) || duration <= 0 || duration > 7200) {
            return reply.status(400).send({ message: "Invalid duration value" });
        }
        await this.trackService.updateTrackDuration(req.params.id, Math.round(duration));
        return reply.send({ status: 'updated' });
    };
    updateLyricsOffset = async (req, reply) => {
        const { offset } = req.body;
        if (typeof offset !== 'number') {
            return reply.status(400).send({ message: "Invalid offset value" });
        }
        await this.trackService.updateLyricsOffset(req.params.id, Math.round(offset));
        return reply.send({ status: 'updated', offset: Math.round(offset) });
    };
    convertFormat = async (req, reply) => {
        try {
            const data = await req.file();
            if (!data) {
                return reply.status(400).send({ error: 'No audio file provided' });
            }
            const format = req.query.format || 'mp3';
            const filename = req.query.filename || 'Converted Audio';
            await audio_processor_service_1.AudioProcessorService.convertFormat(data.file, format, reply, filename);
        }
        catch (error) {
            console.error('[TrackController] Format conversion failed:', error);
            if (!reply.raw.headersSent) {
                return reply.status(500).send({ error: 'Failed to convert format' });
            }
        }
    };
    streamTrack = async (req, reply) => {
        try {
            const track = await this.trackService.findOne(req.params.id);
            if (!track || !track.audioUrl) {
                return reply.status(404).send({ error: 'Track audio not found' });
            }
            // Direct R2 HTTP 302 redirect for native client Range (206 Partial Content) seeking (<100ms startup)
            if (track.audioUrl.startsWith('http://') || track.audioUrl.startsWith('https://')) {
                return reply.redirect(track.audioUrl, 302);
            }
            const path = await Promise.resolve().then(() => __importStar(require('path')));
            const fs = await Promise.resolve().then(() => __importStar(require('fs')));
            const localPath = path.join(__dirname, '../../', track.audioUrl.replace(/^\//, ''));
            if (fs.existsSync(localPath)) {
                return reply.sendFile(path.basename(localPath), path.dirname(localPath));
            }
            return reply.status(404).send({ error: 'Local audio file missing' });
        }
        catch (err) {
            console.error('[TrackController] Stream track failed:', err);
            return reply.status(500).send({ error: 'Failed to stream track' });
        }
    };
    checkLocal = async (req, reply) => {
        const { title, artist, id, youtubeId } = req.query;
        const cleanTitle = (title || '').replace(/\(.*?\)/g, '').replace(/\[.*?\]/g, '').split('|')[0].trim();
        const cleanArtist = (artist || '').replace(/\(.*?\)/g, '').split(/[,&/|]/)[0].trim();
        try {
            const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
            const orConditions = [];
            if (id && !id.startsWith('itunes-') && !id.startsWith('sp-') && !id.startsWith('yt-')) {
                orConditions.push({ id });
            }
            if (youtubeId) {
                orConditions.push({ youtubeId });
            }
            if (cleanTitle) {
                orConditions.push({
                    title: { equals: cleanTitle, mode: 'insensitive' },
                    ...(cleanArtist ? {
                        OR: [
                            { artist: { name: { contains: cleanArtist, mode: 'insensitive' } } },
                            { featuredArtists: { contains: cleanArtist, mode: 'insensitive' } }
                        ]
                    } : {})
                });
            }
            if (orConditions.length === 0) {
                return reply.send({ available: false });
            }
            const track = await prisma.track.findFirst({
                where: {
                    deletedAt: null,
                    OR: orConditions,
                    audioUrl: { not: '' }
                },
                include: { artist: true, album: true }
            });
            if (track && track.audioUrl) {
                const isPreview = track.audioUrl.includes('audio-ssl') || track.audioUrl.includes('mzstatic') || track.audioUrl.includes('itunes.apple.com');
                if (!isPreview && track.audioUrl.length > 5) {
                    return reply.send({ available: true, track });
                }
            }
            return reply.send({ available: false });
        }
        catch (err) {
            return reply.send({ available: false, error: err.message });
        }
    };
}
exports.TrackController = TrackController;
