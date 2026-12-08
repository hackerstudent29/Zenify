"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.TogetherController = void 0;
const together_room_service_1 = require("../services/together-room.service");
const env_1 = require("../config/env");
class TogetherController {
    /**
     * Create a new room
     */
    static async createRoom(request, reply) {
        if (!env_1.config.FEATURE_TOGETHER && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Listen Together is currently disabled.' });
        }
        let user = request.user;
        const body = request.body || {};
        if (!user) {
            const guestId = body.guestId || `guest_${Math.random().toString(36).slice(2, 9)}`;
            const guestName = body.guestName || 'Host DJ';
            user = { id: guestId, userId: guestId, name: guestName, image: null };
        }
        const { room, ticket } = await together_room_service_1.TogetherRoomService.createRoom({
            id: user.userId || user.id,
            name: user.name || user.username,
            image: user.image || user.avatar,
        }, {
            mode: body.mode || 'dj',
            requiresApproval: body.requiresApproval,
            guestCanQueue: body.guestCanQueue,
            guestCanChat: body.guestCanChat,
        });
        return reply.status(201).send({
            success: true,
            roomCode: room.roomCode,
            room,
            ticket,
        });
    }
    /**
     * Get room overview
     */
    static async getRoom(request, reply) {
        const { code } = request.params;
        const room = await together_room_service_1.TogetherRoomService.getRoom(code);
        if (!room) {
            return reply.status(404).send({ error: 'Not Found', message: 'Session not found or has expired' });
        }
        // Return sanitized overview (don't leak private session data to unauthenticated viewers)
        return reply.send({
            roomCode: room.roomCode,
            mode: room.mode,
            memberCount: room.members.length,
            requiresApproval: room.settings.requiresApproval,
            guestCanQueue: room.settings.guestCanQueue,
            guestCanChat: room.settings.guestCanChat,
            currentTrack: room.player.track,
            isPlaying: room.player.state === 'playing',
        });
    }
    /**
     * Join an existing room and get WebSocket ticket
     */
    static async joinRoom(request, reply) {
        if (!env_1.config.FEATURE_TOGETHER && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Listen Together is currently disabled.' });
        }
        let user = request.user;
        const body = request.body || {};
        if (!user) {
            const guestId = body.guestId || `guest_${Math.random().toString(36).slice(2, 9)}`;
            const guestName = body.guestName || `Listener ${Math.floor(100 + Math.random() * 900)}`;
            user = { id: guestId, userId: guestId, name: guestName, image: null };
        }
        const { code } = request.params;
        try {
            const { room, ticket } = await together_room_service_1.TogetherRoomService.joinRoom(code, {
                id: user.userId || user.id,
                name: user.name || user.username,
                image: user.image || user.avatar,
            });
            return reply.send({
                success: true,
                room,
                ticket,
            });
        }
        catch (err) {
            return reply.status(404).send({ error: 'Not Found', message: err.message || 'Unable to join session' });
        }
    }
    /**
     * Update room settings
     */
    static async updateSettings(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { code } = request.params;
        const body = request.body || {};
        try {
            const updated = await together_room_service_1.TogetherRoomService.updateSettings(code, user.userId || user.id, body);
            return reply.send({ success: true, room: updated });
        }
        catch (err) {
            return reply.status(400).send({ error: 'Bad Request', message: err.message });
        }
    }
    /**
     * Transfer host to another listener
     */
    static async transferHost(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { code } = request.params;
        const { newHostId } = request.body || {};
        if (!newHostId) {
            return reply.status(400).send({ error: 'Bad Request', message: 'newHostId is required' });
        }
        try {
            const updated = await together_room_service_1.TogetherRoomService.transferHost(code, user.userId || user.id, newHostId);
            return reply.send({ success: true, room: updated });
        }
        catch (err) {
            return reply.status(400).send({ error: 'Bad Request', message: err.message });
        }
    }
    /**
     * Close session
     */
    static async closeRoom(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { code } = request.params;
        try {
            await together_room_service_1.TogetherRoomService.closeRoom(code, user.userId || user.id);
            return reply.send({ success: true, message: 'Room closed' });
        }
        catch (err) {
            return reply.status(400).send({ error: 'Bad Request', message: err.message });
        }
    }
}
exports.TogetherController = TogetherController;
