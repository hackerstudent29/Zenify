"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.enqueueHomeShelvesBuild = enqueueHomeShelvesBuild;
const bullmq_1 = require("bullmq");
const ioredis_1 = __importDefault(require("ioredis"));
const env_1 = require("../config/env");
const REDIS_HOST_URL = env_1.config.REDIS_URL;
let redisConnection = null;
let homeShelvesQueue = null;
const isProd = process.env.NODE_ENV === 'production' || !!process.env.HEROKU_APP_ID || !!process.env.RAILWAY_ENVIRONMENT_NAME;
const isLocalhostRedis = REDIS_HOST_URL ? (REDIS_HOST_URL.includes('127.0.0.1') || REDIS_HOST_URL.includes('localhost')) : true;
const shouldUseRedis = !!REDIS_HOST_URL && !(isProd && isLocalhostRedis);
if (shouldUseRedis) {
    try {
        redisConnection = new ioredis_1.default(REDIS_HOST_URL, {
            maxRetriesPerRequest: null,
            enableReadyCheck: false,
            retryStrategy: (times) => {
                if (times > 3) {
                    redisConnection = null;
                    return null;
                }
                return Math.min(times * 100, 2000);
            }
        });
        redisConnection.on('error', () => {
            // Suppress connection errors
        });
        homeShelvesQueue = new bullmq_1.Queue('home-shelves', {
            connection: redisConnection,
            defaultJobOptions: {
                removeOnComplete: 100,
                removeOnFail: 50,
                attempts: 2,
                backoff: { type: 'exponential', delay: 2000 }
            }
        });
        console.log('[HomeShelvesQueue] BullMQ "home-shelves" queue initialized.');
    }
    catch (err) {
        console.warn('[HomeShelvesQueue] Failed to initialize BullMQ. Falling back to inline tasks:', err.message);
    }
}
// In-memory debouncer: max 1 build per user per 30 minutes (1800s)
const lastUserBuildTimes = new Map();
async function enqueueHomeShelvesBuild(userId, isHighPriority = false) {
    if (!userId)
        return;
    const now = Date.now();
    const lastBuild = lastUserBuildTimes.get(userId) || 0;
    const thirtyMinMs = 30 * 60 * 1000;
    // Debounce check: if not high priority and was built in the last 30 minutes, skip
    if (!isHighPriority && now - lastBuild < thirtyMinMs) {
        return;
    }
    lastUserBuildTimes.set(userId, now);
    if (homeShelvesQueue && redisConnection && redisConnection.status === 'ready') {
        try {
            await homeShelvesQueue.add(`build-shelves-${userId}`, { userId, isHighPriority }, { priority: isHighPriority ? 1 : 10 });
            return;
        }
        catch (err) {
            console.warn('[HomeShelvesQueue] Failed to add BullMQ job, running inline:', err.message);
        }
    }
    // Detached inline task if Redis queue is unavailable
    Promise.resolve().then(() => __importStar(require('./home-shelves.worker.js'))).then(({ buildUserShelves }) => {
        buildUserShelves(userId).catch(err => {
            console.warn(`[HomeShelvesWorker] Inline build failed for ${userId}:`, err.message);
        });
    }).catch(() => { });
}
