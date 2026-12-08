"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.AffinityDecayService = exports.DEFAULT_AFFINITY_CONFIG = void 0;
const prisma_js_1 = require("../utils/prisma.js");
exports.DEFAULT_AFFINITY_CONFIG = {
    halfLifeDays: 30,
    halfLifeMs: 30 * 24 * 60 * 60 * 1000,
    decayLambda: Math.LN2 / (30 * 24 * 60 * 60 * 1000),
    scoreCompleted: 1.0,
    scoreReplay: 2.0,
    scoreLike: 3.0,
    scorePlaylistAdd: 3.0,
    scoreSkipShort: -1.0,
    scoreRepeatedSkipArtist: -2.5,
};
class AffinityDecayService {
    static config = { ...exports.DEFAULT_AFFINITY_CONFIG };
    static setConfig(custom) {
        this.config = { ...this.config, ...custom };
        if (custom.halfLifeDays && !custom.decayLambda) {
            this.config.halfLifeMs = custom.halfLifeDays * 24 * 60 * 60 * 1000;
            this.config.decayLambda = Math.LN2 / this.config.halfLifeMs;
        }
    }
    static getConfig() {
        return this.config;
    }
    /**
     * Apply exponential decay to a score given elapsed time in milliseconds
     */
    static calculateDecayedScore(currentScore, lastUpdatedAt, now = new Date()) {
        const elapsedMs = Math.max(0, now.getTime() - lastUpdatedAt.getTime());
        if (elapsedMs === 0)
            return currentScore;
        const decayed = currentScore * Math.exp(-this.config.decayLambda * elapsedMs);
        // Round to 4 decimal places
        return Math.round(decayed * 10000) / 10000;
    }
    /**
     * Upsert an affinity score with exponential decay
     */
    static async recordAffinityDelta(userId, kind, key, deltaScore, now = new Date()) {
        if (!userId || !kind || !key)
            return 0;
        const cleanKey = key.trim();
        if (!cleanKey)
            return 0;
        try {
            const existing = await prisma_js_1.prisma.userAffinity.findUnique({
                where: {
                    userId_kind_key: {
                        userId,
                        kind,
                        key: cleanKey,
                    },
                },
            });
            let newScore = deltaScore;
            if (existing) {
                const decayed = this.calculateDecayedScore(existing.score, existing.updatedAt, now);
                newScore = Math.max(0, decayed + deltaScore);
            }
            else {
                newScore = Math.max(0, deltaScore);
            }
            newScore = Math.round(newScore * 10000) / 10000;
            await prisma_js_1.prisma.userAffinity.upsert({
                where: {
                    userId_kind_key: {
                        userId,
                        kind,
                        key: cleanKey,
                    },
                },
                create: {
                    userId,
                    kind,
                    key: cleanKey,
                    score: newScore,
                    updatedAt: now,
                },
                update: {
                    score: newScore,
                    updatedAt: now,
                },
            });
            return newScore;
        }
        catch (error) {
            console.error('[AffinityDecayService] Error updating affinity for user:', userId, kind, key, error);
            return 0;
        }
    }
    /**
     * Batch apply affinity deltas from a listen event
     */
    static async applyListenEventAffinities(params) {
        const { userId, artistIds, albumId, language, completed, skipped, msPlayed = 0, durationMs = 0 } = params;
        if (!userId)
            return;
        // Check if user has personalization enabled
        const userPrefs = await prisma_js_1.prisma.userPreferences.findUnique({
            where: { userId },
            select: { personalizationEnabled: true },
        });
        if (userPrefs && userPrefs.personalizationEnabled === false) {
            return; // Respect privacy: turn off personalization
        }
        const now = new Date();
        let delta = 0;
        if (completed) {
            delta = this.config.scoreCompleted;
        }
        else if (skipped && msPlayed < 30000) {
            delta = this.config.scoreSkipShort;
        }
        else if (msPlayed >= 30000) {
            // Partial play over 30 seconds
            delta = 0.5;
        }
        if (delta === 0)
            return;
        const updates = [];
        // Artists
        if (Array.isArray(artistIds) && artistIds.length > 0) {
            for (const artistId of artistIds) {
                if (artistId) {
                    updates.push(this.recordAffinityDelta(userId, 'artist', artistId, delta, now));
                }
            }
        }
        // Language
        if (language) {
            const cleanLang = language.toLowerCase().trim();
            updates.push(this.recordAffinityDelta(userId, 'language', cleanLang, Math.max(0.1, delta), now));
        }
        // Album
        if (albumId) {
            updates.push(this.recordAffinityDelta(userId, 'album', albumId, delta, now));
        }
        await Promise.allSettled(updates);
    }
    /**
     * Get top affinities for a user decayed to the current moment
     */
    static async getTopAffinities(userId, kind, limit = 20) {
        const rows = await prisma_js_1.prisma.userAffinity.findMany({
            where: { userId, kind },
            orderBy: { score: 'desc' },
            take: limit * 2,
        });
        const now = new Date();
        const decayed = rows
            .map((r) => ({
            key: r.key,
            score: this.calculateDecayedScore(r.score, r.updatedAt, now),
        }))
            .filter((r) => r.score > 0.05)
            .sort((a, b) => b.score - a.score)
            .slice(0, limit);
        return decayed;
    }
    /**
     * Clear all affinities for a user (Privacy: "Clear listening history" or account deletion)
     */
    static async clearAffinities(userId) {
        const result = await prisma_js_1.prisma.userAffinity.deleteMany({
            where: { userId },
        });
        return { count: result.count };
    }
}
exports.AffinityDecayService = AffinityDecayService;
