"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.notificationRoutes = notificationRoutes;
const notification_controller_1 = require("../controllers/notification.controller");
async function notificationRoutes(server) {
    server.register(async (protectedRoutes) => {
        protectedRoutes.addHook('preHandler', server.authenticate);
        protectedRoutes.get('/', notification_controller_1.NotificationController.getNotifications);
        protectedRoutes.patch('/:id/read', notification_controller_1.NotificationController.markAsRead);
        protectedRoutes.patch('/read-all', notification_controller_1.NotificationController.markAllAsRead);
        protectedRoutes.get('/stream', notification_controller_1.NotificationController.streamNotifications);
        protectedRoutes.post('/broadcast', notification_controller_1.NotificationController.broadcast);
    });
}
