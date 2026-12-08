"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.buildApp = buildApp;
const fastify_1 = __importDefault(require("fastify"));
const node_path_1 = require("node:path");
const auth_1 = require("./auth/auth");
const profile_routes_1 = require("./routes/profile.routes");
const social_routes_1 = require("./routes/social.routes");
const jsonStore_1 = require("./store/jsonStore");
/** Builds the Replay social/profile API. Mount the same plugins in the main server. */
async function buildApp(o) {
    const app = (0, fastify_1.default)({ logger: false, bodyLimit: 32 * 1024, trustProxy: o.trustProxy ?? false });
    const social = await new jsonStore_1.JsonStore((0, node_path_1.join)(o.dataDir, 'social.json'), social_routes_1.emptySocialState).init();
    const profiles = await new jsonStore_1.JsonStore((0, node_path_1.join)(o.dataDir, 'profiles.json'), profile_routes_1.emptyProfileState).init();
    const auth = o.auth ?? auth_1.denyAll;
    // Tolerate empty bodies on JSON requests (e.g. DELETE) while keeping the size cap.
    app.addContentTypeParser('application/json', { parseAs: 'string', bodyLimit: 32 * 1024 }, (_req, body, done) => {
        if (typeof body !== 'string' || body.length === 0)
            return done(null, undefined);
        try {
            done(null, JSON.parse(body));
        }
        catch {
            const err = new Error('Invalid JSON');
            err.statusCode = 400;
            done(err, undefined);
        }
    });
    app.addHook('onSend', async (_req, reply) => {
        reply.header('X-Content-Type-Options', 'nosniff');
        reply.header('Referrer-Policy', 'no-referrer');
        reply.header('X-Frame-Options', 'DENY');
    });
    app.setErrorHandler((err, _req, reply) => {
        const e = err;
        const code = typeof e.statusCode === 'number' && e.statusCode >= 400 && e.statusCode < 500 ? e.statusCode : 500;
        // never leak internals
        reply.code(code).send({ error: code === 500 ? 'Internal error' : 'Bad request' });
    });
    await app.register((0, social_routes_1.socialRoutes)({ store: social, auth, publicBaseUrl: o.publicBaseUrl ?? 'https://zenify.app', ...(o.now ? { now: o.now } : {}) }));
    await app.register((0, profile_routes_1.profileRoutes)({ store: profiles, auth, ...(o.now ? { now: o.now } : {}) }));
    return app;
}
