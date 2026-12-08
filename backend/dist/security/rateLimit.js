"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.rateLimit = rateLimit;
/** Tiny fixed-window limiter (no plugin needed). Returns a Fastify preHandler. */
function rateLimit(opts) {
    const hits = new Map();
    const now = opts.now ?? Date.now;
    let sweepAt = 0;
    return async (req, reply) => {
        const t = now();
        if (t > sweepAt) {
            for (const [k, v] of hits)
                if (v.reset <= t)
                    hits.delete(k);
            sweepAt = t + opts.windowMs;
        }
        const key = opts.key ? opts.key(req) : (req.zenUserId ?? req.ip);
        const cur = hits.get(key);
        if (!cur || cur.reset <= t) {
            hits.set(key, { count: 1, reset: t + opts.windowMs });
            return;
        }
        cur.count++;
        if (cur.count > opts.max) {
            reply.header('Retry-After', String(Math.ceil((cur.reset - t) / 1000)));
            return reply.code(429).send({ error: 'Too many requests' });
        }
    };
}
