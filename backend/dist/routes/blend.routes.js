"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.blendRoutes = blendRoutes;
const blend_controller_1 = require("../controllers/blend.controller");
async function blendRoutes(server) {
    server.post('/blend/create', { preHandler: [server.authenticate], config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, blend_controller_1.BlendController.createInvite);
    server.post('/blend/join', { preHandler: [server.authenticate], config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, blend_controller_1.BlendController.joinInvite);
    server.get('/blend', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, blend_controller_1.BlendController.getUserBlends);
    server.get('/blend/:sessionId', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, blend_controller_1.BlendController.getBlendDetails);
    server.post('/blend/:sessionId/refresh', { preHandler: [server.authenticate], config: { rateLimit: { max: 10, timeWindow: '1 minute' } } }, blend_controller_1.BlendController.refreshBlend);
    server.delete('/blend/:sessionId', { preHandler: [server.authenticate], config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, blend_controller_1.BlendController.leaveBlend);
}
