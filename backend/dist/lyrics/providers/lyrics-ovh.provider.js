"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.LyricsOvhProvider = void 0;
const plain_text_parser_1 = require("../parsers/plain-text.parser");
const matching_guard_1 = require("../matching-guard");
class LyricsOvhProvider {
    id = 'lyrics.ovh';
    tier = 'P';
    static BASE_URL = 'https://api.lyrics.ovh/v1';
    static USER_AGENT = 'ZenifyApp/1.0 (https://zenify.app; contact@zenify.app)';
    supports(track) {
        return Boolean(track && track.title && track.artist);
    }
    async fetch(query, signal) {
        try {
            const cleanTitle = matching_guard_1.MatchingGuard.normalizeTitle(query.title);
            const cleanArtist = matching_guard_1.MatchingGuard.normalizeArtist(query.artist);
            const url = `${LyricsOvhProvider.BASE_URL}/${encodeURIComponent(cleanArtist)}/${encodeURIComponent(cleanTitle)}`;
            const res = await fetch(url, {
                headers: { 'User-Agent': LyricsOvhProvider.USER_AGENT },
                signal: signal || AbortSignal.timeout(3000)
            });
            if (!res.ok)
                return null;
            const data = await res.json();
            if (data?.lyrics) {
                return plain_text_parser_1.PlainTextParser.parse(data.lyrics, this.id);
            }
        }
        catch (err) { }
        return null;
    }
}
exports.LyricsOvhProvider = LyricsOvhProvider;
