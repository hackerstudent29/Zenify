"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.togetherRoutes = togetherRoutes;
const together_v1_routes_1 = require("./together-v1.routes");
/**
 * Legacy /api/together prefix routes delegate cleanly to the unified PostgreSQL/WS engine
 * so legacy and v1 clients operate against the exact same persistent room state.
 */
async function togetherRoutes(server) {
    await server.register(together_v1_routes_1.togetherV1Routes);
}
