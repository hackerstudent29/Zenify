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
exports.TrendingService = void 0;
const prisma_1 = require("../utils/prisma");
const cache_1 = require("../utils/cache");
const innertube_artwork_1 = require("../utils/innertube-artwork");
class TrendingService {
    /**
     * Calculates dynamic trending score for all published tracks using weighted signals & time decay.
     * Signals:
     * - 48-hour stream velocity (Weight: 3.5)
     * - 48-hour unique listeners (Weight: 4.0)
     * - 7-day likes (Weight: 2.5)
     * - Completion rate average (Weight: 2.0)
     * - Skip penalty (Weight: -1.5)
     * - Recency time decay (Half-life decay over 7 days)
     */
    static async updateTrendingScores() {
        const now = new Date();
        const fortyEightHoursAgo = new Date(now.getTime() - 48 * 60 * 60 * 1000);
        const sevenDaysAgo = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000);
        try {
            // 1. Fetch 48-hour play counts and unique listener counts per track from History
            const recentPlays = await prisma_1.prisma.history.groupBy({
                by: ['trackId'],
                where: { playedAt: { gte: fortyEightHoursAgo } },
                _count: { trackId: true },
            });
            const playMap = new Map(recentPlays.map(r => [r.trackId, r._count.trackId]));
            // Unique listeners in 48h
            const recentHistory = await prisma_1.prisma.history.findMany({
                where: { playedAt: { gte: fortyEightHoursAgo } },
                select: { trackId: true, userId: true }
            });
            const listenerMap = new Map();
            recentHistory.forEach(h => {
                if (!listenerMap.has(h.trackId))
                    listenerMap.set(h.trackId, new Set());
                listenerMap.get(h.trackId).add(h.userId);
            });
            // 2. Fetch 7-day like counts
            const recentLikes = await prisma_1.prisma.like.groupBy({
                by: ['trackId'],
                where: { createdAt: { gte: sevenDaysAgo } },
                _count: { trackId: true }
            });
            const likeMap = new Map(recentLikes.map(l => [l.trackId, l._count.trackId]));
            // 3. Fetch completion & skip stats from UserTrackStat
            const trackStats = await prisma_1.prisma.userTrackStat.groupBy({
                by: ['trackId'],
                _avg: { completionRateAvg: true },
                _sum: { skipCount: true }
            });
            const completionMap = new Map(trackStats.map(s => [s.trackId, s._avg.completionRateAvg || 0]));
            const skipMap = new Map(trackStats.map(s => [s.trackId, s._sum.skipCount || 0]));
            // 4. Fetch all published tracks
            const tracks = await prisma_1.prisma.track.findMany({
                where: {
                    deletedAt: null,
                    isUnlisted: false,
                    OR: [
                        { releaseStatus: 'PUBLISHED' },
                        { releaseStatus: 'SCHEDULED', scheduledAt: { lte: now } }
                    ]
                },
                select: { id: true, createdAt: true, engagement_score: true, streams: true, trendingScore: true }
            });
            const updates = [];
            for (const track of tracks) {
                const plays48h = playMap.get(track.id) || 0;
                const uniqueListeners48h = listenerMap.get(track.id)?.size || 0;
                const likes7d = likeMap.get(track.id) || 0;
                const completionAvg = completionMap.get(track.id) || 0; // 0 to 1
                const skips = skipMap.get(track.id) || 0;
                // Time decay multiplier: 1.0 for new releases, decaying as age increases
                const ageInDays = (now.getTime() - new Date(track.createdAt).getTime()) / (1000 * 60 * 60 * 24);
                const timeDecay = 1 / (1 + Math.pow(ageInDays / 7, 1.2));
                // Raw Weighted Trending Score
                const rawScore = (plays48h * 3.5) +
                    (uniqueListeners48h * 4.0) +
                    (likes7d * 2.5) +
                    (completionAvg * 20.0) -
                    (skips * 1.5) +
                    ((track.engagement_score || 0) * 0.1);
                const finalTrendingScore = Math.max(0, rawScore * timeDecay);
                // Only issue update if score moved significantly
                if (Math.abs((track.trendingScore || 0) - finalTrendingScore) > 0.05) {
                    updates.push(prisma_1.prisma.track.update({
                        where: { id: track.id },
                        data: { trendingScore: finalTrendingScore }
                    }));
                }
            }
            await Promise.all(updates);
            await (0, cache_1.setCacheVal)('trending_scores_updated_at', new Date().toISOString(), 300);
            return tracks.length;
        }
        catch (err) {
            console.error('[TrendingService] Failed to compute trending scores:', err);
            return 0;
        }
    }
    /**
     * Retrieves canonical trending tracks for homepage & section API
     */
    static async getTrendingTracks(limit = 20) {
        const cached = await (0, cache_1.getCacheVal)(`trending_tracks_${limit}`);
        if (cached && Array.isArray(cached))
            return cached;
        const tracks = await prisma_1.prisma.track.findMany({
            where: {
                deletedAt: null,
                isUnlisted: false,
                releaseStatus: 'PUBLISHED'
            },
            include: {
                artist: { select: { id: true, name: true, imageUrl: true } },
                album: { select: { id: true, title: true, coverUrl: true, palette: true } }
            },
            orderBy: [
                { trendingScore: 'desc' },
                { engagement_score: 'desc' },
                { streams: 'desc' }
            ],
            take: limit
        });
        const formatted = tracks.map(t => ({
            id: t.id,
            title: t.title,
            coverUrl: t.coverUrl,
            audioUrl: t.audioUrl,
            duration: t.duration,
            genre: t.genre,
            trendingScore: t.trendingScore,
            artist: {
                id: t.artist?.id || '',
                name: t.artist?.name || 'Unknown Artist',
                imageUrl: t.artist?.imageUrl
            },
            album: t.album ? {
                id: t.album.id,
                title: t.album.title,
                coverUrl: t.album.coverUrl,
                palette: t.album.palette
            } : undefined
        }));
        // If local tracks are fewer than 10, supplement with real trending music from YouTube Music
        if (formatted.length < 10) {
            try {
                const { ExternalMetadataService } = await Promise.resolve().then(() => __importStar(require('./external-metadata.service.js')));
                let ytTrending = await ExternalMetadataService.fetchYoutubeMusicExploreTrending();
                if (!ytTrending || ytTrending.length === 0) {
                    ytTrending = await ExternalMetadataService.searchYoutubeMusic('trending songs');
                }
                const existingTitles = new Set(formatted.map(t => t.title.toLowerCase().trim()));
                for (const yt of ytTrending) {
                    const cleanTitle = (yt.title || '').trim();
                    if (cleanTitle && !existingTitles.has(cleanTitle.toLowerCase())) {
                        existingTitles.add(cleanTitle.toLowerCase());
                        const vId = yt.videoId || yt.id?.replace(/^yt-/, '');
                        const thumb = (0, innertube_artwork_1.upgradeInnerTubeArtwork)(yt.coverUrl || yt.thumbnail, { videoId: vId, kind: 'song' });
                        const artistName = yt.artist?.name || yt.artist || 'Trending Artist';
                        formatted.push({
                            id: `yt-${vId}`,
                            title: cleanTitle,
                            coverUrl: thumb,
                            audioUrl: yt.audioUrl || `https://www.youtube.com/watch?v=${vId}`,
                            duration: yt.duration || 210,
                            genre: 'Trending',
                            trendingScore: 95,
                            artist: { id: '', name: typeof artistName === 'string' ? artistName : 'Trending Artist' },
                            album: { id: `yt-album-${vId}`, title: cleanTitle, coverUrl: thumb },
                            isVirtual: true,
                            isYoutube: true,
                            youtubeId: vId
                        });
                        if (formatted.length >= limit)
                            break;
                    }
                }
            }
            catch (err) {
                console.warn('[TrendingService] Fallback trending search warn:', err.message);
            }
        }
        await (0, cache_1.setCacheVal)(`trending_tracks_${limit}`, formatted, 120); // 2 minute cache
        return formatted;
    }
}
exports.TrendingService = TrendingService;
