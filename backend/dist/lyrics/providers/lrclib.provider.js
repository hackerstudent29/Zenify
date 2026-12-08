"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.LrcLibPlainProvider = exports.LrcLibLineProvider = exports.LrcLibWordProvider = exports.LrcLibBase = void 0;
const lyricsfile_parser_1 = require("../parsers/lyricsfile.parser");
const plain_lrc_parser_1 = require("../parsers/plain-lrc.parser");
const plain_text_parser_1 = require("../parsers/plain-text.parser");
const matching_guard_1 = require("../matching-guard");
class LrcLibBase {
    static BASE_URL = 'https://lrclib.net';
    static USER_AGENT = 'ZenifyApp/1.0 (https://zenify.app; contact@zenify.app)';
    static MAX_BODY_BYTES = 1024 * 1024;
    static async fetchLrcLibData(query, signal, options = {}) {
        try {
            const cleanTitle = matching_guard_1.MatchingGuard.normalizeTitle(query.title);
            const cleanArtist = matching_guard_1.MatchingGuard.normalizeArtist(query.artist);
            const hasConflict = (data) => {
                if (!data)
                    return true;
                const candLyrics = data?.syncedLyrics || data?.plainLyrics || '';
                const candAlbum = (data?.albumName || '').toLowerCase();
                const candTitle = (data?.trackName || '').toLowerCase();
                return Boolean(query.language &&
                    (matching_guard_1.MatchingGuard.isLanguageConflicted(candAlbum, query.language) ||
                        matching_guard_1.MatchingGuard.isLanguageConflicted(candTitle, query.language) ||
                        matching_guard_1.MatchingGuard.isLyricsLanguageMismatch(candLyrics, query.language)));
            };
            const satisfiesRequirement = (data) => {
                if (!data)
                    return false;
                if (options.requireWordSync)
                    return Boolean(data.hasWordSync && data.lyricsfile);
                if (options.requireSynced)
                    return Boolean(data.syncedLyrics || data.instrumental);
                return Boolean(data.plainLyrics || data.syncedLyrics || data.instrumental);
            };
            // Run direct /api/get AND /api/search queries in parallel so 404s on /api/get
            // never stall search past the orchestrator's 3s-4s tier timeout.
            const baseUrl = `${LrcLibBase.BASE_URL}/api/get?artist_name=${encodeURIComponent(cleanArtist)}&track_name=${encodeURIComponent(cleanTitle)}`;
            const searchUrls = [];
            if (query.language && query.language !== 'english' && query.language !== 'other') {
                searchUrls.push(`${LrcLibBase.BASE_URL}/api/search?q=${encodeURIComponent(`${cleanTitle} ${query.language}`)}`);
            }
            searchUrls.push(`${LrcLibBase.BASE_URL}/api/search?artist_name=${encodeURIComponent(cleanArtist)}&track_name=${encodeURIComponent(cleanTitle)}`);
            searchUrls.push(`${LrcLibBase.BASE_URL}/api/search?q=${encodeURIComponent(`${cleanTitle} ${cleanArtist}`)}`);
            searchUrls.push(`${LrcLibBase.BASE_URL}/api/search?q=${encodeURIComponent(cleanTitle)}`);
            let directMatch = null;
            const candidateMap = new Map();
            await Promise.allSettled([
                (async () => {
                    try {
                        const res = await fetch(baseUrl, {
                            headers: { 'User-Agent': LrcLibBase.USER_AGENT },
                            signal: signal || AbortSignal.timeout(2500)
                        });
                        if (res.ok) {
                            const data = (await res.json());
                            if (!hasConflict(data)) {
                                directMatch = data;
                            }
                        }
                    }
                    catch { }
                })(),
                ...searchUrls.map(async (url) => {
                    try {
                        const sRes = await fetch(url, {
                            headers: { 'User-Agent': LrcLibBase.USER_AGENT },
                            signal: signal || AbortSignal.timeout(2800)
                        });
                        if (sRes.ok) {
                            const list = (await sRes.json());
                            if (Array.isArray(list)) {
                                for (const item of list) {
                                    if (item?.id && !candidateMap.has(item.id)) {
                                        candidateMap.set(item.id, item);
                                    }
                                }
                            }
                        }
                    }
                    catch { }
                })
            ]);
            if (directMatch && satisfiesRequirement(directMatch)) {
                return directMatch;
            }
            if (candidateMap.size > 0) {
                const allItems = Array.from(candidateMap.values());
                const filtered = options.requireWordSync
                    ? allItems.filter((item) => item.hasWordSync && item.lyricsfile)
                    : options.requireSynced
                        ? allItems.filter((item) => item.syncedLyrics || item.instrumental)
                        : allItems;
                const pool = filtered.length > 0 ? filtered : allItems;
                const candidates = pool.map(item => ({
                    title: item.trackName || item.name,
                    artist: item.artistName,
                    album: item.albumName,
                    duration: item.duration,
                    isrc: item.isrc,
                    raw: item
                }));
                const best = matching_guard_1.MatchingGuard.pickBestCandidate(query, candidates);
                if (best && best.raw) {
                    return best.raw;
                }
            }
            return directMatch;
        }
        catch (err) { }
        return null;
    }
}
exports.LrcLibBase = LrcLibBase;
/** Tier W: LRCLIB Word-Level Sync (lyricsfile YAML) */
class LrcLibWordProvider extends LrcLibBase {
    id = 'lrclib-word';
    tier = 'W';
    supports(track) {
        return Boolean(track && track.title && track.artist);
    }
    async fetch(query, signal) {
        const data = await LrcLibBase.fetchLrcLibData(query, signal, { requireWordSync: true });
        if (!data)
            return null;
        if (data.instrumental === true) {
            return {
                syncLevel: 'plain',
                instrumental: true,
                aiGenerated: false,
                aiSynced: false,
                providerId: this.id,
                providerRef: String(data.id),
                lines: []
            };
        }
        if (data.hasWordSync === true && data.lyricsfile) {
            const doc = lyricsfile_parser_1.LyricsfileParser.parse(data.lyricsfile, this.id, String(data.id));
            if (doc && doc.syncLevel === 'word') {
                return doc;
            }
        }
        return null;
    }
}
exports.LrcLibWordProvider = LrcLibWordProvider;
/** Tier L: LRCLIB Line-Level Sync (syncedLyrics) */
class LrcLibLineProvider extends LrcLibBase {
    id = 'lrclib-line';
    tier = 'L';
    supports(track) {
        return Boolean(track && track.title && track.artist);
    }
    async fetch(query, signal) {
        const data = await LrcLibBase.fetchLrcLibData(query, signal, { requireSynced: true });
        if (!data)
            return null;
        if (data.instrumental === true) {
            return {
                syncLevel: 'line',
                instrumental: true,
                aiGenerated: false,
                aiSynced: false,
                providerId: this.id,
                providerRef: String(data.id),
                lines: []
            };
        }
        if (data.syncedLyrics) {
            const doc = plain_lrc_parser_1.PlainLrcParser.parse(data.syncedLyrics, this.id, String(data.id));
            if (doc && doc.lines.length > 0) {
                return doc;
            }
        }
        return null;
    }
}
exports.LrcLibLineProvider = LrcLibLineProvider;
/** Tier P: LRCLIB Plain Text Lyrics (plainLyrics) */
class LrcLibPlainProvider extends LrcLibBase {
    id = 'lrclib-plain';
    tier = 'P';
    supports(track) {
        return Boolean(track && track.title && track.artist);
    }
    async fetch(query, signal) {
        const data = await LrcLibBase.fetchLrcLibData(query, signal);
        if (!data)
            return null;
        if (data.plainLyrics) {
            const doc = plain_text_parser_1.PlainTextParser.parse(data.plainLyrics, this.id, String(data.id));
            if (doc && doc.lines.length > 0) {
                return doc;
            }
        }
        return null;
    }
}
exports.LrcLibPlainProvider = LrcLibPlainProvider;
