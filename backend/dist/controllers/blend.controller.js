"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.BlendController = void 0;
const blend_engine_service_1 = require("../services/blend-engine.service");
const env_1 = require("../config/env");
class BlendController {
    /**
     * Create an invite for a new Blend session
     * POST /api/me/blend/create
     */
    static async createInvite(request, reply) {
        if (!env_1.config.FEATURE_BLEND && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Blend is currently disabled.' });
        }
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const result = await blend_engine_service_1.BlendEngineService.createInvite(user.userId || user.id);
        return reply.status(201).send(result);
    }
    /**
     * Join a Blend session using invite token
     * POST /api/me/blend/join
     */
    static async joinInvite(request, reply) {
        if (!env_1.config.FEATURE_BLEND && env_1.config.NODE_ENV === 'production') {
            return reply.status(403).send({ error: 'Feature disabled', message: 'Blend is currently disabled.' });
        }
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const { token } = request.body || {};
        if (!token) {
            return reply.status(400).send({ error: 'Invite token is required.' });
        }
        try {
            const result = await blend_engine_service_1.BlendEngineService.joinInvite(user.userId || user.id, token);
            return reply.status(200).send(result);
        }
        catch (err) {
            return reply.status(400).send({ error: err.message });
        }
    }
    /**
     * Get all user active blends
     * GET /api/me/blend
     */
    static async getUserBlends(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        const blends = await blend_engine_service_1.BlendEngineService.getUserBlends(user.userId || user.id);
        return reply.status(200).send({ blends });
    }
    /**
     * Get details and 50 blended tracks for a session
     * GET /api/me/blend/:sessionId
     */
    static async getBlendDetails(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        try {
            const details = await blend_engine_service_1.BlendEngineService.getBlendDetails(user.userId || user.id, request.params.sessionId);
            return reply.status(200).send(details);
        }
        catch (err) {
            return reply.status(404).send({ error: err.message });
        }
    }
    /**
     * Force recalculation of blend playlist
     * POST /api/me/blend/:sessionId/refresh
     */
    static async refreshBlend(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        try {
            // Validate user is member first
            await blend_engine_service_1.BlendEngineService.getBlendDetails(user.userId || user.id, request.params.sessionId);
            const snapshot = await blend_engine_service_1.BlendEngineService.computeBlend(request.params.sessionId);
            return reply.status(200).send(snapshot);
        }
        catch (err) {
            return reply.status(400).send({ error: err.message });
        }
    }
    /**
     * Leave / delete a blend session
     * DELETE /api/me/blend/:sessionId
     */
    static async leaveBlend(request, reply) {
        const user = request.user;
        if (!user)
            return reply.status(401).send({ error: 'Unauthorized' });
        try {
            const result = await blend_engine_service_1.BlendEngineService.leaveBlend(user.userId || user.id, request.params.sessionId);
            return reply.status(200).send(result);
        }
        catch (err) {
            return reply.status(400).send({ error: err.message });
        }
    }
}
exports.BlendController = BlendController;
