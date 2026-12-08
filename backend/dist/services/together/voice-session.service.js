"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.VoiceSessionService = void 0;
const axios_1 = __importDefault(require("axios"));
const crypto_1 = __importDefault(require("crypto"));
const jsonwebtoken_1 = __importDefault(require("jsonwebtoken"));
const prisma_1 = require("../../utils/prisma");
const achievement_service_1 = require("./achievement.service");
const room_event_service_1 = require("./room-event.service");
const room_permission_service_1 = require("./room-permission.service");
const room_store_1 = require("./room-store");
const room_types_1 = require("./room-types");
class VoiceSessionService {
    static getConfig() {
        const url = process.env.LIVEKIT_URL?.trim();
        const apiKey = process.env.LIVEKIT_API_KEY?.trim();
        const apiSecret = process.env.LIVEKIT_API_SECRET?.trim();
        const webhookKey = process.env.LIVEKIT_WEBHOOK_KEY?.trim() || apiKey;
        return {
            url,
            apiKey,
            apiSecret,
            webhookKey,
            configured: Boolean(url && apiKey && apiSecret),
        };
    }
    static getHttpBase(wsUrl) {
        return wsUrl.replace(/^wss:\/\//i, 'https://').replace(/^ws:\/\//i, 'http://').replace(/\/$/, '');
    }
    static signLiveKitJwt(apiKey, apiSecret, subject, grants, ttlSeconds = 3600, name) {
        const now = Math.floor(Date.now() / 1000);
        const payload = {
            iss: apiKey,
            sub: subject,
            nbf: now - 5,
            exp: now + ttlSeconds,
            ...grants,
        };
        if (name)
            payload.name = name;
        return jsonwebtoken_1.default.sign(payload, apiSecret, { algorithm: 'HS256' });
    }
    static async callTwirp(method, body) {
        const cfg = this.getConfig();
        if (!cfg.configured || !cfg.url || !cfg.apiKey || !cfg.apiSecret)
            return;
        const adminToken = this.signLiveKitJwt(cfg.apiKey, cfg.apiSecret, 'zenify-server', { video: { roomAdmin: true, room: body.room } }, 120);
        const endpoint = `${this.getHttpBase(cfg.url)}/twirp/livekit.RoomService/${method}`;
        await axios_1.default
            .post(endpoint, body, {
            timeout: 4000,
            headers: {
                Authorization: `Bearer ${adminToken}`,
                'Content-Type': 'application/json',
            },
        })
            .catch((err) => {
            console.warn(`[VoiceSession] Twirp ${method} warning:`, err?.message || err);
        });
    }
    static async mintVoiceToken(roomCode, actorId) {
        const cfg = this.getConfig();
        if (!cfg.configured || !cfg.url || !cfg.apiKey || !cfg.apiSecret) {
            throw new room_types_1.RoomHttpError(503, 'VOICE_NOT_CONFIGURED', 'Voice chat server is not configured.');
        }
        const code = roomCode.trim().toUpperCase();
        const [room, member] = await Promise.all([
            prisma_1.prisma.togetherRoom.findUnique({ where: { code } }),
            prisma_1.prisma.togetherRoomMember.findUnique({
                where: { roomCode_userId: { roomCode: code, userId: actorId } },
            }),
        ]);
        if (!room)
            throw new room_types_1.RoomHttpError(404, 'ROOM_NOT_FOUND', 'Room not found.');
        if (!member || member.leftAt !== null) {
            throw new room_types_1.RoomHttpError(403, 'NOT_A_MEMBER', 'Join the room before entering voice.');
        }
        const canPublish = room_permission_service_1.RoomPermissionService.canSpeak(room, member) && !member.isMuted;
        const roomName = room.livekitRoomName || `zenify_${code}`;
        const token = this.signLiveKitJwt(cfg.apiKey, cfg.apiSecret, actorId, {
            video: {
                roomJoin: true,
                room: roomName,
                canPublish,
                canSubscribe: true,
                canPublishData: true,
            },
        }, 3600, member.displayName);
        if (canPublish && !member.isGuest) {
            await achievement_service_1.AchievementService.recordProgress({
                userId: actorId,
                voiceRoomsDelta: 1,
            }).catch(() => undefined);
        }
        return {
            url: cfg.url,
            token,
            roomName,
            canPublish,
        };
    }
    static async grantSpeak(roomCode, actorId, targetUserId) {
        return this.updateSpeakAccess(roomCode, actorId, targetUserId, true);
    }
    static async revokeSpeak(roomCode, actorId, targetUserId) {
        return this.updateSpeakAccess(roomCode, actorId, targetUserId, false);
    }
    static async updateSpeakAccess(roomCode, actorId, targetUserId, grant) {
        const code = roomCode.trim().toUpperCase();
        return room_store_1.roomStore.withRoomLock(code, async () => {
            const [room, actor, target] = await Promise.all([
                prisma_1.prisma.togetherRoom.findUnique({ where: { code } }),
                prisma_1.prisma.togetherRoomMember.findUnique({
                    where: { roomCode_userId: { roomCode: code, userId: actorId } },
                }),
                prisma_1.prisma.togetherRoomMember.findUnique({
                    where: { roomCode_userId: { roomCode: code, userId: targetUserId } },
                }),
            ]);
            if (!room)
                throw new room_types_1.RoomHttpError(404, 'ROOM_NOT_FOUND', 'Room not found.');
            if (!actor || actor.leftAt !== null) {
                throw new room_types_1.RoomHttpError(403, 'NOT_A_MEMBER', 'Not an active member.');
            }
            if (!target || target.leftAt !== null) {
                throw new room_types_1.RoomHttpError(404, 'TARGET_NOT_FOUND', 'Member not found.');
            }
            room_permission_service_1.RoomPermissionService.requirePermission(room, actor, 'MANAGE_ROLES');
            if (targetUserId !== actorId && !room_permission_service_1.RoomPermissionService.canActOnTarget(room, actor, target)) {
                throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Insufficient role rank.');
            }
            const currentRole = (0, room_types_1.normalizeRole)(target.role);
            const nextRole = grant && currentRole === 'LISTENER'
                ? 'SPEAKER'
                : !grant && currentRole === 'SPEAKER'
                    ? 'LISTENER'
                    : currentRole;
            await prisma_1.prisma.togetherRoomMember.update({
                where: { roomCode_userId: { roomCode: code, userId: targetUserId } },
                data: {
                    canSpeak: grant,
                    isHandRaised: grant ? false : target.isHandRaised,
                    role: nextRole,
                },
            });
            if (room.livekitRoomName) {
                await this.callTwirp('UpdateParticipant', {
                    room: room.livekitRoomName,
                    identity: targetUserId,
                    permission: {
                        canPublish: grant && !target.isMuted,
                        canSubscribe: true,
                        canPublishData: true,
                    },
                });
            }
            await room_event_service_1.roomEventService.emit({
                roomCode: code,
                type: grant ? 'SPEAK_GRANTED' : 'SPEAK_REVOKED',
                actorId,
                payload: { userId: targetUserId, canSpeak: grant, role: nextRole },
                auditAction: grant ? 'SPEAK_GRANTED' : 'SPEAK_REVOKED',
                auditTargetId: targetUserId,
                auditMetadata: { actorName: actor.displayName, targetName: target.displayName },
            });
            return { userId: targetUserId, canSpeak: grant, role: nextRole };
        });
    }
    static async setSpeakers(roomCode, actorId, speakerIds) {
        const code = roomCode.trim().toUpperCase();
        return room_store_1.roomStore.withRoomLock(code, async () => {
            const [room, actor, members] = await Promise.all([
                prisma_1.prisma.togetherRoom.findUnique({ where: { code } }),
                prisma_1.prisma.togetherRoomMember.findUnique({
                    where: { roomCode_userId: { roomCode: code, userId: actorId } },
                }),
                prisma_1.prisma.togetherRoomMember.findMany({ where: { roomCode: code, leftAt: null } }),
            ]);
            if (!room)
                throw new room_types_1.RoomHttpError(404, 'ROOM_NOT_FOUND', 'Room not found.');
            if (!actor || actor.leftAt !== null) {
                throw new room_types_1.RoomHttpError(403, 'NOT_A_MEMBER', 'Not an active member.');
            }
            room_permission_service_1.RoomPermissionService.requirePermission(room, actor, 'MANAGE_ROLES');
            const speakerSet = new Set(speakerIds);
            for (const m of members) {
                const role = (0, room_types_1.normalizeRole)(m.role);
                if (role === 'HOST' || role === 'CO_HOST')
                    continue;
                const canSpeak = speakerSet.has(m.userId);
                const nextRole = canSpeak && role === 'LISTENER' ? 'SPEAKER' : !canSpeak && role === 'SPEAKER' ? 'LISTENER' : role;
                await prisma_1.prisma.togetherRoomMember.update({
                    where: { roomCode_userId: { roomCode: code, userId: m.userId } },
                    data: { canSpeak, role: nextRole },
                });
                if (room.livekitRoomName) {
                    await this.callTwirp('UpdateParticipant', {
                        room: room.livekitRoomName,
                        identity: m.userId,
                        permission: { canPublish: canSpeak && !m.isMuted, canSubscribe: true, canPublishData: true },
                    });
                }
            }
            await room_event_service_1.roomEventService.emit({
                roomCode: code,
                type: 'SPEAKER_CHANGED',
                actorId,
                payload: { speakerUserIds: speakerIds },
            });
            return { speakerUserIds: speakerIds };
        });
    }
    static async muteMember(roomCode, actorId, targetUserId, muted) {
        const code = roomCode.trim().toUpperCase();
        return room_store_1.roomStore.withRoomLock(code, async () => {
            const [room, actor, target] = await Promise.all([
                prisma_1.prisma.togetherRoom.findUnique({ where: { code } }),
                prisma_1.prisma.togetherRoomMember.findUnique({
                    where: { roomCode_userId: { roomCode: code, userId: actorId } },
                }),
                prisma_1.prisma.togetherRoomMember.findUnique({
                    where: { roomCode_userId: { roomCode: code, userId: targetUserId } },
                }),
            ]);
            if (!room)
                throw new room_types_1.RoomHttpError(404, 'ROOM_NOT_FOUND', 'Room not found.');
            if (!actor || actor.leftAt !== null) {
                throw new room_types_1.RoomHttpError(403, 'NOT_A_MEMBER', 'Not active in room.');
            }
            if (!target || target.leftAt !== null) {
                throw new room_types_1.RoomHttpError(404, 'TARGET_NOT_FOUND', 'Target user not found.');
            }
            if (actorId !== targetUserId) {
                room_permission_service_1.RoomPermissionService.requirePermission(room, actor, 'MODERATE_CHAT');
                if (!room_permission_service_1.RoomPermissionService.canActOnTarget(room, actor, target)) {
                    throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Cannot mute equal/higher rank.');
                }
            }
            await prisma_1.prisma.togetherRoomMember.update({
                where: { roomCode_userId: { roomCode: code, userId: targetUserId } },
                data: { isMuted: muted },
            });
            if (room.livekitRoomName) {
                await this.callTwirp('UpdateParticipant', {
                    room: room.livekitRoomName,
                    identity: targetUserId,
                    permission: {
                        canPublish: !muted && room_permission_service_1.RoomPermissionService.canSpeak(room, target),
                        canSubscribe: true,
                        canPublishData: true,
                    },
                });
            }
            await room_event_service_1.roomEventService.emit({
                roomCode: code,
                type: 'VOICE_MUTE_CHANGED',
                actorId,
                payload: { userId: targetUserId, isMuted: muted },
                auditAction: muted ? 'VOICE_MUTE' : 'VOICE_UNMUTE',
                auditTargetId: targetUserId,
                auditMetadata: { actorName: actor.displayName, targetName: target.displayName },
            });
            return { userId: targetUserId, isMuted: muted };
        });
    }
    static verifyWebhook(authHeader, rawBody) {
        const cfg = this.getConfig();
        if (!cfg.configured || !cfg.apiSecret || !authHeader)
            return null;
        try {
            const token = authHeader.replace(/^Bearer\s+/i, '').trim();
            const decoded = jsonwebtoken_1.default.verify(token, cfg.apiSecret, { algorithms: ['HS256'] });
            if (decoded?.sha256) {
                const digest = crypto_1.default.createHash('sha256').update(rawBody).digest('base64');
                if (decoded.sha256 !== digest)
                    return null;
            }
            return JSON.parse(rawBody);
        }
        catch {
            return null;
        }
    }
}
exports.VoiceSessionService = VoiceSessionService;
