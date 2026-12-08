"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.billingRoutes = billingRoutes;
const billing_controller_1 = require("../controllers/billing.controller");
async function billingRoutes(fastify) {
    fastify.post('/checkout', {
        preHandler: [fastify.authenticate]
    }, billing_controller_1.billingController.createCheckoutSession);
    fastify.post('/verify', billing_controller_1.billingController.verifyPayment);
}
