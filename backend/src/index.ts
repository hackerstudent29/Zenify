import fastify from 'fastify';
import cors from '@fastify/cors';
import helmet from '@fastify/helmet';
import sensible from '@fastify/sensible';
import jwt from '@fastify/jwt';
import cookie from '@fastify/cookie';
import { serializerCompiler, validatorCompiler, ZodTypeProvider } from 'fastify-type-provider-zod';
import fastifyStatic from '@fastify/static';
import fastifyMultipart from '@fastify/multipart';
import websocket from '@fastify/websocket';
import path from 'path';
import fs from 'fs';
import { config } from './config/env';
import { logBuffer } from './utils/log-buffer';

// Global uncaught exceptions and unhandled rejections safety net
process.on('unhandledRejection', (reason, promise) => {
    console.error('[UNHANDLED REJECTION] Prevented server crash:', reason);
    logBuffer.add({
        level: 'ERROR',
        category: 'SYSTEM',
        message: `[UNHANDLED REJECTION] ${String(reason)}`
    });
});

process.on('uncaughtException', (error) => {
    console.error('[UNCAUGHT EXCEPTION] Prevented server crash:', error);
    logBuffer.add({
        level: 'ERROR',
        category: 'SYSTEM',
        message: `[UNCAUGHT EXCEPTION] ${error?.message || String(error)}`
    });
});

// BigInt Serialization Polyfill
(BigInt.prototype as any).toJSON = function () {
    return this.toString();
};

import dns from 'dns';
dns.setDefaultResultOrder('ipv4first');

const server = fastify({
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
}).withTypeProvider<ZodTypeProvider>();

server.setValidatorCompiler(validatorCompiler);
server.setSerializerCompiler(serializerCompiler);

import rateLimit from '@fastify/rate-limit';

server.register(rateLimit, {
    max: 300, // 300 requests per minute per IP for high-concurrency browsing
    timeWindow: '1 minute',
    allowList: (req) =>
        req.method === 'OPTIONS' ||
        ['127.0.0.1', '::1'].includes(req.ip),
    errorResponseBuilder: (request, context) => ({
        statusCode: 429,
        error: 'Too Many Requests',
        message: `Rate limit exceeded. Try again in ${Math.ceil(context.ttl / 1000)} seconds.`,
    })
});

function isOriginAllowed(origin: string | undefined): boolean {
    // Native Android app requests have no browser Origin header.
    if (!origin) return true;
    // Allow all local development origins (Flutter Chrome :8085, Preview :8080, Vite :5173, etc.)
    if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) {
        return true;
    }
    const allowedOrigins = [
        ...config.FRONTEND_URL.split(','),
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

    const isVercel = (
        origin === 'https://listenzenify.vercel.app' ||
        origin === 'https://listenzenify.com' ||
        /^https:\/\/listenzenify[a-z0-9-]*\.vercel\.app$/.test(origin) ||
        /^https:\/\/zenify[a-z0-9-]*\.vercel\.app$/.test(origin)
    );

    return allowedOrigins.includes(origin) || isVercel;
}

server.register(cors, {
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
        'Idempotency-Key', 'X-Timezone', 'X-Together-Ticket', 'X-Guest-Id', 'X-Guest-Name', 'X-Device-Key'
    ],
    exposedHeaders: ['Content-Range', 'Accept-Ranges', 'Content-Length', 'Content-Type'],
});

server.register(helmet, {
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

    logBuffer.add({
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

server.setErrorHandler((error: any, request, reply) => {
    const origin = request.headers.origin;
    if (origin && isOriginAllowed(origin)) {
        reply.header('Access-Control-Allow-Origin', origin);
        reply.header('Access-Control-Allow-Credentials', 'true');
    }
    server.log.error(error);
    logBuffer.add({
        level: 'ERROR',
        category: 'HTTP',
        message: `[ERROR ${error.statusCode || 500}] ${request.method} ${request.url} - ${error.message}`,
        details: { stack: error.stack }
    });
    const statusCode = error.statusCode || 500;
    const isProd = config.NODE_ENV === 'production';
    reply.status(statusCode).send({
        statusCode,
        error: error.name || (statusCode >= 500 ? 'Internal Server Error' : 'Bad Request'),
        message: isProd && statusCode >= 500 ? 'An unexpected error occurred' : (error.message || 'An unexpected error occurred')
    });
});

server.register(sensible);

server.register(cookie);

server.register(fastifyStatic, {
    root: path.join(__dirname, '../public'),
    prefix: '/public/',
    setHeaders: (reply) => {
        reply.header('Access-Control-Allow-Origin', '*');
        reply.header('Access-Control-Allow-Methods', 'GET, OPTIONS');
        reply.header('Cross-Origin-Resource-Policy', 'cross-origin');
    }
});

server.register(fastifyMultipart, {
    limits: {
        fileSize: 100 * 1024 * 1024, // 100MB
        fieldSize: 150 * 1024 * 1024 // 150MB
    }
});

server.register(websocket);

server.register(jwt, {
    secret: config.JWT_SECRET,
});

import { authRoutes } from './routes/auth.routes';
import { trackRoutes } from './routes/track.routes';
import { searchRoutes } from './routes/search.routes';
import { playlistRoutes } from './routes/playlist.routes';
import { albumRoutes } from './routes/album.routes';
import { billingRoutes } from './routes/billing.routes';
import { analyticsRoutes } from './routes/analytics.routes';
import { metadataRoutes } from './routes/metadata.routes';
import { homepageRoutes } from './routes/homepage.routes';
import { utilsRoutes } from './routes/utils.routes';
import { webhookRoutes } from './routes/webhook.routes';
import { artistRoutes } from './routes/artist.routes';
import { notificationRoutes } from './routes/notification.routes';
import { settingsRoutes } from './routes/settings.routes';
import { authMiddleware } from './middleware/auth';
import { preferencesRoutes } from './routes/preferences.routes';
import { activityRoutes } from './routes/activity.routes';
import { queueRoutes } from './routes/queue.routes';
import { togetherRoutes } from './routes/together.routes';
import { togetherPublicRoutes, togetherV1Routes } from './routes/together-v1.routes';
import { RoomLifecycleScheduler } from './services/together/room-lifecycle.scheduler';
import { registerTogetherWebSocket } from './websocket/together-ws';
import { ScheduledPublishService } from './services/scheduled-publish.service';
import { shareRoutes } from './routes/share.routes';
import { followRoutes } from './routes/follow.routes';
import { dayMixRoutes } from './routes/day-mix.routes';
import { blendRoutes } from './routes/blend.routes';
import { replayRoutes } from './routes/replay.routes';
import { emptySocialState, socialPublicRoutes, socialRoutes, type SocialState } from './routes/social.routes';
import { emptyProfileState, profileRoutes, type ProfileState } from './routes/profile.routes';
import type { Authenticator } from './auth/auth';
import { JsonStore } from './store/jsonStore';
import { meRoutes } from './routes/me.routes';
import { libraryRoutes } from './routes/library.routes';
import { discoveryRoutes } from './routes/discovery.routes';
import { databaseAdminRoutes } from './routes/database-admin.routes';
import { lyricsPipelineRoutes } from './routes/lyrics-pipeline.routes';
import { tidalRoutes } from './routes/tidal.routes';
import { feedbackRoutes } from './routes/feedback.routes';

server.register(authMiddleware);

server.register(authRoutes, { prefix: '/api/auth' });
server.register(trackRoutes, { prefix: '/api/tracks' });
server.register(searchRoutes, { prefix: '/api/search' });
server.register(playlistRoutes, { prefix: '/api/playlists' });
server.register(albumRoutes, { prefix: '/api/albums' });
server.register(billingRoutes, { prefix: '/api/billing' });
server.register(analyticsRoutes, { prefix: '/api/analytics' });
server.register(metadataRoutes, { prefix: '/api/metadata' });
server.register(homepageRoutes, { prefix: '/api/homepage' });
server.register(settingsRoutes, { prefix: '/api/settings' });
server.register(utilsRoutes, { prefix: '/api/utils' });
server.register(webhookRoutes, { prefix: '/webhooks' });
server.register(artistRoutes, { prefix: '/api/artists' });
server.register(notificationRoutes, { prefix: '/api/notifications' });
server.register(preferencesRoutes, { prefix: '/api/preferences' });
server.register(activityRoutes, { prefix: '/api/activity' });
server.register(queueRoutes, { prefix: '/api/queue' });
server.register(togetherRoutes, { prefix: '/api/together' });
server.register(togetherV1Routes, { prefix: '/api/v1/together' });
server.register(togetherPublicRoutes);
server.register(registerTogetherWebSocket);
server.register(shareRoutes);
server.register(followRoutes, { prefix: '/api/me' });
server.register(dayMixRoutes, { prefix: '/api/me' });
server.register(blendRoutes, { prefix: '/api/me' });
server.register(async (replayApp) => {
    const replayDataDir = process.env.REPLAY_DATA_DIR || path.join(process.cwd(), 'data', 'replay');
    const [socialStore, profileStore] = await Promise.all([
        new JsonStore<SocialState>(path.join(replayDataDir, 'social.json'), emptySocialState).init(),
        new JsonStore<ProfileState>(path.join(replayDataDir, 'profiles.json'), emptyProfileState).init(),
    ]);

    const extractJwtUser: Authenticator = async (req) => {
        try {
            if (req.headers.authorization) {
                await req.jwtVerify();
            } else if ((req as any).cookies?.accessToken) {
                (req as any).user = await server.jwt.verify((req as any).cookies.accessToken);
            } else {
                return null;
            }
            const u = (req as any).user;
            const id = u?.id ?? u?.userId ?? u?.sub;
            return id ? { id: String(id) } : null;
        } catch {
            return null;
        }
    };

    const publicWebUrl = process.env.PUBLIC_WEB_URL || 'https://listenzenify.vercel.app';

    await replayApp.register(replayRoutes, { prefix: '/api/replay', optionalAuthenticate: server.optionalAuthenticate });
    await replayApp.register(socialRoutes({ store: socialStore, auth: extractJwtUser, publicBaseUrl: publicWebUrl }), { prefix: '/api/replay' });
    await replayApp.register(profileRoutes({ store: profileStore, auth: extractJwtUser }), { prefix: '/api/replay' });
    await replayApp.register(socialPublicRoutes({ store: socialStore, webBaseUrl: publicWebUrl }));
});
server.register(meRoutes, { prefix: '/api/me' });
server.register(libraryRoutes, { prefix: '/api/me/library' });
server.register(feedbackRoutes, { prefix: '/api/me' });
server.register(discoveryRoutes, { prefix: '/api/discover' });
server.register(databaseAdminRoutes, { prefix: '/api/admin/database' });
server.register(lyricsPipelineRoutes, { prefix: '/api' });
server.register(tidalRoutes, { prefix: '/api/tidal' });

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
    const body = request.body as any;
    if (body) {
        server.log.warn({ diag: body }, '[Diagnostics] Device playback failure reported');
        logBuffer.add({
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
    latestAppVersion: '1.11.24',
    isForceUpdate: false,
    releaseDate: 'December 5, 2026',
    releaseTime: '11:10 PM IST',
    updateUrl: 'https://github.com/hackerstudent29/Zenify/releases/download/v1.11.24/zenify-v1.11.24.apk',
    features: [
        'Offline Tab, Favorites & Menu: Scan and play local phone songs & videos via Android MediaStore with isolated Offline Favorites and Three-Dot Menu, zero internet usage',
        'Personalized Home & Smart Queue: Home songs, albums, singles, and artists now load live from InnerTube using your languages, region, genres, favorite artists, and listening history, alongside YT Music Related-tab queue radio',
        'Adaptive Auto-Crossfade & Visual Preview: 22+ transition curves (Bass Swap, R&B Glide, Vinyl Brake, Tape Stop, Echo Out, Frequency Bloom & more) with live animated curve previews in Settings',
        'Upgraded Lyrics Engine & Crossfade Continuation: Smoother word-by-word climbing animations, tap-to-seek on any passed line, live-timed next-song lyrics during crossfade, and persistent per-track timing offsets',
        'Profile Zenify Links: Quick access to Zenify\'s GitHub repository (Star the repo) and listenzenify.vercel.app/updates right below your profile',
    ],
    fixes: [
        'Fixed Home shelves showing generic feeds instead of your selected language, region, genre, artist, and listening history preferences, and auto-scrolled reordered Home cards back to the first slot',
        'Fixed Smart Queue pulling wrong languages or BGM/hero-entry tracks after calm or romantic songs by adding WatchNext Related-tab matching, vibe inference, and strict BGM/language guards',
        'Fixed dense word-by-word lyrics lag, skipped climb animations, and tap-to-seek not returning to passed lines',
        'Fixed cross-language lyrics mismatches on multi-artist tracks and isolated local device media from online lookups, telemetry, or autoplay mixing',
        'Fixed modal sheet layering, Crossfade settings overflows, Bluetooth pause controls, and local file:// artwork rendering',
    ],
    improvements: [
        'Optimized lyrics rendering by memoizing unchanged lyric rows, clamping offscreen blur layers, and stabilizing climb durations',
        'Applied storage & battery optimizations with bounded media/artwork disk caches and reduced background polling',
        'Refined Home Moods & Genres poster cards, PlayerShell, QueuePanel, and Search history handling',
        'Enjoying Zenify? Share the app with your friends and help Zenify reach a global audience!',
    ],
    releaseNotes: '🎉 Zenify v1.11.24 is now live!\n• Live InnerTube Home personalization (languages, region, genres, artists & history) + auto-scroll to promoted cards\n• Smarter Queue via YT Music Related tab with strict language, vibe & BGM/theme filtering\n• Silky-smooth word-by-word lyrics (fixed FPS lag, climb transitions, tap-to-seek on passed lines & crossfade continuation)\n• Offline Tab with isolated Favorites & menu, Adaptive Auto-Crossfade (22+ styles), and Profile GitHub/Updates links\n• Storage & battery optimizations across audio, video, and artwork caches\n\n🌍 Loving Zenify? Share the app with your friends so we can reach a global audience!',
    message: 'Update to Zenify v1.11.24 for live InnerTube Home & Queue personalization, lag-free word-by-word lyrics with fixed tap-to-seek, Offline Favorites, Adaptive Auto-Crossfade, and battery/storage optimizations.',
};

server.get('/download/app', async (request, reply) => {
    const apkPath = path.join(__dirname, '../public/downloads/zenify.apk');
    if (fs.existsSync(apkPath)) {
        reply.header('Content-Disposition', 'attachment; filename="zenify-v1.11.24.apk"');
        reply.header('Content-Type', 'application/vnd.android.package-archive');
        return reply.sendFile('downloads/zenify.apk');
    }
    return reply.redirect(defaultRemoteConfig.updateUrl);
});

server.get('/api/download/app', async (request, reply) => {
    const apkPath = path.join(__dirname, '../public/downloads/zenify.apk');
    if (fs.existsSync(apkPath)) {
        reply.header('Content-Disposition', 'attachment; filename="zenify-v1.11.24.apk"');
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
        version: '1.11.24',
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

import { CronService } from './services/cron.service';

const start = async () => {
    try {
        await server.listen({ port: config.PORT, host: '0.0.0.0' });
        RoomLifecycleScheduler.start();
        server.log.info(`Server listening on port ${config.PORT}`);
        logBuffer.add({ level: 'INFO', category: 'SYSTEM', message: `Zenify API listening on port ${config.PORT} (${config.NODE_ENV})` });

        // Start scheduled publishing service
        ScheduledPublishService.start();
        server.log.info('Scheduled publishing service started');

        // Start Cron jobs (AI & Deepgram background pipelines are disabled)
        CronService.init();
        server.log.info('CronService initialized');
    } catch (err) {
        server.log.error(err);
        process.exit(1);
    }
};

start();
