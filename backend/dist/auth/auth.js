"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.denyAll = void 0;
exports.requireUser = requireUser;
/** Fail-closed default: nobody is authenticated until the app supplies one. */
const denyAll = async () => null;
exports.denyAll = denyAll;
/** preHandler that 401s unless [auth] returns a user. Never leaks why. */
function requireUser(auth) {
    return async (req, reply) => {
        let user = null;
        try {
            user = await auth(req);
        }
        catch {
            user = null;
        }
        if (!user || !user.id) {
            return reply.code(401).send({ error: 'Unauthorized' });
        }
        req.zenUserId = user.id;
    };
}
