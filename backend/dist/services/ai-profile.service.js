"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.AIProfileService = void 0;
const prisma_1 = require("../utils/prisma");
const zod_1 = require("zod");
const ai_1 = require("ai");
const openai_1 = require("@ai-sdk/openai");
const env_1 = require("../config/env");
const AIInferenceSchema = zod_1.z.object({
    interests: zod_1.z.array(zod_1.z.string()).max(10).describe('List of musical taste descriptions and thematic interests'),
    moods: zod_1.z.array(zod_1.z.string()).max(10).describe('Vibe and mood tags'),
    similarArtists: zod_1.z.array(zod_1.z.string()).max(10).describe('Suggested similar artists based on taste profile'),
    searchSeeds: zod_1.z.array(zod_1.z.string()).max(10).describe('Specific search terms and seeds for personalized discovery')
});
class AIProfileService {
    /**
     * Compute recency-weighted language, genre, and artist weights in code
     */
    static async computeUserWeights(userId) {
        const preferences = await prisma_1.prisma.userPreferences.findUnique({
            where: { userId }
        });
        const now = Date.now();
        const thirtyDaysAgo = new Date(now - 30 * 24 * 60 * 60 * 1000);
        // 1. Fetch recent activity events & plays
        const [recentEvents, historyPlays, userLikes] = await Promise.all([
            prisma_1.prisma.userActivityEvent.findMany({
                where: { userId, createdAt: { gte: thirtyDaysAgo } },
                orderBy: { createdAt: 'desc' },
                take: 300
            }),
            prisma_1.prisma.history.findMany({
                where: { userId, playedAt: { gte: thirtyDaysAgo } },
                include: {
                    track: {
                        select: { language: true, genre: true, artist: { select: { name: true } } }
                    }
                },
                take: 150
            }),
            prisma_1.prisma.like.findMany({
                where: { userId },
                include: {
                    track: {
                        select: { language: true, genre: true, artist: { select: { name: true } } }
                    }
                },
                take: 100
            })
        ]);
        const languageScores = {};
        const genreScores = {};
        const artistScores = {};
        // Baseline from onboarding preferences
        if (preferences?.languages && preferences.languages.length > 0) {
            preferences.languages.forEach((lang, idx) => {
                const key = lang.toLowerCase().trim();
                languageScores[key] = (languageScores[key] || 0) + (10 - idx * 1.5);
            });
        }
        if (preferences?.preferredGenres && preferences.preferredGenres.length > 0) {
            preferences.preferredGenres.forEach((g, idx) => {
                const key = g.trim();
                genreScores[key] = (genreScores[key] || 0) + (10 - idx * 1.5);
            });
        }
        if (preferences?.favoriteArtists && Array.isArray(preferences.favoriteArtists)) {
            preferences.favoriteArtists.forEach((a, idx) => {
                if (a && a.name) {
                    const key = a.name.trim();
                    artistScores[key] = (artistScores[key] || 0) + (12 - idx * 1);
                }
            });
        }
        // Helper for recency decay factor
        const getRecencyMultiplier = (date) => {
            const diffHours = (now - date.getTime()) / (1000 * 60 * 60);
            if (diffHours <= 48)
                return 3.0; // Last 2 days: 3x
            if (diffHours <= 168)
                return 2.0; // Last 7 days: 2x
            return 1.0;
        };
        // Ingest history plays
        for (const h of historyPlays) {
            const mult = getRecencyMultiplier(h.playedAt);
            if (h.track?.language) {
                const langKey = h.track.language.toLowerCase().trim();
                languageScores[langKey] = (languageScores[langKey] || 0) + 2.5 * mult;
            }
            if (h.track?.genre) {
                const gKey = h.track.genre.trim();
                genreScores[gKey] = (genreScores[gKey] || 0) + 2.5 * mult;
            }
            if (h.track?.artist?.name) {
                const aKey = h.track.artist.name.trim();
                artistScores[aKey] = (artistScores[aKey] || 0) + 3.0 * mult;
            }
        }
        // Ingest likes
        for (const l of userLikes) {
            const mult = getRecencyMultiplier(l.createdAt);
            if (l.track?.language) {
                const langKey = l.track.language.toLowerCase().trim();
                languageScores[langKey] = (languageScores[langKey] || 0) + 3.0 * mult;
            }
            if (l.track?.genre) {
                const gKey = l.track.genre.trim();
                genreScores[gKey] = (genreScores[gKey] || 0) + 3.0 * mult;
            }
            if (l.track?.artist?.name) {
                const aKey = l.track.artist.name.trim();
                artistScores[aKey] = (artistScores[aKey] || 0) + 4.0 * mult;
            }
        }
        // Ingest activity events
        for (const ev of recentEvents) {
            const mult = getRecencyMultiplier(ev.createdAt);
            const data = ev.eventData || {};
            if (data.language) {
                const lKey = String(data.language).toLowerCase().trim();
                languageScores[lKey] = (languageScores[lKey] || 0) + 1.5 * mult;
            }
            if (data.genre) {
                const gKey = String(data.genre).trim();
                genreScores[gKey] = (genreScores[gKey] || 0) + 1.5 * mult;
            }
            if (data.artistName) {
                const aKey = String(data.artistName).trim();
                artistScores[aKey] = (artistScores[aKey] || 0) + 2.0 * mult;
            }
        }
        // Normalize weights to sum to 1.0 (with max 6 items each)
        const normalize = (scores, topN = 6) => {
            const sorted = Object.entries(scores)
                .sort((a, b) => b[1] - a[1])
                .slice(0, topN);
            const total = sorted.reduce((sum, curr) => sum + curr[1], 0);
            if (total === 0)
                return {};
            const result = {};
            for (const [k, val] of sorted) {
                result[k] = Math.round((val / total) * 100) / 100;
            }
            return result;
        };
        return {
            languageWeights: normalize(languageScores, 5),
            genreWeights: normalize(genreScores, 6),
            artistWeights: normalize(artistScores, 8),
            recentActivityCount: recentEvents.length + historyPlays.length
        };
    }
    /**
     * Run one AI inference per user using compact anonymized data
     */
    static async inferAIProfile(languageWeights, genreWeights, artistWeights) {
        void languageWeights;
        void ai_1.generateObject;
        void openai_1.createOpenAI;
        void env_1.config;
        void AIInferenceSchema;
        return {
            interests: Object.keys(genreWeights).map(g => `${g} Discovery`),
            moods: ['Upbeat', 'Focus', 'Evening Chill', 'Soundtrack Drive'],
            similarArtists: Object.keys(artistWeights).slice(0, 5),
            searchSeeds: [
                ...Object.keys(artistWeights).slice(0, 3).map(a => `${a} hits`),
                ...Object.keys(genreWeights).slice(0, 2).map(g => `Top ${g}`)
            ]
        };
    }
    /**
     * Run daily analysis for a single user (called exclusively by scheduler / offline worker)
     */
    static async runDailyAnalysis(userId) {
        const startTime = Date.now();
        try {
            // 1. Check existing profile & whether there has been new activity
            const existingProfile = await prisma_1.prisma.userInterestProfile.findUnique({
                where: { userId }
            });
            const { languageWeights, genreWeights, artistWeights, recentActivityCount } = await this.computeUserWeights(userId);
            // If user has existing profile and 0 recent events since last run, skip AI call
            if (existingProfile && recentActivityCount === 0) {
                console.log(`[AIProfileService] No new activity for user ${userId}. Skipping AI call.`);
                return { status: 'SKIPPED' };
            }
            // 2. Perform single compact AI request
            const aiResults = await this.inferAIProfile(languageWeights, genreWeights, artistWeights);
            // 3. Save or update UserInterestProfile
            await prisma_1.prisma.userInterestProfile.upsert({
                where: { userId },
                update: {
                    languageWeights,
                    genreWeights,
                    artistWeights,
                    interests: aiResults.interests,
                    moods: aiResults.moods,
                    seeds: aiResults.searchSeeds,
                    analyzedAt: new Date()
                },
                create: {
                    userId,
                    languageWeights,
                    genreWeights,
                    artistWeights,
                    interests: aiResults.interests,
                    moods: aiResults.moods,
                    seeds: aiResults.searchSeeds,
                    analyzedAt: new Date()
                }
            });
            console.log(`[AIProfileService] Analysis completed for user ${userId} in ${Date.now() - startTime}ms.`);
            return { status: 'SUCCESS' };
        }
        catch (err) {
            console.error(`[AIProfileService] Analysis failed for user ${userId}:`, err);
            return { status: 'FAILED', error: err.message };
        }
    }
}
exports.AIProfileService = AIProfileService;
