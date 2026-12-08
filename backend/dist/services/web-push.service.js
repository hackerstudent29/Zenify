"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.WebPushService = void 0;
const web_push_1 = __importDefault(require("web-push"));
const prisma_1 = require("../utils/prisma");
// VAPID keys: Use process.env or provide deterministic development keys
let vapidPublicKey = process.env.VAPID_PUBLIC_KEY;
let vapidPrivateKey = process.env.VAPID_PRIVATE_KEY;
if (!vapidPublicKey || !vapidPrivateKey) {
    // Generate a dev fallback keypair
    const generated = web_push_1.default.generateVAPIDKeys();
    vapidPublicKey = generated.publicKey;
    vapidPrivateKey = generated.privateKey;
}
web_push_1.default.setVapidDetails('mailto:notifications@zenify.music', vapidPublicKey, vapidPrivateKey);
class WebPushService {
    /**
     * Return public VAPID key for frontend registration
     */
    static getPublicKey() {
        return vapidPublicKey;
    }
    /**
     * Register or update a Web Push subscription
     */
    static async registerSubscription(userId, sub) {
        return prisma_1.prisma.pushSubscription.upsert({
            where: { endpoint: sub.endpoint },
            update: {
                userId,
                p256dh: sub.p256dh,
                auth: sub.auth,
                userAgent: sub.userAgent || undefined,
                lastSeenAt: new Date(),
            },
            create: {
                userId,
                endpoint: sub.endpoint,
                p256dh: sub.p256dh,
                auth: sub.auth,
                userAgent: sub.userAgent,
            },
        });
    }
    /**
     * Remove a Web Push subscription
     */
    static async removeSubscription(userId, endpoint) {
        return prisma_1.prisma.pushSubscription.deleteMany({
            where: {
                userId,
                endpoint,
            },
        });
    }
    /**
     * Dispatches push notification with 3-per-day user fatigue capping
     */
    static async sendNotification(userId, payload) {
        // 1. Check user notification preference
        const pref = await prisma_1.prisma.notificationPreference.findUnique({
            where: { userId },
        });
        if (pref && !pref.newReleases) {
            return { sent: 0, failed: 0 };
        }
        // 2. Daily fatigue cap: maximum 3 notifications per user per day
        const startOfDay = new Date();
        startOfDay.setHours(0, 0, 0, 0);
        const pushesToday = await prisma_1.prisma.notification.count({
            where: {
                userId,
                type: 'new_release',
                createdAt: { gte: startOfDay },
            },
        });
        if (pushesToday >= 3) {
            console.log(`[WebPush] User ${userId} reached daily push cap (3/3). Skipping push.`);
            return { sent: 0, failed: 0 };
        }
        // 3. Fetch active subscriptions
        const subscriptions = await prisma_1.prisma.pushSubscription.findMany({
            where: { userId },
        });
        if (subscriptions.length === 0) {
            return { sent: 0, failed: 0 };
        }
        const payloadString = JSON.stringify({
            title: payload.title,
            body: payload.body,
            icon: payload.icon || '/images/icon-192.png',
            badge: '/images/badge-72.png',
            data: {
                url: payload.url || '/',
            },
        });
        let sent = 0;
        let failed = 0;
        for (const sub of subscriptions) {
            const pushSubscription = {
                endpoint: sub.endpoint,
                keys: {
                    p256dh: sub.p256dh,
                    auth: sub.auth,
                },
            };
            try {
                await web_push_1.default.sendNotification(pushSubscription, payloadString);
                sent++;
            }
            catch (err) {
                failed++;
                // Delete dead subscription if HTTP 404 or 410 (unsubscribed / expired)
                if (err.statusCode === 404 || err.statusCode === 410) {
                    console.log(`[WebPush] Deleting expired subscription for user ${userId}: ${sub.endpoint}`);
                    await prisma_1.prisma.pushSubscription.delete({ where: { endpoint: sub.endpoint } }).catch(() => { });
                }
                else {
                    console.warn(`[WebPush] Delivery error: ${err.message}`);
                }
            }
        }
        return { sent, failed };
    }
}
exports.WebPushService = WebPushService;
