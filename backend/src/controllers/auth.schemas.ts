import { z } from 'zod';

export const passwordPolicySchema = z
    .string()
    .min(8, 'Password must be at least 8 characters')
    .max(20, 'Password must be at most 20 characters')
    .regex(/[A-Z]/, 'Password must include at least one uppercase letter')
    .regex(/[a-z]/, 'Password must include at least one lowercase letter')
    .regex(/[0-9]/, 'Password must include at least one number')
    .regex(/[^A-Za-z0-9\s]/, 'Password must include at least one special character')
    .refine((val) => !/\s/.test(val), 'Password cannot contain spaces');

export const registerSchema = z.object({
    email: z.string().email(),
    password: passwordPolicySchema,
    name: z.string().max(80).optional(),
    role: z.enum(['ADMIN', 'LISTENER']).optional(),
});

export const loginSchema = z.object({
    email: z.string().email(),
    password: z.string().min(1, 'Password is required'),
});

export const updatePasswordSchema = z.object({
    oldPassword: z.string().optional(),
    newPassword: passwordPolicySchema,
    otp: z.string().optional(),
});

export const forgotPasswordSchema = z.object({
    email: z.string().email(),
});

export const resetPasswordSchema = z.object({
    email: z.string().email(),
    otp: z.string().min(6).max(6).optional(),
    code: z.string().min(6).max(6).optional(),
    password: passwordPolicySchema,
}).refine((d) => !!(d.otp || d.code), {
    message: 'Verification code is required',
});

export const googleLoginSchema = z.object({
    code: z.string().optional(),
    idToken: z.string().optional(),
    deviceId: z.string().optional(),
    deviceName: z.string().optional(),
    platform: z.string().optional(),
    appVersion: z.string().optional(),
}).refine(data => !!(data.code || data.idToken), {
    message: "Either 'code' or 'idToken' must be provided",
});

export const otpRequestSchema = z.object({
    email: z.string().email(),
});

export const otpVerifySchema = z.object({
    email: z.string().email(),
    code: z.string().min(6).max(6),
    deviceId: z.string().optional(),
    deviceName: z.string().optional(),
    platform: z.string().optional(),
    appVersion: z.string().optional(),
});

export const upgradeGuestSchema = z.object({
    guestId: z.string().optional(),
    guestToken: z.string().optional(),
});

export type RegisterInput = z.infer<typeof registerSchema>;
export type LoginInput = z.infer<typeof loginSchema>;
export type UpdatePasswordInput = z.infer<typeof updatePasswordSchema>;
export type GoogleLoginInput = z.infer<typeof googleLoginSchema>;
export type OtpRequestInput = z.infer<typeof otpRequestSchema>;
export type OtpVerifyInput = z.infer<typeof otpVerifySchema>;
export type UpgradeGuestInput = z.infer<typeof upgradeGuestSchema>;
