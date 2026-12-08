"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.dayMixRoutes = dayMixRoutes;
const day_mix_controller_1 = require("../controllers/day-mix.controller");
async function dayMixRoutes(server) {
    server.get('/day-mix', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, day_mix_controller_1.DayMixController.getDayMix);
    server.get('/day-mix/slots', { preHandler: [server.authenticate], config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, day_mix_controller_1.DayMixController.getSlotsMeta);
}
