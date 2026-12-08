"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.emptyProfileState = void 0;
exports.profileRoutes = profileRoutes;
const auth_1 = require("../auth/auth");
const rateLimit_1 = require("../security/rateLimit");
const schemas_1 = require("../shared/schemas");
const emptyProfileState = () => ({ profiles: {}, usernames: {} });
exports.emptyProfileState = emptyProfileState;
class Conflict extends Error {
}
/**
 * Public profiles. The server only ever stores the allowlisted public document
 * (see PublicProfile on the client) and never returns the owner's user id.
 */
function profileRoutes(opts) {
    const now = opts.now ?? Date.now;
    const authed = (0, auth_1.requireUser)(opts.auth);
    const write = (0, rateLimit_1.rateLimit)({ windowMs: 60 * 60 * 1000, max: 30, now });
    const read = (0, rateLimit_1.rateLimit)({ windowMs: 60 * 1000, max: 120, now, key: (r) => `ip:${r.ip}` });
    return async function register(server) {
        server.put('/profiles/me', { preHandler: [authed, write] }, async (req, reply) => {
            const p = schemas_1.publicProfileBody.safeParse(req.body);
            if (!p.success) {
                return reply.code(400).send({ error: 'Invalid request', fields: [...new Set(p.error.issues.map((i) => i.path.join('.')))].slice(0, 10) });
            }
            const uid = req.zenUserId;
            const doc = p.data;
            try {
                await opts.store.update((s) => {
                    const owner = s.usernames[doc.username];
                    if (owner && owner !== uid)
                        throw new Conflict();
                    const old = s.profiles[uid]?.doc.username;
                    if (old && old !== doc.username)
                        delete s.usernames[old];
                    s.usernames[doc.username] = uid;
                    s.profiles[uid] = { doc, updatedAt: now() };
                });
            }
            catch (e) {
                if (e instanceof Conflict)
                    return reply.code(409).send({ error: 'Username is taken' });
                throw e;
            }
            return reply.send({ profile: doc });
        });
        server.get('/profiles/:username', { preHandler: [read] }, async (req, reply) => {
            const parsed = schemas_1.username.safeParse(req.params.username);
            if (!parsed.success)
                return reply.code(404).send({ error: 'Not found' });
            const s = opts.store.read();
            const uid = s.usernames[parsed.data];
            const rec = uid ? s.profiles[uid] : undefined;
            if (!rec)
                return reply.code(404).send({ error: 'Not found' });
            return reply.header('Cache-Control', 'public, max-age=60').send({ profile: rec.doc });
        });
        server.delete('/profiles/me', { preHandler: [authed, write] }, async (req, reply) => {
            const uid = req.zenUserId;
            await opts.store.update((s) => {
                const u = s.profiles[uid]?.doc.username;
                if (u)
                    delete s.usernames[u];
                delete s.profiles[uid];
            });
            return reply.code(204).send();
        });
    };
}
