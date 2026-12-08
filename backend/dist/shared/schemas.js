"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.publicProfileBody = exports.username = exports.RESERVED = exports.giftBody = exports.matchSnapshot = exports.trackId = exports.httpsUrl = exports.text = void 0;
const zod_1 = require("zod");
const sanitize_1 = require("../security/sanitize");
/** Bounded, cleaned string. Bound BEFORE cleaning so huge inputs are rejected cheaply. */
const text = (max, min = 0) => zod_1.z
    .string()
    .max(max * 4)
    .transform((s) => (0, sanitize_1.clean)(s, max))
    .pipe(zod_1.z.string().min(min));
exports.text = text;
exports.httpsUrl = zod_1.z
    .string()
    .max(500)
    .transform((s) => (0, sanitize_1.safeHttpsUrl)(s))
    .pipe(zod_1.z.string());
exports.trackId = zod_1.z.string().min(1).max(64).regex(/^[\w\-:.]+$/);
const weights = zod_1.z
    .record(zod_1.z.string().min(1).max(60), zod_1.z.number().finite().min(0).max(1))
    .refine((r) => Object.keys(r).length <= 40, 'too many keys');
/** A user's taste snapshot for matching. Everything bounded. */
exports.matchSnapshot = zod_1.z.object({
    userId: (0, exports.text)(40),
    displayName: (0, exports.text)(30, 1),
    periodKey: (0, exports.text)(30),
    totalMinutes: zod_1.z.number().finite().min(0).max(10_000_000),
    uniqueSongsCount: zod_1.z.number().int().min(0).max(1_000_000),
    uniqueArtistsCount: zod_1.z.number().int().min(0).max(1_000_000),
    discoveryPct: zod_1.z.number().finite().min(0).max(1),
    topArtists: weights,
    topTracks: zod_1.z.array((0, exports.text)(40)).max(60),
    languageDistribution: weights.optional(),
    genreDistribution: weights.optional(),
    daypartDistribution: weights,
    topGenre: (0, exports.text)(30).optional(),
    topLanguage: (0, exports.text)(30).optional(),
});
exports.giftBody = zod_1.z
    .object({
    trackId: exports.trackId,
    title: (0, exports.text)(200, 1),
    artist: (0, exports.text)(200, 1),
    coverUrl: exports.httpsUrl.optional(),
    note: (0, exports.text)(140),
    senderName: (0, exports.text)(30).optional(),
})
    .strict();
exports.RESERVED = new Set(['admin', 'support', 'zenify', 'root', 'moderator', 'system', 'official', 'help', 'null', 'undefined']);
exports.username = zod_1.z
    .string()
    .max(20)
    .transform((s) => s.trim().toLowerCase())
    .pipe(zod_1.z
    .string()
    .regex(/^[a-z0-9][a-z0-9_.]{2,19}$/)
    .refine((u) => !u.includes('..') && !u.endsWith('.') && !u.endsWith('_'), 'bad ending')
    .refine((u) => !exports.RESERVED.has(u), 'reserved'));
const pref = zod_1.z.array((0, exports.text)(24, 1)).max(8);
/** Public profile document: the only thing a client may publish. */
exports.publicProfileBody = zod_1.z
    .object({
    username: exports.username,
    bio: (0, exports.text)(160),
    titleId: zod_1.z.string().max(40).regex(/^[\w-]+$/).optional(),
    realName: (0, exports.text)(40, 1).optional(),
    age: zod_1.z.number().int().min(13).max(120).optional(),
    gender: (0, exports.text)(20, 1).optional(),
    country: zod_1.z.string().regex(/^[A-Z]{2}$/).optional(),
    languages: pref.optional(),
    genres: pref.optional(),
    hours: zod_1.z.number().int().min(0).max(1_000_000).optional(),
    artists: zod_1.z.number().int().min(0).max(1_000_000).optional(),
    songs: zod_1.z.number().int().min(0).max(1_000_000).optional(),
    streakBest: zod_1.z.number().int().min(0).max(100_000).optional(),
    memberSince: zod_1.z.string().regex(/^\d{4}-\d{2}$/).optional(),
    topArtists: zod_1.z.array((0, exports.text)(60, 1)).max(3).optional(),
    showcase: zod_1.z.array(zod_1.z.string().max(40).regex(/^[\w-]+$/)).max(3).optional(),
    badgeCount: zod_1.z.number().int().min(0).max(10_000).optional(),
    titleCount: zod_1.z.number().int().min(0).max(10_000).optional(),
})
    .strict();
