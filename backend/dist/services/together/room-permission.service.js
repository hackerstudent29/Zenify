"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.RoomPermissionService = void 0;
const crypto_1 = __importDefault(require("crypto"));
const room_types_1 = require("./room-types");
class RoomPermissionService {
    /**
     * Computes whether `member` holds `permission` inside `room`.
     */
    static can(room, member, permission) {
        if (!member)
            return false;
        const role = member.userId === room.hostId ? 'HOST' : (0, room_types_1.normalizeRole)(member.role);
        if (role === 'HOST')
            return true;
        const mode = (0, room_types_1.normalizeRoomMode)(room.mode);
        const isCoHost = role === 'CO_HOST';
        const isMod = role === 'MODERATOR';
        const isDj = role === 'DJ';
        const isMember = role === 'MEMBER';
        switch (permission) {
            case 'TRANSFER_HOST':
            case 'CLOSE_ROOM':
                return false; // Host only
            case 'EDIT_CONFIG':
            case 'MANAGE_ROLES':
                return isCoHost;
            case 'KICK_BAN':
            case 'MODERATE_CHAT':
            case 'APPROVE_JOIN':
            case 'REVIEW_REQUESTS':
            case 'PIN_ANNOUNCEMENT':
                return isCoHost || isMod;
            case 'PLAY_PAUSE':
            case 'SEEK':
            case 'REORDER_QUEUE':
            case 'REMOVE_QUEUE':
                if (isCoHost || isDj)
                    return true;
                if (mode === 'collab') {
                    return isMod || isMember || role === 'LISTENER';
                }
                return false;
            case 'ADD_QUEUE':
                if (room.queueLocked && !isCoHost && !isMod && !isDj)
                    return false;
                if (isCoHost || isMod || isDj)
                    return true;
                return mode === 'collab' || room.allowListenersAddQueue;
            case 'SKIP':
                if (isCoHost || isMod || isDj)
                    return true;
                return mode === 'collab' || room.allowListenersSkip;
            default:
                return false;
        }
    }
    /**
     * Strict rank guard: nobody may change roles/kick/block someone with equal or higher rank.
     */
    static canActOnTarget(room, actor, target) {
        if (actor.userId === target.userId)
            return false;
        const actorRole = actor.userId === room.hostId ? 'HOST' : (0, room_types_1.normalizeRole)(actor.role);
        const targetRole = target.userId === room.hostId ? 'HOST' : (0, room_types_1.normalizeRole)(target.role);
        if (targetRole === 'HOST')
            return false;
        return room_types_1.ROLE_RANK[actorRole] > room_types_1.ROLE_RANK[targetRole];
    }
    static requirePermission(room, member, permission) {
        if (!this.can(room, member, permission)) {
            throw new room_types_1.RoomHttpError(403, 'FORBIDDEN', `Missing permission: ${permission}`);
        }
    }
    /**
     * Sanitizes user-supplied text (names, descriptions, chat, notes, announcements) against control chars/HTML/script tags.
     */
    static sanitizeText(input, maxLength) {
        if (typeof input !== 'string')
            return '';
        return input
            .replace(/<[^>]*>/g, '')
            .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '')
            .trim()
            .slice(0, maxLength);
    }
    static validateSafeUrl(input) {
        if (!input)
            return null;
        const trimmed = input.trim();
        if (!trimmed)
            return null;
        if (trimmed.startsWith('/'))
            return trimmed;
        try {
            const parsed = new URL(trimmed);
            if (parsed.protocol === 'https:' || parsed.protocol === 'http:') {
                return trimmed;
            }
        }
        catch {
            return null;
        }
        return null;
    }
    static validateHexColor(input) {
        if (!input)
            return null;
        const trimmed = input.trim();
        return /^#[0-9a-fA-F]{6}$/.test(trimmed) ? trimmed.toUpperCase() : null;
    }
    /**
     * Scrypt password hashing + constant-time verification (no native dependency edge cases).
     */
    static async hashPassword(password) {
        const salt = crypto_1.default.randomBytes(16).toString('hex');
        const derived = await new Promise((resolve, reject) => {
            crypto_1.default.scrypt(password, salt, 64, (err, key) => (err ? reject(err) : resolve(key)));
        });
        return `scrypt$${salt}$${derived.toString('hex')}`;
    }
    static async verifyPassword(password, storedHash) {
        if (!storedHash || !password)
            return false;
        const parts = storedHash.split('$');
        if (parts.length !== 3 || parts[0] !== 'scrypt')
            return false;
        const [, salt, expectedHex] = parts;
        const expected = Buffer.from(expectedHex, 'hex');
        const derived = await new Promise((resolve, reject) => {
            crypto_1.default.scrypt(password, salt, expected.length, (err, key) => (err ? reject(err) : resolve(key)));
        });
        return expected.length === derived.length && crypto_1.default.timingSafeEqual(expected, derived);
    }
}
exports.RoomPermissionService = RoomPermissionService;
