"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.trackQuerySchema = exports.updateTrackSchema = exports.createTrackSchema = void 0;
const zod_1 = require("zod");
exports.createTrackSchema = zod_1.z.object({
    title: zod_1.z.string().min(1),
    artistId: zod_1.z.string().uuid(),
    albumId: zod_1.z.string().uuid().nullable().optional(),
    coverUrl: zod_1.z.string().url().optional(),
    audioUrl: zod_1.z.string().url().optional(), // Made optional for multipart
    duration: zod_1.z.number().int().positive(),
    genre: zod_1.z.string().optional(),
    tags: zod_1.z.array(zod_1.z.string()).optional(),
    isFeatured: zod_1.z.boolean().optional(),
    isTrending: zod_1.z.boolean().optional(),
    lyrics: zod_1.z.string().optional(),
    description: zod_1.z.string().optional(),
    isUnlisted: zod_1.z.boolean().optional(),
    allowDownloads: zod_1.z.boolean().optional(),
    enableComments: zod_1.z.boolean().optional(),
    releaseStatus: zod_1.z.enum(['PUBLISHED', 'SCHEDULED', 'DRAFT']).optional(),
    scheduledAt: zod_1.z.string().datetime().optional(),
    copyrightLabel: zod_1.z.string().optional(),
    releaseDate: zod_1.z.string().optional(),
});
exports.updateTrackSchema = exports.createTrackSchema.partial();
exports.trackQuerySchema = zod_1.z.object({
    page: zod_1.z.coerce.number().default(1),
    limit: zod_1.z.coerce.number().default(20),
    cursor: zod_1.z.string().optional(), // For cursor-based pagination
    search: zod_1.z.string().optional(),
});
