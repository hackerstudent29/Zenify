"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.LyricsOrchestrator = void 0;
const native_service_1 = require("./native-service");
const native_resolution_1 = require("./native-resolution");
class LyricsOrchestrator {
    static async resolveLyrics(query) { const { doc } = await (0, native_service_1.resolveNative)({ ...query, videoId: (0, native_resolution_1.videoIdFor)(query.trackId, query.providerId) }); return { doc, needsTierA: false }; }
}
exports.LyricsOrchestrator = LyricsOrchestrator;
