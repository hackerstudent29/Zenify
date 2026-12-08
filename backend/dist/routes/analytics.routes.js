"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.analyticsRoutes = analyticsRoutes;
const analytics_controller_1 = require("../controllers/analytics.controller");
async function analyticsRoutes(server) {
    const controller = new analytics_controller_1.AnalyticsController(server);
    server.get('/', {
        preHandler: [server.authenticate],
        handler: controller.getStats.bind(controller)
    });
    server.get('/library-overview', {
        preHandler: [server.authenticate],
        handler: controller.getLibraryOverview.bind(controller)
    });
}
