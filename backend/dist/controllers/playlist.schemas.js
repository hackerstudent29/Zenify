"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.addTrackSchema = exports.updatePlaylistSchema = exports.createPlaylistSchema = void 0;
const zod_1 = require("zod");
exports.createPlaylistSchema = zod_1.z.object({
    name: zod_1.z.string().min(1),
    description: zod_1.z.string().optional(),
    isPublic: zod_1.z.boolean().default(true),
    coverUrl: zod_1.z.string().optional(),
});
exports.updatePlaylistSchema = exports.createPlaylistSchema.partial();
exports.addTrackSchema = zod_1.z.object({
    trackId: zod_1.z.string().uuid(),
});
