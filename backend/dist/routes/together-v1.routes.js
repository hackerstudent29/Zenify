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
    // Room Together V2: minimal, privacy-scoped read models; no private room
    // snapshots, passwords, chat or queue contents exposed via discovery.
    const account = async (request, reply) => {
        const actor = await resolveActor(server, request, reply, false);
        if (actor.isGuest || !(await publicUser(actor.userId)))
            throw new room_types_1.RoomHttpError(401, 'AUTH_REQUIRED', 'Sign in to use social features.');
        return actor;
    };
    const profileSelect = { id: true, username: true, displayName: true, name: true, avatarUrl: true };
    const publicUser = async (id) => prisma_1.prisma.user.findFirst({
        where: { id, deletedAt: null, isGuest: false }, select: profileSelect,
    });
    const friendIds = async (id) => {
        const rows = await prisma_1.prisma.togetherFriendship.findMany({ where: {
                status: 'ACCEPTED', OR: [{ senderId: id }, { receiverId: id }],
            }, take: 500 });
        return rows.map(x => x.senderId === id ? x.receiverId : x.senderId);
    };
    const activeMember = async (req, reply, code) => {
        const actor = await resolveActor(server, req, reply, false);
        if (actor.isGuest) {
            const t = req.headers['x-together-ticket'];
            const v = typeof t === 'string' ? room_session_service_1.RoomSessionService.verifyTicket(t) : null;
            if (!v || v.userId !== actor.userId)
                throw new room_types_1.RoomHttpError(401, 'AUTH_REQUIRED', 'Room ticket required.');
        }
        const [room, member, block] = await Promise.all([prisma_1.prisma.togetherRoom.findUnique({ where: { code } }), prisma_1.prisma.togetherRoomMember.findUnique({ where: { roomCode_userId: { roomCode: code, userId: actor.userId } } }), prisma_1.prisma.togetherRoomBlock.findUnique({ where: { roomCode_userId: { roomCode: code, userId: actor.userId } } })]);
        if (!room || room.state !== 'ACTIVE' || (room.expiresAt && room.expiresAt <= new Date()) || !member || member.leftAt || block)
            throw new room_types_1.RoomHttpError(403, 'NOT_MEMBER', 'Active membership required.');
        return { actor, room, member };
    };
    const voteState = async (code, userId, queue) => {
        const ids = Array.isArray(queue) ? queue.map((q) => String(q.id || '')).filter(Boolean) : [];
        const rows = await prisma_1.prisma.togetherQueueVote.findMany({ where: { roomCode: code, itemId: { in: ids } } });
        return { votes: ids.map(itemId => ({ itemId, count: rows.filter(v => v.itemId === itemId).length, voted: rows.some(v => v.itemId === itemId && v.userId === userId) })) };
    };
    server.get('/v2/rooms/:code/votes', async (req, reply) => {
        const code = String(req.params.code).toUpperCase();
        const { actor, room } = await activeMember(req, reply, code);
        return reply.send(await voteState(code, actor.userId, room.queue));
    });
    server.post('/v2/rooms/:code/votes/:itemId', async (req, reply) => {
        const { code: raw, itemId } = req.params;
        const code = raw.toUpperCase();
        const { actor, room } = await activeMember(req, reply, code);
        const voted = req.body?.voted;
        if (typeof voted !== 'boolean' || !Array.isArray(room.queue) || !room.queue.some((q) => q.id === itemId))
            throw new room_types_1.RoomHttpError(400, 'INVALID_VOTE', 'Choose a current song.');
        if (voted)
            await prisma_1.prisma.togetherQueueVote.upsert({ where: { roomCode_itemId_userId: { roomCode: code, itemId, userId: actor.userId } }, create: { roomCode: code, itemId, userId: actor.userId }, update: {} });
        else
            await prisma_1.prisma.togetherQueueVote.deleteMany({ where: { roomCode: code, itemId, userId: actor.userId } });
        return reply.send(await voteState(code, actor.userId, room.queue));
    });
    const voiceJwt = (key, secret, claims) => {
        const enc = (v) => Buffer.from(JSON.stringify(v)).toString('base64url');
        const now = Math.floor(Date.now() / 1000);
        const data = enc({ alg: 'HS256', typ: 'JWT' }) + '.' + enc({ iss: key, nbf: now - 5, exp: now + 60, ...claims });
        return data + '.' + crypto_1.default.createHmac('sha256', secret).update(data).digest('base64url');
    };
    server.post('/v2/rooms/:code/voice-token', async (req, reply) => {
        const code = String(req.params.code).toUpperCase(), { actor, room, member } = await activeMember(req, reply, code);
        const url = process.env.LIVEKIT_URL, key = process.env.LIVEKIT_API_KEY, secret = process.env.LIVEKIT_API_SECRET;
        if (!url || !key || !secret || !url.startsWith('wss://'))
            throw new room_types_1.RoomHttpError(503, 'VOICE_UNAVAILABLE', 'Voice service not configured.');
        const canSpeak = !member.isMuted && (room.speakPolicy === 'ALL' || member.canSpeak || ['HOST', 'CO_HOST'].includes(member.role));
        const token = voiceJwt(key, secret, { sub: actor.userId, name: member.displayName, video: { roomJoin: true, room: 'zenify-' + code, canSubscribe: true, canPublish: canSpeak, canPublishSources: ['microphone'], canPublishData: false } });
        return reply.header('Cache-Control', 'no-store').send({ url, token, canSpeak });
    });
    const auxState = new Map();
    const battleState = new Map();
    server.get('/v2/rooms/:code/dj-state', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        await activeMember(req, reply, code);
        const aux = auxState.get(code) || null;
        if (aux && aux.expiresAtMs && Date.now() > aux.expiresAtMs) {
            auxState.delete(code);
        }
        const b = battleState.get(code);
        return reply.send({
            aux: auxState.get(code) || null,
            battle: b
                ? {
                    id: b.id,
                    djAId: b.djAId,
                    djAName: b.djAName,
                    djBId: b.djBId,
                    djBName: b.djBName,
                    rounds: b.rounds,
                    currentRound: b.currentRound,
                    votesA: b.votesA.size,
                    votesB: b.votesB.size,
                    scoreA: b.scoreA,
                    scoreB: b.scoreB,
                    status: b.status,
                }
                : null,
        });
    });
    server.post('/v2/rooms/:code/aux', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        const { actor, member } = await activeMember(req, reply, code);
        if (!['HOST', 'CO_HOST', 'DJ'].includes(member.role)) {
            throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Only Host, Co-host, or DJ can pass the AUX.');
        }
        if (battleState.has(code)) {
            throw new room_types_1.RoomHttpError(409, 'BATTLE_ACTIVE', 'End the DJ Battle before passing the AUX.');
        }
        const body = req.body || {};
        const targetId = String(body.targetUserId || '');
        const scope = String(body.scope || '10m');
        const target = await prisma_1.prisma.togetherRoomMember.findFirst({
            where: { roomCode: code, userId: targetId, leftAt: null },
        });
        if (!target)
            throw new room_types_1.RoomHttpError(404, 'MEMBER_NOT_FOUND', 'Recipient is not in the room.');
        const expiresAtMs = scope === '10m' ? Date.now() + 10 * 60 * 1000 : null;
        const remainingSongs = scope === '1_song' ? 1 : scope === '3_songs' ? 3 : null;
        const nextAux = {
            holderId: target.userId,
            holderName: target.displayName,
            ownerId: actor.userId,
            ownerName: member.displayName,
            scope,
            expiresAtMs,
            remainingSongs,
        };
        auxState.set(code, nextAux);
        return reply.send({ aux: nextAux });
    });
    server.post('/v2/rooms/:code/aux/end', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        const { actor, member } = await activeMember(req, reply, code);
        const aux = auxState.get(code);
        if (!aux)
            return reply.send({ aux: null });
        if (actor.userId !== aux.ownerId && actor.userId !== aux.holderId && !['HOST', 'CO_HOST'].includes(member.role)) {
            throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Not authorized to end AUX.');
        }
        auxState.delete(code);
        return reply.send({ aux: null });
    });
    server.post('/v2/rooms/:code/battles', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        const { actor, member } = await activeMember(req, reply, code);
        if (!['HOST', 'CO_HOST', 'DJ'].includes(member.role)) {
            throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Only Host, Co-host, or DJ can start a DJ Battle.');
        }
        if (auxState.has(code)) {
            throw new room_types_1.RoomHttpError(409, 'AUX_ACTIVE', 'End Pass the AUX before starting a DJ Battle.');
        }
        const body = req.body || {};
        const opponentId = String(body.opponentUserId || '');
        const rounds = [1, 3, 5].includes(Number(body.rounds)) ? Number(body.rounds) : 3;
        const opponent = await prisma_1.prisma.togetherRoomMember.findFirst({
            where: { roomCode: code, userId: opponentId, leftAt: null },
        });
        if (!opponent || opponent.userId === actor.userId) {
            throw new room_types_1.RoomHttpError(400, 'INVALID_OPPONENT', 'Select another active room member.');
        }
        const b = {
            id: crypto_1.default.randomUUID(),
            djAId: actor.userId,
            djAName: member.displayName,
            djBId: opponent.userId,
            djBName: opponent.displayName,
            rounds,
            currentRound: 1,
            votesA: new Set(),
            votesB: new Set(),
            scoreA: 0,
            scoreB: 0,
            status: 'ACTIVE',
        };
        battleState.set(code, b);
        return reply.send({
            battle: {
                id: b.id,
                djAId: b.djAId,
                djAName: b.djAName,
                djBId: b.djBId,
                djBName: b.djBName,
                rounds: b.rounds,
                currentRound: b.currentRound,
                votesA: 0,
                votesB: 0,
                scoreA: 0,
                scoreB: 0,
                status: b.status,
            },
        });
    });
    server.post('/v2/rooms/:code/battles/vote', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        const { actor } = await activeMember(req, reply, code);
        const b = battleState.get(code);
        if (!b || b.status !== 'ACTIVE')
            throw new room_types_1.RoomHttpError(404, 'NO_BATTLE', 'No active battle.');
        if (actor.userId === b.djAId || actor.userId === b.djBId) {
            throw new room_types_1.RoomHttpError(403, 'COMPETING_DJ', 'Competing DJs cannot vote.');
        }
        const side = String(req.body?.side || '').toUpperCase();
        if (side === 'A') {
            b.votesB.delete(actor.userId);
            b.votesA.add(actor.userId);
        }
        else if (side === 'B') {
            b.votesA.delete(actor.userId);
            b.votesB.add(actor.userId);
        }
        else {
            throw new room_types_1.RoomHttpError(400, 'INVALID_SIDE', 'Choose A or B.');
        }
        return reply.send({
            battle: {
                id: b.id,
                djAId: b.djAId,
                djAName: b.djAName,
                djBId: b.djBId,
                djBName: b.djBName,
                rounds: b.rounds,
                currentRound: b.currentRound,
                votesA: b.votesA.size,
                votesB: b.votesB.size,
                scoreA: b.scoreA,
                scoreB: b.scoreB,
                status: b.status,
            },
        });
    });
    server.post('/v2/rooms/:code/battles/cancel', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        const { member } = await activeMember(req, reply, code);
        if (!['HOST', 'CO_HOST'].includes(member.role)) {
            throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Only Host or Co-host can end the battle.');
        }
        battleState.delete(code);
        return reply.send({ battle: null });
    });
    server.get('/v2/discover', async (req, reply) => {
        const actor = await resolveActor(server, req, reply, false).catch(() => null);
        const q = req.query || {};
        const term = String(q.q || '').trim().slice(0, 100);
        const friends = q.scope === 'friends' && actor && !actor.isGuest ? await friendIds(actor.userId) : null;
        if (q.scope === 'nearby')
            return reply.send({ rooms: [], unavailable: 'Nearby requires location consent and a supported location service.' });
        if (q.scope === 'friends' && friends === null)
            return reply.send({ rooms: [] });
        const rooms = await prisma_1.prisma.togetherRoom.findMany({
            where: { isPrivate: false, state: 'ACTIVE', OR: [{ expiresAt: null }, { expiresAt: { gt: new Date() } }],
                ...(friends ? { hostId: { in: friends } } : {}),
                ...(term ? { name: { contains: term, mode: 'insensitive' } } : {}),
                ...(['dj', 'collab'].includes(q.mode) ? { mode: q.mode } : {}) },
            select: { code: true, name: true, coverUrl: true, mode: true, maxMembers: true, inviteMode: true, passwordHash: true, createdAt: true },
            orderBy: { createdAt: 'desc' }, take: 50,
        });
        const blocked = actor ? await prisma_1.prisma.togetherRoomBlock.findMany({ where: { userId: actor.userId, roomCode: { in: rooms.map(r => r.code) } }, select: { roomCode: true } }) : [];
        const denied = new Set(blocked.map(b => b.roomCode));
        const list = await Promise.all(rooms.filter(r => !denied.has(r.code)).map(async (r) => ({
            code: r.code, name: r.name, coverUrl: r.coverUrl, mode: r.mode, capacity: r.maxMembers,
            inviteMode: r.inviteMode, hasPassword: Boolean(r.passwordHash),
            count: await prisma_1.prisma.togetherRoomMember.count({ where: { roomCode: r.code, leftAt: null } }),
        })));
        return reply.send({ rooms: list });
    });
    server.get('/v2/preview/:code', async (req, reply) => {
        const code = String(req.params.code).toUpperCase();
        if (!/^[0-9A-HJKMNP-TV-Z]{6}$/.test(code))
            throw new room_types_1.RoomHttpError(400, 'INVALID_CODE', 'Invalid code.');
        const room = await prisma_1.prisma.togetherRoom.findUnique({ where: { code } });
        if (!room || room.state !== 'ACTIVE' || (room.expiresAt && room.expiresAt <= new Date()))
            throw new room_types_1.RoomHttpError(404, 'ROOM_NOT_FOUND', 'Room not available.');
        const actor = await resolveActor(server, req, reply, false).catch(() => null);
        if (actor && await prisma_1.prisma.togetherRoomBlock.findUnique({ where: { roomCode_userId: { roomCode: code, userId: actor.userId } } }))
            throw new room_types_1.RoomHttpError(403, 'BLOCKED', 'Room not available.');
        if (room.isPrivate)
            return reply.send({ code, name: 'Private room', visibility: 'PRIVATE', inviteMode: room.inviteMode, hasPassword: Boolean(room.passwordHash) });
        return reply.send({ code, name: room.name, coverUrl: room.coverUrl, mode: room.mode, visibility: 'PUBLIC', capacity: room.maxMembers,
            count: await prisma_1.prisma.togetherRoomMember.count({ where: { roomCode: code, leftAt: null } }), inviteMode: room.inviteMode, hasPassword: Boolean(room.passwordHash) });
    });
    server.get('/v2/social', async (req, reply) => {
        const actor = await account(req, reply);
        const id = actor.userId;
        const [friends, following, followers, incoming, outgoing] = await Promise.all([
            friendIds(id),
            prisma_1.prisma.togetherFollow.findMany({ where: { followerId: id }, take: 500 }),
            prisma_1.prisma.togetherFollow.findMany({ where: { followedId: id }, take: 500 }),
            prisma_1.prisma.togetherFriendship.findMany({ where: { receiverId: id, status: 'PENDING' }, take: 100 }),
            prisma_1.prisma.togetherFriendship.findMany({ where: { senderId: id, status: 'PENDING' }, take: 100 }),
        ]);
        const people = async (ids) => (await Promise.all(ids.map(publicUser))).filter(Boolean);
        const rooms = await prisma_1.prisma.togetherRoom.findMany({ where: { hostId: { in: friends }, isPrivate: false, state: 'ACTIVE', OR: [{ expiresAt: null }, { expiresAt: { gt: new Date() } }] }, select: { code: true, name: true, mode: true, coverUrl: true, hostId: true }, take: 20 });
        const blocks = await prisma_1.prisma.togetherRoomBlock.findMany({ where: { userId: id, roomCode: { in: rooms.map(r => r.code) } }, select: { roomCode: true } });
        const denied = new Set(blocks.map(b => b.roomCode));
        const publicRooms = await Promise.all(rooms.filter(r => !denied.has(r.code)).map(async (r) => ({ ...r, count: await prisma_1.prisma.togetherRoomMember.count({ where: { roomCode: r.code, leftAt: null } }) })));
        return reply.send({ rooms: publicRooms, friends: await people(friends), following: await people(following.map(x => x.followedId)),
            followers: await people(followers.map(x => x.followerId)), requests: await people(incoming.map(x => x.senderId)), outgoing: await people(outgoing.map(x => x.receiverId)) });
    });
    server.get('/v2/social/search', async (req, reply) => {
        const actor = await account(req, reply);
        const username = String(req.query?.q || '').trim().replace(/^@/, '').slice(0, 64);
        if (username.length < 2)
            return reply.send({ users: [] });
        // Exact username avoids broad enumeration of private accounts.
        const users = await prisma_1.prisma.user.findMany({ where: { username: { equals: username, mode: 'insensitive' }, id: { not: actor.userId },
                deletedAt: null, isGuest: false, preferences: { is: { profileVisibility: 'public' } } }, select: profileSelect, take: 5 });
        return reply.send({ users });
    });
    server.post('/v2/social/:id/:action', async (req, reply) => {
        const actor = await account(req, reply);
        const { id, action } = req.params;
        if (id === actor.userId || !(await publicUser(id)))
            throw new room_types_1.RoomHttpError(404, 'USER_NOT_FOUND', 'User unavailable.');
        const me = actor.userId;
        const both = { OR: [{ senderId: me, receiverId: id }, { senderId: id, receiverId: me }] };
        if (action === 'add') {
            const allowed = await prisma_1.prisma.userPreferences.findUnique({ where: { userId: id }, select: { profileVisibility: true, whoCanInvite: true } });
            if (!allowed || allowed.profileVisibility !== 'public' || allowed.whoCanInvite !== 'everyone')
                throw new room_types_1.RoomHttpError(403, 'PRIVATE_PROFILE', 'User does not accept requests.');
            const existing = await prisma_1.prisma.togetherFriendship.findFirst({ where: both });
            if (!existing)
                await prisma_1.prisma.togetherFriendship.upsert({ where: { senderId_receiverId: { senderId: me, receiverId: id } }, create: { senderId: me, receiverId: id }, update: {} });
        }
        else if (action === 'accept') {
            await prisma_1.prisma.togetherFriendship.updateMany({ where: { senderId: id, receiverId: me, status: 'PENDING' }, data: { status: 'ACCEPTED' } });
        }
        else if (action === 'decline') {
            await prisma_1.prisma.togetherFriendship.deleteMany({ where: { senderId: id, receiverId: me, status: 'PENDING' } });
        }
        else if (action === 'remove') {
            await prisma_1.prisma.togetherFriendship.deleteMany({ where: both });
        }
        else if (action === 'follow') {
            const allowed = await prisma_1.prisma.userPreferences.findUnique({ where: { userId: id }, select: { profileVisibility: true } });
            if (allowed?.profileVisibility !== 'public')
                throw new room_types_1.RoomHttpError(403, 'PRIVATE_PROFILE', 'Profile is private.');
            await prisma_1.prisma.togetherFollow.upsert({ where: { followerId_followedId: { followerId: me, followedId: id } }, create: { followerId: me, followedId: id }, update: {} });
        }
        else if (action === 'unfollow') {
            await prisma_1.prisma.togetherFollow.deleteMany({ where: { followerId: me, followedId: id } });
        }
        else
            throw new room_types_1.RoomHttpError(400, 'INVALID_ACTION', 'Unknown action.');
        return reply.send({ success: true });
    });
    server.get('/v2/social/:id/compatibility', async (req, reply) => {
        const actor = await account(req, reply);
        const targetId = String(req.params.id || '');
        if (!targetId || targetId === actor.userId || !(await publicUser(targetId))) {
            throw new room_types_1.RoomHttpError(404, 'USER_NOT_FOUND', 'User unavailable.');
        }
        const [mePrefs, otherPrefs, friends] = await Promise.all([
            prisma_1.prisma.userPreferences.findUnique({ where: { userId: actor.userId }, select: { preferredGenres: true, languages: true, favoriteArtists: true } }),
            prisma_1.prisma.userPreferences.findUnique({ where: { userId: targetId }, select: { preferredGenres: true, languages: true, favoriteArtists: true, profileVisibility: true } }),
            friendIds(actor.userId),
        ]);
        if (!otherPrefs || (otherPrefs.profileVisibility !== 'public' && !friends.includes(targetId))) {
            return reply.send({ available: false, reason: 'Compatibility requires public visibility or friendship.' });
        }
        const artistNames = (raw) => {
            if (!Array.isArray(raw))
                return [];
            return raw.map((a) => String(a?.name || a?.id || a || '').trim()).filter(Boolean);
        };
        const myArtists = artistNames(mePrefs?.favoriteArtists);
        const otherArtists = artistNames(otherPrefs?.favoriteArtists);
        const myGenres = mePrefs?.preferredGenres || [];
        const otherGenres = otherPrefs?.preferredGenres || [];
        const myLangs = mePrefs?.languages || [];
        const otherLangs = otherPrefs?.languages || [];
        if ((myArtists.length + myGenres.length + myLangs.length) === 0 || (otherArtists.length + otherGenres.length + otherLangs.length) === 0) {
            return reply.send({ available: false, reason: 'Not enough music preferences yet.' });
        }
        const intersect = (a, b) => {
            const setB = new Set(b.map((x) => x.toLowerCase()));
            return a.filter((x) => setB.has(x.toLowerCase()));
        };
        const unionSize = (a, b) => new Set([...a, ...b].map((x) => x.toLowerCase())).size || 1;
        const commonArtists = intersect(myArtists, otherArtists);
        const commonGenres = intersect(myGenres, otherGenres);
        const commonLanguages = intersect(myLangs, otherLangs);
        const artistRatio = commonArtists.length / unionSize(myArtists, otherArtists);
        const genreRatio = commonGenres.length / unionSize(myGenres, otherGenres);
        const langRatio = commonLanguages.length / unionSize(myLangs, otherLangs);
        const score = Math.round(Math.min(99, Math.max(12, (artistRatio * 0.5 + genreRatio * 0.35 + langRatio * 0.15) * 100)));
        return reply.send({
            available: true,
            score,
            commonArtists: commonArtists.slice(0, 8),
            commonGenres: commonGenres.slice(0, 6),
            commonLanguages: commonLanguages.slice(0, 4),
        });
    });
    server.post('/v2/rooms/:code/group-blend', async (req, reply) => {
        const code = String(req.params.code || '').toUpperCase();
        const { room, member } = await activeMember(req, reply, code);
        const body = req.body || {};
        const mixPreference = ['balanced', 'common_ground', 'explore'].includes(body.mixPreference)
            ? String(body.mixPreference)
            : 'balanced';
        const members = await prisma_1.prisma.togetherRoomMember.findMany({
            where: { roomCode: room.code, leftAt: null },
            select: { userId: true, displayName: true },
        });
        const prefs = await prisma_1.prisma.userPreferences.findMany({
            where: { userId: { in: members.map((m) => m.userId) } },
            select: { userId: true, preferredGenres: true, languages: true, favoriteArtists: true },
        });
        const genres = new Set();
        const artists = new Set();
        for (const p of prefs) {
            for (const g of p.preferredGenres || [])
                genres.add(g);
            if (Array.isArray(p.favoriteArtists)) {
                for (const a of p.favoriteArtists) {
                    const n = String(a?.name || '').trim();
                    if (n)
                        artists.add(n);
                }
            }
        }
        const artistList = [...artists].slice(0, 10);
        const genreList = [...genres].slice(0, 8);
        const matchedArtists = artistList.length > 0
            ? await prisma_1.prisma.artist.findMany({
                where: { name: { in: artistList, mode: 'insensitive' } },
                select: { id: true, name: true },
            })
            : [];
        const artistMap = new Map(matchedArtists.map((a) => [a.id, a.name]));
        const whereOr = [];
        if (matchedArtists.length > 0) {
            whereOr.push({ artistId: { in: matchedArtists.map((a) => a.id) } });
        }
        if (genreList.length > 0 && mixPreference !== 'common_ground') {
            whereOr.push({ genre: { in: genreList, mode: 'insensitive' } });
        }
        const rawTracks = await prisma_1.prisma.track.findMany({
            where: whereOr.length > 0 ? { OR: whereOr } : {},
            take: 30,
            orderBy: [{ isTrending: 'desc' }, { createdAt: 'desc' }],
        });
        const extraArtistIds = [...new Set(rawTracks.map((t) => t.artistId).filter((id) => !artistMap.has(id)))];
        if (extraArtistIds.length > 0) {
            const extraArtists = await prisma_1.prisma.artist.findMany({
                where: { id: { in: extraArtistIds } },
                select: { id: true, name: true },
            });
            for (const a of extraArtists)
                artistMap.set(a.id, a.name);
        }
        const tracks = rawTracks.slice(0, 15).map((tr) => ({
            id: tr.id,
            title: tr.title,
            artist: artistMap.get(tr.artistId) || 'Unknown Artist',
            album: '',
            coverUrl: tr.coverUrl || '',
            durationSeconds: tr.duration || 0,
            reason: mixPreference === 'common_ground'
                ? 'Shared room favorite'
                : mixPreference === 'explore'
                    ? 'Fresh pick for the group'
                    : (genreList.length > 0 ? `Shared interest in ${genreList[0]}` : 'Matches room taste'),
        }));
        return reply.send({
            mixPreference,
            contributorsCount: prefs.length || 1,
            requestedBy: member.displayName,
            tracks,
        });
    });
    server.get('/v2/parties', async (req, reply) => {
        const actor = await account(req, reply);
        const invitations = await prisma_1.prisma.togetherPartyInvite.findMany({ where: { userId: actor.userId, status: { not: 'DECLINED' } } });
        const parties = await prisma_1.prisma.togetherParty.findMany({ where: { OR: [{ hostId: actor.userId }, { id: { in: invitations.map(i => i.partyId) } }] }, orderBy: { startsAt: 'asc' }, take: 100 });
        return reply.send({ parties: await Promise.all(parties.map(async (p) => ({ ...p, roomCode: p.hostId === actor.userId || invitations.some(i => i.partyId === p.id && i.status === 'ACCEPTED') ? p.roomCode : null, host: await publicUser(p.hostId), isHost: p.hostId === actor.userId, rsvp: invitations.find(i => i.partyId === p.id)?.status ?? null }))) });
    });
    server.post('/v2/parties', async (req, reply) => {
        const actor = await account(req, reply);
        const body = req.body || {};
        const name = String(body.name || '').trim();
        const startsAt = new Date(String(body.startsAt || ''));
        const durationMinutes = Number(body.durationMinutes);
        if (!name || name.length > 100 || !['dj', 'collab'].includes(body.mode) || !Number.isInteger(durationMinutes) || durationMinutes < 30 || durationMinutes > 720 || !Number.isFinite(startsAt.getTime()) || startsAt <= new Date())
            throw new room_types_1.RoomHttpError(400, 'INVALID_PARTY', 'Check name, mode, start time and duration.');
        const party = await prisma_1.prisma.togetherParty.create({ data: { hostId: actor.userId, name, mode: body.mode, startsAt, durationMinutes } });
        return reply.status(201).send({ party });
    });
    server.post('/v2/parties/:id/:action', async (req, reply) => {
        const actor = await account(req, reply);
        const { id, action } = req.params;
        const party = await prisma_1.prisma.togetherParty.findUnique({ where: { id } });
        if (!party)
            throw new room_types_1.RoomHttpError(404, 'PARTY_NOT_FOUND', 'Party unavailable.');
        const body = req.body || {};
        if (action === 'accept' || action === 'decline') {
            if (party.status !== 'UPCOMING')
                throw new room_types_1.RoomHttpError(409, 'PARTY_ENDED', 'No longer upcoming.');
            const result = await prisma_1.prisma.togetherPartyInvite.updateMany({ where: { partyId: id, userId: actor.userId }, data: { status: action === 'accept' ? 'ACCEPTED' : 'DECLINED' } });
            if (!result.count)
                throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'No invitation.');
        }
        else {
            if (party.hostId !== actor.userId)
                throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Host only.');
            if (party.status !== 'UPCOMING')
                throw new room_types_1.RoomHttpError(409, 'PARTY_ENDED', 'No longer upcoming.');
            if (action === 'start') {
                if (party.startsAt.getTime() > Date.now())
                    throw new room_types_1.RoomHttpError(409, 'TOO_EARLY', 'The scheduled start time has not arrived.');
                const claimed = await prisma_1.prisma.togetherParty.updateMany({ where: { id, status: 'UPCOMING' }, data: { status: 'STARTING' } });
                if (!claimed.count)
                    throw new room_types_1.RoomHttpError(409, 'PARTY_STARTING', 'Party is already starting.');
                try {
                    const result = await room_session_service_1.RoomSessionService.createRoom(actor, { mode: party.mode, name: party.name, isPrivate: true, durationMinutes: party.durationMinutes, inviteMode: 'ANYONE', maxMembers: 12 });
                    await prisma_1.prisma.togetherParty.update({ where: { id }, data: { status: 'STARTED', roomCode: result.roomCode } });
                    return reply.send(result);
                }
                catch (err) {
                    // Do not retry automatically: room creation may already have committed.
                    throw err;
                }
            }
            else if (action === 'cancel')
                await prisma_1.prisma.togetherParty.updateMany({ where: { id, status: 'UPCOMING' }, data: { status: 'CANCELLED' } });
            else if (action === 'invite') {
                const target = String(body.userId || '');
                if (!(await friendIds(actor.userId)).includes(target))
                    throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', 'Friends only.');
                await prisma_1.prisma.togetherPartyInvite.upsert({ where: { partyId_userId: { partyId: id, userId: target } }, create: { partyId: id, userId: target }, update: {} });
            }
            else if (action === 'reschedule') {
                const startsAt = new Date(String(body.startsAt || ''));
                if (!Number.isFinite(startsAt.getTime()) || startsAt <= new Date())
                    throw new room_types_1.RoomHttpError(400, 'INVALID_PARTY', 'Choose a future time.');
                await prisma_1.prisma.togetherParty.updateMany({ where: { id, status: 'UPCOMING' }, data: { startsAt } });
            }
            else
                throw new room_types_1.RoomHttpError(400, 'INVALID_ACTION', 'Unknown action.');
        }
        return reply.send({ success: true });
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
