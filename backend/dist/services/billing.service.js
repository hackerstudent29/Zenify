"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.BillingService = void 0;
const axios_1 = __importDefault(require("axios"));
const crypto_1 = __importDefault(require("crypto"));
const env_1 = require("../config/env");
const prisma_1 = require("../utils/prisma");
const mail_service_1 = require("./mail.service");
class BillingService {
    static apiKey = env_1.config.ZENWALLET_API_KEY;
    static baseUrl = env_1.config.ZENWALLET_BASE_URL;
    static async initiatePayment(userId, amount, type, metadata) {
        // ZenPay /orders API expects amount in the smallest currency unit (PAISE)
        // Previous assumption of rupees caused ₹0.00 to show up in the modal
        // Ensure we have a unique receipt for this attempt
        const finalReceipt = `rcpt_${Date.now()}_${Math.floor(Math.random() * 1000)}`;
        try {
            const cleanAmount = Math.round(amount);
            console.log(`[Billing] Attempting Live Order: Amount=${cleanAmount} paise, Receipt=${finalReceipt}`);
            // 1. Create Order via ZenPay API
            const response = await axios_1.default.post(`${env_1.config.ZENWALLET_BASE_URL}/orders`, {
                amount: cleanAmount,
                currency: 'INR',
                receipt: finalReceipt,
                description: metadata?.plan ? `Zenify ${metadata.plan} Subscription` : 'Zenify Subscription'
            }, {
                headers: {
                    'Authorization': `Bearer ${env_1.config.ZENWALLET_API_KEY}`,
                    'Content-Type': 'application/json'
                },
                timeout: 10000
            });
            const orderData = response.data?.data || response.data;
            const orderId = orderData?.id;
            console.log(`[Billing] ZenPay Order Success: ${orderId}`);
            if (!orderId) {
                console.error('ZenPay response missing Order ID:', JSON.stringify(response.data));
                throw new Error('ZenPay failed to generate an Order ID.');
            }
            // 2. Store pending transaction in Zenify DB
            await prisma_1.prisma.transaction.create({
                data: {
                    userId,
                    amount: cleanAmount,
                    status: 'PENDING',
                    referenceId: orderId,
                    type,
                    metadata: { ...metadata, receipt: finalReceipt }
                }
            });
            return { orderId, amount, currency: 'INR' };
        }
        catch (error) {
            const errorStatus = error.response?.status;
            const errorData = error.response?.data || error.message;
            console.error(`[Billing] ZenPay Error [Status ${errorStatus}]:`, JSON.stringify(errorData));
            // Mock orders strictly allowed ONLY in local development
            if (env_1.config.NODE_ENV === 'development' && process.env.ALLOW_MOCK_PAYMENT === 'true') {
                console.warn('⚠️  ZenPay API issue – falling back to Mock Order in development.');
                const mockOrderId = `mock_order_amt_${Math.round(amount)}_${Date.now()}`;
                await prisma_1.prisma.transaction.create({
                    data: {
                        userId,
                        amount: Math.round(amount),
                        status: 'PENDING',
                        referenceId: mockOrderId,
                        type,
                        metadata: { ...metadata, receipt: finalReceipt, isMock: true }
                    }
                });
                return { orderId: mockOrderId, amount, currency: 'INR', isMock: true };
            }
            throw new Error(`ZenPay Service Error: ${JSON.stringify(errorData)}`);
        }
    }
    /**
     * Verifies payment by checking ZenPay order status via GET /v1/dashboard/orders/:orderId
     * Falls back to local HMAC if ZenPay is unreachable.
     */
    static async verifySignature(orderId, paymentId, signature) {
        try {
            // Mock orders strictly rejected in production
            if (orderId.startsWith('mock_order_')) {
                if (env_1.config.NODE_ENV === 'production') {
                    console.error(`[Security Alert] Rejected mock order in production: ${orderId}`);
                    return false;
                }
                await this.fulfillFromOrderId(orderId, paymentId);
                return true;
            }
            // 1. Mandatory HMAC Signature Verification
            // This ensures the payment response hasn't been tampered with.
            const expectedSig = crypto_1.default.createHmac('sha256', this.apiKey)
                .update(`${orderId}|${paymentId}`).digest('hex');
            const a = Buffer.from(expectedSig, 'utf8');
            const b = Buffer.from(signature, 'utf8');
            if (a.length !== b.length || !crypto_1.default.timingSafeEqual(a, b)) {
                console.error(`[Security Alert] Invalid HMAC Signature for order: ${orderId}`);
                return false;
            }
            console.log(`[Security] HMAC Signature verified for order: ${orderId}`);
            // 2. Double-Check Status with ZenPay Production API
            if (!/^[A-Za-z0-9_-]{1,128}$/.test(orderId)) {
                console.error('[Security Alert] Invalid orderId format');
                return false;
            }
            const authToken = env_1.config.ZENWALLET_MERCHANT_JWT || this.apiKey;
            try {
                const res = await axios_1.default.get(`${this.baseUrl}/orders/${encodeURIComponent(orderId)}`, {
                    headers: { 'Authorization': `Bearer ${authToken}` }
                });
                const orderData = res.data?.data || res.data;
                const status = orderData?.status;
                if (status !== 'PAID' && status !== 'COMPLETED') {
                    console.error(`ZenPay order ${orderId} status is ${status}, not PAID`);
                    return false;
                }
            }
            catch (e) {
                // If ZenPay API is temporarily unreachable, we rely on the HMAC verified above
                console.warn('[Security] ZenPay API unreachable, relying on valid HMAC signature for fulfillment.');
            }
            // Find and fulfill transaction
            const transaction = await prisma_1.prisma.transaction.findUnique({
                where: { referenceId: orderId },
                include: { user: true }
            });
            if (!transaction)
                throw new Error('Transaction not found: ' + orderId);
            if (transaction.status === 'COMPLETED')
                return true;
            await prisma_1.prisma.transaction.update({
                where: { referenceId: orderId },
                data: { status: 'COMPLETED', metadata: { ...transaction.metadata, paymentId } }
            });
            await this.fulfillPurchase(transaction);
            return true;
        }
        catch (error) {
            console.error('ZenPay verify error:', error.message);
            return false;
        }
    }
    static async fulfillFromOrderId(orderId, paymentId) {
        const transaction = await prisma_1.prisma.transaction.findUnique({
            where: { referenceId: orderId },
            include: { user: true }
        });
        if (!transaction || transaction.status === 'COMPLETED')
            return;
        await prisma_1.prisma.transaction.update({
            where: { referenceId: orderId },
            data: { status: 'COMPLETED', metadata: { ...transaction.metadata, paymentId } }
        });
        await this.fulfillPurchase(transaction);
    }
    static async fulfillPurchase(transaction) {
        const isAnnual = transaction.metadata?.isAnnual === true;
        const duration = isAnnual ? 365 * 24 * 60 * 60 * 1000 : 30 * 24 * 60 * 60 * 1000;
        const expiresAt = new Date(Date.now() + duration);
        if (transaction.type === 'SUBSCRIPTION') {
            const planName = transaction.metadata?.plan || 'Premium';
            await prisma_1.prisma.subscription.upsert({
                where: { userId: transaction.userId },
                update: {
                    status: 'ACTIVE',
                    referenceId: transaction.referenceId,
                    plan: planName,
                    expiresAt
                },
                create: {
                    userId: transaction.userId,
                    status: 'ACTIVE',
                    referenceId: transaction.referenceId,
                    plan: planName,
                    expiresAt
                }
            });
        }
        else if (transaction.type === 'TRACK_PURCHASE') {
            const trackId = transaction.metadata?.trackId;
            if (trackId) {
                await prisma_1.prisma.purchase.upsert({
                    where: {
                        userId_trackId: {
                            userId: transaction.userId,
                            trackId
                        }
                    },
                    update: {
                        referenceId: transaction.referenceId,
                        status: 'COMPLETED'
                    },
                    create: {
                        userId: transaction.userId,
                        trackId,
                        price: transaction.amount,
                        referenceId: transaction.referenceId,
                        status: 'COMPLETED'
                    }
                });
            }
        }
        // Send confirmation email
        try {
            const itemName = transaction.type === 'SUBSCRIPTION'
                ? `Zenify ${transaction.metadata?.plan || 'Premium'} ${isAnnual ? '(Annual)' : '(Monthly)'}`
                : 'Music Track';
            await mail_service_1.MailService.sendPurchaseConfirmation(transaction.user.email, itemName, transaction.amount, transaction.user.username || transaction.user.name || 'User', new Date(), expiresAt);
        }
        catch (e) {
            console.error('Failed to send purchase email:', e);
        }
    }
    // Deprecated in favor of verifySignature, but keeping for legacy webhook compatibility if needed
    static async verifyTransaction(referenceId) {
        // Implementation might vary if they have a verify endpoint too
        return 'FAILED';
    }
    static async checkSubscriptions() {
        const tomorrow = new Date();
        tomorrow.setDate(tomorrow.getDate() + 1);
        const expiringSoon = await prisma_1.prisma.subscription.findMany({
            where: {
                status: 'ACTIVE',
                expiresAt: {
                    lte: tomorrow,
                    gt: new Date()
                }
            },
            include: { user: true }
        });
        for (const sub of expiringSoon) {
            try {
                await mail_service_1.MailService.sendSubscriptionExpiryReminder(sub.user.email, sub.user.username || sub.user.name || 'User', sub.expiresAt);
            }
            catch (e) {
                console.error(`Failed to send expiry reminder to ${sub.user.email}:`, e);
            }
        }
    }
    static async verifyWebhook(payload, signature) {
        if (!env_1.config.ZENWALLET_WEBHOOK_SECRET) {
            console.error('[BillingService] ZENWALLET_WEBHOOK_SECRET not set. Rejecting webhook (fail-closed).');
            return false;
        }
        if (!signature || typeof signature !== 'string') {
            return false;
        }
        const expectedSignature = crypto_1.default
            .createHmac('sha256', env_1.config.ZENWALLET_WEBHOOK_SECRET)
            .update(JSON.stringify(payload))
            .digest('hex');
        try {
            const sigBuf = Buffer.from(signature, 'hex');
            const expBuf = Buffer.from(expectedSignature, 'hex');
            if (sigBuf.length !== expBuf.length)
                return false;
            return crypto_1.default.timingSafeEqual(sigBuf, expBuf);
        }
        catch {
            return false;
        }
    }
}
exports.BillingService = BillingService;
