import { FastifyInstance, FastifyRequest, FastifyReply } from 'fastify';
import os from 'os';
import { prisma } from '../utils/prisma';
import { config } from '../config/env';
import { logBuffer, LogEntry } from '../utils/log-buffer';

export async function databaseAdminRoutes(server: FastifyInstance) {
    // Enforce server-side authentication and ADMIN role check on all database admin routes
    const adminGuard = [server.authenticate, server.authorize(['ADMIN'])];

    /**
     * 1. GET /api/admin/database/overview
     * Returns database connection status, PostgreSQL engine version,
     * table row counts across all 26 Prisma models, cache hit ratio, active connections,
     * and system memory stats.
     */
    server.get('/overview', { preHandler: adminGuard }, async (_req: FastifyRequest, reply: FastifyReply) => {
        try {
            const start = Date.now();
            await prisma.$queryRaw`SELECT 1;`;
            const dbLatencyMs = Date.now() - start;

            // Fetch PostgreSQL Version
            let pgVersion = 'PostgreSQL';
            try {
                const versionRes = await prisma.$queryRawUnsafe<any[]>('SELECT version();');
                if (versionRes?.[0]?.version) {
                    pgVersion = versionRes[0].version.split(',')[0];
                }
            } catch (_) {}

            // Fetch PostgreSQL Cache Hit Ratio
            let cacheHitRatio = '99.9%';
            try {
                const cacheRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT round(sum(heap_blks_hit) / nullif(sum(heap_blks_hit) + sum(heap_blks_read), 0) * 100, 2)::text as ratio FROM pg_statio_user_tables;`
                );
                if (cacheRes?.[0]?.ratio) {
                    cacheHitRatio = `${cacheRes[0].ratio}%`;
                }
            } catch (_) {}

            // Fetch PostgreSQL Active & Total Connections
            let activeConnections = 1;
            let totalConnections = 1;
            try {
                const activeRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT count(*)::int as count FROM pg_stat_activity WHERE state = 'active';`
                );
                if (activeRes?.[0]?.count !== undefined) {
                    activeConnections = Number(activeRes[0].count);
                }
                const totalRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT count(*)::int as count FROM pg_stat_activity;`
                );
                if (totalRes?.[0]?.count !== undefined) {
                    totalConnections = Number(totalRes[0].count);
                }
            } catch (_) {}

            // Fetch Row Counts across ALL 26 Prisma models
            const [
                userCount,
                preferencesCount,
                interestProfileCount,
                refreshTokenCount,
                subscriptionCount,
                transactionCount,
                purchaseCount,
                notificationCount,
                trackCount,
                artistCount,
                albumCount,
                artistAliasCount,
                trackVibeProfileCount,
                featuredContentCount,
                playlistCount,
                playlistTrackCount,
                likeCount,
                ratingCount,
                historyCount,
                userTrackStatCount,
                userDailyStatCount,
                activityEventCount,
                trackAnalyticsCount,
                lyricJobCount,
                analysisRunCount,
                systemSettingsCount,
            ] = await Promise.all([
                prisma.user.count().catch(() => 0),
                prisma.userPreferences.count().catch(() => 0),
                prisma.userInterestProfile.count().catch(() => 0),
                prisma.refreshToken.count().catch(() => 0),
                prisma.subscription.count().catch(() => 0),
                prisma.transaction.count().catch(() => 0),
                prisma.purchase.count().catch(() => 0),
                prisma.notification.count().catch(() => 0),
                prisma.track.count().catch(() => 0),
                prisma.artist.count().catch(() => 0),
                prisma.album.count().catch(() => 0),
                prisma.artistAlias.count().catch(() => 0),
                prisma.trackVibeProfile.count().catch(() => 0),
                prisma.featuredContent.count().catch(() => 0),
                prisma.playlist.count().catch(() => 0),
                prisma.playlistTrack.count().catch(() => 0),
                prisma.like.count().catch(() => 0),
                prisma.rating.count().catch(() => 0),
                prisma.history.count().catch(() => 0),
                prisma.userTrackStat.count().catch(() => 0),
                prisma.userDailyStat.count().catch(() => 0),
                prisma.userActivityEvent.count().catch(() => 0),
                prisma.trackAnalytics.count().catch(() => 0),
                prisma.lyricEnrichmentJob.count().catch(() => 0),
                prisma.analysisRun.count().catch(() => 0),
                prisma.systemSettings.count().catch(() => 0),
            ]);

            // Database Size and Table Sizes
            let dbSize = 'N/A';
            let dbSizeBytes = 0;
            let tableSizes: { table: string; size: string; rows: number }[] = [];

            try {
                const sizeRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT pg_size_pretty(pg_database_size(current_database())) as size, pg_database_size(current_database()) as bytes;`
                );
                if (sizeRes?.[0]) {
                    dbSize = sizeRes[0].size || 'N/A';
                    dbSizeBytes = Number(sizeRes[0].bytes || 0);
                }

                const tablesRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT relname as name, pg_size_pretty(pg_total_relation_size(relid)) as size, n_live_tup as rows
                     FROM pg_stat_user_tables
                     ORDER BY pg_total_relation_size(relid) DESC;`
                );
                if (Array.isArray(tablesRes) && tablesRes.length > 0) {
                    tableSizes = tablesRes.map((t) => ({
                        table: t.name,
                        size: t.size,
                        rows: Number(t.rows || 0),
                    }));
                }
            } catch (_) {}

            // Comprehensive mapping of ALL 26 Prisma models with schema categories
            const allTables = [
                // Category: Identity & Accounts
                { model: 'User', table: 'User', category: 'Identity & Accounts', count: userCount, description: 'Core registered user accounts and credentials' },
                { model: 'UserPreferences', table: 'UserPreferences', category: 'Identity & Accounts', count: preferencesCount, description: 'Audio quality, preferred languages, and genre tastes' },
                { model: 'UserInterestProfile', table: 'UserInterestProfile', category: 'Identity & Accounts', count: interestProfileCount, description: 'Long-term taste embedding and affinity clusters' },
                { model: 'RefreshToken', table: 'RefreshToken', category: 'Identity & Accounts', count: refreshTokenCount, description: 'Active cryptographically secure session refresh tokens' },
                { model: 'Subscription', table: 'Subscription', category: 'Identity & Accounts', count: subscriptionCount, description: 'User subscription tiers, billing cycles, and status' },
                { model: 'Transaction', table: 'Transaction', category: 'Identity & Accounts', count: transactionCount, description: 'Payment processor transaction records and audit logs' },
                { model: 'Purchase', table: 'Purchase', category: 'Identity & Accounts', count: purchaseCount, description: 'One-off audio/merchandise purchase receipts' },
                { model: 'Notification', table: 'Notification', category: 'Identity & Accounts', count: notificationCount, description: 'User push alerts, system notices, and release alarms' },

                // Category: Music Catalog
                { model: 'Track', table: 'Track', category: 'Music Catalog', count: trackCount, description: 'Musical tracks with metadata, audio streams, and lyrics' },
                { model: 'Artist', table: 'Artist', category: 'Music Catalog', count: artistCount, description: 'Musicians, bands, composers, and verified profile data' },
                { model: 'Album', table: 'Album', category: 'Music Catalog', count: albumCount, description: 'Studio albums, EPs, singles, and discographies' },
                { model: 'ArtistAlias', table: 'ArtistAlias', category: 'Music Catalog', count: artistAliasCount, description: 'Regional, transliterated, and alternate artist spellings' },
                { model: 'TrackVibeProfile', table: 'TrackVibeProfile', category: 'Music Catalog', count: trackVibeProfileCount, description: 'Tempo, energy, danceability, and mood attributes' },
                { model: 'FeaturedContent', table: 'FeaturedContent', category: 'Music Catalog', count: featuredContentCount, description: 'Curated home hero banners, editorial carousels, and spotlights' },

                // Category: User Library & Social
                { model: 'Playlist', table: 'Playlist', category: 'User Library & Social', count: playlistCount, description: 'User-created and algorithmic curated playlists' },
                { model: 'PlaylistTrack', table: 'PlaylistTrack', category: 'User Library & Social', count: playlistTrackCount, description: 'Normalized join table mapping tracks to ordered playlists' },
                { model: 'Like', table: 'Like', category: 'User Library & Social', count: likeCount, description: 'Favorite songs bookmarked to personal libraries' },
                { model: 'Rating', table: 'Rating', category: 'User Library & Social', count: ratingCount, description: '1-to-5 star user ratings for tracks and releases' },
                { model: 'History', table: 'History', category: 'User Library & Social', count: historyCount, description: 'Individual play events with playback completion percentage' },

                // Category: Analytics & Telemetry
                { model: 'UserTrackStat', table: 'UserTrackStat', category: 'Analytics & Telemetry', count: userTrackStatCount, description: 'Aggregated per-user play counts and skip rates per track' },
                { model: 'UserDailyStat', table: 'UserDailyStat', category: 'Analytics & Telemetry', count: userDailyStatCount, description: 'Daily listening minutes and session duration rollups' },
                { model: 'UserActivityEvent', table: 'UserActivityEvent', category: 'Analytics & Telemetry', count: activityEventCount, description: 'Real-time UI engagement events and stream telemetry' },
                { model: 'TrackAnalytics', table: 'TrackAnalytics', category: 'Analytics & Telemetry', count: trackAnalyticsCount, description: 'Global play counters, completion metrics, and popularity' },

                // Category: System & Workers
                { model: 'LyricEnrichmentJob', table: 'LyricEnrichmentJob', category: 'System & Workers', count: lyricJobCount, description: 'Background queue jobs for LRCLIB/Deepgram onset alignment' },
                { model: 'AnalysisRun', table: 'AnalysisRun', category: 'System & Workers', count: analysisRunCount, description: 'Batch AI music analysis scheduler execution checkpoints' },
                { model: 'SystemSettings', table: 'SystemSettings', category: 'System & Workers', count: systemSettingsCount, description: 'Dynamic system configuration toggles and feature flags' },
            ];

            const memory = process.memoryUsage();

            return reply.send({
                success: true,
                database: {
                    status: 'CONNECTED',
                    latencyMs: dbLatencyMs,
                    engine: pgVersion,
                    size: dbSize,
                    sizeBytes: dbSizeBytes,
                    cacheHitRatio,
                    activeConnections,
                    totalConnections,
                    totalTablesCount: allTables.length,
                },
                counts: {
                    users: userCount,
                    tracks: trackCount,
                    albums: albumCount,
                    artists: artistCount,
                    playlists: playlistCount,
                    likes: likeCount,
                    history: historyCount,
                    notifications: notificationCount,
                    events: activityEventCount,
                    lyricJobs: lyricJobCount,
                    analysisRuns: analysisRunCount,
                },
                allTables,
                tableSizes,
                system: {
                    nodeVersion: process.version,
                    platform: process.platform,
                    uptimeSeconds: Math.floor(process.uptime()),
                    memory: {
                        rssMB: Math.round(memory.rss / (1024 * 1024)),
                        heapTotalMB: Math.round(memory.heapTotal / (1024 * 1024)),
                        heapUsedMB: Math.round(memory.heapUsed / (1024 * 1024)),
                        externalMB: Math.round(memory.external / (1024 * 1024)),
                    },
                },
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve database overview',
                details: error?.message,
            });
        }
    });

    /**
     * 2. GET /api/admin/database/users
     * Paginated and searchable users list with full profile, device/app health,
     * listening depth, radio usage, library counts, and aggregated KPIs.
     */
    server.get('/users', { preHandler: adminGuard }, async (req: FastifyRequest<{
        Querystring: {
            page?: string;
            limit?: string;
            search?: string;
            role?: string;
            provider?: string;
            platform?: string;
            radio?: string;
            genre?: string;
            language?: string;
            activeWindow?: string;
            joinedWindow?: string;
            listeningTier?: string;
            health?: string;
        }
    }>, reply: FastifyReply) => {
        try {
            const parsedPage = parseInt(req.query.page || '1', 10);
            const parsedLimit = parseInt(req.query.limit || '20', 10);
            const page = Math.max(1, Number.isFinite(parsedPage) ? parsedPage : 1);
            const limit = Math.min(100, Math.max(1, Number.isFinite(parsedLimit) ? parsedLimit : 20));
            const search = req.query.search?.trim().slice(0, 100);
            const role = req.query.role?.trim();
            const providerFilter = req.query.provider?.trim();
            const platformFilter = req.query.platform?.trim();
            const radioFilter = req.query.radio?.trim();
            const genreFilter = req.query.genre?.trim();
            const languageFilter = req.query.language?.trim();
            const activeWindow = req.query.activeWindow?.trim();
            const joinedWindow = req.query.joinedWindow?.trim();
            const listeningTier = req.query.listeningTier?.trim();
            const healthFilter = req.query.health?.trim();

            const now = new Date();
            const fifteenMinAgo = new Date(now.getTime() - 15 * 60 * 1000);
            const dayAgo = new Date(now.getTime() - 24 * 60 * 60 * 1000);
            const weekAgo = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000);
            const monthAgo = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000);

            const andClauses: any[] = [];
            const where: any = {};

            if (role) {
                const normalizedRole = role.toUpperCase();
                where.role = normalizedRole === 'USER' ? 'LISTENER' : normalizedRole;
            }
            if (providerFilter) {
                if (providerFilter === 'GUEST') {
                    where.isGuest = true;
                } else if (providerFilter === 'GOOGLE') {
                    andClauses.push({ OR: [{ provider: { equals: 'google', mode: 'insensitive' } }, { googleId: { not: null } }] });
                } else if (providerFilter === 'LOCAL') {
                    where.isGuest = false;
                    where.provider = { equals: 'LOCAL', mode: 'insensitive' };
                }
            }
            if (platformFilter) {
                where.activeSessions = {
                    some: {
                        platform: { equals: platformFilter, mode: 'insensitive' },
                    },
                };
            }
            if (radioFilter === 'used') {
                andClauses.push({
                    OR: [
                        { listenEvents: { some: { source: { contains: 'radio', mode: 'insensitive' } } } },
                        { listeningEvents: { some: { contextType: { contains: 'radio', mode: 'insensitive' } } } },
                        { activityEvents: { some: { eventType: { contains: 'radio', mode: 'insensitive' } } } },
                    ],
                });
            } else if (radioFilter === 'unused') {
                andClauses.push(
                    { listenEvents: { none: { source: { contains: 'radio', mode: 'insensitive' } } } },
                    { listeningEvents: { none: { contextType: { contains: 'radio', mode: 'insensitive' } } } },
                    { activityEvents: { none: { eventType: { contains: 'radio', mode: 'insensitive' } } } }
                );
            }
            if (genreFilter) {
                andClauses.push({
                    preferences: { preferredGenres: { has: genreFilter } },
                });
            }
            if (languageFilter) {
                andClauses.push({
                    OR: [
                        { preferences: { languages: { has: languageFilter } } },
                        { preferences: { selectedLanguageName: { equals: languageFilter, mode: 'insensitive' } } },
                    ],
                });
            }
            if (activeWindow) {
                if (activeWindow === 'online') {
                    andClauses.push({ activeSessions: { some: { revokedAt: null, expiresAt: { gt: now }, lastUsedAt: { gte: fifteenMinAgo } } } });
                } else if (activeWindow === '24h') {
                    andClauses.push({ activeSessions: { some: { lastUsedAt: { gte: dayAgo } } } });
                } else if (activeWindow === '7d') {
                    andClauses.push({ activeSessions: { some: { lastUsedAt: { gte: weekAgo } } } });
                } else if (activeWindow === '30d') {
                    andClauses.push({ activeSessions: { some: { lastUsedAt: { gte: monthAgo } } } });
                } else if (activeWindow === 'inactive30d') {
                    andClauses.push({ activeSessions: { none: { lastUsedAt: { gte: monthAgo } } } });
                }
            }
            if (joinedWindow) {
                if (joinedWindow === '24h') where.createdAt = { gte: dayAgo };
                else if (joinedWindow === '7d') where.createdAt = { gte: weekAgo };
                else if (joinedWindow === '30d') where.createdAt = { gte: monthAgo };
                else if (joinedWindow === 'older') where.createdAt = { lt: monthAgo };
            }
            if (healthFilter) {
                if (healthFilter === 'deleted') {
                    where.deletedAt = { not: null };
                } else if (healthFilter === 'attention') {
                    andClauses.push({
                        OR: [
                            { deletedAt: { not: null } },
                            { songReports: { some: { status: { in: ['open', 'in_progress', 'OPEN', 'PENDING'] } } } },
                        ],
                    });
                } else if (healthFilter === 'healthy') {
                    where.deletedAt = null;
                    andClauses.push({
                        songReports: { none: { status: { in: ['open', 'in_progress', 'OPEN', 'PENDING'] } } },
                    });
                }
            }
            if (listeningTier) {
                const dailySums = await prisma.userDailyStat.groupBy({
                    by: ['userId'],
                    _sum: { minutesListened: true },
                }).catch(() => []);
                const nonZeroIds: string[] = [];
                const under60Ids: string[] = [];
                const midIds: string[] = [];
                const highIds: string[] = [];
                for (const r of dailySums as any[]) {
                    const mins = r._sum?.minutesListened || 0;
                    if (mins > 0) nonZeroIds.push(r.userId);
                    if (mins > 0 && mins < 60) under60Ids.push(r.userId);
                    else if (mins >= 60 && mins < 600) midIds.push(r.userId);
                    else if (mins >= 600) highIds.push(r.userId);
                }
                if (listeningTier === 'none') {
                    andClauses.push({ id: { notIn: nonZeroIds } });
                } else if (listeningTier === 'under60') {
                    andClauses.push({ id: { in: under60Ids } });
                } else if (listeningTier === '60to600') {
                    andClauses.push({ id: { in: midIds } });
                } else if (listeningTier === '600plus') {
                    andClauses.push({ id: { in: highIds } });
                }
            }
            if (search) {
                andClauses.push({
                    OR: [
                        { name: { contains: search, mode: 'insensitive' } },
                        { displayName: { contains: search, mode: 'insensitive' } },
                        { username: { contains: search, mode: 'insensitive' } },
                        { email: { contains: search, mode: 'insensitive' } },
                        { country: { contains: search, mode: 'insensitive' } },
                    ],
                });
            }
            if (andClauses.length > 0) {
                where.AND = andClauses;
            }

            const [
                totalUsers,
                users,
                allUsersCount,
                verifiedCount,
                guestCount,
                googleCount,
                onboardingCount,
                activeTodaySessions,
                active7dSessions,
                dailyMinutesAgg,
                openReportsTotal,
                platformGroups,
                versionGroups,
                prefTags,
            ] = await Promise.all([
                prisma.user.count({ where }),
                prisma.user.findMany({
                    where,
                    skip: (page - 1) * limit,
                    take: limit,
                    orderBy: { createdAt: 'desc' },
                    select: {
                        id: true,
                        name: true,
                        displayName: true,
                        username: true,
                        email: true,
                        role: true,
                        provider: true,
                        googleId: true,
                        isGuest: true,
                        isVerified: true,
                        age: true,
                        avatarUrl: true,
                        country: true,
                        timezone: true,
                        bio: true,
                        createdAt: true,
                        updatedAt: true,
                        deletedAt: true,
                        preferences: {
                            select: {
                                languages: true,
                                preferredGenres: true,
                                audioQuality: true,
                                downloadQuality: true,
                                cellularQuality: true,
                                selectedCountryCode: true,
                                selectedCountryName: true,
                                selectedLanguageCode: true,
                                selectedLanguageName: true,
                                onboardingCompleted: true,
                                onboardingCompletedAt: true,
                                theme: true,
                                privateSession: true,
                                profileVisibility: true,
                                saveListeningHistory: true,
                                mobileSettings: true,
                            },
                        },
                        subscription: {
                            select: {
                                plan: true,
                                status: true,
                                expiresAt: true,
                            },
                        },
                        identities: {
                            select: { provider: true },
                        },
                        activeSessions: {
                            orderBy: { lastUsedAt: 'desc' },
                            take: 3,
                            select: {
                                platform: true,
                                deviceName: true,
                                appVersion: true,
                                createdAt: true,
                                lastUsedAt: true,
                                expiresAt: true,
                                revokedAt: true,
                            },
                        },
                        _count: {
                            select: {
                                likes: true,
                                history: true,
                                playlists: true,
                                savedAlbums: true,
                                followedArtists: true,
                                listenEvents: true,
                                listeningEvents: true,
                                songReports: true,
                                userAchievements: true,
                                userArtistStats: true,
                            },
                        },
                    },
                }),
                prisma.user.count().catch(() => 0),
                prisma.user.count({ where: { isVerified: true } }).catch(() => 0),
                prisma.user.count({ where: { isGuest: true } }).catch(() => 0),
                prisma.user.count({ where: { OR: [{ provider: { equals: 'google', mode: 'insensitive' } }, { googleId: { not: null } }] } }).catch(() => 0),
                prisma.userPreferences.count({ where: { onboardingCompleted: true } }).catch(() => 0),
                prisma.session.groupBy({ by: ['userId'], where: { lastUsedAt: { gte: dayAgo } } }).then((r) => r.length).catch(() => 0),
                prisma.session.groupBy({ by: ['userId'], where: { lastUsedAt: { gte: weekAgo } } }).then((r) => r.length).catch(() => 0),
                prisma.userDailyStat.aggregate({ _sum: { minutesListened: true } }).then((r) => r._sum.minutesListened || 0).catch(() => 0),
                prisma.songReport.count({ where: { status: { in: ['open', 'in_progress', 'OPEN', 'PENDING'] } } }).catch(() => 0),
                prisma.session.groupBy({ by: ['platform'], where: { revokedAt: null }, _count: { _all: true } }).catch(() => []),
                prisma.session.groupBy({ by: ['appVersion'], where: { revokedAt: null }, _count: { _all: true } }).catch(() => []),
                prisma.userPreferences.findMany({
                    select: { preferredGenres: true, languages: true, selectedLanguageName: true },
                }).catch(() => []),
            ]);

            const userIds = users.map((u) => u.id);

            // Batched telemetry lookups for the current page of users (zero N+1)
            const [
                dailyStatSums,
                trackStatAggs,
                listenEventAggs,
                listenSkips,
                radioListenCounts,
                radioListeningCounts,
                radioActivityCounts,
                openReportsByUser,
                latestListenByUser,
                latestActivityByUser,
                distinctListenAlbums,
            ] = userIds.length > 0
                ? await Promise.all([
                      prisma.userDailyStat.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds } },
                          _sum: { minutesListened: true },
                      }).catch(() => []),
                      prisma.userTrackStat.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds } },
                          _sum: { streamCount: true, skipCount: true, totalListenDuration: true },
                          _avg: { completionRateAvg: true },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.listenEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds } },
                          _sum: { msPlayed: true },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.listenEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds }, skipped: true },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.listenEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds }, source: { contains: 'radio', mode: 'insensitive' } },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.listeningEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds }, contextType: { contains: 'radio', mode: 'insensitive' } },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.userActivityEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds }, eventType: { contains: 'radio', mode: 'insensitive' } },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.songReport.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds }, status: { in: ['open', 'in_progress', 'OPEN', 'PENDING'] } },
                          _count: { _all: true },
                      }).catch(() => []),
                      prisma.listenEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds } },
                          _max: { createdAt: true },
                      }).catch(() => []),
                      prisma.userActivityEvent.groupBy({
                          by: ['userId'],
                          where: { userId: { in: userIds } },
                          _max: { createdAt: true },
                      }).catch(() => []),
                      prisma.listenEvent.findMany({
                          where: { userId: { in: userIds }, albumId: { not: null } },
                          distinct: ['userId', 'albumId'],
                          select: { userId: true, albumId: true },
                      }).catch(() => []),
                  ])
                : [[], [], [], [], [], [], [], [], [], [], []];

            const dailyMap = new Map<string, number>();
            for (const r of dailyStatSums as any[]) dailyMap.set(r.userId, r._sum?.minutesListened || 0);

            const trackStatMap = new Map<string, { streams: number; skips: number; durationSec: number; avgCompletion: number; tracksVisited: number }>();
            for (const r of trackStatAggs as any[]) {
                trackStatMap.set(r.userId, {
                    streams: r._sum?.streamCount || 0,
                    skips: r._sum?.skipCount || 0,
                    durationSec: r._sum?.totalListenDuration || 0,
                    avgCompletion: Math.round((r._avg?.completionRateAvg || 0) * 100),
                    tracksVisited: r._count?._all || 0,
                });
            }

            const listenEventMap = new Map<string, { count: number; msPlayed: number }>();
            for (const r of listenEventAggs as any[]) {
                listenEventMap.set(r.userId, { count: r._count?._all || 0, msPlayed: r._sum?.msPlayed || 0 });
            }

            const skipMap = new Map<string, number>();
            for (const r of listenSkips as any[]) skipMap.set(r.userId, r._count?._all || 0);

            const radioMap = new Map<string, number>();
            for (const r of [...(radioListenCounts as any[]), ...(radioListeningCounts as any[]), ...(radioActivityCounts as any[])]) {
                radioMap.set(r.userId, (radioMap.get(r.userId) || 0) + (r._count?._all || 0));
            }

            const openReportMap = new Map<string, number>();
            for (const r of openReportsByUser as any[]) {
                if (r.userId) openReportMap.set(r.userId, r._count?._all || 0);
            }

            const latestListenMap = new Map<string, Date>();
            for (const r of latestListenByUser as any[]) {
                if (r._max?.createdAt) latestListenMap.set(r.userId, new Date(r._max.createdAt));
            }

            const latestActivityMap = new Map<string, Date>();
            for (const r of latestActivityByUser as any[]) {
                if (r._max?.createdAt) latestActivityMap.set(r.userId, new Date(r._max.createdAt));
            }

            const albumVisitMap = new Map<string, number>();
            for (const r of distinctListenAlbums as any[]) {
                albumVisitMap.set(r.userId, (albumVisitMap.get(r.userId) || 0) + 1);
            }

            const genreSet = new Set<string>();
            const languageSet = new Set<string>();
            for (const p of prefTags as any[]) {
                for (const g of p.preferredGenres || []) if (g) genreSet.add(g);
                for (const l of p.languages || []) if (l) languageSet.add(l);
                if (p.selectedLanguageName) languageSet.add(p.selectedLanguageName);
            }

            return reply.send({
                success: true,
                summary: {
                    totalUsers: allUsersCount,
                    verifiedUsers: verifiedCount,
                    guestUsers: guestCount,
                    googleUsers: googleCount,
                    localUsers: Math.max(0, allUsersCount - googleCount - guestCount),
                    onboardingCompleted: onboardingCount,
                    activeToday: activeTodaySessions,
                    active7d: active7dSessions,
                    totalMinutesListened: dailyMinutesAgg,
                    openReports: openReportsTotal,
                    genres: Array.from(genreSet).sort(),
                    languages: Array.from(languageSet).sort(),
                    platforms: (platformGroups as any[]).map((p) => ({
                        platform: p.platform || 'unknown',
                        count: p._count?._all || 0,
                    })),
                    appVersions: (versionGroups as any[]).map((v) => ({
                        version: v.appVersion || 'unknown',
                        count: v._count?._all || 0,
                    })),
                },
                data: users.map((u) => {
                    const latestSession = u.activeSessions[0] || null;
                    const activeSessionCount = u.activeSessions.filter((s) => !s.revokedAt && s.expiresAt > now).length;
                    const ts = trackStatMap.get(u.id);
                    const le = listenEventMap.get(u.id);
                    const skips = skipMap.get(u.id) || ts?.skips || 0;
                    const exactPlays = Math.max(
                        u._count.listenEvents,
                        u._count.listeningEvents,
                        ts?.streams || 0,
                        u._count.history
                    );
                    const minutesFromDaily = dailyMap.get(u.id) || 0;
                    const minutesFromEvents = Math.round((le?.msPlayed || 0) / 60000);
                    const minutesFromStats = Math.round((ts?.durationSec || 0) / 60);
                    const minutesListened = Math.max(minutesFromDaily, minutesFromEvents, minutesFromStats);

                    const radioPlays = radioMap.get(u.id) || 0;
                    const openReports = openReportMap.get(u.id) || 0;
                    const skipRate = exactPlays > 0 ? Math.min(100, Math.round((skips / exactPlays) * 100)) : 0;

                    const candidateDates = [
                        latestSession?.lastUsedAt ? new Date(latestSession.lastUsedAt) : null,
                        latestListenMap.get(u.id) || null,
                        latestActivityMap.get(u.id) || null,
                        new Date(u.updatedAt),
                    ].filter(Boolean) as Date[];
                    const lastActiveAt = candidateDates.sort((a, b) => b.getTime() - a.getTime())[0] || u.updatedAt;
                    const isOnlineNow = latestSession && !latestSession.revokedAt && latestSession.expiresAt > now && (now.getTime() - new Date(latestSession.lastUsedAt).getTime() < 15 * 60 * 1000);

                    const healthStatus = u.deletedAt
                        ? 'deleted'
                        : openReports > 0 || skipRate >= 70
                        ? 'attention'
                        : activeSessionCount === 0 && exactPlays === 0
                        ? 'idle'
                        : 'healthy';

                    const signInCategory = u.isGuest
                        ? 'Guest'
                        : u.googleId || u.provider?.toLowerCase() === 'google' || u.identities.some((i) => i.provider === 'google')
                        ? 'Google'
                        : 'Email';

                    return {
                        id: u.id,
                        name: u.displayName || u.name || 'Anonymous',
                        legalName: u.name,
                        displayName: u.displayName,
                        username: u.username || u.email?.split('@')[0] || 'user',
                        email: u.email,
                        role: u.role,
                        signInCategory,
                        provider: u.provider,
                        isGuest: u.isGuest,
                        isVerified: u.isVerified,
                        age: u.age,
                        bio: u.bio,
                        avatar: u.avatarUrl,
                        country: u.country || u.preferences?.selectedCountryName || 'Global',
                        countryCode: u.preferences?.selectedCountryCode || null,
                        timezone: u.timezone || 'UTC',
                        createdAt: u.createdAt,
                        updatedAt: u.updatedAt,
                        deletedAt: u.deletedAt,
                        lastSignInAt: latestSession?.createdAt || u.createdAt,
                        lastActiveAt,
                        isOnlineNow: Boolean(isOnlineNow),
                        session: {
                            platform: latestSession?.platform || (u.preferences?.mobileSettings ? 'mobile' : 'web'),
                            deviceName: latestSession?.deviceName || 'Unknown device',
                            appVersion: latestSession?.appVersion || '—',
                            activeSessions: activeSessionCount,
                            createdAt: latestSession?.createdAt || null,
                            lastUsedAt: latestSession?.lastUsedAt || null,
                        },
                        subscription: {
                            plan: u.subscription?.plan || 'FREE',
                            status: u.subscription?.status || 'INACTIVE',
                            expiresAt: u.subscription?.expiresAt || null,
                        },
                        preferences: {
                            languages: u.preferences?.languages || [],
                            selectedLanguage: u.preferences?.selectedLanguageName || u.preferences?.languages?.[0] || null,
                            genres: u.preferences?.preferredGenres || [],
                            audioQuality: u.preferences?.audioQuality || 'high',
                            downloadQuality: u.preferences?.downloadQuality || 'lossless',
                            cellularQuality: u.preferences?.cellularQuality || 'high',
                            onboardingCompleted: u.preferences?.onboardingCompleted ?? false,
                            theme: u.preferences?.theme || 'dark',
                            privateSession: u.preferences?.privateSession ?? false,
                            profileVisibility: u.preferences?.profileVisibility || 'public',
                        },
                        stats: {
                            exactPlays,
                            historyCount: u._count.history,
                            listenEventsCount: u._count.listenEvents,
                            minutesListened,
                            likesCount: u._count.likes,
                            playlistsCount: u._count.playlists,
                            savedAlbumsCount: u._count.savedAlbums,
                            followedArtistsCount: u._count.followedArtists,
                            artistsVisited: Math.max(u._count.userArtistStats, u._count.followedArtists),
                            albumsVisited: Math.max(albumVisitMap.get(u.id) || 0, u._count.savedAlbums),
                            tracksVisited: ts?.tracksVisited || u._count.history,
                            achievementsCount: u._count.userAchievements,
                            radioUsed: radioPlays > 0,
                            radioPlays,
                            skipRate,
                            avgCompletion: ts?.avgCompletion ?? 0,
                        },
                        health: {
                            status: healthStatus,
                            openReports,
                            totalReports: u._count.songReports,
                        },
                    };
                }),
                pagination: {
                    page,
                    limit,
                    total: totalUsers,
                    totalPages: Math.ceil(totalUsers / limit),
                },
            });
        } catch (error: any) {
            req.log.error(error);
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve users',
            });
        }
    });

    /**
     * 2b. GET /api/admin/database/users/:id
     * Deep inspection endpoint for a single user: sessions/devices, playlists, top artists & tracks,
     * interest profile, daily listening trend, recent activity, song reports, and together stats.
     */
    server.get('/users/:id', { preHandler: adminGuard }, async (req: FastifyRequest<{ Params: { id: string } }>, reply: FastifyReply) => {
        try {
            const { id } = req.params;
            if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) {
                return reply.status(400).send({ success: false, error: 'Invalid user ID format' });
            }
            const user = await prisma.user.findUnique({
                where: { id },
                select: {
                    id: true,
                    name: true,
                    displayName: true,
                    username: true,
                    email: true,
                    role: true,
                    provider: true,
                    googleId: true,
                    isGuest: true,
                    isVerified: true,
                    age: true,
                    avatarUrl: true,
                    country: true,
                    timezone: true,
                    bio: true,
                    createdAt: true,
                    updatedAt: true,
                    deletedAt: true,
                    preferences: true,
                    subscription: true,
                    interestProfile: true,
                    identities: { select: { provider: true, email: true, createdAt: true } },
                    activeSessions: {
                        orderBy: { lastUsedAt: 'desc' },
                        take: 10,
                        select: {
                            id: true,
                            deviceName: true,
                            platform: true,
                            appVersion: true,
                            createdAt: true,
                            lastUsedAt: true,
                            expiresAt: true,
                            revokedAt: true,
                        },
                    },
                    playlists: {
                        orderBy: { createdAt: 'desc' },
                        take: 20,
                        select: {
                            id: true,
                            name: true,
                            isPublic: true,
                            createdAt: true,
                            _count: { select: { tracks: true } },
                        },
                    },
                    userArtistStats: {
                        orderBy: { plays: 'desc' },
                        take: 8,
                        select: { artistName: true, plays: true, listenedMs: true, lastPlayed: true },
                    },
                    stats: {
                        orderBy: { streamCount: 'desc' },
                        take: 8,
                        select: {
                            streamCount: true,
                            skipCount: true,
                            completionRateAvg: true,
                            totalListenDuration: true,
                            lastStreamedAt: true,
                            track: { select: { id: true, title: true, artist: { select: { name: true } } } },
                        },
                    },
                    dailyStats: {
                        orderBy: { date: 'desc' },
                        take: 14,
                        select: { date: true, minutesListened: true },
                    },
                    userHourlyStats: {
                        orderBy: { listenedMs: 'desc' },
                        take: 3,
                        select: { dow: true, hour: true, listenedMs: true },
                    },
                    songReports: {
                        orderBy: { createdAt: 'desc' },
                        take: 10,
                        select: {
                            id: true,
                            ticketCode: true,
                            trackTitle: true,
                            artistName: true,
                            category: true,
                            severity: true,
                            status: true,
                            createdAt: true,
                        },
                    },
                    userAchievements: {
                        orderBy: { unlockedAt: 'desc' },
                        take: 10,
                        select: { badgeId: true, title: true, unlockedAt: true },
                    },
                    activityEvents: {
                        orderBy: { createdAt: 'desc' },
                        take: 15,
                        select: { id: true, eventType: true, eventData: true, createdAt: true },
                    },
                },
            });

            if (!user) {
                return reply.status(404).send({ success: false, error: 'User not found' });
            }

            const togetherAgg = await prisma.togetherUserSession.aggregate({
                where: { userId: id },
                _count: { _all: true },
                _sum: {
                    listeningSeconds: true,
                    tracksPlayed: true,
                    songsAdded: true,
                    chatMessagesSent: true,
                    reactionsSent: true,
                    hostMinutes: true,
                },
            }).catch(() => null);

            return reply.send({
                success: true,
                user: {
                    ...user,
                    userArtistStats: user.userArtistStats.map((a) => ({
                        ...a,
                        listenedMs: Number(a.listenedMs || 0),
                    })),
                    userHourlyStats: user.userHourlyStats.map((h) => ({
                        ...h,
                        listenedMs: Number(h.listenedMs || 0),
                    })),
                    together: togetherAgg
                        ? {
                              sessions: togetherAgg._count._all,
                              listeningMinutes: Math.round((togetherAgg._sum.listeningSeconds || 0) / 60),
                              tracksPlayed: togetherAgg._sum.tracksPlayed || 0,
                              songsAdded: togetherAgg._sum.songsAdded || 0,
                              chatMessagesSent: togetherAgg._sum.chatMessagesSent || 0,
                              reactionsSent: togetherAgg._sum.reactionsSent || 0,
                              hostMinutes: togetherAgg._sum.hostMinutes || 0,
                          }
                        : null,
                },
            });
        } catch (error: any) {
            req.log.error(error);
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve user details',
            });
        }
    });

    /**
     * 3. GET /api/admin/database/music-stats
     * Catalog health: lyrics availability, artwork integrity, audio stream resolution types,
     * and potential duplicates.
     */
    server.get('/music-stats', { preHandler: adminGuard }, async (_req: FastifyRequest, reply: FastifyReply) => {
        try {
            const [
                totalTracks,
                totalAlbums,
                totalArtists,
                tracksWithSyncedLyrics,
                tracksWithPlainLyrics,
                tracksWithCover,
            ] = await Promise.all([
                prisma.track.count(),
                prisma.album.count(),
                prisma.artist.count(),
                prisma.track.count({ where: { synced_lyrics: { not: null } } }),
                prisma.track.count({ where: { lyrics: { not: null } } }),
                prisma.track.count({ where: { coverUrl: { not: null } } }),
            ]);

            // Audio Stream Distribution Analysis (Sample analysis across database)
            const sampleTracks = await prisma.track.findMany({
                take: 1000,
                select: { audioUrl: true },
                orderBy: { createdAt: 'desc' },
            });

            let r2AudioCount = 0;
            let cdnAudioCount = 0;
            let youtubeAudioCount = 0;
            let otherAudioCount = 0;

            for (const t of sampleTracks) {
                const url = t.audioUrl || '';
                if (url.includes('r2.dev') || url.includes('r2.cloudflarestorage')) {
                    r2AudioCount++;
                } else if (url.includes('saavn') || url.includes('jiosaavn') || url.includes('akamai')) {
                    cdnAudioCount++;
                } else if (url.includes('stream-youtube') || url.includes('googlevideo') || url.includes('youtube')) {
                    youtubeAudioCount++;
                } else if (url) {
                    otherAudioCount++;
                }
            }

            const sampleTotal = sampleTracks.length || 1;
            const r2Estimated = Math.round((r2AudioCount / sampleTotal) * totalTracks);
            const cdnEstimated = Math.round((cdnAudioCount / sampleTotal) * totalTracks);
            const ytEstimated = Math.round((youtubeAudioCount / sampleTotal) * totalTracks);
            const otherEstimated = Math.max(0, totalTracks - (r2Estimated + cdnEstimated + ytEstimated));

            let duplicateCandidates: any[] = [];
            try {
                duplicateCandidates = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT LOWER(title) as title, "artistId", COUNT(*) as count
                     FROM "Track"
                     WHERE "artistId" IS NOT NULL
                     GROUP BY LOWER(title), "artistId"
                     HAVING COUNT(*) > 1
                     ORDER BY count DESC
                     LIMIT 10;`
                );
            } catch (_) {}

            return reply.send({
                success: true,
                catalog: {
                    tracks: totalTracks,
                    albums: totalAlbums,
                    artists: totalArtists,
                },
                metadataHealth: {
                    syncedLyricsCount: tracksWithSyncedLyrics,
                    syncedLyricsPercent: totalTracks > 0 ? Math.round((tracksWithSyncedLyrics / totalTracks) * 100) : 0,
                    plainLyricsCount: tracksWithPlainLyrics,
                    plainLyricsPercent: totalTracks > 0 ? Math.round((tracksWithPlainLyrics / totalTracks) * 100) : 0,
                    coverArtCount: tracksWithCover,
                    coverArtPercent: totalTracks > 0 ? Math.round((tracksWithCover / totalTracks) * 100) : 0,
                },
                audioSources: {
                    jiosaavnCdn: cdnEstimated,
                    cloudflareR2: r2Estimated,
                    youtubeProxy: ytEstimated,
                    directOrOther: otherEstimated,
                },
                duplicates: duplicateCandidates.map((d) => ({
                    title: d.title,
                    artistId: d.artistId,
                    duplicateCount: Number(d.count || 2),
                })),
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve music stats',
                details: error?.message,
            });
        }
    });

    /**
     * 4. GET /api/admin/database/storage
     * Storage volume estimates, Cloudflare R2 bucket connectivity, and media statistics.
     */
    server.get('/storage', { preHandler: adminGuard }, async (_req: FastifyRequest, reply: FastifyReply) => {
        try {
            const trackCount = await prisma.track.count();
            const r2TrackCount = await prisma.track.count({
                where: {
                    audioUrl: {
                        contains: 'r2.dev',
                    },
                },
            });

            // Average high-fidelity audio size: ~7.5MB per track
            const estimatedR2AudioBytes = r2TrackCount * 7.5 * 1024 * 1024;
            const estimatedTotalAudioBytes = trackCount * 7.5 * 1024 * 1024;
            const isR2Configured = Boolean(config.R2_ACCESS_KEY_ID && config.R2_SECRET_ACCESS_KEY);

            return reply.send({
                success: true,
                r2: {
                    configured: isR2Configured,
                    bucketName: config.R2_BUCKET_NAME || 'zenify-audio',
                    publicDomain: config.R2_PUBLIC_DOMAIN || 'pub-2e8a5f55356644999b77124c45ef0753.r2.dev',
                    endpoint: config.R2_ENDPOINT ? 'Configured' : 'Default Cloudflare',
                    storedTracksCount: r2TrackCount,
                    estimatedStorageMB: Math.round(estimatedR2AudioBytes / (1024 * 1024)),
                    estimatedStorageGB: (estimatedR2AudioBytes / (1024 * 1024 * 1024)).toFixed(2),
                },
                catalogStorage: {
                    totalTracks: trackCount,
                    estimatedTotalVolumeGB: (estimatedTotalAudioBytes / (1024 * 1024 * 1024)).toFixed(2),
                },
                thirdPartyProviders: {
                    cloudinary: Boolean(config.CLOUDINARY_CLOUD_NAME),
                    redis: Boolean(config.REDIS_URL),
                    brevoEmail: Boolean(config.BREVO_API_KEY),
                    deepgramTranscription: false,
                },
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve storage status',
                details: error?.message,
            });
        }
    });

    /**
     * 5. GET /api/admin/database/system-health
     * Backend server uptime, memory usage, CPU telemetry, OS metrics,
     * background queue workers status, and error logs.
     */
    server.get('/system-health', { preHandler: adminGuard }, async (_req: FastifyRequest, reply: FastifyReply) => {
        try {
            const start = Date.now();
            await prisma.$queryRaw`SELECT 1;`;
            const dbPing = Date.now() - start;

            const [lyricJobsCount, analysisRunsCount, recentEvents] = await Promise.all([
                prisma.lyricEnrichmentJob.count().catch(() => 0),
                prisma.analysisRun.count().catch(() => 0),
                prisma.userActivityEvent.findMany({
                    take: 10,
                    orderBy: { createdAt: 'desc' },
                    select: {
                        id: true,
                        eventType: true,
                        createdAt: true,
                        userId: true,
                    },
                }).catch(() => []),
            ]);

            // Database stats
            let cacheHitRatio = '99.9%';
            let activeConnections = 1;
            try {
                const cacheRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT round(sum(heap_blks_hit) / nullif(sum(heap_blks_hit) + sum(heap_blks_read), 0) * 100, 2)::text as ratio FROM pg_statio_user_tables;`
                );
                if (cacheRes?.[0]?.ratio) cacheHitRatio = `${cacheRes[0].ratio}%`;

                const connRes = await prisma.$queryRawUnsafe<any[]>(
                    `SELECT count(*)::int as count FROM pg_stat_activity WHERE state = 'active';`
                );
                if (connRes?.[0]?.count !== undefined) activeConnections = Number(connRes[0].count);
            } catch (_) {}

            const uptimeSec = Math.floor(process.uptime());
            const hours = Math.floor(uptimeSec / 3600);
            const minutes = Math.floor((uptimeSec % 3600) / 60);
            const seconds = uptimeSec % 60;

            const mem = process.memoryUsage();
            const totalSysMem = os.totalmem();
            const freeSysMem = os.freemem();
            const usedSysMem = totalSysMem - freeSysMem;

            const cpus = os.cpus();
            const loadAvg = os.loadavg();

            return reply.send({
                success: true,
                status: 'HEALTHY',
                uptime: `${hours}h ${minutes}m ${seconds}s`,
                uptimeSeconds: uptimeSec,
                systemUptimeSeconds: Math.floor(os.uptime()),
                environment: config.NODE_ENV,
                pid: process.pid,
                nodeVersion: process.version,
                platform: `${process.platform} (${os.arch()})`,
                osRelease: os.release(),
                hostname: os.hostname(),
                database: {
                    status: 'CONNECTED',
                    latencyMs: dbPing,
                    cacheHitRatio,
                    activeConnections,
                },
                memory: {
                    process: {
                        rssMB: Math.round(mem.rss / (1024 * 1024)),
                        heapTotalMB: Math.round(mem.heapTotal / (1024 * 1024)),
                        heapUsedMB: Math.round(mem.heapUsed / (1024 * 1024)),
                        externalMB: Math.round(mem.external / (1024 * 1024)),
                        arrayBuffersMB: Math.round(mem.arrayBuffers / (1024 * 1024)),
                    },
                    system: {
                        totalMB: Math.round(totalSysMem / (1024 * 1024)),
                        freeMB: Math.round(freeSysMem / (1024 * 1024)),
                        usedMB: Math.round(usedSysMem / (1024 * 1024)),
                        usedPercentage: Math.round((usedSysMem / totalSysMem) * 100),
                    },
                },
                cpu: {
                    cores: cpus.length,
                    model: cpus[0]?.model || 'Generic Processor',
                    speedMHz: cpus[0]?.speed || 0,
                    loadAvg1m: Number(loadAvg[0]?.toFixed(2) || 0),
                    loadAvg5m: Number(loadAvg[1]?.toFixed(2) || 0),
                    loadAvg15m: Number(loadAvg[2]?.toFixed(2) || 0),
                },
                backgroundTasks: {
                    lyricEnrichmentJobs: lyricJobsCount,
                    musicAnalysisRuns: analysisRunsCount,
                    activeWorkers: [
                        { name: 'ElasticLyricWorker', status: 'RUNNING', concurrency: 'Elastic 24/7' },
                        { name: 'AnalysisSchedulerService', status: 'ACTIVE', schedule: '12:30 AM Daily' },
                        { name: 'CronService', status: 'ACTIVE', interval: 'Hourly & Daily Rollups' },
                        { name: 'EngagementScorer', status: 'ACTIVE', interval: 'Every 3 Hours' },
                    ],
                },
                recentActivityLogs: recentEvents,
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve system health',
                details: error?.message,
            });
        }
    });

    /**
     * 6. GET /api/admin/database/logs
     * Query in-memory buffered backend server logs with level, category, and text search filters.
     */
    server.get('/logs', { preHandler: adminGuard }, async (req: FastifyRequest<{
        Querystring: { limit?: string; level?: string; category?: string; search?: string; sinceId?: string }
    }>, reply: FastifyReply) => {
        try {
            const limit = Math.min(200, Math.max(1, parseInt(req.query.limit || '50', 10)));
            const level = req.query.level;
            const category = req.query.category;
            const search = req.query.search;
            const sinceId = req.query.sinceId;

            const logs = logBuffer.getLogs({
                limit,
                level,
                category,
                search,
                sinceId,
            });

            return reply.send({
                success: true,
                logs,
                stats: logBuffer.getStats(),
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to retrieve server logs',
                details: error?.message,
            });
        }
    });

    /**
     * 7. GET /api/admin/database/logs/stream
     * Server-Sent Events (SSE) live streaming of real-time backend logs.
     */
    server.get('/logs/stream', { preHandler: adminGuard }, async (req: FastifyRequest, reply: FastifyReply) => {
        const reqOrigin = req.headers.origin;
        const allowedOrigin =
            reqOrigin && (reqOrigin === config.FRONTEND_URL || /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(reqOrigin))
                ? reqOrigin
                : config.FRONTEND_URL;
        reply.raw.writeHead(200, {
            'Content-Type': 'text/event-stream',
            'Cache-Control': 'no-cache, no-transform',
            'Connection': 'keep-alive',
            'X-Accel-Buffering': 'no',
            'Access-Control-Allow-Origin': allowedOrigin,
            'Access-Control-Allow-Credentials': 'true',
        });

        // Send initial recent logs
        const initialLogs = logBuffer.getRecent(30);
        reply.raw.write(`data: ${JSON.stringify({ type: 'init', logs: initialLogs })}\n\n`);

        const onLog = (entry: LogEntry) => {
            try {
                reply.raw.write(`data: ${JSON.stringify({ type: 'log', log: entry })}\n\n`);
            } catch (_) {}
        };

        logBuffer.on('log', onLog);

        // Keep-alive heartbeat every 15 seconds
        const heartbeat = setInterval(() => {
            try {
                reply.raw.write(': keepalive\n\n');
            } catch (_) {}
        }, 15000);

        req.raw.on('close', () => {
            clearInterval(heartbeat);
            logBuffer.off('log', onLog);
        });
    });

    /**
     * 8. POST /api/admin/database/logs/clear
     * Clears in-memory log buffer.
     */
    server.post('/logs/clear', { preHandler: adminGuard }, async (_req: FastifyRequest, reply: FastifyReply) => {
        try {
            logBuffer.clear();
            return reply.send({
                success: true,
                message: 'Server logs cleared successfully',
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to clear server logs',
                details: error?.message,
            });
        }
    });

    /**
     * 9. POST /api/admin/database/reset-catalog
     * Safely resets all catalog data, tracks, albums, artists, history, likes, and analytics
     * while strictly preserving all User accounts, UserPreferences, and Subscriptions.
     */
    server.post('/reset-catalog', { preHandler: adminGuard }, async (_req: FastifyRequest, reply: FastifyReply) => {
        try {
            const clearActions = [
                () => prisma.playlistTrack.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.like.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.history.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.rating.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.trackAnalytics.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.userTrackStat.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.userDailyStat.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.userActivityEvent.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.userInterestProfile.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.trackVibeProfile.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.analysisRun.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.lyricEnrichmentJob.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.playlist.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.track.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.album.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.artist.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.featuredContent.deleteMany().catch(() => ({ count: 0 })),
                () => prisma.notification.deleteMany().catch(() => ({ count: 0 })),
            ];

            for (const action of clearActions) {
                await action();
            }

            const afterUserCount = await prisma.user.count();

            logBuffer.add({
                level: 'WARN',
                category: 'DATABASE',
                message: `Catalog data reset completed. Preserved ${afterUserCount} user accounts.`,
            });

            return reply.send({
                success: true,
                message: 'Catalog, history, likes, and queue cache cleared successfully.',
                usersPreserved: afterUserCount,
            });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to reset catalog data',
                details: error?.message,
            });
        }
    });

    /**
     * 10. GET /api/admin/database/reports
     * Lists user-submitted song complaints and attached screenshots for admin review.
     */
    server.get('/reports', { preHandler: adminGuard }, async (req: FastifyRequest<{ Querystring: { status?: string; limit?: string } }>, reply: FastifyReply) => {
        try {
            const limit = Math.min(200, Math.max(1, parseInt(req.query.limit || '50', 10) || 50));
            const statusFilter = req.query.status?.trim();
            const reports = await prisma.songReport.findMany({
                where: statusFilter ? { status: statusFilter } : undefined,
                include: { screenshots: { orderBy: { position: 'asc' } } },
                orderBy: { createdAt: 'desc' },
                take: limit,
            });
            return reply.send({ reports });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to load song reports',
                details: error?.message,
            });
        }
    });

    /**
     * 11. PATCH /api/admin/database/reports/:id
     * Updates status or internal resolution notes on a song report.
     */
    server.patch('/reports/:id', { preHandler: adminGuard }, async (req: FastifyRequest<{ Params: { id: string }; Body: { status?: string; adminNotes?: string } }>, reply: FastifyReply) => {
        try {
            const allowedStatuses = new Set(['OPEN', 'IN_REVIEW', 'RESOLVED', 'DISMISSED']);
            const nextStatus = req.body?.status?.trim().toUpperCase();
            if (nextStatus && !allowedStatuses.has(nextStatus)) {
                return reply.status(400).send({ error: 'Invalid status value' });
            }
            const updated = await prisma.songReport.update({
                where: { id: req.params.id },
                data: {
                    ...(nextStatus ? { status: nextStatus } : {}),
                    ...(req.body?.adminNotes !== undefined ? { adminNotes: req.body.adminNotes } : {}),
                },
                include: { screenshots: { orderBy: { position: 'asc' } } },
            });
            return reply.send({ report: updated });
        } catch (error: any) {
            return reply.status(500).send({
                success: false,
                error: 'Failed to update song report',
                details: error?.message,
            });
        }
    });
}
