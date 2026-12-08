"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.FollowService = void 0;
const prisma_1 = require("../utils/prisma");
const affinity_decay_service_1 = require("./affinity-decay.service");
class FollowService {
    /**
     * Follow an artist and record a +3.0 affinity signal
     */
    static async followArtist(userId, artistProviderId, artistName, artistImage) {
        const follow = await prisma_1.prisma.artistFollow.upsert({
            where: {
                userId_artistProviderId: {
                    userId,
                    artistProviderId,
                },
            },
            update: {
                artistName,
                artistImage: artistImage || undefined,
            },
            create: {
                userId,
                artistProviderId,
                artistName,
                artistImage,
            },
        });
        // Incur strong affinity weight for this artist (+3.0)
        try {
            await affinity_decay_service_1.AffinityDecayService.recordAffinityDelta(userId, 'artist', artistName.toLowerCase().trim(), 3.0);
        }
        catch (err) {
            console.warn(`[FollowService] Affinity update skipped: ${err.message}`);
        }
        return { following: true, follow };
    }
    /**
     * Unfollow an artist
     */
    static async unfollowArtist(userId, artistProviderId) {
        try {
            await prisma_1.prisma.artistFollow.deleteMany({
                where: {
                    userId,
                    artistProviderId,
                },
            });
            return { following: false };
        }
        catch (err) {
            return { following: false };
        }
    }
    /**
     * Get paginated list of followed artists
     */
    static async getFollowedArtists(userId, page = 1, limit = 20) {
        const skip = (page - 1) * limit;
        const [artists, total] = await Promise.all([
            prisma_1.prisma.artistFollow.findMany({
                where: { userId },
                orderBy: { createdAt: 'desc' },
                skip,
                take: limit,
            }),
            prisma_1.prisma.artistFollow.count({
                where: { userId },
            }),
        ]);
        return {
            artists,
            total,
            page,
            totalPages: Math.max(1, Math.ceil(total / limit)),
        };
    }
    /**
     * Bulk check following status
     */
    static async isFollowingBatch(userId, artistProviderIds) {
        if (!artistProviderIds || artistProviderIds.length === 0)
            return {};
        const follows = await prisma_1.prisma.artistFollow.findMany({
            where: {
                userId,
                artistProviderId: { in: artistProviderIds },
            },
            select: { artistProviderId: true },
        });
        const set = new Set(follows.map((f) => f.artistProviderId));
        const result = {};
        for (const id of artistProviderIds) {
            result[id] = set.has(id);
        }
        return result;
    }
    /**
     * Get chronological releases timeline from followed artists
     */
    static async getNewReleasesTimeline(userId, limit = 30) {
        const followed = await prisma_1.prisma.artistFollow.findMany({
            where: { userId },
            select: { artistProviderId: true, artistName: true },
        });
        if (followed.length === 0)
            return [];
        const artistIds = followed.map((f) => f.artistProviderId);
        const artistNameMap = new Map(followed.map((f) => [f.artistProviderId, f.artistName]));
        const releases = await prisma_1.prisma.artistRelease.findMany({
            where: {
                artistProviderId: { in: artistIds },
            },
            orderBy: { firstSeenAt: 'desc' },
            take: limit,
        });
        return releases.map((r) => ({
            ...r,
            artistName: artistNameMap.get(r.artistProviderId) || 'Artist',
        }));
    }
}
exports.FollowService = FollowService;
