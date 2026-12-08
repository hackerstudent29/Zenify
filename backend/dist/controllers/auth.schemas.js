"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.upgradeGuestSchema = exports.otpVerifySchema = exports.otpRequestSchema = exports.googleLoginSchema = exports.updatePasswordSchema = exports.loginSchema = exports.registerSchema = void 0;
const zod_1 = require("zod");
exports.registerSchema = zod_1.z.object({
    email: zod_1.z.string().email(),
    password: zod_1.z.string().min(8),
    role: zod_1.z.enum(['ADMIN', 'LISTENER']).optional(),
});
exports.loginSchema = zod_1.z.object({
    email: zod_1.z.string().email(),
    password: zod_1.z.string(),
});
exports.updatePasswordSchema = zod_1.z.object({
    oldPassword: zod_1.z.string().optional(),
    newPassword: zod_1.z.string().min(8),
    otp: zod_1.z.string().optional(),
});
exports.googleLoginSchema = zod_1.z.object({
    code: zod_1.z.string().optional(),
    idToken: zod_1.z.string().optional(),
    deviceId: zod_1.z.string().optional(),
    deviceName: zod_1.z.string().optional(),
    platform: zod_1.z.string().optional(),
    appVersion: zod_1.z.string().optional(),
}).refine(data => !!(data.code || data.idToken), {
    message: "Either 'code' or 'idToken' must be provided",
});
exports.otpRequestSchema = zod_1.z.object({
    email: zod_1.z.string().email(),
});
exports.otpVerifySchema = zod_1.z.object({
    email: zod_1.z.string().email(),
    code: zod_1.z.string().min(6).max(6),
    deviceId: zod_1.z.string().optional(),
    deviceName: zod_1.z.string().optional(),
    platform: zod_1.z.string().optional(),
    appVersion: zod_1.z.string().optional(),
});
exports.upgradeGuestSchema = zod_1.z.object({
    guestId: zod_1.z.string().optional(),
    guestToken: zod_1.z.string().optional(),
});
