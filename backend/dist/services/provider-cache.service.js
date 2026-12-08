"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.ProviderCacheService = void 0;
const prisma_js_1 = require("../utils/prisma.js");
class ProviderCacheService {
    /**
     * Retrieves a cached value from PostgreSQL provider_cache if not expired.
     */
    static async get(key) {
        try {
            const entry = await prisma_js_1.prisma.providerCache.findUnique({
                where: { key }
            });
            if (!entry)
                return null;
            if (new Date() > entry.expiresAt) {
                // Expired entry - clean up lazily in background
                prisma_js_1.prisma.providerCache.delete({ where: { key } }).catch(() => { });
                return null;
            }
            return entry.data;
        }
        catch (err) {
            console.warn(`[ProviderCache] Read error for key "${key}":`, err.message);
            return null;
        }
    }
    /**
     * Stores a value in PostgreSQL provider_cache with an absolute expiration TTL.
     */
    static async set(key, data, ttlSeconds, provider = 'jiosaavn') {
        try {
            const expiresAt = new Date(Date.now() + Math.max(ttlSeconds, 60) * 1000);
            await prisma_js_1.prisma.providerCache.upsert({
                where: { key },
                update: {
                    data: data,
                    expiresAt,
                    provider
                },
                create: {
                    key,
                    data: data,
                    expiresAt,
                    provider
                }
            });
        }
        catch (err) {
            console.warn(`[ProviderCache] Write error for key "${key}":`, err.message);
        }
    }
    /**
     * Invalidates a specific cache key or prefix
     */
    static async invalidate(key) {
        try {
            await prisma_js_1.prisma.providerCache.delete({ where: { key } }).catch(() => { });
        }
        catch { }
    }
}
exports.ProviderCacheService = ProviderCacheService;
