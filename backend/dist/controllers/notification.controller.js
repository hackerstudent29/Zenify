"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.NotificationController = void 0;
const notification_service_1 = require("../services/notification.service");
exports.NotificationController = {
    async getNotifications(req, reply) {
        const userId = req.user.id;
        const notifications = await notification_service_1.NotificationService.getNotifications(userId);
        return reply.send(notifications);
    },
    async markAsRead(req, reply) {
        const userId = req.user.id;
        const { id } = req.params;
        const notif = await notification_service_1.NotificationService.markAsRead(id, userId);
        return reply.send(notif);
    },
    async markAllAsRead(req, reply) {
        const userId = req.user.id;
        await notification_service_1.NotificationService.markAllAsRead(userId);
        return reply.send({ success: true });
    },
    async streamNotifications(req, reply) {
        const userId = req.user.id;
        reply.hijack();
        reply.raw.setHeader('Content-Type', 'text/event-stream');
        reply.raw.setHeader('Cache-Control', 'no-cache, no-transform');
        reply.raw.setHeader('Connection', 'keep-alive');
        reply.raw.setHeader('X-Accel-Buffering', 'no');
        // allow CORS specifically for SSE just in case
        reply.raw.setHeader('Access-Control-Allow-Origin', req.headers.origin || '*');
        reply.raw.setHeader('Access-Control-Allow-Credentials', 'true');
        reply.raw.flushHeaders();
        // Send initial connection success message
        try {
            if (reply.raw.writable && !reply.raw.writableEnded) {
                reply.raw.write(`data: ${JSON.stringify({ type: 'connected' })}\n\n`);
            }
        }
        catch (err) {
            console.error('[SSE] Failed to write initial message:', err);
        }
        const onNotification = (data) => {
            try {
                if (reply.raw.writable && !reply.raw.writableEnded) {
                    reply.raw.write(`data: ${JSON.stringify(data)}\n\n`);
                }
            }
            catch (err) {
                console.error('[SSE] Failed to write notification:', err);
            }
        };
        notification_service_1.notificationEmitter.on(`notification:${userId}`, onNotification);
        // Keep-alive heartbeat interval every 15 seconds
        const heartbeatInterval = setInterval(() => {
            try {
                if (reply.raw.writable && !reply.raw.writableEnded) {
                    reply.raw.write(`:\n\n`);
                }
                else {
                    clearInterval(heartbeatInterval);
                }
            }
            catch (err) {
                clearInterval(heartbeatInterval);
            }
        }, 15000);
        req.raw.on('close', () => {
            clearInterval(heartbeatInterval);
            notification_service_1.notificationEmitter.off(`notification:${userId}`, onNotification);
        });
    },
    async broadcast(req, reply) {
        // Admin only check
        if (req.user.role !== 'ADMIN') {
            return reply.status(403).send({ error: "Only admins can broadcast notifications" });
        }
        const { type, title, message, metadata } = req.body;
        // Use Prisma to create for all users or broadcast system notification
        const { prisma } = require('../utils/prisma');
        const users = await prisma.user.findMany({ select: { id: true } });
        const notifications = users.map((u) => ({
            userId: u.id,
            type,
            title,
            message,
            metadata: metadata || {}
        }));
        await prisma.notification.createMany({ data: notifications });
        // Emit SSE to all currently connected users
        for (const user of users) {
            notification_service_1.notificationEmitter.emit(`notification:${user.id}`, { type, title, message, metadata });
        }
        return reply.send({ success: true, count: users.length });
    }
};
