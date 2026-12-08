"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.authMiddleware = void 0;
const fastify_plugin_1 = __importDefault(require("fastify-plugin"));
exports.authMiddleware = (0, fastify_plugin_1.default)(async (server, options) => {
    server.decorate('authenticate', async (request, reply) => {
        const isAdminPath = request.url.startsWith('/api/admin') || request.url.startsWith('/admin');
        // Helper to hide admin existence: return 404 for unauthenticated admin access
        const failAuth = (msg) => {
            if (isAdminPath)
                throw server.httpErrors.notFound();
            throw server.httpErrors.unauthorized(msg);
        };
        // 1. Try Header
        if (request.headers.authorization) {
            try {
                await request.jwtVerify();
                return;
            }
            catch (err) {
                // If header failed, it might be expired. Proceed to check query or cookie.
                request.log.warn({ err: err.message }, "Authorization header verification failed");
            }
        }
        // 2. Try Query Param (for EventSource SSE streams which cannot send custom headers)
        const queryToken = request.query?.token;
        if (queryToken) {
            try {
                const decoded = await server.jwt.verify(queryToken);
                request.user = decoded;
                return;
            }
            catch (err) {
                request.log.warn({ err: err.message }, "Query token verification failed");
            }
        }
        // 3. Try Cookie
        const token = request.cookies?.accessToken;
        if (!token) {
            failAuth('Authentication required: No token found in authorization header, query param, or cookie');
        }
        try {
            const decoded = await server.jwt.verify(token);
            request.user = decoded;
        }
        catch (err) {
            request.log.error({ err: err.message }, "Cookie verification failed");
            failAuth(`Invalid or expired session: ${err.message}`);
        }
    });
    server.decorate('optionalAuthenticate', async (request, reply) => {
        // 1. Try Header
        if (request.headers?.authorization) {
            try {
                await request.jwtVerify();
                return;
            }
            catch (err) {
                // Ignore expired or invalid token for optional auth
            }
        }
        // 2. Try Query Param
        const queryToken = request.query?.token;
        if (queryToken) {
            try {
                const decoded = await server.jwt.verify(queryToken);
                request.user = decoded;
                return;
            }
            catch (err) {
                // Ignore for optional auth
            }
        }
        // 3. Try Cookie
        const token = request.cookies?.accessToken;
        if (!token)
            return;
        try {
            const decoded = await server.jwt.verify(token);
            request.user = decoded;
        }
        catch (err) {
            // Ignore for optional auth
        }
    });
    server.decorate('authorize', (roles) => {
        return async (request, reply) => {
            const isAdminCheck = roles.includes('ADMIN');
            if (!request.user) {
                // Return 404 for admin routes to mask existence from unauthenticated callers
                if (isAdminCheck) {
                    throw server.httpErrors.notFound();
                }
                throw server.httpErrors.unauthorized('Not authenticated');
            }
            if (!roles.includes(request.user.role)) {
                // Return 404 for admin routes to mask existence from non-admin users
                if (isAdminCheck) {
                    throw server.httpErrors.notFound();
                }
                throw server.httpErrors.forbidden('Insufficient permissions');
            }
        };
    });
});
