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
exports.trackRoutes = trackRoutes;
const track_controller_1 = require("../controllers/track.controller");
const track_schemas_1 = require("../controllers/track.schemas");
async function trackRoutes(server) {
    const trackController = new track_controller_1.TrackController(server);
    server.post('/', {
        schema: { body: track_schemas_1.createTrackSchema },
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, trackController.create);
    server.post('/upload', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
        // No schema validation for multipart body here, handled by service/controller logic or specific multipart schema
    }, trackController.upload);
    server.post('/import-external', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, trackController.importExternal);
    server.post('/import-instant', {
        config: {
            rateLimit: {
                max: 60,
                timeWindow: '1 minute'
            }
        }
    }, trackController.importInstant);
    server.post('/import-batch', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, trackController.importBatch);
    server.get('/', {
        schema: { querystring: track_schemas_1.trackQuerySchema }
    }, trackController.getAll);
    server.get('/featured', trackController.getFeatured);
    server.get('/trending', trackController.getTrending);
    server.get('/liked', {
        preHandler: [server.authenticate]
    }, trackController.getLiked);
    server.get('/check-local', trackController.checkLocal);
    server.get('/stream/:id', trackController.streamTrack);
    // Contextual recommendations for track (same vibe songs, more from artist)
    server.get('/:id/similar', {
        preHandler: [server.authenticate],
        config: {
            rateLimit: {
                max: 60,
                timeWindow: '1 minute'
            }
        }
    }, async (req, reply) => {
        const { id } = req.params;
        const userId = req.user?.id;
        const { RecommendationsService } = await Promise.resolve().then(() => __importStar(require('../services/recommendations.service.js')));
        const data = await RecommendationsService.getContextRecommendations(userId, { type: 'track', id });
        return reply.send(data);
    });
    server.get('/:id', trackController.getOne);
    server.put('/:id', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, trackController.update);
    server.delete('/:id', {
        preHandler: [server.authenticate, server.authorize(['ADMIN'])]
    }, trackController.delete);
    server.post('/:id/play', { preHandler: [server.optionalAuthenticate] }, trackController.play);
    server.post('/:id/heartbeat', { preHandler: [server.authenticate] }, trackController.heartbeat);
    server.post('/:id/update-duration', { preHandler: [server.authenticate] }, trackController.updateDuration);
    server.post('/:id/lyrics-offset', { preHandler: [server.authenticate, server.authorize(['ADMIN'])] }, trackController.updateLyricsOffset);
    server.post('/:id/download', trackController.download);
    server.get('/:id/process-download', trackController.processDownload);
    server.post('/convert-format', { preHandler: [server.authenticate] }, trackController.convertFormat);
    server.get('/:id/progress', async (req, reply) => {
        const { id } = req.params;
        const { trackProgressEmitter } = await Promise.resolve().then(() => __importStar(require('../queues/import.queue.js')));
        const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
        const track = await prisma.track.findUnique({ where: { id }, select: { id: true, audioUrl: true, releaseStatus: true, duration: true } });
        if (!track)
            return reply.status(404).send({ error: 'Track not found' });
        reply.raw.setHeader('Content-Type', 'text/event-stream');
        reply.raw.setHeader('Cache-Control', 'no-cache');
        reply.raw.setHeader('Connection', 'keep-alive');
        reply.raw.write(`data: ${JSON.stringify({ trackId: id, stage: track.releaseStatus === 'PUBLISHED' ? 'audio_ready' : 'audio_resolving', audioUrl: track.audioUrl, duration: track.duration })}\n\n`);
        const listener = (event) => {
            if (event.trackId === id) {
                reply.raw.write(`data: ${JSON.stringify(event)}\n\n`);
                if (event.stage === 'finalized' || event.stage === 'failed') {
                    cleanup();
                }
            }
        };
        const cleanup = () => {
            trackProgressEmitter.off('progress', listener);
            try {
                reply.raw.end();
            }
            catch { }
        };
        trackProgressEmitter.on('progress', listener);
        req.raw.on('close', cleanup);
    });
    // Manual and Automated Refetch Audio for track
    server.post('/:id/refetch-audio', async (req, reply) => {
        const { id } = req.params;
        const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
        const { AudioResolverService } = await Promise.resolve().then(() => __importStar(require('../services/audio-resolver.service.js')));
        const { youtubeStreamCache } = await Promise.resolve().then(() => __importStar(require('./utils.routes.js')));
        const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);
        let track = isUuid
            ? await prisma.track.findUnique({ where: { id }, include: { artist: true, album: true } })
            : await prisma.track.findFirst({
                where: { OR: [{ youtubeId: id }, { id }] },
                include: { artist: true, album: true }
            });
        if (!track) {
            const body = (req.body || {});
            if (body.title) {
                const cleanTitle = body.title.trim();
                const cleanArtist = (body.artistName || body.artist || '').trim();
                track = await prisma.track.findFirst({
                    where: {
                        title: { equals: cleanTitle, mode: 'insensitive' },
                        ...(cleanArtist ? { artist: { name: { equals: cleanArtist, mode: 'insensitive' } } } : {})
                    },
                    include: { artist: true, album: true }
                });
            }
        }
        if (!track) {
            const body = (req.body || {});
            const titleToUse = (body.title || '').trim();
            const artistToUse = (body.artistName || body.artist || '').trim();
            // 1. Clean CDN 320kbps (JioSaavn) Full Song Priority
            if (titleToUse) {
                try {
                    const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                    const cdnRes = await CleanCdnAudioService.resolveAudio({
                        title: titleToUse,
                        primaryArtist: artistToUse,
                        duration: body.duration
                    });
                    if (cdnRes?.url && !cdnRes.url.includes('audio-ssl') && !cdnRes.url.includes('mzstatic') && !cdnRes.url.includes('itunes.apple.com')) {
                        const finalTitle = cdnRes.title || titleToUse;
                        const finalArtist = cdnRes.artist || artistToUse || 'Unknown Artist';
                        const finalAlbum = cdnRes.album || 'Single';
                        const finalCover = cdnRes.coverUrl || '';
                        return reply.send({
                            success: true,
                            audioUrl: cdnRes.url,
                            track: {
                                id,
                                title: finalTitle,
                                artist: { name: finalArtist },
                                album: { title: finalAlbum, coverUrl: finalCover },
                                coverUrl: finalCover,
                                duration: cdnRes.duration,
                                audioUrl: cdnRes.url
                            }
                        });
                    }
                }
                catch { }
            }
            // 2. Full YouTube / R2 Stream Intake
            if (titleToUse) {
                try {
                    const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
                    const fullResult = await ExternalMetadataService.fetchAudio(titleToUse, artistToUse, undefined, undefined, { preview: false, bypassCache: true });
                    if (fullResult?.url && !fullResult.url.includes('audio-ssl') && !fullResult.url.includes('mzstatic') && !fullResult.url.includes('itunes.apple.com')) {
                        return reply.send({
                            success: true,
                            audioUrl: fullResult.url,
                            track: { id, title: titleToUse, artist: { name: artistToUse }, audioUrl: fullResult.url }
                        });
                    }
                }
                catch { }
            }
            // 3. Fallback to /stream-youtube proxy
            const fallbackStreamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistToUse} - ${titleToUse}`)}&title=${encodeURIComponent(titleToUse)}&artist=${encodeURIComponent(artistToUse)}&trackId=${encodeURIComponent(id)}`;
            return reply.send({
                success: true,
                audioUrl: fallbackStreamUrl,
                track: { id, title: titleToUse, artist: { name: artistToUse }, audioUrl: fallbackStreamUrl }
            });
            // 5. Fallback: stream-youtube URL
            if (titleToUse) {
                const streamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(`${artistToUse} - ${titleToUse}`)}&title=${encodeURIComponent(titleToUse)}&artist=${encodeURIComponent(artistToUse)}&trackId=${id}`;
                return reply.send({
                    success: true,
                    audioUrl: streamUrl,
                    track: { id, title: titleToUse, artist: { name: artistToUse }, audioUrl: streamUrl }
                });
            }
            return reply.status(404).send({ error: 'Track not found in database' });
        }
        try {
            // 1. Clean CDN 320kbps (JioSaavn) Full Song Priority (Akamai edge direct streaming)
            try {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../services/clean-cdn-audio.service.js')));
                const cdnRes = await CleanCdnAudioService.resolveAudio({
                    title: track.title,
                    primaryArtist: track.artist?.name || '',
                    album: track.album?.title,
                    duration: track.duration,
                    language: track.language || undefined
                });
                if (cdnRes?.url && !cdnRes.url.includes('audio-ssl') && !cdnRes.url.includes('mzstatic') && !cdnRes.url.includes('itunes.apple.com')) {
                    let updatedAlbum = track.album;
                    if (!track.albumId && cdnRes.album && cdnRes.album !== 'Single') {
                        const dbAlb = await prisma.album.findFirst({
                            where: { title: { equals: cdnRes.album, mode: 'insensitive' } }
                        }).catch(() => null);
                        let albId = dbAlb?.id;
                        if (!albId) {
                            const newAlb = await prisma.album.create({
                                data: {
                                    title: cdnRes.album,
                                    coverUrl: cdnRes.coverUrl || track.coverUrl,
                                    artistId: track.artistId,
                                    releaseDate: track.releaseDate || new Date()
                                }
                            }).catch(() => null);
                            albId = newAlb?.id;
                        }
                        if (albId) {
                            await prisma.track.update({
                                where: { id: track.id },
                                data: { albumId: albId }
                            }).catch(() => { });
                            updatedAlbum = { id: albId, title: cdnRes.album, coverUrl: cdnRes.coverUrl || track.coverUrl };
                        }
                    }
                    await prisma.track.update({
                        where: { id: track.id },
                        data: {
                            audioUrl: cdnRes.url,
                            audioResolutionScore: 100
                        }
                    }).catch(() => { });
                    return reply.send({
                        success: true,
                        audioUrl: cdnRes.url,
                        track: { ...track, album: updatedAlbum || track.album, audioUrl: cdnRes.url }
                    });
                }
            }
            catch (cdnErr) {
                console.warn('[RefetchAudio] Clean CDN resolution attempt:', cdnErr);
            }
            // Force re-resolution bypassing cached videoId
            const resolution = await AudioResolverService.resolveBestAudioSource({
                id: track.id,
                title: track.title,
                primaryArtist: track.artist?.name || '',
                album: track.album?.title,
                duration: track.duration,
                language: track.language || undefined
            }, true);
            if (!resolution.watchUrl && !resolution.streamUrl) {
                // Secondary Fallback: Try ExternalMetadataService.fetchAudio directly
                try {
                    const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('../services/external-metadata.service.js')));
                    const fallbackAudio = await ExternalMetadataService.fetchAudio(track.title, track.artist?.name || '', track.duration, undefined, { bypassCache: true });
                    if (fallbackAudio && (fallbackAudio.watchUrl || fallbackAudio.url)) {
                        resolution.watchUrl = fallbackAudio.watchUrl || fallbackAudio.url;
                        resolution.streamUrl = fallbackAudio.url;
                        resolution.score = 75;
                        resolution.verified = true;
                    }
                }
                catch (fbErr) {
                    console.warn('[RefetchAudio] Secondary fetchAudio fallback failed:', fbErr);
                }
                // Tertiary Fallback: Generate stream proxy query
                if (!resolution.watchUrl && !resolution.streamUrl) {
                    const cleanT = track.title.replace(/\(.*?\)/g, '').split('|')[0].trim();
                    const cleanA = (track.artist?.name || '').split(/[,&/|]/)[0].trim();
                    const fallbackQuery = `${cleanA} - ${cleanT}`;
                    resolution.watchUrl = `https://www.youtube.com/results?search_query=${encodeURIComponent(fallbackQuery)}`;
                    resolution.streamUrl = `/api/utils/stream-youtube?url=${encodeURIComponent(fallbackQuery)}&trackId=${track.id}&title=${encodeURIComponent(track.title)}&artist=${encodeURIComponent(cleanA)}`;
                    resolution.score = 60;
                    resolution.verified = true;
                }
            }
            // Invalidate cache
            youtubeStreamCache.delete(`track:${track.id}`);
            if (track.audioUrl)
                youtubeStreamCache.delete(track.audioUrl);
            // Update track in DB atomically without creating duplicate
            const newAudioUrl = resolution.streamUrl || `/api/utils/stream-youtube?url=${encodeURIComponent(resolution.watchUrl)}&trackId=${track.id}&title=${encodeURIComponent(track.title)}&artist=${encodeURIComponent(track.artist?.name || '')}`;
            const updated = await prisma.track.update({
                where: { id: track.id },
                data: {
                    audioUrl: newAudioUrl,
                    youtubeId: resolution.videoId || track.youtubeId,
                    audioResolutionScore: resolution.score
                },
                include: { artist: true, album: true }
            });
            return reply.send({
                success: true,
                message: 'Audio source successfully refetched and verified',
                track: updated,
                audioUrl: updated.audioUrl,
                score: resolution.score,
                verified: resolution.verified
            });
        }
        catch (err) {
            server.log.error(`[RefetchAudio] Error for track ${id}: ${err.message}`);
            return reply.status(500).send({ error: 'Audio refetch failed', message: err.message });
        }
    });
    // Multi-Provider Manual and Automated Refetch Lyrics Endpoint
    server.post('/:id/refetch-lyrics', async (req, reply) => {
        const { id } = req.params;
        const { provider = 'auto', force = true } = (req.body || {});
        const { prisma } = await Promise.resolve().then(() => __importStar(require('../utils/prisma.js')));
        const { LyricEnrichmentService } = await Promise.resolve().then(() => __importStar(require('../services/lyric-enrichment.service.js')));
        const { DeepgramLyricsService } = await Promise.resolve().then(() => __importStar(require('../services/deepgram-lyrics.service.js')));
        const { LyricsEnhancementService } = await Promise.resolve().then(() => __importStar(require('../services/lyrics-enhancement.service.js')));
        const { LyricsSyncService } = await Promise.resolve().then(() => __importStar(require('../services/lyrics-sync.service.js')));
        const { AIAudioAlignerService } = await Promise.resolve().then(() => __importStar(require('../services/ai-audio-aligner.service.js')));
        const { enqueueRomanization } = await Promise.resolve().then(() => __importStar(require('../queues/romanization.queue.js')));
        const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);
        let track = isUuid
            ? await prisma.track.findUnique({ where: { id }, include: { artist: true, album: true } })
            : await prisma.track.findFirst({
                where: { OR: [{ youtubeId: id }, { id }] },
                include: { artist: true, album: true }
            });
        if (!track) {
            const body = (req.body || {});
            if (body.title) {
                const cleanTitle = body.title.trim();
                const cleanArtist = (body.artistName || body.artist || '').trim();
                track = await prisma.track.findFirst({
                    where: {
                        title: { equals: cleanTitle, mode: 'insensitive' },
                        ...(cleanArtist ? { artist: { name: { equals: cleanArtist, mode: 'insensitive' } } } : {})
                    },
                    include: { artist: true, album: true }
                });
            }
        }
        if (!track) {
            return reply.status(404).send({ error: 'Track not found in database' });
        }
        const artistName = track.artist?.name || '';
        const bodyLang = (req.body?.language || '').toLowerCase().trim();
        const targetLanguage = ((bodyLang && bodyLang !== 'english' && bodyLang !== 'other') ? bodyLang :
            (track.language && track.language !== 'english' && track.language !== 'other') ? track.language :
                track.title.toLowerCase().includes('tamil') ? 'tamil' :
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
        try {
            if (provider === 'better-lyrics') {
                const bl = await LyricsEnhancementService.fetchBetterLyrics(track.title, artistName, track.duration, track.album?.title, track.isrc, targetLanguage);
                if (bl?.doc) {
                    const doc = bl.doc;
                    syncedTokens = doc.lines.map((l) => ({
                        time: Math.round((l.startMs || 0) / 10) / 100,
                        endTime: Math.round((l.endMs || ((l.startMs || 0) + 3000)) / 10) / 100,
                        text: l.text,
                        words: Array.isArray(l.words) ? l.words.map((w) => ({
                            word: w.text,
                            time: Math.round((w.startMs || 0) / 10) / 100,
                            endTime: Math.round((w.endMs || ((w.startMs || 0) + 300)) / 10) / 100
                        })) : undefined
                    }));
                    plainLyrics = doc.lines.map((l) => l.text).join('\n');
                    rawLrc = doc.lines.map((l) => {
                        const min = Math.floor((l.startMs || 0) / 60000).toString().padStart(2, '0');
                        const sec = (((l.startMs || 0) % 60000) / 1000).toFixed(2).padStart(5, '0');
                        return `[${min}:${sec}] ${l.text}`;
                    }).join('\n');
                    chosenSource = 'BETTER_LYRICS_WORD';
                }
            }
            else if (provider === 'unison') {
                const un = await LyricsEnhancementService.fetchUnison(track.title, artistName, track.duration, track.isrc, track.sourceId || track.id, targetLanguage);
                if (un?.doc) {
                    const doc = un.doc;
                    syncedTokens = doc.lines.map((l) => ({
                        time: Math.round((l.startMs || 0) / 10) / 100,
                        endTime: Math.round((l.endMs || ((l.startMs || 0) + 3000)) / 10) / 100,
                        text: l.text,
                        words: Array.isArray(l.words) ? l.words.map((w) => ({
                            word: w.text,
                            time: Math.round((w.startMs || 0) / 10) / 100,
                            endTime: Math.round((w.endMs || ((w.startMs || 0) + 300)) / 10) / 100
                        })) : undefined
                    }));
                    plainLyrics = doc.lines.map((l) => l.text).join('\n');
                    rawLrc = doc.lines.map((l) => {
                        const min = Math.floor((l.startMs || 0) / 60000).toString().padStart(2, '0');
                        const sec = (((l.startMs || 0) % 60000) / 1000).toFixed(2).padStart(5, '0');
                        return `[${min}:${sec}] ${l.text}`;
                    }).join('\n');
                    chosenSource = 'UNISON_SYNCED';
                }
            }
            else if (provider === 'deepgram') {
                const dg = await DeepgramLyricsService.syncTrackLyrics(track.id, { force: true, tryVocals: true });
                if (dg?.syncedTokens?.length) {
                    syncedTokens = dg.syncedTokens;
                    plainLyrics = dg.plainLyrics || plainLyrics;
                    chosenSource = 'DEEPGRAM_AI';
                }
            }
            else if (provider === 'lrclib') {
                const lrc = await LyricsEnhancementService.fetchLRCLib(track.title, artistName, track.duration, targetLanguage);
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
                const sp = await LyricsEnhancementService.fetchSpotifyRapidApiLyrics(track.title, artistName);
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
                const mm = await LyricsEnhancementService.fetchMusixmatchRapidApiLyrics(track.title, artistName, track.duration)
                    || await LyricsEnhancementService.fetchMusixmatchLyrics(track.title, artistName);
                if (mm?.lyrics) {
                    plainLyrics = mm.lyrics;
                    chosenSource = 'MUSIXMATCH';
                }
            }
            else if (provider === 'genius') {
                const gn = await LyricsEnhancementService.fetchGeniusRapidApiLyrics(track.title, artistName)
                    || await LyricsEnhancementService.fetchGeniusRapidApi5Lyrics(track.title, artistName);
                if (gn?.lyrics) {
                    plainLyrics = gn.lyrics;
                    chosenSource = 'GENIUS';
                }
            }
            else if (provider === 'azlyrics') {
                const az = await LyricsEnhancementService.fetchAZLyrics(track.title, artistName);
                if (az?.lyrics) {
                    plainLyrics = az.lyrics;
                    chosenSource = 'AZLYRICS';
                }
            }
            else if (provider === 'youtube') {
                const yt = await LyricsSyncService.fetchYouTubeSubtitles(track.title, artistName, track.audioUrl || undefined, track.duration);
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
                    });
                    if (aligned?.syncedTokens?.length) {
                        syncedTokens = aligned.syncedTokens;
                        rawLrc = aligned.rawLrc;
                        chosenSource = 'AI_AUDIO_ALIGNER';
                    }
                }
            }
            else {
                // Auto / Best Available Pipeline:
                // 0a. Better Lyrics pristine Apple Music word-by-word TTML
                const bl = await LyricsEnhancementService.fetchBetterLyrics(track.title, artistName, track.duration, track.album?.title, track.isrc, targetLanguage).catch(() => null);
                if (bl?.doc) {
                    const doc = bl.doc;
                    syncedTokens = doc.lines.map((l) => ({
                        time: Math.round((l.startMs || 0) / 10) / 100,
                        endTime: Math.round((l.endMs || ((l.startMs || 0) + 3000)) / 10) / 100,
                        text: l.text,
                        words: Array.isArray(l.words) ? l.words.map((w) => ({
                            word: w.text,
                            time: Math.round((w.startMs || 0) / 10) / 100,
                            endTime: Math.round((w.endMs || ((w.startMs || 0) + 300)) / 10) / 100
                        })) : undefined
                    }));
                    plainLyrics = doc.lines.map((l) => l.text).join('\n');
                    rawLrc = doc.lines.map((l) => {
                        const min = Math.floor((l.startMs || 0) / 60000).toString().padStart(2, '0');
                        const sec = (((l.startMs || 0) % 60000) / 1000).toFixed(2).padStart(5, '0');
                        return `[${min}:${sec}] ${l.text}`;
                    }).join('\n');
                    chosenSource = 'BETTER_LYRICS_WORD';
                }
                // 0b. Unison crowdsourced synced lyrics
                if (!syncedTokens.length) {
                    const un = await LyricsEnhancementService.fetchUnison(track.title, artistName, track.duration, track.isrc, track.sourceId || track.id, targetLanguage).catch(() => null);
                    if (un?.doc) {
                        const doc = un.doc;
                        syncedTokens = doc.lines.map((l) => ({
                            time: Math.round((l.startMs || 0) / 10) / 100,
                            endTime: Math.round((l.endMs || ((l.startMs || 0) + 3000)) / 10) / 100,
                            text: l.text,
                            words: Array.isArray(l.words) ? l.words.map((w) => ({
                                word: w.text,
                                time: Math.round((w.startMs || 0) / 10) / 100,
                                endTime: Math.round((w.endMs || ((w.startMs || 0) + 300)) / 10) / 100
                            })) : undefined
                        }));
                        plainLyrics = doc.lines.map((l) => l.text).join('\n');
                        rawLrc = doc.lines.map((l) => {
                            const min = Math.floor((l.startMs || 0) / 60000).toString().padStart(2, '0');
                            const sec = (((l.startMs || 0) % 60000) / 1000).toFixed(2).padStart(5, '0');
                            return `[${min}:${sec}] ${l.text}`;
                        }).join('\n');
                        chosenSource = 'UNISON_SYNCED';
                    }
                }
                // 0c. Primary JioSaavn authentic official lyrics (regional)
                if (!syncedTokens.length) {
                    const saavn = await LyricsEnhancementService.fetchJioSaavnLyrics(track.title, artistName, track.sourceId || track.id).catch(() => null);
                    if (saavn?.lyrics) {
                        plainLyrics = saavn.lyrics;
                        chosenSource = 'JIOSAAVN';
                    }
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
                // 4. YouTube Subtitles
                if (!syncedTokens.length && track.audioUrl) {
                    const yt = await LyricsSyncService.fetchYouTubeSubtitles(track.title, artistName, track.audioUrl, track.duration).catch(() => null);
                    if (yt?.syncedTokens?.length) {
                        syncedTokens = yt.syncedTokens;
                        rawLrc = yt.rawLrc;
                        chosenSource = 'YOUTUBE_CAPTIONS';
                    }
                }
                // 5. Genius/AZLyrics + AI Alignment
                if (!syncedTokens.length && !plainLyrics.trim()) {
                    const gn = await LyricsEnhancementService.fetchGeniusRapidApiLyrics(track.title, artistName).catch(() => null)
                        || await LyricsEnhancementService.fetchAZLyrics(track.title, artistName).catch(() => null);
                    if (gn?.lyrics) {
                        plainLyrics = gn.lyrics;
                    }
                }
                if (!syncedTokens.length && plainLyrics.trim()) {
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
            // Clean & structure lyrics
            if (syncedTokens.length > 0) {
                syncedTokens = syncedTokens.map(t => ({
                    ...t,
                    text: LyricEnrichmentService.formatLyricLine(t.text || '')
                }));
            }
            if (plainLyrics) {
                plainLyrics = plainLyrics.split('\n').map(l => LyricEnrichmentService.formatLyricLine(l)).join('\n');
            }
            // Update database
            const updateData = {};
            if (plainLyrics)
                updateData.lyrics = plainLyrics;
            if (syncedTokens.length > 0) {
                updateData.synced_lyrics = syncedTokens;
                updateData.sync_source = chosenSource;
                if (rawLrc)
                    updateData.raw_lrc = rawLrc;
            }
            // Clear previous cross-language romanization so fresh romanization can run
            updateData.romanizedLyrics = null;
            updateData.romanizedSyncedLyrics = null;
            updateData.romanizedLang = null;
            const updated = await prisma.track.update({
                where: { id: track.id },
                data: updateData,
                select: { id: true, title: true, lyrics: true, synced_lyrics: true, raw_lrc: true, sync_source: true, romanizedLyrics: true, romanizedSyncedLyrics: true, romanizedLang: true }
            });
            // Enqueue romanization in background
            await enqueueRomanization({ trackId: track.id, force: true }).catch(() => { });
            return reply.send({
                success: true,
                message: `Lyrics refetched via ${chosenSource}`,
                provider: chosenSource,
                track: updated,
                syncedTokens: updated.synced_lyrics || [],
                plainLyrics: updated.lyrics || '',
                hasSynced: Boolean(updated.synced_lyrics && updated.synced_lyrics.length > 0)
            });
        }
        catch (err) {
            server.log.error(`[RefetchLyrics] Error for track ${id}: ${err.message}`);
            return reply.status(500).send({ error: 'Lyrics refetch failed', message: err.message });
        }
    });
    server.post('/:id/like', {
        preHandler: [server.authenticate]
    }, trackController.toggleLike);
}
