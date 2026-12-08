"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.TogetherRoomService = void 0;
const crypto_1 = __importDefault(require("crypto"));
const cache_1 = require("../utils/cache");
const CROCKFORD_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
// In-memory fallback / mirror for low latency WebSocket operations
const activeRooms = new Map();
const activeTickets = new Map();
function generateCrockfordCode(length = 6) {
    let result = '';
    const alphabetLen = CROCKFORD_ALPHABET.length;
    // Use rejection sampling to eliminate modulo bias
    const limit = Math.floor(256 / alphabetLen) * alphabetLen;
    while (result.length < length) {
        const bytes = crypto_1.default.randomBytes(length);
        for (let i = 0; i < bytes.length && result.length < length; i++) {
            if (bytes[i] < limit) {
                result += CROCKFORD_ALPHABET[bytes[i] % alphabetLen];
            }
        }
    }
    return result;
}
class TogetherRoomService {
    /**
     * Generates a 6-character Crockford code that is currently unique
     */
    static async generateUniqueCode() {
        for (let attempts = 0; attempts < 10; attempts++) {
            const code = generateCrockfordCode(6);
            const existing = await this.getRoom(code);
            if (!existing)
                return code;
        }
        return generateCrockfordCode(7);
    }
    /**
     * Creates a single-use ticket for WebSocket authentication (valid for 60s)
     */
    static async mintTicket(roomCode, user, role) {
        const ticketId = crypto_1.default.randomUUID();
        const ticketData = {
            ticket: ticketId,
            userId: user.id,
            username: user.name || 'Listener',
            avatar: user.image,
            role,
            roomCode,
            expiresAt: Date.now() + 60_000,
        };
        activeTickets.set(ticketId, ticketData);
        await (0, cache_1.setCacheVal)(`together:ticket:${ticketId}`, ticketData, 60);
        return ticketId;
    }
    /**
     * Consumes a single-use ticket
     */
    static async verifyAndConsumeTicket(ticketId) {
        // Check in-memory first
        let ticket = activeTickets.get(ticketId);
        if (!ticket) {
            ticket = await (0, cache_1.getCacheVal)(`together:ticket:${ticketId}`);
        }
        if (!ticket)
            return null;
        // Delete single-use ticket from memory and cache
        activeTickets.delete(ticketId);
        await (0, cache_1.setCacheVal)(`together:ticket:${ticketId}`, null, 1);
        if (Date.now() > ticket.expiresAt) {
            return null;
        }
        return ticket;
    }
    /**
     * Create a new Listen Together room
     */
    static async createRoom(user, options = {}) {
        const roomCode = await this.generateUniqueCode();
        const roomState = {
            roomCode,
            hostId: user.id,
            mode: options.mode || 'dj',
            settings: {
                requiresApproval: options.requiresApproval ?? false,
                guestCanQueue: options.guestCanQueue ?? true,
                guestCanChat: options.guestCanChat ?? true,
            },
            members: [
                {
                    userId: user.id,
                    username: user.name || 'Host',
                    avatar: user.image,
                    role: 'host',
                    joinedAt: Date.now(),
                    lastPing: Date.now(),
                    isPlaying: false,
                    bufferReady: false,
                    offsetMs: 0,
                },
            ],
            queue: [],
            player: {
                trackId: null,
                track: null,
                state: 'idle',
                positionSec: 0,
                startedAtServerMs: 0,
            },
            chat: [],
            skipVotes: [],
            reactions: { '❤️': 0, '🔥': 0, '👏': 0, '😭': 0 },
            seq: 1,
            createdAt: Date.now(),
        };
        activeRooms.set(roomCode, roomState);
        await (0, cache_1.setCacheVal)(`together:room:${roomCode}`, roomState, 43200); // 12 hours TTL
        const ticket = await this.mintTicket(roomCode, user, 'host');
        return { room: roomState, ticket };
    }
    /**
     * Get room state by room code
     */
    static async getRoom(code) {
        const normalized = code.trim().toUpperCase();
        let room = activeRooms.get(normalized);
        if (!room) {
            room = await (0, cache_1.getCacheVal)(`together:room:${normalized}`);
            if (room) {
                activeRooms.set(normalized, room);
            }
        }
        if (room) {
            if (!room.skipVotes)
                room.skipVotes = [];
            if (!room.reactions)
                room.reactions = { '❤️': 0, '🔥': 0, '👏': 0, '😭': 0 };
            if (!room.seq)
                room.seq = 1;
        }
        return room || null;
    }
    /**
     * Persist room state (increments sequence number for gap detection)
     */
    static async saveRoom(room) {
        room.seq = (room.seq || 0) + 1;
        activeRooms.set(room.roomCode, room);
        await (0, cache_1.setCacheVal)(`together:room:${room.roomCode}`, room, 43200);
    }
    /**
     * Join an existing room
     */
    static async joinRoom(code, user) {
        const room = await this.getRoom(code);
        if (!room) {
            throw new Error('Room not found or session has expired');
        }
        const isHost = room.hostId === user.id;
        const role = isHost ? 'host' : 'listener';
        // Check if member already in list
        const existingIdx = room.members.findIndex((m) => m.userId === user.id);
        if (existingIdx >= 0) {
            room.members[existingIdx].lastPing = Date.now();
            room.members[existingIdx].username = user.name || room.members[existingIdx].username;
            room.members[existingIdx].avatar = user.image || room.members[existingIdx].avatar;
        }
        else {
            room.members.push({
                userId: user.id,
                username: user.name || `Listener-${room.members.length + 1}`,
                avatar: user.image,
                role,
                joinedAt: Date.now(),
                lastPing: Date.now(),
                isPlaying: false,
                bufferReady: false,
                offsetMs: 0,
            });
        }
        await this.saveRoom(room);
        const ticket = await this.mintTicket(room.roomCode, user, role);
        return { room, ticket };
    }
    /**
     * Remove member from room
     */
    static async removeMember(code, userId) {
        const room = await this.getRoom(code);
        if (!room)
            return null;
        room.members = room.members.filter((m) => m.userId !== userId);
        // If host left and there are other members, promote the earliest joined listener
        if (room.hostId === userId && room.members.length > 0) {
            room.hostId = room.members[0].userId;
            room.members[0].role = 'host';
        }
        await this.saveRoom(room);
        return room;
    }
    /**
     * Update room settings (host only)
     */
    static async updateSettings(code, userId, settings) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        if (room.hostId !== userId)
            throw new Error('Only the session host can update settings');
        if (settings.mode)
            room.mode = settings.mode;
        if (settings.requiresApproval !== undefined)
            room.settings.requiresApproval = settings.requiresApproval;
        if (settings.guestCanQueue !== undefined)
            room.settings.guestCanQueue = settings.guestCanQueue;
        if (settings.guestCanChat !== undefined)
            room.settings.guestCanChat = settings.guestCanChat;
        await this.saveRoom(room);
        return room;
    }
    /**
     * Transfer host role
     */
    static async transferHost(code, currentHostId, newHostId) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        if (room.hostId !== currentHostId)
            throw new Error('Only the host can transfer control');
        const target = room.members.find((m) => m.userId === newHostId);
        if (!target)
            throw new Error('Target user is not in the room');
        room.hostId = newHostId;
        target.role = 'host';
        const oldHost = room.members.find((m) => m.userId === currentHostId);
        if (oldHost)
            oldHost.role = 'listener';
        await this.saveRoom(room);
        return room;
    }
    /**
     * Add a track to room queue with Fair Queue limits and duplicate protection
     */
    static async addQueueItem(code, track, addedByUser) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        // 1. Fair queue per-user cap (non-hosts max 3 tracks queued)
        const userCount = room.queue.filter((q) => q.addedByUserId === addedByUser.id).length;
        if (userCount >= 3 && room.hostId !== addedByUser.id) {
            throw new Error('Queue limit reached (max 3 tracks per listener)');
        }
        // 2. Duplicate prevention (check current song & queue)
        const trackId = track.id || track.videoId;
        if (room.player.trackId === trackId || room.queue.some((q) => q.trackId === trackId)) {
            throw new Error('This track is already playing or in queue');
        }
        const item = {
            id: crypto_1.default.randomUUID(),
            trackId,
            track,
            addedByUserId: addedByUser.id,
            addedByName: addedByUser.name,
            addedAt: Date.now(),
        };
        room.queue.push(item);
        await this.saveRoom(room);
        return { room, item };
    }
    /**
     * Cast a vote to skip the current track
     */
    static async voteSkip(code, userId) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        if (!room.skipVotes)
            room.skipVotes = [];
        if (!room.skipVotes.includes(userId)) {
            room.skipVotes.push(userId);
        }
        const totalListeners = Math.max(1, room.members.length);
        const needed = Math.max(1, Math.ceil(totalListeners * 0.5));
        let skipped = false;
        if (room.skipVotes.length >= needed && room.queue.length > 0) {
            const nextItem = room.queue.shift();
            room.player = {
                trackId: nextItem.trackId,
                track: nextItem.track,
                state: 'playing',
                positionSec: 0,
                startedAtServerMs: Date.now() + 1500, // 1.5s barrier for synchronized start
            };
            room.skipVotes = [];
            skipped = true;
        }
        await this.saveRoom(room);
        return { room, skipped, votes: room.skipVotes.length, needed };
    }
    /**
     * Remove a track from room queue
     */
    static async removeQueueItem(code, itemId) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        room.queue = room.queue.filter((q) => q.id !== itemId);
        await this.saveRoom(room);
        return room;
    }
    /**
     * Reorder room queue
     */
    static async reorderQueue(code, startIndex, endIndex) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        const [moved] = room.queue.splice(startIndex, 1);
        if (moved) {
            room.queue.splice(endIndex, 0, moved);
        }
        await this.saveRoom(room);
        return room;
    }
    /**
     * Add chat message (retains last 50)
     */
    static async addChatMessage(code, message) {
        const room = await this.getRoom(code);
        if (!room)
            throw new Error('Room not found');
        const chatItem = {
            id: crypto_1.default.randomUUID(),
            userId: message.userId,
            username: message.username,
            avatar: message.avatar,
            text: message.text.slice(0, 300), // sanitize length
            timestamp: Date.now(),
        };
        room.chat.push(chatItem);
        if (room.chat.length > 50) {
            room.chat = room.chat.slice(-50);
        }
        await this.saveRoom(room);
        return { room, chatItem };
    }
    /**
     * Close a room completely
     */
    static async closeRoom(code, hostId) {
        const room = await this.getRoom(code);
        if (!room)
            return true;
        if (room.hostId !== hostId)
            throw new Error('Only the host can close the session');
        activeRooms.delete(code);
        await (0, cache_1.setCacheVal)(`together:room:${code}`, null, 1);
        return true;
    }
}
exports.TogetherRoomService = TogetherRoomService;
