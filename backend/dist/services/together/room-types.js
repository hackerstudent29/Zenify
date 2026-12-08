"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.ROLE_RANK = exports.RoomHttpError = void 0;
exports.normalizeRole = normalizeRole;
exports.normalizeInviteMode = normalizeInviteMode;
exports.normalizeRequestMode = normalizeRequestMode;
exports.normalizeRoomMode = normalizeRoomMode;
class RoomHttpError extends Error {
    status;
    code;
    extra;
    constructor(status, code, message, extra) {
        super(message);
        this.status = status;
        this.code = code;
        this.extra = extra;
    }
}
exports.RoomHttpError = RoomHttpError;
exports.ROLE_RANK = {
    LISTENER: 0,
    MEMBER: 1,
    DJ: 2,
    MODERATOR: 2,
    CO_HOST: 3,
    HOST: 4,
};
function normalizeRole(raw) {
    const upper = (raw || '').trim().toUpperCase().replace(/-/g, '_');
    if (upper === 'HOST' || upper === 'OWNER')
        return 'HOST';
    if (upper === 'CO_HOST' || upper === 'COHOST')
        return 'CO_HOST';
    if (upper === 'DJ')
        return 'DJ';
    if (upper === 'MODERATOR' || upper === 'MOD')
        return 'MODERATOR';
    if (upper === 'MEMBER')
        return 'MEMBER';
    return 'LISTENER';
}
function normalizeInviteMode(raw) {
    const u = (raw || '').trim().toUpperCase();
    if (u === 'APPROVAL' || u === 'ASK_TO_JOIN')
        return 'APPROVAL';
    if (u === 'INVITE_ONLY' || u === 'INVITE')
        return 'INVITE_ONLY';
    if (u === 'OPEN')
        return 'OPEN';
    return 'ANYONE';
}
function normalizeRequestMode(raw) {
    const u = (raw || '').trim().toUpperCase();
    if (u === 'APPROVAL')
        return 'APPROVAL';
    if (u === 'LIMITED')
        return 'LIMITED';
    if (u === 'AUTO')
        return 'AUTO';
    if (u === 'HOST_ONLY')
        return 'HOST_ONLY';
    return 'ANYONE';
}
function normalizeRoomMode(raw) {
    return (raw || '').trim().toLowerCase() === 'dj' ? 'dj' : 'collab';
}
