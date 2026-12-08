"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.SimpMusicProvider = void 0;
const plain_lrc_parser_1 = require("../parsers/plain-lrc.parser");
const matching_guard_1 = require("../matching-guard");
class SimpMusicProvider {
    id = 'simpmusic';
    tier = 'L';
    static BASE_URL = 'https://api-lyrics.simpmusic.org';
    static USER_AGENT = 'ZenifyApp/1.0 (https://zenify.app; contact@zenify.app)';
    supports(track) {
        return Boolean(track && track.title && track.artist);
    }
    async fetch(query, signal) {
        try {
            const cleanTitle = matching_guard_1.MatchingGuard.normalizeTitle(query.title);
            const cleanArtist = matching_guard_1.MatchingGuard.normalizeArtist(query.artist);
            const url = `${SimpMusicProvider.BASE_URL}/lyrics?title=${encodeURIComponent(cleanTitle)}&artist=${encodeURIComponent(cleanArtist)}`;
            const res = await fetch(url, {
                headers: { 'User-Agent': SimpMusicProvider.USER_AGENT },
                signal: signal || AbortSignal.timeout(3000)
            });
            if (!res.ok)
                return null;
            const data = await res.json();
            if (data?.lrc) {
                return plain_lrc_parser_1.PlainLrcParser.parse(data.lrc, this.id);
            }
        }
        catch (err) { }
        return null;
    }
}
exports.SimpMusicProvider = SimpMusicProvider;
