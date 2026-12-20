"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const fastify_1 = __importDefault(require("fastify"));
const web_credits_js_1 = require("./services/web-credits.js");
const cors_1 = __importDefault(require("@fastify/cors"));
const helmet_1 = __importDefault(require("@fastify/helmet"));
const sensible_1 = __importDefault(require("@fastify/sensible"));
const jwt_1 = __importDefault(require("@fastify/jwt"));
const cookie_1 = __importDefault(require("@fastify/cookie"));
const fastify_type_provider_zod_1 = require("fastify-type-provider-zod");
const static_1 = __importDefault(require("@fastify/static"));
const multipart_1 = __importDefault(require("@fastify/multipart"));
const websocket_1 = __importDefault(require("@fastify/websocket"));
const path_1 = __importDefault(require("path"));
const fs_1 = __importDefault(require("fs"));
const env_1 = require("./config/env");
const log_buffer_1 = require("./utils/log-buffer");
// Global uncaught exceptions and unhandled rejections safety net
process.on('unhandledRejection', (reason, promise) => {
    console.error('[UNHANDLED REJECTION] Prevented server crash:', reason);
    log_buffer_1.logBuffer.add({
        level: 'ERROR',
        category: 'SYSTEM',
        message: `[UNHANDLED REJECTION] ${String(reason)}`
    });
});
process.on('uncaughtException', (error) => {
    console.error('[UNCAUGHT EXCEPTION] Prevented server crash:', error);
    log_buffer_1.logBuffer.add({
        level: 'ERROR',
        category: 'SYSTEM',
        message: `[UNCAUGHT EXCEPTION] ${error?.message || String(error)}`
    });
});
// BigInt Serialization Polyfill
BigInt.prototype.toJSON = function () {
    return this.toString();
};
const dns_1 = __importDefault(require("dns"));
dns_1.default.setDefaultResultOrder('ipv4first');
const server = (0, fastify_1.default)({
    trustProxy: true,
    ignoreTrailingSlash: true,
    logger: {
        level: 'info',
        transport: {
            target: 'pino-pretty',
            options: {
                translateTime: 'HH:MM:ss Z',
                ignore: 'pid,hostname',
            },
        },
    },
}).withTypeProvider();
server.setValidatorCompiler(fastify_type_provider_zod_1.validatorCompiler);
server.setSerializerCompiler(fastify_type_provider_zod_1.serializerCompiler);
const rate_limit_1 = __importDefault(require("@fastify/rate-limit"));
server.register(rate_limit_1.default, {
    max: 300, // 300 requests per minute per IP for high-concurrency browsing
    timeWindow: '1 minute',
    allowList: (req) => req.method === 'OPTIONS' ||
        ['127.0.0.1', '::1'].includes(req.ip),
    errorResponseBuilder: (request, context) => ({
        statusCode: 429,
        error: 'Too Many Requests',
        message: `Rate limit exceeded. Try again in ${Math.ceil(context.ttl / 1000)} seconds.`,
    })
});
function isOriginAllowed(origin) {
    // Native Android app requests have no browser Origin header.
    if (!origin)
        return true;
    // Allow all local development origins (Flutter Chrome :8085, Preview :8080, Vite :5173, etc.)
    if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) {
        return true;
    }
    const allowedOrigins = [
        ...env_1.config.FRONTEND_URL.split(','),
        'https://listenzenify.vercel.app',
        'https://listenzenify.com',
        'https://www.listenzenify.com',
        'http://localhost:3000',
        'http://127.0.0.1:3000',
        'http://localhost:3001',
        'http://127.0.0.1:3001',
        'http://localhost:5173',
        'http://127.0.0.1:5173',
    ].map(o => o.trim()).filter(Boolean);
    const isVercel = (origin === 'https://listenzenify.vercel.app' ||
        origin === 'https://listenzenify.com' ||
        /^https:\/\/listenzenify[a-z0-9-]*\.vercel\.app$/.test(origin) ||
        /^https:\/\/zenify[a-z0-9-]*\.vercel\.app$/.test(origin));
    return allowedOrigins.includes(origin) || isVercel;
}
server.register(cors_1.default, {
    origin: (origin, cb) => {
        if (!origin || isOriginAllowed(origin)) {
            cb(null, true);
            return;
        }
        cb(null, false);
    },
    methods: ['GET', 'HEAD', 'PUT', 'PATCH', 'POST', 'DELETE', 'OPTIONS'],
    credentials: true,
    allowedHeaders: [
        'Origin', 'X-Requested-With', 'Content-Type', 'Accept', 'Authorization',
        'Range', 'baggage', 'sentry-trace', 'x-user-language', 'x-user-languages', 'x-user-country', 'x-user-recent-artists', 'x-admin-key',
        'Idempotency-Key', 'X-Timezone', 'X-Together-Ticket', 'X-Guest-Id', 'X-Guest-Name', 'X-Device-Key', 'x-zenify-platform'
    ],
    exposedHeaders: ['Content-Range', 'Accept-Ranges', 'Content-Length', 'Content-Type'],
});
server.register(helmet_1.default, {
    global: true,
    contentSecurityPolicy: false,
    crossOriginEmbedderPolicy: false,
    crossOriginOpenerPolicy: false, // Allows Google OAuth popup window.closed check
    crossOriginResourcePolicy: { policy: "cross-origin" },
    frameguard: { action: 'sameorigin' },
    noSniff: true,
    referrerPolicy: { policy: 'strict-origin-when-cross-origin' }
});
// CSRF check hook for state-changing browser requests
server.addHook('onRequest', async (request, reply) => {
    const method = request.method.toUpperCase();
    if (['POST', 'PUT', 'PATCH', 'DELETE'].includes(method)) {
        const url = request.url;
        // Allow public webhooks
        if (url.startsWith('/webhooks') || url.startsWith('/api/webhooks')) {
            return;
        }
        const origin = request.headers.origin;
        if (origin && !isOriginAllowed(origin)) {
            server.log.warn(`[CSRF] Blocked cross-origin request from: ${origin} to ${url}`);
            return reply.status(403).send({
                statusCode: 403,
                error: 'Forbidden',
                message: 'Cross-origin request blocked.'
            });
        }
    }
});
// Real-time backend request and response logging to logBuffer for Admin Telemetry
server.addHook('onResponse', (request, reply, done) => {
    const status = reply.statusCode;
    const method = request.method;
    const url = request.url;
    // Filter out internal high-frequency poll/stream/health checks
    if (url.startsWith('/api/admin/database/logs') || url === '/health') {
        done();
        return;
    }
    const elapsed = Math.round(reply.elapsedTime);
    const level = status >= 500 ? 'ERROR' : status >= 400 ? 'WARN' : 'INFO';
    const category = url.startsWith('/api/auth') ? 'AUTH' : (url.startsWith('/api/admin') ? 'DATABASE' : 'HTTP');
    log_buffer_1.logBuffer.add({
        level,
        category,
        message: `[${method}] ${url} -> ${status} (${elapsed}ms)`,
        details: {
            method,
            url,
            statusCode: status,
            elapsedMs: elapsed,
            ip: request.ip
        }
    });
    done();
});
server.setErrorHandler((error, request, reply) => {
    const origin = request.headers.origin;
    if (origin && isOriginAllowed(origin)) {
        reply.header('Access-Control-Allow-Origin', origin);
        reply.header('Access-Control-Allow-Credentials', 'true');
    }
    server.log.error(error);
    log_buffer_1.logBuffer.add({
        level: 'ERROR',
        category: 'HTTP',
        message: `[ERROR ${error.statusCode || 500}] ${request.method} ${request.url} - ${error.message}`,
        details: { stack: error.stack }
    });
    const statusCode = error.statusCode || 500;
    const isProd = env_1.config.NODE_ENV === 'production';
    reply.status(statusCode).send({
        statusCode,
        error: error.name || (statusCode >= 500 ? 'Internal Server Error' : 'Bad Request'),
        message: isProd && statusCode >= 500 ? 'An unexpected error occurred' : (error.message || 'An unexpected error occurred')
    });
});
server.register(sensible_1.default);
server.register(cookie_1.default);
server.register(static_1.default, {
    root: path_1.default.join(__dirname, '../public'),
    prefix: '/public/',
    setHeaders: (reply) => {
        reply.header('Access-Control-Allow-Origin', '*');
        reply.header('Access-Control-Allow-Methods', 'GET, OPTIONS');
        reply.header('Cross-Origin-Resource-Policy', 'cross-origin');
    }
});
server.register(multipart_1.default, {
    limits: {
        fileSize: 100 * 1024 * 1024, // 100MB
        fieldSize: 150 * 1024 * 1024 // 150MB
    }
});
server.register(websocket_1.default);
server.register(jwt_1.default, {
    secret: env_1.config.JWT_SECRET,
});
const auth_routes_1 = require("./routes/auth.routes");
const track_routes_1 = require("./routes/track.routes");
const search_routes_1 = require("./routes/search.routes");
const playlist_routes_1 = require("./routes/playlist.routes");
const album_routes_1 = require("./routes/album.routes");
const billing_routes_1 = require("./routes/billing.routes");
const analytics_routes_1 = require("./routes/analytics.routes");
const metadata_routes_1 = require("./routes/metadata.routes");
const homepage_routes_1 = require("./routes/homepage.routes");
const utils_routes_1 = require("./routes/utils.routes");
const webhook_routes_1 = require("./routes/webhook.routes");
const artist_routes_1 = require("./routes/artist.routes");
const notification_routes_1 = require("./routes/notification.routes");
const settings_routes_1 = require("./routes/settings.routes");
const auth_1 = require("./middleware/auth");
const preferences_routes_1 = require("./routes/preferences.routes");
const activity_routes_1 = require("./routes/activity.routes");
const queue_routes_1 = require("./routes/queue.routes");
const together_routes_1 = require("./routes/together.routes");
const together_v1_routes_1 = require("./routes/together-v1.routes");
const room_lifecycle_scheduler_1 = require("./services/together/room-lifecycle.scheduler");
const together_ws_1 = require("./websocket/together-ws");
const scheduled_publish_service_1 = require("./services/scheduled-publish.service");
const share_routes_1 = require("./routes/share.routes");
const follow_routes_1 = require("./routes/follow.routes");
const day_mix_routes_1 = require("./routes/day-mix.routes");
const blend_routes_1 = require("./routes/blend.routes");
const replay_routes_1 = require("./routes/replay.routes");
const social_routes_1 = require("./routes/social.routes");
const profile_routes_1 = require("./routes/profile.routes");
const jsonStore_1 = require("./store/jsonStore");
const me_routes_1 = require("./routes/me.routes");
const library_routes_1 = require("./routes/library.routes");
const discovery_routes_1 = require("./routes/discovery.routes");
const database_admin_routes_1 = require("./routes/database-admin.routes");
const lyrics_pipeline_routes_1 = require("./routes/lyrics-pipeline.routes");
const tidal_routes_1 = require("./routes/tidal.routes");
const feedback_routes_1 = require("./routes/feedback.routes");
server.register(auth_1.authMiddleware);
server.addHook("preSerialization", async (req, reply, payload) => {
    if (req.method !== "GET" || reply.statusCode !== 200 || req.headers["x-zenify-platform"] !== "web" ||
        !/^\/api\/(?:homepage|search|queue|playlists|tracks|albums|artists)\//.test(req.url))
        return payload;
    return (0, web_credits_js_1.repairWebCredits)(payload);
});
server.register(auth_routes_1.authRoutes, { prefix: '/api/auth' });
server.register(track_routes_1.trackRoutes, { prefix: '/api/tracks' });
server.register(search_routes_1.searchRoutes, { prefix: '/api/search' });
server.register(playlist_routes_1.playlistRoutes, { prefix: '/api/playlists' });
server.register(album_routes_1.albumRoutes, { prefix: '/api/albums' });
server.register(billing_routes_1.billingRoutes, { prefix: '/api/billing' });
server.register(analytics_routes_1.analyticsRoutes, { prefix: '/api/analytics' });
server.register(metadata_routes_1.metadataRoutes, { prefix: '/api/metadata' });
server.register(homepage_routes_1.homepageRoutes, { prefix: '/api/homepage' });
server.register(settings_routes_1.settingsRoutes, { prefix: '/api/settings' });
server.register(utils_routes_1.utilsRoutes, { prefix: '/api/utils' });
server.register(webhook_routes_1.webhookRoutes, { prefix: '/webhooks' });
server.register(artist_routes_1.artistRoutes, { prefix: '/api/artists' });
server.register(notification_routes_1.notificationRoutes, { prefix: '/api/notifications' });
server.register(preferences_routes_1.preferencesRoutes, { prefix: '/api/preferences' });
server.register(activity_routes_1.activityRoutes, { prefix: '/api/activity' });
server.register(queue_routes_1.queueRoutes, { prefix: '/api/queue' });
server.register(together_routes_1.togetherRoutes, { prefix: '/api/together' });
server.register(together_v1_routes_1.togetherV1Routes, { prefix: '/api/v1/together' });
server.register(together_v1_routes_1.togetherPublicRoutes);
server.register(together_ws_1.registerTogetherWebSocket);
server.register(share_routes_1.shareRoutes);
server.register(follow_routes_1.followRoutes, { prefix: '/api/me' });
server.register(day_mix_routes_1.dayMixRoutes, { prefix: '/api/me' });
server.register(blend_routes_1.blendRoutes, { prefix: '/api/me' });
server.register(async (replayApp) => {
    const replayDataDir = process.env.REPLAY_DATA_DIR || path_1.default.join(process.cwd(), 'data', 'replay');
    const [socialStore, profileStore] = await Promise.all([
        new jsonStore_1.JsonStore(path_1.default.join(replayDataDir, 'social.json'), social_routes_1.emptySocialState).init(),
        new jsonStore_1.JsonStore(path_1.default.join(replayDataDir, 'profiles.json'), profile_routes_1.emptyProfileState).init(),
    ]);
    const extractJwtUser = async (req) => {
        try {
            if (req.headers.authorization) {
                await req.jwtVerify();
            }
            else if (req.cookies?.accessToken) {
                req.user = await server.jwt.verify(req.cookies.accessToken);
            }
            else {
                return null;
            }
            const u = req.user;
            const id = u?.id ?? u?.userId ?? u?.sub;
            return id ? { id: String(id) } : null;
        }
        catch {
            return null;
        }
    };
    const publicWebUrl = process.env.PUBLIC_WEB_URL || 'https://listenzenify.vercel.app';
    await replayApp.register(replay_routes_1.replayRoutes, { prefix: '/api/replay', optionalAuthenticate: server.optionalAuthenticate });
    await replayApp.register((0, social_routes_1.socialRoutes)({ store: socialStore, auth: extractJwtUser, publicBaseUrl: publicWebUrl }), { prefix: '/api/replay' });
    await replayApp.register((0, profile_routes_1.profileRoutes)({ store: profileStore, auth: extractJwtUser }), { prefix: '/api/replay' });
    await replayApp.register((0, social_routes_1.socialPublicRoutes)({ store: socialStore, webBaseUrl: publicWebUrl }));
});
server.register(me_routes_1.meRoutes, { prefix: '/api/me' });
server.register(library_routes_1.libraryRoutes, { prefix: '/api/me/library' });
server.register(feedback_routes_1.feedbackRoutes, { prefix: '/api/me' });
server.register(discovery_routes_1.discoveryRoutes, { prefix: '/api/discover' });
server.register(database_admin_routes_1.databaseAdminRoutes, { prefix: '/api/admin/database' });
server.register(lyrics_pipeline_routes_1.lyricsPipelineRoutes, { prefix: '/api' });
server.register(tidal_routes_1.tidalRoutes, { prefix: '/api/tidal' });
server.get('/health', async () => {
    return { status: 'ok' };
});
server.get('/time', async () => {
    return { serverNowMs: Date.now() };
});
server.get('/api/time', async () => {
    return { serverNowMs: Date.now() };
});
server.post('/api/diag', async (request, reply) => {
    const body = request.body;
    if (body) {
        server.log.warn({ diag: body }, '[Diagnostics] Device playback failure reported');
        log_buffer_1.logBuffer.add({
            level: 'WARN',
            category: 'SYSTEM',
            message: `[DIAG] ${body.code || 'UNKNOWN'} (${body.layer || 'unknown'}) - ${body.httpStatus || ''}`,
            details: body,
        });
    }
    return { ok: true };
});
const defaultRemoteConfig = {
    version: 2036,
    streamMode: 'device',
    resolver: {
        maxConcurrentResolves: 2,
        urlSafetyMarginSec: 600,
        breakerThreshold: 5,
        baseCooldownSec: 30,
        maxCooldownSec: 1800,
        preResolveCount: 1,
    },
    innertube: {
        clientVersion: '1.20241101.01.00',
        maxAttempts: 3,
        bucketCapacity: 6,
        refillPerSecond: 2.5,
    },
    killSwitches: {
        cloudFallback: false,
        remoteSuggestions: false,
        charts: false,
        newReleases: false,
        preResolve: false,
        homeFeed: false,
    },
    minAppVersion: '1.0.12',
    latestAppVersion: '1.11.25',
    isForceUpdate: false,
    releaseDate: 'December 11, 2026',
    releaseTime: '06:35 PM IST',
    updateUrl: 'https://github.com/hackerstudent29/Zenify/releases/download/v1.11.25/zenify-v1.11.25.apk',
    features: [
        'Room Together V2 & Live Voice Chat: Brand-new 8-screen social listening experience with Room Presets, Live Stage, Friends & Music Compatibility, Group Blend, Scheduled Parties, Pass the AUX, DJ Battle, Room Wrapped, and crystal-clear voice chat that keeps your music sounding rich',
        'Animated Artist Video Banners & Redesigned Charts: Artist pages now feature animated Apple Music motion video banners, and Charts pages match Zenify\'s clean hero layout with Music Videos and Featured Artists',
        'Redesigned Home, Search, Library, Radio & Playlists: Shorter Home greeting, sticky search bars inside Library sub-pages, automatic cover art for your local phone songs on Radio, and a cleaner Playlist page',
        'Selectable Synced Lyrics Sources: Switch between 7 lyrics sources right from the player menu or Settings with instant reload',
        'Ambient Color Default & Cloud Settings Sync: Artist, Album, Singles, and Playlist pages now default to the clean Ambient Color background, and your settings, profile, and lyrics preferences sync to your account across logins',
    ],
    fixes: [
        'Fixed lyrics not loading automatically when the next song plays on mobile data',
        'Fixed local phone songs and videos missing cover art on the Radio tab',
        'Fixed voice chat lowering music quality to a telephone-call sound and improved seekbar sync in Room Together',
        'Fixed Tamil and Arabic lyrics spacing and readability',
    ],
    improvements: [
        'Lighter, ultra-compressed 28.9 MB download (down from 101.9 MB) with on-demand motion artwork',
        'Smoother floating dock animations, updated Liquid Glass look across menus and dropdowns, and a live preview in the Glass Customizer',
        'Fresh-start cache cleanup on update while keeping all your listening history, downloads, favorites, and playlists safe',
    ],
    releaseNotes: '🎉 Zenify v1.11.25 (Stable Release) is here!\n• Room Together V2: Full 8-screen social experience with crystal-clear Live Voice Chat, Pass the AUX, DJ Battle, Group Blend & Room Wrapped\n• Animated Artist Video Banners & Redesigned Charts, Home, Library, Radio & Playlists\n• Pick your Lyrics Source anytime + fixed automatic lyrics on mobile data\n• Ambient Color default background, smoother Liquid Glass & Cloud Settings Sync across logins\n• Lighter 28.9 MB Stable APK + fresh cache start (keeps your history, downloads & favorites safe)\n\n💗 Built by one student since Feb 2026 (10+ months & counting). If Zenify brings you joy, consider sponsoring to help keep Zenify alive, support my education, cover maintenance, and help me get a better laptop: github.com/sponsors/hackerstudent29',
    message: 'Zenify v1.11.25 (Stable) is now available! Built by one student over 10+ months — update for Room Together V2 with Live Voice Chat, animated Artist banners, redesigned pages, and a lighter 28.9 MB download. Support the solo developer at github.com/sponsors/hackerstudent29.',
};
server.get('/download/app', async (request, reply) => {
    const apkPath = path_1.default.join(__dirname, '../public/downloads/zenify.apk');
    if (fs_1.default.existsSync(apkPath)) {
        reply.header('Content-Disposition', 'attachment; filename="zenify-v1.11.25.apk"');
        reply.header('Content-Type', 'application/vnd.android.package-archive');
        return reply.sendFile('downloads/zenify.apk');
    }
    return reply.redirect(defaultRemoteConfig.updateUrl);
});
server.get('/api/download/app', async (request, reply) => {
    const apkPath = path_1.default.join(__dirname, '../public/downloads/zenify.apk');
    if (fs_1.default.existsSync(apkPath)) {
        reply.header('Content-Disposition', 'attachment; filename="zenify-v1.11.25.apk"');
        reply.header('Content-Type', 'application/vnd.android.package-archive');
        return reply.sendFile('downloads/zenify.apk');
    }
    return reply.redirect(defaultRemoteConfig.updateUrl);
});
server.get('/remote_config.json', async () => {
    return defaultRemoteConfig;
});
server.get('/api/config', async () => {
    return defaultRemoteConfig;
});
server.get('/', async () => {
    return {
        name: 'Zenify API',
        version: '1.11.25',
        status: 'ok',
        message: 'Zenify API is running 🎵',
        website: 'https://listenzenify.vercel.app',
        llms: 'https://listenzenify.vercel.app/llms.txt',
        sitemap: 'https://listenzenify.vercel.app/sitemap.xml',
        documentation: '/documentation',
    };
});
server.get('/robots.txt', async (_req, reply) => {
    return reply
        .type('text/plain; charset=utf-8')
        .send('User-agent: *\nAllow: /.well-known/\nAllow: /room/\nDisallow: /api/\n');
});
const cron_service_1 = require("./services/cron.service");
const start = async () => {
    try {
        await server.listen({ port: env_1.config.PORT, host: '0.0.0.0' });
        room_lifecycle_scheduler_1.RoomLifecycleScheduler.start();
        server.log.info(`Server listening on port ${env_1.config.PORT}`);
        log_buffer_1.logBuffer.add({ level: 'INFO', category: 'SYSTEM', message: `Zenify API listening on port ${env_1.config.PORT} (${env_1.config.NODE_ENV})` });
        // Start scheduled publishing service
        scheduled_publish_service_1.ScheduledPublishService.start();
        server.log.info('Scheduled publishing service started');
        // Start Cron jobs (AI & Deepgram background pipelines are disabled)
        cron_service_1.CronService.init();
        server.log.info('CronService initialized');
    }
    catch (err) {
        server.log.error(err);
        process.exit(1);
    }
};
start();
