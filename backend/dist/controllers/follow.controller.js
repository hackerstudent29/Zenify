"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.FollowController = void 0;
const follow_service_1 = require("../services/follow.service");
const web_push_service_1 = require("../services/web-push.service");
const prisma_1 = require("../utils/prisma");
const env_1 = require("../config/env");
class FollowController {
    /**
     * Follow an artist
     * POST /api/me/following/:artistId
     */
    static async followArtist(request, reply) {
        if (!env_1.config.FEATURE_FOLLOW && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Following artists is disabled.' });
        }
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { artistId } = request.params;
        const body = request.body || {};
        const artistName = String(body.name || body.artistName || 'Artist').trim();
        const artistImage = body.image || body.artistImage;
        const result = await follow_service_1.FollowService.followArtist(user.userId || user.id, artistId, artistName, artistImage);
        return reply.status(200).send(result);
    }
    /**
     * Unfollow an artist
     * DELETE /api/me/following/:artistId
     */
    static async unfollowArtist(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { artistId } = request.params;
        const result = await follow_service_1.FollowService.unfollowArtist(user.userId || user.id, artistId);
        return reply.status(200).send(result);
    }
    /**
     * Get list of followed artists
     * GET /api/me/following
     */
    static async getFollowedArtists(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const page = Math.max(1, parseInt(request.query.page || '1', 10));
        const limit = Math.max(1, Math.min(50, parseInt(request.query.limit || '20', 10)));
        const result = await follow_service_1.FollowService.getFollowedArtists(user.userId || user.id, page, limit);
        return reply.send(result);
    }
    /**
     * Bulk check following status
     * GET /api/me/following/status?artistIds=id1,id2
     */
    static async getFollowingStatus(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const rawIds = request.query.artistIds || '';
        const artistIds = rawIds.split(',').map((s) => s.trim()).filter(Boolean);
        const result = await follow_service_1.FollowService.isFollowingBatch(user.userId || user.id, artistIds);
        return reply.send({ status: result });
    }
    /**
     * Releases timeline for followed artists
     * GET /api/me/releases
     */
    static async getReleasesTimeline(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const limit = Math.max(1, Math.min(50, parseInt(request.query.limit || '30', 10)));
        const releases = await follow_service_1.FollowService.getNewReleasesTimeline(user.userId || user.id, limit);
        return reply.send({ releases });
    }
    /**
     * Register Web Push Subscription
     * POST /api/me/push-subscriptions
     */
    static async registerPushSubscription(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const body = request.body || {};
        if (!body.endpoint || !body.p256dh || !body.auth) {
            return reply.status(400).send({ error: 'Bad Request', message: 'Missing subscription keys' });
        }
        await web_push_service_1.WebPushService.registerSubscription(user.userId || user.id, {
            endpoint: body.endpoint,
            p256dh: body.p256dh,
            auth: body.auth,
            userAgent: request.headers['user-agent'],
        });
        return reply.status(201).send({ success: true, message: 'Push subscription registered' });
    }
    /**
     * Delete Push Subscription
     * DELETE /api/me/push-subscriptions
     */
    static async deletePushSubscription(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const body = request.body || {};
        if (!body.endpoint) {
            return reply.status(400).send({ error: 'Bad Request', message: 'Missing endpoint' });
        }
        await web_push_service_1.WebPushService.removeSubscription(user.userId || user.id, body.endpoint);
        return reply.send({ success: true, message: 'Push subscription removed' });
    }
    /**
     * Get VAPID public key
     * GET /api/me/push-subscriptions/key
     */
    static async getVapidPublicKey(_request, reply) {
        return reply.send({ publicKey: web_push_service_1.WebPushService.getPublicKey() });
    }
    /**
     * Notification preferences
     * GET /api/me/notification-preferences
     */
    static async getNotificationPreferences(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const pref = await prisma_1.prisma.notificationPreference.findUnique({
            where: { userId: user.userId || user.id },
        });
        return reply.send(pref || {
            newReleases: true,
            dailyDigest: false,
            mutedArtists: [],
        });
    }
    /**
     * Update notification preferences
     * PATCH /api/me/notification-preferences
     */
    static async updateNotificationPreferences(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const body = request.body || {};
        const updated = await prisma_1.prisma.notificationPreference.upsert({
            where: { userId: user.userId || user.id },
            update: {
                newReleases: body.newReleases,
                dailyDigest: body.dailyDigest,
                mutedArtists: body.mutedArtists,
            },
            create: {
                userId: user.userId || user.id,
                newReleases: body.newReleases ?? true,
                dailyDigest: body.dailyDigest ?? false,
                mutedArtists: body.mutedArtists || [],
            },
        });
        return reply.send({ success: true, preferences: updated });
    }
}
exports.FollowController = FollowController;
