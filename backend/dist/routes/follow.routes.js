"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.followRoutes = followRoutes;
const follow_controller_1 = require("../controllers/follow.controller");
async function followRoutes(server) {
    // Follow / unfollow artist
    server.post('/following/:artistId', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.followArtist);
    server.delete('/following/:artistId', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.unfollowArtist);
    // Followed artists list & status
    server.get('/following', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.getFollowedArtists);
    server.get('/following/status', { preHandler: [server.optionalAuthenticate], config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.getFollowingStatus);
    // New releases timeline
    server.get('/releases', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.getReleasesTimeline);
    // Notification Preferences
    server.get('/notification-preferences', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.getNotificationPreferences);
    server.patch('/notification-preferences', { preHandler: [server.authenticate], config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, follow_controller_1.FollowController.updateNotificationPreferences);
}
