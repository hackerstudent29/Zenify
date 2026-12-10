"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.config = void 0;
const dotenv_1 = __importDefault(require("dotenv"));
const path_1 = __importDefault(require("path"));
const fs_1 = __importDefault(require("fs"));
const zod_1 = require("zod");
const backendEnv = path_1.default.resolve(__dirname, '../../.env');
if (fs_1.default.existsSync(backendEnv)) {
    dotenv_1.default.config({ path: backendEnv });
}
else {
    dotenv_1.default.config();
}
const envSchema = zod_1.z.object({
    PORT: zod_1.z.coerce.number().default(3000),
    DATABASE_URL: zod_1.z.string(),
    JWT_SECRET: zod_1.z.string().min(1, 'JWT_SECRET is required'),
    REFRESH_TOKEN_SECRET: zod_1.z.string().min(1, 'REFRESH_TOKEN_SECRET is required'),
    GOOGLE_CLIENT_ID: zod_1.z.string(),
    GOOGLE_CLIENT_SECRET: zod_1.z.string(),
    REDIS_URL: zod_1.z.string().optional(),
    CLOUDINARY_CLOUD_NAME: zod_1.z.string().optional(),
    CLOUDINARY_API_KEY: zod_1.z.string().optional(),
    CLOUDINARY_API_SECRET: zod_1.z.string().optional(),
    NODE_ENV: zod_1.z.enum(['development', 'production', 'test']).default((process.env.HEROKU_APP_ID || process.env.RAILWAY_ENVIRONMENT_NAME) ? 'production' : 'development'),
    ZENWALLET_API_KEY: zod_1.z.string().optional(),
    ZENWALLET_PUBLIC_KEY: zod_1.z.string().optional(),
    ZENWALLET_MERCHANT_ID: zod_1.z.string().optional(),
    ZENWALLET_MERCHANT_JWT: zod_1.z.string().optional(), // JWT token from ZenPay merchant login
    ZENWALLET_BASE_URL: zod_1.z.string().default('http://localhost:4000/v1'),
    ZENWALLET_WEBHOOK_SECRET: zod_1.z.string().optional(),
    FRONTEND_URL: zod_1.z.string().default('http://localhost:3001'),
    ADMIN_EMAIL: zod_1.z.string().optional(),
    SMTP_HOST: zod_1.z.string().default('smtp.gmail.com'),
    SMTP_PORT: zod_1.z.coerce.number().default(587),
    SMTP_USER: zod_1.z.string(),
    SMTP_PASS: zod_1.z.string(),
    SUPABASE_URL: zod_1.z.string().optional(),
    SUPABASE_ANON_KEY: zod_1.z.string().optional(),
    VERCEL_AI_KEY: zod_1.z.string().optional(),
    NVIDIA_API_KEY: zod_1.z.string().optional(),
    R2_ACCESS_KEY_ID: zod_1.z.string().optional(),
    R2_SECRET_ACCESS_KEY: zod_1.z.string().optional(),
    R2_ENDPOINT: zod_1.z.string().optional(),
    R2_BUCKET_NAME: zod_1.z.string().optional(),
    R2_PUBLIC_DOMAIN: zod_1.z.string().optional(),
    BREVO_API_KEY: zod_1.z.string().optional(),
    BREVO_FROM_EMAIL: zod_1.z.string().optional().default('onboarding@brevo.com'),
    REPLICATE_API_TOKEN: zod_1.z.string().optional(),
    HAPPI_API_KEY: zod_1.z.string().optional(),
    QUICKLRC_API_KEY: zod_1.z.string().optional(),
    AI_GATEWAY_API_KEY: zod_1.z.string().optional(),
    AI_GATEWAY_MODEL: zod_1.z.string().optional().default('openai/gpt-4o-mini'),
    DEEPGRAM_API_KEY: zod_1.z.string().optional(),
    BETTER_LYRICS_API_KEY: zod_1.z.string().optional(),
    TIDAL_CLIENT_ID: zod_1.z.string().optional(),
    TIDAL_CLIENT_SECRET: zod_1.z.string().optional(),
    APIFY_API_TOKEN: zod_1.z.string().optional(),
    FEATURE_TOGETHER: zod_1.z.string().optional().default('true').transform(v => v === 'true' || v === '1'),
    FEATURE_FOLLOW: zod_1.z.string().optional().default('true').transform(v => v === 'true' || v === '1'),
    FEATURE_DAY_MIX: zod_1.z.string().optional().default('true').transform(v => v === 'true' || v === '1'),
    FEATURE_BLEND: zod_1.z.string().optional().default('true').transform(v => v === 'true' || v === '1'),
    ALLOW_DEV_OTP: zod_1.z.string().optional().default('false'),
});
const _env = envSchema.safeParse(process.env);
if (!_env.success) {
    console.error('❌ Invalid environment variables:', _env.error.format());
    throw new Error('Invalid environment variables');
}
exports.config = _env.data;
if (exports.config.NODE_ENV === 'production' && exports.config.ALLOW_DEV_OTP === 'true') {
    throw new Error('FATAL SECURITY VIOLATION: ALLOW_DEV_OTP must be false in production environments');
}
