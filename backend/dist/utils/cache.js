"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.getCacheVal = getCacheVal;
exports.setCacheVal = setCacheVal;
exports.invalidateCache = invalidateCache;
exports.flushAllCaches = flushAllCaches;
const ioredis_1 = __importDefault(require("ioredis"));
const env_1 = require("../config/env");
const REDIS_HOST_URL = env_1.config.REDIS_URL;
let redisClient = null;
const localMemoryCache = new Map();
const isProd = process.env.NODE_ENV === 'production' || !!process.env.HEROKU_APP_ID || !!process.env.RAILWAY_ENVIRONMENT_NAME;
const isLocalhostRedis = REDIS_HOST_URL ? (REDIS_HOST_URL.includes('127.0.0.1') || REDIS_HOST_URL.includes('localhost')) : true;
const shouldUseRedis = !!REDIS_HOST_URL && !(isProd && isLocalhostRedis);
if (shouldUseRedis) {
    try {
        redisClient = new ioredis_1.default(REDIS_HOST_URL, {
            maxRetriesPerRequest: null,
            enableReadyCheck: false,
            retryStrategy: (times) => {
                if (times > 3) {
                    console.warn('[Cache] Redis is down. Falling back to local in-memory caching.');
                    redisClient = null;
                    return null;
                }
                return Math.min(times * 100, 2000);
            }
        });
        redisClient.on('error', (err) => {
            // Suppress spam logs
        });
        console.log('[Cache] Redis Cache initialized.');
    }
    catch (e) {
        console.warn('[Cache] Redis Cache failed to initialize. Falling back to local in-memory caching:', e.message);
    }
}
else {
    console.log('[Cache] No remote REDIS_URL provided for production. Using local in-memory caching.');
}
/**
 * Fetches a parsed JSON value from cache.
 * @param key Unique key
 */
async function getCacheVal(key) {
    if (redisClient && redisClient.status === 'ready') {
        try {
            const val = await redisClient.get(key);
            return val ? JSON.parse(val) : null;
        }
        catch (err) {
            console.warn('[Cache] Redis get failed for key:', key, err.message);
        }
    }
    // Local Memory Fallback
    const entry = localMemoryCache.get(key);
    if (!entry)
        return null;
    if (Date.now() > entry.expiresAt) {
        localMemoryCache.delete(key);
        return null;
    }
    return entry.data;
}
/**
 * Sets a value in cache.
 * @param key Unique key
 * @param data Payload to store
 * @param ttlSeconds TTL in seconds
 */
async function setCacheVal(key, data, ttlSeconds) {
    if (redisClient && redisClient.status === 'ready') {
        try {
            await redisClient.set(key, JSON.stringify(data), 'EX', ttlSeconds);
            return;
        }
        catch (err) {
            console.warn('[Cache] Redis set failed for key:', key, err.message);
        }
    }
    // Local Memory Fallback
    localMemoryCache.set(key, {
        data,
        expiresAt: Date.now() + ttlSeconds * 1000
    });
}
/**
 * Invalidates a key in cache.
 * @param key Unique key to clear
 */
async function invalidateCache(key) {
    if (redisClient && redisClient.status === 'ready') {
        try {
            await redisClient.del(key);
            return;
        }
        catch (err) {
            console.warn(`[Cache] Redis del failed for ${key}:`, err.message);
        }
    }
    // Local Memory Fallback
    localMemoryCache.delete(key);
}
/**
 * Flushes all caches (Redis DB and in-memory map) completely
 */
async function flushAllCaches() {
    localMemoryCache.clear();
    let redisCleared = false;
    if (redisClient && redisClient.status === 'ready') {
        try {
            await redisClient.flushdb();
            redisCleared = true;
        }
        catch (err) {
            console.warn('[Cache] Redis flushdb failed:', err.message);
        }
    }
    console.log(`[Cache] Successfully flushed all caches (Redis: ${redisCleared}, Memory: cleared).`);
    return { redisCleared, memoryCleared: true };
}
