"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.togetherV1Routes = togetherV1Routes;
exports.togetherPublicRoutes = togetherPublicRoutes;
const crypto_1 = __importDefault(require("crypto"));
const prisma_1 = require("../utils/prisma");
const achievement_service_1 = require("../services/together/achievement.service");
const queue_management_service_1 = require("../services/together/queue-management.service");
const room_analytics_service_1 = require("../services/together/room-analytics.service");
const room_event_service_1 = require("../services/together/room-event.service");
const room_membership_service_1 = require("../services/together/room-membership.service");
const room_phase2_service_1 = require("../services/together/room-phase2.service");
const room_session_service_1 = require("../services/together/room-session.service");
const room_store_1 = require("../services/together/room-store");
const room_types_1 = require("../services/together/room-types");
async function resolveActor(server, request, reply, allowNewGuest = false) {
    await server.optionalAuthenticate(request, reply);
    const authUser = request.user;
    const authId = authUser?.id || authUser?.userId || authUser?.sub;
    if (authId) {
        const dbUser = await prisma_1.prisma.user
            .findUnique({
            where: { id: String(authId) },
            select: { id: true, name: true, avatarUrl: true },
        })
            .catch(() => null);
        return {
            userId: String(authId),
            username: dbUser?.name || authUser?.name || authUser?.username || 'Listener',
            avatarUrl: dbUser?.avatarUrl || authUser?.avatarUrl || null,
            isGuest: false,
            ip: request.ip,
        };
    }
    const ticketHeader = request.headers['x-together-ticket'] ||
        request.query?.ticket;
    if (ticketHeader) {
        const verified = room_session_service_1.RoomSessionService.verifyTicket(ticketHeader);
        if (verified) {
            return {
                userId: verified.userId,
                username: verified.username,
                avatarUrl: verified.avatarUrl ?? null,
                isGuest: verified.isGuest,
                ip: request.ip,
            };
        }
    }
    const body = request.body || {};
    const guestIdHeader = request.headers['x-guest-id'] || body.guestId;
    const guestName = body.guestName || request.headers['x-guest-name'];
    if (guestIdHeader && typeof guestIdHeader === 'string' && guestIdHeader.trim()) {
        return {
            userId: guestIdHeader.trim().startsWith('guest_')
                ? guestIdHeader.trim()
                : `guest_${guestIdHeader.trim()}`,
            username: String(guestName || 'Guest').trim().slice(0, 64) || 'Guest',
            avatarUrl: null,
            isGuest: true,
            ip: request.ip,
        };
    }
    if (allowNewGuest) {
        return {
            userId: `guest_${crypto_1.default.randomBytes(6).toString('hex')}`,
            username: String(guestName || 'Guest').trim().slice(0, 64) || 'Guest',
            avatarUrl: null,
            isGuest: true,
            ip: request.ip,
        };
    }
    throw new room_types_1.RoomHttpError(401, 'AUTH_REQUIRED', 'Missing authentication token or room ticket.');
}
async function withIdempotency(request, actorId, scope, fn) {
    const key = request.headers['idempotency-key']?.trim();
    if (!key)
        return fn();
    const cacheKey = `idemp:${scope}:${actorId}:${key}`;
    const cached = await room_store_1.roomStore.getJson(cacheKey);
    if (cached)
        return cached;
    const res = await fn();
    await room_store_1.roomStore.setJson(cacheKey, res, 86400);
    return res;
}
function sendError(reply, err) {
    if (err instanceof room_types_1.RoomHttpError) {
        return reply.status(err.status).send({
            error: err.code,
            code: err.code,
            message: err.message,
            ...(err.extra || {}),
        });
    }
    const status = err?.statusCode || 500;
    return reply.status(status).send({
        error: 'INTERNAL_ERROR',
        code: 'INTERNAL_ERROR',
        message: err?.message || 'Unexpected Room Together error',
    });
}
async function togetherV1Routes(server) {
    server.setErrorHandler((err, _req, reply) => {
        return sendError(reply, err);
    });
    // ---- ROOM LIFECYCLE & CONFIG ------------------------------------------------
    server.post('/rooms', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, true);
            const body = request.body || {};
            const config = body.config || body;
            const visibility = (config.visibility ?? body.visibility);
            const isPrivate = config.isPrivate ??
                body.isPrivate ??
                (visibility ? visibility.toUpperCase() !== 'PUBLIC' : false);
            const rawDur = config.durationMinutes !== undefined ? config.durationMinutes : body.durationMinutes;
            const result = await withIdempotency(request, actor.userId, 'create_room', () => room_session_service_1.RoomSessionService.createRoom(actor, {
                mode: body.mode ?? config.mode,
                name: config.name ?? body.name,
                description: config.description ?? body.description,
                coverUrl: config.coverUrl ?? body.coverUrl,
                isPrivate,
                password: config.password ?? body.password,
                maxMembers: config.maxMembers ?? config.maxParticipants ?? body.maxMembers ?? body.maxParticipants,
                durationMinutes: rawDur,
                inviteMode: config.inviteMode ?? body.inviteMode,
                allowListenersAddQueue: config.allowListenersAddQueue ?? body.allowListenersAddQueue,
                allowListenersSkip: config.allowListenersSkip ?? body.allowListenersSkip,
                enabledRoles: config.enabledRoles ?? body.enabledRoles,
                permissions: config.permissions ?? body.permissions,
            }));
            return reply.status(201).send(result);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code', async (request, reply) => {
        try {
            const { code } = request.params;
            let actorId;
            try {
                const actor = await resolveActor(server, request, reply, false);
                actorId = actor.userId;
            }
            catch {
                // Allow anonymous room preview for non-private basic details or fetch snapshot
            }
            const snapshot = await room_session_service_1.RoomSessionService.getRoomSnapshot(code, actorId);
            return reply.send(snapshot);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/join', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, true);
            const body = request.body || {};
            const res = await withIdempotency(request, actor.userId, `join:${code.toUpperCase()}`, () => room_session_service_1.RoomSessionService.joinRoom(actor, {
                code,
                password: body.password,
                inviteToken: body.inviteToken,
            }));
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/invites/join', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, true);
            const body = request.body || {};
            if (!body.token) {
                throw new room_types_1.RoomHttpError(400, 'MISSING_TOKEN', 'Invite token is required.');
            }
            const res = await room_phase2_service_1.RoomPhase2Service.joinByInviteToken(String(body.token), actor);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/leave', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            await room_session_service_1.RoomSessionService.leaveRoom(code, actor.userId);
            return reply.send({ ok: true });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/close', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_session_service_1.RoomSessionService.closeRoom(code, actor.userId, 'HOST_ENDED');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.patch('/rooms/:code/config', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const config = await room_session_service_1.RoomSessionService.updateConfig(code, actor.userId, request.body || {});
            return reply.send({ config });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    // Legacy alias for /api/together/rooms/:code/settings
    server.patch('/rooms/:code/settings', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const config = await room_session_service_1.RoomSessionService.updateConfig(code, actor.userId, {
                ...body,
                inviteMode: body.requiresApproval ? 'APPROVAL' : body.inviteMode,
                allowListenersAddQueue: body.guestCanQueue ?? body.allowListenersAddQueue,
            });
            return reply.send({ config });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    // Legacy alias for DELETE /api/together/rooms/:code
    server.delete('/rooms/:code', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_session_service_1.RoomSessionService.closeRoom(code, actor.userId, 'HOST_ENDED');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/cover', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const file = await request.file();
            if (!file) {
                throw new room_types_1.RoomHttpError(400, 'MISSING_FILE', 'Image file is required.');
            }
            const buffer = await file.toBuffer();
            const coverUrl = await room_session_service_1.RoomSessionService.uploadCover(code, actor.userId, buffer);
            return reply.send({ coverUrl });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    // ---- AUDIT & ACTIVITY FEED --------------------------------------------------
    server.get('/rooms/:code/audit', async (request, reply) => {
        try {
            const { code } = request.params;
            const { limit } = request.query || {};
            const items = await room_event_service_1.roomEventService.getActivityFeed(code, Number(limit) || 60);
            return reply.send({ items, events: items });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/activity', async (request, reply) => {
        try {
            const { code } = request.params;
            const { limit } = request.query || {};
            const items = await room_event_service_1.roomEventService.getActivityFeed(code, Number(limit) || 60);
            return reply.send({ items, events: items });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    // ---- MEMBERSHIP, ROLES, MODERATION, JOIN REQUESTS ---------------------------
    server.patch('/rooms/:code/members/:userId/role', async (request, reply) => {
        try {
            const { code, userId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const { role } = request.body || {};
            const res = await room_membership_service_1.RoomMembershipService.setMemberRole(code, actor.userId, userId, role);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    const handleTransfer = async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const toUserId = body.toUserId || body.userId;
            if (!toUserId)
                throw new room_types_1.RoomHttpError(400, 'MISSING_USER', 'Target userId is required.');
            const res = await room_membership_service_1.RoomMembershipService.transferHost(code, actor.userId, toUserId);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    };
    server.post('/rooms/:code/transfer', handleTransfer);
    server.post('/rooms/:code/transfer-host', handleTransfer);
    server.delete('/rooms/:code/members/:userId', async (request, reply) => {
        try {
            const { code, userId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_membership_service_1.RoomMembershipService.kickOrBlockMember(code, actor.userId, userId, false);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/members/:userId/kick', async (request, reply) => {
        try {
            const { code, userId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_membership_service_1.RoomMembershipService.kickOrBlockMember(code, actor.userId, userId, false);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/members/:userId/block', async (request, reply) => {
        try {
            const { code, userId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const res = await room_membership_service_1.RoomMembershipService.kickOrBlockMember(code, actor.userId, userId, true, body.reason);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/blocks', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            if (!body.userId)
                throw new room_types_1.RoomHttpError(400, 'MISSING_USER', 'userId is required.');
            const res = await room_membership_service_1.RoomMembershipService.kickOrBlockMember(code, actor.userId, body.userId, true, body.reason);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/blocks', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const blocks = await room_membership_service_1.RoomMembershipService.listBlocked(code, actor.userId);
            return reply.send({ blocks });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.delete('/rooms/:code/blocks/:userId', async (request, reply) => {
        try {
            const { code, userId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_membership_service_1.RoomMembershipService.unblockMember(code, actor.userId, userId);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/join-requests', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const requests = await room_membership_service_1.RoomMembershipService.listJoinRequests(code, actor.userId);
            return reply.send({ requests });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/join-requests/:requestId/approve', async (request, reply) => {
        try {
            const { code, requestId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_membership_service_1.RoomMembershipService.resolveJoinRequest(code, actor.userId, requestId, 'APPROVE');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    const handleRejectJoin = async (request, reply) => {
        try {
            const { code, requestId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_membership_service_1.RoomMembershipService.resolveJoinRequest(code, actor.userId, requestId, 'REJECT');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    };
    server.post('/rooms/:code/join-requests/:requestId/reject', handleRejectJoin);
    server.post('/rooms/:code/join-requests/:requestId/deny', handleRejectJoin);
    // ---- QUEUE, PLAYBACK & SONG REQUESTS ----------------------------------------
    server.post('/rooms/:code/queue', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const track = body.track || body;
            const res = await withIdempotency(request, actor.userId, `qadd:${code.toUpperCase()}`, () => queue_management_service_1.QueueManagementService.addTrack(code, actor.userId, track));
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/queue/reorder', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            let fromIndex = body.fromIndex;
            if (fromIndex === undefined && body.itemId) {
                const snap = await room_session_service_1.RoomSessionService.getRoomSnapshot(code);
                fromIndex = snap.queue.findIndex((q) => q.id === body.itemId);
            }
            const res = await queue_management_service_1.QueueManagementService.reorderQueue(code, actor.userId, Number(fromIndex), Number(body.toIndex), body.baseRevision !== undefined ? Number(body.baseRevision) : undefined);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.delete('/rooms/:code/queue/:itemId', async (request, reply) => {
        try {
            const { code, itemId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const { baseRevision } = request.query || {};
            const res = await queue_management_service_1.QueueManagementService.removeQueueItem(code, actor.userId, itemId, baseRevision !== undefined ? Number(baseRevision) : undefined);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/playback/seek', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const posMs = Number(body.positionMs ?? (Number(body.positionSec || 0) * 1000));
            const res = await queue_management_service_1.QueueManagementService.seekPlayback(code, actor.userId, posMs);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/requests', async (request, reply) => {
        try {
            const { code } = request.params;
            const requests = await queue_management_service_1.QueueManagementService.listRequests(code);
            return reply.send({ requests });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/requests/:id/approve', async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await queue_management_service_1.QueueManagementService.reviewRequest(code, actor.userId, id, 'APPROVE');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/requests/:id/reject', async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await queue_management_service_1.QueueManagementService.reviewRequest(code, actor.userId, id, 'REJECT');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    const handleCancelReq = async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await queue_management_service_1.QueueManagementService.reviewRequest(code, actor.userId, id, 'CANCEL');
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    };
    server.post('/rooms/:code/requests/:id/cancel', handleCancelReq);
    server.delete('/rooms/:code/requests/:id', handleCancelReq);
    // ---- PHASE 2: LYRICS (Existing LyricsOrchestrator), BOOKMARKS, REACTIONS, INVITES, CHAT, THEME, DJ, RECS ----
    server.get('/lyrics', async (request, reply) => {
        try {
            const q = request.query || {};
            const res = await room_phase2_service_1.RoomPhase2Service.getLyrics({
                trackId: q.trackId,
                title: q.title || '',
                artist: q.artist || '',
                album: q.album,
                durationSec: q.durationSec ? Number(q.durationSec) : undefined,
            });
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/bookmarks', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const bookmark = await room_phase2_service_1.RoomPhase2Service.createBookmark(code, actor.userId, request.body || {});
            return reply.status(201).send({ bookmark });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/bookmarks', async (request, reply) => {
        try {
            const { code } = request.params;
            const bookmarks = await room_phase2_service_1.RoomPhase2Service.listBookmarks(code);
            return reply.send({ bookmarks });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.delete('/rooms/:code/bookmarks/:id', async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_phase2_service_1.RoomPhase2Service.deleteBookmark(code, actor.userId, id);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/reactions', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const res = await room_phase2_service_1.RoomPhase2Service.sendReaction(code, actor.userId, body.emoji, body.positionMs !== undefined ? Number(body.positionMs) : undefined, body.trackId);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/reactions/timeline', async (request, reply) => {
        try {
            const { code } = request.params;
            const { trackId } = request.query || {};
            const res = await room_phase2_service_1.RoomPhase2Service.getReactionTimeline(code, trackId);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/invites', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const invite = await room_phase2_service_1.RoomPhase2Service.createInvite(code, actor.userId, request.body || {});
            return reply.status(201).send({ invite, ...invite });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/invites', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const invites = await room_phase2_service_1.RoomPhase2Service.listInvites(code, actor.userId);
            return reply.send({ invites });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.delete('/rooms/:code/invites/:id', async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_phase2_service_1.RoomPhase2Service.revokeInvite(code, actor.userId, id);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/chat', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const message = await room_phase2_service_1.RoomPhase2Service.sendChat(code, actor.userId, body.text, body.replyToId, body.replyToText);
            return reply.status(201).send({ message });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.patch('/rooms/:code/chat/:id', async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const res = await room_phase2_service_1.RoomPhase2Service.editChat(code, actor.userId, id, body.text);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.delete('/rooms/:code/chat/:id', async (request, reply) => {
        try {
            const { code, id } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_phase2_service_1.RoomPhase2Service.deleteChat(code, actor.userId, id);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.patch('/rooms/:code/theme', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const theme = await room_phase2_service_1.RoomPhase2Service.updateTheme(code, actor.userId, request.body || {});
            return reply.send({ theme });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    const handleDjSettings = async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const djSettings = await room_phase2_service_1.RoomPhase2Service.updateDjSettings(code, actor.userId, request.body || {});
            return reply.send({ djSettings });
        }
        catch (err) {
            return sendError(reply, err);
        }
    };
    server.patch('/rooms/:code/dj-settings', handleDjSettings);
    server.patch('/rooms/:code/dj', handleDjSettings);
    const handleAnnounce = async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const res = await room_phase2_service_1.RoomPhase2Service.postAnnouncement(code, actor.userId, body.text ?? '', body.durationMinutes);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    };
    server.post('/rooms/:code/announcements', handleAnnounce);
    server.post('/rooms/:code/announce', handleAnnounce);
    server.patch('/rooms/:code/me/preferences', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const privacy = await room_analytics_service_1.RoomAnalyticsService.updatePrivacy(actor.userId, {
                shareListeningStats: body.shareListeningActivity ?? body.shareListeningStats,
            });
            return reply.send({ privacy });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/rooms/:code/recommendations', async (request, reply) => {
        try {
            const { code } = request.params;
            const actor = await resolveActor(server, request, reply, true);
            const q = request.query || {};
            const res = await room_phase2_service_1.RoomPhase2Service.getRecommendations(code, actor.userId, {
                trackId: q.trackId,
                title: q.title,
                artist: q.artist,
            });
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/recommendations/:recId/add', async (request, reply) => {
        try {
            const { code, recId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const res = await room_phase2_service_1.RoomPhase2Service.addRecommendationToRoom(code, actor.userId, recId);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/rooms/:code/recommendations/:recId/feedback', async (request, reply) => {
        try {
            const { code, recId } = request.params;
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const rawKind = String(body.kind || body.action || 'like').toLowerCase();
            const action = rawKind === 'dislike' ? 'dislike' : rawKind === 'skip' ? 'skip' : 'like';
            const res = await room_phase2_service_1.RoomPhase2Service.submitRecFeedback(code, actor.userId, recId, action);
            return reply.send(res);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    // ---- STATS, RECAPS, ACHIEVEMENTS, INSIGHTS ----------------------------------
    server.get('/rooms/:code/stats', async (request, reply) => {
        try {
            const { code } = request.params;
            const stats = await room_analytics_service_1.RoomAnalyticsService.getRoomStats(code);
            return reply.send(stats);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/recaps/:code', async (request, reply) => {
        try {
            const { code } = request.params;
            const recap = await room_analytics_service_1.RoomAnalyticsService.getRecap(code);
            return reply.send({ recap, ...recap });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.post('/recaps/:code', async (request, reply) => {
        try {
            const { code } = request.params;
            const recap = await room_analytics_service_1.RoomAnalyticsService.generateAndStoreRecap(code);
            return reply.send({ recap, ...recap });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/achievements', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, true);
            const achievements = await achievement_service_1.AchievementService.listForUser(actor.userId);
            return reply.send({ achievements });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/insights', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, false);
            const { range } = request.query || {};
            const tz = request.headers['x-timezone'];
            const data = await room_analytics_service_1.RoomAnalyticsService.getInsights(actor.userId, range || 'month', tz);
            return reply.send(data);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/insights/sessions/:sessionId', async (request, reply) => {
        try {
            const { sessionId } = request.params;
            const stats = await room_analytics_service_1.RoomAnalyticsService.getRoomStats(sessionId);
            return reply.send(stats);
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.get('/insights/privacy', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, false);
            const privacy = await room_analytics_service_1.RoomAnalyticsService.getPrivacy(actor.userId);
            return reply.send({ privacy, ...privacy });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    server.patch('/insights/privacy', async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, false);
            const body = request.body || {};
            const privacy = await room_analytics_service_1.RoomAnalyticsService.updatePrivacy(actor.userId, {
                shareListeningStats: body.saveHistory ?? body.shareListeningStats,
                showInRoomHistory: body.showInRoomHistory ?? body.saveHistory,
            });
            return reply.send({ privacy, ...privacy });
        }
        catch (err) {
            return sendError(reply, err);
        }
    });
    const handleDeleteInsights = async (request, reply) => {
        try {
            const actor = await resolveActor(server, request, reply, false);
            await room_analytics_service_1.RoomAnalyticsService.deleteUserHistory(actor.userId);
            return reply.send({ ok: true });
        }
        catch (err) {
            return sendError(reply, err);
        }
    };
    server.delete('/insights', handleDeleteInsights);
    server.delete('/insights/history', handleDeleteInsights);
}
/**
 * Public routes for Android App Links verification & web invite landing fallback.
 */
async function togetherPublicRoutes(server) {
    server.get('/.well-known/assetlinks.json', async (_req, reply) => {
        const fingerprintsRaw = process.env.ANDROID_SHA256_FINGERPRINTS || '';
        const fingerprints = fingerprintsRaw
            .split(',')
            .map((s) => s.trim())
            .filter(Boolean);
        return reply.type('application/json').send([
            {
                relation: ['delegate_permission/common.handle_all_urls'],
                target: {
                    namespace: 'android_app',
                    package_name: process.env.ANDROID_PACKAGE_NAME || 'com.zenify.mobile',
                    sha256_cert_fingerprints: fingerprints.length > 0
                        ? fingerprints
                        : ['00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00'],
                },
            },
        ]);
    });
    server.get('/room/:code', async (request, reply) => {
        const { code } = request.params;
        const { invite } = request.query || {};
        const cleanCode = code.replace(/[^A-Za-z0-9]/g, '').toUpperCase();
        const room = await prisma_1.prisma.togetherRoom
            .findUnique({ where: { code: cleanCode }, select: { name: true, description: true, coverUrl: true } })
            .catch(() => null);
        const escHtml = (value) => value.replace(/[&<>"']/g, (ch) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch] || ch));
        const deepLink = `zenify://room/${cleanCode}${invite ? `?invite=${encodeURIComponent(invite)}` : ''}`;
        const webRoomUrl = `https://listenzenify.vercel.app/together?code=${encodeURIComponent(cleanCode)}`;
        const title = escHtml(room?.name || `Join Room ${cleanCode}`);
        const description = escHtml(room?.description || 'Open in Zenify Room Together to listen in millisecond real-time sync with shared queues, voice chat, and synced lyrics.');
        const ogImage = escHtml(room?.coverUrl && /^https?:\/\//i.test(room.coverUrl)
            ? room.coverUrl
            : 'https://listenzenify.vercel.app/og-image.png');
        return reply.type('text/html').send(`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title} — Zenify Room Together</title>
<meta name="description" content="${description}">
<meta name="robots" content="noindex, follow">
<meta name="theme-color" content="#121214">
<meta property="og:site_name" content="Zenify">
<meta property="og:type" content="website">
<meta property="og:title" content="${title} — Zenify Room Together">
<meta property="og:description" content="${description}">
<meta property="og:image" content="${ogImage}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="${title} — Zenify Room Together">
<meta name="twitter:description" content="${description}">
<meta name="twitter:image" content="${ogImage}">
<style>body{font-family:-apple-system,system-ui,sans-serif;background:#121214;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0;padding:24px}
.box{max-width:420px;text-align:center}.actions{display:flex;flex-direction:column;gap:12px;margin-top:24px}.btn{display:inline-block;padding:14px 28px;border-radius:12px;background:#fa2d48;color:#fff;text-decoration:none;font-weight:700}.btn-secondary{background:#18181b;border:1px solid rgba(255,255,255,0.12);color:#fff}</style>
</head><body><div class="box"><h1>${title}</h1><p>${description}</p>
<div class="actions"><a class="btn" href="${deepLink}">Open in Zenify App</a><a class="btn btn-secondary" href="${webRoomUrl}">Join in Web Player</a></div></div></body></html>`);
    });
}
