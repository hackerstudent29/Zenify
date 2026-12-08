"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.generateAccessToken = generateAccessToken;
exports.generateRefreshToken = generateRefreshToken;
function generateAccessToken(server, payload) {
    return server.jwt.sign(payload, { expiresIn: '1h' });
}
const crypto_1 = __importDefault(require("crypto"));
function generateRefreshToken(server, payload) {
    // Generate a secure random token
    return crypto_1.default.randomBytes(40).toString('hex');
}
