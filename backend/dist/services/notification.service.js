"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.NotificationService = exports.notificationEmitter = void 0;
const events_1 = require("events");
const prisma_1 = require("../utils/prisma");
// Global EventEmitter for SSE
exports.notificationEmitter = new events_1.EventEmitter();
class NotificationService {
    static async createNotification(userId, type, title, message, metadata) {
        const notif = await prisma_1.prisma.notification.create({
            data: { userId, type, title, message, metadata }
        });
        // Emit event for SSE
        exports.notificationEmitter.emit(`notification:${userId}`, notif);
        return notif;
    }
    static async getNotifications(userId, limit = 50) {
        return prisma_1.prisma.notification.findMany({
            where: { userId },
            orderBy: { createdAt: 'desc' },
            take: limit
        });
    }
    static async markAsRead(id, userId) {
        return prisma_1.prisma.notification.update({
            where: { id, userId },
            data: { read: true }
        });
    }
    static async markAllAsRead(userId) {
        return prisma_1.prisma.notification.updateMany({
            where: { userId, read: false },
            data: { read: true }
        });
    }
}
exports.NotificationService = NotificationService;
