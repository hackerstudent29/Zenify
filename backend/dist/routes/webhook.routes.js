"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.webhookRoutes = webhookRoutes;
const prisma_1 = require("../utils/prisma");
const mail_service_1 = require("../services/mail.service");
const env_1 = require("../config/env");
const crypto_1 = __importDefault(require("crypto"));
/**
 * Verifies the ZenWallet webhook signature.
 * ZenWallet signs the raw payload body with HMAC-SHA256 using your webhook secret.
 * The signature is passed in the x-zenwallet-signature header.
 */
function verifyWebhookSignature(rawBody, signature, secret) {
    try {
        const expected = crypto_1.default
            .createHmac('sha256', secret)
            .update(rawBody, 'utf8')
            .digest('hex');
        // Accept both clean hex and 'sha256=' prefixed signatures
        const cleanSig = signature.replace(/^sha256=/, '').trim();
        const a = Buffer.from(expected, 'utf8');
        const b = Buffer.from(cleanSig, 'utf8');
        if (a.length !== b.length)
            return false;
        return crypto_1.default.timingSafeEqual(a, b);
    }
    catch {
        return false;
    }
}
async function handlePaymentSuccess(referenceId, eventType) {
    const transaction = await prisma_1.prisma.transaction.findUnique({
        where: { referenceId },
        include: { user: true }
    });
    if (!transaction) {
        console.warn(`[Webhook] No transaction found for referenceId: ${referenceId}`);
        return;
    }
    // Idempotency: skip if already processed
    if (transaction.status === 'COMPLETED') {
        console.log(`[Webhook] Transaction ${referenceId} already completed, skipping.`);
        return;
    }
    await prisma_1.prisma.transaction.update({
        where: { referenceId },
        data: { status: 'COMPLETED' }
    });
    const isAnnual = transaction.metadata?.isAnnual === true;
    const duration = isAnnual ? 365 * 24 * 60 * 60 * 1000 : 30 * 24 * 60 * 60 * 1000;
    const expiresAt = new Date(Date.now() + duration);
    if (transaction.type === 'SUBSCRIPTION') {
        const planName = transaction.metadata?.plan || 'Premium';
        await prisma_1.prisma.subscription.upsert({
            where: { userId: transaction.userId },
            update: { status: 'ACTIVE', referenceId, plan: planName, expiresAt },
            create: { userId: transaction.userId, status: 'ACTIVE', referenceId, plan: planName, expiresAt }
        });
        const itemName = `Zenify ${planName} ${isAnnual ? '(Annual)' : '(Monthly)'}`;
        try {
            await mail_service_1.MailService.sendPurchaseConfirmation(transaction.user.email, itemName, transaction.amount, transaction.user.username || transaction.user.name || 'User', new Date(), expiresAt);
        }
        catch (e) {
            console.error('[Webhook] Failed to send subscription confirmation email:', e);
        }
    }
    else if (transaction.type === 'TRACK_PURCHASE') {
        const trackId = transaction.metadata?.trackId;
        if (trackId) {
            await prisma_1.prisma.purchase.upsert({
                where: { userId_trackId: { userId: transaction.userId, trackId } },
                update: { referenceId, status: 'COMPLETED' },
                create: { userId: transaction.userId, trackId, price: transaction.amount, referenceId, status: 'COMPLETED' }
            });
        }
        try {
            await mail_service_1.MailService.sendPurchaseConfirmation(transaction.user.email, 'Music Track', transaction.amount, transaction.user.username || transaction.user.name || 'User', new Date(), expiresAt);
        }
        catch (e) {
            console.error('[Webhook] Failed to send track purchase email:', e);
        }
    }
    console.log(`[Webhook] ✅ ${eventType} processed for referenceId: ${referenceId}`);
}
async function handlePaymentFailed(referenceId) {
    const transaction = await prisma_1.prisma.transaction.findUnique({
        where: { referenceId },
        include: { user: true }
    });
    if (!transaction || transaction.status === 'FAILED')
        return;
    await prisma_1.prisma.transaction.update({
        where: { referenceId },
        data: { status: 'FAILED' }
    });
    console.log(`[Webhook] ❌ payment.failed for referenceId: ${referenceId}`);
}
async function handleRefund(referenceId, refundAmount) {
    const transaction = await prisma_1.prisma.transaction.findUnique({
        where: { referenceId },
        include: { user: true }
    });
    if (!transaction)
        return;
    await prisma_1.prisma.transaction.update({
        where: { referenceId },
        data: { status: 'REFUNDED' }
    });
    // If it was a subscription refund, deactivate it
    if (transaction.type === 'SUBSCRIPTION') {
        await prisma_1.prisma.subscription.updateMany({
            where: { userId: transaction.userId, referenceId },
            data: { status: 'INACTIVE' }
        });
    }
    console.log(`[Webhook] 🔄 refund.processed for referenceId: ${referenceId}, amount: ${refundAmount}`);
}
async function webhookRoutes(fastify) {
    /**
     * POST /api/webhooks/zenwallet
     *
     * Register THIS URL in your ZenWallet dashboard:
     *   https://listenzenify.vercel.app/api/webhooks/zenwallet
     *   (local dev: http://localhost:3000/api/webhooks/zenwallet)
     *
     * Supported events:
     *   - payment.captured
     *   - payment.failed
     *   - order.paid
     *   - refund.processed
     */
    fastify.post('/zenwallet', async (request, reply) => {
        try {
            const signature = request.headers['x-zenwallet-signature'];
            const webhookSecret = env_1.config.ZENWALLET_WEBHOOK_SECRET;
            if (!signature || !webhookSecret) {
                fastify.log.warn('[Webhook] Missing x-zenwallet-signature header or webhook secret configuration');
                return reply.status(401).send({ error: 'Missing or unconfigured webhook signature' });
            }
            const rawBody = JSON.stringify(request.body);
            const isValid = verifyWebhookSignature(rawBody, signature, webhookSecret);
            if (!isValid) {
                fastify.log.warn('[Webhook] Invalid ZenWallet signature');
                return reply.status(401).send({ error: 'Invalid signature' });
            }
            const body = request.body;
            const event = body?.event;
            const data = body?.data || body;
            // Extract referenceId (order_id)
            const referenceId = data?.order_id || data?.orderId || data?.referenceId;
            if (!referenceId) {
                return reply.status(200).send({ received: true, warning: 'missing referenceId' });
            }
            switch (event) {
                case 'payment.captured':
                case 'order.paid':
                    await handlePaymentSuccess(referenceId, event);
                    break;
                case 'payment.failed':
                    await handlePaymentFailed(referenceId);
                    break;
                case 'refund.processed':
                    await handleRefund(referenceId, data?.amount);
                    break;
            }
            return reply.status(200).send({ received: true });
        }
        catch (error) {
            fastify.log.error({ err: error }, '[Webhook] Processing failed');
            return reply.status(500).send({ error: 'Internal Server Error' });
        }
    });
}
