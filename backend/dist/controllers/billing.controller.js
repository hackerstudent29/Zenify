"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.billingController = void 0;
const billing_service_1 = require("../services/billing.service");
const prisma_1 = require("../utils/prisma");
const zod_1 = require("zod");
const PLAN_PRICES_PAISE = {
    'Premium': { monthly: 9900, annual: 95000 }, // ₹99 / ₹950
    'Cosmic': { monthly: 29900, annual: 288000 }, // ₹299 / ₹2,880
};
exports.billingController = {
    async createCheckoutSession(request, reply) {
        const user = request.user;
        const bodySchema = zod_1.z.object({
            type: zod_1.z.enum(['SUBSCRIPTION', 'TRACK_PURCHASE']),
            trackId: zod_1.z.string().optional(),
            amount: zod_1.z.number().int().positive().optional(),
            metadata: zod_1.z.any().optional()
        });
        const { type, trackId, metadata } = bodySchema.parse(request.body);
        let validatedAmount;
        if (type === 'SUBSCRIPTION') {
            const planName = metadata?.plan || 'Premium';
            const isAnnual = metadata?.isAnnual === true;
            const planTier = PLAN_PRICES_PAISE[planName];
            if (!planTier) {
                return reply.status(400).send({ error: `Invalid subscription plan: ${planName}` });
            }
            validatedAmount = isAnnual ? planTier.annual : planTier.monthly;
        }
        else {
            if (!trackId) {
                return reply.status(400).send({ error: 'trackId is required for TRACK_PURCHASE' });
            }
            const track = await prisma_1.prisma.track.findUnique({ where: { id: trackId } });
            if (!track) {
                return reply.status(404).send({ error: 'Track not found' });
            }
            validatedAmount = Math.round((track.price || 15) * 100);
        }
        try {
            const orderData = await billing_service_1.BillingService.initiatePayment(user.id, validatedAmount, type, { ...metadata, ...(trackId ? { trackId } : {}) });
            // Return order details (id, amount, currency) for frontend modal
            return reply.send(orderData);
        }
        catch (error) {
            return reply.status(500).send({ error: error.message });
        }
    },
    async verifyPayment(request, reply) {
        const bodySchema = zod_1.z.object({
            orderId: zod_1.z.string(),
            paymentId: zod_1.z.string(),
            signature: zod_1.z.string()
        });
        const { orderId, paymentId, signature } = bodySchema.parse(request.body);
        try {
            const isValid = await billing_service_1.BillingService.verifySignature(orderId, paymentId, signature);
            if (!isValid) {
                return reply.status(400).send({ error: 'Invalid signature' });
            }
            return reply.send({ status: 'SUCCESS' });
        }
        catch (error) {
            return reply.status(500).send({ error: error.message });
        }
    }
};
