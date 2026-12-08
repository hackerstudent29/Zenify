"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.lyricsPipelineRoutes = lyricsPipelineRoutes;
const lyrics_pipeline_controller_1 = require("../controllers/lyrics-pipeline.controller");
async function lyricsPipelineRoutes(fastify) {
    // Public Endpoint: Rate-limited per IP (120 req/min) — kept for Android fallback
    fastify.get('/lyrics/:trackId', {
        config: {
            rateLimit: {
                max: 120,
                timeWindow: '1 minute'
            }
        }
    }, lyrics_pipeline_controller_1.LyricsPipelineController.getLyrics);
}
