"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.CODE_RE = exports.TOKEN_RE = void 0;
exports.newToken = newToken;
exports.newInviteCode = newInviteCode;
const node_crypto_1 = require("node:crypto");
/** 128-bit unguessable token, URL-safe. Replaces Math.random-based tokens. */
function newToken(bytes = 16) {
    return (0, node_crypto_1.randomBytes)(bytes).toString('base64url');
}
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I
/** Short human-friendly invite code from a CSPRNG (10 chars ~ 50 bits). */
function newInviteCode(len = 10) {
    let out = '';
    for (let i = 0; i < len; i++)
        out += CODE_ALPHABET[(0, node_crypto_1.randomInt)(CODE_ALPHABET.length)];
    return out;
}
exports.TOKEN_RE = /^[A-Za-z0-9_-]{16,64}$/;
exports.CODE_RE = /^[A-HJ-NP-Z2-9]{10}$/;
